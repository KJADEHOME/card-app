# CR-0105-B Cardrealm Payment Callback Security Audit

- 项目：Cardrealm Payment Callback Security Audit
- 日期：2026-07-30（Asia/Shanghai）
- 仓库：`D:\codex\cardrealm\card-app`
- 审计方式：只读静态审计与修复方案设计
- 约束：未修改代码、未生成 migration、未部署、未 commit、未 push

## 1. 审计结论

**结论：FAIL / P0 / RELEASE BLOCKED**

`public.process_payment_success(text,text,text,jsonb)` 当前不具备可信支付回调入口应有的安全边界：

- 使用 `SECURITY DEFINER` 执行资金与交易状态写入；
- 虽设置了 `search_path = ''`，但仓库中没有针对该函数的 `REVOKE`/`GRANT`；
- PostgreSQL 新函数默认授予 `PUBLIC EXECUTE`，因此按仓库定义，`anon`/`authenticated` 可能通过 PostgREST RPC 直接调用；
- 函数内部没有 `auth.uid()`、JWT role、`service_role` 或其他可信调用者校验；
- 不验证支付宝/微信签名，不验证商户号、应用 ID、支付金额、币种、支付结果和 provider 一致性；
- `trade_no` 没有唯一约束，同一支付平台交易号可被提交到不同本地支付单；
- 只按本地 `payment_no` 幂等，无法抵御跨支付单重放；
- 仓库中没有实际 webhook 服务实现，客户端 SDK 默认指向 `http://localhost:3001`；
- 测试脚本明确注释该函数“不检查 `auth.uid()`”，并直接模拟成功回调。

这不是单纯的权限配置遗漏，而是“外部支付事实未经验证就直接进入资金状态机”的系统性信任边界缺失。

## 2. 定位结果

### 2.1 数据库函数

定义位置：

- `supabase/migrations/0035_payment_escrow_system.sql:216`
- 签名：`public.process_payment_success(TEXT, TEXT, TEXT, JSONB)`
- 返回：`JSONB`
- 语言：`plpgsql`
- 安全模式：`SECURITY DEFINER`
- `search_path`：固定为空字符串

参数：

| 参数 | 当前用途 | 当前可信度 |
|---|---|---|
| `p_payment_no` | 查找本地 `payment_orders` | 完全由调用方提供 |
| `p_trade_no` | 写入支付平台交易号 | 不验签、不查重 |
| `p_provider` | 写入支付方式/流水描述 | 不与本地 payment provider 对比 |
| `p_callback_raw` | 原样保存回调 JSON | 仅存档，不参与真实性验证 |

### 2.2 调用入口

仓库扫描结果：

- 没有 Edge Function、Node route 或其他服务端 webhook 实现调用该函数；
- `js/payment-client.js` 只声明 `/api/payment/create`、`/api/payment/status/:paymentNo` 等客户端接口，默认服务地址是 `http://localhost:3001`；仓库中没有对应服务实现；
- `test-payment.html` 使用 localhost webhook URL，仅是历史沙箱页面；
- `supabase/migrations/test_simulate_payment_flow.sql` 直接调用函数模拟支付宝成功；
- 没有后续 migration 重定义或收紧该函数权限。

因此当前系统既没有可信回调接收层，也没有数据库内的可信调用者门禁。

## 3. 权限审计

| 检查项 | 结果 | 判定 |
|---|---|---|
| `SECURITY DEFINER` | 是 | 高权限写入面，需要严格收口 |
| 固定 `search_path` | `SET search_path = ''` | PASS |
| `REVOKE FROM PUBLIC` | 未发现 | FAIL |
| `REVOKE FROM anon` | 未发现 | FAIL |
| `REVOKE FROM authenticated` | 未发现 | FAIL |
| `GRANT TO service_role` | 未发现 | FAIL |
| `auth.uid()` 校验 | 无 | FAIL |
| JWT role/service-role 校验 | 无 | FAIL |
| 函数所有者审计 | 未进行线上查询 | NOT VERIFIED |
| Beta 实际 `proacl` | 未进行线上查询 | NOT VERIFIED |

### 3.1 可利用路径

按仓库语义，攻击者可能执行：

