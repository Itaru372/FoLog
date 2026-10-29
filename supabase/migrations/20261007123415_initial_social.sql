begin;
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

create table public.profiles (
 id uuid primary key references auth.users on delete cascade,
 display_name text not null default 'ともだち' check (char_length(display_name) between 1 and 30),
 avatar integer not null default 0 check (avatar between 0 and 3)
);
create table public.friendships (
 user_a uuid references public.profiles on delete cascade,
 user_b uuid references public.profiles on delete cascade,
 primary key(user_a, user_b), check (user_a < user_b)
);
create table public.blocks (
 user_id uuid references public.profiles on delete cascade,
 target_id uuid references public.profiles on delete cascade,
 primary key(user_id,target_id), check(user_id <> target_id)
);
create table public.focus_presence (
 user_id uuid primary key references public.profiles on delete cascade,
 expires_at timestamptz not null
);
create table public.shared_cards (
 id uuid primary key,
 user_id uuid not null references public.profiles on delete cascade,
 duration_seconds integer not null check(duration_seconds between 0 and 86400),
 subject text not null check(subject in ('math','english','japanese','science','social','programming','creative','other','unknown')),
 completed_at timestamptz not null check(completed_at <= now() + interval '5 minutes')
);
create index cards_user_time on public.shared_cards(user_id, completed_at desc);
create table public.reactions (
 card_id uuid references public.shared_cards on delete cascade,
 user_id uuid references public.profiles on delete cascade,
 emoji text not null check(emoji in ('👏','🌱','✨')),
 primary key(card_id,user_id)
);
create index reactions_user on public.reactions(user_id);
create table public.reports (
 id uuid primary key default gen_random_uuid(),
 reporter_id uuid not null references public.profiles on delete cascade,
 target_id uuid not null references public.profiles on delete cascade,
 reason text not null check(char_length(reason) between 1 and 300),
 created_at timestamptz not null default now(),
 check(reporter_id <> target_id)
);
create index reports_target on public.reports(target_id);
create index reports_reporter on public.reports(reporter_id);
create table private.invites (
 code text primary key, owner_id uuid not null references public.profiles on delete cascade,
 expires_at timestamptz not null default now() + interval '24 hours'
);
create index invites_owner on private.invites(owner_id);
create table private.invite_attempts (user_id uuid primary key references auth.users on delete cascade, window_start timestamptz not null, attempts integer not null);

alter table public.profiles enable row level security;
alter table public.friendships enable row level security;
alter table public.blocks enable row level security;
alter table public.focus_presence enable row level security;
alter table public.shared_cards enable row level security;
alter table public.reactions enable row level security;
alter table public.reports enable row level security;
alter table private.invites enable row level security;
alter table private.invite_attempts enable row level security;

create function public.can_read(target uuid) returns boolean language sql stable security definer set search_path = '' as $$
 select auth.uid() is not null and (
 target = auth.uid() or (
 exists(select 1 from public.friendships f where f.user_a = least(auth.uid(),target) and f.user_b = greatest(auth.uid(),target))
 and not exists(select 1 from public.blocks b where (b.user_id = auth.uid() and b.target_id = target) or (b.user_id = target and b.target_id = auth.uid()))
 ));
$$;
create policy profiles_read on public.profiles for select to authenticated using(public.can_read(id));
create policy profiles_update on public.profiles for update to authenticated using(id=(select auth.uid())) with check(id=(select auth.uid()));
create policy friends_read on public.friendships for select to authenticated using(user_a=(select auth.uid()) or user_b=(select auth.uid()));
create policy blocks_read on public.blocks for select to authenticated using(user_id=(select auth.uid()));
create policy presence_read on public.focus_presence for select to authenticated using(public.can_read(user_id) and expires_at > now());
create policy cards_read on public.shared_cards for select to authenticated using(public.can_read(user_id));
create policy cards_insert on public.shared_cards for insert to authenticated with check(user_id=(select auth.uid()));
create policy cards_update on public.shared_cards for update to authenticated using(user_id=(select auth.uid())) with check(user_id=(select auth.uid()));
create policy cards_delete on public.shared_cards for delete to authenticated using(user_id=(select auth.uid()));
create policy reactions_read on public.reactions for select to authenticated using(exists(select 1 from public.shared_cards c where c.id=card_id and public.can_read(c.user_id)) and public.can_read(user_id));
create policy reactions_insert on public.reactions for insert to authenticated with check(user_id=(select auth.uid()) and exists(select 1 from public.shared_cards c where c.id=card_id and c.user_id <> (select auth.uid()) and public.can_read(c.user_id)));
create policy reactions_update on public.reactions for update to authenticated using(user_id=(select auth.uid())) with check(user_id=(select auth.uid()) and exists(select 1 from public.shared_cards c where c.id=card_id and c.user_id <> (select auth.uid()) and public.can_read(c.user_id)));
create policy reports_insert on public.reports for insert to authenticated with check(reporter_id=(select auth.uid()) and public.can_read(target_id));

