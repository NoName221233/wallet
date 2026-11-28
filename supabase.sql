-- Wallet: cole isto no Supabase → SQL Editor → New query → Run.

create table if not exists public.transactions (
  id       text primary key,
  user_id  uuid not null default auth.uid() references auth.users(id) on delete cascade,
  kind     text not null check (kind in ('in','out')),
  cat      text not null,
  amount   integer not null check (amount > 0),   -- em cêntimos
  note     text default '',
  method   text default '',
  day      date not null,
  ts       bigint not null
);

create table if not exists public.settings (
  user_id  uuid primary key default auth.uid() references auth.users(id) on delete cascade,
  budget   integer not null default 0
);

-- Segurança: cada pessoa só vê e altera as SUAS linhas.
alter table public.transactions enable row level security;
alter table public.settings     enable row level security;

drop policy if exists "own rows" on public.transactions;
create policy "own rows" on public.transactions
  for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists "own settings" on public.settings;
create policy "own settings" on public.settings
  for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Quem não tem sessão não tem acesso nenhum.
revoke all on public.transactions from anon;
revoke all on public.settings     from anon;

-- Teste: deve mostrar "true" nas duas linhas.
select relname as tabela, relrowsecurity as rls_ligado
from pg_class where relname in ('transactions','settings');
