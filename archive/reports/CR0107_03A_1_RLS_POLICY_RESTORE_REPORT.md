# CR-0107-03A-1 RLS 策略恢复执行报告（Batch 1）

**项目**：`D:\codex\cardrealm\card-app`
**目标项目（Beta）**：`card app` · ref `xybpcsmjjcnkjwfsuder` · PostgreSQL 17.6
**日期**：2026-08-04
**任务性质**：**执行第一批 RLS 修复（生成追踪迁移）**。`WAITING CEO REVIEW`。
**依据**：`CR0107_03A_RLS_EXPOSURE_FIX_PLAN.md`（方案）、`CR0107_02_REMOTE_STATE_VERIFY_REPORT.md`（远程只读核验，同日）。
**状态**：迁移已生成并本地校验，**未部署、未 commit、未 push**。

---

## 0. 约束遵守声明（逐项核对）

| 约束 | 遵守情况 |
|---|---|
| 1. 创建新的 migration 文件 | ✅ `supabase/migrations/20260804230000_rls_owner_scoped_restore_batch1.sql` |
| 2. 不允许直接 SQL 修改线上 | ✅ 未对远程执行任何 DDL/DML（仅引用 CR-0107-02 的只读核验结论） |
| 3. migration 必须幂等（DROP POLICY IF EXISTS） | ✅ 全部 10 处 `DROP POLICY` 均用 `IF EXISTS`；`ENABLE RLS` 幂等 |
| 4. 本地测试 migration | ✅ 见 §4（语法校验 + 幂等结构校验；行为级 apply 受限见 §5） |
| 5. 不部署 | ✅ 未执行 `supabase db push` / `migration up` |
| 6. 不 commit | ✅ 未 `git add` / `commit` |
| 7. 不 push | ✅ 未 `git push` |

---

## 1. 生成的迁移文件

- **文件名**：`supabase/migrations/20260804230000_rls_owner_scoped_restore_batch1.sql`
- **位置**：已落入 `MIGRATION_DEPLOY_ALLOWLIST.md` 唯一部署源（`supabase/migrations/*.sql`），符合 CR-0107-01 约定。
- **时间戳**：`20260804230000`，晚于仓内全部既有迁移（最高 `20260802040335`），保证以最后一步执行。
- **内容骨架**：每表「`DROP POLICY IF EXISTS` 孤儿策略 → `ENABLE ROW LEVEL SECURITY` → `DROP POLICY IF EXISTS` 目标策略 → `CREATE POLICY` 目标策略」。

---

## 2. 修改的策略（逐表：Before → After）

### 2.1 `sms_codes`（P0）
| 项 | Before（远程孤儿，来自 CR-0107-02） | After（本迁移） |
|---|---|---|
| 公开策略 | `System can manage sms_codes`（`polcmd=*`、`roles={public}`、`USING=true`）→ anon/authenticated 可读全部验证码 | **已删除** |
| RLS | （默认） | **ENABLE RLS**（默认拒绝 anon/authenticated） |
| service_role | 旁路（无显式策略） | 新增 `sms_codes_service_role_only`（`FOR ALL TO service_role USING true WITH CHECK true`，显式声明意图） |

> 效果：anon/authenticated 对 `sms_codes` 任一操作均被拒（无匹配策略 = 拒绝）；仅 `service_role` 可访问（绕过 RLS + 显式策略）。**杜绝验证码泄露 / 账户接管**。

### 2.2 `messages`（P1）
| 项 | Before | After |
|---|---|---|
| 孤儿策略 | `msg_all`（`roles={public}`、`USING=true`、`WITH CHECK=true`）→ 私信全暴露 | **已删除** |
| RLS | （默认） | **ENABLE RLS** |
| 恢复策略（与 `supabase-full-setup.sql` 源真相一致） | — | `Messages visible to sender or receiver`（SELECT：`auth.uid()=sender_id OR auth.uid()=receiver_id`）<br>`Users can send messages`（INSERT `WITH CHECK auth.uid()=sender_id`）<br>`Users can update own messages`（UPDATE `USING auth.uid()=sender_id`） |

### 2.3 `favorites`（P1）
| 项 | Before | After |
|---|---|---|
| 孤儿策略 | `fav_all`（`roles={public}`、`USING=true`、`WITH CHECK=true`）→ 可篡改他人收藏 | **已删除** |
| RLS | （默认） | **ENABLE RLS** |
| 恢复策略（与源真相一致） | — | `Favorites are viewable by owner`（SELECT：`auth.uid()=user_id`）<br>`Users can insert own favorites`（INSERT `WITH CHECK auth.uid()=user_id`）<br>`Users can delete own favorites`（DELETE `USING auth.uid()=user_id`） |

> 注：源真相无 DELETE 策略（前端不删消息）→ 本次仅恢复 SELECT/INSERT/UPDATE 三条，与源真相一致；`favorites` 三条全恢复。

---

## 3. 影响分析

