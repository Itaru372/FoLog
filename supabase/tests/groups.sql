begin;
insert into auth.users(id,aud,role) values
 ('11000000-0000-0000-0000-000000000001','authenticated','authenticated'),
 ('11000000-0000-0000-0000-000000000002','authenticated','authenticated'),
 ('11000000-0000-0000-0000-000000000003','authenticated','authenticated'),
 ('11000000-0000-0000-0000-000000000004','authenticated','authenticated');
insert into public.profiles(id,display_name) values
 ('11000000-0000-0000-0000-000000000001','group_fixture_a'),
 ('11000000-0000-0000-0000-000000000002','group_fixture_b'),
 ('11000000-0000-0000-0000-000000000003','group_fixture_joiner'),
 ('11000000-0000-0000-0000-000000000004','group_fixture_stranger');
insert into public.friendships values('11000000-0000-0000-0000-000000000001','11000000-0000-0000-0000-000000000002');
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000001',true);
set local role authenticated;
do $$ declare g uuid; extra uuid; bad text; code text; begin
 foreach bad in array array['',' ','abc','1','あ','🌱📚🌙📐','🌱a'] loop
  begin
   perform public.create_group('invalid emoji',bad,'{}'::uuid[]);
   raise exception 'invalid emoji accepted: %', bad;
  exception when check_violation then null; end;
 end loop;
 foreach bad in array array['🌱📚','📐👩‍💻🌙','🫶','✏️','🔤','🧋','🇯🇵','👍🏽','👩‍💻','1️⃣'] loop
  extra:=public.create_group('emoji check',bad,'{}'::uuid[]);
  perform public.leave_group(extra);
 end loop;
 g:=public.create_group('放課後','🫶',array['11000000-0000-0000-0000-000000000002'::uuid]);
 perform set_config('test.group',g::text,true);
 if (select count(*) from public.group_list())<>1 then raise exception 'missing group'; end if;
 if (select count(*) from public.group_members(g))<>1 then raise exception 'invitee added without consent'; end if;
 begin
  perform public.create_group('forged','🌱',array['11000000-0000-0000-0000-000000000004'::uuid]);
  raise exception 'stranger added';
 exception when raise_exception then if SQLERRM='stranger added' then raise; end if; end;
 perform public.set_activity_presence('reading');
 if not exists(select 1 from public.focus_presence where user_id=auth.uid() and activity='reading') then raise exception 'activity missing'; end if;
 perform public.set_activity_presence(null);
 if exists(select 1 from public.focus_presence where user_id=auth.uid()) then raise exception 'activity retained'; end if;
 code:=public.create_group_invite(g); perform set_config('test.invite',code,true);
end; $$;
reset role;
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000002',true);
set local role authenticated;
do $$ declare g uuid:=current_setting('test.group')::uuid; begin
 if exists(select 1 from public.group_list()) then raise exception 'pending group listed'; end if;
 if (select count(*) from public.group_invitations() where group_id=g)<>1 then raise exception 'invitation missing'; end if;
 if not public.respond_group_invitation(g,true) then raise exception 'accept failed'; end if;
 if (select count(*) from public.group_members(g))<>2 then raise exception 'missing members'; end if;
 if exists(select 1 from public.group_invitations()) then raise exception 'accepted invitation retained'; end if;
end $$;
reset role;
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000004',true);
set local role authenticated;
do $$ begin
 if exists(select 1 from public.group_list()) then raise exception 'stranger group exposed'; end if;
 if exists(select 1 from public.group_invitations()) then raise exception 'stranger invitation exposed'; end if;
 if public.respond_group_invitation(current_setting('test.group')::uuid,true) then raise exception 'uninvited accept'; end if;
 if exists(select 1 from public.group_members(current_setting('test.group')::uuid)) then raise exception 'stranger members exposed'; end if;
 begin
  perform public.create_group_invite(current_setting('test.group')::uuid); raise exception 'stranger invite minted';
 exception when raise_exception then if SQLERRM='stranger invite minted' then raise; end if; end;
 begin
  insert into public.group_memberships(group_id,user_id) values(current_setting('test.group')::uuid,auth.uid());
  raise exception 'membership forged';
 exception when insufficient_privilege then null; end;
end; $$;
reset role;
update private.group_invites set expires_at=now()-interval '1 second' where code=current_setting('test.invite');
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000003',true);
set local role authenticated;
do $$ begin
 if public.redeem_group_invite(current_setting('test.invite')) then raise exception 'expired invite accepted'; end if;
end $$;
reset role;
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000001',true);
set local role authenticated;
select set_config('test.invite',public.create_group_invite(current_setting('test.group')::uuid),true);
reset role;
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000003',true);
set local role authenticated;
do $$ declare g uuid:=current_setting('test.group')::uuid; begin
 if not public.redeem_group_invite(current_setting('test.invite')) then raise exception 'join failed'; end if;
 if public.redeem_group_invite(current_setting('test.invite')) then raise exception 'replay accepted'; end if;
 if (select count(*) from public.group_members(g))<>3 then raise exception 'group count'; end if;
 if (select count(*) from public.friend_list())<>0 then raise exception 'implicit friendship'; end if;
 perform public.block_friend('11000000-0000-0000-0000-000000000001');
 if exists(select 1 from public.group_members(g) where id='11000000-0000-0000-0000-000000000001') then raise exception 'blocked member exposed'; end if;
 perform public.leave_group(g);
 if exists(select 1 from public.group_list()) then raise exception 'left group visible'; end if;
end; $$;
reset role;
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000001',true);
set local role authenticated;
do $$ declare g uuid:=current_setting('test.group')::uuid; begin
 perform public.leave_group(g);
 if exists(select 1 from public.group_list()) then raise exception 'owner left visible'; end if;
end; $$;
reset role;
select set_config('request.jwt.claim.sub','11000000-0000-0000-0000-000000000002',true);
set local role authenticated;
do $$ declare g uuid:=current_setting('test.group')::uuid; begin
 if not exists(select 1 from public.group_list() where owner_id=auth.uid()) then raise exception 'owner not transferred'; end if;
 perform public.leave_group(g);
 if exists(select 1 from public.group_list()) then raise exception 'empty group retained'; end if;
end; $$;
reset role;
rollback;
select 'group membership, stranger isolation, invite replay, activity, blocking, and leave passed' as result;
