# CR-0110-Q6 — Prepare Beta Release Cleanup Commit

**Project:** `D:\codex\cardrealm\card-app`
**Branch (working tree):** `release-beta-preparation` @ `468c973`
**Date:** 2026-08-06
**Status:** 🔴 BLOCKED — scope mismatch found (read-only prep, **no commit executed**)

---

## 1. Executive summary

Task assumption: *"确认所有变更属于 Q1–Q5 范围"* (confirm all pending changes belong to Q1–Q5 scope).

**This assumption is FALSE.** A full `git status` shows **313 changed entries**. Only **176** are Q1–Q5 (or their deliverable reports); **137 entries are out of scope** and originate from earlier CR-0110 clean-branch (CR-0110-I) and CR-0106-B Edge-Function-entry work — not from Q1–Q5.

Because the task **forbids `git commit`**, no commit was made. This report documents the precise scope split and provides a draft manifest + commit message for a *strict* Q1–Q5 cleanup commit, plus a recommendation on how to handle the 137 out-of-scope entries.

---

## 2. Full status breakdown (313 entries total)

| Category | Count | Belongs to Q1–Q5? |
|----------|------:|-------------------|
| **Q1** — `service-worker.js` deletion | 1 | ✅ Yes |
| **Q2** — archive/ moves (15 `R` renames + 1 `?? archive/release/` + 135 `?? archive/reports/*`) | 151 | ✅ Yes |
| **Q4** — 8 HTML `src` re-points | 8 | ✅ Yes |
| **Q5** — `risk-control.js` removal | 1 | ✅ Yes |
| **Q-series task reports** (Q1–Q5 deliverables, untracked in root) | 15 | ➕ Recommend include |
| **OUT-OF-SCOPE staged** (pre-existing deletions/mods) | 71 | ❌ No |
| **OUT-OF-SCOPE untracked** (pre-existing additions) | 66 | ❌ No |
| **Total** | **313** | |

**Q1–Q5 + reports subtotal = 176 (56%). Out-of-scope = 137 (44%).**

---

## 3. Q1–Q5 scope (verified — these ARE the cleanup)

### Q1 (1)
- `D  service-worker.js`

### Q2 (151)
- 15 `R` (git-mv) renames → `archive/html/`, `archive/reports/`, `archive/sql/`:
  - `test/sh-001b-xss-test.html`, `test-payment.html` → `archive/html/`
  - `DEPLOY_SH003_PHASE3.md`, `DEPLOY_SH006_PHASE1.md`, `PRODUCTION_AUDIT_REPORT.html` (RM), `PRODUCTION_GO_NO_GO_REPORT.md`, `PRODUCTION_READY_REPORT.md`, `TASKS/SECURITY/SH-003C_Phase4_Final_Audit_Report.html` → `archive/reports/`
  - `scripts/sql_parts/part{3,4_5,6,7_8,9,9_10,11}_*.sql` → `archive/sql/`
- `?? archive/release/` (CR0103 frozen snapshot)
- 135 `?? archive/reports/*` (historical CR01*/TASK* reports moved via `mv`)

### Q4 (8)
- ` M collection.html  M index.html  M marketplace.html  M my-listings.html`
- ` M product-detail.html  M publish.html  M sell.html  M shop.html`

### Q5 (1)
- `D  risk-control.js`

### Q-series task reports (15, untracked — the Q1–Q5 deliverables themselves)
`CR0110_H/I/J/K/L/M/N/O/P/Q/Q1/Q2/Q3/Q4/Q5_*.md` + `CR0110_Q_REPOSITORY_HYGIENE_AUDIT.md`

---

## 4. OUT-OF-SCOPE entries (NOT Q1–Q5 — must not be silently included)

### 4.1 Staged, out of scope (71)
These were already staged **before** Q1–Q5 (from CR-0110-I clean-branch + CR-0106-B), and are NOT part of the Q1–Q5 cleanup:

- ` M .gitignore`
- **35 historical report deletions** (`D CR0103*`, `D CR0107_04F_*`, `D CR0110_A/E_*`, `D TASK_*`, `D TASK_INDEX.md`) — these are the *source-side* deletions that pair with the Q2 `?? archive/reports/*` copies (Q2 used `mv` not `git mv` for untracked-origin files, leaving git seeing delete + new). Note: the *moves to archive* are Q2; the *staged deletions of the same files* are the clean-branch pre-work and are double-counted here vs Q2.
- **11 non-Q4 HTML modifications** (`admin-merchant.html`, `admin-orders.html`, `home.html`, `login.html`, `market.html`, `my-orders.html`, `order-confirm.html`, `order-detail.html`, `order.html`, `points.html`, `profile.html`) — pre-existing frontend work, **not** the Q4 8 pages.
- ` M scripts/fetch-tcgdex-prices.js`
- **CR-0106-B Edge Function entry cleanup** (` M supabase/functions/ai-scan/index.ts`, ` M supabase/functions/card-price/index.js`, ` M supabase/functions/price-updater/index.ts`, ` D supabase-function-ai-scan-fixed.ts`, ` D supabase-function-ai-scan.ts`, ` D supabase/functions/ai-scan/index.js`, ` D supabase/functions/price-updater/index.js`)
- **11 `supabase/migrations` deletions** (`0038_preflight_backup.md`, `0044_*_rollback.sql`, `0048_*_rollback.sql`, `MIGRATION_REGISTRY.md`, `check_0035_*`, `cleanup_test_payment_data.sql`, `fix_0035_*`, `test_0038_*`, `test_0044_*`, `test_simulate_payment_flow.sql`) — clean-branch migration hygiene, **not** a Q1–Q5 change.
- ` M tests/cr0102_profiles_rls_test.sql`, ` M tests/xss-batch4-test.js`

### 4.2 Untracked, out of scope (66)
Pre-existing additions unrelated to Q1–Q5:
- `.env.example`, `SH-006_Phase1_Deployment_Report.md`, `T1_CardRealm_IP_Partnership_PLAN.md`
- `docs/` (8 files), `js/ai-recognition.js`, `js/auth-security.js`, `js/image-preprocessing.js`, `js/trading-flow.js`
- `scripts/*.py`, `scripts/*.mjs`, `scripts/*.json` (deploy helpers, samples)
- `supabase/config.toml`, `supabase/MIGRATION_DEPLOY_ALLOWLIST.md`, `supabase/functions/_shared/`, `supabase/functions/ai-scan/{gemini-recognition.mjs,recognition-router.mjs,recognition-types.ts}`, `supabase/functions/card-price/price-query.mjs`, `supabase/functions/payment-webhook-verify/`, `supabase/rollbacks/`, `supabase/tests/`
- `tests/` (many `.mjs`/`.js`/`.sql`/`.py` — CR-0104/0105/0106 test suite)

---

## 5. Draft commit manifest (STRICT Q1–Q5 cleanup only)

If the CEO wants a **cleanup-only** commit containing just Q1–Q5 + their reports, the precise set is:

```
# Q1
D  service-worker.js

# Q5
D  risk-control.js

# Q4 (8 HTML src re-point)
 M collection.html  M index.html  M marketplace.html  M my-listings.html
 M product-detail.html  M publish.html  M sell.html  M shop.html

# Q2 (15 git-mv renames)
R  test/sh-001b-xss-test.html        -> archive/html/sh-001b-xss-test.html
R  test-payment.html                 -> archive/html/test-payment.html
R  DEPLOY_SH003_PHASE3.md           -> archive/reports/DEPLOY_SH003_PHASE3.md
R  DEPLOY_SH006_PHASE1.md           -> archive/reports/DEPLOY_SH006_PHASE1.md
RM PRODUCTION_AUDIT_REPORT.html     -> archive/reports/PRODUCTION_AUDIT_REPORT.html
R  PRODUCTION_GO_NO_GO_REPORT.md    -> archive/reports/PRODUCTION_GO_NO_GO_REPORT.md
R  PRODUCTION_READY_REPORT.md       -> archive/reports/PRODUCTION_READY_REPORT.md
R  TASKS/SECURITY/SH-003C_Phase4_Final_Audit_Report.html -> archive/reports/SH-003C_Phase4_Final_Audit_Report.html
R  scripts/sql_parts/part11_admins_deprecated.sql -> archive/sql/part11_admins_deprecated.sql
R  scripts/sql_parts/part3_require_admin.sql        -> archive/sql/part3_require_admin.sql
R  scripts/sql_parts/part4_5_functions.sql          -> archive/sql/part4_5_functions.sql
R  scripts/sql_parts/part6_trigger.sql              -> archive/sql/part6_trigger.sql
R  scripts/sql_parts/part7_8_rls_update.sql         -> archive/sql/part7_8_rls_update.sql
R  scripts/sql_parts/part9_10_set_role.sql          -> archive/sql/part9_10_set_role.sql
R  scripts/sql_parts/part9_set_user_role.sql        -> archive/sql/part9_set_user_role.sql

# Q2 (untracked moves — add explicitly)
?? archive/release/
?? archive/reports/CR0103*  CR0104*  CR0105*  CR0106*  CR0107*  CR0110_A-G  TASK_*  (135 files)

# Q-series deliverable reports (15, untracked in root)
?? CR0110_H/I/J/K/L/M/N/O/P/Q/Q1/Q2/Q3/Q4/Q5_*.md
?? CR0110_Q_REPOSITORY_HYGIENE_AUDIT.md
```

> ⚠️ Implementing a strict commit requires `git reset` (unstage) the 71 out-of-scope **staged** entries and `git add` only the above — a deliberate index edit. **Not performed** (task forbids commit; also unstaging would revert the clean-branch intent). Flagged for CEO decision.

---

## 6. Draft commit message (for the strict Q1–Q5 cleanup commit)

```
chore(release): CR-0110 Beta repo hygiene cleanup (Q1–Q5)

- Q1: remove dead service-worker.js (active SW is sw.js)
- Q2: archive test/report/release/sql artifacts into archive/
- Q4: re-point 8 user pages from legacy root risk-control.js
       to active js/risk-control.js (restores XSS protection)
- Q5: delete legacy root risk-control.js (single RiskControl source)
- Add Q1–Q5 audit/fix reports

Note: excludes pre-existing CR-0110 clean-branch + CR-0106-B
staged changes (historical reports, Edge Function entry cleanup,
migration hygiene) which belong to the broader release commit.
```

---

## 7. Constraints compliance

| Constraint | Status |
|------------|--------|
| No `git commit` | ✅ (not executed) |
| No `git push` | ✅ |
| No `db push` | ✅ |
| No migration modification | ✅ (untouched) |
| Read-only prep | ✅ (only `git status`/categorization; no index edits) |

---

## 8. Recommendation / next steps (await CEO)

1. **Decide commit scope.** Two options:
   - **(A) Strict cleanup commit** = Q1+Q2+Q4+Q5+reports only (176 entries). Requires unstaging the 71 out-of-scope staged entries first.
   - **(B) Full release commit** = all 313 entries (the entire `release-beta-preparation` working tree represents the complete CR-0110 Beta prep, of which Q1–Q5 are the latest additions). In this case Q6's "cleanup commit" is really the whole release commit, and the 137 out-of-scope entries are *expected*, not anomalies.
2. **Branch check.** Q1–Q5 changes are currently **uncommitted on `release-beta-preparation`** (HEAD `468c973`), not on `beta-cr0110-release`. Confirm which branch the commit should land on. The earlier CR-0110-J pushed `beta-cr0110-release` + 2 tags; this working tree is on `release-beta-preparation` at the same base commit.
3. **Do NOT** fold the 137 out-of-scope entries into a "cleanup" commit by accident — they are real, intentional changes from prior CRs and should travel with the appropriate commit, not be silently dropped or mislabeled.

**Sign-off:** 🔴 BLOCKED — scope mismatch identified; awaiting CEO decision on commit scope (A vs B) and target branch before any commit is made.
