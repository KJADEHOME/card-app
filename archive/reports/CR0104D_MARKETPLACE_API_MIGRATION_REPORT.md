# CR-0104-D Marketplace API Migration Report

Date: 2026-07-29
Status: **CODE COMPLETE / NOT DEPLOYED / WAITING REVIEW**

## Modified file

- marketplace.html

No database, view, RPC, payment state or transaction state-machine file was modified.

## Replacement

| Item | Count |
|---|---:|
| market_list_with_seller references before | 1 |
| market_list_with_seller references after | 0 |
| secondary_market_list references after | 1 |
| Endpoint-name replacements | 1 |
| Required field/query adaptations | 5 |

The endpoint at marketplace.html was migrated from market_list_with_seller to secondary_market_list.

## Field compatibility

### Seller information

| Frontend need | Old contract | secondary_market_list | Resolution |
|---|---|---|---|
| seller_id | seller_id | seller_id | Direct |
| seller display name | seller_name | seller_name | Direct |
| platform-sale flag | is_platform_sale | listing_source | Mapped listing_source === platform |
| platform-first ordering | seller_weight | listing_source | Mapped to listing_source ascending, then requested sort |
| merchant_name | merchant_name | Missing | Existing seller_name fallback remains |
| merchant_verified | merchant_verified | Missing | Verified-merchant badge unavailable |
| seller_weight | seller_weight | Missing | Exact merchant ranking unavailable |

The new view can preserve platform-first ordering but cannot preserve the old verified-merchant weighting because it does not expose merchant verification fields. This is a non-blocking display/ranking difference, not a transaction change.

### Card information

| Field | Status |
|---|---|
| card_name | Compatible |
| card_name_en | Compatible |
| card_image | Compatible |
| series | Compatible |
| rarity | Compatible |
| card_category | Compatible |
| condition | Compatible |
| description | Compatible |

### Price information

| Field | Status |
|---|---|
| asking_price | Compatible |
| shipping_fee | Compatible |
| mark_price | Compatible |
| latest_mark_price | Compatible |
| price_source | Compatible |
| price_vs_mark_pct | Compatible |

### Listing information

| Frontend need | secondary_market_list | Resolution |
|---|---|---|
| id / _id | consignment_id | Mapped to id and _id |
| listed_at | listed_at | Direct |
| status | status | Direct |
| quantity | quantity | Direct |
| is_platform_sale | listing_source | Compatibility boolean mapped in frontend |
| tags/view counts | Present | Direct |

## Query changes

- Platform filter: is_platform_sale = true -> listing_source = platform.
- Platform-priority sorting: seller_weight -> listing_source ascending.
- Detail/purchase identity: c.id -> c.consignment_id through compatibility mapping.
- Existing create_marketplace_order RPC call and p_consignment_id remain unchanged.

## Tests

### Static checks

- Old endpoint removed: PASS.
- New endpoint appears exactly once: PASS.
- seller_weight query removed: PASS.
- listing_source filter present: PASS.
- consignment_id mapping present: PASS.
- platform flag mapping present: PASS.
- purchase RPC preserved: PASS.
- git diff whitespace check: PASS.

### Existing regressions

- tests/trading-flow-validation-test.js: PASS.
- tests/e2e/test_cr0101_static_contracts.js: PASS.

### Read-only remote API checks

All requests used limit=0 and made no data changes:

| Query | Result |
|---|---|
| listing_source asc + listed_at desc | HTTP 200 |
| listing_source asc + asking_price asc | HTTP 200 |
| listing_source asc + asking_price desc | HTTP 200 |
| listing_source = platform | HTTP 200 |

## Remaining difference

secondary_market_list does not expose merchant_name, merchant_verified or an exact seller_weight. Marketplace core listing, detail ID and purchase routing are compatible after the frontend mapping, but verified-merchant badge/ranking is degraded. Restoring that presentation requires a separately reviewed API contract decision; this task did not modify the database.

## Boundaries

No commit, push or deployment was performed.