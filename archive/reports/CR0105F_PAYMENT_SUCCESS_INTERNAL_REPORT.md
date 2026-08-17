# CR-0105-F Payment Success Internal Refactor Report

- 任务：TASK-CR-0105-F
- 项目：Cardrealm Payment Success Internal Refactor
- 日期：2026-07-31（Asia/Shanghai）
- 状态：CODE COMPLETE / NOT DEPLOYED / WAITING CEO REVIEW

## 1. 审计结论

审计对象：0035 中的 public.process_payment_success(text,text,text,jsonb)。

| 检查项 | 旧实现结论 | 风险 |
|---|---|---|
| PUBLIC execute | 未显式 REVOKE；PostgreSQL 新函数默认向 PUBLIC 授予 EXECUTE | P0 |
| authenticated execute | 通过 PUBLIC 默认权限继承可调用 | P0 |
| service_role 调用 | 没有专属授权边界，也没有 runtime role guard | P0 |
| SECURITY DEFINER | 是 | 放大上述公开执行风险 |
| search_path | 固定为空字符串 | PASS，但不能弥补调用授权和业务验证缺失 |
| provider 验证 | caller 直接提供 provider/trade/raw payload | P0 |
| callback verified 检查 | 无 | P0 |
| 原子失败 | 部分写入后以普通 RETURN 返回错误 | 可能提交不完整支付状态 |
| escrow 防重 | ON CONFLICT DO NOTHING | 会隐藏异常 escrow 冲突，不能证明状态一致 |

旧入口允许调用者自行声明支付成功事实，不能继续保留。

## 2. 收口设计

新增未部署 migration：

- supabase/migrations/0061_payment_success_internal.sql
- supabase/rollbacks/0061_payment_success_internal_rollback.sql

0061：

1. 先撤销旧四参数函数对 PUBLIC、anon、authenticated、service_role 的全部权限。
2. 删除 process_payment_success(text,text,text,jsonb)。
3. 创建 process_payment_success(payment_callback_id uuid)。
4. 新函数保持 SECURITY DEFINER，并固定 SET search_path = ''。
5. 显式撤销 PUBLIC、anon、authenticated，只向 service_role 授予 EXECUTE。
6. 函数内部再次检查 auth.role() = service_role，形成 ACL + runtime guard 双门禁。
7. rollback 只删除新内部函数，故意不恢复不安全的旧入口，保持 fail closed。

新的调用者不能提交 payment_no、trade_no、provider 或 raw callback 来声明成功，只能提交数据库中既有 callback ID。

## 3. verified callback 门禁

内部函数按固定顺序加锁：

payment_callbacks → payment_orders → orders → escrow_records

必须满足：

- callback 存在；
- verify_status='verified'；
- verified_at 非空；
- callback_status='pending'；
- provider 为 alipay 或 wechat；
- callback provider/payment/amount 与 payment order 一致；
- order 类型还必须核对 order ID、buyer、amount、currency；
- payment 和 order 都处于允许的 pending 状态。

rejected、received、failed、processing、已关闭、已退款或字段不一致的记录均不能进入 paid。

## 4. 原子结算与防重

同一次数据库事务中完成：

- payment_orders pending → paid；
- order 类型：orders → paid，创建一条 frozen escrow；
- recharge 类型：钱包余额和 recharge ledger 更新；
- payment_callbacks pending → processed，并写 processed_at。

任何异常抛出时整个函数事务回滚，不保留部分 paid 状态。

防重控制：

- callback 行 FOR UPDATE 串行化相同 callback。
- processed callback 返回原 payment 的幂等结果，不重复写钱包、通知或 escrow。
- payment 行 FOR UPDATE 防止不同 callback 对同一 payment 重复结算。
- payment 已 paid 但当前 callback 未 processed 时返回 PAYMENT_ALREADY_SETTLED，不把第二个 callback 冒充成功。
- order_id 唯一约束继续保护 escrow；新函数发现已有 escrow 时返回 ESCROW_ALREADY_EXISTS，不再使用 ON CONFLICT DO NOTHING 隐藏异常。
- processed order callback 的幂等返回会再次核对 paid payment 与 escrow 状态一致性；不一致时抛异常。
- payment success 只创建 frozen escrow，不释放卖家资金。

## 5. 重复 escrow 释放边界

CR-0105-F 不调用 escrow_release_to_seller，也不向 seller wallet 入账。

既有 0056 release 流程：

- 锁定 order 和 escrow；
- 只接受 escrow.status='frozen'；
- 首次释放后改为 released；
- 后续重复调用因状态不再是 frozen 而拒绝。

0061 不修改或扩大该入口权限，因此未验证 callback 和重复 payment success 都不能触发 escrow release。

## 6. 测试

新增：

tests/cr0105f_payment_success_internal_test.sql

该测试在单一事务内运行并最终 ROLLBACK，覆盖：

- 旧四参数函数已不存在；
- PUBLIC、anon、authenticated 无 EXECUTE；
- service_role 有 EXECUTE；
- SECURITY DEFINER 与空 search_path；
- 临时授权 authenticated 后，runtime service-role guard 仍拒绝；
- rejected callback 不能改变 payment；
- verified callback 首次完成 payment/order/escrow/callback 状态闭环；
- 完全相同 callback 第二次调用返回 idempotent=true；
- 最终仅一条 frozen escrow；
- payment success 不产生 seller sale 入账。

## 7. 当前验证状态

PASS — 0061 静态定义包含旧函数撤销与删除。

PASS — 新函数仅接收 callback UUID，包含 service-role runtime guard。

PASS — PUBLIC/anon/authenticated 显式 REVOKE，service_role 显式 GRANT。

PASS — SECURITY DEFINER + SET search_path = ''。

PASS — verified、金额、provider、payment、order、currency 和状态检查。

PASS — callback/payment/order/escrow 行锁及 processed 幂等分支。

PASS — rollback 不恢复不安全旧入口。

NOT VERIFIED — 0061 未部署，数据库事务测试未运行。

NOT VERIFIED — service_role 真实 Edge Function 集成未执行。

NOT VERIFIED — Beta/Staging/production 状态。

## 8. 范围与限制

- 未部署 migration。
- 未修改 CR-0105-E Edge Function 自动调用结算；可信调用编排仍需后续审核。
- 未连接真实支付宝/微信或生产密钥。
- 未修改 escrow release/refund 的业务授权。
- 未 commit，未 push。
- 本地文件和静态检查不能证明远程数据库已收口。

## 9. 最终结论

CODE COMPLETE — internal callback-ID settlement refactor prepared

NOT DEPLOYED / DATABASE NOT VERIFIED / NO COMMIT / NO PUSH

WAITING CEO REVIEW