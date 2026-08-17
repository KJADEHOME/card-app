# CR-0110-Q Repository Hygiene Audit

**Project:** `D:\codex\cardrealm\card-app`
**Branch:** `release-beta-preparation`
**Date:** 2026-08-06
**Status:** 🟡 WAITING CEO REVIEW
**Mode:** READ-ONLY audit — **no file was deleted, moved, committed, pushed, or db-pushed.** This report only classifies and recommends.

---

## 1. Method & Constraints

- Scope: root junk / HTML / Supabase / JS.
- Verified with `ls`, `find`, `grep` (Glob recursive quirk noted: `path+*` returned nothing, so `ls`/`find` used for authoritative structure).
- **Prohibited actions (all respected):** delete files, `git commit`, `git push`, `supabase db push`, modify or reorder migrations.
- Correction vs. earlier phantom scan: there is **no** `supabase/release/`. The real release snapshot is at **root `release/cr0103-deploy/`**.

---

## 2. Inventory Snapshot

| Area | Count | Note |
|---|---|---|
| HTML pages (total) | 40 | 29 user + 7 admin + 2 test + 2 report |
| `supabase/migrations/*.sql` | 70 | canonical chain (0001–0061 + 11 dated 2026-08); `_archive/0034_redundant` has 4 more |
| `supabase/rollbacks/*.sql` | 13 | paired safety scripts |
| `supabase/functions/` | 6 | ai-scan, card-price, logistics-tracker, payment-webhook-verify, price-updater, _shared |
| `supabase/tests/` | 9 | verify scripts + registry doc |
| Root `.md` reports/docs | ≈180 | CR0101–CR0110, TASK_*, SH-*, DEPLOY_*, PRODUCTION_*, `docs/`, `TASKS/SECURITY/` |
| `tests/` (root) | ~45 | JS/SQL/MJS/PY test suite |
| `js/` shared lib | 7 | admin-auth, ai-recognition, auth-security, image-preprocessing, payment-client, risk-control, trading-flow |

---

## 3. KEEP (actively used — must stay)

### 3.1 HTML — User pages (29)
`index.html`, `dashboard.html`, `card-detail.html`, `feedback.html`, `scan-history.html`, `wallet.html`, `market_feed.html`, `recharge.html`, `message.html`, `notifications.html`, `community.html`, `publish.html`, `shop.html`, `product-detail.html`, `my-reservations.html`, `platform-store.html`, `login.html`, `collection.html`, `marketplace.html`, `order-confirm.html`, `home.html`, `points.html`, `market.html`, `my-listings.html`, `sell.html`, `profile.html`, `my-orders.html`, `order-detail.html`, `order.html`

> Note: `home.html` is an **orphan** (no nav link per CR-0110-O) but is a real user page → KEEP, flagged for nav wiring later.

### 3.2 HTML — Admin pages (7)
`admin.html`, `admin-users.html`, `admin-platform-login.html`, `admin-platform-publish.html`, `admin-recharge.html`, `admin-merchant.html`, `admin-orders.html`

### 3.3 Supabase (canonical, do NOT modify/reorder)
- `supabase/migrations/` — authoritative chain (70 files).
- `supabase/rollbacks/` — safety companions to migrations.
- `supabase/functions/` — deployed edge functions.
- `supabase/config.toml`, `supabase/MIGRATION_DEPLOY_ALLOWLIST.md` — config/governance.
- `supabase/tests/` — verification scripts.
- `supabase/migrations/_archive/0034_redundant/` — already in designated archive (correct convention, leave).

### 3.4 Shared JS (`js/`)
`admin-auth.js`, `ai-recognition.js`, `auth-security.js`, `image-preprocessing.js`, `payment-client.js`, `risk-control.js`, `trading-flow.js`

### 3.5 Root essentials & assets
`.env.local` (sensitive, gitignored), `.env.example`, `manifest.json`, `CNAME`, `platform-qrcode.jpg`, `package.json`, `package-lock.json`, deploy tooling (`deploy_edge_function.py`, `deploy_price_updater.py`, `set_price_updater_secrets.py`, `set_secret.py`, `start-server.py`), `tests/` suite, `node_modules/` (dependency).

---

## 4. ARCHIVE (relocate to `archive/`, preserve history — do NOT delete)

