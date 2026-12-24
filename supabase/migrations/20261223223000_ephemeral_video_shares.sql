begin;

-- Ephemeral end-to-end encrypted 10-second video shares.
-- Clients encrypt on-device with P-256 ECDH + HKDF-SHA256 + AES-256-GCM and
-- upload ciphertext only via short-lived signed URLs issued by Edge Functions.

create table public.video_share_keys (
  user_id uuid primary key references public.profiles on delete cascade,
  key_id uuid not null,
  public_key text not null check (char_length(public_key) = 87 and public_key ~ '^B[A-Za-z0-9_-]{86}$'),
  algorithm text not null default 'P256-HKDF-SHA256-AES256GCM' check (algorithm = 'P256-HKDF-SHA256-AES256GCM'),
  updated_at timestamptz not null default now()
);

create table public.video_shares (
  id uuid primary key,
  sender_id uuid not null references public.profiles on delete cascade,
  recipient_id uuid not null references public.profiles on delete cascade,
  recipient_key_id uuid not null,
  ephemeral_public_key text not null check (char_length(ephemeral_public_key) = 87 and ephemeral_public_key ~ '^B[A-Za-z0-9_-]{86}$'),
  crypto_version smallint not null default 1 check (crypto_version = 1),
  storage_path text not null unique check (storage_path = sender_id::text || '/' || id::text || '.bin'),
  ciphertext_bytes integer not null check (ciphertext_bytes between 64 and 2097152),
  duration_ms integer not null check (duration_ms between 100 and 11000),
  subject text not null check (subject in ('math','english','japanese','science','social','programming','creative','other','unknown')),
  status text not null default 'pending_upload' check (status in ('pending_upload','available','consumed','cancelled','expired')),
  download_attempts integer not null default 0 check (download_attempts between 0 and 8),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  upload_expires_at timestamptz not null,
  upload_url_expires_at timestamptz not null,
  committed_at timestamptz,
  expires_at timestamptz not null,
  received_at timestamptz,
  cancelled_at timestamptz,
  last_cleanup_attempt_at timestamptz,
  storage_deleted_at timestamptz,
  check (sender_id <> recipient_id)
);

create index video_shares_recipient_active
  on public.video_shares (recipient_id, committed_at desc)
  where status = 'available' and storage_deleted_at is null;

create index video_shares_sender_created
  on public.video_shares (sender_id, created_at desc);

create index video_shares_cleanup_pending
  on public.video_shares (expires_at)
  where storage_deleted_at is null;

create index video_shares_cleanup_post_upload_url
  on public.video_shares (upload_url_expires_at, updated_at)
  where storage_deleted_at is null;

create index video_shares_tombstone_purge
  on public.video_shares (updated_at)
  where storage_deleted_at is not null;

