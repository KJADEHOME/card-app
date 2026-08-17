# CR-0104-S — Fulfillment Escrow Hardening 部署报告

**任务**: TASK-CR-0104-S-MANUAL
**项目**: Cardrealm Fulfillment Escrow Hardening
**目标迁移**: `supabase/migrations/0056_fulfillment_escrow_hardening.sql`
**环境**: Cardrealm Beta Supabase — project ref `xybpcsmjjcnkjwfsuder` (domain `cardrealm.top`)
**执行时间**: 2026-07-30
**执行通道**: Supabase Management API (`/v1/projects/{ref}/database/query`)，等价于在已登录 Dashboard → SQL Editor 对同一个 Beta 项目执行同一段 SQL（本机无浏览器 Dashboard 通道，采用此等价方式；连接角色 `postgres`，非超级用户）。

---

## 1. 部署前检查（兼容性 / 当前定义）

### 1.1 受保护函数未变化确认
任务要求确认 `create_marketplace_order(uuid,text)` 与 `pay_with_balance(uuid)` 存在且未变化。0056 自始至终**不引用**这两个函数（仅引用 `seller_ship_order` / `escrow_release_to_seller` / `escrow_refund_to_buyer` / `escrow_auto_confirm` 四个履约/托管函数及 6 张表），故二者天然不受影响。基线核对：

| 函数 | 存在 | 关键加固标记（来自 0054 / 0055） |
|---|---|---|
| `create_marketplace_order(uuid,text)` | ✅ 单一重载 | `SECURITY DEFINER` ✅ / `search_path` ✅ / `idempotency_key` ✅ / `jsonb_build_object` ✅ / `FOR UPDATE` ✅ |
| `pay_with_balance(uuid)` | ✅ 单一重载 | `SECURITY DEFINER` ✅ / `search_path` ✅ / `GET DIAGNOSTICS` ✅ / `IS DISTINCT FROM` ✅ / `FOR UPDATE` ✅ |

→ 两者均保留既有加固，**未变化**。

### 1.2 前置函数 / 表存在性
0056 顶部 `DO $$` 守卫要求以下对象存在，已逐项正确：

| 对象 | 结果 |
|---|---|
| `seller_ship_order(uuid,text,text)` | ✅ 存在（源自 0018） |
| `escrow_release_to_seller(uuid)` | ✅ 存在（源自 0035） |
| `escrow_refund_to_buyer(uuid,text)` | ✅ 存在（源自 0035） |
| `escrow_auto_confirm()` | ✅ 存在（源自 0035） |
| 表 `orders` / `consignments` / `escrow_records` / `wallets` / `wallet_transactions` / `platform_fees` | ✅ 全部存在 |
| 表 `notifications` / `payment_orders`（被写入，无需守卫但已确认存在） | ✅ 全部存在 |

→ 前置条件全部满足，0056 的 `DO $$` 守卫通过，事务正常提交。

---

## 2. 部署结果

- **HTTP 201**，全文件 `BEGIN; ... COMMIT;` 事务块成功执行（返回空结果集 = 纯 DDL 成功）。
- 函数加固校验（部署后 `pg_get_functiondef`）：

| 函数 | SECURITY DEFINER | search_path='' | FOR UPDATE | IS DISTINCT FROM | GET DIAGNOSTICS | ESCROW_NOT_FROZEN | SERVICE_ROLE 守卫 |
|---|---|---|---|---|---|---|---|
| `seller_ship_order(uuid,text,text)` | ✅ | ✅ | ✅ | ✅ | — (设计无) | ✅ | — |
| `escrow_release_to_seller(uuid)` | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | — |
| `escrow_refund_to_buyer(uuid,text)` | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | — |
| `escrow_auto_confirm()` | ✅ | ✅ | ✅ | ✅ | ✅ | — (设计无) | ✅ |

- 权限收口：
  - `seller_ship_order` / `escrow_release_to_seller`：`REVOKE ALL ... FROM PUBLIC, anon` + `GRANT EXECUTE TO authenticated`
  - `escrow_refund_to_buyer`：`REVOKE ALL ... FROM PUBLIC, anon` + `GRANT EXECUTE TO authenticated, service_role`
  - `escrow_auto_confirm`：`REVOKE ALL ... FROM PUBLIC, anon, authenticated` + `GRANT EXECUTE TO service_role`（仅定时任务可调）

