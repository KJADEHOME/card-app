# CR-0106-A Cardrealm Beta Release Final Audit

- 任务：TASK-CR-0106-A
- 日期：2026-07-31（Asia/Shanghai）
- 审计方式：本地只读静态审计、只读工具/配置检查、本地非数据库回归
- 最终决策：NO-GO
- 状态：AUDIT COMPLETE / WAITING CEO REVIEW

## 1. 执行摘要

CardRealm 的主要业务代码已经形成 AI 识卡、收藏/Portfolio、Marketplace、订单、支付验证、Escrow、Fulfillment 和 Cancel Order 链路，但当前仓库不能安全地作为 Beta 发布载荷。

发布阻断原因：

1. supabase/migrations 混入 rollback、测试、清理和手工修复 SQL；自动迁移工具可能执行安全回滚、删除测试数据或绕过支付验证。
2. scripts/fetch-tcgdex-prices.js 含硬编码 service_role JWT。该凭据必须立即吊销/轮换。
3. 当前没有 Supabase CLI、linked config、管理 token 或数据库连接 URL，无法证明远程 migration、对象、权限和 RLS 与本地一致。
4. 167 处 SECURITY DEFINER 中，静态扫描发现 61 处正式 migration 定义缺少固定 search_path。
5. payment_orders 仍允许 authenticated 用户更新自己的整行，未限制 status、trade_no、callback_raw 等服务端字段。
6. 前端仍有 wallet、wallet_transactions、market_listings、consignments 的直接写入路径。
7. AI 识卡静态回归失败：当前 Edge Function 缺少测试要求的外部 Gemini fetch 超时中止逻辑。

因此，本报告不能认可 Beta 发布。

## 2. 证据等级

- CONFIRMED LOCAL：直接从当前工作树文件或本轮命令获得。
- NOT VERIFIED REMOTE：没有当前授权管理通道，不能确认已部署事实。
- HISTORICAL ONLY：2026-07-29 的只读审计曾发现标准 supabase_migrations.schema_migrations 不存在且管理通道不可用；该结论可能已过期，不能替代本轮远程核验。

本轮环境检查：

- Supabase CLI：未发现。
- supabase/config.toml：不存在。
- SUPABASE_ACCESS_TOKEN：不存在。
- SUPABASE_DB_URL / DATABASE_URL / POSTGRES_URL：不存在。
- 远程 schema、ACL、RLS、函数定义、migration history：NOT VERIFIED。

## 3. Database Audit

### 3.1 Migration 顺序与目录完整性

CONFIRMED LOCAL：

- 数字前缀 forward SQL：62 个。
- 0034 有四个同号 migration：
  - 0034_fix_batch1.sql
  - 0034_fix_batch2.sql
  - 0034_fix_public_prefix.sql
  - 0034_tiered_market_system.sql
- 编号缺口：0046、0047。
- migrations 目录中有两个 rollback：
  - 0044_financial_fk_safety_rollback.sql
  - 0048_profiles_rls_security_fix_rollback.sql
- migrations 目录中有七个非 migration SQL：
  - check_0035_critical.sql
  - check_0035_status.sql
  - cleanup_test_payment_data.sql
  - fix_0035_field_mismatch.sql
  - test_0038_sh003c_phase1.sql
  - test_0044_financial_fk_safety.sql
  - test_simulate_payment_flow.sql

### 3.2 P0 目录污染

0048_profiles_rls_security_fix_rollback.sql 明确：

- 恢复 profiles 的全表 SELECT；
- 向 authenticated 授予 profiles SELECT/INSERT/UPDATE/DELETE；
- 文件自身警告会恢复修复前的脆弱行为。

该文件位于 migrations 目录且名称会排在 0048 forward migration 后面。若发布工具按文件名执行全部 SQL，安全修复会立即被回滚。

test_simulate_payment_flow.sql：

- 创建 SECURITY DEFINER 测试函数；
- search_path 设置为 public，而不是空；
- 调用旧四参数 process_payment_success；
- 直接 UPDATE orders、wallets、escrow_records；
- 绕过发货和 escrow release 的授权检查；
- 在真实表写测试数据并向卖家余额入账。

cleanup_test_payment_data.sql 会直接 DELETE notifications、wallet_transactions、escrow_records、payment_orders 和 orders。

结论：当前 migrations 目录不能交给自动部署工具。

### 3.3 Rollback 完整性

- 0051–0061 均有独立 rollback 文件：PASS。
- 0001–0050 中大多数 migration 没有对应 supabase/rollbacks 文件：FAIL。
- 0044 和 0048 rollback 放置位置错误：FAIL。
- 0061 rollback 不恢复不安全旧函数，保持 fail closed：PASS。

