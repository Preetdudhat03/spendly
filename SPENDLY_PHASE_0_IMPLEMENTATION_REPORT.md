# Spendly 2.0 — Phase 0 Implementation Report

**Phase:** Phase 0 — Core Architecture Hardening & Payment Accounts Foundation  
**Workspace:** `p:\pro\spendly`  
**Verification Snapshot:** `flutter analyze --no-pub` (`172 issues found`, 0 errors) · `flutter test --no-pub` (`182` passing, 0 failing, 0 skipped)  

---

## Implementation & Verification Status Matrix

| Category | Status | Items |
|---|---|---|
| **Implemented and verified (local automated tests & analyzer)** | Complete | Hive AES key migration + interrupted-migration recovery (`SecureKeyService`), `HiveService.resolveBaseBoxName` multi-word box resolution, account-switch `.watch()` rebinding across notifiers and `SyncService`, `ConnectivityHelper` list fix, `FamilyRepository.deleteFamily` / `FamilyNotifier.deleteFamily`, dynamic currency formatting refactor, `PaymentAccount` model/Hive/repo/provider/UI, `Expense`/`ExpenseModel` 2.0 extensions & `typeId: 0` legacy binary deserialization, analytics & home summary direction/scope guards, `"Continue Personally"` onboarding & router flow, 182 passing Flutter tests, 0 analyzer errors. |
| **Implemented — requires staging / device verification** | Pending env check | Executing `supabase_v2_phase0_foundation.sql` in a staging/development Supabase project; live RLS, `lookup_family_by_code` RPC, `client_mutation_id` idempotent upserts, and personal/family Realtime sync against Postgres; `FlutterSecureStorage` hardware-backed keystore reads/writes on physical Android/iOS builds. |
| **Not implemented (intentionally deferred per roadmap)** | Deferred (Phases 1–9) | Natural-language entry, OCR/receipt/screenshot parsing, PDF/CSV/XLSX statement import, Weekly Wrapped, personal budgets & forecasting UI, Bills/Subscriptions/EMI/Savings Goals planner, Split & Settle, AI assistant, Money Tools calculators, and bottom navigation shell migration (`Home · Analytics · Plan · More + Smart Entry (+)`). |
| **Blocked by existing issue** | None for code | Staging database verification cannot run offline inside the local sandbox because production/staging SQL execution is prohibited without operator execution and credentials are intentionally not triggered automatically. |

---

## 1. Summary of Completed Work

Phase 0 hardened Spendly's storage, multi-account isolation, connectivity handling, family lifecycle safety, analytics integrity, and onboarding architecture, while adding the `PaymentAccount` foundation and extending `Expense` for Spendly 2.0 without breaking existing production records or implementing Phases 1–9.

All 10 Phase 0 tasks were completed:
1. Migrated the Hive AES encryption key from plaintext `settings` storage to `FlutterSecureStorage` via `SecureKeyService` with read-back verification and interrupted-migration recovery.
2. Fixed multi-word Hive box name resolution via `HiveService.resolveBaseBoxName`.
3. Fixed stale Hive `.watch()` subscriptions on account switches across `ExpenseNotifier`, `BudgetNotifier`, `FamilyNotifier`, `NotificationsNotifier`, `PaymentAccountsNotifier`, and `SyncService`, plus analytics in-memory cache owner keying.
4. Fixed `ConnectivityResult` list handling in `FamilyRepository.joinFamily` and `SyncService` via `ConnectivityHelper`.
5. Implemented authorized, guarded `FamilyNotifier.deleteFamily()` and `FamilyRepository.deleteFamily()` while preserving `personal`-scoped records.
6. Replaced hardcoded `'₹'` / `'en_IN'` currency strings across home, entry, analytics, charts, and PDF report components with dynamic `CurrencyFormatter` / `settingsProvider` formatting.
7. Implemented the `PaymentAccount` domain model, Hive `typeId: 7` adapter, repository, Riverpod notifier/provider, offline sync handlers, `/payment-accounts` CRUD UI, and selector integration in `AddExpenseScreen`.
8. Extended `Expense` / `ExpenseModel` (`typeId: 0`, appending `@HiveField(10..18)`) with scope, direction, merchant, payment account, reference, entry source, confidence score, and idempotency (`clientMutationId`), excluding non-expense directions from spending metrics.
9. Authored additive PostgreSQL migration `supabase_v2_phase0_foundation.sql` (not executed automatically against production).
10. Implemented Personal-only onboarding (`"Continue Personally"`) in `FamilySetupScreen`, `FamilyNotifier`, `ProfileScreen`, `HomeScreen`, and `router_service.dart` without disrupting existing family users.

