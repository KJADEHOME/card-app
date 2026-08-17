# CR-0105-A Cardrealm Beta Release Security Audit

- Task: `TASK-CR-0105-A`
- Date: 2026-07-30 (Asia/Shanghai)
- Repository: `D:\codex\cardrealm\card-app`
- Beta project reference found locally: `xybpcsmjjcnkjwfsuder` (`supabase/.temp/linked-project.json`)
- Scope: read-only pre-release audit; no code, migration, deployment, commit, or push
- Evidence boundary: repository SQL/frontend and existing deployment reports were inspected. No fresh privileged Beta catalog/data query was executed in this task.

## 1. Executive verdict

**NO-GO / RELEASE BLOCKED**

The Beta release must not proceed until both P0 findings are remediated and verified against Beta:

1. **P0 — third-party payment success can potentially be forged.** `public.process_payment_success(text,text,text,jsonb)` is a `SECURITY DEFINER` function that updates payment state, credits recharge balances, and creates order escrow. The repository does not revoke default `PUBLIC` execute permission, does not restrict it to `service_role`, and does not verify a provider signature or independently reconcile the amount/provider transaction. An authenticated or anonymous PostgREST caller may therefore be able to mark a known/created payment order as paid.
2. **P0 — Beta `cancel_order(uuid)` is the deployed broken 0057 definition.** The deployment report records runtime error `42703: record "v_order" has no field "listing_id"`. The local 0058 fix removes that invalid field access, but this task and the preceding fix task did not deploy it. Cancellation is not release-ready.

Additional P1 findings include non-deterministic migration inventory, parallel/deprecated marketplace write paths, broad legacy `SECURITY DEFINER` exposure, spoofable notification insertion, and lack of current Beta orphan/catalog evidence.

## 2. Audit method and evidence

Performed read-only checks:

- inventoried all files under `supabase/migrations` and `supabase/rollbacks`;
- inspected transaction migrations 0006, 0012–0014, 0018, 0035–0036, 0044–0045, and 0054–0058;
- scanned SQL function definitions for `SECURITY DEFINER`, `search_path`, `REVOKE`, and `GRANT` patterns;
- scanned table definitions, RLS enablement, policies, foreign keys, validation SQL, and orphan checks;
- scanned repository HTML/JavaScript for direct `.insert()`, `.update()`, `.delete()`, `.upsert()`, and deprecated transaction RPC calls;
- reviewed existing CR-0104-Q/R/S/T deployment reports as historical Beta evidence;
- ran non-mutating local regressions:
  - `node tests/trading-flow-validation-test.js` — PASS;
  - `node tests/xss-batch4-test.js` — PASS, 98/98;
  - `node tests/auth-security-test.js` — PASS.

These local tests do not prove current Beta grants, RLS, data integrity, or runtime behavior.

## 3. Findings summary

| ID | Severity | Area | Finding | Release impact |
|---|---|---|---|---|
| RPC-01 | P0 | Payment RPC | `process_payment_success` has no explicit execute restriction and no provider signature verification | Forged recharge/payment and escrow creation risk |
| TX-01 | P0 | Cancel | Beta 0057 `cancel_order` crashes on nonexistent `orders.listing_id`; 0058 is not deployed | All cancellation calls fail |
| MIG-01 | P1 | Migration | Duplicate versions 0034/0044/0048; rollback/test/cleanup SQL mixed into migration directory; gaps 0046/0047 | Fresh deploy and reconciliation are non-deterministic |
| RPC-02 | P1 | RPC estate | Numerous legacy `SECURITY DEFINER` definitions lack fixed `search_path` and explicit execute revocation | Privilege escalation/search-path exposure depends on live definitions and ACLs |
| FE-01 | P1 | Marketplace frontend | `sell.html` directly inserts `consignments`; `collection.html` and `publish.html` directly mutate legacy `market_listings` | Bypasses canonical RPC/state model; parallel inventory models |
| FE-02 | P1 | Wallet frontend | `wallet.html` directly inserts wallets and wallet transactions, while 0045 removes those write policies | Runtime failure/inconsistent recharge records; client remains authority for amount/description |
| RLS-01 | P1 | RLS | `notifications_insert_all` permits `WITH CHECK (true)` | Auth/anon access, if table grant exists, can spoof system notifications |
| RLS-02 | P2/P1 pending live ACL | RLS | `price_activity_stats` is created without an `ENABLE RLS` statement | Exposure depends on current Beta table privileges; must be verified before release |
| FK-01 | P1 verification gap | FK/orphans | Historical 0044 report recorded zero financial orphans, but no current full orphan scan was run | Current data integrity is NOT VERIFIED |
| MIG-02 | P1 | Deployment evidence | No reliable application migration ledger/hash reconciliation; repository contains many untracked migration artifacts | Cannot prove Beta equals the reviewed repository |
| FE-03 | P2 | Deprecated client logic | `risk-control.js` retains `purchase_consignment_safe`, revoked by 0045; no current HTML inclusion found | Dead/deprecated path can regress if reintroduced |

