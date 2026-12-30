-- ==============================================================================
-- Spendly 2.0 — Phase 0 Database Foundation Migration (Additive & Idempotent)
--
-- IMPORTANT:
-- 1. Test this script in a staging/development Supabase project BEFORE production.
-- 2. Do NOT execute destructive operations. Existing records, families,
--    memberships, budgets, and expenses are preserved intact.
-- 3. Backup tables (if created via supabase_backup_triggers.sql) are altered in
--    lockstep with their source tables so `INSERT ... SELECT NEW.*` triggers
--    continue functioning seamlessly.
-- ==============================================================================

create extension if not exists "uuid-ossp";

-- Ensure updated_at trigger helper exists
create or replace function public.set_updated_at()
returns trigger as $$
begin
  new.updated_at = now();
  return new;
end;
$$ language plpgsql;

-- ==============================================================================
-- 1. EXTEND EXPENSES & EXPENSES_BACKUP FOR PERSONAL/FAMILY SCOPE & 2.0 FIELDS
-- ==============================================================================

-- 1a. Allow NULL family_id for strictly personal expenses
alter table public.expenses
  alter column family_id drop not null;

alter table if exists public.expenses_backup
  alter column family_id drop not null;

-- 1b. Add new columns to public.expenses in deterministic order
alter table public.expenses
  add column if not exists scope text not null default 'family',
  add column if not exists direction text not null default 'expense',
  add column if not exists merchant text,
  add column if not exists payment_account_id uuid,
  add column if not exists payment_account_label text,
  add column if not exists reference_id text,
  add column if not exists entry_source text not null default 'manual',
  add column if not exists confidence_score double precision,
  add column if not exists client_mutation_id uuid;

-- 1c. Mirror exact same columns in exact same order on public.expenses_backup
alter table if exists public.expenses_backup
  add column if not exists scope text not null default 'family',
  add column if not exists direction text not null default 'expense',
  add column if not exists merchant text,
  add column if not exists payment_account_id uuid,
  add column if not exists payment_account_label text,
  add column if not exists reference_id text,
  add column if not exists entry_source text not null default 'manual',
  add column if not exists confidence_score double precision,
  add column if not exists client_mutation_id uuid;

-- 1d. Add additive check constraints safely
do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'chk_expenses_scope'
  ) then
    alter table public.expenses
      add constraint chk_expenses_scope
      check (scope in ('personal', 'family'));
  end if;

  if not exists (
    select 1 from pg_constraint where conname = 'chk_expenses_direction'
  ) then
    alter table public.expenses
      add constraint chk_expenses_direction
      check (direction in ('expense', 'income', 'refund', 'transfer'));
  end if;

  if not exists (
    select 1 from pg_constraint where conname = 'chk_expenses_entry_source'
  ) then
    alter table public.expenses
      add constraint chk_expenses_entry_source
      check (entry_source in ('manual', 'nl', 'screenshot', 'receipt', 'pdf', 'csv', 'xlsx'));
  end if;

  if not exists (
    select 1 from pg_constraint where conname = 'chk_expenses_scope_family_consistency'
  ) then
    alter table public.expenses
      add constraint chk_expenses_scope_family_consistency
      check (
        (scope = 'personal' and family_id is null)
        or (scope = 'family' and family_id is not null)
      );
  end if;
end $$;

-- 1e. Idempotency & query performance indexes
create unique index if not exists idx_expenses_client_mutation_id
  on public.expenses (created_by, client_mutation_id)
  where client_mutation_id is not null;

create index if not exists idx_expenses_personal_date
  on public.expenses (created_by, scope, expense_date desc);

create index if not exists idx_expenses_personal_updated
  on public.expenses (created_by, scope, updated_at desc);

-- ==============================================================================
-- 2. PAYMENT ACCOUNTS FOUNDATION TABLE
-- ==============================================================================

create table if not exists public.payment_accounts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  family_id uuid references public.families(id) on delete cascade,
  scope text not null default 'personal' check (scope in ('personal', 'family')),
  name text not null,
  account_type text not null check (account_type in ('bank', 'upi', 'credit_card', 'cash', 'wallet')),
  institution text,
  last4 text check (last4 is null or last4 ~ '^\d{4}$'),
  opening_balance numeric(14, 2) not null default 0.00,
  is_default boolean not null default false,
  is_archived boolean not null default false,
  client_mutation_id uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint chk_payment_accounts_scope_family check (
    (scope = 'personal' and family_id is null)
    or (scope = 'family' and family_id is not null)
  )
);