| Item | Reason |
|---|---|
| `test-payment.html` | Test page |
| `test/sh-001b-xss-test.html` | Security test page |
| `PRODUCTION_AUDIT_REPORT.html` | Report HTML page |
| `TASKS/SECURITY/SH-003C_Phase4_Final_Audit_Report.html` | Report HTML page |
| `checkins.sql`, `supabase-setup.sql`, `supabase-setup-fixed.sql`, `supabase-orders.sql`, `supabase-full-setup.sql` | Legacy standalone setup scripts, superseded by migrations (already gitignored) |
| `release/cr0103-deploy/` (root) | Frozen CR0103 deploy snapshot — **duplicates** canonical `supabase/migrations/2024010100000048…`, `supabase/rollbacks/0048…`, `tests/cr0102_profiles_rls_test.sql`, and `supabase/functions/ai-scan/index.ts`. Historical artifact; canonical `supabase/` is authoritative |
| `scripts/sql_parts/` | Build-time scratch SQL parts (`part3`–`part11`); note `part9_set_user_role.sql` overlaps `part9_10_set_role.sql` |
| `gen_report.js`, `test-ai-scan.js` (root) | Dev/test scripts (`gen_report.js` already gitignored) |
| ≈180 historical `*.md` (CR0101–CR0110, TASK_*, SH-*, DEPLOY_*, PRODUCTION_*, `docs/`, `TASKS/SECURITY/`) | Prior-task deliverables; valuable as history, not needed at repo root |

> Recommendation: move ARCHIVE items into `archive/html/`, `archive/sql/`, `archive/reports/`, `archive/release/` so the working tree stays lean. Nothing is deleted.

---

## 5. REMOVE (safe to delete — no functional impact)

| File / Dir | Evidence | Risk |
|---|---|---|
| `supabase/.temp/` | Supabase CLI generated cache (gotrue-version, linked-project.json, pooler-url, postgres-version, project-ref, rest-version, storage-*). Already gitignored; regenerated by `supabase link`. | None — regenerated |
| `release/cr0103-deploy/supabase/.temp/linked-project.json` | Stray temp file inside the release snapshot | None |
| `service-worker.js` (root) | **Unreferenced.** `index.html:1651` registers `'sw.js'`; `service-worker.js` only appears in `PRODUCTION_AUDIT_REPORT.html` prose, never as `<script src>`. `sw.js` (1.4 KB) is the active SW. | None — `sw.js` is live |

> These are the only items safe to hard-delete. Confirm `service-worker.js` has no other consumer before removing (grep shows none).

---

## 6. JS Findings (dead code / duplicate / consolidate)

### 6.1 Dead code — `order.html:selectPay()`
- `function selectPay(el, method)` is **defined** (order.html:422) but **no longer called** after CR-0110-P removed the alipay/wechat selection UI.
- **Recommendation:** delete the function in a future cleanup pass. Not removed now (audit only).

### 6.2 Duplicate file with divergent include paths — `risk-control.js`
- **Both** exist and are actively loaded:
  - `js/risk-control.js` — used by all admin pages + most user pages.
  - `risk-control.js` (root) — used by `index.html`, `collection.html`, `marketplace.html`, `my-listings.html`, `product-detail.html`, `publish.html`, `sell.html`, `shop.html` (8 pages, via `src="risk-control.js"`).
- Sizes are near-identical (~9.6 KB) → likely a copy. Two copies = drift hazard.
- **Recommendation (NOT a delete):** consolidate to the canonical `js/risk-control.js`, update the 8 pages to `src="js/risk-control.js"`, then ARCHIVE the root copy. Do not delete while both are still referenced.

### 6.3 Two service workers (covered in §5 REMOVE)
`sw.js` active, `service-worker.js` dead.

---

## 7. Hygiene Gaps (non-blocking recommendations)

1. **`.gitignore` gap:** root `node_modules/` is **not** ignored (only `server/node_modules/`). Risk of accidental commit of the `openai` dependency tree. → Add `node_modules/` to `.gitignore`.
2. **`release/cr0103-deploy` duplicates canonical SQL** — archive it (§4) to avoid confusion about which migration is authoritative.
3. **`scripts/sql_parts` overlap** (`part9` vs `part9_10`) — keep only one after confirming which is the build input.

---

## 8. Consolidated Verdict

| Bucket | What | Action |
|---|---|---|
| **KEEP** | 36 app HTML (29 user + 7 admin), `supabase/migrations`+`rollbacks`+`functions`+`tests`, `js/`, assets, config, `tests/`, tooling | No change |
| **ARCHIVE** | 4 HTML (2 test + 2 report), 5 legacy `.sql`, `release/cr0103-deploy`, `scripts/sql_parts`, `gen_report.js`/`test-ai-scan.js`, ≈180 historical `.md`, root `risk-control.js` (after consolidation) | Relocate to `archive/` |
| **REMOVE** | `supabase/.temp/`, `release/cr0103-deploy/supabase/.temp/linked-project.json`, `service-worker.js` | Hard-delete (safe) |

**No migrations touched, no reorder, no DB push, no git operations performed.** All items above are recommendations pending CEO review.

---

**Sign-off:** 🟡 WAITING CEO REVIEW — audit complete and constraint-compliant. Awaiting approval to (a) execute the REMOVE deletions, (b) script the ARCHIVE relocations, (c) fix the `.gitignore` `node_modules/` gap and `risk-control.js` consolidation.
