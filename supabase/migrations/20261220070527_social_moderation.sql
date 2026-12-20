begin;

-- Keep the original spelling for valid names. Normalize only for comparison.
create function private.approved_social_name(value text) returns boolean
language sql immutable set search_path = '' as $$
 with normalized as (
  select lower(normalize(value, NFKC)) as name
 ), compact as (
  select name, regexp_replace(name, '[[:space:][:punct:][:cntrl:]・。、「」『』　\u200b\u200c\u200d\u2060\ufeff]', '', 'g') as joined
  from normalized
 )
 select joined <> ''
   and name !~ '(^|[^a-z0-9])(fuck|fucking|motherfucker|bitch|whore|nigger)([^a-z0-9]|$)'
   and joined !~ '^(fuck|fucking|motherfucker|bitch|whore|nigger)$'
   and joined !~ '(死ね|殺すぞ|ぶっ殺|自殺しろ|レイプ|強姦|児童ポルノ)'
 from compact;
$$;

create function private.check_social_name() returns trigger
language plpgsql set search_path = '' as $$
declare
 name_field text := case when tg_table_name = 'profiles' then 'display_name' else 'name' end;
 candidate text;
begin
 candidate := to_jsonb(new)->>name_field;
 if tg_op = 'UPDATE' and candidate is not distinct from (to_jsonb(old)->>name_field) then return new; end if;
 if not private.approved_social_name(candidate) then
  raise sqlstate 'PT422' using message = 'folog_name_rejected';
 end if;
 return new;
end;
$$;

revoke all on function private.approved_social_name(text), private.check_social_name() from public, anon, authenticated;
-- Profile updates run as the caller. The validator only processes the supplied text.
grant execute on function private.approved_social_name(text) to authenticated;

create trigger profiles_check_social_name before insert or update of display_name on public.profiles
for each row execute function private.check_social_name();
create trigger groups_check_social_name before insert or update of name on public.friend_groups
for each row execute function private.check_social_name();

alter table public.reports
 alter column target_id drop not null,
 add column group_id uuid references public.friend_groups on delete cascade,
 add column resolved_at timestamptz,
 add constraint reports_one_target check ((target_id is null) <> (group_id is null));

create index reports_group on public.reports(group_id) where group_id is not null;
create unique index reports_one_open_group_report on public.reports(reporter_id, group_id)
 where group_id is not null and resolved_at is null;

revoke insert on public.reports from public, anon, authenticated;
grant insert (reporter_id, target_id, group_id, reason) on public.reports to authenticated;
alter policy reports_insert on public.reports to authenticated with check (
 reporter_id = (select auth.uid()) and (
  (target_id is not null and public.can_read(target_id))
  or (group_id is not null and private.is_group_member(group_id))
 )
);

commit;