create function public.ensure_profile() returns void language plpgsql security definer set search_path = '' as $$
begin
 if auth.uid() is null then raise exception 'authentication required'; end if;
 insert into public.profiles(id) values(auth.uid()) on conflict do nothing;
end; $$;
create function public.create_invite() returns text language plpgsql security definer set search_path = '' as $$
declare token text;
begin
 if auth.uid() is null then raise exception 'authentication required'; end if;
 perform public.ensure_profile();
 perform 1 from public.profiles where id=auth.uid() for update;
 delete from private.invites where owner_id=auth.uid() or expires_at < now();
 token := upper(substr(replace(gen_random_uuid()::text,'-',''),1,12));
 insert into private.invites(code,owner_id) values(token,auth.uid()); return token;
end; $$;
create function public.redeem_invite(invite_code text) returns boolean language plpgsql security definer set search_path = '' as $$
declare owner uuid; count_attempts integer;
begin
 if auth.uid() is null then raise exception 'authentication required'; end if;
 insert into private.invite_attempts values(auth.uid(),now(),1) on conflict(user_id) do update
 set attempts=case when private.invite_attempts.window_start < now()-interval '1 minute' then 1 else private.invite_attempts.attempts+1 end,
 window_start=case when private.invite_attempts.window_start < now()-interval '1 minute' then now() else private.invite_attempts.window_start end
 returning attempts into count_attempts;
 if count_attempts > 5 then return false; end if;
 select owner_id into owner from private.invites where code=upper(trim(invite_code)) and expires_at>now() for update;
 if owner is null or owner=auth.uid() then return false; end if;
 if exists(select 1 from public.blocks where (user_id=owner and target_id=auth.uid()) or (user_id=auth.uid() and target_id=owner)) then return false; end if;
 perform public.ensure_profile();
 insert into public.friendships values(least(owner,auth.uid()),greatest(owner,auth.uid())) on conflict do nothing;
 delete from private.invites where code=upper(trim(invite_code)); return true;
end; $$;
create function public.set_presence(is_focusing boolean) returns void language plpgsql security definer set search_path = '' as $$
begin
 if auth.uid() is null then raise exception 'authentication required'; end if;
 if is_focusing then
  insert into public.focus_presence values(auth.uid(),now()+interval '150 seconds') on conflict(user_id) do update set expires_at=excluded.expires_at;
 else delete from public.focus_presence where user_id=auth.uid(); end if;
end; $$;
create function public.block_friend(target_id uuid) returns void language plpgsql security definer set search_path = '' as $$
begin
 if auth.uid() is null or target_id=auth.uid() then raise exception 'invalid target'; end if;
 if not public.can_read(target_id) then raise exception 'friend required'; end if;
 insert into public.blocks values(auth.uid(),target_id) on conflict do nothing;
 delete from public.friendships f where f.user_a=least(auth.uid(),target_id) and f.user_b=greatest(auth.uid(),target_id);
end; $$;
create function public.friend_list() returns table(id uuid, display_name text, avatar integer, focusing boolean) language sql stable security invoker set search_path = '' as $$
 select p.id,p.display_name,p.avatar,coalesce(pr.expires_at>now(),false)
 from public.profiles p left join public.focus_presence pr on pr.user_id=p.id
 where p.id <> auth.uid() and public.can_read(p.id) order by p.display_name;
$$;
create function public.friend_cards() returns table(id uuid,user_id uuid,display_name text,avatar integer,duration_seconds integer,subject text,completed_at timestamptz,reactions bigint) language sql stable security invoker set search_path = '' as $$
 select c.id,c.user_id,p.display_name,p.avatar,c.duration_seconds,c.subject,c.completed_at,
 (select count(*) from public.reactions r where r.card_id=c.id)
 from public.shared_cards c join public.profiles p on c.user_id=p.id
 where public.can_read(c.user_id) order by c.completed_at desc limit 50;
$$;

revoke all on all tables in schema public from anon, authenticated;
grant select on public.profiles,public.friendships,public.blocks,public.focus_presence,public.shared_cards,public.reactions to authenticated;
grant update(display_name,avatar) on public.profiles to authenticated;
grant insert,update,delete on public.shared_cards to authenticated;
grant insert,update on public.reactions to authenticated;
grant insert on public.reports to authenticated;
revoke execute on function public.can_read(uuid),public.ensure_profile(),public.create_invite(),public.redeem_invite(text),public.set_presence(boolean),public.block_friend(uuid),public.friend_list(),public.friend_cards() from public,anon;
grant execute on function public.can_read(uuid),public.ensure_profile(),public.create_invite(),public.redeem_invite(text),public.set_presence(boolean),public.block_friend(uuid),public.friend_list(),public.friend_cards() to authenticated;
commit;