---

## 2. Files Created

| File Path | Purpose | Verification Status |
|---|---|---|
| `lib/core/services/secure_key_service.dart` | `KeyStorageBackend`, `FlutterSecureKeyStorageBackend`, and `SecureKeyService.loadOrMigrateHiveKey(...)` for secure Hive AES key storage & legacy migration | Implemented & unit-tested (via test key backend) |
| `lib/core/utils/connectivity_helper.dart` | `ConnectivityHelper.isConnectedResults` and `hasConnection()` handling `List<ConnectivityResult>` (`connectivity_plus ^7.2.0`) | Implemented & tested |
| `lib/models/payment_account.dart` | `PaymentAccountType` (`bank`, `upi`, `credit_card`, `cash`, `wallet`) and `PaymentAccount` immutable domain model | Implemented & tested |
| `lib/models/hive/payment_account_model.dart` | `@HiveType(typeId: 7)` Hive persistence model for payment accounts | Implemented & tested |
| `lib/models/hive/payment_account_model.g.dart` | `PaymentAccountModelAdapter` binary Hive reader/writer (`typeId: 7`) | Implemented & tested |
| `lib/core/repositories/payment_account_repository.dart` | Account-scoped CRUD, single-default-per-scope invariant, expense reference check (`isAccountReferencedByExpenses`), archive/delete, and `clientMutationId` sync queueing | Implemented & tested |
| `lib/core/providers/payment_account_provider.dart` | `PaymentAccountsState`, `PaymentAccountsNotifier` (with `userBoxesChanged` watcher rebinding), and `paymentAccountsProvider` | Implemented & tested |
| `lib/features/accounts/views/payment_accounts_screen.dart` | Payment Accounts list, create/edit bottom sheet, default toggle, archive/delete UI at `/payment-accounts` (Spendly Indigo palette, no cyan) | Implemented; static analysis clean |
| `supabase_v2_phase0_foundation.sql` | Additive, idempotent PostgreSQL migration for `expenses`, `expenses_backup`, `payment_accounts`, `payment_accounts_backup`, RLS, indexes, `lookup_family_by_code` RPC, `user_device_tokens`, and `notification_preferences` | Authored; requires staging DB execution |
| `test/core/services/phase0_hive_and_encryption_test.dart` | Tests for `SecureKeyService` migration & interrupted recovery, `resolveBaseBoxName`, legacy 10-field binary `ExpenseModel` deserialization, and 19-field `ExpenseModel` + `PaymentAccountModel` round-trips | Implemented & passing |
| `test/core/services/phase0_account_isolation_and_sync_test.dart` | Tests for multi-user Hive box isolation, watcher rebinding on account switch, analytics owner isolation, and connectivity handling | Implemented & passing |
| `test/core/services/phase0_payment_accounts_and_onboarding_test.dart` | Tests for PaymentAccount CRUD/personal mode state & light/dark widget verification of `"Continue Personally"` on `FamilySetupScreen` | Implemented & passing |
| `SPENDLY_PHASE_0_IMPLEMENTATION_REPORT.md` | This Phase 0 engineering report | Created |

---

## 3. Files Modified

### Core Infrastructure, Services & Utilities
- `lib/core/services/hive_service.dart` — Integrated async `SecureKeyService`, registered `PaymentAccountModelAdapter` (`typeId: 7`), added `paymentAccountsBox`, replaced underscore prefix splitting with `resolveBaseBoxName`, added `userBoxesChanged` stream + `boxEpoch`, added `isPersonalModeEnabled` / `setPersonalModeEnabled`, and added testing helpers (`setEncryptionKeyForTesting`, `resetActiveUserForTesting`).
- `lib/core/services/sync_service.dart` — Added `_boxSwitchSubscription` to rebind `_pendingOpsSubscription`, migrated connectivity check to `ConnectivityHelper`, added `_personalRealtimeChannel` for personal `expenses` and `payment_accounts`, pulled personal expenses & payment accounts even when `familyId == null`, populated all Spendly 2.0 `ExpenseModel` fields, added idempotent `client_mutation_id` handling for `ADD_EXPENSE` and `ADD_PAYMENT_ACCOUNT`, and added `UPDATE_PAYMENT_ACCOUNT` / `DELETE_PAYMENT_ACCOUNT` handlers.
- `lib/core/services/supabase_db_service.dart` — Updated `joinFamily` to prefer the `lookup_family_by_code` RPC with direct `families` fallback.
- `lib/core/services/router_service.dart` — Added `/payment-accounts` route and updated `redirect` + `_ProviderListenable` for `isPersonalMode` so personal-only users reach `/home` without breaking existing family users.
- `lib/core/utils/schema_validator.dart` — Added `validateScope`, `validateDirection`, `validateEntrySource`, `validateAccountName`, `validateAccountType`, `validateInstitutionName`, `validateLast4`, and `validateOpeningBalance`, including rejection of 12–19 digit primary account/card numbers (`\b\d{12,19}\b`).
- `lib/core/utils/currency_formatter.dart` — Added `activeSymbol`, `localeForSymbol`, `numberFormat(...)`, `compact(...)`, and defaulted `format(...)` to `activeSymbol` (`settings.currency_symbol`).

