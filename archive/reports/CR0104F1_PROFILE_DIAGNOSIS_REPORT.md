# CR-0104-F1 Profile Creation Diagnosis Report

Date: 2026-07-30
Status: **DIAGNOSIS COMPLETE / WAITING REVIEW**

## Executive conclusion

The repository has no versioned mechanism that automatically creates public.profiles after an auth.users insert.

The original schema allowed an authenticated client to insert its own profile, but the current registration frontend never performs that insert. Migration 0048 then removed direct authenticated INSERT access while assuming a trusted Auth synchronization path already existed. No such trigger/function/RPC is present in migrations or setup scripts.

Observed Beta behavior confirms the gap: CR-0104-E created and logged in a new Auth user successfully, but an own-profile SELECT returned zero rows.

## 1. Original design

### Table relationship

The original setup scripts define:

- public.profiles.id as UUID primary key.
- public.profiles.id references auth.users(id) ON DELETE CASCADE.
- username is UNIQUE and NOT NULL.
- One auth.users identity may have at most one matching profiles row.

This is an extension-table relationship, not automatic synchronization by itself. A foreign key validates an inserted profile ID but does not create the row.

### Original creation path

supabase-setup.sql and related setup files create an RLS policy similar to:

- authenticated user may INSERT when auth.uid() = profiles.id.

No Auth trigger is defined to create profiles. The implied original design was client self-service INSERT after signup.

### Frontend behavior

login.html:88 calls only:

- db.auth.signUp({ email, password })
- completeLogin when a session is returned

It does not insert into profiles and does not call a profile-creation RPC.

Therefore even before 0048, the checked-in registration implementation did not complete the original client-insert design.

## 2. Migration scan

### Profile-related triggers/functions found

The repository contains:

- update_profiles_updated_at: BEFORE UPDATE timestamp trigger.
- trg_protect_sensitive_profile: BEFORE UPDATE security trigger.
- protect_sensitive_profile_fields(): protects role/admin-sensitive fields.
- update_my_profile(username, avatar_url): controlled UPDATE RPC.
- require_admin and admin RPCs that read existing profile roles.

These operate only on an existing profiles row. None creates a new row after auth signup.

### Auth-user triggers found

Other migrations create auth.users AFTER INSERT triggers for supporting records such as wallets, points and AI/risk state. No equivalent profiles trigger/function was found.

### Missing objects

No versioned occurrence was found for:

- handle_new_user or equivalent profile creator.
- AFTER INSERT ON auth.users -> INSERT public.profiles.
- create_profile/create_my_profile RPC.
- INSERT INTO public.profiles from a trusted registration function.

A trigger created manually outside the repository cannot be ruled out from source alone, but the Beta signup result proves no effective mechanism created the tested profile.

## 3. Current Beta state

Evidence from CR-0104-E:

- signup HTTP 200.
- login HTTP 200.
- authenticated own-profile query HTTP 200.
- rows returned: 0.
- the same user could save a user_collections record.

Interpretation:

- Auth account creation works.
- RLS own-row SELECT works but has no row to return.
- Absence is not an RLS SELECT false-negative; the user can query safely and sees zero rows.
- Downstream code that joins profiles may omit this user from marketplace views and role-dependent paths.

The exact remote trigger catalog was not modified or queried through privileged SQL in this audit. Behavioral evidence is sufficient to conclude that automatic creation is currently ineffective.

## 4. Impact of migration 0048

0048 performs all of the following:

- drops historical profiles INSERT policies.
- revokes INSERT from authenticated.
- grants authenticated SELECT only.
- grants UPDATE only on username and avatar_url.
- creates no INSERT policy.
- states that profile creation must remain in an existing trusted Auth synchronization path.

### Security effect

The restriction is correct for preventing callers from injecting role, email, merchant_status or other sensitive fields during profile creation.

### Functional effect

Because the assumed trusted synchronization path does not exist in the repository:

- frontend self-insert is now impossible.
- the current frontend does not attempt self-insert anyway.
- new Auth users remain without profiles.
- profile-dependent joins, admin role checks and marketplace seller display can fail or omit users.

0048 does not block a properly implemented SECURITY DEFINER Auth trigger owned by a privileged database role. It blocks only direct authenticated table INSERT. The defect is the missing trusted creator, not the own-row SELECT/UPDATE policies.

## 5. Missing point

The missing lifecycle step is:

auth.users INSERT
-> trusted server-side profile initializer
-> public.profiles row with id = auth user ID
-> subsequent own SELECT/UPDATE

The initializer must also satisfy username UNIQUE NOT NULL. It needs a deterministic collision-safe username derived from approved metadata or the user UUID, rather than trusting arbitrary role/security fields from the client.

## 6. Repair recommendations

### Preferred: new reviewed Auth trigger migration

Create a separate migration that:

1. Defines a narrowly scoped SECURITY DEFINER function with a fixed search_path.
2. Inserts only safe initial columns: id, generated username and optionally avatar_url from approved metadata.
3. Sets role and other sensitive fields from server-owned defaults only.
4. Uses collision-safe username generation.
5. Is idempotent, for example with ON CONFLICT (id) DO NOTHING.
6. Revokes direct EXECUTE where appropriate.
7. Adds an AFTER INSERT trigger on auth.users.
8. Leaves 0048 SELECT/UPDATE restrictions unchanged.

Do not restore direct authenticated INSERT to profiles.

### Backfill

After trigger review, use a separately approved migration to backfill auth.users rows missing profiles. Record row counts before and after. Do not overwrite existing profile usernames or roles.

### Alternative

If an auth.users trigger is operationally unacceptable, implement a controlled create_my_profile RPC:

- derives user ID only from auth.uid().
- accepts no role/email/merchant fields.
- validates/generates username server-side.
- is idempotent and SECURITY DEFINER with fixed search_path.

The trigger is preferred because it closes the lifecycle atomically and does not depend on frontend behavior.

### Required tests

1. New signup produces exactly one profiles row.
2. Duplicate/retry does not create a second row.
3. User can SELECT own profile.
4. User cannot SELECT another profile.
5. User cannot set role or merchant/admin fields.
6. Existing Auth users without profiles are backfilled exactly once.
7. Admin require_admin behavior remains unchanged.
8. User deletion cascades to profiles.
9. Registration failure rolls back rather than leaving partial identity state, where supported.

## Risk rating

| Risk | Severity |
|---|---:|
| New users lack profiles | P1 |
| Profile-dependent marketplace joins omit users | P1 |
| Role-dependent application behavior cannot initialize normally | P1 |
| Weakening 0048 to restore client INSERT could reintroduce privilege injection | P0 if attempted |
| Missing migration-backed ownership of profile lifecycle | P1 |

## Boundaries

No code, database, RLS, trigger or RPC was modified. No commit or push was performed.