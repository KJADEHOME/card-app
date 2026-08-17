# CR0107-04F-P DB Push Pending Migrations Report

## Metadata
- **Task:** TASK-CR-0107-04F-P_DB_PUSH_PENDING_MIGRATIONS
- **Project:** `D:\codex\cardrealm\card-app`
- **Date:** 2026-08-05 (GMT+8)
- **Branch:** `release-beta-preparation`
- **Action performed:** `npx supabase db push` (deploy the 4 pending real migrations)
- **Prohibited actions:** `git push`, **modifying migration files**, **modifying SQL** — all NOT performed.
- **Status:** ⚠️ **BLOCKED — db push FAILED on migration 3 of 4 due to a SQL syntax error in the migration file.** Awaiting CEO decision (separate authorization required to fix the SQL; this task is prohibited from doing so).

---

## 1. `db push` Output (verbatim key lines)

```
Initialising login role...
Connecting to remote database...
Do you want to push these migrations to the remote database?
 • 20260802074652_consignments_read_surface_lockdown.sql
 • 20260802100000_recognition_product_identity.sql
 • 20260802113000_card_collection_quantity_upsert.sql
 • 20260804230000_rls_owner_scoped_restore_batch1.sql
 [Y/n]
Applying migration 20260802074652_consignments_read_surface_lockdown.sql...
Applying migration 20260802100000_recognition_product_identity.sql...
Applying migration 20260802113000_card_collection_quantity_upsert.sql...
ERROR: mismatched parentheses at or near ";" (SQLSTATE 42601)
At statement: 6
CREATE OR REPLACE FUNCTION public.auto_sync_collection_to_portfolio()
...
      AND pi.quantity=(SELECT SUM(COALESCE(uc.quantity,1))::INTEGER FROM public.user_collections AS uc
  IF TG_OP = 'UPDATE' AND ROW(OLD.product_code, OLD.region, OLD.edition, OLD.packaging_type)
      IS DISTINCT FROM ROW(NEW.product_code, NEW.region, NEW.edition, NEW.packaging_type) THEN
...
```

**Interpretation:**
- ✅ Migrations **1 & 2** applied successfully (no error printed for them).
- ❌ Migration **3** (`20260802113000_card_collection_quantity_upsert.sql`) **FAILED** with `SQLSTATE 42601: mismatched parentheses at or near ";"`.
- ⏭️ Migration **4** (`20260804230000_rls_owner_scoped_restore_batch1.sql`) was **never reached** (push aborted at #3).
- Each migration is wrapped in its own transaction, so the failed #3 rolled back cleanly — **no partial objects from #3 were committed**.

---

## 2. SQL Error — Root Cause (read-only diagnosis)

**File:** `supabase/migrations/20260802113000_card_collection_quantity_upsert.sql`
**Function:** `public.auto_sync_collection_to_portfolio()` (defined at lines 90–132)
**Defect location:** lines **95–120** (the first `IF NOT EXISTS (...)` block).

The subquery opened at line 101 is **never closed**:
```sql
 95:  IF NOT EXISTS (
 96:    SELECT 1 FROM public.portfolio_items AS pi
 ...
100:      AND pi.edition=COALESCE(NEW.edition,'Unknown') AND pi.packaging_type=COALESCE(NEW.packaging_type,'card')
101:      AND pi.quantity=(SELECT SUM(COALESCE(uc.quantity,1))::INTEGER FROM public.user_collections AS uc
102:  IF TG_OP = 'UPDATE' AND ROW(OLD.product_code, OLD.region, OLD.edition, OLD.packaging_type)
```
- Line 101 opens a `(SELECT ... FROM ... AS uc` but is **missing the `WHERE uc.user_id=NEW.user_id AND uc.card_name=NEW.card_name)`** clause to close the subquery, **and** is missing the `)` that closes the outer `IF NOT EXISTS (`.
- Line 120 contains a **dangling fragment** `WHERE uc.user_id=NEW.user_id AND uc.card_name=NEW.card_name` with no leading `SELECT` — this is the WHERE clause that should have been inside the line-101 subquery.

**Net effect:** the PL/pgSQL parser hits a `;` after an unclosed parenthesis → `SQLSTATE 42601`. This is a **structural defect in the migration file itself**, not an environmental issue.

> ⚠️ This task is **explicitly prohibited** from modifying migration files or SQL. Therefore the file was **NOT fixed** and the push remains failed. Fixing it requires a **separate, authorized task**.

---

## 3. Post-push `supabase migration list` Verification

**Result: 66 applied / 2 pending — NOT the 68/68 target.**

| Version | Local | Remote | Status |
|---------|-------|--------|--------|
| … 64 repaired (synthetic + real orphans) | ✅ | ✅ | applied |
| `20260802074652` | ✅ | ✅ (timestamp `2026-08-02 07:46:52`) | **applied via db push** |
| `20260802100000` | ✅ | ✅ (timestamp `2026-08-02 10:00:00`) | **applied via db push** |
| `20260802113000` | ✅ | ❌ (empty) | **FAILED — rolled back, not applied** |
| `20260804230000` | ✅ | ❌ (empty) | **not reached** |

- **66 applied** = 64 repaired + 2 newly pushed (20260802074652, 20260802100000).
- **2 pending** = 20260802113000 (failed), 20260804230000 (not reached).
- **Remote-only orphans: 0** (good — no blocking orphans).

---

## 4. Did any SQL error occur? — YES

| # | Migration | Outcome |
|---|-----------|---------|
| 1 | `20260802074652_consignments_read_surface_lockdown.sql` | ✅ applied, no error |
| 2 | `20260802100000_recognition_product_identity.sql` | ✅ applied, no error |
| 3 | `20260802113000_card_collection_quantity_upsert.sql` | ❌ **SQLSTATE 42601** (syntax error in `auto_sync_collection_to_portfolio()`) |
| 4 | `20260804230000_rls_owner_scoped_restore_batch1.sql` | ⏭️ not executed |

---

## 5. Prohibited Actions — NOT performed
- `git push` — NOT run
- **Modifying migration files** — NOT done (file `20260802113000_*` left as-is per prohibition)
- **Modifying SQL** — NOT done

---

## 6. Recommended Next Step (requires SEPARATE authorization)
1. **Authorize a SQL-fix task** to correct `20260802113000_card_collection_quantity_upsert.sql`:
   - Close the subquery at line 101 with `WHERE uc.user_id=NEW.user_id AND uc.card_name=NEW.card_name)` (move the dangling line-120 fragment into the subquery).
   - Add the missing `)` that closes the outer `IF NOT EXISTS (...)` before the `IF TG_OP` block.
   - **BEFORE fixing**, verify the *intended* logic against the canonical `auto_sync_collection_to_portfolio()` (e.g. the version in `2024010100000052_*` or another authoritative source) to avoid introducing a second, different defect.
2. After the fix is committed (separate commit), re-run `npx supabase db push` → it will deploy only the 2 still-pending migrations (20260802113000, 20260804230000).
3. Re-run `supabase migration list` → expect **68 Local = 68 Remote**.

> NOTE: The 2 already-applied migrations (20260802074652, 20260802100000) will be **skipped** by the re-run (schema_migrations already records them), so no double-apply risk.
