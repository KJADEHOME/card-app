# CR-0104-F2 Profile Sync Report

Date: 2026-07-30
Status: **CODE COMPLETE / NOT DEPLOYED / WAITING REVIEW**

## Implementation

Added supabase/migrations/0049_auth_profile_sync.sql.

The migration:

- keeps 0048 direct-client INSERT revocation intact.
- sets profiles.role default to user.
- creates public.handle_new_user() as SECURITY DEFINER with an empty fixed search_path.
- inserts only id, username and avatar_url.
- creates trg_auth_profile_sync AFTER INSERT ON auth.users.
- revokes direct function execution from PUBLIC, anon and authenticated.
- asserts anon/authenticated still lack profiles INSERT.

No role, merchant, admin, disabled or permission field is accepted from Auth metadata or inserted by the function. User-controlled role/merchant metadata in the test fixture is ignored.

## Username and avatar rules

Username is derived from approved username metadata, then email prefix, then user. It is lowercased, restricted to a-z/0-9/underscore, and suffixed with the full user UUID for collision safety.

avatar_url is taken only from avatar_url or picture metadata and truncated to 2048 characters. Empty values become NULL.

## Idempotency

The profile insert uses ON CONFLICT (id) DO NOTHING. Existing profiles, including admin/super_admin rows, are not overwritten.

## Tests

Added tests/cr0104f2_auth_profile_sync_test.sql.

Transactional cases:

- A: new auth.users row creates exactly one profile, unsafe metadata is ignored and role defaults to user.
- B: ordinary authenticated user cannot INSERT profiles.
- C: user can update own username/avatar_url but cannot update role.
- D: admin and super_admin still pass require_admin.

The test creates isolated Auth fixtures and finishes with ROLLBACK.

## Deployment state

Migration and database tests were not executed. No online database, RLS, trigger or RPC was modified.

## Review notes

Before deployment, run a staging preflight to confirm the current auth.users schema accepts the fixture columns and capture existing trigger names. After 0049, backfill existing Auth users missing profiles through a separate approved migration; 0049 intentionally handles new users only.