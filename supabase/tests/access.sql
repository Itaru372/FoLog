-- Disposable fixtures live only inside this transaction. No real-user data is touched.
begin;
insert into auth.users(id,aud,role) values
 ('10000000-0000-0000-0000-000000000001','authenticated','authenticated'),
 ('10000000-0000-0000-0000-000000000002','authenticated','authenticated'),
 ('10000000-0000-0000-0000-000000000003','authenticated','authenticated');
insert into public.profiles(id,display_name) values
 ('10000000-0000-0000-0000-000000000001','fixture_a'),
 ('10000000-0000-0000-0000-000000000002','fixture_b'),
 ('10000000-0000-0000-0000-000000000003','fixture_stranger');
insert into public.friendships values('10000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000002');
insert into public.shared_cards values
 ('20000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001',60,'math',now()),
 ('20000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000002',120,'english',now()),
 ('20000000-0000-0000-0000-000000000003','10000000-0000-0000-0000-000000000003',180,'unknown',now());
select set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000001',true);
set local role authenticated;
do $$ begin
 if (select count(*) from public.profiles) <> 2 then raise exception 'stranger profiles exposed'; end if;
 if (select count(*) from public.shared_cards) <> 2 then raise exception 'stranger cards exposed'; end if;
 if (select count(*) from public.friend_list()) <> 1 then raise exception 'friend list incorrect'; end if;
 begin
  insert into public.shared_cards values(gen_random_uuid(),'10000000-0000-0000-0000-000000000003',60,'math',now());
  raise exception 'forged card owner accepted';
 exception when insufficient_privilege then null; end;
 begin
  update public.profiles set id='10000000-0000-0000-0000-000000000003' where id=auth.uid();
  raise exception 'profile owner changed';
 exception when insufficient_privilege then null; end;
 begin
  insert into public.friendships values('10000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000003');
  raise exception 'friend relation forged';
 exception when insufficient_privilege then null; end;
 perform public.set_presence(true);
 if (select count(*) from public.focus_presence) <> 1 then raise exception 'presence failed'; end if;
 perform public.set_presence(false);
 if (select count(*) from public.focus_presence) <> 0 then raise exception 'presence stop failed'; end if;
 if public.redeem_invite('invalid') then raise exception 'invalid invite accepted'; end if;
 insert into public.reports(reporter_id,target_id,reason) values(auth.uid(),'10000000-0000-0000-0000-000000000002','fixture');
 begin
  insert into public.reports(reporter_id,target_id,reason) values(auth.uid(),'10000000-0000-0000-0000-000000000002','fixture')
   on conflict(id) do update set reason=excluded.reason;
  raise exception 'report upsert accepted';
 exception when insufficient_privilege then null; end;
 begin
  insert into public.reports(reporter_id,target_id,reason) values(auth.uid(),'10000000-0000-0000-0000-000000000003','fixture');
  raise exception 'report on a stranger accepted';
 exception when insufficient_privilege then null; end;
 perform public.block_friend('10000000-0000-0000-0000-000000000002');
 if (select count(*) from public.shared_cards) <> 1 then raise exception 'blocked card exposed'; end if;
 if (select count(*) from public.friend_list()) <> 0 then raise exception 'blocked friend exposed'; end if;
end $$;
reset role;
select set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000002',true);
set local role authenticated;
do $$ begin
 if public.can_read('10000000-0000-0000-0000-000000000001') then raise exception 'reverse block bypass'; end if;
 if exists(select 1 from public.blocked_list()) then raise exception 'block listed for the blocked person'; end if;
 perform public.unblock_user('10000000-0000-0000-0000-000000000001');
 if public.can_read('10000000-0000-0000-0000-000000000001') then raise exception 'block lifted by the blocked person'; end if;
end $$;
reset role;
insert into public.friendships values('10000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000002');
select set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000001',true);
set local role authenticated;
do $$ begin
 if (select count(*) from public.blocked_list() where id='10000000-0000-0000-0000-000000000002' and display_name='fixture_b')<>1 then raise exception 'own block not listed'; end if;
 if public.can_read('10000000-0000-0000-0000-000000000002') then raise exception 'block ignored'; end if;
 perform public.unblock_user('10000000-0000-0000-0000-000000000002');
 if exists(select 1 from public.blocked_list()) then raise exception 'unblock failed'; end if;
 if not public.can_read('10000000-0000-0000-0000-000000000002') then raise exception 'unblocked friend still hidden'; end if;
end $$;
reset role;
set local role anon;
do $$ begin
 begin
  perform public.blocked_list(); raise exception 'anonymous block list';
 exception when insufficient_privilege then null; end;
 begin
  perform public.has_shared_log('abcdef12-34ab-4567-8def-123456789abc');
  raise exception 'anonymous legacy share lookup';
 exception when insufficient_privilege then null; end;
end $$;
reset role;

-- The two card formats can coexist under different accounts for the same log.
-- The hashed fixture is the output of the app's ShareIdentity for account 3 and this log.
insert into public.shared_cards values
 ('abcdef12-34ab-4567-8def-123456789abc','10000000-0000-0000-0000-000000000001',60,'math',now()),
 ('a7781553-6154-8d84-a7cf-af0838bd0051','10000000-0000-0000-0000-000000000003',60,'math',now());
set local role authenticated;
do $$ begin
 if not public.has_shared_log('abcdef12-34ab-4567-8def-123456789abc') then raise exception 'legacy card overlooked'; end if;
 delete from public.shared_cards where id = 'abcdef12-34ab-4567-8def-123456789abc';
 if exists (select from public.shared_cards where id = 'a7781553-6154-8d84-a7cf-af0838bd0051') then
  raise exception 'other account card visible through RLS';
 end if;
 if not public.has_shared_log('abcdef12-34ab-4567-8def-123456789abc') then raise exception 'other account share overlooked'; end if;
 if public.has_shared_log('abcdef12-34ab-4567-8def-123456789abd') then raise exception 'unrelated share matched'; end if;
end $$;
reset role;
select set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000003',true);
set local role authenticated;
delete from public.shared_cards where id = 'a7781553-6154-8d84-a7cf-af0838bd0051';
do $$ begin
 if public.has_shared_log('abcdef12-34ab-4567-8def-123456789abc') then raise exception 'withdrawn share still matched'; end if;
end $$;
reset role;
rollback;
select 'RLS isolation, owner spoofing, invite, presence, block, unblock, and legacy share lookup passed' as result;
