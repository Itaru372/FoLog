begin;

-- Friends picked in create_group become pending invitations; only an accepted
-- invitation inserts into group_memberships, which is what social_can_read,
-- members_read and group_members trust for co-member visibility.
create table private.group_member_invitations (
 group_id uuid references public.friend_groups on delete cascade,
 user_id uuid references public.profiles on delete cascade,
 invited_by uuid not null references public.profiles on delete cascade,
 created_at timestamptz not null default now(),
 primary key(group_id,user_id)
);
create index group_member_invitations_user on private.group_member_invitations(user_id,created_at desc);
create index group_member_invitations_inviter on private.group_member_invitations(invited_by);
alter table private.group_member_invitations enable row level security;

create or replace function private.create_group(group_name text,group_emoji text,friend_ids uuid[]) returns uuid
 language plpgsql security definer set search_path='' as $$
declare new_id uuid; friend_id uuid;
begin
 if auth.uid() is null then raise exception 'authentication required'; end if;
 if coalesce(cardinality(friend_ids),0)>29 then raise exception 'member limit'; end if;
 perform public.ensure_profile();
 perform 1 from public.profiles where id=auth.uid() for no key update;
 if (select count(*) from public.group_memberships where user_id=auth.uid())>=20 then raise exception 'group limit'; end if;
 foreach friend_id in array coalesce(friend_ids,'{}'::uuid[]) loop
  if not exists(select 1 from public.friendships where user_a=least(auth.uid(),friend_id) and user_b=greatest(auth.uid(),friend_id))
   or not public.can_read(friend_id) then raise exception 'friend required'; end if;
 end loop;

 insert into public.friend_groups(name,emoji,owner_id) values(trim(group_name),group_emoji,auth.uid()) returning id into new_id;
 insert into public.group_memberships(group_id,user_id) values(new_id,auth.uid());
 foreach friend_id in array coalesce(friend_ids,'{}'::uuid[]) loop
  insert into private.group_member_invitations(group_id,user_id,invited_by) values(new_id,friend_id,auth.uid()) on conflict do nothing;
 end loop;
 return new_id;
end; $$;

-- Only invitations from a current member who is still a friend, to a group without a blocked member, are offered.
create function private.group_invitations() returns table(group_id uuid,name text,emoji text,invited_by uuid,inviter_name text,inviter_avatar integer,member_count bigint)
 language sql stable security definer set search_path='' as $$
 select g.id,g.name,g.emoji,i.invited_by,p.display_name,p.avatar,(select count(*) from public.group_memberships m where m.group_id=g.id)
 from private.group_member_invitations i
 join public.friend_groups g on g.id=i.group_id
 join public.profiles p on p.id=i.invited_by
 where i.user_id=auth.uid()
  and not exists(select 1 from public.group_memberships m where m.group_id=i.group_id and m.user_id=auth.uid())
  and exists(select 1 from public.group_memberships m where m.group_id=i.group_id and m.user_id=i.invited_by)
  and exists(select 1 from public.friendships where user_a=least(auth.uid(),i.invited_by) and user_b=greatest(auth.uid(),i.invited_by))
  and not exists(select 1 from public.group_memberships m join public.blocks b on
   (b.user_id=auth.uid() and b.target_id=m.user_id) or (b.target_id=auth.uid() and b.user_id=m.user_id) where m.group_id=i.group_id)
 order by i.created_at desc;
$$;
create function public.group_invitations() returns table(group_id uuid,name text,emoji text,invited_by uuid,inviter_name text,inviter_avatar integer,member_count bigint)
 language sql stable security invoker set search_path='' as $$ select * from private.group_invitations(); $$;

-- Returns false when the invitation can no longer be honoured; declining always succeeds.
create function private.respond_group_invitation(target_group uuid,accept boolean) returns boolean
 language plpgsql security definer set search_path='' as $$
declare inviter uuid;
begin
 if auth.uid() is null then raise exception 'authentication required'; end if;
 perform 1 from public.friend_groups where id=target_group for update;
 select invited_by into inviter from private.group_member_invitations where group_id=target_group and user_id=auth.uid() for update;
 if inviter is null then return false; end if;
 if not coalesce(accept,false) then
  delete from private.group_member_invitations where group_id=target_group and user_id=auth.uid(); return true;
 end if;
 if not exists(select 1 from public.group_memberships where group_id=target_group and user_id=inviter)
  or not exists(select 1 from public.friendships where user_a=least(auth.uid(),inviter) and user_b=greatest(auth.uid(),inviter))
  or exists(select 1 from public.group_memberships m join public.blocks b on
   (b.user_id=auth.uid() and b.target_id=m.user_id) or (b.target_id=auth.uid() and b.user_id=m.user_id) where m.group_id=target_group)
  or exists(select 1 from public.group_memberships where group_id=target_group and user_id=auth.uid()) then
  delete from private.group_member_invitations where group_id=target_group and user_id=auth.uid(); return false;
 end if;
 -- Quota failures keep the invitation so it can be accepted after leaving another group.
 if (select count(*) from public.group_memberships where group_id=target_group)>=30 then return false; end if;
 perform public.ensure_profile();
 perform 1 from public.profiles where id=auth.uid() for no key update;
 if (select count(*) from public.group_memberships where user_id=auth.uid())>=20 then return false; end if;
 insert into public.group_memberships(group_id,user_id) values(target_group,auth.uid());
 delete from private.group_member_invitations where group_id=target_group and user_id=auth.uid();
 return true;
end; $$;
create function public.respond_group_invitation(target_group uuid,accept boolean) returns boolean
 language sql security invoker set search_path='' as $$ select private.respond_group_invitation(target_group,accept); $$;

-- Leaving withdraws invitations the member sent and any left over for them.
create or replace function private.leave_group(target_group uuid) returns void language plpgsql security definer set search_path='' as $$
declare next_owner uuid;
begin
 if not private.is_group_member(target_group) then raise exception 'membership required'; end if;
 perform 1 from public.friend_groups where id=target_group for update;
 delete from public.group_memberships where group_id=target_group and user_id=auth.uid();
 delete from private.group_invites where group_id=target_group and owner_id=auth.uid();
 delete from private.group_member_invitations where group_id=target_group and (invited_by=auth.uid() or user_id=auth.uid());
 select user_id into next_owner from public.group_memberships where group_id=target_group order by joined_at,user_id limit 1;
 if next_owner is null then delete from public.friend_groups where id=target_group;
 else update public.friend_groups set owner_id=next_owner where id=target_group and owner_id=auth.uid(); end if;
end; $$;

revoke all on private.group_member_invitations from public,anon,authenticated;
revoke all on function private.group_invitations(),private.respond_group_invitation(uuid,boolean) from public,anon,authenticated;
grant execute on function private.group_invitations(),private.respond_group_invitation(uuid,boolean) to authenticated;
revoke all on function public.group_invitations(),public.respond_group_invitation(uuid,boolean) from public,anon;
grant execute on function public.group_invitations(),public.respond_group_invitation(uuid,boolean) to authenticated;

commit;
