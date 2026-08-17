# Migration Deploy Allowlist（发布迁移白名单）

- 生成日期：2026-08-04（Asia/Shanghai）
- 关联任务：TASK-CR-0107-01_MIGRATION_DIRECTORY_HYGIENE
- 用途：明确**唯一**会被 Supabase 部署工具执行的 migration 来源目录，并显式排除一切非发布 SQL，杜绝"自动部署误执行"风险。

---

## 1. 部署权威来源（唯一）

> **只有 `supabase/migrations/*.sql` 会被 `supabase db push` / `supabase migration up` 部署。**

任何其他位置的 `.sql` 均**不在**部署扫描范围内，必须显式排除。

---

## 2. 允许部署的 Migration（69 个，已核验）

下列文件当前位于 `supabase/migrations/`，全部为合法 forward migration（含 0034 四同号批次、0051–0061、7 个 2026-08-01/02 timestamped 锁定迁移）。**无 rollback / test / check / cleanup / 临时 fix 混入。**

```
0001_add_market_listings_columns.sql
0002_add_feedback_table.sql
0003_add_dashboard_tables.sql
0004_add_collection_tables.sql
0005_add_community_tables.sql
0006_add_marketplace_tables.sql
0007_add_points_system.sql
0008_add_missing_features.sql
0009_add_recharge_status.sql
0010_add_ai_scan_logs.sql
0011_market_pricing_system.sql
0012_trading_inventory_system.sql
0013_risk_control_system.sql
0014_shop_system.sql
0015_growth_retention.sql
0016_reservation_system.sql
0017_ai_scan_fault_tolerance.sql
0018_order_status_machine.sql
0019_add_user_management_fields.sql
0020_fallback_card_entry.sql
0021_asset_marketization.sql
0022_price_history_market_trends.sql
0023_lock_price_truth_rule.sql
0024_price_lock_mechanism.sql
0025_dynamic_weight_pricing_engine.sql
0026_portfolio_use_mark_price.sql
0027_price_explanation_system.sql
0028_fix_price_explanation_format.sql
0029_market_data_seeding.sql
0030_fix_compute_card_market_price.sql
0031_fix_market_state_trigger.sql
0032_merchant_role_platform_stock_live_sync.sql
0033_platform_issued_inventory_system.sql
0034_fix_batch1.sql
0034_fix_batch2.sql
0034_fix_public_prefix.sql
0034_tiered_market_system.sql
0035_payment_escrow_system.sql
0036_production_rls_security_fixes.sql
0037_image_upload_security.sql
0038_admin_auth_unification_phase1.sql
0039_admin_orders_rpc.sql
0040_admin_rpc_group_a.sql
0041_admin_rpc_group_b.sql
0042_admin_rpc_group_c.sql
0043_admin_rpc_group_d_disable.sql
0044_financial_fk_safety.sql
0045_marketplace_transaction_gate.sql
0048_profiles_rls_security_fix.sql
0049_auth_profile_sync.sql
0050_profile_backfill.sql
0051_portfolio_auto_sync.sql
0052_portfolio_sync_idempotency.sql
0053_portfolio_model_alignment.sql
0054_marketplace_order_rpc_restore.sql
0055_pay_with_balance_hardening.sql
0056_fulfillment_escrow_hardening.sql
0057_cancel_order_rpc.sql
0058_cancel_order_rpc_fix.sql
0059_payment_callbacks.sql
0060_payment_callback_verification.sql
0061_payment_success_internal.sql
20260801122058_transaction_write_surface_lockdown.sql
20260801123516_product_catalog_write_surface_lockdown.sql
20260802024426_enforce_payment_callback_failed_reason.sql
20260802040335_secondary_market_security_invoker.sql
20260802074652_consignments_read_surface_lockdown.sql
20260802100000_recognition_product_identity.sql
20260802113000_card_collection_quantity_upsert.sql
```

> 重新生成（校验用）：
> ```bash
> ls -1 supabase/migrations/*.sql | sed 's#.*/##' | sort
> # 期望输出 69 行，且不含 rollback / test_ / check_ / cleanup_ / fix_0035 等前缀
> ```

---

## 3. 显式排除（不得部署）

| 位置 | 内容 | 排除原因 |
|---|---|---|
| `supabase/rollbacks/` | 0044/0048 + 0051–0061 回滚文件（13 个） | Supabase 原生 rollback 约定，非 forward，绝不随 push 执行 |
| `supabase/tests/` | check_0035_* / cleanup_test_payment_data / fix_0035_field_mismatch / test_0038_sh003c_phase1 / test_0044_financial_fk_safety / test_simulate_payment_flow（7 个 SQL + 2 md） | 测试/诊断/清理 SQL，含向真实表写测试数据、绕过授权等危险 DML |
| `./supabase-setup.sql` `./*.sql`（根目录） | `supabase-setup.sql` / `supabase-setup-fixed.sql` / `supabase-full-setup.sql` / `supabase-orders.sql` / `checkins.sql` | 单体全量建库脚本，**一旦被非 Supabase 原生 glob 部署误扫，会整体重建/覆盖数据库**，极高危 |
| `./scripts/sql_parts/*.sql` | part3_require_admin / part4_5_functions / part6_trigger / part7_8_rls_update / part9_10_set_role / part9_set_user_role / part11_admins_deprecated 等 9 件 | migration 源码拆解件，含 `part11_admins_deprecated`（已弃用管理员函数），非发布单元 |
| `./tests/*.sql`（根目录） | 20 个 `*_test.sql` | 单元测试 SQL，非发布 |
| `./release/**` | `release/cr0103-deploy/` 等发布快照（含 `rollback/0048_..._rollback.sql` 陈旧副本） | 历史快照，不得作为实时部署源 |

---

## 4. 发布前检查（Pre-Publish Check）

1. **目录纯净校验**（CI 门禁建议项）：
   ```bash
   # migrations/ 内不得出现非 forward 文件
   ls supabase/migrations/ | grep -iE 'rollback|test_|check_|cleanup|fix_0035' && echo "FAIL: pollution found" || echo "PASS: clean"
   ```
2. **部署 dry-run**：
   ```bash
   supabase db push --dry-run --project-ref xybpcsmjjcnkjwfsuder
   # 确认仅应用 supabase/migrations/ 内缺失的 forward，不触及 rollbacks/tests/根脚本
   ```
3. **远程对账**：`supabase migration list` 比对本地 69 个与远程已执行集合，确认无漂移、无 orphan。
4. **禁止**任何以 `**/*.sql` 递归 glob 方式执行的自定义部署脚本；若必须使用，须以本 allowlist 为唯一来源做白名单过滤。

---

## 5. 备注

- 本报告生成时，`supabase/migrations/` 已确认干净，**无需再移动任何文件**。
- 原审计（CR0106A）所述 rollback/test 污染文件，经核查已位于 `supabase/rollbacks/` 与 `supabase/tests/`（Supabase 原生约定，优于任务建议的 `quarantine/`），故保留现状，**不建议**再搬迁至 `quarantine/`（会破坏 rollback 工具约定）。
- 第 3 节"根目录单体脚本 / sql_parts"为本次新发现的残留风险，建议单独立项（CR-0107-01-ext）决定归档或显式排除，不在本任务移动范围内（避免影响可能引用它们的构建/文档流程）。

WAITING CEO REVIEW
