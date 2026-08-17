# CR-0104-T-FIX — Cancel Order RPC 修复部署报告

**项目**: Cardrealm Cancel Order RPC Fix
**迁移**: `0058_cancel_order_rpc_fix.sql`
**环境**: Cardrealm Beta Supabase — `ref: xybpcsmjjcnkjwfsuder` (`cardrealm.top`)
**执行时间**: 2026-07-30
**执行方式**: Supabase Management API（`run_sql_0104.js`，postgres 连接）
**前置任务**: CR-0104-T（0057 部署后发现 `orders.listing_id` 阻断缺陷）

---

## 0. 结论（VERDICT）

| 项目 | 状态 |
|---|---|
| 迁移 DDL 部署 | ✅ **已提交**（HTTP 201，`cancel_order(uuid)` 已替换为修复版） |
| `orders.listing_id` 缺陷 | ✅ **已消除**（函数体内不再引用该列） |
| A–F 业务验证 | ✅ **全部 PASS**（共 15 项断言） |
| 回归 | ✅ 无（6 个受保护函数未变，Beta 零残留） |
| 是否可交付使用 | ✅ **是** |

---

## 1. 部署前检查（全部 PASS）

| 检查项 | 结果 |
|---|---|
| `cancel_order(uuid)`（0057 版本）当前存在 | ✅ PASS（修复前置断言 `to_regprocedure(...)` 非空满足） |
| `create_marketplace_order(uuid,text)`（0054）未变化 | ✅ FOR UPDATE + SECURITY DEFINER |
| `pay_with_balance(uuid)`（0055）未变化 | ✅ GET DIAGNOSTICS / IS DISTINCT FROM / FOR UPDATE / SECURITY DEFINER |
| 0056 四函数未变化 | ✅ `seller_ship_order` / `escrow_release_to_seller` / `escrow_refund_to_buyer` / `escrow_auto_confirm` 标记完整 |
| 依赖表存在 | ✅ `orders` / `escrow_records` / `payment_orders` / `consignments` |
| `release_shop_order_stock(uuid,uuid,integer)` 存在 | ✅ （0014） |

---

## 2. 修复内容

`0058` 以 `CREATE OR REPLACE FUNCTION public.cancel_order(uuid)` **原地替换** 0057 的版本，唯一实质改动：

- **删除** 0057 第 91–95 行的 `market_listings` / `v_order.listing_id` 分支（该列在 Beta `orders` 中不存在，是 0057 的阻断根因）。
- 取消逻辑其余部分（鉴权、`IS DISTINCT FROM` 买家/卖家匹配、`FOR UPDATE`、`REFUND_REQUIRED` 守卫、`ORDER_NOT_CANCELLABLE`、`release_shop_order_stock`、consignment→active、卖家通知、幂等）**完全保留**。
- E（取消后 listing 恢复 active）由 `consignments` 分支（第 102–105 行 `WHERE id = v_order.consignment_id AND status = 'reserved'`）实现，与已删除的 `listing_id` 分支无关 —— E 行为不受影响。
- 权限/安全属性不变：`SECURITY DEFINER` + `search_path=''` + `GRANT EXECUTE ... TO authenticated` + `REVOKE ... FROM anon, PUBLIC`。

---

## 3. 部署结果

- `node run_sql_0104.js file 0058_cancel_order_rpc_fix.sql` → **HTTP 201**，事务块提交成功。
- 部署后校验（post-deploy）：
  - `listing_id_ref_still_present = false` ✅ —— **缺陷已消除**
  - 加固标记全保留：AUTHENTICATION_REQUIRED / IS DISTINCT FROM / FOR UPDATE / REFUND_REQUIRED / ORDER_NOT_CANCELLABLE / release_shop_order_stock / SECURITY DEFINER ✅

---

## 4. A–F 业务验证（全部 PASS，共 15 项断言）

> 驱动真实 `cancel_order` RPC，全部包裹在 `BEGIN ... ROLLBACK` 内，Beta 零残留。

