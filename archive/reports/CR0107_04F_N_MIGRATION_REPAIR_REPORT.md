# CR0107-04F-N Migration Repair Execution Report

## Metadata
- **Task:** TASK-CR-0107-04F-N_MIGRATION_REPAIR_EXECUTION
- **Project:** `D:\codex\cardrealm\card-app`
- **Date:** 2026-08-05 (GMT+8)
- **CLI:** `2.111.0` (linked to `xybpcsmjjcnkjwfsuder`, auth functional)
- **Action performed:** `supabase migration repair --status applied --linked` for 64 versions
- **Forbidden in this task:** `db push` / `git push` — NOT performed. (Repair itself was authorized.)
- **Status:** WAITING CEO REVIEW

## 1. Execution — `migration repair`
```
$ npx supabase migration repair --status applied --linked <64 versions>
Initialising login role...
Connecting to remote database...
Repaired migration history: [ 2024010100000001 ... 2024010100000061
  20260801122630 20260801124633 20260801142033 20260802035915 20260802040518 ]
  => applied
Finished supabase migration repair.
Run supabase migration list to show the updated migration history.
EXIT=0
```
✅ All **64** versions were written as `applied` into the remote Beta
`schema_migrations` history table. No SQL was executed (repair only updates history
metadata — confirmed per 04F-K §3).

### 1a. Pre-repair fix required (0034 filename inconsistency)
The first repair attempt failed:
```
Connecting to remote database...
glob supabase/migrations/2024010100000034_*.sql: file does not exist
```
The authoritative 0034 file was named `20240101000034_*.sql` (14-digit prefix) while
the other 58 synthetic versions use a 16-digit prefix (`20240101000000XX`). The repair
glob for version `2024010100000034` could not find it.

**Fix applied (tracked rename, not a DB/push action):**
```
git mv supabase/migrations/20240101000034_tiered_market_system_authoritative.sql \
       supabase/migrations/2024010100000034_tiered_market_system_authoritative.sql
```
After the rename the glob resolved and the full repair succeeded. (This `git mv` staged
a rename in the index; it is NOT committed/pushed here — see §5.)

## 2. Verification — `supabase migration list`
Programmatic parse of the list output:
```
Total rows:        68
Applied (L=R):     64
Pending (L only):  4
Remote-only:       0
Pending versions:  ['20260802074652', '20260802100000', '20260802113000', '20260804230000']
```

### 2a. Acceptance vs Expected
| Metric | Expected | Actual | Result |
|--------|----------|--------|--------|
| Applied (Local = Remote) | 64 | 64 | ✅ |
| Pending (Local only) | 4 | 4 | ✅ |
| Remote-only orphans (would block `db push`) | 0 | 0 | ✅ |

✅ **Acceptance PASSED.** The 64 repaired versions align Local = Remote; the 4
undeployed real versions remain pending (Local present, Remote empty) and will be
deployed by the next `db push` (per 04F-K §1c deploy-set).

### 2b. Composition of the 64 applied
- **59 synthetic** `2024010100000001`–`2024010100000061` (gaps at 0046/0047, skipped as planned; 0034 now correctly 16-digit)
- **5 real orphans** `20260801122630`, `20260801124633`, `20260801142033`, `20260802035915`, `20260802040518`

### 2c. The 4 pending (deploy-set, NOT repaired — by design)
- `20260802074652_consignments_read_surface_lockdown`
- `20260802100000_recognition_product_identity`
- `20260802113000_card_collection_quantity_upsert`
- `20260804230000_rls_owner_scoped_restore_batch1` (CR0107-03A-1)

These were intentionally excluded from repair (per 04F-K) because live-DB probes
(04B/04C) showed they were never / only partially deployed. Marking them `applied`
would have created false history and caused `db push` to skip them (silent drift).
They will be applied for real by `db push`.

## 3. What repair did NOT do
- Did **NOT** create or alter any schema objects/tables/functions in Beta.
- Did **NOT** execute the `.sql` migration files.
- Only inserted/updated 64 `applied` rows in remote `schema_migrations`.

## 4. Prohibited actions — NOT performed
- `supabase db push` — NOT run
- `git push` — NOT run

## 5. Side effect — staged `git mv` (informational)
The 0034 rename is currently staged in the index (`git status` will show an `R`).
It is **not** committed or pushed in this task. Recommendation: include this rename in
the next migration-recovery commit (separate authorized action) so the repository
filename matches the canonical 16-digit version used in `schema_migrations`.

## 6. Next step (requires separate authorization)
1. (Authorized) `supabase db push` → deploys the 4 pending real migrations to Beta,
   achieving full **Local = Remote = 68**.
2. `supabase migration list` → re-verify all 68 aligned.
3. (Optional) targeted verification of the 4 newly-deployed objects in Beta.
