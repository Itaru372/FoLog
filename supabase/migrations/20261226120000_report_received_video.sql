begin;

-- Keep only the identifiers needed to verify a report after delivery data is purged.
create table private.video_report_receipts (
  share_id uuid not null,
  recipient_id uuid not null references public.profiles on delete cascade,
  sender_id uuid not null references public.profiles on delete cascade,
  primary key (share_id, recipient_id, sender_id)
);
create index video_report_receipts_recipient on private.video_report_receipts (recipient_id);
create index video_report_receipts_sender on private.video_report_receipts (sender_id);

revoke all on private.video_report_receipts from public, anon, authenticated;

-- The app saves the clip before confirming receipt. Record eligibility when
-- download is first authorized so failed confirmations don't strand local clips.
create function private.record_video_report_receipt() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into private.video_report_receipts (share_id, recipient_id, sender_id)
  values (new.id, new.recipient_id, new.sender_id)
  on conflict do nothing;
  return new;
end;
$$;

revoke all on function private.record_video_report_receipt() from public, anon, authenticated;

create trigger video_shares_record_report_receipt
after update of download_attempts, received_at on public.video_shares
for each row
when ((old.download_attempts = 0 and new.download_attempts > 0)
      or (old.received_at is null and new.received_at is not null))
execute function private.record_video_report_receipt();

insert into private.video_report_receipts (share_id, recipient_id, sender_id)
select id, recipient_id, sender_id
from public.video_shares
where download_attempts > 0 or received_at is not null;

alter table public.reports add column video_share_id uuid;
create unique index reports_one_open_video_report
  on public.reports (reporter_id, target_id, video_share_id)
  where video_share_id is not null and resolved_at is null;

create function public.report_video_share(share_id uuid, sender_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  reporter uuid := auth.uid();
begin
  if reporter is null or not (
    exists (
      select 1 from private.video_report_receipts r
      where r.share_id = $1 and r.recipient_id = reporter and r.sender_id = $2
    ) or exists (
      select 1 from public.video_shares s
      where s.id = $1 and s.recipient_id = reporter and s.sender_id = $2
        and s.committed_at is not null
    )
  ) then
    raise insufficient_privilege using message = 'video share cannot be reported';
  end if;

  insert into public.reports (reporter_id, target_id, video_share_id, reason)
  values (reporter, $2, $1, 'Video share: ' || upper($1::text))
  on conflict (reporter_id, target_id, video_share_id)
    where video_share_id is not null and resolved_at is null
  do nothing;
end;
$$;

revoke all on function public.report_video_share(uuid, uuid) from public, anon, authenticated;
grant execute on function public.report_video_share(uuid, uuid) to authenticated;

commit;
