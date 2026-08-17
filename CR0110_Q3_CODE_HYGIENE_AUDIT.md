# CR0110-Q3 Code Hygiene Audit Report

**Project:** `D:\codex\cardrealm\card-app`
**Branch context:** `release-beta-preparation` (CR-0110 Beta release prep)
**Date:** 2026-08-06
**Mode:** READ-ONLY audit — no code modified, no `git commit`, no `git push`, no `db push`.
**Status:** 🟡 WAITING CEO REVIEW

---

## 0. Executive Summary

| # | Area | Severity | Headline |
|---|------|----------|----------|
| 1 | `risk-control.js` duplicate | 🔴 **HIGH** | Root `risk-control.js` (old, dead API) diverges from `js/risk-control.js` (live security module) by 545 lines; **6 user pages load the wrong file and break their XSS guard** (`RiskControl` undefined). |
| 2 | `package.json` `main` field | 🟡 MED | `"main": "service-worker.js"` points to a file **deleted in Q1** → dangling/invalid entry. |
| 3 | `.gitignore` gaps | 🟡 MED | Root `node_modules/` is **not ignored** (only `server/node_modules/` is) and a root `node_modules` dir exists; no generic temp-file ignore rules. |
| 4 | Frontend orphans / dead code | 🟢 LOW | `home.html` (unlinked orphan), `test-ai-scan.js` (tracked, unreferenced), `gen_report.js` (gitignored utility). No other JS duplication. |

---

## 1. Duplicate JS — `risk-control.js` (🔴 HIGH)

### 1.1 The two files are DIVERGENT, not copies

| File | Lines | Exposes (top-level globals) | Nature |
|------|-------|------------------------------|--------|
| `risk-control.js` (root) | 279 | `RateLimiter`, `RequestSigner`, `SubmitLock`, `RiskStatus` | Legacy client-side rate-limit / request-sign / submit-lock module |
| `js/risk-control.js` | 314 | `const RiskControl = (() => {...})` → `window.RiskControl` | Unified security module: `escapeHtml`, `safeUrl`, `isValidUUID`, image-upload security (SEC-004) |

- `diff` reports **545 changed lines** — these are two different implementations, not a stale copy.
- Root file defines **none** of `RiskControl`, `escapeHtml`, `safeUrl`, `isValidUUID` (grep: *none found*).
- `js/` file defines `escapeHtml` (L198), `safeUrl` (L219), `isValidUUID` (L241), exported on L304–306.

### 1.2 Reference split (who loads what)

- **8 pages load the ROOT file** (`src="risk-control.js"`):
  `collection.html`, `marketplace.html`, `index.html`, `my-listings.html`, `product-detail.html`, `publish.html`, `sell.html`, `shop.html`
- **16 pages load the `js/` file** (`src="js/risk-control.js"`):
  all 7 admin pages + `my-assets`, `message`, `dashboard`, `community`, `notifications`, `order-detail`, `order`, `platform-store`, `points`
- **1 archived** (`archive/html/sh-001b-xss-test.html`) → `../js/risk-control.js`

### 1.3 The root API is dead app-wide

`grep` for `RateLimiter|RequestSigner|SubmitLock|RiskStatus` across all `*.html` → **zero references**.
→ The entire API of root `risk-control.js` is **unused anywhere**. It is pure dead weight.

### 1.4 🔴 Critical breakage on 6 pages

Six root-level pages call the **live** `RiskControl` API but load the **legacy** root file:

```
marketplace.html:208   const escapeHtml = RiskControl.escapeHtml;
marketplace.html:209   const safeUrl = RiskControl.safeUrl;
my-listings.html:119-120   RiskControl.escapeHtml / safeUrl
product-detail.html:122     RiskControl.escapeHtml / safeUrl
publish.html:194+          RiskControl.escapeHtml / safeUrl
sell.html:316+             RiskControl.escapeHtml / safeUrl
shop.html:133+             RiskControl.escapeHtml / safeUrl
```

- On these pages `RiskControl` is **undefined** (root file never defines it; they load only `supabase.min.js` + root `risk-control.js`).
- `const escapeHtml = RiskControl.escapeHtml;` → throws `TypeError: Cannot read properties of undefined (reading 'escapeHtml')` at the top of the inline script.
- **Consequence:**
  - (a) **Security regression** — the SH-001 XSS hardening (`escapeHtml`/`safeUrl`) is silently inoperative on these 6 user-facing pages.
  - (b) **Functional breakage** — the thrown error at script top aborts the rest of the page's inline logic (rendering / event wiring).