create unique index if not exists idx_payment_accounts_client_mutation_id
  on public.payment_accounts (user_id, client_mutation_id)
  where client_mutation_id is not null;

create index if not exists idx_payment_accounts_user_scope
  on public.payment_accounts (user_id, scope, is_archived);

create index if not exists idx_payment_accounts_family_scope
  on public.payment_accounts (family_id, scope, is_archived)
  where family_id is not null;

drop trigger if exists trg_payment_accounts_updated_at on public.payment_accounts;
create trigger trg_payment_accounts_updated_at
  before update on public.payment_accounts
  for each row execute function public.set_updated_at();

-- Add foreign key from expenses.payment_account_id -> payment_accounts.id (nullable, SET NULL on delete)
do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'fk_expenses_payment_account'
  ) then
    alter table public.expenses
      add constraint fk_expenses_payment_account
      foreign key (payment_account_id)
      references public.payment_accounts(id)
      on delete set null;
  end if;
end $$;

-- Backup table + trigger for payment_accounts (matches supabase_backup_triggers.sql pattern)
create table if not exists public.payment_accounts_backup (
  like public.payment_accounts including all
);
alter table public.payment_accounts_backup drop constraint if exists payment_accounts_user_id_fkey cascade;
alter table public.payment_accounts_backup drop constraint if exists payment_accounts_family_id_fkey cascade;

create or replace function public.sync_payment_accounts_backup()
returns trigger as $$
begin
  if tg_op = 'INSERT' then
    insert into public.payment_accounts_backup select new.*;
  elsif tg_op = 'UPDATE' then
    delete from public.payment_accounts_backup where id = old.id;
    insert into public.payment_accounts_backup select new.*;
  end if;
  return null;
end;
$$ language plpgsql security definer;

drop trigger if exists trg_payment_accounts_backup on public.payment_accounts;
create trigger trg_payment_accounts_backup
  after insert or update on public.payment_accounts
  for each row execute function public.sync_payment_accounts_backup();

-- Enable RLS & policies for payment_accounts
alter table public.payment_accounts enable row level security;

drop policy if exists "Users can view personal or family payment accounts" on public.payment_accounts;
create policy "Users can view personal or family payment accounts"
on public.payment_accounts for select
to authenticated
using (
  (scope = 'personal' and user_id = auth.uid())
  or (scope = 'family' and family_id in (select public.get_user_family_ids(auth.uid())))
);

drop policy if exists "Users can insert personal or family payment accounts" on public.payment_accounts;
create policy "Users can insert personal or family payment accounts"
on public.payment_accounts for insert
to authenticated
with check (
  user_id = auth.uid()
  and (
    (scope = 'personal' and family_id is null)
    or (scope = 'family' and family_id in (select public.get_user_family_ids(auth.uid())))
  )
);

drop policy if exists "Users or admins can update payment accounts" on public.payment_accounts;
create policy "Users or admins can update payment accounts"
on public.payment_accounts for update
to authenticated
using (
  (scope = 'personal' and user_id = auth.uid())
  or (
    scope = 'family'
    and (user_id = auth.uid() or public.is_family_admin(auth.uid(), family_id))
  )
)
with check (
  (scope = 'personal' and user_id = auth.uid() and family_id is null)
  or (
    scope = 'family'
    and family_id in (select public.get_user_family_ids(auth.uid()))
  )
);

drop policy if exists "Users or admins can delete payment accounts" on public.payment_accounts;
create policy "Users or admins can delete payment accounts"
on public.payment_accounts for delete
to authenticated
using (
  (scope = 'personal' and user_id = auth.uid())
  or (
    scope = 'family'
    and (user_id = auth.uid() or public.is_family_admin(auth.uid(), family_id))
  )
);

alter table public.payment_accounts replica identity full;

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    if not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime'
        and schemaname = 'public'
        and tablename = 'payment_accounts'
    ) then
      alter publication supabase_realtime add table public.payment_accounts;
    end if;
  end if;
end $$;

-- ==============================================================================
-- 3. UPDATED EXPENSES RLS POLICIES (STRICT PERSONAL vs FAMILY ISOLATION)
-- ==============================================================================

