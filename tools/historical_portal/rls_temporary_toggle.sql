-- ==============================================================================
-- Spendly Historical Data Entry — Temporary RLS Toggle Script
-- ==============================================================================
-- IMPORTANT:
--   `DISABLE ROW LEVEL SECURITY` ONLY pauses RLS checks temporarily.
--   It DOES NOT delete or modify any of your existing RLS policies!
--   All policies remain stored in PostgreSQL and will immediately reactivate
--   as soon as you run Step 2 (`ENABLE ROW LEVEL SECURITY`).
-- ==============================================================================

-- ------------------------------------------------------------------------------
-- STEP 1: RUN THIS BEFORE ENTERING HISTORICAL DATA
-- (Temporarily disables RLS without deleting any policies)
-- ------------------------------------------------------------------------------
ALTER TABLE IF EXISTS public.families DISABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS public.family_members DISABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS public.profiles DISABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS public.expenses DISABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS public.users DISABLE ROW LEVEL SECURITY;


-- ------------------------------------------------------------------------------
-- STEP 2: RUN THIS IMMEDIATELY AFTER YOU FINISH ENTERING HISTORICAL DATA
-- (Re-enables RLS and restores all original security policies)
-- ------------------------------------------------------------------------------
-- Uncomment the 5 lines below and run them when you are done:
--
-- ALTER TABLE IF EXISTS public.families ENABLE ROW LEVEL SECURITY;
-- ALTER TABLE IF EXISTS public.family_members ENABLE ROW LEVEL SECURITY;
-- ALTER TABLE IF EXISTS public.profiles ENABLE ROW LEVEL SECURITY;
-- ALTER TABLE IF EXISTS public.expenses ENABLE ROW LEVEL SECURITY;
-- ALTER TABLE IF EXISTS public.users ENABLE ROW LEVEL SECURITY;


-- ------------------------------------------------------------------------------
-- STEP 3 (OPTIONAL): CHECK CURRENT RLS STATUS
-- rowsecurity = false -> temporarily disabled (ready for bulk historical entry)
-- rowsecurity = true  -> enabled and protected
-- ------------------------------------------------------------------------------
SELECT
  tablename,
  rowsecurity AS rls_enabled
FROM pg_tables
WHERE schemaname = 'public'
  AND tablename IN ('families', 'family_members', 'profiles', 'expenses', 'users')
ORDER BY tablename;