## 4. Supabase RPC audit

### 4.1 P0: unsafe third-party payment callback

Repository evidence in `0035_payment_escrow_system.sql`:

- line 216 creates `public.process_payment_success(p_payment_no, p_trade_no, p_provider, p_callback_raw)`;
- lines 223–224 use `SECURITY DEFINER` and a fixed empty `search_path`;
- lines 251–277 mark the payment paid and credit recharge wallets;
- later branches mark orders paid and create escrow;
- no later migration references this function;
- no `REVOKE ... FROM PUBLIC/anon/authenticated` or `GRANT ... TO service_role` exists for this signature;
- no cryptographic provider-signature check, webhook secret check, amount reconciliation with a provider API, or service-role assertion exists.

PostgreSQL grants `EXECUTE` on newly created functions to `PUBLIC` by default unless revoked. Therefore repository semantics indicate a client-callable privileged payment callback. `create_payment_order` is also not explicitly restricted and allows an authenticated caller to create a recharge payment order using a client-supplied amount. Combining both functions provides a plausible self-credit path.

**Status: FAIL / P0.** A fresh Beta ACL query and controlled negative RPC test are required, but absence of repository-side revocation/signature validation is already release-blocking.

### 4.2 Canonical transaction RPCs 0054–0058

| Function | Repository control assessment | Beta/runtime status |
|---|---|---|
| `create_marketplace_order(uuid,text)` | 0054: auth check, row lock, ownership/self-purchase guard, idempotency, `SECURITY DEFINER`, `search_path=''`, PUBLIC/anon revoked, authenticated granted | Historical Beta transaction test PASS |
| `pay_with_balance(uuid)` | 0055: buyer check, locks, guarded wallet debit, idempotency, escrow linkage, restricted execute | Historical Beta transaction test PASS |
| `seller_ship_order(uuid,text,text)` | 0056: seller authorization, order/escrow locks, frozen escrow requirement, restricted execute | Historical Beta test PASS |
| `escrow_release_to_seller(uuid)` | 0056: buyer authorization, frozen escrow guard, guarded settlement, platform fee, restricted execute | Historical Beta test PASS |
| `escrow_refund_to_buyer(uuid,text)` | 0056: party/service authorization, frozen guard, guarded refund, restricted execute | Historical Beta test PASS |
| `escrow_auto_confirm()` | 0056: service-role-only runtime guard and execute grant | Historical Beta definition/test evidence PASS |
| `cancel_order(uuid)` | 0057 has correct auth/party/lock/refund/grant intent but crashes on `v_order.listing_id`; 0058 fixes it locally | **FAIL on Beta / 0058 NOT DEPLOYED** |

Existing deployment reports are historical evidence, not a current live catalog recheck.

### 4.3 Legacy `SECURITY DEFINER` estate

The repository contains many pre-hardening functions with `SECURITY DEFINER` but no fixed `search_path` and no explicit `PUBLIC` execute revocation in their defining migrations. Examples include:

- `approve_recharge` / `reject_recharge` (0009; later signatures were hardened, but old overload cleanup depends on deployment order);
- `deduct_scan_points` and AI/risk accounting functions (0010/0013);
- `create_consignment_from_collection`, `cancel_consignment`, and dashboard functions (0012);
- market mutation/snapshot functions (0011, 0021–0025);
- multiple live/merchant functions (0032).

Some dangerous overloads were explicitly revoked by 0041–0045, but repository text alone cannot establish the final live ACL for all 187 parsed function definitions and overloads.

**Status: FAIL pending full live RPC allowlist.** Before release, enumerate every `public` function from `pg_proc`, verify `prosecdef`, `proconfig`, owner, identity arguments, and privileges for `PUBLIC`, `anon`, `authenticated`, and `service_role`. Default should be deny; grant only documented client RPC signatures.