drop policy if exists "Family members can view expenses" on public.expenses;
create policy "Users can view personal or family expenses"
on public.expenses for select
to authenticated
using (
  (scope = 'personal' and created_by = auth.uid())
  or (scope = 'family' and family_id in (select public.get_user_family_ids(auth.uid())))
);

drop policy if exists "Family members can insert expenses" on public.expenses;
create policy "Users can insert personal or family expenses"
on public.expenses for insert
to authenticated
with check (
  created_by = auth.uid()
  and (
    (scope = 'personal' and family_id is null)
    or (scope = 'family' and family_id in (select public.get_user_family_ids(auth.uid())))
  )
);

drop policy if exists "Expense creators or admins can update expense" on public.expenses;
create policy "Expense creators or admins can update expense"
on public.expenses for update
to authenticated
using (
  (scope = 'personal' and created_by = auth.uid())
  or (
    scope = 'family'
    and (created_by = auth.uid() or public.is_family_admin(auth.uid(), family_id))
  )
)
with check (
  (scope = 'personal' and created_by = auth.uid() and family_id is null)
  or (
    scope = 'family'
    and family_id in (select public.get_user_family_ids(auth.uid()))
  )
);

drop policy if exists "Expense creators or admins can delete expense" on public.expenses;
create policy "Expense creators or admins can delete expense"
on public.expenses for delete
to authenticated
using (
  (scope = 'personal' and created_by = auth.uid())
  or (
    scope = 'family'
    and (created_by = auth.uid() or public.is_family_admin(auth.uid(), family_id))
  )
);

-- ==============================================================================
-- 4. SECURITY & SCHEMA FIXES ON EXISTING TABLES
-- ==============================================================================

-- 4a. Secure family code lookup RPC (replaces broad SELECT exposure on families)
create or replace function public.lookup_family_by_code(p_code text)
returns table (
  id uuid,
  name text,
  family_code text,
  created_by uuid,
  created_at timestamptz
)
language sql
security definer
set search_path = public
stable
as $$
  select f.id, f.name, f.family_code, f.created_by, f.created_at
  from public.families f
  where upper(f.family_code) = upper(trim(p_code))
  limit 1;
$$;

revoke all on function public.lookup_family_by_code(text) from public;
grant execute on function public.lookup_family_by_code(text) to authenticated;

-- 4b. Tighten families SELECT policy (own/member families only)
drop policy if exists "Users can view their family or search by code" on public.families;
create policy "Users can view their own families"
on public.families for select
to authenticated
using (
  id in (select public.get_user_family_ids(auth.uid()))
  or created_by = auth.uid()
);

-- 4c. Tighten profiles RLS (self + co-members only) & ensure RLS is enabled
alter table public.profiles enable row level security;

drop policy if exists "Profiles are viewable by authenticated users" on public.profiles;
create policy "Users can view own and family member profiles"
on public.profiles for select
to authenticated
using (
  id = auth.uid()
  or id in (
    select fm.user_id
    from public.family_members fm
    where fm.family_id in (select public.get_user_family_ids(auth.uid()))
  )
);

-- 4d. Align budgets write policy with family admin role
drop policy if exists "Family members can insert/update budgets" on public.budgets;
drop policy if exists "Family admins can manage budgets" on public.budgets;
create policy "Family admins can manage budgets"
on public.budgets for all
to authenticated
using (
  public.is_family_admin(auth.uid(), family_id)
  or exists (
    select 1 from public.families f
    where f.id = budgets.family_id and f.created_by = auth.uid()
  )
)
with check (
  public.is_family_admin(auth.uid(), family_id)
  or exists (
    select 1 from public.families f
    where f.id = budgets.family_id and f.created_by = auth.uid()
  )
);

-- 4e. Add missing device_token column on user_device_tokens (used by app & Edge Function)
alter table if exists public.user_device_tokens
  add column if not exists device_token text;

-- 4f. Ensure notification_preferences RLS policy exists (fixes truncated end of supabase_schema.sql)
drop policy if exists "Users can manage their own notification preferences" on public.notification_preferences;
create policy "Users can manage their own notification preferences"
on public.notification_preferences for all
to authenticated
using (auth.uid() = user_id)
with check (auth.uid() = user_id);
