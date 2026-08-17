# CR-0104-T — Cancel Order RPC 部署报告（含部署阻断缺陷）

**项目**: Cardrealm Transaction Frontend Hardening
**迁移**: `0057_cancel_order_rpc.sql`
**环境**: Cardrealm Beta Supabase — `ref: xybpcsmjjcnkjwfsuder` (`cardrealm.top`)
**执行时间**: 2026-07-30
**执行方式**: Supabase Management API（`run_sql_0104.js`，postgres 连接）

---

## 0. 结论（VERDICT）

| 项目 | 状态 |
|---|---|
| 迁移 DDL 部署 | ✅ **已提交**（HTTP 201，`cancel_order(uuid)` 已创建） |
| 函数运行时可用性 | ❌ **阻断性缺陷（BLOCKER）** — 每次调用均崩溃 |
| A–F 业务验证 | ⛔ **全部 BLOCKED**（无法执行，因函数崩溃） |
| 是否可交付使用 | ❌ **否** — `cancel_order` 当前对 Beta 所有订单均不可用 |

> **核心问题**：`cancel_order` 引用了不存在的列 `orders.listing_id`，导致 **每一个** 调用（含合法的可取消 pending 订单）都抛出 `42703: record "v_order" has no field "listing_id"`。该缺陷在函数创建时未被发现（PL/pgSQL 对 `record` 类型的字段访问是运行时绑定），直到执行验证时才暴露。

---

## 1. 部署前检查（全部 PASS）

| 检查项 | 结果 |
|---|---|
| `create_marketplace_order(uuid,text)`（0054）未变化 | ✅ FOR UPDATE + SECURITY DEFINER 标记完整 |
| `pay_with_balance(uuid)`（0055）未变化 | ✅ GET DIAGNOSTICS / IS DISTINCT FROM / FOR UPDATE / SECURITY DEFINER 完整 |
| 0056 四个履约/托管函数未变化 | ✅ `seller_ship_order` / `escrow_release_to_seller` / `escrow_refund_to_buyer` / `escrow_auto_confirm` 0056 加固标记完整 |
| `cancel_order(uuid)` 在 Beta 不存在 | ✅ PASS（0057 前置断言 `to_regprocedure(...)=NULL` 满足） |
| `release_shop_order_stock(uuid,uuid,integer)` 存在 | ✅ （0014 定义，SECURITY DEFINER） |
| 依赖表存在 | ✅ `orders` / `escrow_records` / `payment_orders` / `consignments` / `market_listings` / `notifications` 全部存在 |

---

## 2. 部署结果

- `node run_sql_0104.js file 0057_cancel_order_rpc.sql` → **HTTP 201**，事务块提交成功。
- 部署后校验（post-deploy）：`cancel_order(uuid)` 已创建，携带全部加固标记：
  - `AUTHENTICATION_REQUIRED` / `IS DISTINCT FROM`（买家或卖家鉴权）/ `FOR UPDATE`（行锁）
  - `REFUND_REQUIRED`（已支付/冻结托管→拒绝取消）/ `ORDER_NOT_CANCELLABLE`（非法状态）
  - `release_shop_order_stock` 调用（shop 订单库存释放）/ `SECURITY DEFINER` ✅
- 权限：`GRANT EXECUTE ... TO authenticated`；`REVOKE ALL ... FROM anon, PUBLIC` ✅

**但是**：上述标记仅说明函数体语法/权限正确，不能保证运行时可用性（见第 3 节）。

---

## 3. ⛔ 阻断性缺陷（BLOCKER）

### 3.1 现象
执行任意 `cancel_order` 调用均失败：
```
ERROR:  42703: record "v_order" has no field "listing_id"
CONTEXT:  SQL expression "v_order.listing_id IS NOT NULL AND to_regclass('public.market_listings') IS NOT NULL"
PL/pgSQL function public.cancel_order(uuid) line 65 at IF
```

### 3.2 根因
- `0057_cancel_order_rpc.sql` 第 92–94 行：
  ```sql
  IF v_order.listing_id IS NOT NULL AND to_regclass('public.market_listings') IS NOT NULL THEN
    EXECUTE 'UPDATE public.market_listings SET status = ''active'', ... WHERE id = $1 ...' USING v_order.listing_id;
  END IF;
  ```
- **Beta 的 `orders` 表不存在 `listing_id` 列**（经 `information_schema.columns` 核实，仅有 `consignment_id`、`product_id` 等；以及 `create_marketplace_order` 0054 创建订单时从未写入 `listing_id`）。
- `v_order` 为 `public.orders%ROWTYPE`，运行时绑定实际表列 → 访问不存在的 `listing_id` 抛 `42703`。
- `CREATE FUNCTION` 阶段不校验 `record` 字段，故部署（DDL）成功，但调用必崩。

### 3.3 影响范围
- **所有** `cancel_order` 调用在到达任何业务逻辑（鉴权、取消、库存释放、consignment 恢复）**之前**即崩溃。
- 前端 `order.html` 若接入此 RPC，取消功能将 100% 失败（运行时异常）。
- 该缺陷与测试数据无关 —— 已用「完全合法的 pending 订单 + 正确买家身份」做最小复现，仍 42703。