| 维度 | 结论 |
|---|---|
| **前端（anon/authenticated）** | **无破坏**。`message.html` 按 `sender_id/receiver_id=currentUser.id` 访问，落在 SELECT/INSERT 门控内；`index.html`/`card-detail.html`/`collection.html` 的 `favorites` 访问均自带 `user_id=currentUser.id`，命中 SELECT/INSERT/DELETE 门控。RLS 收紧后与既有调用完全一致。 |
| **后端 Edge Function（service_role）** | **无影响**。`service_role` 默认 `BYPASSRLS`，写入/读取 `messages`/`favorites`/`sms_codes` 均不受新策略约束。 |
| **匿名读取** | `messages`/`favorites`：anon 的 `auth.uid()` 为 NULL → 所有 USING 表达式为 NULL（非 true）→ 不可见/不可写。**彻底关闭此前 `msg_all`/`fav_all` 的公开泄露**。 |
| **`sms_codes` 前端耦合** | 前端不使用该表（走托管 `auth.verifyOtp`），service_role 策略不影响任何前端路径。 |
| **向后兼容 / 回滚** | 每次 `DROP POLICY IF EXISTS` + 重建，重复执行结果一致。回滚仅需反向（删新策略、恢复孤儿策略）——但恢复孤儿策略会重开缺口，仅紧急回归时使用。 |

---

## 4. 本地测试结果

> 本地环境：**无 Docker、无本地 PostgreSQL 实例**，因此无法做真实「apply 到数据库」的行为测试。改用 libpg_query 解析器做语法 + 结构 + 幂等校验（与 Postgres 17.6 同源解析内核）。

执行：`pgsql-parser`（libpg_query）解析整个迁移文件。

| 检查项 | 结果 |
|---|---|
| 语法解析（Parse） | ✅ **PARSE OK**，无语法错误（Postgres 17 解析内核） |
| `DROP POLICY IF EXISTS` 数量 | 10（sms_codes 2 + messages 4 + favorites 4） |
| `CREATE POLICY` 数量 | 7（sms_codes 1 + messages 3 + favorites 3） |
| `ENABLE ROW LEVEL SECURITY` | 3（每表一次，幂等） |
| 裸 `DROP POLICY`（无 IF EXISTS） | **0**（不安全写法为零） |
| 使用 `auth.uid()` | ✅ true |
| 每条 `CREATE POLICY` 是否都有前置 `DROP POLICY IF EXISTS` | ✅ **NONE missing（幂等）** |

**结论**：迁移在语法与结构上正确、幂等。

---

## 5. 限制与后续（重要，供 CEO 决策）

1. **行为级 apply 未在本地执行**：受限于沙箱无 Docker/Postgres，未做「真实建表 + 应用策略 + 用 JWT 验证拒绝/放行」的端到端测试。该测试将在 **CEO 授权部署后**于 Beta 远程执行（见 §6 验证清单），或在具备 Docker 的本地 Supabase 栈完成。
2. **`sms_codes` 缺表结构源真相（greenfield 风险）**：仓库无任何 `CREATE TABLE sms_codes` 定义，该表是手工远程对象。本迁移在**现有远程（表已存在）**执行安全；但若未来对某全新库做 `db push`，`ALTER TABLE public.sms_codes ...` 会因表不存在报错。建议后续补一个 `CREATE TABLE IF NOT EXISTS public.sms_codes (...)` 追踪迁移（列：`phone`/`code`/`purpose`/`expires_at`/`created_at`，详见方案 §2.1）——本批未纳入以严守「仅策略恢复」范围。
3. **`secondary_market_list` 不在本批**：方案要求其先核实对象类型（TABLE vs VIEW）再决定动作；本批仅处理已明确的三表（P0+P1 私有数据表）。该表按 CR-0107-03A 计划流程单独推进。
4. **迁移失管根因未消除**：本批把三表策略纳入追踪迁移，是治理的第一步；仍需在 CR-0107-02 的「迁移状态对账（G2）」中让 `db push` 最终可安全对齐。

---

## 6. 部署后验证清单（CEO 授权部署后执行，本任务未做）

```sql
-- 策略终态核验（只读）
SELECT c.relname, p.polname, p.polcmd, p.polroles::text AS roles, c.relrowsecurity AS rls_on
FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
LEFT JOIN pg_policy p ON p.polrelid=c.oid
WHERE n.nspname='public' AND c.relname IN ('sms_codes','messages','favorites')
ORDER BY c.relname, p.polname;
-- 期望：messages/favorites 各 3 条 owner 策略、roles 不含 {public}；
--       sms_codes 仅 1 条 service_role 策略；三表 rls_on = true。
```

```text
# 行为核验（PostgREST）
anon key → GET /rest/v1/sms_codes          → 401/denied
anon key → GET /rest/v1/messages          → 空（denied）
user A JWT → GET /rest/v1/messages?receiver_id=eq.<B>  → 仅 A 收发行
user A JWT → POST /rest/v1/messages {sender_id:<B>}    → 403（WITH CHECK）
user A JWT → GET /rest/v1/favorites?user_id=eq.<B>     → 空
user A JWT → POST /rest/v1/favorites {user_id:<B>}     → 403
```

---

## 7. 交付物

- `supabase/migrations/20260804230000_rls_owner_scoped_restore_batch1.sql`（新建，未部署）
- 本报告 `CR0107_03A_1_RLS_POLICY_RESTORE_REPORT.md`

**状态：WAITING CEO REVIEW** —— 待授权后执行 `supabase db push` 并据 §6 验证。
