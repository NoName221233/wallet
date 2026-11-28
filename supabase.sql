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

-- ============ Apple Pay automático (Atalhos → Automação → Transação) ============
alter table public.transactions add column if not exists auto boolean not null default false;

create table if not exists public.shortcut_tokens (
  user_id uuid primary key default auth.uid() references auth.users(id) on delete cascade,
  token   text not null unique check (length(token) >= 32)
);
alter table public.shortcut_tokens enable row level security;
drop policy if exists "own token" on public.shortcut_tokens;
create policy "own token" on public.shortcut_tokens
  for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
revoke all on public.shortcut_tokens from anon;

-- Acesso para quem tem sessão iniciada (as regras RLS acima continuam a aplicar-se).
grant select, insert, update, delete on public.transactions, public.settings, public.shortcut_tokens to authenticated;

-- O atalho chama esta função. Só aceita o código secreto de cada pessoa,
-- e só consegue ADICIONAR uma saída: não lê nem apaga nada.
drop function if exists public.wallet_add_payment(text, text, text);
create or replace function public.wallet_add_payment(p_token text, p_amount text, p_merchant text default '', p_cat text default '')
returns text language plpgsql security definer set search_path = public as $$
declare uid uuid; s text; cents integer; m text := left(coalesce(p_merchant, ''), 80); c text; chosen boolean := false;
  t bigint := floor(extract(epoch from clock_timestamp()) * 1000);
begin
  if p_token is null or length(p_token) < 32 then raise exception 'invalid token'; end if;
  select user_id into uid from shortcut_tokens where token = p_token;
  if uid is null then raise exception 'invalid token'; end if;
  s := regexp_replace(coalesce(p_amount, ''), '[^0-9,.]', '', 'g');
  if s ~ ',[0-9]{1,2}$' then s := replace(replace(s, '.', ''), ',', '.'); else s := replace(s, ',', ''); end if;
  cents := round(s::numeric * 100);
  if cents <= 0 or cents > 1000000 then raise exception 'invalid amount'; end if;
  if p_cat in ('Comida','Compras','Eletrónica','Roupa','Transporte','Lazer','Contas','Saúde','Outros') then
    c := p_cat; chosen := true;
  else
    c := case
      when m ~* '(fnac|media ?markt|saturn|apple|darty|boulanger|cdiscount|amazon)' then 'Eletrónica'
      when m ~* '(lidl|aldi|delhaize|cactus|auchan|carrefour|match|mcdonald|burger|kfc|restaurant|cafe|café|bakery|boulangerie|pizza|sushi)' then 'Comida'
      when m ~* '(zara|weekday|foot ?locker|h&m|nike|adidas|primark|bershka|zalando)' then 'Roupa'
      when m ~* '(cfl|uber|bolt|total|shell|aral|esso|parking|luxtram|mobiliteit)' then 'Transporte'
      when m ~* '(cinema|kinepolis|ticket|spotify|netflix|steam|playstation)' then 'Lazer'
      when m ~* '(pharma|apotheke|pharmacie)' then 'Saúde'
      else 'Outros' end;
  end if;
  insert into transactions (id, user_id, kind, cat, amount, note, method, day, ts, auto)
  values ('ap' || t || substr(md5(random()::text), 1, 4), uid, 'out', c, cents, m, 'Apple Pay',
          (now() at time zone 'Europe/Luxembourg')::date, t, not chosen);
  return 'ok';
end $$;
revoke all on function public.wallet_add_payment(text, text, text, text) from public;
grant execute on function public.wallet_add_payment(text, text, text, text) to anon, authenticated;

-- ============ Nota escrita no pop-up do atalho (ex.: "auscultadores") ============
drop function if exists public.wallet_add_payment(text, text, text, text);
create or replace function public.wallet_add_payment(p_token text, p_amount text, p_merchant text default '', p_cat text default '', p_note text default '')
returns text language plpgsql security definer set search_path = public as $$
declare uid uuid; s text; cents integer; m text := left(coalesce(p_merchant, ''), 80); c text; chosen boolean := false; n text;
  t bigint := floor(extract(epoch from clock_timestamp()) * 1000);
