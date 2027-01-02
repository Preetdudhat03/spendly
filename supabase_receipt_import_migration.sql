-- ==============================================================================
-- Additive Reference Migration for Cross-Device Receipt Import Deduplication
-- ==============================================================================
-- IMPORTANT:
-- 1. Verify against existing production rows, backup triggers, and RLS policies
--    before applying in Supabase SQL Editor.
-- 2. Notice public.expenses_backup mirrors public.expenses via SELECT NEW.*
--    (see supabase_backup_triggers.sql), so every column added to public.expenses
--    MUST also be added to public.expenses_backup.
-- 3. Personal-only expenses: Currently public.expenses.family_id is NOT NULL.
--    Verify Personal-mode schema/RLS design separately before relaxing family_id.

alter table if exists public.expenses
  add column if not exists external_txn_id text,
  add column if not exists txn_provider text,
  add column if not exists txn_direction text,
  add column if not exists import_source text,
  add column if not exists duplicate_override_reason text;

alter table if exists public.expenses_backup
  add column if not exists external_txn_id text,
  add column if not exists txn_provider text,
  add column if not exists txn_direction text,
  add column if not exists import_source text,
  add column if not exists duplicate_override_reason text;

-- Exact scoped partial unique index:
-- - Enforces uniqueness per user, provider, external transaction ID, and direction
--   (so refunds vs original outgoing payments do not collide, and different users
--   with the same reference do not collide).
-- - Excludes rows without an external_txn_id (manual entries).
-- - Excludes rows where the user explicitly confirmed a duplicate override with a reason.
create unique index if not exists idx_expenses_dedup_external_txn
  on public.expenses (created_by, txn_provider, external_txn_id, txn_direction)
  where external_txn_id is not null and duplicate_override_reason is null;

-- ==============================================================================
-- Verification Scenarios (Run in a rolled-back transaction in staging before prod):
--   1. Same (created_by, 'gpay', '673110278118', 'outgoingExpense') inserted twice
--      with duplicate_override_reason IS NULL -> MUST fail with 23505.
--   2. Different created_by with same ('gpay', '673110278118', 'outgoingExpense')
--      -> MUST succeed.
--   3. Same created_by + external_txn_id with 'refund' vs 'outgoingExpense'
--      -> MUST succeed.
--   4. Same transaction inserted with duplicate_override_reason = 'Split payment'
--      -> MUST succeed.
--   5. Multiple manual rows with external_txn_id IS NULL
--      -> MUST succeed.
-- ==============================================================================
