# CR-0104-F3 Profile Backfill Report

Date: 2026-07-30
Status: **CODE COMPLETE / NOT EXECUTED / WAITING REVIEW**

## Scope

Added `supabase/migrations/0050_profile_backfill.sql` to create profiles for historical `auth.users` rows that currently have no matching `public.profiles` row.

The migration has not been run against staging or production. Therefore actual before, inserted and after counts are not yet available.

## Selection and write boundary

The source set is selected with `auth.users LEFT JOIN public.profiles` and `WHERE profiles.id IS NULL`.

Only these columns are inserted:

- `id`
- `username`
- `avatar_url`
- `role`, explicitly fixed to `user`

Existing profile rows are never updated. Auth metadata cannot supply role, admin, merchant or permission values. The migration creates no admin account and makes no merchant-status change.

## Data normalization

The username rule matches migration 0049: approved username metadata, then email prefix, then `user`; lowercase and safe-character normalization; full UUID suffix for uniqueness.

`avatar_url` accepts only `avatar_url` or `picture` metadata, trims it and limits it to 2048 characters. Empty values become `NULL`.

## Verification produced by the migration

The migration emits PostgreSQL notices for:

- missing profiles before
- profiles inserted
- missing profiles after

It requires `inserted = before` and `after = 0`. Any mismatch raises an exception and rolls back the transaction.

## Safety and deployment state

- Transactional and fail-closed.
- Insert-only; `ON CONFLICT (id) DO NOTHING` provides additional existing-row protection.
- No RLS policy, trigger, RPC, table structure, existing role or merchant field is changed.
- No Supabase connection, migration execution, commit or push was performed.

## Review recommendation

Run 0050 first in staging and capture all three notice counts. Proceed to production only after confirming 0049 is already applied and staging reports equal before/inserted counts with zero missing rows after.
