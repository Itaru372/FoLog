-- A friend picked in create_group stays invisible to other members until they accept.
-- Disposable fixtures live only inside this transaction. No real-user data is touched.
begin;
insert into auth.users(id,aud,role) values
 ('12000000-0000-0000-0000-000000000001','authenticated','authenticated'),
 ('12000000-0000-0000-0000-000000000002','authenticated','authenticated'),
 ('12000000-0000-0000-0000-000000000003','authenticated','authenticated');
insert into public.profiles(id,display_name) values
 ('12000000-0000-0000-0000-000000000001','consent_creator'),
 ('12000000-0000-0000-0000-000000000002','consent_invitee'),
 ('12000000-0000-0000-0000-000000000003','consent_member');
-- Creator is friends with both; invitee and member have never met.
insert into public.friendships values
 ('12000000-0000-0000-0000-000000000001','12000000-0000-0000-0000-000000000002'),
 ('12000000-0000-0000-0000-000000000001','12000000-0000-0000-0000-000000000003');
insert into public.shared_cards values('22000000-0000-0000-0000-000000000002','12000000-0000-0000-0000-000000000002',600,'math',now());
insert into public.focus_presence(user_id,expires_at,activity) values('12000000-0000-0000-0000-000000000002',now()+interval '1 minute','study');

select set_config('request.jwt.claim.sub','12000000-0000-0000-0000-000000000001',true);
set local role authenticated;
do $$ declare g uuid; begin
 g:=public.create_group('consent','🌱',array['12000000-0000-0000-0000-000000000002','12000000-0000-0000-0000-000000000003']::uuid[]);
 perform set_config('test.group',g::text,true);
 perform set_config('test.declined',public.create_group('declined','🌱',array['12000000-0000-0000-0000-000000000002'::uuid])::text,true);
 perform set_config('test.withdrawn',public.create_group('withdrawn','🌱',array['12000000-0000-0000-0000-000000000002'::uuid])::text,true);
 if (select count(*) from public.group_members(g))<>1 then raise exception 'invitees added without consent'; end if;
 if (select member_count from public.group_list() where id=g)<>1 then raise exception 'pending counted as member'; end if;
end $$;
reset role;

select set_config('request.jwt.claim.sub','12000000-0000-0000-0000-000000000003',true);
set local role authenticated;
do $$ declare g uuid:=current_setting('test.group')::uuid; begin
 if not public.respond_group_invitation(g,true) then raise exception 'member accept failed'; end if;
 if exists(select 1 from public.profiles where id='12000000-0000-0000-0000-000000000002') then raise exception 'pending profile exposed'; end if;
 if exists(select 1 from public.shared_cards where user_id='12000000-0000-0000-0000-000000000002') then raise exception 'pending cards exposed'; end if;
 if exists(select 1 from public.focus_presence where user_id='12000000-0000-0000-0000-000000000002') then raise exception 'pending presence exposed'; end if;
 if exists(select 1 from public.group_memberships where user_id='12000000-0000-0000-0000-000000000002') then raise exception 'pending membership exposed'; end if;
 if (select count(*) from public.group_members(g))<>2 then raise exception 'member list'; end if;
 begin
  perform 1 from private.group_member_invitations; raise exception 'invitation table readable';
 exception when insufficient_privilege then null; end;
end $$;
reset role;

select set_config('request.jwt.claim.sub','12000000-0000-0000-0000-000000000002',true);
set local role authenticated;
do $$ declare g uuid:=current_setting('test.group')::uuid; begin
 if exists(select 1 from public.group_list()) then raise exception 'pending group listed'; end if;
 if exists(select 1 from public.group_members(g)) then raise exception 'pending invitee sees members'; end if;
 if exists(select 1 from public.profiles where id='12000000-0000-0000-0000-000000000003') then raise exception 'member exposed to invitee'; end if;
 begin
  perform public.create_group_invite(g); raise exception 'pending invitee minted invite';
 exception when raise_exception then if SQLERRM='pending invitee minted invite' then raise; end if; end;
 if (select count(*) from public.group_invitations())<>3 then raise exception 'invitations missing'; end if;
 if (select inviter_name from public.group_invitations() where group_id=g)<>'consent_creator' then raise exception 'inviter missing'; end if;
 if not public.respond_group_invitation(current_setting('test.declined')::uuid,false) then raise exception 'decline failed'; end if;
 if public.respond_group_invitation(current_setting('test.declined')::uuid,true) then raise exception 'declined invitation accepted'; end if;
