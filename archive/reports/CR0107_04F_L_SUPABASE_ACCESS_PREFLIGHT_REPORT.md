# CR0107-04F-L Supabase Access Pre-flight Report

## Metadata
- **Task:** TASK-CR-0107-04F-L_SUPABASE_ACCESS_PREFLIGHT
- **Project:** `D:\codex\cardrealm\card-app`
- **Date:** 2026-08-05 (GMT+8)
- **Action in this task:** Read-only / diagnostic environment check only. `supabase migration repair` is NOT executed.
- **Forbidden in this task:** `migration repair` / `db push` / `git push` — all NOT performed.
- **Status:** WAITING CEO REVIEW

## 1. Supabase CLI version
```
$ npx supabase --version
2.111.0
```
CLI present and runnable. (Note: every invocation emits a harmless
`NODE_TLS_REJECT_UNAUTHORIZED=0` TLS warning — this is an environment-injected
sandbox setting, not a task issue.)

## 2. Login / authentication status
```
$ npx supabase projects list
LINKED | ORG ID               | REFERENCE ID         | NAME              | REGION
       | colzvzbrylblcmoctqiw | jipgzavuxvnaisgxcvts | cardrealm-sandbox | Northeast Asia (Seoul)
       | colzvzbrylblcmoctqiw | xybpcsmjjcnkjwfsuder | card app          | Northeast Asia (Seoul)
```
- **Authentication is FUNCTIONAL.** The CLI reached the Supabase API and returned
  live project data for the Beta project `card app` = ref `xybpcsmjjcnkjwfsuder`.
- **Credential source:** No `SUPABASE_ACCESS_TOKEN` env var, no `~/.supabase/auth.json`.
  The CLI authenticates via a session stored in the OS credential store (established
  by a prior `supabase login`). The previously-expired PAT `sbp_6fd043…` is **NOT** used
  and is irrelevant here.
- **Write capability not yet proven:** `projects list` is a read. `migration repair`
  is a Management-API write. The same logged-in account owns the project, so write
  should succeed, but it should be confirmed at repair time (per 04F-K plan note).

## 3. Project link — xybpcsmjjcnkjwfsuder  ⚠️ BLOCKER
- `supabase/config.toml` contains **no `project_id`** entry.
- `supabase projects list` showed the **LINKED column empty** for both projects.
- **Conclusion: the working directory is NOT linked to `xybpcsmjjcnkjwfsuder`.**

> This blocks `supabase migration repair --linked`, which requires a linked project.
> **Required pre-step (separate authorized action, before any repair):**
> ```
> npx supabase link --project-ref xybpcsmjjcnkjwfsuder
> ```
> (Uses the current OS-credential session; persists the link in the working dir.)

## 4. Migration folder — supabase/migrations
```
total top-level entries : 69   (68 .sql + 1 _archive/ subfolder)
  synthetic 202401010000XX : 59
  real     202608*         : 9
  _archive/0034_redundant  : 4  (subfolder — ignored by CLI, NOT scanned as migrations)
```
- All 68 top-level `.sql` files (59 synthetic + 9 real) match the 04F-K plan exactly.
- The 4 deploy-set real files are present on disk and will be deployed by `db push`
  (NOT repaired):
  - `20260802074652_consignments_read_surface_lockdown.sql` ✅
  - `20260802100000_recognition_product_identity.sql` ✅
  - `20260802113000_card_collection_quantity_upsert.sql` ✅
  - `20260804230000_rls_owner_scoped_restore_batch1.sql` ✅
- The `_archive/0034_redundant/` subfolder is **not** treated as migrations by the
  CLI (verified: 0 `.sql` at top level of `_archive/`), so it will not pollute
  `migration repair` / `db push` / `migration list`.

## 5. Repair command — syntax verified, NOT run
```
$ npx supabase migration repair --help
DESCRIPTION
  Repair the migration history table.
USAGE
  supabase migration repair [flags] <version...>
FLAGS
  --status choice     Version status to update. (choices: applied, reverted)
  --db-url string     Repairs migrations of the database specified by the connection string
  --linked            Repairs the migration history of the linked project.
  --local             Repairs the migration history of the local database.
  --password, -p      Password to your remote Postgres database.
```
- **Syntax is valid.** The command is runnable.
- **CRITICAL CORRECTION vs 04F-K plan:** v2.111 `repair` does **NOT** accept a
  `--project-ref` argument (the plan's `SUPABASE_ACCESS_TOKEN + --project-ref` form
  will fail). The correct remote-targeting forms are:
  - **Path A (recommended):** after `supabase link`, use `--linked`:
    ```
    npx supabase migration repair --status applied --linked \
      2024010100000001 ... 2024010100000061 \
      20260801122630 20260801124633 20260801142033 20260802035915 20260802040518
    ```
  - **Path B (fallback, direct DB):** bypass link/API using a direct connection string
    (needs the Beta DB password; writes `schema_migrations` directly):
    ```
    npx supabase migration repair --status applied \
      --db-url "postgresql://postgres:<PASSWORD>@db.xybpcsmjjcnkjwfsuder.supabase.co:5432/postgres?sslmode=require" \
      <64 versions...>
    ```
- **Repair does NOT execute SQL** — it only writes rows into remote
  `schema_migrations` (confirmed in 04F-K §3). The Beta schema is unchanged by repair;
  only a subsequent `db push` mutates schema.
- **This task did NOT run the command** (forbidden).

## 6. Other environment notes
- **Docker absent:** `supabase status` fails with `docker: command not found`.
  This blocks local-only commands (`db start`, `db reset`, `status`). It does **NOT**
  affect remote `migration repair --linked`, `db push`, or `migration list`, which
  operate over the API / remote Postgres. (Consequence: the optional 04F-K "db reset
  verification" step is currently unavailable in this environment.)

## 7. Pre-flight verdict
| Check | Result |
|-------|--------|
| CLI present | ✅ 2.111.0 |
| Auth functional | ✅ (live Beta data returned) |
| Project linked | ❌ NOT linked — **must `supabase link` first** |
| Migration files intact | ✅ 68 .sql (59+9) + safe `_archive/` |
| Repair syntax valid | ✅ (use `--linked` or `--db-url`, not `--project-ref`) |
| Repair executed? | ❌ No (forbidden) |

**Verdict: NOT READY to run repair yet.** Required pre-steps (each a separate
authorized action):
1. `supabase link --project-ref xybpcsmjjcnkjwfsuder` (or use Path B `--db-url`).
2. Confirm Management-API write capability (account owns the project — expected OK).
3. Then run the 04F-K repair (64 versions), then `supabase migration list` to verify.

## 8. Prohibited actions — NOT performed
- `supabase migration repair` — NOT run (syntax only verified)
- `supabase db push` — NOT run
- `git push` — NOT run