1. 创建或获得一个本地 `pending` payment order；
2. 直接调用 `rpc/process_payment_success`；
3. 自行提供任意 `trade_no`、`provider` 和伪造的 `callback_raw`；
4. 使充值余额增加，或使订单进入 `paid` 并创建 `frozen` escrow。

`create_payment_order` 同样是 `SECURITY DEFINER` 且没有显式 execute 收口。其 recharge 分支接受客户端提供的金额，未显式拒绝空 `auth.uid()`、非有限数值、负数、过大金额或过期/风控条件。它与开放的成功回调组合后，构成最严重的自助充值风险。

## 4. 当前支付状态流转审计

### 4.1 当前流程

```text
payment_orders.pending
        |
        | process_payment_success(payment_no, trade_no, provider, raw)
        v
payment_orders.paid
        |
        +-- recharge --> wallets.balance += amount
        |
        +-- order --> orders.paid --> escrow_records.frozen
```

### 4.2 已有正确机制

- 按 `payment_no` 查询 payment order 并使用 `FOR UPDATE`；
- `payment_no` 在表中唯一；
- 已为 `paid` 时返回幂等成功；
- 非 `pending` 状态拒绝；
- `escrow_records.order_id` 唯一，并使用 `ON CONFLICT (order_id) DO NOTHING`；
- 函数内 SQL 语句通常处于同一次数据库调用事务中。

这些机制只解决相同本地 payment order 的并发重复执行，不能证明外部支付真实发生。

### 4.3 状态机缺陷

1. **验证顺序错误**：函数先把 `payment_orders` 更新为 `paid`，再验证关联订单是否存在或是否适合支付。关联订单缺失时函数 `RETURN`，此前状态更新仍可随函数正常结束而提交。
2. **订单没有行锁**：order 分支读取 `orders` 时没有 `FOR UPDATE`，可能与取消、其他支付或状态流转并发。
3. **provider 不一致**：不检查 `p_provider = payment_orders.provider`。
4. **金额不一致**：不从已验签回调中取得并比较支付金额、币种，也不向 provider 查询确认。
5. **商户身份不一致**：不检查 Alipay `app_id`/`seller_id` 或 WeChat `mchid`/`appid`。
6. **支付结果不明确**：不检查 Alipay `TRADE_SUCCESS`/`TRADE_FINISHED` 或 WeChat `SUCCESS`。
7. **过期状态未检查**：不检查 `expires_at`，也没有针对 provider 已成功但本地已过期的明确策略。
8. **交易号可复用**：`payment_orders.trade_no` 仅有普通索引，不是 `(provider, trade_no)` 唯一约束。
9. **冲突被吞掉**：escrow `ON CONFLICT DO NOTHING` 后仍返回成功，没有核验既有 escrow 是否属于同一 payment、金额和双方。
10. **未知业务类型晚校验**：payment order 已被更新为 paid 后才可能返回“未知业务类型”。
11. **回调原文不是证据**：任意调用者可构造 `callback_raw`；当前存档不能证明验签通过。

## 5. Provider verification 设计

### 5.1 信任边界

推荐架构：

```text
Alipay / WeChat
      |
      | HTTPS webhook, raw request + provider headers
      v
Dedicated callback service / Supabase Edge Function
      |
      | 1. provider cryptographic verification
      | 2. merchant/order/amount/status verification
      | 3. normalized verified event
      v
service-role-only database finalization RPC
      |
      | one transaction + row locks + unique event keys
      v
payment paid -> order paid -> escrow frozen
```

关键原则：

- 公网 webhook 可以匿名接收，但只有验签通过的请求才可进入数据库结算入口；
- 浏览器、普通 JWT、anon key 不得调用最终结算 RPC；
- provider 私钥、公钥证书、APIv3 key、merchant ID 只存服务器 secret 管理，不进入前端或数据库回调参数；
- 不使用来源 IP 作为主要身份验证；IP allowlist 只能作为附加防御；
- 浏览器同步跳转结果仅用于 UI 提示，不能作为支付成功依据。

### 5.2 支付宝验证

建议使用支付宝官方 SDK 的 RSA2/证书验签能力，并对原始异步通知参数验签。验签成功后还必须核对：