- Verified each page's script list contains **only** `risk-control.js` (root) + Supabase CDN — no fallback `js/risk-control.js` is loaded (checked `marketplace.html`, `publish.html`, `sell.html`).

> Note: `collection.html` and `index.html` also load the root file but use **neither** API — they simply load dead code (no crash, but no value).

### 1.5 Risk & recommendation (NOT executed — read-only)

- **Risk:** XSS guard bypassed on 6 public pages; latent page-crash; future security fixes to `js/risk-control.js` never reach the 8 root pages (divergent maintenance).
- **Recommended fix (for CEO approval, separate task):**
  1. Re-point the 8 root-level pages from `src="risk-control.js"` → `src="js/risk-control.js"`.
  2. Delete the root `risk-control.js` (its API is unused app-wide).
  3. Single source of truth = `js/risk-control.js`.
- This is a **correctness/security fix**, not optional cleanup — recommend it block the Beta release until resolved.

---

## 2. `package.json` — `main` field (🟡 MED)

```json
"main": "service-worker.js"
```

- `service-worker.js` was **deleted in Q1** (REMOVE class). The `main` field now points to a non-existent file.
- The app is a **static PWA** — no Node entry point, no `build` script, `"type": "commonjs"` is nominal. `main` is functionally meaningless here.
- **Risk:** Tooling/linters may assume an entry point; confusing for maintainers.
- **Recommendation:** Remove the `"main"` field (or set to a real value). Not executed (no code change this task).

---

## 3. `.gitignore` (🟡 MED)

Current relevant rules:
```
server/node_modules/        # ✅ covers server only
server/.env / .env.local    # ✅
.env / .env.* / !.env.example / *.secret   # ✅
deploy_payload.json, checkins.sql, gen_report.js, supabase/.temp/   # ✅ generated/cache
scripts/payment-sandbox-*.json   # ✅
```

Findings:
- 🔴 **Root `node_modules/` is NOT ignored.** Only `server/node_modules/` is. A **root `node_modules` directory currently exists** in the working tree (the project declares `dependencies: openai`). If anyone runs `npm install` at root, `node_modules` would be commit-candidates. **Recommend adding `node_modules/` (root) to `.gitignore`.**
- 🟡 No generic temp-file ignores (`*.tmp`, `*.log`, `*.bak`, `*.orig`). None exist at root *today*, but the audit scope explicitly asks; recommend a small temp block for future hygiene.
- ✅ `.env.local` is present at root and correctly ignored. ✅ Credential/secrets patterns covered.

---

## 4. Frontend — orphans / dead code / duplicate resources (🟢 LOW)

- **`home.html`** — exists but is **referenced by zero other HTML pages** (no nav/link to it). Orphan landing/legacy page. Already flagged in CR0110-O as an orphan; harmless but should be linked or removed.
- **`test-ai-scan.js`** (root, **TRACKED**) — test/utility script, **not referenced by any HTML**. Orphan; matches the Q ARCHIVE pattern (test script) — candidate for `archive/`.
- **`gen_report.js`** (root, gitignored) — one-off report generator, orphan, already ignored.
- **`sw.js`** — active service worker (registered at `index.html`), **KEEP**.
- **CSS:** no `*.css` at root — all styling is inline or within `js/` modules. No root-level CSS duplication.
- **Asset dirs:** no `assets/`, `css/`, `img/`, `images/` at root — no duplicate image resources detected.
- **JS duplication:** `js/` holds 7 modules (`admin-auth`, `ai-recognition`, `auth-security`, `image-preprocessing`, `payment-client`, `risk-control`, `trading-flow`). **Only `risk-control.js` has a root-level duplicate** (covered in §1). No other JS duplication found.

---

## 5. Constraint Compliance

| Constraint | Status |
|-----------|--------|
| No code modification | ✅ Only this report file written |
| No `git commit` | ✅ |
| No `git push` | ✅ |
| No `db push` | ✅ |
| No migration changes | ✅ (no migration touched) |

All findings are observational. No files were moved, deleted, or edited.

---

## 6. Recommended Follow-up (separate tasks, pending CEO approval)

1. **[BLOCKER]** Fix `risk-control.js` reference on 8 root pages → point to `js/risk-control.js`; delete root `risk-control.js`. (Resolves §1 HIGH.)
2. Clean `package.json` `main` field (§2).
3. Add `node_modules/` (root) + generic temp patterns to `.gitignore` (§3).
4. Archive `test-ai-scan.js` (and optionally reconcile `home.html` orphan) (§4).

---

**Sign-off:** 🟡 WAITING CEO REVIEW — read-only audit complete. The §1 finding is a **release-blocking** security/correctness defect and should be triaged before the Beta PR merges.
