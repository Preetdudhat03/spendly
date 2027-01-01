# Spendly Historical Expense Entry Portal (Windows)

Temporary Windows desktop portal for entering historical Spendly expenses in bulk across families and family members.

## Files

- `Launch_Historical_Portal.bat` — Double-click on Windows to start the local portal server and open the desktop window (Microsoft Edge App Mode).
- `server.py` — Zero-dependency Python 3 server that reads your project Supabase config (`.env` or `lib/core/constants/config.dart`) and handles family/member loading and batch validation/inserts.
- `index.html` — Spreadsheet-style bulk entry UI with cascading **Family → Member** dropdowns, Amount, Category, Description, Date, and Payment Method.
- `rls_temporary_toggle.sql` — SQL script to temporarily **disable** RLS (without deleting any policies) and **re-enable** RLS after data entry.

## How to Use

1. **Temporarily Disable RLS (keeps all policies intact):**
   - Open your Supabase Dashboard → **SQL Editor**.
   - Run **Step 1** from `rls_temporary_toggle.sql`.
2. **Launch the Windows Portal:**
   - Double-click `Launch_Historical_Portal.bat` (or run `python tools/historical_portal/server.py`).
   - Select **Family**, **Member** (from the dropdown), **Amount**, **Category**, **Description**, and **Date** for as many rows as you want, or paste directly from Excel/CSV.
   - Click **Save All Expenses in One Go**.
   - Use the **Verify Saved Expenses (DB)** tab to confirm the records are saved under the right family and member.
3. **Re-enable RLS Immediately After Finishing:**
   - Run **Step 2** from `rls_temporary_toggle.sql` in the Supabase SQL Editor.
   - Run **Step 3** to verify `rls_enabled = true` on all tables.
