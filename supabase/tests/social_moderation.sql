begin;

insert into auth.users(id, aud, role) values
 ('13000000-0000-0000-0000-000000000001', 'authenticated', 'authenticated'),
 ('13000000-0000-0000-0000-000000000002', 'authenticated', 'authenticated');
insert into public.profiles(id, display_name) values
 ('13000000-0000-0000-0000-000000000001', 'はる'),
 ('13000000-0000-0000-0000-000000000002', 'あお');

select set_config('request.jwt.claim.sub', '13000000-0000-0000-0000-000000000001', true);
set local role authenticated;

do $$
declare group_id uuid;
begin
 update public.profiles set display_name = '春の勉強' where id = auth.uid();
 if (select display_name from public.profiles where id = auth.uid()) <> '春の勉強' then
  raise exception 'valid profile name rejected';
 end if;
 begin
  update public.profiles set display_name = '死・ね' where id = auth.uid();
  raise exception 'prohibited profile name accepted';
 exception when sqlstate 'PT422' then null;
 end;
 begin
  perform public.create_group('Ｆ・Ｕ・Ｃ・Ｋ', '📚', '{}'::uuid[]);
  raise exception 'prohibited group name accepted';
 exception when sqlstate 'PT422' then null;
 end;

 group_id := public.create_group('数学の会', '📚', '{}'::uuid[]);
 perform set_config('test.report_group', group_id::text, true);
 insert into public.reports(reporter_id, group_id, reason) values (auth.uid(), group_id, 'fixture');
 begin
  insert into public.reports(reporter_id, group_id, reason) values (auth.uid(), group_id, 'duplicate');
  raise exception 'duplicate group report accepted';
 exception when unique_violation then null;
 end;
 begin
  insert into public.reports(reporter_id, group_id, reason, resolved_at) values (auth.uid(), group_id, 'resolved', now());
  raise exception 'client marked report resolved';
 exception when insufficient_privilege then null;
 end;
end $$;

reset role;
select set_config('request.jwt.claim.sub', '13000000-0000-0000-0000-000000000002', true);
set local role authenticated;

do $$ begin
 begin
  insert into public.reports(reporter_id, group_id, reason)
  values (auth.uid(), current_setting('test.report_group')::uuid, 'nonmember');
  raise exception 'nonmember report accepted';
 exception when insufficient_privilege then null;
 end;
end $$;

rollback;
