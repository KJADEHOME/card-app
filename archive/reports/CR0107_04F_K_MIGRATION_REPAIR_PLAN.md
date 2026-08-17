# CR0107-04F-K Migration Repair Plan

## Metadata
- Task: TASK-CR-0107-04F-K_MIGRATION_REPAIR_PLAN
- Project: D:\codex\cardrealm\card-app
- Committed recovery chain: branch `release-beta-preparation`, commit `29bd63f`
- Action in this task: **PLAN ONLY** — `supabase migration repair` is NOT executed.
- Forbidden in this task: `migration repair` / `db push` / `git push` — all NOT performed.
- Status: WAITING CEO REVIEW

## 1. Candidate set — 68 versions requiring reconciliation
The committed migration recovery chain contains 68 local files that must be reconciled into the remote `schema_migrations` history so that `supabase db push` no longer tries to re-apply already-deployed migrations and no remote-only orphans remain.

### 1a. 59 synthetic `202401010000XX` (versions 0001–0061, gaps at 0046/0047; 0034 = authoritative)
```
2024010100000001
2024010100000002
2024010100000003
2024010100000004
2024010100000005
2024010100000006
2024010100000007
2024010100000008
2024010100000009
2024010100000010
2024010100000011
2024010100000012
2024010100000013
2024010100000014
2024010100000015
2024010100000016
2024010100000017
2024010100000018
2024010100000019
2024010100000020
2024010100000021
2024010100000022
2024010100000023
2024010100000024
2024010100000025
2024010100000026
2024010100000027
2024010100000028
2024010100000029
2024010100000030
2024010100000031
2024010100000032
2024010100000033
2024010100000034
2024010100000035
2024010100000036
2024010100000037
2024010100000038
2024010100000039
2024010100000040
2024010100000041
2024010100000042
2024010100000043
2024010100000044
2024010100000045
2024010100000048
2024010100000049
2024010100000050
2024010100000051
2024010100000052
2024010100000053
2024010100000054
2024010100000055
2024010100000056
2024010100000057
2024010100000058
2024010100000059
2024010100000060
2024010100000061
```

### 1b. 9 real `202608*` migrations
```
20260801122630
20260801124633
20260801142033
20260802035915
20260802040518
20260802074652
20260802100000
20260802113000
20260804230000
```

### 1c. Classification — REPAIR vs DEPLOY (CRITICAL)
Blindly running `repair --status applied` on all 68 is unsafe:
- `supabase migration repair --status applied <v>` only **writes a row** into remote `schema_migrations` marking `v` as applied. It does **NOT** execute the migration SQL.
- Therefore repairing a version that is NOT actually present in the live database creates a **FALSE "applied" record**. A subsequent `db push` will then SKIP that migration, leaving the schema permanently missing those changes (silent drift).

Live-DB evidence from CR0107-04B / 04C (read-only probes) shows 4 of the 9 real `202608*` versions were never (or only partially) deployed to Beta:
- `20260802100000_recognition_product_identity` → 9 target objects all absent → **completely undeployed**
- `20260802113000_card_collection_quantity_upsert` → functions present, columns/constraint absent → **partially undeployed**
- `20260802074652_consignments_read_surface_lockdown` → REVOKE + column GRANT not effective → **undeployed**
- `20260804230000_rls_owner_scoped_restore_batch1` (CR0107-03A-1) → not in remote tracking → **pending deploy**

**Repair set (64 versions) = 59 synthetic + 5 real orphans already in remote tracking:**
- 59 synthetic (§1a)
- 5 real orphans: `20260801122630`, `20260801124633`, `20260801142033`, `20260802035915`, `20260802040518` (the prior "remote orphans"; local files now match their version strings after the 04E drift rename + 04D-C refund restore)

**Deploy set (4 versions, do NOT repair — let `db push` apply them):**
- `20260802074652`, `20260802100000`, `20260802113000`, `20260804230000`

> NOTE for CEO: If you choose to repair all 68 anyway, you MUST follow with a forced re-apply of these 4 (they will otherwise be skipped forever by `db push`). The recommended path is the 64/4 split above.

