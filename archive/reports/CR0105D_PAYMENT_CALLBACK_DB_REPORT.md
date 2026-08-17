# CR-0105-D Payment Callback Database Layer Report

- 项目：Cardrealm Payment Callback Database Layer
- 日期：2026-07-30（Asia/Shanghai）
- 状态：CODE COMPLETE / NOT DEPLOYED / WAITING REVIEW

## 1. 交付物

1. `supabase/migrations/0059_payment_callbacks.sql`
2. `supabase/rollbacks/0059_payment_callbacks_rollback.sql`
3. `tests/cr0105d_payment_callbacks_test.sql`
4. `CR0105D_PAYMENT_CALLBACK_DB_REPORT.md`

本任务仅实现数据库证据层。未接入支付宝或微信，未新增 webhook，未修改 `process_payment_success()`，未改变现有 payment/order/escrow 状态机。

## 2. 数据模型

0059 新增 `public.payment_callbacks`，包含要求字段：

- `id`
- `provider`
- `trade_no`
- `payment_no`
- `order_id`
- `amount`
- `currency`
- `raw_payload`
- `signature`
- `verify_status`
- `callback_status`
- `created_at`
- `verified_at`

为支持处理审计，补充：

- `processed_at`
- `updated_at`

## 3. 完整性与幂等

| 控制 | 实现 |
|---|---|
| Provider 范围 | `alipay` / `wechat` CHECK |
| 回调幂等 | `UNIQUE(provider, trade_no)` |
| 本地支付关联 | `payment_no` FK -> `payment_orders.payment_no`, RESTRICT |
| 订单关联 | `order_id` FK -> `orders.id`, 删除订单后 SET NULL 保留审计 |
| 金额 | 必须大于零 |
| 币种 | 三位大写代码 |
| 验签状态 | `received / verified / rejected` |
| 处理状态 | `pending / processing / processed / failed` |
| 验签时间一致性 | 只有 verified 可以有 `verified_at` |
| 完成时间一致性 | 只有 verified + processed 可以有 `processed_at` |

该唯一键只提供数据库级重复回调保护，不代表已验证 provider 签名。签名验证属于后续可信 webhook 层。

## 4. 审计保护

`protect_payment_callback_audit()` trigger 允许可信处理层更新验证/处理状态，但禁止修改已记录证据：

- provider
- trade number
- payment/order association
- amount/currency
- raw payload
- signature
- creation timestamp

`verified`/`rejected` 验证结果是终态；`processed` 处理结果也是终态。这样可防止回调证据在结算后被重写。

## 5. 权限与 RLS

- RLS：`ENABLE` + `FORCE`
- `PUBLIC`：无表权限
- `anon`：无表权限
- `authenticated`：无表权限
- `service_role`：仅 `SELECT, INSERT, UPDATE`
- 先显式撤销 service_role 的既有/default privilege，再仅授予 `SELECT, INSERT, UPDATE`；不授予 DELETE，避免删除审计证据
- trigger function 对 PUBLIC/anon/authenticated 显式撤销执行权限
- 未创建客户端 RLS policy，因此客户端默认拒绝

0059 没有创建 PUBLIC RPC。未来 webhook 必须通过 service role 或更小权限的专用服务器角色写入。

## 6. 索引

- payment number 查询
- non-null order ID 查询
- verify/callback status + created timestamp 处理队列
- created timestamp 倒序审计
- unique provider/trade idempotency index（由 UNIQUE constraint 提供）

## 7. 测试覆盖

`tests/cr0105d_payment_callbacks_test.sql` 使用单事务并最终 `ROLLBACK`，覆盖：

1. 表存在；
2. RLS 已启用并强制；
3. anon/authenticated 无读写权限；
4. service_role 仅有 SELECT/INSERT/UPDATE，无 DELETE；
5. 首次回调记录成功；
6. 重复 `provider + trade_no` 被唯一约束拒绝；
7. 验证/处理状态可推进；
8. raw payload 等原始证据不可篡改；
9. processed 终态不可回退；
10. 非正金额被 CHECK 拒绝；
11. 不存在的 payment number 被 FK 拒绝；
12. 最终审计行字段和行数一致。

## 8. 验证状态

| 项目 | 状态 |
|---|---|
| 文件生成 | PASS |
| 静态范围检查 | PASS |
| `process_payment_success()` 未被 0059 引用或修改 | PASS |
| 支付宝接入 | NOT IMPLEMENTED（按限制） |
| 微信接入 | NOT IMPLEMENTED（按限制） |
| Beta migration 执行 | NOT DEPLOYED |
| Beta transaction test | NOT VERIFIED |

数据库事务测试只有在 0059 经审核并部署到目标环境后才能运行；本地文件存在和静态检查不能证明 Beta 状态。

## 9. Rollback

Rollback 顺序：

1. 删除 audit trigger；
2. 删除 `payment_callbacks`；
3. 删除 trigger function。

Rollback 会永久删除 0059 后记录的 callback 审计数据，文件中已显式警告。它不修改 `payment_orders`、`orders`、`escrow_records` 或现有 RPC。

## 10. 约束遵守

- 未接支付宝
- 未接微信
- 未修改 `process_payment_success()`
- 未修改其他支付 RPC
- 未部署
- 未 commit
- 未 push

**最终状态：CODE COMPLETE / NOT DEPLOYED / WAITING REVIEW。**