### Models
- `lib/models/expense.dart` — Added `ExpenseScope`, `TransactionDirection`, `EntrySource`, and the 9 Spendly 2.0 fields (`scope`, `direction`, `merchant`, `paymentAccountId`, `paymentAccountLabel`, `referenceId`, `entrySource`, `confidenceScore`, `clientMutationId`); serialized `family_id: null` when `scope == 'personal'`.
- `lib/models/hive/expense_model.dart` — Preserved `@HiveType(typeId: 0)` and `@HiveField(0..9)`; appended `@HiveField(10..18)` with backward-compatible defaults (`scope = 'family'`, `direction = 'expense'`, `entrySource = 'manual'`).
- `lib/models/hive/expense_model.g.dart` — Updated binary `ExpenseModelAdapter` read/write to append fields `10..18` cleanly when reading legacy 10-field binary records.

### Repositories & Providers
- `lib/core/repositories/expense_repository.dart` — Updated `getExpenses(familyId, {userId})` for strict personal vs. family isolation and updated `addExpense` with `clientMutationId` UUID generation and 2.0 fields.
- `lib/core/repositories/family_repository.dart` — Fixed `joinFamily` connectivity check with `ConnectivityHelper.hasConnection()`, added `lookup_family_by_code` RPC with fallback, resolved Riverpod `Family` symbol clash (`hide Family`), and implemented `deleteFamily` (admin/creator authorization, zero-other-members guard, online deletion, and cleanup of family Hive data while keeping `scope == 'personal'`).
- `lib/core/providers/state_providers.dart` — Added `mounted` guards in `AuthNotifier._checkCurrentSession` and `_updateStateFromProviders`; added `HiveService.userBoxesChanged` watcher rebinding in `FamilyNotifier`, `ExpenseNotifier`, and `BudgetNotifier`; added `FamilyState.isPersonalMode` and `FamilyNotifier.continuePersonally()`; implemented real `FamilyNotifier.deleteFamily()`; guarded family notifications and budget alerts in `ExpenseNotifier.addExpense` to `newExpense.isFamily && newExpense.isExpense`; reset `paymentAccountsProvider` in `signOut()`.
- `lib/core/providers/settings_provider.dart` — Guarded `HiveService.settings` reads/writes with `Hive.isBoxOpen(HiveService.settingsBox)`.
- `lib/features/notifications/providers/notification_providers.dart` — Added `_boxSwitchSubscription` in `NotificationsNotifier` to rebind `_hiveSubscription` cleanly across user box switches.
- `lib/features/analytics/models/analytics_models.dart` — Added `direction` and `scope` to `ExpenseAnalyticsInput`.
- `lib/features/analytics/providers/analytics_providers.dart` — Filtered `runCalculations` to exclude non-expense directions (`direction != 'expense'`), added `_cachedAnalyticsOwnerKey` for user/scope cache isolation, and expanded dirty-check hashing to all mutable expense fields.
- `lib/features/expenses/models/home_financial_summary.dart` — Excluded non-expense directions (`refund`, `transfer`, `income`) from spending totals and restricted family/budget totals strictly to `e.isFamily && e.isExpense`.

