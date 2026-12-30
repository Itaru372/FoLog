begin;
set local lock_timeout = '3s';
create table private.release_controls (
  singleton boolean primary key default true check (singleton),
  video_paused boolean not null default false
);
alter table private.release_controls enable row level security;
revoke all on private.release_controls from public, anon, authenticated, service_role;
insert into private.release_controls default values;

-- All three operations pass through this table, including requests from older apps.
create function private.guard_video_delivery() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' or new.download_attempts > old.download_attempts
     or (new.status = 'available' and old.status <> 'available') then
    if not exists (select 1 from private.release_controls where not video_paused) then
      raise exception 'video_delivery_paused' using errcode = 'P0001';
    end if;
  end if;
  return new;
end;
$$;
revoke all on function private.guard_video_delivery() from public, anon, authenticated, service_role;
create trigger guard_video_delivery before insert or update of status, download_attempts
on public.video_shares for each row execute function private.guard_video_delivery();

-- Send only the event type. The durable queues are the original tables.
create function private.signal_review() returns trigger
language plpgsql set search_path = '' as $$
begin
  perform pg_catalog.pg_notify('folog_review', tg_table_name);
  return new;
end;
$$;
revoke all on function private.signal_review() from public, anon, authenticated, service_role;
create trigger support_review after insert on public.support_inquiries
  for each row execute function private.signal_review();
create trigger report_review after insert on public.reports
  for each row execute function private.signal_review();
commit;
