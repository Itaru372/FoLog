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
 perform public.block_friend('10000000-0000-0000-0000-000000000002');
 if (select count(*) from public.shared_cards) <> 1 then raise exception 'blocked card exposed'; end if;
 if (select count(*) from public.friend_list()) <> 0 then raise exception 'blocked friend exposed'; end if;
end $$;
reset role;
select set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000002',true);
set local role authenticated;
do $$ begin
 if public.can_read('10000000-0000-0000-0000-000000000001') then raise exception 'reverse block bypass'; end if;
end $$;
reset role;
rollback;
select 'RLS isolation, owner spoofing, invite, presence, and bidirectional block passed' as result;
