# CR-0105-F Payment Security Deployment — Deploy Report

**项目**: Cardrealm (卡域APP)
**任务**: TASK-CR-0105-F-MANUAL — Payment Security Deployment (0059 / 0060 / 0061)
**环境**: Cardrealm Beta Supabase — `ref: xybpcsmjjcnkjwfsuder` (域名 cardrealm.top)
**执行时间**: 2026-07-31
**执行方式**: Supabase Management API (`/v1/projects/{ref}/database/query`, postgres 连接角色)
**操作人**: 冰沙 (WorkBuddy)

---

## 1. 概览

按既定顺序部署了三条支付安全链路迁移，关闭了「调用方可控的第三方支付成功入口」：

| 迁移 | 作用 | 部署结果 |
|---|---|---|
| 0059 `payment_callbacks` | 创建支付回调证据层表 + 不可篡改/终态审计触发器 | ✅ HTTP 201 |
| 0060 `payment_callback_verification` | 增加 `failed_reason` 列 + 审计触发器纳入失败原因终态校验 | ✅ HTTP 201 |
| 0061 `payment_success_internal` | **删除** `process_payment_success(text,text,text,jsonb)`（调用方可控、无鉴权入口），**新建** `process_payment_success(uuid)`（仅 `service_role` 可执行、仅按「已验证回调 ID」结算） | ✅ HTTP 201 |

业务验证 **A–E 全部 PASS**（共 9 项断言），验证事务 `ROLLBACK` 后 Beta 零残留，所有受保护 RPC 未变、无回归。

---

## 2. 前置检查（部署前）

| 检查项 | 结果 |
|---|---|
| `public.payment_callbacks` 不存在（0059 前置） | ✅ PASS（不存在） |
| `public.payment_orders` / `public.orders` 存在（0059 前置） | ✅ PASS |
| `protect_payment_callback_audit()` 不存在（0059 前置） | ✅ PASS（不存在） |
| `public.payment_callbacks.failed_reason` 不存在（0060 前置） | ✅ PASS（不存在） |
| `process_payment_success(text,text,text,jsonb)` 存在（0061 前置，待删除） | ✅ PASS（存在） |
| `process_payment_success(uuid)` 不存在（0061 前置） | ✅ PASS（不存在） |
| `payment_orders.payment_no` 唯一（0059 FK 依赖） | ✅ PASS（唯一约束存在） |
| 0061 依赖表 `escrow_records/wallets/wallet_transactions/platform_config/notifications` 均存在 | ✅ PASS |

结论：三条迁移均满足前置 guard，Beta 此前未部署过 0059/0060/0061。

---

## 3. 部署结果

### 0059 — 支付回调证据层
- 新建 `public.payment_callbacks` 表：不可变证据列 + `verify_status`/`callback_status` 状态机 CHECK 约束 + `payment_no`/`order_id` FK + `(provider, trade_no)` 唯一（回调幂等）。
- 新建 `protect_payment_callback_audit()` 触发器函数（BEFORE UPDATE，不可篡改 + 验证结果/已处理状态为终态）。
- RLS：`ENABLE ROW LEVEL SECURITY` + `FORCE ROW LEVEL SECURITY`，仅 `service_role` 持有 SELECT/INSERT/UPDATE。
- SQL 返回空结果集，HTTP 201 → 事务提交成功。

### 0060 — 验证结果元数据
- `payment_callbacks` 增加 `failed_reason TEXT` 列 + 对应 CHECK（`verify_status='rejected'` 必须非空失败原因）。
- `CREATE OR REPLACE` 审计触发器，将 `failed_reason` 纳入验证结果终态校验。
- SQL 返回空结果集，HTTP 201 → 提交成功。