### 3.4 已部署与未执行 migration

NOT VERIFIED REMOTE。

不能确认：

- 0051–0061 是否已部署；
- 远程 migration hash 是否与本地一致；
- 0061 是否已经删除旧 process_payment_success(text,text,text,jsonb)；
- payment_callbacks、failed_reason 和 process_payment_success(uuid) 是否存在；
- 0048 安全 RLS 当前远程状态。

发布前必须通过授权管理连接读取 migration history、pg_proc、pg_class、pg_policy 和 ACL，并对本地文件计算 hash 对账。

### 3.5 Orphan table / function

NOT VERIFIED REMOTE。

本地 SQL 只能显示“被定义或引用”，无法证明远程对象是否 orphan。必须从远程 pg_depend、pg_proc、pg_class、触发器、策略和客户端调用清单做对象依赖审计。

本地明确的危险测试对象是 public.test_simulate_payment_flow()；脚本正常结束会 DROP，但中途失败可能残留。远程是否残留：NOT VERIFIED。

## 4. Supabase Security Audit

### 4.1 全量 SECURITY DEFINER

正式编号 migration 中静态扫描：

- SECURITY DEFINER 出现：167。
- 缺少固定 search_path：61。

集中分布在 0009–0032，包括充值审核、AI 限流、市场定价、交易、Portfolio、管理员和直播交易函数。

这 61 个定义不能仅靠“后续可能覆盖”判定安全；必须在最终远程 catalog 中逐个检查实际生效 overload、prosecdef、proconfig 和 proacl。

结论：FAIL / P1，远程风险程度 NOT VERIFIED。

### 4.2 重点函数

| 对象 | 本地最终设计 | 审计结论 |
|---|---|---|
| payment_callbacks | FORCE RLS；客户端无表权限；service_role 仅 SELECT/INSERT/UPDATE；证据字段不可变 | LOCAL PASS，REMOTE NOT VERIFIED |
| process_payment_success(uuid) | callback-ID only；service_role-only；runtime role guard；verified 检查；空 search_path | LOCAL PASS，REMOTE NOT VERIFIED |
| 旧 process_payment_success(text,text,text,jsonb) | 0061 撤权并删除 | LOCAL PASS，REMOTE NOT VERIFIED / P0 blocker |
| pay_with_balance(uuid) | authenticated；buyer guard；行锁；原子支付/escrow | LOCAL PASS，REMOTE NOT VERIFIED |
| create_marketplace_order(uuid,text) | authenticated；buyer 从 auth.uid 获取；幂等键和 consignment 锁 | LOCAL PASS，REMOTE NOT VERIFIED |
| cancel_order(uuid) | authenticated；actor/state guard；订单和 escrow 锁 | LOCAL PASS，REMOTE NOT VERIFIED |
| seller_ship_order | authenticated；seller guard；订单锁 | LOCAL PASS，REMOTE NOT VERIFIED |
| escrow_release_to_seller | authenticated；buyer guard；order/escrow 锁；只接受 frozen | LOCAL PASS，REMOTE NOT VERIFIED |
| escrow_refund_to_buyer | authenticated/service_role；参与者或 service role guard | LOCAL PASS，REMOTE NOT VERIFIED |
| escrow_auto_confirm | service_role-only；runtime guard；SKIP LOCKED | LOCAL PASS，REMOTE NOT VERIFIED |

### 4.3 Service-role 凭据

CONFIRMED P0：

scripts/fetch-tcgdex-prices.js 包含硬编码 JWT，解码元数据 role=service_role，项目 ref=xybpcsmjjcnkjwfsuder。

报告不记录令牌值。

必须：

1. 立即在 Supabase 轮换/吊销受影响 service-role secret。
2. 检查 Git 历史、发布包、构建产物、日志和人员副本。
3. 删除仓库明文，改为受控 server-side secret。
4. 在轮换完成前假设该项目 service-role 权限已泄露。

home.html 和 points.html 中发现的是 role=anon 的公开 key，不等同于 service-role 泄露。

## 5. RLS Audit

### 5.1 核心表结论

