# CR-0110-Q5 — Remove Legacy root `risk-control.js` Report

**Project:** `D:\codex\cardrealm\card-app`
**Branch:** `release-beta-preparation` (working tree only; no commit/push)
**Date:** 2026-08-06
**Status:** 🟡 WAITING CEO REVIEW

---

## 1. Objective

Remove the legacy root `risk-control.js` (old `RateLimiter`/`RequestSigner`/`SubmitLock`/`RiskStatus`
API) now that all pages were re-pointed to the active module `js/risk-control.js` in CR-0110-Q4.
Complete the single-source-of-truth consolidation for the `RiskControl` security module.

> Per the task, the file was removed with **`git rm`** (explicitly NOT `rm`), staging the deletion
> without committing.

---

## 2. Removal Command (Step 1)

```bash
cd /d/codex/cardrealm/card-app
git rm risk-control.js
# rm 'risk-control.js'
```

- File was **TRACKED** by git → `git rm` is the correct tool (removes from working tree **and** index).
- Result: `D  risk-control.js` (staged deletion).
- On-disk state: **GONE** (`[ -e risk-control.js ]` → GONE).
- Not committed (forbidden) — deletion is staged and waits for the Beta PR commit.

---

## 3. Verification (Steps 2–4)

### 3.1 Legacy API symbols — no business references (Step 2)

```
grep -rn "RateLimiter|RequestSigner|SubmitLock|RiskStatus" --include=*.html .
```
**Result: No matches found** in any HTML page.

These four symbols belonged exclusively to the root legacy module. With the file removed, no
runtime page references them. (The only text occurrences are in `test/` and `tests/` test scripts
as mock/assertion strings — see §4 — which are not business/runtime references.)

### 3.2 Bare script reference — no page references (Step 3)

```
grep -rn 'src="risk-control.js"' --include=*.html .
```
**Result: No matches found** in any HTML page.

All 8 user pages now load `src="js/risk-control.js"` (set in CR-0110-Q4), confirmed unchanged.

### 3.3 Syntax check on modified pages (Step 4)

The 8 pages modified in CR-0110-Q4 were syntax-validated via in-memory `vm.Script` (relative-path
reads, avoiding the sandbox absolute-path/remap quirk):

| File | Script blocks | Result |
|------|--------------|--------|
| collection.html | 3 | OK |
| marketplace.html | 3 | OK |
| index.html | 5 | OK |
| my-listings.html | 3 | OK |
| product-detail.html | 3 | OK |
| publish.html | 3 | OK |
| sell.html | 3 | OK |
| shop.html | 3 | OK |

**=== ALL 8 MODIFIED PAGES: SYNTAX OK ===**

(The change in Q4/Q5 touches only the `<script src>` attribute; page logic is untouched, so syntax
was already valid; re-check confirms no regression from the deletion.)

---

## 4. Residual references (non-blocking, informational)

The following files still contain the literal string `risk-control.js` but are **not** runtime page
references and do **not** break anything:

| File | Context | Impact |
|------|---------|--------|
| `archive/reports/SH-003C_Phase4_Final_Audit_Report.html` | Archived audit report (prose table header) | None — archived doc |
| `risk-control.js` (self) | Its own header comment — now removed | None |
| `test/sh-001b-batch2-xss-test.js` | Comment "Mock risk-control.js functions" + local mock, does not import root file | Test-only |
| `test/sh-001b-batch3-xss-test.js` | `html.includes('risk-control.js')` assertions (lines 104, 223) | **Still pass** — `'js/risk-control.js'.includes('risk-control.js')` is `true` |
| `tests/xss-batch4-test.js` | Assertion `src.includes('risk-control.js')` (line 65) | **Still pass** — same substring logic |

These test assertions validate that XSS protection is present; they continue to pass because the
active module path `js/risk-control.js` contains the substring. No test references the deleted root
file by path. **No follow-up change required** for correctness, though the comments may be updated
cosmetically later.

---

## 5. Git state summary

```bash
git status --short risk-control.js
# D  risk-control.js        (staged deletion, NOT committed)
```

Protected items remain untouched:
- `supabase/migrations/` — unchanged
- `supabase/rollbacks/` — unchanged
- `js/risk-control.js` — **still present** (the single active source)
- All other tracked files — unchanged except the 8 page `src` edits (Q4, also uncommitted) and this
  staged deletion.

---

## 6. Constraints compliance

| Constraint | Status |
|------------|--------|
| No migration modification | ✅ (untouched) |
| No `db push` | ✅ (not run) |
| No `git push` | ✅ (not run) |
| No `git commit` | ✅ (deletion staged only, not committed) |
| Used `git rm` (not `rm`) | ✅ (complied) |

---

## 7. Outcome

- ✅ Legacy root `risk-control.js` removed via `git rm`; no longer tracked, gone from disk.
- ✅ `RiskControl` single source of truth = `js/risk-control.js` (all 8 user pages).
- ✅ No business/runtime references to legacy API or bare script tag remain.
- ✅ All 8 modified pages pass syntax validation.
- ⏳ Deletion is **staged but uncommitted** — will travel with the next Beta PR commit.
  To revert: `git restore --staged risk-control.js && git checkout -- risk-control.js`.

**Recommendation:** Include this staged deletion (plus the Q4 `src` edits) in the CR-0110 Beta PR
commit so the repo ships with a single, correct `RiskControl` source.

---

**Sign-off:** 🟡 WAITING CEO REVIEW — deletion is local, staged, verified, and constraint-compliant.