- `out_trade_no` 等于本地 `payment_no`；
- `trade_no` 非空且在该 provider 下唯一；
- `app_id` 与配置一致；
- `seller_id` 与商户配置一致；
- `total_amount` 与本地 `payment_orders.amount` 精确一致；
- `trade_status` 仅接受设计允许的成功状态；
- 若字段、状态或金额存在歧义，调用支付宝服务端查询接口二次确认，不能直接入账。

支付宝官方文档要求异步通知验签，并说明异常通知需要忽略：[支付宝异步通知验签说明](https://aipay.alipay.com/docs/ai-web-app-payment-qianyi/api-list/async-notify-verify.html)。

### 5.3 微信支付 API v3 验证

使用官方 SDK/工具库完成：

- 使用 `Wechatpay-Serial` 选择微信支付公钥或平台证书；
- 以 `Wechatpay-Timestamp`、`Wechatpay-Nonce` 和原始 HTTP body 构造验签串；
- 使用 `Wechatpay-Signature` 验证签名；
- 使用 APIv3 key 对通知 resource 做 AES-GCM 解密；
- 核对 `mchid`、`appid`、`out_trade_no`、`transaction_id`、`trade_state`、币种和金额；
- 只接受成功支付状态，金额必须与本地 payment order 一致。

微信支付官方文档明确要求回调使用 timestamp、nonce、原始 body 和 serial 对应公钥/证书验签：[微信支付成功回调](https://pay.wechatpay.cn/doc/v3/merchant/4012791902)、[APIv3 签名验签规则](https://pay.wechatpay.cn/doc/v3/merchant/4012365342)。

## 6. Signature validation 设计

回调服务必须按以下顺序处理：

1. 限制 HTTP method、content type 和最大 body 大小；
2. 保留原始请求 bytes，不能先解析/重新序列化再验签；
3. 读取 provider 指定的签名、时间戳、nonce、证书序列号；
4. 检查时间戳允许窗口；
5. 从受信 secret/certificate store 读取验证材料；
6. 使用官方 SDK 验证签名；
7. 解密 provider payload（微信）；
8. 规范化事件，但保留 raw body hash、签名元数据和证书序列号；
9. 核对商户、应用、订单、金额、币种和成功状态；
10. 仅在全部通过后调用私有结算 RPC。

任何失败必须：

- 不改变 payment/order/escrow/wallet 状态；
- 记录最小化安全审计事件和失败原因；
- 不把密钥、完整敏感 payload 或内部差异暴露给调用方；
- 对可疑重复、金额不一致和商户不一致触发告警。

## 7. Idempotency 设计

需要三层幂等：

### 7.1 Provider event 幂等

- 对标准化事件建立唯一键，例如 `(provider, provider_event_id)`；
- 若 provider 没有稳定 event ID，使用 `(provider, trade_no, event_type)`；
- 存储 raw body SHA-256，重复键但不同 hash 应视为安全异常，而不是普通重试。

### 7.2 Payment 幂等

- `payment_no` 保持唯一；
- `(provider, trade_no)` 必须唯一；
- 锁定 `payment_orders` 行；
- 使用条件更新 `UPDATE ... WHERE status = 'pending'` 并检查影响行数；
- 已成功的相同事件返回相同 ACK，不重复加余额、创建 escrow 或通知。

### 7.3 Business settlement 幂等

- order 与 wallet 行按固定顺序 `FOR UPDATE`，避免死锁和并发双写；
- escrow 必须验证既有记录的 payment ID、buyer、seller、金额完全一致；
- 充值流水应有唯一的 provider payment/event reference；
- 通知和财务流水必须在同一事务中，且各自有业务幂等键。

## 8. Replay protection 设计

必须同时采用：

- provider 加密签名验证；
- 短时间戳容忍窗口，例如 5 分钟，具体遵循 provider SDK/协议；
- nonce/event/trade 唯一记录；
- `(provider, trade_no)` 唯一约束；
- raw payload digest 留存与冲突检测；
- payment order 过期检查及“provider 已成功但本地已过期”的人工/查询确认策略；
- 对重复失败、旧时间戳、证书序列异常和金额不符进行速率限制与告警；
- secret/certificate 轮换机制，旧证书仅在明确过渡期内有效。

仅依赖 `FOR UPDATE` 或“status 已 paid 就返回成功”不是防重放；它们只能限制同一数据库行的重复副作用。

## 9. 推荐数据库结算契约

最终结算入口不应继续接受未经验证的 `callback_raw` 作为支付事实。建议设计为 service-role-only 的内部契约：

- 输入：已验证事件 ID、provider、本地 payment ID、provider trade ID、验证后的金额/币种、支付完成时间、raw hash；
- 调用权限：`REVOKE FROM PUBLIC, anon, authenticated`，仅 `service_role` 或隔离的 webhook DB role；
- 运行时二次校验 JWT/database role，权限和函数内守卫双重收口；
- `SECURITY DEFINER` 时继续固定空 `search_path`，所有对象全限定 `public.`；
- 在单事务内按 payment -> order -> wallet/escrow 固定顺序加锁；
- 在任何写入前完成 provider、merchant、金额、币种、业务类型、订单双方和状态验证；
- 只有从 `pending` 成功转换的一次调用可以产生财务副作用；
- 所有冲突必须验证语义一致，禁止无条件 `ON CONFLICT DO NOTHING` 后返回成功。

公网 webhook 与内部结算 RPC 应是两个独立层：数据库函数不能负责验证任意 provider 原始签名格式，webhook 也不能直接散写多张资金表。

## 10. 测试与审核门禁设计

后续实现必须至少验证：

| 用例 | 预期 |
|---|---|
| 合法支付宝成功回调 | payment paid，order paid，escrow frozen |
| 合法微信成功回调 | 同上 |
| 签名错误 | 无数据库状态变化 |
| 原始 body 被修改 | 验签失败，无状态变化 |
| 商户/app ID 不一致 | 拒绝并告警 |
| provider 不一致 | 拒绝 |
| 金额/币种不一致 | 拒绝并告警 |
| 非成功 trade state | 不结算 |
| 过期 timestamp | 拒绝 |
| 同一 event 重放 | 幂等 ACK，无重复副作用 |
| 同一 trade_no 用于另一 payment | 唯一约束/逻辑拒绝 |
| 同一 payment 不同 payload hash | 安全异常 |
| payment 已关闭/失败/退款 | 不允许转 paid |
| order 已取消/已支付 | 不产生第二 escrow/第二结算 |
| escrow 已存在但内容不一致 | 失败并告警 |
| anon/authenticated 直调结算 RPC | 权限拒绝 |
| webhook service role 缺失/错误 | fail closed |
| 并发相同回调 | 仅一次产生财务副作用 |
| DB 中途异常 | 整个状态链回滚 |
| provider 重试 ACK | 数据已提交后才返回成功 ACK |

测试必须使用 provider sandbox 的真实签名样本，并增加被篡改样本；仅用 SQL 手工调用函数不能证明回调安全。

## 11. 修复优先级

### P0：立即发布阻断

1. 暂停所有第三方支付/充值上线；余额支付可否继续开放需单独业务决策。
2. 立即核对 Beta `proacl`；若当前可被 `PUBLIC`/`anon`/`authenticated` 执行，应先收口执行权限。
3. 建立可信 webhook 验签服务和 service-role-only 结算入口。
4. 修复状态验证顺序、provider/amount/merchant 检查和 replay/idempotency 约束。

### P1：实现后上线门禁

1. provider sandbox E2E；
2. 回调重试、并发和故障注入；
3. 审计事件、指标与告警；
4. secret/certificate rotation 演练；
5. 对历史 `payment_orders`、`escrow_records`、wallet 流水做异常与重复交易号审计。

## 12. 最终判定

当前 `process_payment_success()` 不能作为生产支付事实入口。其数据库行锁和本地幂等机制不足以替代 provider 身份验证、签名验证、金额/商户核对和防重放控制。

**最终状态：P0 CONFIRMED / FIX DESIGN READY / NO DEPLOYMENT / WAITING REVIEW。**

本任务仅输出审计与设计报告；未修改代码、未生成 migration、未部署、未 commit、未 push。
