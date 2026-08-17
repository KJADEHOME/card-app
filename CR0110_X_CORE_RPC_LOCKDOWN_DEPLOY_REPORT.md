# CR-0110-X Core RPC Lockdown Deployment Report

- Date: 2026-08-09 (Asia/Shanghai)
- Project: `xybpcsmjjcnkjwfsuder`
- Migration: `20260809043752_core_rpc_anon_lockdown.sql`
- Local SHA256: `A8228F271D540CA6375D167BB9D5E712439F84114633073F10D000907F3EBB6D`
- Status: **DEPLOYED AND VERIFIED**
- Git commit/push: **NOT PERFORMED**

## Deployment

- Pre-deploy static contract: PASS
- Pre-deploy remote transaction rollback dry-run: PASS
- Formal Supabase migration application: PASS
- Remote migration history entry: `20260809043752 / core_rpc_anon_lockdown`
- Remote migration count: 71
- Local migration count: 71

## ACL verification

The following public RPCs now return `anon_execute=false`:

- `create_shop_order`
- `pay_shop_order`
- `create_payment_order`
- `create_sealed_product_order`
- `sync_collections_to_portfolio`
- `admin_cancel_order`
- `admin_process_refund`
- `admin_resolve_dispute`

Internal implementations:

- `create_shop_order_internal`: service_role only
- `pay_shop_order_internal`: service_role only

Frontend wrappers:

- `create_shop_order`: authenticated + service_role; fixed empty search path; owner check present
- `pay_shop_order`: authenticated + service_role; fixed empty search path; owner check present

Portfolio sync:

- `sync_collections_to_portfolio`: service_role only; trigger execution remains available internally

## Negative verification

Synthetic mismatched-user calls were made inside a validation block:

- cross-user `create_shop_order`: rejected with insufficient privilege
- cross-user `pay_shop_order`: rejected with insufficient privilege
- no product, order, stock, payment, or portfolio data was written

## Advisor delta

- Before: 286 notices; 90 anon-executable SECURITY DEFINER functions
- After: 277 notices; 82 anon-executable SECURITY DEFINER functions
- Targeted core anon findings remaining: 0
- Remaining warnings require separate classification and are not automatically safe to revoke in bulk.

## Release decision

The targeted P0 core RPC exposure is closed. Overall release remains **NO-GO** until the remaining anon RPC inventory is classified, the worktree is frozen, and browser smoke tests pass.

WAITING CEO REVIEW