### UI Screens, Widgets & Reports (Currency Formatting, Onboarding & Phase 0 Foundations)
- `lib/features/family/views/family_setup_screen.dart` — Added `"Continue Personally"` onboarding action card.
- `lib/features/expenses/views/add_expense_screen.dart` — Added `Family` / `Personal` scope selector, optional `PaymentAccount` selector chips (with link to `/payment-accounts`), and dynamic currency symbol.
- `lib/features/expenses/views/home_screen.dart` — Added Personal Workspace awareness when `family == null` and replaced hardcoded rupee symbols with dynamic currency formatting.
- `lib/features/profile/views/profile_screen.dart` — Added Payment Accounts entry point, `"Create or Join Family"` option for personal-only users, and dynamic currency formatting.
- `lib/features/analytics/services/report_service.dart` — Updated currency formatting for reports/exports.
- `lib/features/analytics/views/analytics_page.dart` — Dynamic currency symbol formatting.
- `lib/features/analytics/widgets/summary_card.dart` — Dynamic currency formatting (`FinancialSummaryCards`).
- `lib/features/analytics/widgets/budget_analysis_card.dart` — Dynamic currency formatting (`BudgetAnalysisCard`).
- `lib/features/analytics/widgets/diagnostic_intelligence_card.dart` — Dynamic currency formatting (`DiagnosticIntelligenceCard`).
- `lib/features/analytics/widgets/recurring_expenses_card.dart` — Dynamic currency formatting (`RecurringExpensesCard`).
- `lib/features/analytics/widgets/reports_export_card.dart` — Dynamic currency formatting (`ReportsExportCard`).
- `lib/features/analytics/widgets/category_comparison_chart.dart` — Dynamic currency formatting.
- `lib/features/analytics/widgets/category_donut_chart.dart` — Dynamic currency formatting.
- `lib/features/analytics/widgets/drill_down_sheet.dart` — Dynamic currency formatting.
- `lib/features/analytics/widgets/insight_drill_down_sheet.dart` — Dynamic currency formatting.
- `lib/features/analytics/widgets/member_comparison_chart.dart` — Dynamic currency formatting.
- `lib/features/analytics/widgets/member_leaderboard.dart` — Dynamic currency formatting.
- `lib/features/analytics/widgets/monthly_stacked_chart.dart` — Dynamic currency formatting.
- `lib/features/analytics/widgets/payment_method_chart.dart` — Dynamic currency formatting.
- `lib/features/analytics/widgets/spending_calendar.dart` — Dynamic currency formatting.
- `lib/features/analytics/widgets/spending_heatmap.dart` — Dynamic currency formatting.
- `lib/features/analytics/widgets/spending_heatmap_explorer.dart` — Dynamic currency formatting.
- `lib/features/analytics/widgets/spending_trend_chart.dart` — Dynamic currency formatting.
- `lib/features/analytics/widgets/top_expenses_list.dart` — Dynamic currency formatting.
- `lib/features/expenses/widgets/home_spending_calendar_card.dart` — Dynamic currency formatting.
- `lib/features/expenses/widgets/expense_detail_modal.dart` — Dynamic currency formatting.

---

## 4. Existing Bugs Fixed

1. **Plaintext Hive AES Key Storage:** Previously, the AES encryption key for Hive boxes was stored in plaintext in the unencrypted `settings` box. Migrated to OS-backed `FlutterSecureStorage` via `SecureKeyService` with safe migration and verification.
2. **Broken Multi-Word Box Name Resolution (`_getOrFallback`):** Underscore splitting (`split('_').first` style parsing) misresolved multi-word box names such as `pending_operations` and `analytics_cache` (and would break `payment_accounts`). Replaced with longest-prefix base-name resolution (`HiveService.resolveBaseBoxName`).
3. **Stale `.watch()` Subscriptions & Cross-Account Cache Leaks on User Switch:** Notifiers (`ExpenseNotifier`, `BudgetNotifier`, `FamilyNotifier`, `NotificationsNotifier`), `SyncService`, and `AnalyticsNotifier` retained listeners on closed/previous user boxes or reused cached calculations without user identity keying. Added `HiveService.userBoxesChanged` stream rebinding and `_cachedAnalyticsOwnerKey`.
4. **`ConnectivityResult` List Bug in `FamilyRepository.joinFamily` & `SyncService`:** `connectivity_plus ^7.2.0` emits `List<ConnectivityResult>`, causing direct scalar equality checks against `ConnectivityResult.none` to evaluate connectivity inaccurately. Centralized list checking in `ConnectivityHelper`.
5. **No-Op `FamilyNotifier.deleteFamily()`:** Implemented authorization checks (admin/creator + solo member constraint), live online deletion via `FamilyRepository.deleteFamily`, and selective local cache cleanup preserving `personal` records.
6. **Hardcoded `'₹'` & `'en_IN'` Currency Formatting:** Updated `CurrencyFormatter` and all audited Home, Analytics, Expense, Chart, and Export widgets/services to respect the user's selected currency symbol and locale.

---

## 5. New Architecture Introduced

