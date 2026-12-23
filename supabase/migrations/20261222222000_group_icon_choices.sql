begin;

-- Allow one to three marks, retaining the existing emoji grammar.
alter table public.friend_groups drop constraint friend_groups_emoji_check;
alter table public.friend_groups add constraint friend_groups_emoji_check check (
  char_length(emoji) between 1 and 48
  and emoji ~ '^(?:[0-9#*]\uFE0F?\u20E3|[\U0001F1E6-\U0001F1FF]{2}|\U0001F3F4[\U000E0020-\U000E007E]{1,14}\U000E007F|[\u00A9\u00AE\u203C\u2049\u2122\u2139\u2194-\u2199\u21A9-\u21AA\u231A-\u23FA\u24C2\u25AA-\u27BF\u2934-\u2935\u2B05-\u2B55\u3030\u303D\u3297\u3299\U0001F000-\U0001F1E5\U0001F200-\U0001FFFF][\uFE0E\uFE0F\U0001F3FB-\U0001F3FF]*(?:\u200D[\u00A9\u00AE\u203C\u2049\u2122\u2139\u2194-\u2199\u21A9-\u21AA\u231A-\u23FA\u24C2\u25AA-\u27BF\u2934-\u2935\u2B05-\u2B55\u3030\u303D\u3297\u3299\U0001F000-\U0001F1E5\U0001F200-\U0001FFFF][\uFE0E\uFE0F\U0001F3FB-\U0001F3FF]*){0,7}){1,3}$'
);

create function public.supports_multiple_group_emoji() returns boolean
language sql stable security invoker set search_path = '' as $$
  select true;
$$;
revoke all on function public.supports_multiple_group_emoji() from public, anon;
grant execute on function public.supports_multiple_group_emoji() to authenticated;

commit;
