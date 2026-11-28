begin;

insert into auth.users(id,aud,role) values
 ('13000000-0000-0000-0000-000000000001','authenticated','authenticated'),
 ('13000000-0000-0000-0000-000000000002','authenticated','authenticated'),
 ('13000000-0000-0000-0000-000000000003','authenticated','authenticated');
insert into public.profiles(id)
 select id from auth.users where id in (
 '13000000-0000-0000-0000-000000000001',
 '13000000-0000-0000-0000-000000000002',
 '13000000-0000-0000-0000-000000000003'
 );
insert into public.friend_groups(id,name,emoji,owner_id) values
 ('23000000-0000-0000-0000-000000000001','remaining members','🌱','13000000-0000-0000-0000-000000000001'),
 ('23000000-0000-0000-0000-000000000002','last member','🌱','13000000-0000-0000-0000-000000000001'),
 ('23000000-0000-0000-0000-000000000003','another owner','🌱','13000000-0000-0000-0000-000000000003');
insert into public.group_memberships(group_id,user_id,joined_at) values
 ('23000000-0000-0000-0000-000000000001','13000000-0000-0000-0000-000000000001',now()-interval '3 days'),
 ('23000000-0000-0000-0000-000000000001','13000000-0000-0000-0000-000000000002',now()-interval '1 day'),
 ('23000000-0000-0000-0000-000000000001','13000000-0000-0000-0000-000000000003',now()-interval '2 days'),
 ('23000000-0000-0000-0000-000000000002','13000000-0000-0000-0000-000000000001',now()),
 ('23000000-0000-0000-0000-000000000003','13000000-0000-0000-0000-000000000003',now()),
 ('23000000-0000-0000-0000-000000000003','13000000-0000-0000-0000-000000000001',now());
insert into private.group_invites(code,group_id,owner_id) values
 ('ABCD00000001','23000000-0000-0000-0000-000000000001','13000000-0000-0000-0000-000000000001'),
 ('ABCD00000002','23000000-0000-0000-0000-000000000001','13000000-0000-0000-0000-000000000003');
insert into public.shared_cards values
 ('33000000-0000-0000-0000-000000000001','13000000-0000-0000-0000-000000000001',60,'math',now()),
 ('33000000-0000-0000-0000-000000000002','13000000-0000-0000-0000-000000000003',60,'math',now());

-- Same auth.users deletion that performs a hard delete via the Auth Admin API.
delete from auth.users where id='13000000-0000-0000-0000-000000000001';

do $$
begin
 if not exists(select 1 from public.friend_groups where id='23000000-0000-0000-0000-000000000001'
               and owner_id='13000000-0000-0000-0000-000000000003') then
  raise exception 'group not passed to the earliest remaining member';
 end if;
 if (select count(*) from public.group_memberships where group_id='23000000-0000-0000-0000-000000000001')<>2 then
  raise exception 'remaining memberships not preserved';
 end if;
 if exists(select 1 from public.friend_groups where id='23000000-0000-0000-0000-000000000002') then
  raise exception 'empty group retained';
 end if;
 if not exists(select 1 from public.friend_groups where id='23000000-0000-0000-0000-000000000003'
               and owner_id='13000000-0000-0000-0000-000000000003') then
  raise exception 'unrelated ownership changed';
 end if;
 if exists(select 1 from private.group_invites where code='ABCD00000001')
  or not exists(select 1 from private.group_invites where code='ABCD00000002') then
  raise exception 'invite cleanup removed the wrong invitations';
 end if;
 if exists(select 1 from public.shared_cards where id='33000000-0000-0000-0000-000000000001')
  or not exists(select 1 from public.shared_cards where id='33000000-0000-0000-0000-000000000002') then
  raise exception 'account deletion removed the wrong cards';
 end if;
 if has_function_privilege('anon','private.transfer_groups_before_profile_delete()','execute')
  or has_function_privilege('authenticated','private.transfer_groups_before_profile_delete()','execute') then
  raise exception 'profile delete trigger function is executable by an app role';
 end if;
end;
$$;

-- Remaining members can still see the original group through its normal API.
select set_config('request.jwt.claim.sub','13000000-0000-0000-0000-000000000002',true);
set local role authenticated;
do $$
begin
 if not exists(select 1 from public.group_list() where id='23000000-0000-0000-0000-000000000001' and member_count=2) then
  raise exception 'retained group not visible to a remaining member';
 end if;
end;
$$;
reset role;
rollback;