- **Explicit Financial Scope (`personal` vs. `family`):** Every `Expense` and `PaymentAccount` carries `scope` (`'personal'` or `'family'`). Personal records always set `family_id = null` in JSON/Supabase and are filtered strictly by owner `userId`, preventing personal transactions from entering family totals, family budgets, or family notifications.
- **Transaction Direction Separation:** `Expense` distinguishes `expense`, `income`, `refund`, and `transfer`. Analytics (`runCalculations`) and `HomeFinancialSummary` exclude non-expense directions from spending metrics so transfers/refunds/income do not inflate expense totals.
- **Account-Scoped Reactive Rebinding (`HiveService.userBoxesChanged` + `boxEpoch`):** All reactive local stores subscribe to `HiveService.userBoxesChanged` to tear down old Hive `.watch()` subscriptions and rebind to the active user's freshly opened encrypted boxes on login/switch/sign-out.
- **Idempotent Offline Mutation Queue (`clientMutationId`):** `ExpenseRepository` and `PaymentAccountRepository` attach UUID `clientMutationId` values to offline operations, checked idempotently during `SyncService` replay.
- **Navigation Architectural Readiness:** Confirmed target navigation structure (`Home · Analytics · Plan · More + Smart Entry (+)`) is documented and supported at the route/state layer without removing or breaking `/home`, `/add`, `/analytics`, `/expenses`, `/profile`, or `/payment-accounts`.
- **On-Device First Principle Readiness:** No cloud AI keys or document-uploading OCR/PDF pipelines were embedded; `entrySource` and `confidenceScore` fields prepare the schema cleanly for Phase 1–2 on-device parsers.

---

## 6. Hive Migration Strategy

### Encryption Key Migration (`SecureKeyService`)
- Legacy key location: `'hive_encryption_key'` in the `settings` box.
- Secure target location: `'spendly_hive_aes_key_v1'` in `FlutterSecureStorage`.
- Sequence executed by `SecureKeyService.loadOrMigrateHiveKey(...)`:
  1. Check secure storage first for `'spendly_hive_aes_key_v1'`. If valid (base64-decoded 32 bytes), return it directly without overwriting.
  2. Otherwise check the `settings` box for legacy `'hive_encryption_key'`.
  3. If present, write it to `FlutterSecureStorage` under `'spendly_hive_aes_key_v1'`, immediately read it back and verify byte-for-byte equality, and **only after verification** delete the legacy plaintext key from `settings`.
  4. If writing or read-back verification fails (e.g., interrupted migration or keystore failure), preserve the legacy key in `settings`, use those bytes for the current session so encrypted user boxes remain readable, and automatically retry migration on next startup.
  5. Only when neither storage contains a key is a fresh 256-bit `Hive.generateSecureKey()` created and verified in secure storage.

### Schema & Binary Compatibility (`typeId: 0` and `typeId: 7`)
- `ExpenseModel` preserves `@HiveType(typeId: 0)` and `@HiveField(0..9)` unchanged.
- New fields are appended strictly at `@HiveField(10..18)`.
- `ExpenseModelAdapter.read(...)` uses `fields[i] ?? default` so 10-field legacy binary records stored on existing devices deserialize safely with `scope = 'family'`, `direction = 'expense'`, and `entrySource = 'manual'`.
- `PaymentAccountModel` uses a new, non-conflicting `@HiveType(typeId: 7)` inside a new user-scoped encrypted box (`payment_accounts_<uid>`).

---

## 7. Payment Accounts Implementation

- **Types Supported:** `bank`, `upi`, `credit_card`, `cash`, `wallet` (`PaymentAccountType`).
- **Core Fields:** `id`, `userId`, `familyId`, `scope`, `name`, `accountType`, `institutionName`, `last4`, `openingBalance`, `currencySymbol`, `isDefault`, `isArchived`, `clientMutationId`, `createdAt`, `updatedAt`.
- **Sensitive Data Protection:** `SchemaValidator` enforces optional 4-digit `last4` validation and explicitly rejects 12–19 digit sequences (`\b\d{12,19}\b`) to prevent users from storing full card/account numbers, CVVs, PINs, or credentials.
- **Behavior & Invariants:**
  - Strict personal vs. family scoping (`family_id` is `null` for `personal` accounts).
  - Enforces a single `isDefault` account per scope.
  - Safe deletion: `PaymentAccountRepository.isAccountReferencedByExpenses` checks existing transactions; referenced accounts are archived (`isArchived = true`) rather than hard-deleted so historical expense links stay intact.
  - Offline CRUD & Sync: Mutations update user-scoped Hive boxes immediately and enqueue `ADD_PAYMENT_ACCOUNT`, `UPDATE_PAYMENT_ACCOUNT`, and `DELETE_PAYMENT_ACCOUNT` operations with `clientMutationId` idempotency.
  - UI: `/payment-accounts` (`PaymentAccountsScreen`) provides add/edit/default/archive/delete workflows using Spendly theme tokens; `AddExpenseScreen` offers scope selection and payment account chips.

