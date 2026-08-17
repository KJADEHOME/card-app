# CR-0104-C API Endpoint Audit Report

Date: 2026-07-29
Status: **AUDIT COMPLETE / WAITING REVIEW**

## Scope

Audited two reported PostgREST endpoints without changing code, database, RPCs or frontend:

1. market_list_with_seller
2. consignment_list

Methods: local migration scan, frontend HTML/JS scan, exact read-only PostgREST relation/RPC probes, and comparison with known replacement/current relations.

## 1. market_list_with_seller

### Local migration history

| Location | Action |
|---|---|
| supabase/migrations/0032_merchant_role_platform_stock_live_sync.sql:607 | CREATE OR REPLACE VIEW public.market_list_with_seller |
| supabase/migrations/0032_merchant_role_platform_stock_live_sync.sql:667 | GRANT SELECT to authenticated |
| supabase/migrations/0034_tiered_market_system.sql:1030 | DROP VIEW IF EXISTS market_list_with_seller CASCADE |
| supabase/migrations/0034_tiered_market_system.sql:470 | Creates secondary_market_list as the newer secondary-market view |

No later migration recreates market_list_with_seller.

The old 0032 view also depends on legacy profile merchant fields. It must not be blindly restored without checking the current profiles schema and 0034 tiered-market contract.

### Frontend call

- marketplace.html:277:
  db.from('market_list_with_seller').select('*')

This is the only exact frontend call found.

### Remote object status

| Object kind | Probe | Result |
|---|---|---|
| Table/view relation | GET /rest/v1/market_list_with_seller | HTTP 404 / PGRST205 |
| RPC function | GET /rest/v1/rpc/market_list_with_seller | HTTP 404 / PGRST202 |
| Replacement view | GET /rest/v1/secondary_market_list | HTTP 200 |
| Base table | GET /rest/v1/consignments | HTTP 200 |

Conclusion: market_list_with_seller is neither an exposed relation nor an RPC. It was intentionally dropped during 0034 schema evolution, while marketplace.html retained a stale reference.

## 2. consignment_list

### Local migration history

No CREATE TABLE, CREATE VIEW, CREATE FUNCTION, DROP or exact reference for consignment_list exists under supabase/migrations.

The actual schema uses:

- public.consignments
- secondary_market_list
- card_market
- platform_store_list

### Frontend calls

No HTML, JavaScript or TypeScript file calls consignment_list.

Frontend code directly calls consignments in:

- admin-merchant.html:235, 239, 252
- market.html:243
- my-listings.html:153
- order.html:269, 479, 649, 701
- profile.html:310, 380
- sell.html:573

### Remote object status

| Object kind | Probe | Result |
|---|---|---|
| Table/view relation | GET /rest/v1/consignment_list | HTTP 404 / PGRST205 |
| RPC function | GET /rest/v1/rpc/consignment_list | HTTP 404 / PGRST202 |
| Actual consignments table | GET /rest/v1/consignments | HTTP 200 |

Conclusion: consignment_list is not an application endpoint. Its earlier 404 was caused by an audit probe using an inferred but nonexistent name, not by a broken frontend call.

## Database object summary

| Name | Local table | Local view | Local function | Remote relation | Remote RPC |
|---|---|---|---|---|---|
| market_list_with_seller | No | Created 0032, dropped 0034 | No | Missing PGRST205 | Missing PGRST202 |
| consignment_list | No | No | No | Missing PGRST205 | Missing PGRST202 |
| secondary_market_list | No | Created 0034 | No | Present HTTP 200 | Not applicable |
| consignments | Present | No | Related RPCs exist under other names | Present HTTP 200 | Not applicable |

The PostgREST OpenAPI root itself returned 401 under the current public-key configuration, so the audit used exact non-mutating GET probes. No unknown RPC was invoked through POST.

## Root causes

1. market_list_with_seller: frontend/schema version drift. Migration 0034 removed the 0032 view but did not update marketplace.html.
2. consignment_list: incorrect endpoint assumption in CR-0104-A probing. The application uses consignments; no exact application reference is broken.
3. Documentation/static tests did not assert that every db.from relation used by active pages exists in the deployed PostgREST schema.

## Recommendations

### market_list_with_seller — P1

Preferred approach:

1. Compare marketplace.html's required columns with secondary_market_list.
2. If compatible, update the frontend in a separate approved task to use secondary_market_list and add a contract test.
3. If backward compatibility is required, create a new migration defining a compatibility view against the current schema, with explicit grants and RLS/security review.
4. Do not restore the old 0032 SQL verbatim; its legacy profile-field dependencies may conflict with current security/schema changes.

### consignment_list — P3 audit correction

1. Remove consignment_list from endpoint probes and documentation.
2. Test the actual contracts: consignments for direct records and secondary_market_list for public secondary-market display.
3. If a new consignment_list aggregate is genuinely required, define its columns, audience and RLS contract before creating it in a separately approved migration.

### Regression prevention

Add a read-only release test that extracts active db.from relation names and checks them against an approved deployed schema manifest. Treat PGRST205 as a contract failure and keep guessed endpoint names out of the test inventory.

## Decision

- market_list_with_seller: **CONFIRMED DEFECT / P1**
- consignment_list: **FALSE-POSITIVE ENDPOINT ASSUMPTION / P3**
- Code/database changes in this audit: none