### 0061 — 内部结算入口
- `REVOKE ALL ... FROM PUBLIC, anon, authenticated, service_role` + `DROP FUNCTION process_payment_success(TEXT, TEXT, TEXT, JSONB)` —— **关闭调用方可控入口**。
- 新建 `process_payment_success(p_callback_id UUID)`：`SECURITY DEFINER` + `search_path=''` + `auth.role()='service_role'` 守卫 + 行锁 `FOR UPDATE` + 全链路鉴权/幂等/防重放校验。
- 仅 `GRANT EXECUTE ... TO service_role`。
- SQL 返回空结果集，HTTP 201 → 提交成功。

### 部署后校验（post-deploy）
| 项 | 结果 |
|---|---|
| `payment_callbacks` 表存在 | ✅ true |
| `failed_reason` 列存在（0060 生效） | ✅ true |
| `protect_payment_callback_audit()` 存在 | ✅ true |
| 旧 `process_payment_success(text,text,text,jsonb)` 已删除 | ✅ legacy_gone=true |
| 新 `process_payment_success(uuid)` 已创建 | ✅ uuid_present=true |
| 新函数 `SECURITY DEFINER` + `search_path=''` | ✅ true |
| 守卫标记 `SERVICE_ROLE_REQUIRED` / `CALLBACK_NOT_VERIFIED` / `PAYMENT_ALREADY_SETTLED` / `ESCROW_ALREADY_EXISTS` / `CALLBACK_NOT_FOUND` | ✅ 全存在 |
| 执行权限 anon / authenticated / public | ✅ 全部 NONE |
| 执行权限 service_role | ✅ EXEC |

---

## 4. 业务验证 A–E（BEGIN…ROLLBACK 内，零残留）

为驱动 `service_role`-only 函数，验证事务内临时 `GRANT EXECUTE ... TO postgres` 并 `SET LOCAL "request.jwt.claims"='{"role":"service_role"}'`（二者均随 `ROLLBACK` 撤销，不落 Beta）。测试数据：买家/卖家 `auth.users`、1 笔 `pending` 订单、`pending`/`paid` 两笔 `payment_orders`、3 条 `payment_callbacks`（已验证/未验证/已支付关联）。

| 步骤 | 调用 | 实际返回 | 期望 | 结论 |
|---|---|---|---|---|
| **A** 未验证 callback 无法进入支付成功 | `process_payment_success(未验证cb)` | `{"success":false,"code":"CALLBACK_NOT_VERIFIED"}` | 拦截 | ✅ PASS |
| **B** verified callback 进入内部结算 | `process_payment_success(已验证cb)` | `{"success":true,"idempotent":false,"business_type":"order"}` | 结算成功 | ✅ PASS |
| **C** 重复 callback 幂等 | 再次 `process_payment_success(已验证cb)` | `{"success":true,"idempotent":true}` | 幂等 | ✅ PASS |
| **D** 已 paid 订单无法重复结算 | `process_payment_success(关联已paid payment的cb)` | `{"success":false,"code":"PAYMENT_ALREADY_SETTLED"}` | 拦截 | ✅ PASS |
| **E** escrow 不重复生成 | `COUNT(escrow WHERE order)` | `1` | =1（不重生） | ✅ PASS |

附加状态断言（均 PASS）：
- `order_status = 'paid'`（B 完成结算）
- `po1_status = 'paid'`（payment_orders 同步置 paid）
- `cb1_status = 'processed'`（回调标记已处理）
- `escrow_frozen = 'frozen'`（仅生成 1 条 frozen 托管，无重复）

**A–E 全部通过，验证事务 ROLLBACK 后 Beta 干净**（leftover users/orders/payorders/callbacks/escrow/notifications 全 = 0）。

---

## 5. 清理与回归

- **验证零残留**：如上，所有测试数据随 `ROLLBACK` 清除。
- **受保护对象未变化**（0061 不引用、未改动）：
  - `create_marketplace_order(uuid,text)` ✅ 存在
  - `pay_with_balance(uuid)` ✅ 存在
  - 0056 四函数 `seller_ship_order(uuid,text,text)` / `escrow_release_to_seller(uuid)` / `escrow_refund_to_buyer(uuid,text)` / `escrow_auto_confirm()` ✅ 全部存在且 `SECURITY DEFINER`
  - 0058 `cancel_order(uuid)` ✅ 存在
  - 旧 `process_payment_success(text,text,text,jsonb)` 已删除（预期内，无回归）