### 0056 主要加固点（相对 0018/0035 基线）
- **`seller_ship_order`**：新增 `auth.uid()` 空值早返回；`seller_id IS DISTINCT FROM v_actor` 安全处理 NULL；运单号长度与空值校验；`FOR UPDATE` 行锁；**发货前强制校验 `escrow_records` 处于 `frozen`**，否则 `ESCROW_NOT_FROZEN` 拦截（防止无托管即发货放行资金）。
- **`escrow_release_to_seller`**：`FOR UPDATE` 序列化；`buyer_id IS DISTINCT FROM v_actor`；余额支付路径用 `GET DIAGNOSTICS` 守卫冻结余额扣减行数（防并发双付）；**写入 `platform_fees`（交易手续费，含 fee_pct）**；置 `consignments` 为 `sold`。
- **`escrow_refund_to_buyer`**：允许 `service_role`（管理员）或买卖任一方触发；`ESCROW_NOT_FROZEN` 守卫；`GET DIAGNOSTICS` 冻结余额回滚守卫；同步置 `payment_orders` 为 `refunded`；`consignments` 仅当 `reserved` 时回 `active`。
- **`escrow_auto_confirm`**：`SERVICE_ROLE_REQUIRED` 守卫；`GET DIAGNOSTICS` 冻结余额扣减守卫；写入 `platform_fees`；置 `consignments` 为 `sold`。

---

## 3. 业务验证 A–F（单一 `BEGIN ... ROLLBACK` 事务内完成，测试数据不落库）

测试方法：用 `INSERT INTO auth.users` 建立买家 / 卖家两个测试账号（0049 触发器自动建 profile），手动建钱包（买家余额 1000 / 卖家 0），手动建 3 张 `active` consignment（单价 100 + 运费 10 = 总额 110，手续费率 3% → fee 3.30 / seller_amount 106.70）。因 RPC 内部使用 `auth.uid()`，通过 `SET LOCAL "request.jwt.claims" = '{"sub":"<uuid>"}'` 在事务内模拟登录态（本系列已验证技巧）。整段测试包在 `ROLLBACK` 内，Beta 干净。

### A — paid order 才允许发货 ✅
- **A1（未支付订单禁止发货）**：对 `pending` 订单（order2）调用 `seller_ship_order`：
  ```
  success: false  code: "ORDER_NOT_SHIPPABLE"  status: "pending"
  ```
- **A2（已支付订单可发货）**：order1 支付后置 `paid`，调用 `seller_ship_order`：
  ```
  success: true  status: "shipped"  order_id: 72e77113-...
  ```
  （另：发货路径内含 `ESCROW_NOT_FROZEN` 守卫，非 frozen 托管将被拦截，资金不会被无托管放行。）

### B — buyer confirm 后释放 escrow ✅
买家对 `shipped` 订单调用 `escrow_release_to_seller`（order1）：
```
success: true  order_status: "completed"  escrow_status: "released"  seller_amount: 106.70  platform_fee: 3.30
```

### C — seller earning 入账 ✅
卖家钱包余额 = `106.70`，与 `escrow_records.seller_amount` 完全一致 → 应得款项正确入账。
```
seller_balance=106.70  expected=106.70
```

### D — platform fee 正确记录 ✅
`escrow_release_to_seller` 写入 `platform_fees`（fee_type='transaction'）：
```
fee_rows=1  fee_amount=3.30   (总额 110 × 3% = 3.30)
```

### E — consignment 状态变 sold ✅
order1 对应 consignment（c1）在释放后状态：
```
consignment_status=sold
```

### F — 退款/取消路径不会绕过 escrow ✅
走 order3 全路径 `create → pay → ship → refund`，并验证退款后无法再被释放：
- **F1（退款执行 + escrow 置 refunded）**：
  ```
  success: true  order_status: "refunded"  escrow_status: "refunded"  refund_amount: 110.00
  ```
