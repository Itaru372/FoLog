begin;

-- A blocked person is hidden by can_read, so the blocker needs a definer view of their own list to undo it.
create function private.blocked_list() returns table(id uuid,display_name text,avatar integer)
 language sql stable security definer set search_path='' as $$
 select p.id,p.display_name,p.avatar
 from public.blocks b join public.profiles p on p.id=b.target_id
 where b.user_id=auth.uid() order by p.display_name,p.id;
$$;
create function public.blocked_list() returns table(id uuid,display_name text,avatar integer)
 language sql stable security invoker set search_path='' as $$ select * from private.blocked_list(); $$;

-- Only the caller's own block is removed. A friendship ended by the block stays ended until a new invite.
create function private.unblock_user(target uuid) returns void
 language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'authentication required'; end if;
 delete from public.blocks b where b.user_id=auth.uid() and b.target_id=target;
end; $$;
create function public.unblock_user(target uuid) returns void
 language sql security invoker set search_path='' as $$ select private.unblock_user(target); $$;

revoke all on function private.blocked_list(),private.unblock_user(uuid) from public,anon,authenticated;
grant execute on function private.blocked_list(),private.unblock_user(uuid) to authenticated;
revoke all on function public.blocked_list(),public.unblock_user(uuid) from public,anon;
grant execute on function public.blocked_list(),public.unblock_user(uuid) to authenticated;

commit;
