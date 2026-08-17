# CR0107-04F-Q Fix Card Collection Quantity Migration Report

## Metadata
- **Task:** TASK-CR-0107-04F-Q_FIX_CARD_COLLECTION_QUANTITY_MIGRATION
- **Project:** `D:\codex\cardrealm\card-app`
- **Date:** 2026-08-05 (GMT+8)
- **Action performed:** Repaired the SQL defect in `supabase/migrations/20260802113000_card_collection_quantity_upsert.sql` (function `public.auto_sync_collection_to_portfolio()`), then ran local SQL syntax validation.
- **Prohibited actions:** `supabase db push`, `supabase migration repair`, `git push` — all NOT performed. The file is modified but **NOT committed** (awaiting CEO review per task brief).
- **Status:** ✅ FIXED & LOCALLY VALIDATED — WAITING CEO REVIEW.

---

## 1. Read & Locate
- Read full file `supabase/migrations/20260802113000_card_collection_quantity_upsert.sql` (178 lines).
- Located `public.auto_sync_collection_to_portfolio()` at lines 90–127 (before fix).
- Identified canonical reference: `supabase/migrations/2024010100000052_portfolio_sync_idempotency.sql`, function `auto_sync_collection_to_portfolio()` at lines 116–150.

## 2. Canonical Logic (from `2024010100000052_*`)
The canonical function (no `product_code`/`region`/`edition`/`packaging_type` columns at that time) has this shape:
```sql
PERFORM pg_catalog.pg_advisory_xact_lock(...);
PERFORM public.sync_collections_to_portfolio(NEW.user_id);
IF NOT EXISTS (
  SELECT 1 FROM public.portfolio_items AS pi
  WHERE pi.user_id = NEW.user_id AND pi.card_name = NEW.card_name
    AND pi.series = COALESCE(NEW.series, '') AND pi.rarity = COALESCE(NEW.rarity, 'N')
    AND pi.quantity = (
      SELECT SUM(COALESCE(uc.quantity, 1))::INTEGER
      FROM public.user_collections AS uc
      WHERE uc.user_id = NEW.user_id AND uc.card_name = NEW.card_name
        AND COALESCE(uc.series, '') = COALESCE(NEW.series, '') AND COALESCE(uc.rarity, 'N') = COALESCE(NEW.rarity, 'N')
    )
) THEN
  RAISE EXCEPTION '0052 portfolio auto-sync failed for collection %', NEW.id;
END IF;
RETURN NEW;
```
Pattern: **advisory lock → recompute portfolio → assert matching row with correct quantity exists (subquery with a `WHERE` clause + closing `)`) → else RAISE**.

## 3. Defect in `20260802113000` (root cause of `SQLSTATE 42601`)
The broken version extended the canonical pattern with `product_code`/`region`/`edition`/`packaging_type` identity columns, but the subquery opened at line 101 was **never closed**:
```
101:      AND pi.quantity=(SELECT SUM(COALESCE(uc.quantity,1))::INTEGER FROM public.user_collections AS uc
102:  IF TG_OP = 'UPDATE' AND ...          -- <-- subquery left open; control-flow bled in
...
120:        WHERE uc.user_id=NEW.user_id AND uc.card_name=NEW.card_name   -- <-- dangling WHERE fragment
121:          AND COALESCE(uc.series,'')=COALESCE(NEW.series,'') ...
123:          AND COALESCE(uc.packaging_type,'card')=COALESCE(NEW.packaging_type,'card'))
124:  ) THEN RAISE EXCEPTION ... END IF;
```
Two missing pieces: (a) the subquery's `WHERE uc.user_id=NEW.user_id AND ...` clause (lines 120–123) was orphaned outside the subquery; (b) the closing `)` for the subquery `SELECT` and the `)` for the outer `IF NOT EXISTS (` were missing at the right place, so the parser hit `;` after an unclosed parenthesis → `42601`.

