-- Support inquiries submitted from https://folog.vercel.app/support and /ja/support
create table if not exists public.support_inquiries (
  id uuid primary key default gen_random_uuid(),
  reference_code text not null unique,
  category text not null check (category in ('bug', 'usage', 'account', 'privacy', 'feedback', 'other')),
  email text not null check (char_length(email) between 3 and 254),
  message text not null check (char_length(message) between 10 and 4000),
  device_info text not null default '' check (char_length(device_info) <= 200),
  locale text not null default 'en' check (locale in ('en', 'ja')),
  status text not null default 'open' check (status in ('open', 'in_progress', 'resolved')),
  client_hash text not null default '',
  created_at timestamptz not null default now()
);

create index if not exists idx_support_inquiries_created_at
  on public.support_inquiries (created_at desc);

create index if not exists idx_support_inquiries_rate_limit
  on public.support_inquiries (client_hash, created_at desc)
  where client_hash <> '';

alter table public.support_inquiries enable row level security;

-- Public roles cannot read or write directly; submissions go through the submit-support Edge Function.
revoke all on table public.support_inquiries from anon, authenticated;
grant select, insert, update, delete on table public.support_inquiries to service_role;
