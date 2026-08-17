# CR-0104-R — Payment Escrow Hardening 部署报告

**任务**: TASK-CR-0104-R-MANUAL
**项目**: Cardrealm Payment Escrow Hardening
**目标迁移**: `supabase/migrations/0055_pay_with_balance_hardening.sql`
**环境**: Cardrealm Beta Supabase — project ref `xybpcsmjjcnkjwfsuder` (domain `cardrealm.top`)
**执行时间**: 2026-07-30
**执行通道**: Supabase Management API (`/v1/projects/{ref}/database/query`)，等价于在已登录 Dashboard → SQL Editor 对同一个 Beta 项目执行同一段 SQL（本机无浏览器 Dashboard 通道，采用此等价方式；连接角色 `postgres`，非超级用户）。

---

## 1. 部署前检查（兼容性 / 当前定义）

查询线上 `pay_with_balance(uuid)` 当前定义作为基线，并确认 0055 的所有前置条件满足：

| 检查项 | 结果 |
|---|---|
| `pay_with_balance(uuid)` 存在 | ✅ 存在，单一重载（`pronargs=1`），无 PostgREST 签名歧义 |
| 前置表 `orders` / `wallets` / `payment_orders` / `escrow_records` / `wallet_transactions` / `notifications` / `platform_config` | ✅ 全部存在 |
| `escrow_records.payment_order_id` 列存在 | ✅ (0055 的 F 检查依赖) |
| `payment_orders.business_id` / `orders.idempotency_key` / `orders.seller_id` / `orders.total_amount` / `wallets.balance` | ✅ 全部存在 |
| **未执行其他 migration** | ✅ 本任务只运行 0055 |

**基线（部署前线上版本）**: 旧版 `pay_with_balance(uuid)`（repo 0035 形态）已具备余额扣减 + 订单改 `paid` + 生成 `payment_orders` + 生成 `escrow_records` + `wallet_transactions` + `notifications` 的完整流程，但存在以下薄弱点：
- 无显式 `auth.uid()` 空值早返回（仅依赖 `buyer_id != auth.uid()`，当买家为空或会话缺失时行为不清晰）；
- `SELECT ... INTO v_order` 未加 `FOR UPDATE`（并发竞态）；
- `v_order.buyer_id != auth.uid()` 在 `buyer_id` 为 NULL 时不会触发"非本人"拦截（NULL != 任何值 → 不成立，可能放行）；
- 钱包扣减 `UPDATE ... WHERE id=` 无 `balance >=` 守卫，并发下可能重复扣款；
- `escrow_records` 未记录 `payment_order_id`（与 `payment_orders` 无显式外键关联）。

→ 结论：**线上版本与 0055 完全兼容**，0055 为其就地 `CREATE OR REPLACE` 加固，返回签名（`jsonb`）与参数签名（`uuid`）不变。

---

## 2. 部署结果

- **HTTP 201**，全文件 `BEGIN; ... COMMIT;` 事务块成功执行。
- 函数替换校验（部署后 `pg_get_functiondef`）：

| 加固标记 | 是否存在 |
|---|---|
| `'AUTHENTICATION_REQUIRED'`（显式鉴权早返回） | ✅ |
| `'ORDER_UNAVAILABLE'`（非本人订单拦截，使用 `IS DISTINCT FROM`） | ✅ |
| `'INSUFFICIENT_BALANCE'`（余额不足拦截） | ✅ |
| `'GET DIAGNOSTICS'`（扣款行数守卫，防并发重复扣款） | ✅ |
| `payment_order_id` 写入 escrow（F 检查依赖） | ✅ |
| `FOR UPDATE`（订单/钱包行锁序列化） | ✅ |
| `IS DISTINCT FROM`（安全处理 NULL buyer_id） | ✅ |
| `SECURITY DEFINER` | ✅ (`prosecdef=true`) |
| `search_path=''` | ✅ (`proconfig=["search_path=\"\""]`) |
| 参数签名 `pay_with_balance(uuid)` / 返回 `jsonb` | ✅ 不变 |

- 权限：`GRANT EXECUTE ... TO authenticated`；`REVOKE ALL ... FROM PUBLIC` / `anon`（与 0054 一致）。

---

## 3. 业务验证 A–F（单一 `BEGIN ... ROLLBACK` 事务内完成，测试数据不落库）

测试方法：用 `INSERT INTO auth.users` 建立买家 / 卖家 / 低余额买家三个测试账号（0049 触发器自动建 profile），手动建钱包（余额 1000 / 0 / 10），手动建两张 `pending` 订单（`total_amount=110`）。因 RPC 内部使用 `auth.uid()`，通过 `SET LOCAL "request.jwt.claims" = '{"sub":"<uuid>"}'` 在事务内模拟登录态（Management API 以 `postgres` 连接无 JWT，此为本系列已验证技巧）。整段测试包在 `ROLLBACK` 内，Beta 干净。