## 5. Database audit

### 5.1 RLS

Positive controls:

- primary marketplace tables have RLS definitions;
- 0045 removes direct client INSERT/UPDATE policies from `orders` and direct wallet mutation policies;
- 0036 replaces the broad payment-order update policy with owner-only update;
- 0036 replaces broad sealed/merchandise write policies with service-role policies;
- 0048 hardens profiles and 0049 uses a protected auth trigger path.

Findings:

1. `notifications_insert_all` in 0018 is `FOR INSERT WITH CHECK (true)`. Transaction RPCs insert notifications as definer, so a general client insert policy is unnecessary and allows spoofed system messages if table INSERT is granted.
2. `price_activity_stats` is created in 0025 without a corresponding `ENABLE ROW LEVEL SECURITY`. Current Beta ACL and exposure are not verified.
3. The historical repository contains many permissive policies. Several are later replaced, so only a live `pg_policy`/ACL snapshot can determine final state reliably.
4. Direct `consignments` management remains permitted to sellers, enabling the manual direct insert in `sell.html`; this conflicts with a strict RPC-only marketplace authority model.

**RLS verdict: FAIL pending remediation and live catalog proof.**

### 5.2 Foreign keys and orphan data

Positive evidence:

- 0044 replaces seven financial relationships with validated `ON DELETE SET NULL` foreign keys for historical record retention;
- its validation script checks escrow/refund/dispute order orphans;
- the 0044 deployment report recorded 7/7 FK PASS and zero tested orphans at that time;
- order/escrow/payment core tables use direct foreign keys and escrow has one row per order.

Gaps:

- no fresh Beta orphan query was executed for this audit;
- historical zero-orphan results do not cover data created after that run;
- no complete orphan matrix was found for every user-owned, marketplace, portfolio, wallet, notification, and live-commerce relationship;
- prior portfolio audit notes that `portfolio_items.collection_id` is an association without an FK to `user_collections(id)`; the idempotent aggregate model reduces dependency on one-to-one collection ownership but does not provide referential integrity for that column.

**Status: NOT VERIFIED for current Beta data.** Required release evidence is a read-only orphan count matrix returning zero or an approved documented exception.

### 5.3 Migration consistency

The migration directory is not a deterministic production chain:

- version `0034` appears four times;
- versions `0044` and `0048` each appear twice because rollback SQL is stored in the migration directory;
- versions `0046` and `0047` are absent;
- files named `check_*`, `test_*`, `cleanup_*`, and `fix_*` are mixed with numbered migrations;
- `cleanup_test_payment_data.sql` contains destructive cleanup SQL and must never be treated as a normal release migration;
- migrations 0049–0058 and many reports are untracked in the current worktree;
- existing reconciliation reports state the expected application migration history table was absent, preventing hash/provenance reconciliation;
- 0057 is deployed with a runtime defect while 0058 exists only locally.

**Status: FAIL / P1.** Do not run a directory-wide migration command against Beta until the chain is curated and remote history is reconciled.

## 6. Frontend audit

### 6.1 Canonical transaction pages

Positive findings:

- `marketplace.html` creates canonical orders via `create_marketplace_order`;
- `order.html` routes create, pay, cancel, ship, and buyer confirmation through the intended RPCs;
- `my-orders.html` routes pay, cancel, and release through RPCs;
- no direct `orders`, `escrow_records`, `payment_orders`, or `platform_fees` mutation was found in those canonical user pages;
- local trading-flow, auth, and XSS tests pass.

Runtime caveat: both order pages call `cancel_order`, which is broken on Beta until 0058 is deployed and verified.

### 6.2 Direct/parallel mutation paths

1. `sell.html` line 573 directly inserts into `consignments` for manual listings. The collection-backed branch uses `create_consignment_from_collection`, but the manual branch bypasses RPC-side inventory/risk/business validation.
2. `collection.html` lines 461/552 directly inserts and cancels `market_listings` rows. `publish.html` line 613 also directly inserts `market_listings`. This is a parallel legacy listing model, while canonical order creation consumes `consignments`.
3. `wallet.html` lines 218/300 directly inserts `wallets` and `wallet_transactions`. Migration 0045 removed the relevant direct write policies, so a user without a pre-created wallet can see initialization failure and recharge-request writes will be rejected. If policies drift open, the client controls transaction amount/type/description, which is unsafe.
4. `admin-orders.html` directly inserts notifications after RPC actions. System audit notifications should be generated atomically inside the authoritative RPC, not by a fallible/spoofable client follow-up.
5. `risk-control.js` still exports `safePurchase()` calling revoked `purchase_consignment_safe`. No current HTML reference was found, so it appears unreachable, but it is a deprecated regression hazard.
6. `order-confirm.html` disables its obsolete `market_listings` order-creation model and redirects; this is fail-closed but confirms the repository still carries parallel legacy UI.

