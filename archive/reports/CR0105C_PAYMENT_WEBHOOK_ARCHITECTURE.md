# CR-0105-C Cardrealm Payment Webhook Security Architecture

- 项目：Cardrealm Payment Webhook Security Architecture
- 日期：2026-07-30（Asia/Shanghai）
- 性质：架构设计，不是实现或 migration
- 前置审计：CR-0105-A / CR-0105-B
- 约束：未修改代码、未生成 migration、未部署、未 commit、未 push

## 1. 架构结论

目标架构必须把“接收公网请求”“验证支付平台事实”“记录回调证据”“改变资金状态”拆成四个明确阶段：

1. 公网 webhook 仅负责接收支付宝/微信原始通知；
2. 服务端使用 provider 官方机制验证签名、解密通知并核对商户/金额/状态；
3. 每次回调写入不可变的 `payment_callbacks` 审计记录；
4. 只有验签通过的回调，才由 service-role-only 内部 RPC 原子完成 `pending -> paid -> escrow`。

浏览器、`anon`、普通 `authenticated` 用户不能直接声明“支付成功”。`process_payment_success()` 不应继续作为公开 PostgREST RPC。

## 2. 当前支付流程图

### 2.1 当前第三方支付路径

```mermaid
flowchart TD
    U[Browser / arbitrary caller]
    CPO[create_payment_order]
    PO[(payment_orders: pending)]
    PPS[process_payment_success SECURITY DEFINER]
    PAID[(payment_orders: paid)]
    R{business_type}
    W[(wallet balance credited)]
    O[(orders: paid)]
    E[(escrow_records: frozen)]

    U -->|client supplied provider / amount| CPO
    CPO --> PO
    U -.->|payment_no + arbitrary trade_no/provider/raw_payload| PPS
    PO --> PPS
    PPS --> PAID
    PAID --> R
    R -->|recharge| W
    R -->|order| O
    O --> E
```

### 2.2 当前信任缺口

```text
外部支付是否真实发生
        │
        ├─ 没有 webhook 服务身份边界
        ├─ 没有支付宝/微信签名验证
        ├─ 没有商户、金额、币种、provider 核对
        └─ 没有 provider trade_no 唯一/防重放
                         ↓
              SECURITY DEFINER 直接写资金状态
```

当前函数具有本地 `payment_no` 行锁和“已 paid 则返回成功”的幂等处理，但这只能避免同一数据库行被重复结算，不能证明回调来自支付平台。

## 3. 目标支付流程

### 3.1 主流程

```mermaid
flowchart TD
    P[Alipay / WeChat]
    H[HTTPS webhook endpoint]
    L[Request envelope guard<br/>method / size / content-type / rate limit]
    V[Provider signature verification<br/>raw bytes + headers + certificate]
    D[Decrypt and normalize provider payload]
    B[Business verification<br/>merchant / app / payment_no / amount / currency / success state]
    C[(payment_callbacks)]
    I[internal payment success RPC<br/>service_role only]
    PO[(payment_orders: paid)]
    O[(orders: paid)]
    E[(escrow_records: frozen)]
    W[(wallet credited for recharge)]
    A[Provider success ACK]
    X[Reject + security audit + alert]

    P --> H --> L --> V
    V -->|invalid| X
    V -->|valid| D --> B
    B -->|invalid| X
    B -->|verified| C
    C --> I
    I --> PO
    PO -->|order| O --> E
    PO -->|recharge| W
    E --> A
    W --> A
    C -->|already processed duplicate| A
```

### 3.2 强制顺序

```text
支付宝/微信 webhook
        ↓
signature verify（使用原始 body 与 provider headers）
        ↓
provider/merchant/payment/amount/currency/status verify
        ↓
payment callback record（不可变、唯一、可审计）
        ↓
internal payment success（service_role-only，单事务）
        ↓
payment paid → order paid → escrow frozen
        ↓
数据库提交成功后返回 provider ACK
```

不得提前 ACK：只有证据记录和业务结算已成功提交，或确认是已完成的幂等重复通知时，才向 provider 返回成功。

## 4. 组件与信任边界

