# CR-0105-E Payment Webhook Verification Report

- 任务：TASK-CR-0105-E
- 项目：Cardrealm Payment Webhook Verification Layer
- 日期：2026-07-31（Asia/Shanghai）
- 状态：CODE COMPLETE / NOT DEPLOYED / WAITING CEO REVIEW

## 1. 交付物

- supabase/migrations/0060_payment_callback_verification.sql
- supabase/rollbacks/0060_payment_callback_verification_rollback.sql
- supabase/functions/payment-webhook-verify/index.ts
- supabase/functions/payment-webhook-verify/verify.mjs
- tests/cr0105e_payment_webhook_verify_test.mjs
- tests/cr0105e_payment_callback_verify_db_test.sql
- CR0105E_PAYMENT_WEBHOOK_VERIFY_REPORT.md

未写入真实支付宝/微信生产密钥，未部署 migration 或 Edge Function，未 commit，未 push。

## 2. verification service

verify.mjs 导出 verify_payment_callback()、verifyAndRecordPaymentCallback() 和 canonicalizeAlipayPayload()。必需输入为 provider、trade_no、payment_no、amount、currency、payload、signature；可选 order_id 只用于关联 0059 审计记录。

输入先进行 provider/currency 大小写、金额两位小数和必填字段规范化。结构错误 fail closed。

## 3. 支付宝 RSA2

- 排除 sign、sign_type 和空值，按参数名排序构造待验签串。
- 使用 Web Crypto RSASSA-PKCS1-v1_5 + SHA-256。
- 核对 app_id、seller_id、成功交易状态、payment/trade/amount/currency。
- 金额转换为整数分比较，避免浮点误差。
- 配置接口：ALIPAY_PUBLIC_KEY_PEM、ALIPAY_APP_ID、ALIPAY_SELLER_ID。

## 4. 微信支付 API v3

- payload 保留 timestamp、nonce、serial 和原始 body。
- 按官方格式构造验签串，按 serial 选择平台公钥执行 RSA-SHA256。
- 首次通知默认执行 300 秒时间窗检查。
- 使用 API v3 key 解密 AEAD_AES_256_GCM resource。
- 核对 mchid、appid、trade_state=SUCCESS、payment/trade/amount/currency。
- 配置接口：WECHATPAY_PUBLIC_KEYS_JSON、WECHATPAY_API_V3_KEY、WECHATPAY_MCH_ID、WECHATPAY_APP_ID。

没有接入真实密钥或证书。

## 5. 数据层与失败记录

0060 依赖 0059，新增 payment_callbacks.failed_reason：

- 成功：verify_status='verified'、verified_at 非空、failed_reason=NULL。
- 失败：verify_status='rejected'、callback_status='failed'、failed_reason 为稳定错误码。
- verified/rejected 后，验证状态、时间和失败原因均为终态。

0060 不创建公开 RPC，不修改 process_payment_success()，不改变 payment/order/wallet/escrow 状态。

## 6. 防重与幂等

0059 的 UNIQUE(provider, trade_no) 是最终并发防线。

- 首次通知完整验签后写入 verified 或 rejected。
- 完全相同的终态重复通知不新增、不推进状态，返回原 callback ID 和存储结果。
- 已 verified 的完全相同重试，即使后来密钥暂不可用或微信时间窗已过去，也返回幂等成功。
- 已 rejected 的完全相同重试返回原 failed_reason。
- 相同 provider/trade 但 payment、amount、currency、signature 或 payload 不同：DUPLICATE_CONFLICT。
- 并发插入命中 PostgreSQL 23505 后重读唯一行并做相同证据判断。

## 7. Edge Function 边界

index.ts 仅接受 POST，限制请求体 256 KiB，响应禁止缓存；配置只从 Deno secret environment 读取，使用服务端 service-role 访问 callback 表，异常 fail closed。

该层只验证 provider 事实并记录审计状态，不调用支付成功结算，不写 wallet/order/escrow。

## 8. 验证结果

本地命令：node tests/cr0105e_payment_webhook_verify_test.mjs

PASS — CR-0105-E payment webhook verification tests passed

覆盖支付宝合法/非法 RSA2、金额不一致；微信合法 API v3 签名与 AES-GCM 解密、过期时间戳、body 篡改；成功/失败状态；failed_reason；完全相同重复幂等；终态重复不依赖当前密钥；重复证据冲突。

语法检查：node --check supabase/functions/payment-webhook-verify/verify.mjs — PASS。

数据库事务测试文件已提供并最终 ROLLBACK。由于 0059/0060 未部署：

NOT VERIFIED — DATABASE MIGRATIONS NOT DEPLOYED

Deno Edge 集成、支付宝/微信官方 sandbox callback、生产环境：

NOT VERIFIED / NOT DEPLOYED

## 9. 已知限制

- 测试只使用运行时生成的 RSA key pair 和固定测试 AES key。
- 未实现 provider HTTP form/header 到统一输入对象的外层适配。
- 未调用 provider 主动查询接口二次确认。
- rejected 通知占用 provider/trade 终态唯一键；未来若需保留多次失败尝试，应另建 verification-attempt 审计模型，不能覆盖终态证据。
- 本任务不包含内部原子结算层；verified callback 不会自动把支付或订单改为 paid。

## 10. 结论

PASS — verification code and local cryptographic tests

NOT VERIFIED — database execution, Deno integration, provider sandbox, production

NOT DEPLOYED / NO COMMIT / NO PUSH / WAITING CEO REVIEW