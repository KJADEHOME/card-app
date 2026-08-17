# TASK-CR-0103-DEPLOY-A — Deployment Report

**Status: 🛑 BLOCKED — Deployment Not Executed**
**Generated:** 2026-07-29 23:20 +08:00
**Project:** Cardrealm Staging Deployment
**Path:** `D:/codex/cardrealm/card-app/`
**Deploy Package:** `release/cr0103-deploy/`

---

## 0. Executive Summary

I stopped before any deployment action. The clean deploy package is **intact and hash-verified**, and the Supabase CLI is **available via npx**, but the task preconditions are **not satisfied**:

- **No staging project identity is configured or recorded anywhere** (`SUPABASE_STAGING_REF` is unset, and no staging ref has ever been recorded — see CR-0103-F report).
- **No Supabase access token is set in the environment.**
- **No staging verification variables are present** (`STAGING_DB_URL`, `STAGING_ANON_KEY`, `STAGING_VALID_USER_JWT`).
- The package's own `DEPLOYMENT_INSTRUCTIONS.md` and `docs/CR0103_DEPLOYMENT_GUIDE.md` both require an **explicitly identified, isolated staging project** and are marked **`Status: HUMAN DEPLOYMENT ONLY`**.

Per the task's own stop rule — *"如果缺少 Supabase project ref / access token / CLI权限 立即停止并报告 BLOCKED"* — deployment is halted. **No code was modified, no migration was run, no Edge Function was deployed, no commit/push performed.**

---

## 1. Deploy Package Integrity ✅ (completed, read-only)

| File | Expected SHA256 | Actual SHA256 | Match |
|---|---|---|---|
| `DEPLOYMENT_INSTRUCTIONS.md` | `644a364a…7fc7786` | `644a364a…7fc7786` | ✅ |
| `rollback/0048_profiles_rls_security_fix_rollback.sql` | `6a6283f0…224289b` | `6a6283f0…224289b` | ✅ |
| `supabase/functions/ai-scan/index.ts` | `30bc00d2…aa74c31` | `30bc00d2…aa74c31` | ✅ |
| `supabase/migrations/0048_profiles_rls_security_fix.sql` | `9fc5db9b…564a223d` | `9fc5db9b…564a223d` | ✅ |
| `tests/cr0102_profiles_rls_test.sql` | `7f610d9f…ba4f46a` | `7f610d9f…ba4f46a` | ✅ |

