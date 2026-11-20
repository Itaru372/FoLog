begin;

-- Deploy after 20261120121409_group_custom_emojis.sql.
create function public.supports_custom_group_emoji() returns boolean
language sql stable security invoker set search_path = '' as $$
  select true;
$$;
revoke all on function public.supports_custom_group_emoji() from public, anon;
grant execute on function public.supports_custom_group_emoji() to authenticated;

commit;
