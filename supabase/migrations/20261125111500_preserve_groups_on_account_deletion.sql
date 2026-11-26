begin;

-- Auth user deletion cascades to profiles. Transfer ownership before the
-- profile's foreign key can delete a group that still has members.
create function private.transfer_groups_before_profile_delete() returns trigger
 language plpgsql security definer set search_path='' as $$
declare
 target_group uuid;
 next_owner uuid;
begin
 for target_group in
  select g.id from public.friend_groups g where g.owner_id=old.id order by g.id for update
 loop
  -- Membership changes use the same group row lock. Pick the same successor as leave_group.
  select m.user_id into next_owner from public.group_memberships m
   where m.group_id=target_group and m.user_id<>old.id
   order by m.joined_at,m.user_id limit 1;
  if next_owner is not null then
   update public.friend_groups set owner_id=next_owner where id=target_group;
  end if;
  -- The existing cascade drops empty groups and removes the deleted user's memberships and invitations.
 end loop;
 return old;
end; $$;

revoke all on function private.transfer_groups_before_profile_delete() from public,anon,authenticated;

create trigger transfer_groups_before_profile_delete
 before delete on public.profiles
 for each row execute function private.transfer_groups_before_profile_delete();

commit;
