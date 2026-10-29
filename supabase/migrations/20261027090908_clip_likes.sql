begin;
alter table public.reactions drop constraint reactions_emoji_check;
alter table public.reactions add constraint reactions_emoji_check check (emoji in ('👏','🌱','✨','❤️'));

create policy reactions_delete_own on public.reactions for delete to authenticated
using (user_id = (select auth.uid()));
grant delete on public.reactions to authenticated;

create function public.set_card_like(target_card uuid, enabled boolean)
returns void language plpgsql security invoker set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if enabled then
    insert into public.reactions(card_id, user_id, emoji)
    values(target_card, auth.uid(), '❤️')
    on conflict (card_id,user_id) do update set emoji = excluded.emoji;
  else
    delete from public.reactions where card_id = target_card and user_id = auth.uid() and emoji = '❤️';
  end if;
end;
$$;
revoke all on function public.set_card_like(uuid, boolean) from public, anon;
grant execute on function public.set_card_like(uuid, boolean) to authenticated;
commit;