## 2. `supabase migration repair --status applied` execution
### 2a. Prerequisites (must be satisfied before any execution)
- Valid Supabase PAT with write access to the Beta project (ref `xybpcsmjjcnkjwfsuder`). ⚠️ The previously-used PAT `sbp_6fd043…` was observed returning `401 Unauthorized` — a fresh token is required.
- `supabase link` to the Beta project (or `SUPABASE_ACCESS_TOKEN` + `--project-ref xybpcsmjjcnkjwfsuder`).
- Working tree on commit `29bd63f` so local migration files resolve correctly.

### 2b. Repair command (64 versions, chronological — synthetic block then real-orphan block)
```
supabase migration repair --status applied \
  2024010100000001 2024010100000002 2024010100000003 2024010100000004 2024010100000005 2024010100000006 2024010100000007 2024010100000008 2024010100000009 2024010100000010 2024010100000011 2024010100000012 2024010100000013 2024010100000014 2024010100000015 2024010100000016 2024010100000017 2024010100000018 2024010100000019 2024010100000020 2024010100000021 2024010100000022 2024010100000023 2024010100000024 2024010100000025 2024010100000026 2024010100000027 2024010100000028 2024010100000029 2024010100000030 2024010100000031 2024010100000032 2024010100000033 2024010100000034 2024010100000035 2024010100000036 2024010100000037 2024010100000038 2024010100000039 2024010100000040 2024010100000041 2024010100000042 2024010100000043 2024010100000044 2024010100000045 2024010100000048 2024010100000049 2024010100000050 2024010100000051 2024010100000052 2024010100000053 2024010100000054 2024010100000055 2024010100000056 2024010100000057 2024010100000058 2024010100000059 2024010100000060 2024010100000061 \
  20260801122630 20260801124633 20260801142033 20260802035915 20260802040518
```
> Order is non-functional for `repair`. If a shell argument-length limit is hit, split into two commands (synthetic batch, then real-orphan batch). All 59 synthetic are listed in §1a.

### 2c. Idempotency
Re-running `repair --status applied` on an already-applied version is a no-op (upsert on the version primary key). Safe to re-run if interrupted.

## 3. Confirmation — repair does NOT execute SQL
- `supabase migration repair --help`: "Repair the migration history table." It operates solely on `schema_migrations` rows.
- Verified in CR0107-04F (MIGRATION_TRACKING_REPAIR_PLAN): `--status applied` only INSERTs/UPDATEs rows in `schema_migrations`; it never loads or runs the `.sql` migration files.
- The Beta database schema/objects are changed ONLY by a subsequent `db push`, never by repair.
- Caveat: repair DOES write to the live `schema_migrations` table on Beta — it is a live mutation of history metadata and therefore must be explicitly authorized as a separate step from this plan.

## 4. Acceptance — `supabase migration list` → Local = Remote
Run (after repair, before `db push`):
```
supabase migration list
```

### 4a. Per-version acceptance (repair step)
- For the 64 repaired versions: **Remote** column shows applied; **Local** column shows the migration present.
- For the 4 deploy-target versions: **Local** present, **Remote** empty — EXPECTED (they will be deployed by the next `db push`, not by repair).

### 4b. Final acceptance (after the subsequent `db push` of the 4)
All 68 versions show **Local = Remote = applied**. No Local-only entries (would be re-run) and no Remote-only orphans (would block `db push`).

### 4c. Pre-`db-push` gate
Before running `db push`, confirm via `supabase migration list` that there are NO remote versions lacking a local file. (Per CR0107-04C, the 5 prior remote orphans now all have matching local files, so this gate should pass.)

## 5. Execution order summary
1. (Prereq) Obtain valid PAT; `supabase link` to Beta ref `xybpcsmjjcnkjwfsuder`.
2. `supabase migration repair --status applied` → 64 versions (§2b).
3. `supabase migration list` → verify §4a (64 applied, 4 pending).
4. (Separate authorized task) `supabase db push` → deploys the 4 pending (§1c), achieving full Local=Remote.
5. `supabase migration list` → verify §4b (all 68 aligned).

## 6. Prohibited actions — NOT performed in this task
- `supabase migration repair` — NOT run (plan only)
- `supabase db push` — NOT run
- `git push` — NOT run
