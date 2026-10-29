begin;
alter table public.focus_presence add column activity text not null default 'focusing'
 check(activity in ('study','work','reading','away','other','focusing','resting'));
create table public.friend_groups (
 id uuid primary key default gen_random_uuid(),
 name text not null check(char_length(trim(name)) between 1 and 30),
 emoji text not null check(emoji in ('🌱','📚','☀️','🎨','🚀','🎧')),
 owner_id uuid not null references public.profiles on delete cascade,
 created_at timestamptz not null default now()
);
create index groups_owner on public.friend_groups(owner_id);
create table public.group_memberships (
 group_id uuid references public.friend_groups on delete cascade,
 user_id uuid references public.profiles on delete cascade,
 joined_at timestamptz not null default now(), primary key(group_id,user_id)
);
create index memberships_user on public.group_memberships(user_id,group_id);
create table private.group_invites (
 code text primary key, group_id uuid not null references public.friend_groups on delete cascade,
 owner_id uuid not null references public.profiles on delete cascade,
 expires_at timestamptz not null default now()+interval '24 hours'
);
create index group_invites_group on private.group_invites(group_id);
create index group_invites_owner on private.group_invites(owner_id);
alter table public.friend_groups enable row level security;
alter table public.group_memberships enable row level security;
alter table private.group_invites enable row level security;

-- Definer helpers live outside the exposed schema. Every operation checks the caller.
create function private.is_group_member(target_group uuid) returns boolean
 language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and exists(select 1 from public.group_memberships where group_id=target_group and user_id=auth.uid());
$$;
create function private.social_can_read(target uuid) returns boolean
 language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and (target=auth.uid() or (
 (exists(select 1 from public.friendships where user_a=least(auth.uid(),target) and user_b=greatest(auth.uid(),target))
 or exists(select 1 from public.group_memberships a join public.group_memberships b using(group_id) where a.user_id=auth.uid() and b.user_id=target))
 and not exists(select 1 from public.blocks where (user_id=auth.uid() and target_id=target) or (user_id=target and target_id=auth.uid()))));
$$;
create or replace function public.can_read(target uuid) returns boolean language sql stable security invoker set search_path='' as $$
 select private.social_can_read(target);
$$;
create policy groups_read on public.friend_groups for select to authenticated using(private.is_group_member(id));
create policy members_read on public.group_memberships for select to authenticated using(private.is_group_member(group_id) and public.can_read(user_id));
grant select on public.friend_groups,public.group_memberships to authenticated;
revoke all on public.friend_groups,public.group_memberships from anon;

create function private.create_group(group_name text,group_emoji text,friend_ids uuid[]) returns uuid
 language plpgsql security definer set search_path='' as $$
declare new_id uuid; friend_id uuid;
begin
 if auth.uid() is null then raise exception 'authentication required'; end if;
 perform public.ensure_profile();
 perform 1 from public.profiles where id=auth.uid() for update;
 if (select count(*) from public.group_memberships where user_id=auth.uid()) >= 20 then raise exception 'group limit'; end if;
 if coalesce(array_length(friend_ids,1),0)>29 then raise exception 'member limit'; end if;
 insert into public.friend_groups(name,emoji,owner_id) values(trim(group_name),group_emoji,auth.uid()) returning id into new_id;
 insert into public.group_memberships(group_id,user_id) values(new_id,auth.uid());
 foreach friend_id in array coalesce(friend_ids,'{}'::uuid[]) loop
  if not exists(select 1 from public.friendships where user_a=least(auth.uid(),friend_id) and user_b=greatest(auth.uid(),friend_id))
   or not public.can_read(friend_id) then raise exception 'friend required'; end if;
  insert into public.group_memberships(group_id,user_id) values(new_id,friend_id) on conflict do nothing;
 end loop;
 return new_id;
end; $$;
create function public.create_group(group_name text,group_emoji text,friend_ids uuid[]) returns uuid
 language sql security invoker set search_path='' as $$ select private.create_group(group_name,group_emoji,friend_ids); $$;
create function public.group_list() returns table(id uuid,name text,emoji text,owner_id uuid,member_count bigint)
 language sql stable security invoker set search_path='' as $$
 select g.id,g.name,g.emoji,g.owner_id,(select count(*) from public.group_memberships m where m.group_id=g.id)
 from public.friend_groups g order by g.created_at desc;
$$;
create function public.group_members(target_group uuid) returns table(id uuid,display_name text,avatar integer,focusing boolean,activity text,expires_at timestamptz)
 language sql stable security invoker set search_path='' as $$
 select p.id,p.display_name,p.avatar,coalesce(pr.expires_at>now(),false),pr.activity,pr.expires_at
 from public.group_memberships m join public.profiles p on m.user_id=p.id left join public.focus_presence pr on pr.user_id=p.id
 where m.group_id=target_group order by p.display_name;
$$;
-- Only explicit friends appear in the friends tab; group membership does not silently add friends.
drop function public.friend_list();
create function public.friend_list() returns table(id uuid,display_name text,avatar integer,focusing boolean,activity text,expires_at timestamptz)
 language sql stable security invoker set search_path='' as $$
 select p.id,p.display_name,p.avatar,coalesce(pr.expires_at>now(),false),pr.activity,pr.expires_at
 from public.profiles p left join public.focus_presence pr on pr.user_id=p.id
 where p.id<>auth.uid() and exists(select 1 from public.friendships where user_a=least(auth.uid(),p.id) and user_b=greatest(auth.uid(),p.id))
 order by p.display_name;