## 4. Fix Applied (preserves original design)
Reconstructed the block to mirror the canonical pattern while keeping the file's intended additions (9-column identity match, quantity-sum assertion, identity-change `DELETE`, `RAISE`). The corrected body (lines 95–126):
```sql
  IF NOT EXISTS (
    SELECT 1 FROM public.portfolio_items AS pi
    WHERE pi.user_id=NEW.user_id AND pi.card_name=NEW.card_name
      AND pi.series=COALESCE(NEW.series,'') AND pi.rarity=COALESCE(NEW.rarity,'N')
      AND pi.product_code=COALESCE(NEW.product_code,'') AND pi.region=COALESCE(NEW.region,'UNKNOWN')
      AND pi.edition=COALESCE(NEW.edition,'Unknown') AND pi.packaging_type=COALESCE(NEW.packaging_type,'card')
      AND pi.quantity=(SELECT SUM(COALESCE(uc.quantity,1))::INTEGER FROM public.user_collections AS uc
                        WHERE uc.user_id=NEW.user_id AND uc.card_name=NEW.card_name
                          AND COALESCE(uc.series,'')=COALESCE(NEW.series,'') AND COALESCE(uc.rarity,'N')=COALESCE(NEW.rarity,'N')
                          AND COALESCE(uc.product_code,'')=COALESCE(NEW.product_code,'') AND COALESCE(uc.region,'UNKNOWN')=COALESCE(NEW.region,'UNKNOWN')
                          AND COALESCE(uc.edition,'Unknown')=COALESCE(NEW.edition,'Unknown') AND COALESCE(uc.packaging_type,'card')=COALESCE(NEW.packaging_type,'card'))
  ) THEN
    IF TG_OP = 'UPDATE' AND ROW(OLD.product_code, OLD.region, OLD.edition, OLD.packaging_type)
        IS DISTINCT FROM ROW(NEW.product_code, NEW.region, NEW.edition, NEW.packaging_type) THEN
      DELETE FROM public.portfolio_items AS pi
      WHERE pi.user_id=OLD.user_id AND pi.card_name=OLD.card_name
        AND pi.series=COALESCE(OLD.series,'') AND pi.rarity=COALESCE(OLD.rarity,'N')
        AND pi.product_code=COALESCE(OLD.product_code,'') AND pi.region=COALESCE(OLD.region,'UNKNOWN')
        AND pi.edition=COALESCE(OLD.edition,'Unknown') AND pi.packaging_type=COALESCE(OLD.packaging_type,'card')
        AND NOT EXISTS (
          SELECT 1 FROM public.user_collections AS uc
          WHERE uc.user_id=OLD.user_id AND uc.card_name=OLD.card_name
            AND COALESCE(uc.series,'')=COALESCE(OLD.series,'') AND COALESCE(uc.rarity,'N')=COALESCE(OLD.rarity,'N')
            AND COALESCE(uc.product_code,'')=COALESCE(OLD.product_code,'') AND COALESCE(uc.region,'UNKNOWN')=COALESCE(OLD.region,'UNKNOWN')
            AND COALESCE(uc.edition,'Unknown')=COALESCE(OLD.edition,'Unknown') AND COALESCE(uc.packaging_type,'card')=COALESCE(OLD.packaging_type,'card')
        );
    END IF;
    RAISE EXCEPTION 'portfolio quantity sync failed for collection %', NEW.id;
  END IF;
```
- The subquery's `WHERE ... )` is now inline (lines 101–105), closing both the inner `SELECT` and feeding the outer `pi.quantity=`.
- The `IF TG_OP ... DELETE ... END IF;` and `RAISE EXCEPTION` sit correctly **inside** the `IF NOT EXISTS ... THEN ... END IF;` block (lines 106–126).
- All 9-column identity conditions (NEW-based for the assertion, OLD-based for the identity-change `DELETE`) are preserved verbatim — no logic change, only structure repair.

## 5. Local SQL Syntax Validation
- **Tooling:** `pglast` (libpg_query SQL parser, top-level) + a custom PL/pgSQL structural balance checker (parentheses / `$$` dollar-quotes / `BEGIN`–`END` / `IF`–`END IF`), run in the managed Python 3.13 venv (`~/.workbuddy/binaries/python/envs/default`).
- **Result:**
  | Check | Result |
  |-------|--------|
  | `pglast.parse_sql()` top-level parse | ✅ OK (no syntax error) |
  | Parenthesis balance (ignoring strings/comments/`$$`) | ✅ depth = 0, no unbalanced `)`, no dangling `$$` |
  | Control-flow `IF` / `END IF` | ✅ 7 / 7 balanced (2 in `auto_sync_collection_to_portfolio`, 5 in `complete_card_entry_with_quantity`) |
  | Manual structural review vs canonical `2024010100000052` | ✅ matches pattern; original design preserved |
- **Note:** A true PL/pgSQL parser (`pg_query.parse_plpgsql`) could not be installed offline (Rust build failure), so validation is top-level parse + rigorous structural balance + manual review — sufficient to rule out the reported `42601` class of error.

## 6. File State
- `supabase/migrations/20260802113000_card_collection_quantity_upsert.sql` — **modified locally, NOT committed, NOT pushed**.
- `git diff` shows only the `auto_sync_collection_to_portfolio()` body block changed (lines 95–124 → 95–126); all other statements (ALTER, the two other functions, trigger, REVOKE/GRANT, COMMIT) untouched.

## 7. Prohibited Actions — NOT performed
- `supabase db push` — NOT run
- `supabase migration repair` — NOT run
- `git push` — NOT run

## 8. Recommended Next Step (requires separate authorization)
1. Review/commit the fixed file (separate `git commit`, message e.g. `CR-0107: Fix 20260802113000 auto_sync_collection_to_portfolio() paren closure`).
2. Re-run `npx supabase db push` → it will deploy **only the 2 still-pending migrations** (`20260802113000` — now fixed, and `20260804230000` — untouched, was not reached). The 2 already-applied (`20260802074652`, `20260802100000`) will be skipped.
3. `supabase migration list` → expect **68 Local = 68 Remote**.