---

## 8. Expense Model Changes

Added fields on `Expense` (`lib/models/expense.dart`) and `ExpenseModel` (`lib/models/hive/expense_model.dart`, `@HiveType(typeId: 0)`):

| Hive Field Index | Dart Property | Default for Legacy Records | Purpose |
|---|---|---|---|
| `10` | `scope` | `'family'` | Isolates `'personal'` vs. `'family'` transactions |
| `11` | `direction` | `'expense'` | Distinguishes `'expense'`, `'income'`, `'refund'`, `'transfer'` |
| `12` | `merchant` | `null` | Normalized payee / merchant name |
| `13` | `paymentAccountId` | `null` | Optional foreign reference to `PaymentAccount.id` |
| `14` | `paymentAccountLabel` | `null` | Cached display label so history survives account archival |
| `15` | `referenceId` | `null` | Bank/UPI/UTR reference ID for future deduplication |
| `16` | `entrySource` | `'manual'` | Tracks source (`'manual'`, future NL/OCR/import sources) |
| `17` | `confidenceScore` | `null` | Confidence score for future AI/OCR extraction |
| `18` | `clientMutationId` | `null` | Client UUID for idempotent retry protection |

- **`family_id` Handling:** `Expense.toJson()` emits `'family_id': null` when `scope == 'personal'`.
- **Analytics & Budget Protection:** `AnalyticsNotifier`, `HomeFinancialSummary`, and `ExpenseNotifier` budget/family alerts skip non-expense directions (`income`, `refund`, `transfer`) and restrict family totals strictly to `scope == 'family'`.

---

## 9. Supabase Migration Details