| 用例 | 结果 | 证据 |
|---|---|---|
| **A** pending 买家取消成功 | ✅ PASS | `cancel_order(o1)` → `success=true, status=cancelled`；`orders.status='cancelled'` |
| **B** pending 卖家取消成功 | ✅ PASS | `cancel_order(o2)` 以卖家身份 → `success=true, status=cancelled`；`orders.status='cancelled'` |
| **C** paid 订单返回 REFUND_REQUIRED | ✅ PASS | `cancel_order(o3)`（status=paid）→ `code=REFUND_REQUIRED, success=false`；`orders.status` 仍为 `paid`（未改动） |
| **D** frozen escrow 返回 REFUND_REQUIRED | ✅ PASS | `cancel_order(o4)`（pending + 冻结 escrow）→ `code=REFUND_REQUIRED, success=false`；`orders.status` 仍为 `pending`、`escrow_records.status` 仍为 `frozen`（均未改动） |
| **E** consignment 恢复 active | ✅ PASS | 取消后 `consignments.status` 由 `reserved`→`active`（o1/o2/c5 均验证） |
| **F** 重复 cancel 幂等 | ✅ PASS | 首次 `cancel_order(o5)` → `cancelled`；再次调用 → `success=true, idempotent=true`，`orders.status` 仍 `cancelled`、`consignments.status` 仍 `active`（无报错、无副作用） |

**缺陷不再出现确认**：本次 A–F 全程未出现 `record "v_order" has no field "listing_id"`（42703）错误 —— 该缺陷已彻底消除（见第 3 节 `listing_id_ref_still_present=false`）。

---

## 5. 清理与回归

| 项目 | 结果 |
|---|---|
| 测试残留（auth.users / orders / escrow / consignments / notifications） | ✅ 全部 = 0（ROLLBACK 自动清理） |
| `cancel_order(uuid)` 存在 | ✅ 修复版 1 个 |
| 受保护函数回归 | ✅ 6 个（create_marketplace_order、pay_with_balance、0056 四函数）全部存在未变 |

---

## 6. 约束遵守

| 约束 | 遵守 |
|---|---|
| 不修改 AI | ✅ |
| 不修改 Portfolio | ✅ |
| 不修改 `create_marketplace_order` | ✅（前置确认未变化，0058 未引用） |
| 不修改 `pay_with_balance` | ✅（前置确认未变化，0058 未引用） |
| 不修改 0056 | ✅（前置确认四函数未变化，0058 未引用） |
| 仅执行 0058 | ✅ |
| 不 commit / 不 push | ✅ |

---

## 7. 产物

| 文件 | SHA-256 |
|---|---|
| `supabase/migrations/0058_cancel_order_rpc_fix.sql` | `6ec84603a607fa51e8707215311b01da22d4b93d443482e956885b5eb49e9b2e` |
| `supabase/rollbacks/0058_cancel_order_rpc_fix_rollback.sql` | `ff68997f11b28df047eb4a23570ae57395c65ab19101f4cad68e417b5f4ce9a2` |

> ⚠️ **回滚注意**：`0058_..._rollback.sql` 是将 `cancel_order` 还原为 **0057 原始定义**（即重新引入 `orders.listing_id` 分支 + 其 42703 运行时缺陷）。该回滚仅应在需要精确还原到 0057 状态时使用；常规撤销建议直接保留 0058 修复版。本次**未执行**回滚。

---

## 8. 附：与 CR-0104-T 的衔接

- CR-0104-T（0057）部署成功但含阻断缺陷（`orders.listing_id` 不存在 → 每次调用 42703，A–F 全 BLOCKED）。
- 本任务（0058）修复后，`cancel_order` 已可正常服务；A–F 全部验证通过。
- `orders` 表 Schema 事实（供后续参考）：**无 `listing_id` 列**，marketplace 订单通过 `consignment_id` 关联寄售卡；`create_marketplace_order`(0054) 亦不写 `listing_id`。任何涉及订单「listing 恢复」的逻辑应基于 `consignments` 而非不存在的 `listing_id`。
- 流程改进（已生效）：引用具体表列的迁移应在 `DO $$` 守卫显式断言目标列存在，避免 PL/pgSQL `record` 字段运行时绑定导致「部署成功但调用崩溃」。
