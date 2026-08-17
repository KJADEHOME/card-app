# CR-0104-G-RETRY Core Flow Revalidation Report

Date: 2026-07-30
Environment: Cardrealm Beta Supabase
Result: **FAIL**

## Test identity and safety boundary

- Run ID: `ms6bcxpp1ef778`
- Test user ID: `0e45dac3-3b9f-4c0d-9efb-4964d1713f1a`
- Test collection ID: `a582e6d1-197e-4221-8451-702cdc668d0a`
- Credentials were generated in process memory and were not written to disk or this report.
- No payment or real marketplace order was attempted.
- The order RPC probe used a nonexistent consignment UUID.

The Beta test Auth user, profile and collection remain in the environment because cleanup was not authorized.

## Results

| Step | Observed result | Classification |
|---|---|---|
| New-user registration | HTTP 200; Auth user and session returned | PASS |
| Profile synchronization | HTTP 200; exactly one own profile returned | PASS |
| Safe role initialization | Profile role was `user`; submitted `super_admin` metadata was ignored | PASS |
| Password login | HTTP 200; session returned; user ID matched | PASS |
| AI scan transport/auth | HTTP 200; authenticated request accepted; image hash returned | PASS |
| AI recognition business result | `status=failed`, `card_type=UNKNOWN`, confidence `0.1` | FAIL |
| Card save | `complete_card_entry` HTTP 200; success=true | PASS |
| `user_collections` | HTTP 200; one row; owner matched test user | PASS |
| `portfolio_items` | HTTP 200; zero rows | FAIL |
| `user_portfolio` | HTTP 200; zero rows | FAIL |
| Marketplace read | `secondary_market_list` HTTP 200; zero rows | PASS API / EMPTY DATA |
| `create_marketplace_order` | HTTP 404, `PGRST202`; function absent from schema cache | FAIL |

## Profile-fix verification

The 0049 registration path is operational in Beta:

1. Signup created an Auth identity.
2. Immediate authenticated lookup returned exactly one matching profile.
3. The profile defaulted to `role=user`.
4. User-controlled `role=super_admin` and merchant metadata were not propagated.

This confirms the new-user synchronization behavior requested by 0049. This flow did not independently recount the historical 0050 backfill population.

## AI scan

The deployed `ai-scan` Function accepted the valid JWT and returned HTTP 200. The supplied repository image produced a valid response envelope and image hash, but recognition ended as `failed/UNKNOWN` with confidence 0.1.

Authentication and Function reachability pass; usable card recognition does not pass for this test input.

## Collection and portfolio consistency

`complete_card_entry` successfully created one collection owned by the test user. Subsequent reads showed:

- `user_collections`: 1
- `portfolio_items`: 0
- `user_portfolio`: 0

The saved collection therefore did not produce an observable portfolio asset or aggregate during this flow. No synchronization RPC was called because the task prohibited database/RPC changes and requested validation of the existing business closure.

## Marketplace and order status

`secondary_market_list` was reachable without an API or RLS error, but returned no listings.

The authenticated `create_marketplace_order` probe returned:

- HTTP 404
- PostgREST code `PGRST202`
- function `public.create_marketplace_order(p_consignment_id, p_idempotency_key)` not found in schema cache
- real order created: no

## Findings and severity

| Finding | Severity | Beta blocking |
|---|---:|---:|
| New-user Auth-to-profile synchronization now works safely | PASS | No |
| AI recognition did not produce a usable card result | P1 | Yes for AI-first flow |
| Saved collection did not generate portfolio records | P1 | Yes for asset closure |
| `create_marketplace_order` RPC remains unavailable | P1 | Yes for transaction creation |
| Marketplace list is empty | P2 | Depends on Beta inventory plan |
| Test user/profile/collection remain in Beta | P3 | No; cleanup recommended |

## Decision

**FAIL — the profile onboarding defect is fixed, but the complete Beta user loop still does not close through AI recognition, portfolio generation and marketplace order creation.**

## Boundaries

No source code, migration, schema, RLS policy, RPC definition, AI logic or secret was modified. No commit or push was performed.