File: [`supabase_v2_phase0_foundation.sql`](file:///p:/pro/spendly/supabase_v2_phase0_foundation.sql) (**not executed against production**).

Key additive operations included:
1. **`public.expenses` & `public.expenses_backup` Alignment:** Adds all 9 Spendly 2.0 columns in matching order to both `expenses` and `expenses_backup` (compatibility requirement because `supabase_backup_triggers.sql` performs `INSERT INTO ... SELECT NEW.*`), drops `NOT NULL` on `family_id` for personal expenses, adds check constraints for `scope` and `direction`, and creates a unique partial index on `(user_id, client_mutation_id)` for idempotent inserts.
2. **`public.payment_accounts` & `public.payment_accounts_backup`:** Creates both tables, triggers (`set_updated_at` / backup trigger compatibility), check constraints (`scope`, `account_type`), per-scope indexes, unique partial index on `(user_id, client_mutation_id)`, and Realtime publication membership.
3. **`lookup_family_by_code` RPC:** Enables verified authenticated family join lookup by invite code without exposing broad `families` listing to non-members.
4. **Notification & Device Token Compatibility:** Adds `device_token` alignment on `public.user_device_tokens` and ensures `notification_preferences` policies remain intact.

---

## 10. RLS and Security Changes

- **`public.expenses` RLS:** Personal expenses (`scope = 'personal'` and `family_id IS NULL`) are readable/writable/deletable strictly by `auth.uid() = user_id`. Family expenses (`scope = 'family'` and `family_id IS NOT NULL`) enforce active family membership and author/admin constraints.
- **`public.payment_accounts` RLS:** Personal accounts are restricted strictly to `auth.uid() = user_id`; family accounts validate family membership on read/insert/update/delete.
- **Tightened `families`, `profiles`, `budgets` Policies:** Strengthens existing policies so non-members cannot enumerate arbitrary families (relying on `lookup_family_by_code` RPC during join) and prevents unintended cross-family visibility.
- **Client-Side Key & Input Security:** Hive AES keys moved into `FlutterSecureStorage`; `SchemaValidator` rejects 12–19 digit card/account numbers from ever entering local or remote payment account labels.

---

## 11. Personal-Only Onboarding Behavior

- Added `"Continue Personally"` card to `FamilySetupScreen` (`/family-setup`), invoking `FamilyNotifier.continuePersonally()`.
- `HiveService.setPersonalModeEnabled(true)` persists personal-only preference scoped to the active user in Hive (`personal_mode_<uid>`), paired with `FamilyState.isPersonalMode`.
- `router_service.dart` checks `(familyState.family == null && !familyState.isPersonalMode)` before redirecting authenticated users to `/family-setup`. Once enabled, personal-only users navigate directly to `/home`.
- **Existing Family Users:** Users with an active `familyId` are never forced back through `/family-setup` and are never auto-migrated into personal mode.
- **Promotion Path:** Personal-only users retain a `"Create or Join Family"` entry in `ProfileScreen` if they later decide to adopt family features, while keeping their `scope == 'personal'` records isolated from family records.

---

## 12. Tests Executed

All tests were run locally against the workspace after the final Phase 0 edit:
1. **Targeted Phase 0 suites (`flutter test --no-pub -r expanded`):**
   - `test/core/services/phase0_hive_and_encryption_test.dart`
   - `test/core/services/phase0_account_isolation_and_sync_test.dart`
   - `test/core/services/phase0_payment_accounts_and_onboarding_test.dart`
2. **Full repository regression suite (`flutter test --no-pub`):** All pre-existing unit/widget suites plus all 14 new Phase 0 unit/widget tests.
3. **Static analysis (`flutter analyze --no-pub`):** Full workspace analysis.

---

## 13. Actual Test Results

Observed verbatim from `task-428` (`flutter test --no-pub`):

- **Targeted Phase 0 Test Run:** `00:02 +14: All tests passed!` (Exit code `0`, 14 passed, 0 failed, 0 skipped). Verified test cases include:
  - `Task 1: Hive Encryption Key Migration migrates legacy plaintext key to secure storage and keeps encrypted box readable`
  - `Task 1: Hive Encryption Key Migration interrupted migration preserves legacy key and recovers on retry`
  - `Task 2: Hive Box Resolution resolveBaseBoxName accurately resolves multi-word user box names`
  - `Task 7 & 8: Hive Model Serialization & Backward Compatibility legacy 10-field ExpenseModel binary payload deserializes with safe 2.0 defaults`
  - `Task 7 & 8: Hive Model Serialization & Backward Compatibility extended 19-field ExpenseModel and PaymentAccountModel round-trip cleanly`
  - `Task 3: Account Isolation & Watcher Rebinding switching users isolates Hive data and rebinds Expense/PaymentAccount watchers` (isolated multi-user box separation, watcher rebinding, analytics cache owner separation, connectivity list checks)
  - `Task 10: Personal-Only Onboarding continuePersonally enables solo mode for current user without disrupting family users`
  - `Task 10: Personal-Only Onboarding FamilySetupScreen displays Continue Personally option in light and dark mode`
- **Full Repository Test Run:** `00:10 +182: All tests passed!` (Exit code `0`, 182 total tests passed vs. 168 baseline, 0 failed, 0 skipped).

---

## 14. Flutter Analyzer Results

Observed verbatim from `task-428` (`flutter analyze --no-pub`):

- **Total issues:** `172 issues found. (ran in 4.0s)` (down from 175 baseline).
- **Compile / type errors:** `0` errors across the entire codebase.
- **Note on Phase 0 files in analyzer output:** Remaining issues are pre-existing style/deprecation `info` items (e.g., `use_null_aware_elements` in `hive_service.dart` / `sync_service.dart`, `deprecated_member_use` on `withOpacity`/`background`/`anonKey`) and pre-existing lint warnings (`unused_import` in `db_provider.dart`, `unnecessary_type_check` in `sync_service.dart`, `unused_element_parameter` in `qr_scanner_modal.dart`, `unused_local_variable` in `release_notes_view.dart`) — none of which are analyzer errors or regressions.

---

## 15. Known Limitations

1. **Personal Budgets Deferred to Phase 4:** On `HomeScreen` when `hasFamily == false`, `BudgetOverviewCard` remains hidden and personal expense entry defaults to `scope == 'personal'`. Full personal budgets and category rollover belong to Phase 4.
2. **Legacy Navigation Shell Retained:** Bottom navigation continues using the existing layout until Phase 9 UX refinement and Smart Entry (`+`) are implemented in Phases 1–9.
3. **Device Keystore & Live Postgres Not Executed Locally:** `SecureKeyService` migration tests verified behavior against an in-memory `KeyStorageBackend`; physical Android Keystore / iOS Keychain execution and live Postgres RLS execution require staging/device runs.
4. **Offline-to-Online Sync End-to-End Against Live Supabase:** Offline queueing, watcher rebinding, and `ConnectivityHelper` list logic were unit tested, whereas end-to-end network replay into Supabase Postgres tables requires staging verification after applying `supabase_v2_phase0_foundation.sql`.

---

## 16. Remaining Risks

- **Backup Trigger Column Alignment Risk:** If production `expenses_backup` differs from the audited `supabase_schema.sql` / `supabase_backup_triggers.sql` definitions in live Supabase, `INSERT INTO expenses_backup SELECT NEW.*` triggers would error on mismatched columns unless `expenses_backup` matches `expenses` column-for-column. Verify column parity in staging first.
- **Existing Family-Join RLS Tightening:** Tightening direct `families` `SELECT` policies assumes the `lookup_family_by_code` RPC succeeds cleanly on the deployed Supabase instance; older app builds that have not updated to call `lookup_family_by_code` should be checked before enforcing restrictive `families` `SELECT` on production.
- **Keystore Reset on OS Uninstall/Backup Restore:** Moving the Hive AES key exclusively to `FlutterSecureStorage` protects confidentiality at rest, but standard Android Auto Backup nuances can affect secure storage across device transfers; users who clear OS secure credentials fallback cleanly by re-syncing from Supabase.

---

## 17. Manual Testing Instructions

1. **Encryption Migration Check (Upgrade Path):** Install a build prior to Phase 0 with plaintext `hive_encryption_key` in `settings` and existing expenses, upgrade to the Phase 0 build, unlock the app, and confirm existing expenses load without decryption failure or data loss.
2. **Multi-Account Switch Isolation:** Sign in as User A, create a personal expense and a Payment Account (`HDFC Bank`), switch to User B on the same device, and confirm User A's transactions and accounts never appear in User B's Home, Analytics, or Payment Accounts screens. Switch back to User A and verify data remains intact.
3. **Personal-Only Onboarding:** Sign up with a fresh account, tap **"Continue Personally"** on `/family-setup`, confirm direct landing on `/home`, add a personal expense (`scope: personal`) linked to a personal `PaymentAccount`, and verify `ProfileScreen` retains **"Create or Join Family"**.
4. **Direction & Currency Verification:** Change currency symbol in Settings and confirm Home, Add Expense, Analytics, Charts, and PDF exports dynamically update symbols. Verify a `transfer` or `refund` record does not inflate expense spending totals.
5. **Payment Accounts Offline CRUD & Safe Archive:** Toggle Airplane mode, add/edit a `PaymentAccount` at `/payment-accounts`, link an expense to it, attempt deletion (confirm it archives cleanly instead of breaking the expense link), reconnect, and verify Supabase sync succeeds without duplicates.

---

## 18. Database Migration Instructions

> **WARNING:** Do not execute directly on production without staging verification first.

1. Back up the **staging** Supabase database and inspect existing `public.expenses`, `public.expenses_backup`, `public.payment_accounts`, and `public.families` schemas against [`supabase_v2_phase0_foundation.sql`](file:///p:/pro/spendly/supabase_v2_phase0_foundation.sql).
2. Run [`supabase_v2_phase0_foundation.sql`](file:///p:/pro/spendly/supabase_v2_phase0_foundation.sql) inside the staging Supabase SQL Editor inside a transaction check / review output notices.
3. Verify:
   - Column order parity between `public.expenses` and `public.expenses_backup` (`SELECT column_name, ordinal_position FROM information_schema.columns ...`).
   - Column order parity between `public.payment_accounts` and `public.payment_accounts_backup`.
   - RLS policies using two test JWT users (solo personal user vs. family member A vs. unrelated user C): confirm solo user can insert `scope = 'personal', family_id = NULL`, unrelated users cannot read personal or other family rows, and `lookup_family_by_code` resolves only by exact invite code.
   - Retry `INSERT` with identical `(user_id, client_mutation_id)` to confirm idempotency index/conflict safety.
4. Once staging passes client + sync tests, schedule a maintenance snapshot on production and apply the verified script.

---

## 19. Rollback and Recovery Considerations

- **Application Code Rollback:** `ExpenseModel` preserves `@HiveField(0..9)` and legacy JSON compatibility; reverting the app binary to a pre-Phase 0 release will still read existing records (ignoring extra columns/fields on older adapters), though `FlutterSecureStorage` would no longer be read by a pre-migration build unless downgraded carefully. Always take device/cloud sync checkpoints before downgrading clients.
- **Database Rollback (Additive Migration):** Because `supabase_v2_phase0_foundation.sql` only adds columns, indexes, `payment_accounts`, and `lookup_family_by_code`, pre-Phase 0 queries continue working after column additions once `family_id IS NULL` rows are scoped strictly to new clients (`scope = 'personal'`).
- **If RLS Policy Rollback Is Needed:** Restore prior `families` / `expenses` RLS policy definitions from your pre-migration pg_dump snapshot without dropping `expenses` or `payment_accounts` data. Never run `DROP TABLE` on `expenses` or `payment_accounts` on production after live records exist.