### 3.4 复现证据（最小用例，已 ROLLBACK，零残留）
```sql
BEGIN;
INSERT INTO auth.users (...) VALUES (buyer, seller);
INSERT INTO consignments (... status='reserved' ...) VALUES (...);
INSERT INTO orders (... status='pending', consignment_id=..., buyer_id=buyer ...) VALUES (...);
SET LOCAL "request.jwt.claims" = '{"sub":"<buyer>"}';
SELECT public.cancel_order('<order_id>'::uuid);   -- → 42703
ROLLBACK;
```

---

## 4. A–F 业务验证状态

> 因第 3 节缺陷，A–F **无法验证**。下表列出每项的「当前结果」与「修复后应表现」。

| 用例 | 当前结果 | 修复后应表现 |
|---|---|---|
| **A** pending 订单买家取消成功 | ⛔ 调用崩溃 (42703) | ✅ `cancel_order` 返回 `success=true`，`orders.status='cancelled'` |
| **B** pending 订单卖家取消成功 | ⛔ 调用崩溃 (42703) | ✅ 卖家为 `seller_id`，`IS DISTINCT FROM` 命中，`status='cancelled'` |
| **C** paid 订单禁止取消 | ⛔ 调用崩溃 (42703) | ✅ 返回 `REFUND_REQUIRED`（`status IN ('paid',...)` 分支） |
| **D** frozen escrow 禁止取消 | ⛔ 调用崩溃 (42703) | ✅ 返回 `REFUND_REQUIRED`（`escrow.status='frozen'` 分支） |
| **E** 取消后 listing 恢复 active | ⛔ 调用崩溃 (42703) | ✅ `consignments.status` 由 `reserved`→`active`（第 88–90 行 consignment 分支，与 `listing_id` 无关，**修复后有效**） |
| **F** 重复取消安全失败 | ⛔ 调用崩溃 (42703) | ✅ 已 `cancelled` → 幂等返回 `success=true, idempotent=true` |

**注意**：E 的「listing 恢复 active」实际由第 88–90 行的 `consignments` 分支实现（marketplace 订单通过 `consignment_id` 关联），与崩溃的 `listing_id` 分支无关。因此 **删除崩溃分支不会影响 E 的正确性**。

---

## 5. 修复建议（REMEDIATION）

`0057` 的 `market_listings.listing_id` 分支基于不存在的列，应移除或加列存在性守卫。推荐修复（最小改动，不改变既有行为）：

**方案 A（推荐，最小改动）**：删除第 91–95 行整个 `IF v_order.listing_id ... END IF;` 块。
- 理由：Beta `orders` 无 `listing_id`，0054 也不写它；marketplace 的「listing 恢复 active」已由 `consignments` 分支（第 88–90 行）覆盖。
- 修复后 A–F 可全部验证通过（E 不受影响）。

**方案 B（保留意图）**：若未来 `orders` 计划新增 `listing_id`，则在 0057 前先补列迁移，并将分支改为 `IF EXISTS(SELECT 1 FROM information_schema.columns WHERE ...)` 守卫后再 `EXECUTE`。

**后续动作（需用户确认其中之一）**：
1. **回滚** 0057：`supabase/rollbacks/0057_cancel_order_rpc_rollback.sql`（仅 `DROP FUNCTION public.cancel_order(UUID)`）。→ 立即消除 Beta 上的坏函数。
2. **修复并重部署**：按方案 A 修订 0057（或新建 0058 修正迁移），重新执行并完整验证 A–F。

> 受任务约束「仅执行 0057」「不修改其他逻辑」「不 commit/不 push」，本报告**未执行回滚、未执行任何修复迁移**。请确认采取上述哪种动作。

---

## 6. 约束遵守

| 约束 | 遵守 |
|---|---|
| 不修改 AI | ✅ |
| 不修改 Portfolio | ✅ |
| 不修改 `create_marketplace_order` | ✅（前置确认未变化，0057 未引用） |
| 不修改 `pay_with_balance` | ✅（前置确认未变化，0057 未引用） |
| 不修改 0056 逻辑 | ✅（前置确认 4 个函数未变化，0057 未引用） |
| 不修改前端 `order.html` | ✅ |
| 仅执行 0057 | ✅（仅执行了该迁移；回滚/修复未执行，待确认） |
| 不 commit / 不 push | ✅ |

---

## 7. Beta 残留检查

- A–F 验证与复现均在 `BEGIN ... ROLLBACK` 内执行，Beta 零残留（无插入的 auth.users / orders / escrow / consignments）。
- 唯一已落地的变更：**`cancel_order(uuid)` 函数已创建并存在 Beta（但为坏函数，见第 3 节）**。

---

## 8. 产物

| 文件 | SHA-256 |
|---|---|
| `supabase/migrations/0057_cancel_order_rpc.sql` | `0c85f3cf26812b32879cdf35ca6c2a632696c6f026f7536e41bedcc017dc0d10` |
| `supabase/rollbacks/0057_cancel_order_rpc_rollback.sql` | （存在；内容：`DROP FUNCTION IF EXISTS public.cancel_order(UUID);`） |

**附：流程改进建议** — 今后引用具体表列的迁移，应在 `DO $$` 守卫中显式断言目标列存在（如 `information_schema.columns` 检查），避免 PL/pgSQL `record` 字段运行时绑定导致「部署成功但调用崩溃」的隐蔽缺陷。
