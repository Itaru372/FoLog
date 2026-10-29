begin;

create or replace function private.create_group(group_name text,group_emoji text,friend_ids uuid[]) returns uuid
 language plpgsql security definer set search_path='' as $$
declare new_id uuid; friend_id uuid;
begin
 if auth.uid() is null then raise exception 'authentication required'; end if;
 if coalesce(cardinality(friend_ids),0)>29 then raise exception 'member limit'; end if;
 perform public.ensure_profile();

 -- Serialize every affected user's quota in a consistent order, including the caller.
 -- Count in later statements so READ COMMITTED sees changes committed while waiting.
 perform 1 from public.profiles p
 where p.id=auth.uid() or p.id=any(coalesce(friend_ids,'{}'::uuid[]))
 order by p.id for update;
 if (select count(*) from public.group_memberships where user_id=auth.uid())>=20 then raise exception 'group limit'; end if;
 foreach friend_id in array coalesce(friend_ids,'{}'::uuid[]) loop
  if not exists(select 1 from public.friendships where user_a=least(auth.uid(),friend_id) and user_b=greatest(auth.uid(),friend_id))
   or not public.can_read(friend_id) then raise exception 'friend required'; end if;
  if (select count(*) from public.group_memberships where user_id=friend_id)>=20 then raise exception 'group limit'; end if;
 end loop;

 -- Validate the entire request before inserting, preserving duplicate-ID behavior.
 insert into public.friend_groups(name,emoji,owner_id) values(trim(group_name),group_emoji,auth.uid()) returning id into new_id;
 insert into public.group_memberships(group_id,user_id) values(new_id,auth.uid());
 foreach friend_id in array coalesce(friend_ids,'{}'::uuid[]) loop
  insert into public.group_memberships(group_id,user_id) values(new_id,friend_id) on conflict do nothing;
 end loop;
 return new_id;
end; $$;

commit;