begin
  if p_token is null or length(p_token) < 32 then raise exception 'invalid token'; end if;
  select user_id into uid from shortcut_tokens where token = p_token;
  if uid is null then raise exception 'invalid token'; end if;
  s := regexp_replace(coalesce(p_amount, ''), '[^0-9,.]', '', 'g');
  if s ~ ',[0-9]{1,2}$' then s := replace(replace(s, '.', ''), ',', '.'); else s := replace(s, ',', ''); end if;
  cents := round(s::numeric * 100);
  if cents <= 0 or cents > 1000000 then raise exception 'invalid amount'; end if;
  if p_cat in ('Comida','Compras','Eletrónica','Roupa','Transporte','Lazer','Contas','Saúde','Outros') then
    c := p_cat; chosen := true;
  else
    c := case
      when m ~* '(fnac|media ?markt|saturn|apple|darty|boulanger|cdiscount|amazon)' then 'Eletrónica'
      when m ~* '(lidl|aldi|delhaize|cactus|auchan|carrefour|match|mcdonald|burger|kfc|restaurant|cafe|café|bakery|boulangerie|pizza|sushi)' then 'Comida'
      when m ~* '(zara|weekday|foot ?locker|h&m|nike|adidas|primark|bershka|zalando)' then 'Roupa'
      when m ~* '(cfl|uber|bolt|total|shell|aral|esso|parking|luxtram|mobiliteit)' then 'Transporte'
      when m ~* '(cinema|kinepolis|ticket|spotify|netflix|steam|playstation)' then 'Lazer'
      when m ~* '(pharma|apotheke|pharmacie)' then 'Saúde'
      else 'Outros' end;
  end if;
  n := btrim(coalesce(p_note, ''));
  n := left(case when n <> '' and m <> '' then n || ' · ' || m when n <> '' then n else m end, 80);
  insert into transactions (id, user_id, kind, cat, amount, note, method, day, ts, auto)
  values ('ap' || t || substr(md5(random()::text), 1, 4), uid, 'out', c, cents, n, 'Apple Pay',
          (now() at time zone 'Europe/Luxembourg')::date, t, not chosen);
  return 'ok';
end $$;
revoke all on function public.wallet_add_payment(text, text, text, text, text) from public;
grant execute on function public.wallet_add_payment(text, text, text, text, text) to anon, authenticated;

-- ============ Metas de poupança (guardadas com as definições) ============
alter table public.settings add column if not exists goals jsonb not null default '[]'::jsonb;

-- ============ Segurança extra (28 nov 2026) ============
-- Limites de tamanho: ninguém consegue encher a base de dados com texto gigante.
alter table public.transactions drop constraint if exists tx_sizes;
alter table public.transactions add constraint tx_sizes check (
  length(id) <= 40 and length(cat) <= 40 and length(coalesce(note,'')) <= 120 and length(coalesce(method,'')) <= 30
  and amount <= 100000000) not valid;
alter table public.settings drop constraint if exists settings_sizes;
alter table public.settings add constraint settings_sizes check (
  budget between 0 and 100000000 and jsonb_typeof(goals) = 'array' and jsonb_array_length(goals) <= 50
  and length(goals::text) <= 20000) not valid;

-- Nada é público: a função do atalho só pode ser chamada pela API, nunca lê dados.
revoke all on all tables in schema public from anon;
revoke execute on all functions in schema public from public, anon, authenticated;
grant execute on function public.wallet_add_payment(text, text, text, text, text) to anon;
alter default privileges in schema public revoke execute on functions from public, anon, authenticated;

-- Teste: as três tabelas devem mostrar rls_ligado = true.
select relname as tabela, relrowsecurity as rls_ligado
from pg_class where relname in ('transactions','settings','shortcut_tokens');