### A — authenticated 用户正常支付 ✅
```
success: true
order_status: "paid"
balance_after: 890        (1000 - 110)
escrow_status: "frozen"
payment_order_id: "e2f9b1f4-..."
payment_no: "PAY20260730060341975117FB0"
```
买家余额正确扣减 110，订单置 `paid`，托管置 `frozen`。

### B — 非订单用户支付失败 ✅
卖家（非订单买家）调用 `pay_with_balance(order1)`：
```
success: false
code: "ORDER_UNAVAILABLE"
error: "Order unavailable"
```
`v_order.buyer_id IS DISTINCT FROM v_actor` 正确拦截越权。

### C — 余额不足失败 ✅
低余额买家（钱包余额 10）支付 `total_amount=110` 的订单：
```
success: false
code: "INSUFFICIENT_BALANCE"
balance: 10
required: 110
```

### D — 重复支付不会重复扣款 ✅
订单已 `paid` 后，原买家再次调用：
```
success: false
code: "ORDER_NOT_PAYABLE"
status: "paid"
```
余额校验（`D_bal`）：`buyer_balance=890`、`buyer_frozen=110`、`expected_after_one_payment=890` → **仅发生一次扣款**，无重复扣款。

### E — 支付成功生成 escrow ✅
`escrow_count=1`、`escrow_status="frozen"`（订单 `order1` 对应一条托管记录）。

### F — escrow 关联 payment_order ✅
`payment_order_linked=true`；`escrow_records.payment_order_id = e2f9b1f4-...`，与 A 返回的 `payment_order_id` 一致 → 托管记录与支付单显式关联。

---

## 4. 约束遵守确认

| 约束 | 遵守 |
|---|---|
| 不修改 `create_marketplace_order` | ✅ 验证 `create_marketplace_order(uuid,text)` 仍存在且未变（count=1） |
| 不修改 Portfolio | ✅ 未触碰 portfolio 相关函数/表 |
| 不修改 AI | ✅ 未触碰 AI 逻辑 |
| 不修改其他 RPC | ✅ 仅 `CREATE OR REPLACE` 了 `pay_with_balance`，未动其他 RPC |
| 不执行其他 migration | ✅ 只运行 0055 |
| 不 commit / 不 push | ✅ 未做版本控制操作 |

---

## 5. Rollback 脚本

- 路径: `supabase/rollbacks/0055_pay_with_balance_hardening_rollback.sql` ✅ 存在
- 内容: `CREATE OR REPLACE` 将 `pay_with_balance(uuid)` 还原为 repo 0035 形态（旧版逻辑），保留 `GRANT EXECUTE TO PUBLIC`（注意：rollback 会**重新放开 PUBLIC 执行权限**，并丢失 0055 的 `AUTHENTICATION_REQUIRED` / `ORDER_UNAVAILABLE` / `GET DIAGNOSTICS` / `payment_order_id` 关联等加固，属于预期回滚语义）。
- 现有 payment/escrow/order 数据保留不删。
- **本次未执行 rollback**。

---

## 6. 制品校验（SHA-256）

| 文件 | SHA-256 |
|---|---|
| `supabase/migrations/0055_pay_with_balance_hardening.sql` | `D2E1825D3AEB86F8A3390DE294DCC0BCBB2390841DD2A6E6B9CB0FC7B391E826` |
| `supabase/rollbacks/0055_pay_with_balance_hardening_rollback.sql` | `3F1B5C820A9B95CBC5819A92464CA5FDE718FC20E3E4AADA81F28233A12F0FE9` |

---

## 7. 清理与回归

- 业务验证在 `ROLLBACK` 事务内完成 → 测试账号 / 订单 / escrow / payment_orders 全部回滚。
- 最终复核：`leftover_users=0`、`leftover_orders=0`、`leftover_escrow=0`、`leftover_payment_orders=0` → **Beta 干净**。
- `pay_with_balance(uuid)` 持续为加固版；`create_marketplace_order(uuid,text)` 持续存在且未变（无回归）。

---

## 8. 结论

0055 已成功部署至 Cardrealm Beta，业务验证 A–F 全部通过：鉴权早返回、越权拦截、余额不足拦截、重复支付幂等（无重复扣款）、支付成功生成托管、托管与支付单显式关联。未违反任何任务约束，测试数据已清理，Beta 处于干净状态。建议评审通过后保留部署；如需回滚，使用上述 rollback 脚本（注意其会重新放开 PUBLIC 权限并撤销加固）。
