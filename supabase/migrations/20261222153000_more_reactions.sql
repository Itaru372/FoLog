begin;

-- Keep the original emoji column readable by clients that only decode four values.
-- Extended reactions are stored on the same row so counts and RLS retain their semantics.
alter table public.reactions add column emoji_v2 text;
alter table public.reactions add constraint reactions_emoji_v2_check check (
  emoji_v2 is null or (
    emoji_v2 in ('❤️','🎉','😳','🙂','🔥','🫶','👏','🥹','💯','🤝','🌱','✨')
    and emoji = case when emoji_v2 in ('❤️','👏','🌱','✨') then emoji_v2 else '❤️' end
  )
);

-- Legacy writes replace the reaction, including a write of the same fallback value.
create function private.clear_extended_reaction() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.emoji_v2 := null;
  return new;
end;
$$;
create trigger reactions_clear_extended before update of emoji on public.reactions
for each row execute function private.clear_extended_reaction();

-- Versioned writes update only the new column on conflict and synchronize the fallback.
create function private.sync_extended_reaction() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.emoji_v2 is not null then
    new.emoji := case when new.emoji_v2 in ('❤️','👏','🌱','✨') then new.emoji_v2 else '❤️' end;
  end if;
  return new;
end;
$$;
create trigger reactions_sync_extended before update of emoji_v2 on public.reactions
for each row execute function private.sync_extended_reaction();
revoke all on function private.clear_extended_reaction(), private.sync_extended_reaction() from public, anon, authenticated;

-- PR #33 clients use the legacy endpoint. Keep that capability disabled until they upgrade.
create function public.supports_more_reactions() returns boolean
language sql stable security invoker set search_path = '' as $$ select false; $$;
create function public.supports_more_reactions_v2() returns boolean
language sql stable security invoker set search_path = '' as $$ select true; $$;

create function public.own_reactions_v2(card_ids uuid[]) returns table(card_id uuid, emoji text)
language sql stable security invoker set search_path = '' as $$
  select r.card_id, coalesce(r.emoji_v2, r.emoji)
  from public.reactions r
  where r.user_id = (select auth.uid()) and r.card_id = any(card_ids);
$$;

create function public.set_card_reaction_v2(target_card uuid, reaction text, expected_reaction text) returns void
language plpgsql security invoker set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if reaction is not null then
    insert into public.reactions(card_id, user_id, emoji, emoji_v2)
    values(target_card, auth.uid(), case when reaction in ('❤️','👏','🌱','✨') then reaction else '❤️' end, reaction)
    on conflict (card_id, user_id) do update set emoji_v2 = excluded.emoji_v2;
  else
    delete from public.reactions r where r.card_id = target_card and r.user_id = auth.uid()
      and coalesce(r.emoji_v2, r.emoji) = expected_reaction;
  end if;
end;
$$;
revoke all on function public.supports_more_reactions(), public.supports_more_reactions_v2(), public.own_reactions_v2(uuid[]), public.set_card_reaction_v2(uuid,text,text) from public, anon;
grant execute on function public.supports_more_reactions(), public.supports_more_reactions_v2(), public.own_reactions_v2(uuid[]), public.set_card_reaction_v2(uuid,text,text) to authenticated;
commit;