| 组件 | 是否公网 | 持有秘密 | 允许的责任 | 禁止的责任 |
|---|---:|---:|---|---|
| Browser | 是 | 否 | 发起支付、查询本人支付状态 | 声明成功、提交 provider trade_no、调用内部结算 |
| Webhook endpoint | 是 | 是 | 接收原始请求、验签/解密、核对 provider 事实、调用内部 RPC | 直接散写 wallet/order/escrow |
| Provider verification adapter | 否 | 是 | 支付宝 RSA2/证书验签；微信 API v3 验签/AES-GCM 解密 | 信任浏览器同步返回 |
| `payment_callbacks` | 否 | 否 | 保存回调证据、验证/处理状态、幂等键 | 作为客户端可写日志 |
| Internal success RPC | 否 | 否 | 在一笔事务中完成支付与托管状态机 | 接收未验证 raw payload 并自行假设真实 |
| Provider query adapter | 否 | 是 | 对金额、状态或回调存在歧义时主动查询 provider | 用客户端提供的结果替代 provider 查询 |

优先使用受控的 Supabase Edge Function 或独立后端服务作为 webhook endpoint。使用 service role 时必须仅保存在服务器 secret store；更理想的是为 webhook processor 配置最小权限的专用数据库角色，而不是复用全能 service role。

## 5. Provider 验证规范

### 5.1 支付宝

- 从原始 form 参数中移除 `sign`/按官方规则构造待验签内容；
- 使用支付宝官方 SDK 与支付宝公钥/公钥证书进行 RSA2 验签；
- 校验 `app_id`、`seller_id`、`out_trade_no`、`trade_no`、`total_amount`、`trade_status`；
- `out_trade_no` 必须等于本地 `payment_no`；
- 金额必须用 decimal 精确比较，不使用浮点近似；
- 仅接受设计允许的最终成功状态；
- 任何歧义通过支付宝服务端查询接口确认。

