# CR-0107-02 远程 Supabase 状态核验报告

**项目**：`D:\codex\cardrealm\card-app`
**目标项目（Beta）**：`card app` · ref `xybpcsmjjcnkjwfsuder` · PostgreSQL 17.6 · Northeast Asia (Seoul)
**核验时间**：2026-08-04
**性质**：**只读审计**。仅执行 `SELECT` 类查询，未修改任何数据库对象、未执行 migration、未部署、未提交、未推送。
**核验方法**：在临时目录（`/tmp/sbverify`，非仓库）执行 `supabase link --project-ref xybpcsmjjcnkjwfsuder`，随后用 `supabase db query --linked`（走 Management API SQL 通道，只读）逐项查询远程 catalog。**全程未触碰仓库文件、未触碰线上对象。**

---

## 0. 执行摘要（最重要的结论先看这里）

| # | 发现 | 严重度 | 状态 |
|---|------|--------|------|
| A | **Beta 远程迁移追踪表仅 5 条记录**，0051–0061 **完全不在追踪表内**（对象却存在 → 由非追踪路径建表） | **P0** | 阻断项确认 |
| B | **Timestamped 迁移严重漂移**：本地 7 个 ↔ 远程 5 个，4 个同名异时间戳（内容漂移）、1 个远程独有、3 个本地独有未部署 | **P0** | 阻断项确认 |
| C | **`sms_codes` 对任意角色（含 anon）全开**（ALL `{public}` `USING=true`）→ 短信验证码可被匿名读取 | **P0** | **新发现** |
| D | **`messages` (`msg_all`) 对任意角色全开** → 私信完全暴露 | **P1** | **新发现** |
| E | **`favorites` (`fav_all`) 对任意角色全开** → 可篡改他人收藏 | **P1** | **新发现** |
| F | **`secondary_market_list` RLS 关闭**（任意角色可读写） | **P1** | 确认 |
| G | **128 个 SECURITY DEFINER 函数，其中 54 个未固化 `search_path`** | **P1** | 确认（审计估计 61，实测 54） |
| H | **`simulate_market_fluctuation` 被 `anon`/`authenticated` 授予 EXECUTE 且缺 search_path**（暴露的 dev 函数） | **P1** | 新发现 |
| I | **旧 `process_payment_success(text,text,text,jsonb)` 不存在**；仅 `uuid` 版存在且 ACL 仅 `service_role` | 已关闭 | 风险解除 |
| J | **`public.test_simulate_payment_flow()` 函数不存在**（残留仅为其 `.sql` 脚本，已在 CR-0107-01 隔离至 `supabase/tests/`） | 已关闭 | 风险解除 |

> ⚠️ **B/C/D/E 是本次远程核验才暴露的问题**——本地 `CR-0106-A` 审计看的是迁移 SQL 文本，无法发现"已部署策略的实际 `USING` 表达式"。这些属于**部署态安全缺口**，比原 P0-2（"状态未验证"）本身更严重。

---

## 1. Migration 状态：0051–0061 + Timestamped

### 1.1 追踪表实况
远程 `supabase_migrations.schema_migrations` **仅有 5 条记录**，且全部为 timestamped 锁定类迁移：

| 远程 version | name | stmts |
|---|---|---|
| 20260801122630 | transaction_write_surface_lockdown | 1 |
| 20260801124633 | product_catalog_write_surface_lockdown | 1 |
| 20260801142033 | payment_refund_authorization_hardening | 1 |
| 20260802035915 | enforce_payment_callback_failed_reason | 1 |
| 20260802040518 | secondary_market_security_invoker | 1 |

### 1.2 0051–0061 是否部署 / hash 一致？
- **是否在追踪表**：❌ **否**。本地 `supabase/migrations/` 有 0001–0061 共 69 个文件，但远程追踪表一条都没有。
- **对象是否实际存在**：✅ **是**。`payment_callbacks` / `payment_orders` / `wallets` / `wallet_transactions` / `escrow_records` / `escrow_transactions` / `consignments` / `profiles` / `orders` 等表在 `public` 中均存在（CR-0106-B-5 的诊断也曾命中 `payment_callbacks` FK 23503）。
- **结论**：0051–0061 的 schema 是通过**非追踪路径**（单体 `supabase-setup.sql` / `scripts/sql_parts/` / `release/` 全量建库脚本）落到远程的，**从未进入迁移追踪系统**。
- **hash 一致性**：追踪表**不含 `hash` 列**（列为 `version/statements/name/created_by/idempotency_key/rollback`），因此无法用 hash 比对。唯一能做的一致性核对是比对 `statements` 数组内容与本地文件——但 0051–0061 连追踪记录都没有，无从比对。**一致性不可验证。**