end $$;
reset role;

select set_config('request.jwt.claim.sub','12000000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.leave_group(current_setting('test.withdrawn')::uuid);
reset role;

select set_config('request.jwt.claim.sub','12000000-0000-0000-0000-000000000002',true);
set local role authenticated;
do $$ declare g uuid:=current_setting('test.group')::uuid; begin
 if public.respond_group_invitation(current_setting('test.withdrawn')::uuid,true) then raise exception 'withdrawn invitation accepted'; end if;
 if (select count(*) from public.group_invitations())<>1 then raise exception 'stale invitations listed'; end if;
 if not public.respond_group_invitation(g,true) then raise exception 'invitee accept failed'; end if;
 if (select count(*) from public.group_members(g))<>3 then raise exception 'accepted invitee missing'; end if;
end $$;
reset role;

select set_config('request.jwt.claim.sub','12000000-0000-0000-0000-000000000003',true);
set local role authenticated;
do $$ begin
 if not exists(select 1 from public.profiles where id='12000000-0000-0000-0000-000000000002') then raise exception 'accepted profile hidden'; end if;
 if not exists(select 1 from public.shared_cards where user_id='12000000-0000-0000-0000-000000000002') then raise exception 'accepted cards hidden'; end if;
 if not exists(select 1 from public.focus_presence where user_id='12000000-0000-0000-0000-000000000002') then raise exception 'accepted presence hidden'; end if;
end $$;
reset role;

-- Invitations into a group with a blocked member are hidden; leaving after a link join clears the invitation.
select set_config('request.jwt.claim.sub','12000000-0000-0000-0000-000000000001',true);
set local role authenticated;
do $$ begin
 perform set_config('test.member_blocked',public.create_group('member blocked','🌱',array['12000000-0000-0000-0000-000000000002','12000000-0000-0000-0000-000000000003']::uuid[])::text,true);
 perform set_config('test.linked',public.create_group('linked','🌱',array['12000000-0000-0000-0000-000000000002'::uuid])::text,true);
 perform set_config('test.link_code',public.create_group_invite(current_setting('test.linked')::uuid),true);
end $$;
reset role;
select set_config('request.jwt.claim.sub','12000000-0000-0000-0000-000000000003',true);
set local role authenticated;
select public.respond_group_invitation(current_setting('test.member_blocked')::uuid,true);
reset role;
insert into public.blocks values('12000000-0000-0000-0000-000000000003','12000000-0000-0000-0000-000000000002');
select set_config('request.jwt.claim.sub','12000000-0000-0000-0000-000000000002',true);
set local role authenticated;
do $$ begin
 if exists(select 1 from public.group_invitations() where group_id=current_setting('test.member_blocked')::uuid) then raise exception 'group with blocked member listed'; end if;
 if not public.redeem_group_invite(current_setting('test.link_code')) then raise exception 'link join failed'; end if;
 perform public.leave_group(current_setting('test.linked')::uuid);
 if exists(select 1 from public.group_invitations() where group_id=current_setting('test.linked')::uuid) then raise exception 'invitation relisted after leaving'; end if;
end $$;
reset role;

-- An invitation from someone the invitee has since blocked cannot be accepted.
select set_config('request.jwt.claim.sub','12000000-0000-0000-0000-000000000001',true);
set local role authenticated;
select set_config('test.blocked',public.create_group('blocked','🌱',array['12000000-0000-0000-0000-000000000002'::uuid])::text,true);
reset role;
select set_config('request.jwt.claim.sub','12000000-0000-0000-0000-000000000002',true);
set local role authenticated;
do $$ begin
 perform public.leave_group(current_setting('test.group')::uuid);
 perform public.block_friend('12000000-0000-0000-0000-000000000001');
 if exists(select 1 from public.group_invitations()) then raise exception 'blocked inviter listed'; end if;
 if public.respond_group_invitation(current_setting('test.blocked')::uuid,true) then raise exception 'blocked invitation accepted'; end if;
end $$;
reset role;
rollback;
select 'group invitations require consent before exposure' as result;