All five artifacts hash-match `SHA256SUMS.txt`. Path note: the migration file is under `supabase/migrations/` (the task brief's flat path was slightly off; the real file was located and verified).

---

## 2. Precondition Checklist (task stop-rule gate)

| # | Requirement | Check | Result |
|---|---|---|---|
| 1 | Deploy package present & intact | `release/cr0103-deploy/` exists, 5/5 hashes match | ✅ PASS |
| 2 | Supabase CLI available | `supabase` not on PATH, but `npx supabase` resolves to cached `supabase.exe` | ✅ PASS (CLI usable) |
| 3 | **`SUPABASE_STAGING_REF` set** | Not present in environment; never recorded in any CR-0103 report | ❌ **MISSING** |
| 4 | **`SUPABASE_ACCESS_TOKEN` set** | Not present in environment | ❌ **MISSING** |
| 5 | **Staging verify vars** (`STAGING_DB_URL`, `STAGING_ANON_KEY`, `STAGING_VALID_USER_JWT`) | None set | ❌ **MISSING** |
| 6 | Isolated staging project confirmed | No config.toml, no `.supabase` link, no staging identity anywhere | ❌ **UNCONFIRMED** |
| 7 | Package gate: only 0048 pending | Cannot run `migration list --dry-run` without linked staging project | ⏸ SKIPPED |

**Gate result: BLOCKED** (requirements 3, 4, 5, 6 unmet).

---

## 3. Why This Cannot Proceed (risk rationale)

1. **Unknown target = cannot guarantee "staging, not production".**
   The only Supabase project ref in this machine's memory is `xybpcsmjjcnkjwfsuder` (`cardrealm.top`), which all prior hardening work (SH-003, SH-006, etc.) describes as the **production / "线上"** project. The deploy package explicitly warns: *"Deploy only to an explicitly identified staging project"* and *"Confirm SUPABASE_STAGING_REF identifies an isolated staging project."* Migration `0048` **rewrites `profiles` RLS policies** (removes public SELECT). Deploying it to the wrong project is a **high-impact, potentially user-facing outage**. Guessing the ref is not acceptable.

2. **`HUMAN DEPLOYMENT ONLY` is a hard gate in the package.**
   `docs/CR0103_DEPLOYMENT_GUIDE.md` opens with `Status: HUMAN DEPLOYMENT ONLY` and lists human-recorded evidence (Function version before/after, profiles policies, DB backup, signed staging checklist) as preconditions. The same gate stopped **CR-0103-F** earlier today — its report records *"Staging project: Project Ref and Environment blank → UNKNOWN"* and *"Human checklist remains unchecked"*.

3. **No staging credentials to run Step 3 verification.**
   Even if the Function were deployed, the required 401/401/normal-path checks and the `psql` RLS suite need `STAGING_DB_URL`, `STAGING_ANON_KEY`, and `STAGING_VALID_USER_JWT`, none of which exist here.

---

## 4. Actions Taken vs. Actions Blocked

**Taken (read-only, safe):**
- Located and enumerated the clean deploy package.
- SHA256-verified all 5 artifacts against `SHA256SUMS.txt` — all pass.
- Read `DEPLOYMENT_INSTRUCTIONS.md` and `docs/CR0103_DEPLOYMENT_GUIDE.md`.
- Confirmed Supabase CLI is reachable via `npx`.
- Searched the repo for any staging identity — found none recorded.
- Inspected prior CR-0103-F report confirming staging identity was never captured.

**Blocked (not executed):**
- ❌ Step 1 — `supabase functions deploy ai-scan` (no staging ref / token)
- ❌ Step 2 — `supabase db push` of `0048_profiles_rls_security_fix.sql` (no linked staging, dry-run gate unmet)
- ❌ Step 3 — live 401/normal-path verification & `psql` RLS suite (no staging verify vars)

---

## 5. Information Needed to Unblock

Please provide **one** of the following so deployment can proceed safely:

1. **`SUPABASE_STAGING_REF`** — the ref of the isolated staging project (e.g. set `SUPABASE_STAGING_REF=xxxxx` in the shell / `.env`), **plus confirmation it is NOT the production `cardrealm.top` project**.
2. **`SUPABASE_ACCESS_TOKEN`** — a Supabase PAT authorized for that staging project.
3. **Staging verify variables** — `STAGING_DB_URL`, `STAGING_ANON_KEY`, `STAGING_VALID_USER_JWT` (required for Step 3 post-deploy checks).
4. Explicit human sign-off that the target is the intended staging project and that the `HUMAN DEPLOYMENT ONLY` gate is waived for this automated run.

Until then, per the task's stop rule, I will **wait** and not attempt deployment, dry-run, or any database change.

---

## 6. Evidence Snippets (non-sensitive)

- Package marker: `DEPLOYMENT_INSTRUCTIONS.md` → *"Deploy only to an explicitly identified staging project… Stop if migration dry-run lists anything other than 0048."*
- Guide marker: `docs/CR0103_DEPLOYMENT_GUIDE.md` → *"Status: HUMAN DEPLOYMENT ONLY"*, *"Confirm SUPABASE_STAGING_REF identifies an isolated staging project."*
- Prior blocker: `CR0103F_AI_SCAN_DEPLOY_VERIFY.md` → *"Staging project: Project Ref and Environment blank — UNKNOWN"*, *"Human checklist remains unchecked."*
- Environment: `env | grep -i supabase` → **no output** (no Supabase vars set).
- CLI: `supabase` → not found on PATH; `npx supabase` → resolves to cached binary (usable once ref/token supplied).

---

*No production credentials, JWTs, or API keys are recorded in this report. No files were modified, committed, or pushed.*
