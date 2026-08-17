# CR-0110-AK Release Allowlist Preparation

Status: **PREPARED — NOT STAGED / NOT COMMITTED / NOT PUSHED**

Date: 2026-08-17
Branch: `beta-cr0110-release`
Baseline: `13d0acf`

## Purpose

Freeze the candidate release surface before any local commit. The current worktree contains mixed work from multiple tasks and must not be staged wholesale.

## Candidate groups

### A. Secret remediation

- delete tracked `.env.local`
- update `.gitignore`
- add `.env.example` containing placeholders only

### B. Runtime application changes (review required)

- frontend HTML pages whose diffs implement the current Supabase key/auth and transaction-flow changes
- `js/auth-security.js`
- `js/trading-flow.js`
- canonical Edge Function TypeScript sources and their directly imported shared modules
- removal of obsolete duplicate JavaScript/TypeScript Edge Function copies only where a canonical source is present

### C. Database release artifacts (review required)

- timestamped production migrations only
- rollback SQL moved to `supabase/rollbacks/`
- test/check/cleanup SQL moved to `supabase/tests/`
- migration deployment allowlist and Supabase config when their contents match the release project

### D. Verification evidence (review required)

- tests directly covering the runtime and database candidates
- current release/security reports that describe verified live or local evidence

## Explicit exclusions

The following are outside the strict release allowlist unless separately reviewed and authorized:

- deletions under `TASKS/SECURITY/`
- `T1_CardRealm_IP_Partnership_PLAN.md`
- ad-hoc deployment/helper scripts (`deploy_*.py`, `set_*_secrets.py`, `start-server.py`)
- stale Q7/Q8/Q9 reports that describe an older branch state
- unrelated documentation or test deletion under the legacy `test/` directory
- local payment credential/sample bundles ignored by `.gitignore`

## Current safeguards

- repository-wide working-tree secret pattern scan: 0 matches (excluding `.git` and ignored local payment secret fixture)
- `git diff --check`: pass
- local runtime/contract tests: 11/11 pass
- local database/security static suites: 16/16 pass (including nested suites 107/107, 19/19, 12/12 and 99/99)
- no files staged
- no local commit created in this step
- no push or deployment performed

## Remaining gates

1. Revoke the historical leaked Clerk secret in the provider console after explicit final confirmation.
2. Review every candidate diff and remove files that are not required by the release dependency graph.
3. Run the candidate test suites and repeat the secret scan.
4. Stage only explicit path lists and inspect `git diff --cached` before each local commit.
5. Keep push/deploy blocked until a final release review and explicit authorization.
