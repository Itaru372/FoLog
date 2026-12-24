-- Disposable fixtures live only inside this transaction. No real-user data is touched.
begin;

insert into auth.users(id, aud, role) values
 ('41000000-0000-4000-8000-000000000001', 'authenticated', 'authenticated'),
 ('41000000-0000-4000-8000-000000000002', 'authenticated', 'authenticated'),
 ('41000000-0000-4000-8000-000000000003', 'authenticated', 'authenticated'),
 ('41000000-0000-4000-8000-000000000004', 'authenticated', 'authenticated');

insert into public.profiles(id, display_name) values
 ('41000000-0000-4000-8000-000000000001', 'alice'),
 ('41000000-0000-4000-8000-000000000002', 'bob'),
 ('41000000-0000-4000-8000-000000000003', 'group_only'),
 ('41000000-0000-4000-8000-000000000004', 'stranger');

insert into public.friendships values
 ('41000000-0000-4000-8000-000000000001', '41000000-0000-4000-8000-000000000002');

insert into public.friend_groups(id, name, emoji, owner_id) values
 ('42000000-0000-4000-8000-000000000001', 'study group', '📚', '41000000-0000-4000-8000-000000000001');
insert into public.group_memberships(group_id, user_id) values
 ('42000000-0000-4000-8000-000000000001', '41000000-0000-4000-8000-000000000001'),
 ('42000000-0000-4000-8000-000000000001', '41000000-0000-4000-8000-000000000003');

-- Bob and group_only register public keys.
select set_config('request.jwt.claim.sub', '41000000-0000-4000-8000-000000000002', true);
set local role authenticated;
select public.upsert_video_share_key('43000000-0000-4000-8000-000000000002', 'B' || repeat('b', 86));
reset role;

select set_config('request.jwt.claim.sub', '41000000-0000-4000-8000-000000000003', true);
set local role authenticated;
select public.upsert_video_share_key('43000000-0000-4000-8000-000000000003', 'B' || repeat('c', 86));
reset role;

-- Alice can read Bob's key, never group_only or stranger keys, and supports_video_shares is true.
select set_config('request.jwt.claim.sub', '41000000-0000-4000-8000-000000000001', true);
set local role authenticated;
do $$ begin
  if not public.supports_video_shares() then raise exception 'capability false'; end if;
  if (select count(*) from public.friend_video_share_key('41000000-0000-4000-8000-000000000002')) <> 1 then
    raise exception 'friend key missing';
  end if;
  if (select count(*) from public.friend_video_share_key('41000000-0000-4000-8000-000000000003')) <> 0 then
    raise exception 'group-only key exposed';
  end if;
  if (select count(*) from public.friend_video_share_key('41000000-0000-4000-8000-000000000004')) <> 0 then
    raise exception 'stranger key exposed';
  end if;
end $$;
reset role;

-- Service role creates and commits a share.
set local role service_role;
do $$ begin
  perform public.prepare_video_share(
    '41000000-0000-4000-8000-000000000001',
    '44000000-0000-4000-8000-000000000001',
    '41000000-0000-4000-8000-000000000002',
    '43000000-0000-4000-8000-000000000002',
    'B' || repeat('e', 86),
    1024,
    9500,
    'math'
  );
end $$;
reset role;

-- Recipient cannot see pending_upload.
select set_config('request.jwt.claim.sub', '41000000-0000-4000-8000-000000000002', true);
set local role authenticated;
do $$ begin
  if (select count(*) from public.incoming_video_shares()) <> 0 then
    raise exception 'pending upload leaked to recipient';
  end if;
end $$;
reset role;

-- Commit and verify recipient sees it, downloads, and confirms.
set local role service_role;
select public.commit_video_share('41000000-0000-4000-8000-000000000001', '44000000-0000-4000-8000-000000000001', 1024);
reset role;

select set_config('request.jwt.claim.sub', '41000000-0000-4000-8000-000000000002', true);
set local role authenticated;
do $$ begin
  if (select count(*) from public.incoming_video_shares()) <> 1 then
    raise exception 'available share missing for recipient';
  end if;
end $$;
reset role;

set local role service_role;
do $$ begin
  perform public.authorize_video_share_download('41000000-0000-4000-8000-000000000002', '44000000-0000-4000-8000-000000000001');
  perform public.confirm_video_share_received('41000000-0000-4000-8000-000000000002', '44000000-0000-4000-8000-000000000001');
  if (select status from public.video_shares where id = '44000000-0000-4000-8000-000000000001') <> 'consumed' then
    raise exception 'share not marked consumed';
  end if;
end $$;
reset role;

rollback;
select 'video_shares SQL smoke passed' as result;
