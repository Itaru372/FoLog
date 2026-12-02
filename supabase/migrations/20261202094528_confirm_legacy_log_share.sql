-- Old clients left no complete local record of the accounts that shared a log.
-- Check whether deletion is safe without returning a card or its owner's identity.
create function private.has_shared_log(target_log uuid) returns boolean
language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not exists (select 1 from public.profiles where id = auth.uid()) then
  raise exception 'authentication required' using errcode = '42501';
 end if;
 if target_log is null or (get_byte(uuid_send(target_log), 6) >> 4) <> 4 then
  raise exception 'invalid log ID' using errcode = '22023';
 end if;

 -- The original card ID was the local log UUID.
 if exists (select 1 from public.shared_cards where id = target_log) then return true; end if;

 -- Match ShareIdentity in the app for each account that has shared cards.
 return exists (
  select 1
  from (select distinct user_id from public.shared_cards) as owner
  cross join lateral (
   select substr(sha256(convert_to('FoLog shared card ' ||
    upper(owner.user_id::text) || '/' || upper(target_log::text), 'UTF8')), 1, 16) as bytes
  ) as hash
  join public.shared_cards as card on card.user_id = owner.user_id and card.id = encode(
   set_byte(set_byte(hash.bytes, 6, (get_byte(hash.bytes, 6) & 15) | 128),
    8, (get_byte(hash.bytes, 8) & 63) | 128), 'hex')::uuid
 );
end $$;

create function public.has_shared_log(target_log uuid) returns boolean
language sql stable security invoker set search_path='' as $$
 select private.has_shared_log(target_log);
$$;

revoke all on function private.has_shared_log(uuid), public.has_shared_log(uuid) from public, anon, authenticated;
grant execute on function private.has_shared_log(uuid), public.has_shared_log(uuid) to authenticated;