### 1.3 Timestamped 迁移漂移（本地 ↔ 远程）

| 逻辑迁移 | 本地 version | 远程 version | 判定 |
|---|---|---|---|
| transaction_write_surface_lockdown | 20260801122058 | 20260801122630 | 同名异时间戳 → **内容漂移** |
| product_catalog_write_surface_lockdown | 20260801123516 | 20260801124633 | 同名异时间戳 → **内容漂移** |
| enforce_payment_callback_failed_reason | 20260802024426 | 20260802035915 | 同名异时间戳 → **内容漂移** |
| secondary_market_security_invoker | 20260802040335 | 20260802040518 | 同名异时间戳 → **内容漂移** |
| payment_refund_authorization_hardening | —（本地无） | 20260801142033 | **远程独有**，本地缺失 |
| consignments_read_surface_lockdown | 20260802074652 | —（未部署） | **本地独有**，Beta 未部署 |
| recognition_product_identity | 20260802100000 | —（未部署） | **本地独有**，Beta 未部署 |
| card_collection_quantity_upsert | 20260802113000 | —（未部署） | **本地独有**，Beta 未部署 |

**后果**：若现在从本地执行 `supabase db push`，Supabase 以 version 时间戳为键——本地 7 个 timestamped 与远程 5 个时间戳全部不同，会被当作**全新未应用迁移**再次执行 → 对象已存在导致报错或（更危险的）重复/冲突变更。即：**当前本地迁移集与远程状态完全不可对齐，直接 push 会破坏 Beta。**

> 另注：项目列表显示存在一个**第二项目 `cardrealm-sandbox`（ref `jipgzavuxvnaisgxcvts`，2026-08-01 创建）**。上述漂移很可能是因为部分 timestamped 迁移曾在 sandbox 与 Beta 之间交叉部署。本任务仅核验 Beta（`xybpcsmjjcnkjwfsuder`）。

---

## 2. 数据库 Catalog 核验（pg_proc / pg_policy / pg_class / pg_depend）

### 2.1 SECURITY DEFINER 与 search_path
- **总数**：`public` 模式下 **128** 个 `SECURITY DEFINER` 函数。
- **未固化 `search_path`**：**54** 个（`proconfig` 为 NULL 或不含 `search_path`）。
- 完整无 `search_path` 函数清单（节选关键项，全部 54 个见下方）：
  `admin_bulk_list_cards`, `admin_revoke_merchant`, `admin_verify_merchant`, `approve_recharge`, `cache_scan_result`, `cancel_consignment`, `check_ai_cost_budget`, `check_ai_rate_limit`, `check_and_auto_lock_prices`, `check_scan_limit`, `check_trade_frequency`, `complete_card_entry`, `compute_card_market_price`, `create_consignment_from_collection`, `create_live_session`, `daily_signin`, `deduct_scan_points`, `dev_get_dashboard_stats`, `dev_get_project_detail`, `end_live_session`, `evaluate_user_risk`, `get_cached_scan_result`, `get_card_price_trend`, `get_dashboard_trade_stats`, `get_listable_collections`, `get_locked_cards`, `get_market_dashboard`, `get_market_heat_index`, `get_market_overview`, `get_market_volatility_ranking`, `get_price_change_events`, `get_trending_cards`, `get_user_risk_status`, `lock_card_price`, `log_trade_frequency`, `purchase_consignment`, `purchase_consignment_safe`, `record_ai_cost`, `refresh_all_mark_prices`, `refresh_all_portfolios`, `reject_recharge`, `seed_card_market`, `seed_card_prices_from_history`, `seed_market_trade_data`, `simulate_market_fluctuation`, `start_live_session`, `sync_card_to_live`, `sync_market_to_portfolio`, `sync_user_collections_prices`, `take_asset_snapshot`, `take_daily_price_snapshot`, `unlock_card_price`, `upsert_card_market`, `verify_price_truth_rule`。
- **影响**：这些函数在提权（DEFINER）下执行时，若内部引用非 schema 限定对象，攻击者可借 `*_exec`/`search_path` 注入实现权限提升。CR-0106-A 估计 61 处，实测 **54** 处（数量级一致，P1-1 确认）。