| 表 | 本地静态结论 | 远程结论 |
|---|---|---|
| profiles | 0048 forward 为 own-row；但同目录 rollback 随后恢复全表 SELECT | FAIL / P0 |
| user_collections | RLS own-user policy；Portfolio trigger 为内部函数 | LOCAL PASS |
| portfolio_items | RLS own-user FOR ALL | LOCAL PASS |
| user_portfolio | own-user SELECT，写入依赖内部同步 | LOCAL PASS |
| consignments | active public read；seller own management | PARTIAL，直接客户端写仍存在 |
| market_listings | 多个旧前端直接 INSERT/UPDATE | PARTIAL / model split risk |
| orders | 0045 删除客户端 INSERT/UPDATE，交易写走 RPC | LOCAL PASS |
| payment_orders | authenticated 用户可 UPDATE 自己的记录，未做列级限制 | FAIL / P1 |
| escrow_records | 参与者只读，写由函数完成 | LOCAL PASS |
| payment_callbacks | FORCE RLS，客户端无权，service_role 受控写 | LOCAL PASS |

所有远程结论均为 NOT VERIFIED。

### 5.2 payment_orders 风险

0036 的 “Users can update own payment orders” 使用 auth.uid()=user_id 作为 USING/WITH CHECK，但没有限制可更新列。authenticated 用户理论上可直接修改自己的 status、provider、trade_no、callback_raw 等字段。

0061 会拒绝已被提前改成 paid 的 payment，因而未验证 callback 不能通过新函数完成结算；但该策略仍允许破坏支付审计状态和制造拒绝服务，必须在发布前收口为只读或专用 RPC。

### 5.3 Admin 与 service_role

本地后期 admin RPC 多数使用 require_admin 并撤销 PUBLIC/anon，但历史函数和 overload 较多。由于没有远程 pg_proc/proacl 快照，不能证明旧 overload 已撤权或删除。

service_role 绕过 RLS 属于 Supabase 设计能力，但只能存在于可信服务端。当前仓库硬编码 service-role JWT 使这一假设失效。

## 6. Frontend Audit

扫描所有 HTML/JS/TS。

### 6.1 重点页面

- marketplace.html：创建订单使用 create_marketplace_order RPC，PASS。
- order.html：创建订单、余额支付、取消、发货、确认收货均使用 RPC，PASS。
- my-orders.html：支付、取消、确认收货使用 RPC，PASS。
- order-confirm.html：旧交易提交已停用并跳回 marketplace.html，PASS。

### 6.2 仍存在的直接写入

- collection.html：直接 INSERT/UPDATE market_listings。
- publish.html：直接 INSERT market_listings。
- sell.html：直接 INSERT consignments。
- wallet.html：直接 INSERT wallets。
- wallet.html：直接 INSERT wallet_transactions 作为充值申请。
- admin-orders.html：RPC 后由前端直接 INSERT notifications。

风险：

- wallet_transactions 是财务流水，不应由浏览器写入。
- wallet 初始化和充值申请应由受控 RPC 完成。
- marketplace 同时存在 market_listings 和 consignments 两套客户端写模型，容易绕过库存、定价、状态和审计规则。
- admin 通知由浏览器直接写入，审计和幂等性不足。

结论：FAIL / P1。即使当前 RLS 可能阻止部分请求，前端仍保留绕过 RPC 的业务路径，且远程 RLS 未验证。

## 7. Payment Flow Audit

目标链：

payment callback
→ verification
→ process_payment_success(callback_id)
→ payment/order paid
→ frozen escrow

### 7.1 本地设计验证

CR-0105-E Node 加密测试：PASS。

覆盖：

- 支付宝 RSA2；
- 微信 API v3 RSA-SHA256 和 AES-GCM；
- 时间窗和 body 篡改；
- verified/rejected 记录；
- callback 幂等和冲突。

0061 静态设计：

- 旧四参数入口撤权并删除；
- service_role-only + runtime guard；
- callback 必须 verified；
- callback/payment/order/amount/provider/currency 一致性；
- callback、payment、order、escrow 行锁；
- processed callback 幂等；
- payment 已 paid 时阻止第二 callback；
- 已有 escrow 时拒绝，不使用 ON CONFLICT DO NOTHING；
- 成功后 callback 标为 processed；
- payment success 只创建 frozen escrow，不释放卖家资金。

LOCAL PASS。

### 7.2 不能确认的关键事实

- 0059–0061 是否已部署：NOT VERIFIED。
- 旧四参数 process_payment_success 是否仍可调用：NOT VERIFIED / P0 blocker。
- payment_callbacks 远程 RLS/ACL：NOT VERIFIED。
- verification Edge Function 是否已部署并配置 sandbox key：NOT VERIFIED。
- verification 成功后由哪个可信组件调用 0061：尚未集成。
- 官方支付宝/微信 sandbox E2E：NOT VERIFIED。
- 并发 callback/payment/escrow 数据库事务测试：NOT RUN。

因此，支付链路代码完成不等于 Beta 支付链路可发布。

## 8. Local Regression Results