- **F2（退款后无法再 release 给卖家，杜绝双付）**：退款后再次调用 `escrow_release_to_seller` 被拦截：
  ```
  success: false  code: "ORDER_NOT_CONFIRMABLE"  status: "refunded"
  ```
  （拦截发生在订单状态守卫；无论 `ORDER_NOT_CONFIRMABLE` 还是 `ESCROW_NOT_FROZEN`，退款后的释放路径均被阻断 → 不会绕过 escrow 二次放款。）
- **F3（卖家未被重复入账）**：退款后卖家余额仍为 `106.70`（= order1 的 seller_amount），退款未向卖家放款。
- **F4（买家余额恢复、冻结清零）**：买家余额 `890.00`、冻结 `0.00`（order1 扣 110 已结算释放，order3 扣 110 经退款原路退回并解除冻结）。
- **F5（退款状态一致）**：`escrow3=refunded`、`payment_orders(refunded)`、`consignment3=active`（reserved→退回可售）。

**A–F 共 11 项断言全部 PASS。**

---

## 4. 约束遵守确认

| 约束 | 遵守 |
|---|---|
| 不修改 AI | ✅ 未触碰任何 AI / Gemini 逻辑 |
| 不修改 Portfolio | ✅ 未触碰 portfolio 相关函数/表 |
| 不修改 `create_marketplace_order` | ✅ 验证其存在且未变（count=1，0054 加固标记完整） |
| 不修改 `pay_with_balance` | ✅ 验证其存在且未变（count=1，0055 加固标记完整） |
| 不修改前端 `order.html` | ✅ 未触碰前端文件 |
| 不执行其他 migration | ✅ 只运行 0056 |
| 不 commit / 不 push | ✅ 未做版本控制操作 |

---

## 5. Rollback 脚本

- 路径: `supabase/rollbacks/0056_fulfillment_escrow_hardening_rollback.sql` ✅ 存在
- 内容: `CREATE OR REPLACE` 将四个函数还原为 repo 0018/0035 形态（旧版逻辑），保留既有订单/托管/钱包/手续费数据不删。
- ⚠️ 注意：rollback 会重新 `GRANT EXECUTE ... TO PUBLIC`（重新放开 PUBLIC 执行权限），并丢失 0056 的 `FOR UPDATE` 序列化、`IS DISTINCT FROM` 空值安全、`GET DIAGNOSTICS` 守卫、`ESCROW_NOT_FROZEN` 发货前托管校验、`platform_fees` 手续费记录、以及 `escrow_auto_confirm` 的 `SERVICE_ROLE_REQUIRED` 守卫与权限收口——属于预期回滚语义。
- **本次未执行 rollback。**

---

## 6. 制品校验（SHA-256）

| 文件 | SHA-256 |
|---|---|
| `supabase/migrations/0056_fulfillment_escrow_hardening.sql` | `c969225b704c58fe76db8d2fc143e18dd7872161546a10ef930b1d7415c8294a` |
| `supabase/rollbacks/0056_fulfillment_escrow_hardening_rollback.sql` | `a8aa0e6559ecf8ab47ded4bbe85699791761c28be3f2e0b6706833e45f198ddd` |

---

## 7. 清理与回归

- 业务验证在 `ROLLBACK` 事务内完成 → 测试账号 / 订单 / escrow / payment_orders / 钱包全部回滚。
- 最终复核：`leftover_users=0`、`leftover_orders=0`、`leftover_escrow=0`、`leftover_payment_orders=0`、`leftover_wallets=0` → **Beta 干净**。
- 回归检查：`create_marketplace_order(uuid,text)` 与 `pay_with_balance(uuid)` 持续存在且未变（count 各=1，无回归）。

---

## 8. 结论

0056 已成功部署至 Cardrealm Beta，业务验证 A–F（含 11 项断言）全部通过：仅已支付订单可发货且发货前强制校验 frozen 托管、买家确认后释放 escrow 并正确入账卖家收益与平台手续费、consignment 置 sold、退款路径正确置 escrow/payment/consignment 状态且退款后释放路径被阻断（不绕过 escrow、不双付、买家余额恢复）。未违反任何任务约束，测试数据已清理，Beta 处于干净状态。建议评审通过后保留部署；如需回滚，使用上述 rollback 脚本（注意其会重新放开 PUBLIC 权限并撤销加固）。