支付宝官方说明要求异步通知先验签并核对业务参数：[支付宝异步通知验签](https://aipay.alipay.com/docs/ai-web-app-payment-qianyi/api-list/async-notify-verify.html)。

### 5.2 微信支付 API v3

- 使用原始 HTTP body；
- 使用 `Wechatpay-Timestamp`、`Wechatpay-Nonce`、原始 body 构造验签串；
- 使用 `Wechatpay-Serial` 对应的微信支付公钥或平台证书验证 `Wechatpay-Signature`；
- 使用 APIv3 key 对 resource 执行 AES-GCM 解密；
- 校验 `mchid`、`appid`、`out_trade_no`、`transaction_id`、`trade_state`、金额和币种；
- `out_trade_no` 必须等于本地 `payment_no`，仅接受 `SUCCESS`。

微信官方回调规范要求以 timestamp、nonce、原始 body 和 serial 对应密钥验证通知：[微信支付成功回调](https://pay.wechatpay.cn/doc/v3/merchant/4012791902)、[APIv3 签名验签](https://pay.wechatpay.cn/doc/v3/merchant/4012365342)。

### 5.3 通用规则

- TLS 必须有效；来源 IP 只可作为辅助信号，不能替代签名；
- provider key/certificate 必须支持轮换和 serial 选择；
- 原始 body 大小必须有限制；
- 同步 return URL 只用于用户体验，不改变支付状态；
- 验签失败、商户不一致、金额不一致必须 fail closed。

## 6. `payment_callbacks` 数据库设计

以下是概念模型，不是可执行 SQL。

### 6.1 核心字段

| 字段 | 建议类型 | 必填 | 用途与约束 |
|---|---|---:|---|
| `id` | UUID | 是 | 内部主键 |
| `provider` | TEXT/ENUM | 是 | 仅 `alipay` / `wechat` |
| `provider_event_id` | TEXT | 建议 | provider 稳定事件 ID；若没有则使用交易号组合键 |
| `trade_no` | TEXT | 是 | provider 交易号；与 provider 组成唯一键 |
| `payment_no` | TEXT | 是 | 本地支付单号；FK/逻辑关联 `payment_orders.payment_no` |
| `payment_order_id` | UUID | 是 | 直接 FK 到 `payment_orders.id`，避免仅靠文本关联 |
| `amount` | NUMERIC(12,2) | 是 | 验签/解密后金额，必须等于本地金额 |
| `currency` | TEXT | 是 | 例如 `CNY`；必须与本地支付单一致 |
| `signature` | TEXT | 受控 | 接收到的签名；限制读取并考虑加密/脱敏 |
| `signature_serial` | TEXT | 建议 | 验签所用证书/公钥序列号 |
| `verify_status` | TEXT/ENUM | 是 | `received` / `verified` / `rejected` |
| `verify_error_code` | TEXT | 否 | 稳定的失败代码，不保存秘密 |
| `raw_payload` | JSONB/BYTEA | 是/受控 | 原始通知或受控规范化副本；必须限制大小、访问和保留期 |
| `raw_payload_hash` | TEXT/BYTEA | 是 | 原始 bytes 的 SHA-256，用于重放/篡改检测 |
| `request_timestamp` | TIMESTAMPTZ | 建议 | provider timestamp |
| `nonce` | TEXT | 建议 | provider nonce；用于重放检测 |
| `verified_at` | TIMESTAMPTZ | 否 | 验签与业务核对完成时间 |
| `process_status` | TEXT/ENUM | 是 | `pending` / `processing` / `processed` / `failed` |
| `processed_at` | TIMESTAMPTZ | 否 | 内部结算完成时间 |
| `processing_error_code` | TEXT | 否 | 结算失败的稳定错误代码 |
| `created_at` | TIMESTAMPTZ | 是 | 首次接收时间，默认数据库时间 |

用户要求的字段 `provider`、`trade_no`、`payment_no`、`amount`、`currency`、`signature`、`verify_status`、`raw_payload`、`created_at` 全部保留；附加字段用于真正实现 FK、幂等、防重放与可观测性。

### 6.2 唯一性与完整性

建议约束：

- 唯一 `(provider, trade_no)`；
- provider 有稳定 event ID 时，再唯一 `(provider, provider_event_id)`；
- 唯一 `(provider, raw_payload_hash)` 可作为重复原文辅助约束，具体需考虑 provider 是否会对同一交易发送不同合法事件；
- `payment_order_id` FK 到 `payment_orders.id`；
- `payment_no` 与关联 payment order 必须一致；
- `amount > 0`；
- `currency` 使用受控集合；
- `verified_at` 仅允许在 `verify_status='verified'` 时存在；
- `processed_at` 仅允许在 `process_status='processed'` 时存在。

### 6.3 不可变性与访问

- callback 证据行禁止客户端 INSERT/UPDATE/DELETE；
- 原始证据字段不可更新；处理状态只能由内部结算路径从 `pending` 单向转移；
- RLS 默认拒绝 `anon`/`authenticated`；
- 管理端读取必须走受审计的管理员 RPC，并默认隐藏 signature/raw payload；
- raw payload 可能包含个人数据，应定义加密、脱敏、访问审计和保留/删除期限；
- 生产日志不得输出完整签名、APIv3 key、私钥或完整敏感 payload。

## 7. 内部支付成功事务设计

内部结算入口接收的是“已验证、已记录”的 callback ID，不接收任意 raw payload 来决定真实性。

推荐事务步骤：

1. 锁定 `payment_callbacks` 行；
2. 要求 `verify_status='verified'`；
3. 若 `process_status='processed'`，返回先前结果（幂等成功）；
4. 锁定 `payment_orders` 行；
5. 核对 callback provider/trade/payment/amount/currency 与 payment order 完全一致；
6. 检查 payment order 状态；只允许 `pending -> paid`；
7. order 类型：按固定顺序锁定 `orders`，验证买卖双方、金额与可支付状态；
8. recharge 类型：锁定/创建 wallet，使用唯一业务流水键；
9. order 类型创建并验证唯一 escrow；不得无条件吞掉冲突；
10. 写入财务流水、通知和 callback processed 状态；
11. 一次性提交；任一步失败，全部回滚。

锁顺序必须固定，例如：`payment_callbacks -> payment_orders -> orders -> wallets -> escrow_records`，所有相关 RPC 遵守相同顺序以降低死锁风险。

## 8. RPC 权限设计

### 8.1 权限矩阵

| 接口/能力 | PUBLIC | anon | authenticated | service_role / webhook role |
|---|---:|---:|---:|---:|
| Webhook HTTP endpoint | 网络可访问 | 不以 Supabase anon 身份授权 | 不以用户 JWT 授权 | 内部持有调用资格 |
| `create_payment_order`（加固后） | 否 | 否 | 是，仅创建本人合法 order/recharge 支付单 | 是，按业务需要 |
| 查询本人 payment status | 否 | 否 | 是，仅本人记录、最小字段 | 是 |
| `pay_with_balance` | 否 | 否 | 是，仅订单买家 | 是/按需要 |
| 写 `payment_callbacks` | 否 | 否 | 否 | 是 |
| `internal_finalize_verified_payment(callback_id)` | 否 | 否 | 否 | 是，优先专用 webhook role |
| 旧 `process_payment_success` | 否 | 否 | 否 | 建议停用；过渡期也只能内部调用 |
| 读取 raw callback/signature | 否 | 否 | 否 | 仅受控运维/审计角色 |
| 管理端查看脱敏回调状态 | 否 | 否 | 仅通过 `require_admin` 守卫的专用 RPC | 是 |

### 8.2 数据库权限原则

- 所有资金写 RPC 显式 `REVOKE ... FROM PUBLIC, anon`；
- 内部结算进一步 `REVOKE ... FROM authenticated`；
- 只给精确签名授权，避免遗漏 overload；
- `SECURITY DEFINER` 必须固定安全 `search_path`，所有表/函数使用 schema 全限定名；
- 函数内再次检查数据库/JWT role，形成 ACL + runtime guard 双门禁；
- service role 绝不出现在浏览器、URL 参数、客户端 bundle 或回调 raw payload 中。

## 9. 幂等与重复通知设计

### 9.1 决策表

| 场景 | 处理 |
|---|---|
| 首次合法通知 | 插入 callback，验签通过，执行一次结算，返回成功 ACK |
| 相同 provider event/trade、相同 raw hash，已 processed | 不重复结算，返回同样成功 ACK |
| 相同 provider event/trade、相同 raw hash，前次 processing/failed | 锁定记录；仅允许受控重试恢复，不并发重复执行 |
| 相同 trade_no、不同 payment_no | 拒绝，记录安全告警 |
| 相同 event/trade、不同 raw hash | 拒绝，标记 payload conflict，人工调查 |
| 同一 payment_no、不同 trade_no | 若本地已 paid，拒绝或进入异常核对；绝不第二次结算 |
| 签名无效的重复通知 | 不结算；聚合计数并限流/告警 |
| 合法 provider 重试发生在 DB 提交前 | provider 未收到 ACK，将重试；下次由唯一键和状态恢复 |
| 合法 provider 重试发生在 DB 提交后 | 命中 processed 记录，快速 ACK |

### 9.2 原子领取处理权

结算 worker/RPC 必须原子地把 callback 从 `pending` 转为 `processing`，并检查影响行数。只有成功领取的一方可以执行结算；其他并发调用读取最终状态后返回幂等结果。

若采用超时恢复：

- 必须记录 processing lease/attempt；
- 只有 lease 超时且确认原事务未提交时才能重试；
- 重试仍受 payment/order/escrow/ledger 唯一约束保护。

### 9.3 ACK 规则

- 验签失败或业务核对失败：按 provider 协议返回失败/非成功 ACK，使合法异常可重试，同时对恶意请求限流；
- 验签成功但内部暂时失败：不返回成功 ACK，允许 provider 重试；
- 首次结算成功：返回成功 ACK；
- 已处理的完全一致重复通知：立即返回成功 ACK；
- 冲突重复（不同 hash/payment）：不返回普通幂等成功，必须告警。

## 10. 防重放设计

- 验证 provider 签名；
- 验证 provider timestamp，使用短容忍窗口并处理时钟偏差；
- 保存 nonce、event ID、trade ID 和 raw hash；
- 唯一 `(provider, trade_no)` 与 provider event ID；
- callback conflict 检测；
- payment order 到期与 provider 已成功的异常补偿策略；
- 失败/旧 timestamp/未知 certificate serial 的速率限制与告警；
- provider 公钥/证书和 APIv3 key 的轮换、撤销与审计；
- 对疑似事件主动调用 provider 查询接口二次确认。

仅依赖 IP allowlist、客户端 token、`FOR UPDATE` 或 `status='paid'` 都不足以构成防重放。

## 11. 失败处理与状态模型

### 11.1 Callback 状态

```text
received
   ├─ verification failed ──> rejected
   └─ verification passed ──> verified
                                  ↓
                           pending processing
                                  ↓
                     processing ──┬──> processed
                                  └──> failed/retryable
```

`rejected` 不能转为 `verified`；新的合法通知应产生新的受唯一键约束的处理尝试/审计事件。`processed` 是终态，不允许重新触发财务副作用。

### 11.2 Payment 状态

```text
pending ──verified callback──> paid
pending ──expiry/cancel──────> closed
paid ──refund authority──────> refunded
```

禁止：

- `closed/failed/refunded -> paid`；
- 未验证 callback 触发任何状态转换；
- callback 直接跳过 payment order 写 wallet/escrow；
- 已 paid payment 再绑定新的 provider trade。

## 12. 可观测性与审计

建议指标：

- 每 provider callback 接收量、验签成功率、拒绝原因；
- duplicate、payload conflict、trade/payment mismatch 数量；
- callback 从接收到 processed 的延迟；
- internal settlement 失败/重试次数；
- payment paid 但无 escrow、escrow frozen 但 payment 非 paid 的一致性告警；
- 相同 trade_no 多 payment_no 的 P0 告警；
- certificate serial/key rotation 告警。

审计日志应记录 callback ID、provider、payment_no、trade_no 的受控摘要、状态与错误代码，不记录密钥或完整敏感参数。

## 13. 验收门禁

后续实现必须至少通过：

1. 支付宝 sandbox 合法签名回调；
2. 微信 sandbox 合法签名/解密回调；
3. 签名、raw body、timestamp、nonce、serial 篡改全部拒绝；
4. provider、merchant/app、payment_no、amount、currency、trade state 不一致全部拒绝；
5. anon/authenticated 直调 callback 表或内部结算 RPC 被权限拒绝；
6. 同一通知串行和并发重放仅结算一次；
7. 相同 trade_no 绑定不同 payment 失败并告警；
8. DB 中途失败全事务回滚，provider 重试可恢复；
9. order 支付结果严格为 payment paid + order paid + escrow frozen；
10. recharge 结果严格为 payment paid + 一条唯一 wallet ledger + 一次余额增加；
11. 已取消、关闭、退款订单不能被回调重新置 paid；
12. 数据一致性查询无 paid-without-settlement 或 duplicate trade anomalies。

## 14. 分阶段实施建议

本报告不授权实施，以下仅为后续工作拆分建议：

1. **权限止血**：收口旧成功函数与 payment creation 权限；
2. **证据层**：建立 `payment_callbacks`、唯一性、RLS 和审计读取边界；
3. **Webhook 层**：实现支付宝/微信独立 adapter 与 secret/certificate 管理；
4. **结算层**：实现 service-role-only callback-ID 驱动的内部原子结算；
5. **兼容切换**：第三方支付只从新 webhook 进入，旧函数停止公开使用；
6. **验证**：sandbox、并发、重放、故障注入和 Beta 只读一致性检查；
7. **上线门禁**：安全审核通过后再部署，失败时保持第三方支付关闭。

## 15. 最终状态

该架构将外部 provider 事实验证从数据库资金函数中剥离，并通过不可变 callback 证据、service-role-only 结算、唯一约束和单事务状态机形成可审计的支付闭环。

**状态：ARCHITECTURE READY / IMPLEMENTATION NOT AUTHORIZED / WAITING REVIEW。**

本任务仅生成架构报告；未修改代码、未生成 migration、未部署、未 commit、未 push。