> 注：验证脚本中 `to_regprocedure('public.seller_ship_order(uuid)')` 等曾误报 false，经 `pg_proc` 直查确认为参数签名不匹配（这些函数带有额外 text 参数/无参数）所致，非真实缺失。

---

## 6. 约束遵守

| 约束 | 遵守 |
|---|---|
| 不要接生产密钥 | ✅ 仅用 Beta PAT + Beta ref，未触碰任何生产密钥/环境变量 |
| 不要修改业务逻辑 | ✅ 原样执行 0059/0060/0061 三条迁移，未对代码做任何编辑；0061 的结算语义与 0035 原实现一致，仅收口入口与鉴权 |
| 不要 commit | ✅ 未执行 git commit |
| 不要 push | ✅ 未执行 git push |
| 仅按顺序执行 0059→0060→0061 | ✅ 严格按序 |

---

## 7. 回滚说明

三条回滚脚本均存在且**不会重新打开安全漏洞**：

- **0059 rollback**：`DROP TRIGGER` + `DROP TABLE payment_callbacks` + `DROP FUNCTION protect_payment_callback_audit()`。（⚠️ 会删除 0059 之后产生的所有回调审计记录。）
- **0060 rollback**：删除 `failed_reason` 列/约束，将审计触发器还原为 0059 版本（保留回调行）。
- **0061 rollback**：仅 `DROP FUNCTION process_payment_success(UUID)`，**有意不恢复**旧的四参 `process_payment_success(text,text,text,jsonb)`。注释明确：「After rollback, external-provider payment finalization remains fail closed.」

> 结论：回滚链路为 fail-closed 设计，任何单条/多条回滚都不会让「调用方可控的支付成功入口」复现。本次未执行任何回滚脚本（部署验证均通过，无需回滚）。

---

## 8. 产物 SHA-256

| 文件 | SHA-256 |
|---|---|
| `supabase/migrations/0059_payment_callbacks.sql` | `b041e99a095b90f7aaa1fd9e9611518d665ec44b244153385ee04448b8207abd` |
| `supabase/migrations/0060_payment_callback_verification.sql` | `a2ea1adbe32bfcc7731e1012c9111d3ea53094076a60ef84184f6534dfcdd2f0` |
| `supabase/migrations/0061_payment_success_internal.sql` | `974586b28b459a122f6688bbb10b3512e3508c93713fabf30456c2256793b16f` |
| `supabase/rollbacks/0059_payment_callbacks_rollback.sql` | 存在（未执行） |
| `supabase/rollbacks/0060_payment_callback_verification_rollback.sql` | 存在（未执行） |
| `supabase/rollbacks/0061_payment_success_internal_rollback.sql` | 存在（未执行，fail-closed） |

---

## 9. 结论

✅ **TASK-CR-0105-F 完成**。0059/0060/0061 已按序部署至 Cardrealm Beta，支付安全链路闭合：
- 回调证据不可篡改、状态机终态受控；
- 第三方支付成功入口从「调用方可控、无鉴权」收口为「仅 `service_role` 按已验证回调 ID 结算」；
- A–E 业务验证全部通过，已支付/未验证/重复回调均被正确拦截，escrow 不重复生成；
- Beta 零残留，所有既有支付/履约/取消 RPC 未受影响，无回归；
- 全程未接生产密钥、未改业务逻辑、未 commit、未 push。

后续建议（非本次范围）：在独立的可信 webhook 服务中写入 `verify_status='verified'` + `verified_at`，并通过 `service_role` 调用 `process_payment_success(uuid)` 完成结算；前端/客户端切勿直接调用该 RPC。