### 2.2 暴露的 dev 函数（ACL 风险）
- **`simulate_market_fluctuation(text, numeric, numeric)`**：`SECURITY DEFINER`，ACL = `{=X, postgres=X, anon=X, authenticated=X, service_role=X}`（即 **PUBLIC / anon / authenticated 均被授予 EXECUTE**），且**无 search_path**。
  → 任何已登录/匿名用户可执行一个会改动市场价格的 DEFINER 函数，且存在 search_path 注入面。**建议立即 `revoke execute on function simulate_market_fluctuation(text,numeric,numeric) from anon, authenticated, public;` 并补 search_path。**

### 2.3 ACL 汇总（关键函数）
- `process_payment_success(uuid)`：`SECURITY DEFINER`，ACL `{postgres=X, service_role=X}` → 仅 service_role 可执行，正确。

---

## 3. 旧函数 `process_payment_success(text,text,text,jsonb)`

- **是否存在**：❌ **不存在**。远程仅有 `process_payment_success(uuid)` 新签名。
- **PUBLIC / anon / authenticated 是否有执行权限**：不适用（函数不存在）；新签名 ACL 仅 `service_role`，**三者均无 EXECUTE**。
- **结论**：CR-0106-A 担心的"旧四参函数可被 PUBLIC 调用"风险**已闭环**。

---

## 4. RLS 远程实际状态

### 4.1 RLS 开关
| 表 | RLS | FORCE | 备注 |
|---|---|---|---|
| profiles | ✅ on | off | 有 `select_own`/`update_own`（authenticated，按 `auth.uid()`） |
| payment_callbacks | ✅ on | **on（强制）** | **无任何 policy** → 完全依赖 service_role 旁路 |
| payment_orders | ✅ on | off | 仅 `select_own`；写入由 service_role 完成（设计如此） |
| wallets | ✅ on | off | `Users own wallet`(`*`, `using=auth.uid()=user_id`) ✅ 正确门控 |
| wallet_transactions | ✅ on | off | 有 select/insert own 策略 |
| escrow_records | ✅ on | off | `escrow_select_parties`（`using=buyer/seller`） |
| escrow_transactions | ✅ on | off | **无 policy** → 依赖 service_role |
| orders | ✅ on | off | `Buyers and sellers view orders` |
| market_listings | ✅ on | off | 正常读写策略 |
| consignments | ✅ on | off | 正常 |
| merchandise_orders | ✅ on | off | 写策略正确门控到 service_role |
| secondary_market_list | ❌ **off** | off | **任意角色可读写** ⚠️ |

### 4.2 过度宽泛的 `{public}` ALL 策略（**本次最重要发现**）
以下策略 `polroles={public}` 且 `USING`/`WITH CHECK` 为 `true`（或缺失），意味着 **anon + authenticated 均可对任意行做全部操作**：

| 表 | 策略 | cmd | using_expr | with_check | 风险 |
|---|---|---|---|---|---|
| **sms_codes** | System can manage sms_codes | * | **true** | NULL | **P0**：短信验证码（登录/换绑凭证）可被匿名读取/篡改 → 账户接管 |
| **messages** | msg_all | * | **true** | **true** | **P1**：私信完全暴露，可读取/伪造/删除他人消息 |
| **favorites** | fav_all | * | **true** | **true** | **P1**：可读取/篡改任意用户收藏 |
| feedback | Admins can manage all feedback | * | `EXISTS(SELECT 1 FROM profiles WHERE id=auth.uid() AND username='admin')` | — | 门控到 admin，安全 |
| admins | admins_service_all | * | `CURRENT_USER='supabase_admin' OR CURRENT_USER~'service_role%'` | 同上 | 门控到 service_role，安全 ✅ |
| merchandise_orders | merch_orders_write_service | * | service_role 门控 | — | 安全 ✅ |
| sealed_product_orders | sealed_orders_write_service | * | service_role 门控 | — | 安全 ✅ |
| wallets | Users own wallet | * | `auth.uid()=user_id` | — | 安全 ✅ |

> **对比说明**：`wallets`/`admins`/`*_service` 类策略虽也标 `{public}`，但其 `USING` 显式限定 `service_role` 或 `auth.uid()`，实际安全；而 **`sms_codes`/`messages`/`favorites` 的 `USING=true` 是真实缺口**，并非"标签误导"。这类策略应为 `using=(CURRENT_USER='service_role'...)`（如 `merch_orders_write_service`）却写成了 `true`。

