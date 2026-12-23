begin;
alter table public.reactions drop constraint reactions_emoji_check;
alter table public.reactions add constraint reactions_emoji_check
  check (emoji in ('❤️','🎉','😳','🙂','🔥','🫶','👏','🥹','💯','🤝','🌱','✨'));

create function public.supports_more_reactions() returns boolean
language sql stable security invoker set search_path = '' as $$
  select true;
$$;
revoke all on function public.supports_more_reactions() from public, anon;
grant execute on function public.supports_more_reactions() to authenticated;
commit;
