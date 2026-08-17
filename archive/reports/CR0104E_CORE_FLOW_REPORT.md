# CR-0104-E Core User Flow Report

Validation date: 2026-07-29
Environment: Cardrealm Beta
Overall result: **FAIL**

## Test identity and data boundary

A unique random Beta test account was created. Credentials were held only in process memory and were not written to disk or reports.

- Test run ID: ms69u9wt
- Test user ID: ba642494-758f-4c0f-9a69-91401cc065b2
- Test image: platform-qrcode.jpg
- Persistent test data created: one Auth user and one user_collections row
- Real marketplace order created: no
- Payment attempted: no
- Database schema/RPC/code changed: no

The test account and collection remain in Beta because no admin cleanup credential was available and destructive cleanup was not authorized.

## Flow results

| Step | HTTP/result | Classification |
|---|---|---|
| 1. Auth registration | HTTP 200; user and session returned | PASS |
| 2. Auth login | HTTP 200; authenticated session returned | PASS |
| 3. profiles creation | Own-profile SELECT HTTP 200 but zero rows | FAIL |
| 4. Real ai-scan call | HTTP 200; request authenticated; business status failed, card_type ERROR, no image hash | FAIL |
| 5. Card save | complete_card_entry HTTP 200; success=true; collection ID returned | PASS |
| 6. portfolio_items generation | Direct query used a non-existent current_value field and returned HTTP 400; local contract has no automatic complete_card_entry sync | BLOCKED / DESIGN GAP |
| 7. user_portfolio calculation | HTTP 200, zero rows | FAIL |
| 8. Marketplace read | secondary_market_list HTTP 200, zero rows | PASS API / EMPTY DATA |
| 9. create_marketplace_order | Authenticated RPC request returned HTTP 404; no order ID and no real order created | FAIL |

## Detailed validation

### Auth and profiles

Registration and password login work without an RLS error. However, registration did not create a public.profiles row for the new Auth user. Migration 0048 intentionally removed direct authenticated INSERT, so the expected trusted Auth synchronization path is missing or inactive.

Result: Auth PASS, profile onboarding FAIL.

### AI scan

The v22 Function accepted the valid user JWT and returned HTTP 200, proving the authentication boundary did not block the normal caller. The business response was:

- success=true at the transport/workflow envelope
- status=failed
- card_type=ERROR
- image_hash absent

The request reached the AI flow, but recognition did not produce a usable result. The exact external/internal cause was not exposed by the safe result summary.

Result: authentication PASS; real AI recognition FAIL.

### Card persistence

The fallback-capable complete_card_entry RPC saved the scan result:

- HTTP 200
- success=true
- collection_id returned
- subsequent user_collections query returned exactly one row
- row owner matched the authenticated test user

Result: card persistence PASS despite AI failure.

### Portfolio

The code contract separates collection saving from portfolio synchronization:

- complete_card_entry writes user_collections.
- sync_collections_to_portfolio is a separate database function.
- no frontend call or automatic trigger connecting complete_card_entry to that function was found.
- user_portfolio returned zero rows for the test user.

The first portfolio_items probe also selected current_value, which is not a portfolio_items column; the canonical fields are current_price, profit_loss and profit_percent. Because the ephemeral credentials were not persisted, the corrected authenticated query was not repeated.

Result: automatic portfolio generation is not demonstrated; user_portfolio calculation FAIL.

### Marketplace

Authenticated secondary_market_list read returned HTTP 200 without an RLS or API error. The result set was empty for the probe.

The create_marketplace_order RPC request used a guaranteed nonexistent consignment UUID, specifically to avoid creating a real order. The endpoint returned HTTP 404 rather than the expected authenticated business response such as Listing unavailable. No order was created.

The local 0045 migration defines create_marketplace_order but remains outside the confirmed deployed migration set. This is consistent with the endpoint absence.

Result: browse API PASS; order RPC availability FAIL. Real-order creation was intentionally not tested.

## Data consistency

| Check | Result |
|---|---|
| Auth user ID matches collection owner | PASS |
| Profile row exists for Auth user | FAIL |
| Collection row exists after save | PASS |
| AI image hash links scan/save | FAIL; hash absent |
| Portfolio item linked to collection | NOT PROVEN |
| user_portfolio aggregates assets | FAIL; zero rows |
| Marketplace API read has no error | PASS |
| No real order/payment created | PASS |

## Findings

1. P1: new Auth users do not receive profiles rows.
2. P1: real ai-scan returned ERROR/failed for a valid image/JWT.
3. P1: saved collections do not automatically produce observable portfolio/user_portfolio records.
4. P1: create_marketplace_order endpoint is unavailable (HTTP 404).
5. P2: portfolio test/client terminology includes current_value, but the canonical schema uses current_price.
6. P2: Beta currently contains the isolated test user and collection pending approved cleanup.

## Decision

**FAIL**. Authentication and fallback card persistence work, but the requested business loop does not close through profile, AI recognition, portfolio and order creation.