| 测试 | 结果 |
|---|---|
| CR-0105-E payment webhook crypto/idempotency | PASS |
| Authentication security | PASS |
| Trading flow static validation | PASS |
| 0044 financial FK static checks | PASS 12/12 |
| XSS batch 4 | PASS 98/98 |
| AI recognition validation | FAIL |

AI 失败断言：supabase/functions/ai-scan/index.ts 不包含 controller.abort()。当前 Gemini fetch 没有测试要求的 AbortController 超时中止路径。

该失败与此前真实 JPEG 成功证据并不矛盾：一个证明特定样本曾成功，另一个证明当前超时防护静态契约已退化或测试与实现不一致。发布前必须明确修复实现或经审核更新契约，并重新运行测试。

## 9. P0 / P1 / P2

### P0 — 发布阻断

1. migrations 目录含 0048 security rollback，会恢复 profiles 全表读取和 authenticated CRUD。
2. migrations 目录含 test_simulate_payment_flow 和 cleanup SQL，可能绕过支付/escrow授权或删除真实数据。
3. scripts/fetch-tcgdex-prices.js 硬编码 service_role JWT；必须立即轮换。
4. 无当前远程管理证据，不能确认 0051–0061 已部署或旧高危 process_payment_success 已撤除。
5. 远程 migration、ACL、RLS、orphan 对象和本地 hash 一致性全部 NOT VERIFIED。

### P1 — 发布前必须修复

1. 61 个 SECURITY DEFINER 定义缺少固定 search_path；必须以远程最终对象为准逐项收口。
2. payment_orders authenticated UPDATE 策略允许修改服务端支付字段。
3. wallet.html 直接写 wallets 和 wallet_transactions。
4. collection/publish/sell 页面直接写 marketplace 表，存在双模型和绕过 RPC 风险。
5. AI recognition validation 失败，Gemini 请求无受验证的 timeout abort。
6. 0001–0050 大量 migration 缺少 rollback；至少必须为 Beta 实际发布集合提供可审计恢复方案。
7. CR-0105-E verification 与 0061 settlement 尚未形成经验证的可信调用编排。
8. 支付、escrow、fulfillment、cancel 的远程事务和并发测试未执行。

### P2 — 可延期但需登记

1. 0034 重复编号和 0046/0047 缺号需规范化；不能在未知远程历史上直接重命名。
2. 管理通知仍由浏览器直接写入，应迁移至 admin RPC。
3. 应用应统一 market_listings 与 consignments 的产品模型。
4. 为 webhook 使用比 service_role 更小权限的专用数据库角色。
5. 建立自动检查：migration 目录 allowlist、禁止 rollback/test/cleanup、SECURITY DEFINER search_path、PUBLIC EXECUTE、secret scan。
6. 建立远程 orphan object 和 migration drift 的发布门禁。

## 10. 发布前必须完成

1. 立即轮换泄露的 service-role secret，并完成影响调查。
2. 将 rollback/test/check/cleanup/fix SQL 移出 migrations 发布目录；生成明确的部署 allowlist。
3. 通过授权 Supabase 管理通道导出：
   - migration history/version/hash；
   - pg_proc 函数定义、overload、prosecdef、proconfig、ACL；
   - pg_class/RLS、pg_policy、表 ACL；
   - trigger、constraint、index、pg_depend；
   - 0051–0061 对象存在性。
4. 对账本地与远程，明确每个未执行 migration；不得猜测。
5. 确认旧 process_payment_success(text,text,text,jsonb) 不存在且无 PUBLIC/anon/authenticated execute。
6. 收口 payment_orders 更新权限和浏览器财务直写。
7. 修复/裁决 AI timeout 回归并重跑。
8. 在授权 Beta/Staging 运行 0051–0061 的隔离事务测试、并发/重复 callback/payment/escrow 测试。
9. 使用支付宝和微信官方 sandbox 完成 callback → verification → 0061 → paid → frozen escrow E2E。
10. 所有 P0/P1 关闭后重新执行本审计。

## 11. 可延期项

仅 P2 项可以在 CEO/安全负责人明确接受风险并登记 owner、截止日期后延期。任何 P0 或 P1 未关闭均不得 GO。

## 12. 最终决策

NO-GO

理由：存在 confirmed P0 仓库发布风险和 service-role secret 泄露，同时远程数据库、RLS、ACL、migration 及支付闭环均无法证明与本地一致。

代码功能完成度不能替代部署与安全证据。

NOT DEPLOYED BY THIS TASK / NO CODE CHANGED / NO MIGRATION GENERATED / NO COMMIT / NO PUSH

WAITING CEO REVIEW