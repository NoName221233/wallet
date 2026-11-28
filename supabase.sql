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

-- ============ Administração (28 nov 2026) ============
-- Quem é administrador. Ninguém lê esta tabela pela API; só a função is_admin().
create table if not exists public.admins (user_id uuid primary key references auth.users(id) on delete cascade);
alter table public.admins enable row level security;
revoke all on public.admins from anon, authenticated;

create or replace function public.is_admin() returns boolean language sql stable security definer set search_path = public as
$$ select exists(select 1 from admins where user_id = auth.uid()) $$;

-- Utilizadores bloqueados: continuam a ver os seus dados, mas não podem mudar nada.
create table if not exists public.blocked_users (
  user_id uuid primary key references auth.users(id) on delete cascade,
  reason text not null default '' check (length(reason) <= 200),
  blocked_at timestamptz not null default now());
alter table public.blocked_users enable row level security;
revoke all on public.blocked_users from anon;
grant select on public.blocked_users to authenticated;
drop policy if exists "see own block" on public.blocked_users;
create policy "see own block" on public.blocked_users for select to authenticated using (user_id = auth.uid() or public.is_admin());

create or replace function public.is_blocked() returns boolean language sql stable security definer set search_path = public as
$$ select exists(select 1 from blocked_users where user_id = auth.uid()) $$;

-- Configuração da app (uma só linha), lida por todos, mudada só por administradores.
create table if not exists public.app_config (
  id int primary key default 1 check (id = 1),
  app_name text not null default 'Wallet' check (length(app_name) between 1 and 30),
  banner text not null default '' check (length(banner) <= 200),
  max_goals int not null default 18 check (max_goals between 1 and 50),
  max_tx_per_day int not null default 200 check (max_tx_per_day between 1 and 1000),
  updated_at timestamptz not null default now());
insert into public.app_config (id) values (1) on conflict do nothing;
alter table public.app_config enable row level security;
grant select on public.app_config to anon, authenticated;
grant update (app_name, banner, max_goals, max_tx_per_day, updated_at) on public.app_config to authenticated;
drop policy if exists "read config" on public.app_config;
create policy "read config" on public.app_config for select to anon, authenticated using (true);
drop policy if exists "admin edits config" on public.app_config;
create policy "admin edits config" on public.app_config for update to authenticated using (public.is_admin()) with check (public.is_admin());

-- Regras novas: ler sempre os seus dados; mudar só se não estiver bloqueado.
do $$ declare t text; begin
  foreach t in array array['transactions','settings','shortcut_tokens'] loop
    execute format('drop policy if exists "own rows" on public.%I', t);
    execute format('drop policy if exists "own settings" on public.%I', t);
    execute format('drop policy if exists "own token" on public.%I', t);
    execute format('drop policy if exists "own read" on public.%I', t);
    execute format('drop policy if exists "own insert" on public.%I', t);
    execute format('drop policy if exists "own update" on public.%I', t);
    execute format('drop policy if exists "own delete" on public.%I', t);
    execute format('create policy "own read" on public.%I for select to authenticated using (user_id = auth.uid())', t);
    execute format('create policy "own insert" on public.%I for insert to authenticated with check (user_id = auth.uid() and not public.is_blocked())', t);
    execute format('create policy "own update" on public.%I for update to authenticated using (user_id = auth.uid() and not public.is_blocked()) with check (user_id = auth.uid() and not public.is_blocked())', t);
    execute format('create policy "own delete" on public.%I for delete to authenticated using (user_id = auth.uid() and not public.is_blocked())', t);
  end loop; end $$;

-- Limites definidos pelo administrador.
create or replace function public.enforce_goal_limit() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if jsonb_array_length(coalesce(new.goals,'[]'::jsonb)) > (select max_goals from app_config where id = 1) then
    raise exception 'too many goals' using errcode = 'P0001'; end if;
  return new; end $$;
drop trigger if exists goal_limit on public.settings;
create trigger goal_limit before insert or update of goals on public.settings for each row execute function public.enforce_goal_limit();

create or replace function public.enforce_tx_limit() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if (select count(*) from transactions where user_id = new.user_id and day = new.day) >= (select max_tx_per_day from app_config where id = 1) then
    raise exception 'too many transactions today' using errcode = 'P0001'; end if;
  return new; end $$;
drop trigger if exists tx_limit on public.transactions;
create trigger tx_limit before insert on public.transactions for each row execute function public.enforce_tx_limit();

-- O atalho do Apple Pay também respeita o bloqueio.
create or replace function public.wallet_add_payment(p_token text, p_amount text, p_merchant text default '', p_cat text default '', p_note text default '')
returns text language plpgsql security definer set search_path = public as $$
declare uid uuid; s text; cents integer; m text := left(coalesce(p_merchant, ''), 80); c text; chosen boolean := false; n text;
  t bigint := floor(extract(epoch from clock_timestamp()) * 1000);
begin
  if p_token is null or length(p_token) < 32 then raise exception 'invalid token'; end if;
  select user_id into uid from shortcut_tokens where token = p_token;
  if uid is null then raise exception 'invalid token'; end if;
  if exists(select 1 from blocked_users where user_id = uid) then raise exception 'blocked'; end if;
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

-- Funções do painel de administração (recusam quem não é administrador).
create or replace function public.admin_list_users()
returns table(user_id uuid, email text, name text, created_at timestamptz, last_sign_in timestamptz, tx_count bigint, goals_count int, blocked boolean, reason text)
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'not allowed'; end if;
  return query select u.id, u.email::text, coalesce(u.raw_user_meta_data->>'name','')::text, u.created_at, u.last_sign_in_at,
    (select count(*) from transactions x where x.user_id = u.id),
    coalesce((select jsonb_array_length(s.goals) from settings s where s.user_id = u.id), 0),
    b.user_id is not null, coalesce(b.reason,'')
  from auth.users u left join blocked_users b on b.user_id = u.id order by u.created_at;
end $$;

create or replace function public.admin_block(p_user uuid, p_reason text default '') returns void
language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'not allowed'; end if;
  if p_user = auth.uid() then raise exception 'cannot block yourself'; end if;
  if exists(select 1 from admins where user_id = p_user) then raise exception 'cannot block an admin'; end if;
  insert into blocked_users(user_id, reason) values (p_user, left(coalesce(p_reason,''),200))
    on conflict (user_id) do update set reason = excluded.reason, blocked_at = now();
end $$;

create or replace function public.admin_unblock(p_user uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'not allowed'; end if;
  delete from blocked_users where user_id = p_user;
end $$;

revoke execute on all functions in schema public from public, anon, authenticated;
grant execute on function public.wallet_add_payment(text, text, text, text, text) to anon;
grant execute on function public.is_admin(), public.is_blocked(), public.admin_list_users(), public.admin_block(uuid, text), public.admin_unblock(uuid) to authenticated;

-- O primeiro administrador (troque pelo seu id em auth.users se recriar o projeto):
-- insert into public.admins(user_id) values ('<o-seu-user-id>') on conflict do nothing;