-- Account-independent cleanup queue for shares deleted (e.g. ON DELETE CASCADE
-- during account deletion) before their signed upload URL expired.
create table private.video_share_orphan_cleanup (
  id uuid primary key,
  storage_path text not null unique,
  upload_url_expires_at timestamptz not null,
  last_cleanup_attempt_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index video_share_orphan_cleanup_ready
  on private.video_share_orphan_cleanup (upload_url_expires_at, updated_at);

-- Private Storage bucket (guarded so local PGlite tests without storage schema succeed).
-- No client-facing storage.objects policies are created; access is via signed URLs only.
do $$
begin
  if to_regclass('storage.buckets') is not null then
    insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
    values ('video-shares', 'video-shares', false, 2097152, array['application/octet-stream'])
    on conflict (id) do update
      set name = excluded.name,
          public = excluded.public,
          file_size_limit = excluded.file_size_limit,
          allowed_mime_types = excluded.allowed_mime_types;
  end if;
end;
$$;

-- Explicit friends only (never group-only co-members) with no block in either direction.
create function private.are_active_friends(user_1 uuid, user_2 uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select user_1 is not null
    and user_2 is not null
    and user_1 <> user_2
    and exists (
      select 1 from public.friendships f
      where f.user_a = least(user_1, user_2) and f.user_b = greatest(user_1, user_2)
    )
    and not exists (
      select 1 from public.blocks b
      where (b.user_id = user_1 and b.target_id = user_2)
         or (b.user_id = user_2 and b.target_id = user_1)
    );
$$;

create function private.is_active_friend(target uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.are_active_friends(auth.uid(), target);
$$;

create function private.cancel_video_shares_on_block() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.video_shares
     set status = 'cancelled',
         cancelled_at = coalesce(cancelled_at, now()),
         updated_at = now()
   where status in ('pending_upload', 'available')
     and (
       (sender_id = new.user_id and recipient_id = new.target_id)
       or (sender_id = new.target_id and recipient_id = new.user_id)
     );
  return new;
end;
$$;

create trigger video_shares_cancel_on_block
  after insert on public.blocks
  for each row execute function private.cancel_video_shares_on_block();

create function private.preserve_video_share_for_cleanup_on_delete() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if old.storage_deleted_at is null then
    insert into private.video_share_orphan_cleanup (
      id,
      storage_path,
      upload_url_expires_at,
      last_cleanup_attempt_at,
      created_at,
      updated_at
    ) values (
      old.id,
      old.storage_path,
      old.upload_url_expires_at,
      old.last_cleanup_attempt_at,
      now(),
      now()
    )
    on conflict (id) do update
      set storage_path = excluded.storage_path,
          upload_url_expires_at = greatest(
            private.video_share_orphan_cleanup.upload_url_expires_at,
            excluded.upload_url_expires_at
          ),
          last_cleanup_attempt_at = case
            when private.video_share_orphan_cleanup.last_cleanup_attempt_at is null then excluded.last_cleanup_attempt_at
            when excluded.last_cleanup_attempt_at is null then private.video_share_orphan_cleanup.last_cleanup_attempt_at
            else greatest(
              private.video_share_orphan_cleanup.last_cleanup_attempt_at,
              excluded.last_cleanup_attempt_at
            )
          end,
          updated_at = now();
  end if;
  return old;
end;
$$;

create trigger video_shares_preserve_cleanup_on_delete
  before delete on public.video_shares
  for each row execute function private.preserve_video_share_for_cleanup_on_delete();

create function private.upsert_video_share_key(p_key_id uuid, p_public_key text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;
  if p_key_id is null or (get_byte(uuid_send(p_key_id), 6) >> 4) <> 4 then
    raise exception 'invalid key id' using errcode = '22023';
  end if;
  if p_public_key is null or char_length(p_public_key) <> 87 or p_public_key !~ '^B[A-Za-z0-9_-]{86}$' then
    raise exception 'invalid public key' using errcode = '22023';
  end if;
  perform public.ensure_profile();
  insert into public.video_share_keys (user_id, key_id, public_key, algorithm, updated_at)
  values (auth.uid(), p_key_id, p_public_key, 'P256-HKDF-SHA256-AES256GCM', now())
  on conflict (user_id) do update
    set key_id = excluded.key_id,
        public_key = excluded.public_key,
        algorithm = excluded.algorithm,
        updated_at = now();
end;
$$;

create function private.prepare_video_share(
  p_sender_id uuid,
  p_share_id uuid,
  p_recipient_id uuid,
  p_recipient_key_id uuid,
  p_ephemeral_public_key text,
  p_ciphertext_bytes integer,
  p_duration_ms integer,
  p_subject text
) returns table(id uuid, storage_path text, upload_expires_at timestamptz, expires_at timestamptz)
language plpgsql security definer set search_path = '' as $$
declare
  v_recipient_key_id uuid;
  v_active_count integer;
  v_daily_count integer;
  v_inbox_count integer;
  v_storage_path text;
  v_upload_expires_at timestamptz;
  v_upload_url_expires_at timestamptz;
  v_expires_at timestamptz;
begin
  if p_sender_id is null or p_recipient_id is null or p_sender_id = p_recipient_id then
    raise exception 'invalid_participants' using errcode = '22023';
  end if;
  if p_share_id is null or (get_byte(uuid_send(p_share_id), 6) >> 4) <> 4 then
    raise exception 'invalid_share_id' using errcode = '22023';
  end if;
  if p_recipient_key_id is null or (get_byte(uuid_send(p_recipient_key_id), 6) >> 4) <> 4 then
    raise exception 'invalid_key_id' using errcode = '22023';
  end if;
  if p_ephemeral_public_key is null or char_length(p_ephemeral_public_key) <> 87 or p_ephemeral_public_key !~ '^B[A-Za-z0-9_-]{86}$' then
    raise exception 'invalid_ephemeral_key' using errcode = '22023';
  end if;
  if p_ciphertext_bytes is null or p_ciphertext_bytes < 64 or p_ciphertext_bytes > 2097152 then
    raise exception 'invalid_ciphertext_size' using errcode = '22023';
  end if;
  if p_duration_ms is null or p_duration_ms < 100 or p_duration_ms > 11000 then
    raise exception 'invalid_duration' using errcode = '22023';
  end if;
  if p_subject is null or p_subject not in ('math','english','japanese','science','social','programming','creative','other','unknown') then
    raise exception 'invalid_subject' using errcode = '22023';
  end if;

  -- Serialize concurrent quota checks for the sender without blocking key references.
  perform 1 from public.profiles where profiles.id = p_sender_id for no key update;
  if not found then
    raise exception 'not_friends' using errcode = 'P0001';
  end if;

  if not private.are_active_friends(p_sender_id, p_recipient_id) then
    raise exception 'not_friends' using errcode = 'P0001';
  end if;

  select k.key_id into v_recipient_key_id
    from public.video_share_keys k
   where k.user_id = p_recipient_id;
  if v_recipient_key_id is null then
    raise exception 'recipient_key_missing' using errcode = 'P0001';
  end if;
  if v_recipient_key_id <> p_recipient_key_id then
    raise exception 'recipient_key_mismatch' using errcode = 'P0001';
  end if;

  -- Expire stale rows belonging to this sender before evaluating active quotas.
  update public.video_shares s
     set status = 'expired',
         updated_at = now()
   where s.sender_id = p_sender_id
     and (
       (s.status = 'pending_upload' and s.upload_expires_at <= now())
       or (s.status = 'available' and s.expires_at <= now())
     );

  select count(*) into v_active_count
    from public.video_shares s
   where s.sender_id = p_sender_id
     and s.status in ('pending_upload', 'available');
  if v_active_count >= 5 then
    raise exception 'sender_active_limit' using errcode = 'P0001';
  end if;

  select count(*) into v_daily_count
    from public.video_shares s
   where s.sender_id = p_sender_id
     and s.created_at >= now() - interval '24 hours';
  if v_daily_count >= 20 then
    raise exception 'sender_daily_limit' using errcode = 'P0001';
  end if;

  select count(*) into v_inbox_count
    from public.video_shares s
   where s.recipient_id = p_recipient_id
     and s.status = 'available'
     and s.expires_at > now()
     and s.storage_deleted_at is null;
  if v_inbox_count >= 20 then
    raise exception 'recipient_inbox_limit' using errcode = 'P0001';
  end if;

  v_storage_path := p_sender_id::text || '/' || p_share_id::text || '.bin';
  v_upload_expires_at := now() + interval '15 minutes';
  -- Supabase signed upload URLs remain valid for 2 hours; keep 5 minutes of clock-skew margin.
  v_upload_url_expires_at := now() + interval '2 hours 5 minutes';
  v_expires_at := now() + interval '24 hours';

  insert into public.video_shares (
    id, sender_id, recipient_id, recipient_key_id, ephemeral_public_key,
    crypto_version, storage_path, ciphertext_bytes, duration_ms, subject,
    status, upload_expires_at, upload_url_expires_at, expires_at
  ) values (
    p_share_id, p_sender_id, p_recipient_id, p_recipient_key_id, p_ephemeral_public_key,
    1, v_storage_path, p_ciphertext_bytes, p_duration_ms, p_subject,
    'pending_upload', v_upload_expires_at, v_upload_url_expires_at, v_expires_at
  );

  return query select p_share_id, v_storage_path, v_upload_expires_at, v_expires_at;
end;
$$;

create function private.commit_video_share(
  p_sender_id uuid,
  p_share_id uuid,
  p_actual_size bigint
) returns table(id uuid, recipient_id uuid, committed_at timestamptz, expires_at timestamptz)
language plpgsql security definer set search_path = '' as $$
declare
  v_recipient_id uuid;
  v_row public.video_shares%rowtype;
  v_inbox_count integer;
  v_committed_at timestamptz;
  v_expires_at timestamptz;
begin
  select s.recipient_id into v_recipient_id
    from public.video_shares s
   where s.id = p_share_id
     and s.sender_id = p_sender_id;
  if v_recipient_id is null then
    raise exception 'share_not_found' using errcode = 'P0001';
  end if;

  -- Serialize concurrent commits targeting the same recipient before locking the share row.
  perform 1 from public.profiles where profiles.id = v_recipient_id for no key update;

  select * into v_row
    from public.video_shares s
   where s.id = p_share_id
   for update;
  if not found or v_row.sender_id <> p_sender_id or v_row.recipient_id <> v_recipient_id then
    raise exception 'share_not_found' using errcode = 'P0001';
  end if;
  if v_row.status <> 'pending_upload' then
    raise exception 'invalid_share_state' using errcode = 'P0001';
  end if;
  if v_row.upload_expires_at <= now() then
    raise exception 'upload_expired' using errcode = 'P0001';
  end if;
  if not private.are_active_friends(p_sender_id, v_row.recipient_id) then
    raise exception 'not_friends' using errcode = 'P0001';
  end if;
  if p_actual_size is null
     or p_actual_size <> v_row.ciphertext_bytes
     or p_actual_size < 64
     or p_actual_size > 2097152 then
    raise exception 'upload_size_mismatch' using errcode = 'P0001';
  end if;

  -- Expire stale available shares for this recipient before enforcing the inbox cap.
  update public.video_shares s
     set status = 'expired',
         updated_at = now()
   where s.recipient_id = v_row.recipient_id
     and s.status = 'available'
     and s.expires_at <= now();

  select count(*) into v_inbox_count
    from public.video_shares s
   where s.recipient_id = v_row.recipient_id
     and s.status = 'available'
     and s.expires_at > now()
     and s.storage_deleted_at is null;
  if v_inbox_count >= 20 then
    raise exception 'recipient_inbox_limit' using errcode = 'P0001';
  end if;

  v_committed_at := now();
  v_expires_at := v_committed_at + interval '24 hours';

  update public.video_shares s
     set status = 'available',
         committed_at = v_committed_at,
         expires_at = v_expires_at,
         updated_at = v_committed_at
   where s.id = p_share_id;

  return query select v_row.id, v_row.recipient_id, v_committed_at, v_expires_at;
end;
$$;

create function private.authorize_video_share_download(
  p_recipient_id uuid,
  p_share_id uuid
) returns table(
  id uuid,
  sender_id uuid,
  recipient_key_id uuid,
  ephemeral_public_key text,
  crypto_version smallint,
  storage_path text,
  ciphertext_bytes integer,
  duration_ms integer,
  subject text,
  committed_at timestamptz,
  expires_at timestamptz
)
language plpgsql security definer set search_path = '' as $$
declare
  v_row public.video_shares%rowtype;
begin
  select * into v_row
    from public.video_shares s
   where s.id = p_share_id
   for update;
  if not found or v_row.recipient_id <> p_recipient_id then
    raise exception 'share_not_found' using errcode = 'P0001';
  end if;
  if v_row.status <> 'available' or v_row.storage_deleted_at is not null then
    raise exception 'share_not_available' using errcode = 'P0001';
  end if;
  if v_row.expires_at <= now() then
    raise exception 'share_expired' using errcode = 'P0001';
  end if;
  if not private.are_active_friends(v_row.sender_id, p_recipient_id) then
    raise exception 'not_friends' using errcode = 'P0001';
  end if;
  if v_row.download_attempts >= 8 then
    raise exception 'download_limit_exceeded' using errcode = 'P0001';
  end if;

  update public.video_shares s
     set download_attempts = s.download_attempts + 1,
         updated_at = now()
   where s.id = p_share_id;

  return query
    select v_row.id,
           v_row.sender_id,
           v_row.recipient_key_id,
           v_row.ephemeral_public_key,
           v_row.crypto_version,
           v_row.storage_path,
           v_row.ciphertext_bytes,
           v_row.duration_ms,
           v_row.subject,
           v_row.committed_at,
           v_row.expires_at;
end;
$$;

create function private.confirm_video_share_received(
  p_recipient_id uuid,
  p_share_id uuid
) returns table(storage_path text, storage_deleted_at timestamptz, already_consumed boolean)
language plpgsql security definer set search_path = '' as $$
declare
  v_row public.video_shares%rowtype;
begin
  select * into v_row
    from public.video_shares s
   where s.id = p_share_id
   for update;
  if not found or v_row.recipient_id <> p_recipient_id then
    raise exception 'share_not_found' using errcode = 'P0001';
  end if;
  if v_row.status = 'consumed' then
    return query select v_row.storage_path, v_row.storage_deleted_at, true;
    return;
  end if;
  if v_row.status <> 'available' then
    raise exception 'share_not_available' using errcode = 'P0001';
  end if;

  update public.video_shares s
     set status = 'consumed',
         received_at = now(),
         updated_at = now()
   where s.id = p_share_id;

  return query select v_row.storage_path, v_row.storage_deleted_at, false;
end;
$$;

create function private.cancel_video_share(
  p_sender_id uuid,
  p_share_id uuid
) returns table(storage_path text, storage_deleted_at timestamptz, already_closed boolean)
language plpgsql security definer set search_path = '' as $$
declare
  v_row public.video_shares%rowtype;
begin
  select * into v_row
    from public.video_shares s
   where s.id = p_share_id
   for update;
  if not found or v_row.sender_id <> p_sender_id then
    raise exception 'share_not_found' using errcode = 'P0001';
  end if;
  if v_row.status in ('cancelled', 'expired', 'consumed') then
    return query select v_row.storage_path, v_row.storage_deleted_at, true;
    return;
  end if;

  update public.video_shares s
     set status = 'cancelled',
         cancelled_at = now(),
         updated_at = now()
   where s.id = p_share_id;

  return query select v_row.storage_path, v_row.storage_deleted_at, false;
end;
$$;

create function private.record_account_deletion_video_share_cleanup(
  p_user_id uuid,
  p_share_ids uuid[]
) returns integer
language plpgsql security definer set search_path = '' as $$
declare
  v_updated integer;
begin
  if p_user_id is null or p_share_ids is null or cardinality(p_share_ids) = 0 then
    return 0;
  end if;
  update public.video_shares s
     set status = case
           when s.status in ('pending_upload', 'available') then 'cancelled'
           else s.status
         end,
         cancelled_at = case
           when s.status in ('pending_upload', 'available') then coalesce(s.cancelled_at, now())
           else s.cancelled_at
         end,
         last_cleanup_attempt_at = now(),
         storage_deleted_at = case
           when s.upload_url_expires_at <= now() then coalesce(s.storage_deleted_at, now())
           else s.storage_deleted_at
         end,
         updated_at = now()
   where s.id = any(p_share_ids)
     and s.storage_deleted_at is null
     and (s.sender_id = p_user_id or s.recipient_id = p_user_id);
  get diagnostics v_updated = row_count;
  return v_updated;
end;
$$;

create function private.mark_video_shares_storage_deleted(p_share_ids uuid[]) returns integer
language plpgsql security definer set search_path = '' as $$
declare
  v_shares_updated integer;
  v_orphans_updated integer;
  v_orphans_deleted integer;
begin
  if p_share_ids is null or cardinality(p_share_ids) = 0 then
    return 0;
  end if;
  -- Record every removal attempt immediately so cleanup doesn't busy-spin,
  -- but only finalize storage_deleted_at after the signed upload URL expires.
  update public.video_shares s
     set last_cleanup_attempt_at = now(),
         storage_deleted_at = case
           when s.upload_url_expires_at <= now() then coalesce(s.storage_deleted_at, now())
           else s.storage_deleted_at
         end,
         updated_at = now()
   where s.id = any(p_share_ids)
     and s.status in ('consumed', 'cancelled', 'expired');
  get diagnostics v_shares_updated = row_count;

  update private.video_share_orphan_cleanup o
     set last_cleanup_attempt_at = now(),
         updated_at = now()
   where o.id = any(p_share_ids)
     and o.upload_url_expires_at > now();
  get diagnostics v_orphans_updated = row_count;

  delete from private.video_share_orphan_cleanup o
   where o.id = any(p_share_ids)
     and o.upload_url_expires_at <= now();
  get diagnostics v_orphans_deleted = row_count;

  return v_shares_updated + v_orphans_updated + v_orphans_deleted;
end;
$$;

create function private.claim_video_shares_for_cleanup(p_batch_limit integer default 100)
returns table(id uuid, storage_path text, status text)
language plpgsql security definer set search_path = '' as $$
declare
  v_limit integer := least(greatest(coalesce(p_batch_limit, 100), 1), 200);
begin
  update public.video_shares s
     set status = 'expired',
         updated_at = now()
   where (s.status = 'pending_upload' and s.upload_expires_at <= now())
      or (s.status = 'available' and s.expires_at <= now());

  delete from public.video_shares s
   where s.storage_deleted_at is not null
     and s.updated_at < now() - interval '7 days';

  return query
    select q.id, q.storage_path, q.status
      from (
        select s.id, s.storage_path, s.status, s.updated_at
          from public.video_shares s
         where s.status in ('consumed', 'cancelled', 'expired')
           and s.storage_deleted_at is null
           and (s.last_cleanup_attempt_at is null or s.upload_url_expires_at <= now())
        union all
        select o.id, o.storage_path, 'orphaned'::text as status, o.updated_at
          from private.video_share_orphan_cleanup o
         where o.last_cleanup_attempt_at is null
            or o.upload_url_expires_at <= now()
      ) q
     order by q.updated_at asc
     limit v_limit;
end;
$$;

create function private.video_share_object_size(p_path text) returns bigint
language plpgsql stable security definer set search_path = '' as $$
declare
  v_size bigint;
begin
  if p_path is null or to_regclass('storage.objects') is null then
    return null;
  end if;
  execute $q$
    select nullif(metadata->>'size', '')::bigint
      from storage.objects
     where bucket_id = 'video-shares'
       and name = $1
     limit 1
  $q$ into v_size using p_path;
  return v_size;
end;
$$;

-- Public SECURITY INVOKER wrappers for authenticated clients.
create function public.supports_video_shares() returns boolean
language sql stable security invoker set search_path = '' as $$
  select true;
$$;

create function public.upsert_video_share_key(p_key_id uuid, p_public_key text) returns void
language sql security invoker set search_path = '' as $$
  select private.upsert_video_share_key(p_key_id, p_public_key);
$$;

create function public.friend_video_share_key(target_friend uuid)
returns table(user_id uuid, key_id uuid, public_key text, algorithm text, updated_at timestamptz)
language sql stable security invoker set search_path = '' as $$
  select k.user_id, k.key_id, k.public_key, k.algorithm, k.updated_at
    from public.video_share_keys k
   where k.user_id = target_friend
     and private.is_active_friend(target_friend);
$$;

create function public.incoming_video_shares()
returns table(
  id uuid,
  sender_id uuid,
  sender_display_name text,
  sender_avatar integer,
  recipient_key_id uuid,
  ephemeral_public_key text,
  crypto_version smallint,
  ciphertext_bytes integer,
  duration_ms integer,
  subject text,
  committed_at timestamptz,
  expires_at timestamptz
)
language sql stable security invoker set search_path = '' as $$
  select s.id,
         s.sender_id,
         p.display_name,
         p.avatar,
         s.recipient_key_id,
         s.ephemeral_public_key,
         s.crypto_version,
         s.ciphertext_bytes,
         s.duration_ms,
         s.subject,
         s.committed_at,
         s.expires_at
    from public.video_shares s
    join public.profiles p on p.id = s.sender_id
   where s.recipient_id = (select auth.uid())
     and s.status = 'available'
     and s.expires_at > now()
     and s.storage_deleted_at is null
     and private.is_active_friend(s.sender_id)
   order by s.committed_at desc nulls last, s.created_at desc
   limit 50;
$$;

create function public.outgoing_video_shares()
returns table(
  id uuid,
  recipient_id uuid,
  recipient_display_name text,
  recipient_avatar integer,
  ciphertext_bytes integer,
  duration_ms integer,
  subject text,
  status text,
  created_at timestamptz,
  committed_at timestamptz,
  expires_at timestamptz
)
language sql stable security invoker set search_path = '' as $$
  select s.id,
         s.recipient_id,
         p.display_name,
         p.avatar,
         s.ciphertext_bytes,
         s.duration_ms,
         s.subject,
         s.status,
         s.created_at,
         s.committed_at,
         s.expires_at
    from public.video_shares s
    join public.profiles p on p.id = s.recipient_id
   where s.sender_id = (select auth.uid())
     and s.status in ('pending_upload', 'available')
     and s.expires_at > now()
     and s.storage_deleted_at is null
     and private.is_active_friend(s.recipient_id)
   order by s.created_at desc
   limit 50;
$$;

-- Public SECURITY INVOKER wrappers restricted to service_role (Edge Functions).
create function public.prepare_video_share(
  p_sender_id uuid,
  p_share_id uuid,
  p_recipient_id uuid,
  p_recipient_key_id uuid,
  p_ephemeral_public_key text,
  p_ciphertext_bytes integer,
  p_duration_ms integer,
  p_subject text
) returns table(id uuid, storage_path text, upload_expires_at timestamptz, expires_at timestamptz)
language sql security invoker set search_path = '' as $$
  select * from private.prepare_video_share(
    p_sender_id, p_share_id, p_recipient_id, p_recipient_key_id,
    p_ephemeral_public_key, p_ciphertext_bytes, p_duration_ms, p_subject
  );
$$;

create function public.commit_video_share(
  p_sender_id uuid,
  p_share_id uuid,
  p_actual_size bigint
) returns table(id uuid, recipient_id uuid, committed_at timestamptz, expires_at timestamptz)
language sql security invoker set search_path = '' as $$
  select * from private.commit_video_share(p_sender_id, p_share_id, p_actual_size);
$$;

create function public.authorize_video_share_download(
  p_recipient_id uuid,
  p_share_id uuid
) returns table(
  id uuid,
  sender_id uuid,
  recipient_key_id uuid,
  ephemeral_public_key text,
  crypto_version smallint,
  storage_path text,
  ciphertext_bytes integer,
  duration_ms integer,
  subject text,
  committed_at timestamptz,
  expires_at timestamptz
)
language sql security invoker set search_path = '' as $$
  select * from private.authorize_video_share_download(p_recipient_id, p_share_id);
$$;

create function public.confirm_video_share_received(
  p_recipient_id uuid,
  p_share_id uuid
) returns table(storage_path text, storage_deleted_at timestamptz, already_consumed boolean)
language sql security invoker set search_path = '' as $$
  select * from private.confirm_video_share_received(p_recipient_id, p_share_id);
$$;

create function public.cancel_video_share(
  p_sender_id uuid,
  p_share_id uuid
) returns table(storage_path text, storage_deleted_at timestamptz, already_closed boolean)
language sql security invoker set search_path = '' as $$
  select * from private.cancel_video_share(p_sender_id, p_share_id);
$$;

create function public.record_account_deletion_video_share_cleanup(
  p_user_id uuid,
  p_share_ids uuid[]
) returns integer
language sql security invoker set search_path = '' as $$
  select private.record_account_deletion_video_share_cleanup(p_user_id, p_share_ids);
$$;

create function public.mark_video_shares_storage_deleted(p_share_ids uuid[]) returns integer
language sql security invoker set search_path = '' as $$
  select private.mark_video_shares_storage_deleted(p_share_ids);
$$;

create function public.claim_video_shares_for_cleanup(p_batch_limit integer default 100)
returns table(id uuid, storage_path text, status text)
language sql security invoker set search_path = '' as $$
  select * from private.claim_video_shares_for_cleanup(p_batch_limit);
$$;

create function public.video_share_object_size(p_path text) returns bigint
language sql stable security invoker set search_path = '' as $$
  select private.video_share_object_size(p_path);
$$;

-- RLS and grants.
alter table public.video_share_keys enable row level security;
alter table public.video_shares enable row level security;

revoke all on table public.video_share_keys, public.video_shares from public, anon, authenticated;
grant select, insert, update, delete on table public.video_share_keys, public.video_shares to service_role;
grant select, insert, update, delete on table public.video_share_keys to authenticated;
grant select on table public.video_shares to authenticated;

create policy video_share_keys_read on public.video_share_keys
  for select to authenticated
  using (user_id = (select auth.uid()) or private.is_active_friend(user_id));

create policy video_share_keys_insert on public.video_share_keys
  for insert to authenticated
  with check (user_id = (select auth.uid()));

create policy video_share_keys_update on public.video_share_keys
  for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create policy video_share_keys_delete on public.video_share_keys
  for delete to authenticated
  using (user_id = (select auth.uid()));

create policy video_shares_read_sender on public.video_shares
  for select to authenticated
  using (
    sender_id = (select auth.uid())
    and status in ('pending_upload', 'available')
    and expires_at > now()
    and storage_deleted_at is null
    and private.is_active_friend(recipient_id)
  );

create policy video_shares_read_recipient on public.video_shares
  for select to authenticated
  using (
    recipient_id = (select auth.uid())
    and status = 'available'
    and expires_at > now()
    and storage_deleted_at is null
    and private.is_active_friend(sender_id)
  );

grant usage on schema private to service_role;

revoke all on table private.video_share_orphan_cleanup from public, anon, authenticated;
grant select, insert, update, delete on table private.video_share_orphan_cleanup to service_role;

revoke all on function
  private.are_active_friends(uuid, uuid),
  private.is_active_friend(uuid),
  private.cancel_video_shares_on_block(),
  private.preserve_video_share_for_cleanup_on_delete(),
  private.upsert_video_share_key(uuid, text),
  private.prepare_video_share(uuid, uuid, uuid, uuid, text, integer, integer, text),
  private.commit_video_share(uuid, uuid, bigint),
  private.authorize_video_share_download(uuid, uuid),
  private.confirm_video_share_received(uuid, uuid),
  private.cancel_video_share(uuid, uuid),
  private.record_account_deletion_video_share_cleanup(uuid, uuid[]),
  private.mark_video_shares_storage_deleted(uuid[]),
  private.claim_video_shares_for_cleanup(integer),
  private.video_share_object_size(text)
from public, anon, authenticated;

grant execute on function
  private.is_active_friend(uuid),
  private.upsert_video_share_key(uuid, text)
to authenticated;

grant execute on function
  private.prepare_video_share(uuid, uuid, uuid, uuid, text, integer, integer, text),
  private.commit_video_share(uuid, uuid, bigint),
  private.authorize_video_share_download(uuid, uuid),
  private.confirm_video_share_received(uuid, uuid),
  private.cancel_video_share(uuid, uuid),
  private.record_account_deletion_video_share_cleanup(uuid, uuid[]),
  private.mark_video_shares_storage_deleted(uuid[]),
  private.claim_video_shares_for_cleanup(integer),
  private.video_share_object_size(text)
to service_role;

revoke all on function
  public.supports_video_shares(),
  public.upsert_video_share_key(uuid, text),
  public.friend_video_share_key(uuid),
  public.incoming_video_shares(),
  public.outgoing_video_shares(),
  public.prepare_video_share(uuid, uuid, uuid, uuid, text, integer, integer, text),
  public.commit_video_share(uuid, uuid, bigint),
  public.authorize_video_share_download(uuid, uuid),
  public.confirm_video_share_received(uuid, uuid),
  public.cancel_video_share(uuid, uuid),
  public.record_account_deletion_video_share_cleanup(uuid, uuid[]),
  public.mark_video_shares_storage_deleted(uuid[]),
  public.claim_video_shares_for_cleanup(integer),
  public.video_share_object_size(text)
from public, anon, authenticated;

grant execute on function
  public.supports_video_shares(),
  public.upsert_video_share_key(uuid, text),
  public.friend_video_share_key(uuid),
  public.incoming_video_shares(),
  public.outgoing_video_shares()
to authenticated;

grant execute on function
  public.prepare_video_share(uuid, uuid, uuid, uuid, text, integer, integer, text),
  public.commit_video_share(uuid, uuid, bigint),
  public.authorize_video_share_download(uuid, uuid),
  public.confirm_video_share_received(uuid, uuid),
  public.cancel_video_share(uuid, uuid),
  public.record_account_deletion_video_share_cleanup(uuid, uuid[]),
  public.mark_video_shares_storage_deleted(uuid[]),
  public.claim_video_shares_for_cleanup(integer),
  public.video_share_object_size(text)
to service_role;

commit;

notify pgrst, 'reload schema';