**Frontend verdict: FAIL / P1.** Canonical order pages are substantially hardened, but the wider marketplace/wallet frontend is not fully RPC-only.

## 7. Transaction-chain audit

### 7.1 Intended state chain

`active consignment -> pending order -> paid order + frozen escrow -> shipped -> completed + released escrow -> seller wallet + platform fee`

Alternative paths:

- unpaid pending order -> `cancel_order` -> cancelled + consignment active;
- frozen escrow -> refund RPC -> refunded order/payment/escrow + buyer funds restored + consignment active;
- overdue shipped order -> service-role auto-confirm -> completed/released settlement.

### 7.2 Assessment

| Stage | Assessment |
|---|---|
| Order creation | PASS based on 0054 design and historical Beta test |
| Balance payment/freeze | PASS based on 0055 design and historical Beta test |
| External provider payment | **FAIL P0** due unrestricted/unverified callback path |
| Seller shipment | PASS based on 0056 design and historical Beta test |
| Buyer confirmation/release | PASS based on 0056 design and historical Beta test |
| Seller earning/platform commission | PASS based on 0056 historical transactional assertions |
| Refund | PASS based on 0056 historical transactional assertions; current live recheck not performed |
| Cancel | **FAIL P0** because Beta 0057 crashes; 0058 not deployed |
| Concurrent/idempotent behavior | Core balance/payment/release functions contain row locks and guarded updates; external callback and full live concurrency remain unverified |

## 8. Required release gates

Release remains blocked until all mandatory gates pass:

1. Restrict `process_payment_success` to a trusted server/service role and implement verified provider callback authenticity plus amount/order/provider reconciliation.
2. Audit and restrict `create_payment_order`, including authenticated-user checks and bounded recharge amounts.
3. Deploy reviewed 0058 through the authorized Beta channel, then run `tests/cr0104t_cancel_order_fix_test.sql` transactionally and verify A–F.
4. Obtain a live RPC catalog/ACL export and prove no unintended `PUBLIC`/`anon` execution, every definer function has a safe `search_path`, and overloads are intentionally permitted.
5. Obtain a live RLS/table privilege export; remove spoofable notification insertion and verify all exposed tables, including `price_activity_stats`.
6. Run current read-only FK/orphan checks across financial, marketplace, wallet, portfolio, and user relationships.
7. Curate a deterministic migration manifest; move rollback/test/cleanup scripts out of the executable migration chain and reconcile Beta object fingerprints/history.
8. Remove or close direct marketplace/wallet mutation paths, then rerun frontend and transaction regressions.
9. Execute isolated Beta end-to-end tests for order, balance payment, external payment negative cases, escrow, shipment, release, refund, cancel, authorization, duplicate calls, and failure rollback.

## 9. Verification status

| Evidence | Status |
|---|---|
| Repository static audit | PASS (audit completed) |
| Local trading-flow regression | PASS |
| Local XSS regression | PASS 98/98 |
| Local auth-security regression | PASS |
| Fresh Beta RPC grants/search_path audit | NOT VERIFIED |
| Fresh Beta RLS/table ACL audit | NOT VERIFIED |
| Fresh Beta FK/orphan audit | NOT VERIFIED |
| 0058 deployed and A–F runtime verified | NOT VERIFIED / NOT DEPLOYED by this task |
| External payment callback security | FAIL / P0 |
| Beta cancel runtime | FAIL / P0 based on latest deployment evidence |

## 10. Final conclusion

Cardrealm Beta is **not approved for release**. The balance-payment and fulfillment hardening from 0054–0056 is materially stronger and the canonical order frontend now uses RPCs, but release safety is defeated by the externally forgeable payment-success surface and the broken deployed cancellation RPC. Migration provenance, final live ACL/RLS state, current orphan counts, and remaining direct frontend write paths add further unresolved risk.

**Final status: NO-GO / WAITING SECURITY REVIEW.**

No code or migration was modified or generated. No deployment, commit, or push was performed.