### 4.3 `payment_callbacks` / `escrow_transactions` 无 policy 说明
两表 RLS 开启但无 policy → 任何非 service_role 角色均被拒绝（默认 deny）。这是**服务端内部表**的合理设计（写入/读取均走 service_role 的 Edge Function）。风险点在于：若存在任何期望 authenticated 直接访问这两表的客户端代码，将被静默拒绝。建议在 Beta Gate 前确认无此类客户端依赖。

---

## 5. Orphan 对象 / 测试残留

- **`public.test_simulate_payment_flow()`**：❌ **不存在**（非函数）。其残留仅为一个 `.sql` 脚本 `supabase/tests/test_simulate_payment_flow.sql`（会向真实表 INSERT 并给卖家入账），已在 **CR-0107-01 中被隔离至 `supabase/tests/`**（非部署目录）。函数层面 orphan 风险**已解除**。
- **`pg_depend` 扫描**：未做 exhaustive 挖掘（依赖图庞大）；已通过 `pg_proc` 名称扫描确认无其它 `test_*` 前缀函数残留。其余 orphan 由 §2.2 暴露的 `simulate_market_fluctuation` 代表（属"暴露 dev 函数"而非孤儿）。
- 其它 dev/seed 类函数（`seed_card_market`、`seed_market_trade_data`、`dev_*` 等）虽为 SECURITY DEFINER 且部分无 search_path，但其 ACL 多为默认（仅 owner/service_role）——未授予 PUBLIC，风险低于 §2.2，但仍建议在 P1-1 一并固化 search_path。

---

## 6. 对 Beta Release Gate 的影响

原 CR-0107 路线图定义的 Gate（G1–G10）中，**G2（远程迁移状态已核对/对齐）与 G4（RLS 策略复核）本次核验直接判为未达标**，且新增了本地审计未覆盖的暴露面：

- **G2（迁移对齐）**：❌ 0051–0061 未追踪、timestamped 漂移、不可 `db push`。**必须先做"迁移状态对账"（见下）才能 GO。**
- **G4（RLS 复核）**：❌ `sms_codes`/`messages`/`favorites` 过度公开 + `secondary_market_list` RLS 关闭。**属于 P0/P1 级阻断，必须先修。**
- **G 新增项**：`simulate_market_fluctuation` 公开 EXECUTE + 54 处 DEFINER 无 search_path（P1-1）。

### 6.1 建议的闭环动作（均需另行授权，本任务未执行）
1. **P0 紧急**：`revoke execute on sms_codes` 相关策略改为 service_role 门控；复核 `messages`/`favorites` 策略（改为 `auth.uid()` 门控或降级为只读）。
2. **P0 迁移对账**：在 Beta 用 `supabase db pull` 或手工比对，将远程实际 schema 与本地 69 个迁移对齐；为 0051–0061 补全追踪记录（或重建追踪基线），消除 timestamped 漂移，使 `db push` 可安全执行。
3. **P1**：`secondary_market_list` 开启 RLS 并加策略；固化 54 处 DEFINER 的 `search_path`；收回 `simulate_market_fluctuation` 的 PUBLIC/anon/authenticated EXECUTE。

---

## 7. 约束遵守声明

- ✅ 未修改数据库（仅 `SELECT`）
- ✅ 未生成 / 执行 migration
- ✅ 未部署
- ✅ 未 commit / 未 push
- ✅ 未触碰仓库文件（link 与查询均在 `/tmp/sbverify` 临时目录完成）
- 验证通道：`supabase db query --linked`（Management API，只读）

---

## 8. 附：核验所用查询（可复现）

```sql
-- 迁移追踪
SELECT version, name, array_length(statements,1) AS stmts
FROM supabase_migrations.schema_migrations ORDER BY version;

-- SECURITY DEFINER 统计与缺口
SELECT count(*) FILTER (WHERE prosecdef) AS total_definer,
       count(*) FILTER (WHERE prosecdef AND (proconfig IS NULL OR proconfig::text NOT LIKE '%search_path%')) AS no_search_path
FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public';

-- 旧函数存在性与 ACL
SELECT oid::regprocedure, prosecdef, proacl
FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
WHERE n.nspname='public' AND proname='process_payment_success';

-- RLS 开关
SELECT c.relname, c.relrowsecurity, c.relforcerowsecurity
FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname='public' AND c.relname IN (...);

-- 策略 USING/WITH CHECK
SELECT c.relname, p.polname, p.polcmd,
       pg_get_expr(p.polqual,p.polrelid), pg_get_expr(p.polwithcheck,p.polrelid)
FROM pg_policy p JOIN pg_class c ON c.oid=p.polrelid
JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='public';
```