$$;
create function private.set_activity_presence(activity_code text) returns void
 language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'authentication required'; end if;
 if activity_code is null then delete from public.focus_presence where user_id=auth.uid();
 else
  insert into public.focus_presence(user_id,expires_at,activity) values(auth.uid(),now()+interval '150 seconds',activity_code)
  on conflict(user_id) do update set expires_at=excluded.expires_at,activity=excluded.activity;
 end if;
end; $$;
create function public.set_activity_presence(activity_code text) returns void language sql security invoker set search_path='' as $$ select private.set_activity_presence(activity_code); $$;
create or replace function public.set_presence(is_focusing boolean) returns void language sql security invoker set search_path='' as $$
 select private.set_activity_presence(case when is_focusing then 'focusing' else null end);
$$;
create function private.create_group_invite(target_group uuid) returns text
 language plpgsql security definer set search_path='' as $$
declare token text;
begin
 if not private.is_group_member(target_group) then raise exception 'membership required'; end if;
 perform 1 from public.friend_groups where id=target_group for update;
 delete from private.group_invites where (group_id=target_group and owner_id=auth.uid()) or expires_at<now();
 token:=upper(substr(replace(gen_random_uuid()::text,'-',''),1,12));
 insert into private.group_invites(code,group_id,owner_id) values(token,target_group,auth.uid());
 return token;
end; $$;
create function public.create_group_invite(target_group uuid) returns text language sql security invoker set search_path='' as $$ select private.create_group_invite(target_group); $$;
create function private.redeem_group_invite(invite_code text) returns boolean
 language plpgsql security definer set search_path='' as $$
declare target uuid; inviter uuid; tries integer;
begin
 if auth.uid() is null then raise exception 'authentication required'; end if;
 insert into private.invite_attempts values(auth.uid(),now(),1) on conflict(user_id) do update
 set attempts=case when private.invite_attempts.window_start<now()-interval '1 minute' then 1 else private.invite_attempts.attempts+1 end,
 window_start=case when private.invite_attempts.window_start<now()-interval '1 minute' then now() else private.invite_attempts.window_start end returning attempts into tries;
 if tries>5 then return false; end if;
 select group_id,owner_id into target,inviter from private.group_invites where code=upper(trim(invite_code)) and expires_at>now() for update;
 if target is null then return false; end if;
 perform 1 from public.friend_groups where id=target for update;
 if not exists(select 1 from public.group_memberships where group_id=target and user_id=inviter) then return false; end if;
 if exists(select 1 from public.group_memberships m join public.blocks b on
  (b.user_id=auth.uid() and b.target_id=m.user_id) or (b.target_id=auth.uid() and b.user_id=m.user_id) where m.group_id=target) then return false; end if;
 if exists(select 1 from public.group_memberships where group_id=target and user_id=auth.uid()) then return false; end if;
 if (select count(*) from public.group_memberships where group_id=target)>=30 then return false; end if;
 perform public.ensure_profile();
 perform 1 from public.profiles where id=auth.uid() for update;
 if (select count(*) from public.group_memberships where user_id=auth.uid())>=20 then return false; end if;
 insert into public.group_memberships(group_id,user_id) values(target,auth.uid());
 delete from private.group_invites where code=upper(trim(invite_code)); return true;
end; $$;
create function public.redeem_group_invite(invite_code text) returns boolean language sql security invoker set search_path='' as $$ select private.redeem_group_invite(invite_code); $$;
create function private.leave_group(target_group uuid) returns void language plpgsql security definer set search_path='' as $$
declare next_owner uuid;
begin
 if not private.is_group_member(target_group) then raise exception 'membership required'; end if;
 perform 1 from public.friend_groups where id=target_group for update;
 delete from public.group_memberships where group_id=target_group and user_id=auth.uid();
 delete from private.group_invites where group_id=target_group and owner_id=auth.uid();
 select user_id into next_owner from public.group_memberships where group_id=target_group order by joined_at,user_id limit 1;
 if next_owner is null then delete from public.friend_groups where id=target_group;
 else update public.friend_groups set owner_id=next_owner where id=target_group and owner_id=auth.uid(); end if;
end; $$;
create function public.leave_group(target_group uuid) returns void language sql security invoker set search_path='' as $$ select private.leave_group(target_group); $$;

-- Explicit access to only the helpers used by invoker wrappers/policies, never the private tables.
grant usage on schema private to authenticated;
revoke all on all functions in schema private from public,anon,authenticated;
grant execute on function private.is_group_member(uuid),private.social_can_read(uuid),private.create_group(text,text,uuid[]),private.set_activity_presence(text),private.create_group_invite(uuid),private.redeem_group_invite(text),private.leave_group(uuid) to authenticated;
revoke execute on function public.create_group(text,text,uuid[]),public.group_list(),public.group_members(uuid),public.friend_list(),public.set_activity_presence(text),public.create_group_invite(uuid),public.redeem_group_invite(text),public.leave_group(uuid) from public,anon;
grant execute on function public.create_group(text,text,uuid[]),public.group_list(),public.group_members(uuid),public.friend_list(),public.set_activity_presence(text),public.create_group_invite(uuid),public.redeem_group_invite(text),public.leave_group(uuid) to authenticated;
commit;
