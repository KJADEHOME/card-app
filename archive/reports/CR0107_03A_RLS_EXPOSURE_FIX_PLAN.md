# CR0107_03A RLS 暴露修复方案（计划）

**项目**：`D:\codex\cardrealm\card-app`
**目标项目（Beta）**：`card app` · ref `xybpcsmjjcnkjwfsuder` · PostgreSQL 17.6
**任务性质**：**仅制定修复方案，不执行**。`WAITING CEO REVIEW`。
**依据**：`CR0107_02_REMOTE_STATE_VERIFY_REPORT.md`（远程只读核验，2026-08-04）
**约束遵守**：✅ 不修改数据库 ✅ 不生成 migration ✅ 不部署 ✅ 不 commit ✅ 不 push

---

## 0. 摘要（先看清结论）

| 表 | 严重度 | 远程真实缺口 | 推荐修复方向 | 是否影响前端 | 需 migration |
|---|--------|--------------|--------------|--------------|--------------|
| **sms_codes** | **P0** | 孤儿策略 `System can manage sms_codes`（`{public}` ALL `USING=true`）→ anon 可读短信验证码 | 删除公开策略 + 仅 service_role 门控；补表结构源真相 | **否**（前端用托管 `auth.verifyOtp`，不经此表） | **是**（且需先补表定义） |
| **messages** | P1 | 孤儿策略 `msg_all`（`{public}` ALL `USING=true`/`WITH CHECK=true`）→ 私信全暴露 | 删除 `msg_all`，恢复源真相的收发双方门控策略；`ENABLE RLS` | **否**（前端按 `sender_id`/`receiver_id` 访问，与门控一致） | 是（恢复策略） |
| **favorites** | P1 | 孤儿策略 `fav_all`（`{public}` ALL `USING=true`/`WITH CHECK=true`）→ 可篡改他人收藏 | 删除 `fav_all`，恢复源真相的 `user_id` 门控策略；`ENABLE RLS` | **否**（前端 `user_id=currentUser.id`，与门控一致） | 是（恢复策略） |
| **secondary_market_list** | P1 | 远程 `RLS OFF`；本地源真相为 `security_invoker` 视图，状态待核实 | **先核实对象类型**（TABLE 陈旧 vs VIEW 已存在），再对账至安全视图 | **否**（公开读投影，设计本就允许匿名 SELECT） | 视核实结果定 |

> ⚠️ **贯穿性发现（比单表更严重）**：`messages` / `favorites` / `sms_codes` 的远程策略**不在任何被追踪迁移中**（仓库 `supabase/migrations/` 无对应定义）。这意味着它们是由**非追踪路径（手工 SQL / 全量脚本）**落到远程的孤儿对象，覆盖了 `supabase-full-setup.sql` 里本已正确的源真相策略。这与 CR-0107-02 发现的"迁移失管"是同一根因。**修复必须同时把这些对象纳入追踪迁移，否则 `db push` 永远无法安全对齐。**

---

## 1. 关键前提与源真相溯源

在制定逐表策略前，必须理解"远程现状"与"仓库源真相"的偏差来源：

### 1.1 `sms_codes` —— 仓库无任何建表定义
- 全仓 `*.sql` 与 `js/` 中**不存在** `CREATE TABLE ... sms_codes`，也不存在前端对 `sms_codes` 的 `.from()` 访问。
- 前端登录验证码走 **Supabase Auth 托管的 `db.auth.verifyOtp({ type:'sms' })`**（`login.html:74`），**不经过自定义 `sms_codes` 表**。
- 结论：`sms_codes` 是**纯手工远程对象，无任何源真相**。修复需**新建追踪迁移**同时补全表结构声明 + RLS（见 §2.1）。

### 1.2 `messages` / `favorites` —— 源真相策略已被孤儿策略覆盖
- 仓库 `supabase-full-setup.sql` **已定义正确的 owner-scoped 策略**：
  - `messages`（lines 224–231）：SELECT `auth.uid()=sender_id OR auth.uid()=receiver_id`；INSERT `WITH CHECK auth.uid()=sender_id`；UPDATE `USING auth.uid()=sender_id`。
  - `favorites`（lines 242–249）：SELECT/INSERT/DELETE 全部 `auth.uid()=user_id`。
- 远程实际生效的是**不同名的孤儿策略** `msg_all` / `fav_all`（`USING=true`），二者策略名、表达式均与源真相不符 → 源真相策略在远程**不存在或被覆盖**。
- 前端访问方式（`message.html`、`index.html`、`card-detail.html`、`collection.html`）均直接传 `sender_id/receiver_id = currentUser.id` 或 `user_id = currentUser.id`，**与 owner-scoped 门控完全一致**，因此恢复源真相策略**不会破坏前端**。

### 1.3 `secondary_market_list` —— 视图 vs 表状态待核实
- 仓库源真相：`supabase/migrations/20260802040335_secondary_market_security_invoker.sql` 将其定义为 **`security_invoker = true` 的只读视图**，仅 `GRANT SELECT` 给 `anon/authenticated/service_role`，无任何 RLS 策略（视图靠 `security_invoker` 沿用底层 `consignments` 的 RLS）。
- 远程核验报告（CR-0107-02 §4.1）标注其 `RLS OFF`。对**视图**而言 `relrowsecurity` 本就为 false，且公开 SELECT 是设计预期（二级市场橱窗需匿名可读）→ 可能**并非真实风险**。
- 但也不排除远程仍是**未被该视图迁移覆盖的旧 TABLE**（来自非追踪全量脚本），此时才是真缺口。
- 结论：**修复前必须先核实对象类型**（见 §2.4），不可盲目套用表级 RLS。

---

## 2. 逐表修复方案

> 下面每个 "推荐策略" 给出**建议 SQL 内容**，仅用于评审，**本任务不生成迁移文件、不执行**。

### 2.1 `sms_codes`（P0）

**当前状态**
- 远程存在策略 `System can manage sms_codes`：`polcmd=*`、`polroles={public}`、`USING=true`、`WITH CHECK=NULL`。
- 含义：anon / authenticated / service_role 均可 **SELECT / UPDATE / DELETE** 全部验证码行（INSERT 因无 WITH CHECK 被拒，但读/改/删全开）。
- 仓库无表结构定义 → 无源真相、无追踪。

**风险**
- 攻击者无需登录即可 `SELECT` 出任意用户的短信验证码（登录/换绑手机凭证）→ **账户接管**。
- OTP 重放 / 绕过短信验证。

**推荐策略**
1. `ALTER TABLE public.sms_codes ENABLE ROW LEVEL SECURITY;`
2. `DROP POLICY IF EXISTS "System can manage sms_codes" ON public.sms_codes;`
3. 仅允许 service_role 旁路（与 `merch_orders_write_service` 一致）：
   ```sql
   CREATE POLICY "sms_codes_service_only" ON public.sms_codes FOR ALL
     TO service_role
     USING (true) WITH CHECK (true);
   ```
   > 注意：service_role 默认绕过 RLS，此策略主要为显式声明与可读性；核心是把 `{public}` 的 `USING=true` 删掉，使 anon/authenticated 默认 deny（无匹配策略 = 拒绝）。
4. **补全源真相**：新建追踪迁移声明表结构（至少含 `phone` / `code` / `purpose` / `expires_at` / `created_at`），使该对象可追溯、可 `db push` 对齐。

**是否需要 migration**：**是**——
- 一个 migration 负责「`ENABLE RLS` + 删孤儿策略 + 建 service_role 策略」（幂等：`DROP POLICY IF EXISTS`）。
- 另一个（或同一）migration 负责「`CREATE TABLE IF NOT EXISTS public.sms_codes (...)`」，把缺失的源真相补回仓库。

**是否影响前端**：**否**。前端不使用 `sms_codes` 表（走托管 `auth.verifyOtp`）。service_role 旁路不影响后端 Edge Function 写入/校验。

**验证方案**
- 修复后执行只读核验：`SELECT polname, polroles, pg_get_expr(polqual, polrelid) FROM pg_policy JOIN pg_class ... WHERE relname='sms_codes'` → 应只剩 `sms_codes_service_only` 且 `polroles` 仅含 `service_role`。
- 用匿名 anon key 经 PostgREST 发起 `GET /rest/v1/sms_codes` → 应返回 **401 / 空结果（denied）**。
- 用 service_role 经 Edge Function 写入并读取 → 正常。

---

### 2.2 `messages`（P1）

**当前状态**
- 远程存在孤儿策略 `msg_all`：`polcmd=*`、`polroles={public}`、`USING=true`、`WITH CHECK=true` → 任意角色对任意私信行可 SELECT/INSERT/UPDATE/DELETE。
- 源真相策略（`supabase-full-setup.sql` 224–231）在远程未生效。
- `messages` 表定义于 `supabase-full-setup.sql:42`，含 `sender_id` / `receiver_id` / `content` / `is_read`。

**风险**
- 匿名/任意用户可读取他人私信内容（隐私泄露）。
- 可伪造消息（`INSERT`）、篡改/删除他人对话（钓鱼、诈骗）。

**推荐策略**（恢复并锁定源真相）
```sql
ALTER TABLE public.messages ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "msg_all" ON public.messages;
DROP POLICY IF EXISTS "Messages visible to sender or receiver" ON public.messages;
DROP POLICY IF EXISTS "Users can send messages" ON public.messages;
DROP POLICY IF EXISTS "Users can update own messages" ON public.messages;

CREATE POLICY "Messages visible to sender or receiver" ON public.messages FOR SELECT
  USING (auth.uid() = sender_id OR auth.uid() = receiver_id);
CREATE POLICY "Users can send messages" ON public.messages FOR INSERT
  WITH CHECK (auth.uid() = sender_id);
CREATE POLICY "Users can update own messages" ON public.messages FOR UPDATE
  USING (auth.uid() = sender_id);
-- 注：源真相无 DELETE 策略 → 默认 deny，前端不删消息，符合预期。
```

**是否需要 migration**：**是**——新建追踪迁移，幂等 `DROP POLICY IF EXISTS` + 重建上述三条 owner-scoped 策略 + `ENABLE RLS`。该迁移把"远程孤儿策略"正式替换为"仓库源真相"，使二者对齐。

**是否影响前端**：**否**。前端 `message.html` 的 `.from('messages')` 调用均以当前用户身份传 `sender_id`（insert）或按收发双方过滤（select），完全落在 owner-scoped 门控内。service_role 后端不受影响（绕过 RLS）。

**验证方案**
- 只读核验策略表：`messages` 应只剩 3 条 owner-scoped 策略，`polroles` 为默认（仅 `{}` 即 authenticated 触发），无 `{public}` 条目。
- 用用户 A 的 JWT 经 PostgREST `GET /rest/v1/messages?receiver_id=eq.<B>` → 仅返回 A 作为收发方的行，B 的行不可见。
- 用用户 A 的 JWT `POST /rest/v1/messages` 且 `sender_id != A` → 应被 **403（WITH CHECK 拒绝）**。
- 用 anon key 访问 → 全拒。

---

### 2.3 `favorites`（P1）

**当前状态**
- 远程存在孤儿策略 `fav_all`：`polcmd=*`、`polroles={public}`、`USING=true`、`WITH CHECK=true` → 任意角色可读取/增删任意用户收藏。
- 源真相策略（`supabase-full-setup.sql` 242–249）在远程未生效。
- 表定义：`user_id` / `card_id`（FK→`market_listings.id`）/ `UNIQUE(user_id, card_id)`。

**风险**
- 可读取他人收藏列表（偏好画像泄露）。
- 可篡改/删除他人收藏（破坏数据完整性、可用于定向欺诈）。

**推荐策略**（恢复并锁定源真相）
```sql
ALTER TABLE public.favorites ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "fav_all" ON public.favorites;
DROP POLICY IF EXISTS "Favorites are viewable by owner" ON public.favorites;
DROP POLICY IF EXISTS "Users can insert own favorites" ON public.favorites;
DROP POLICY IF EXISTS "Users can delete own favorites" ON public.favorites;

CREATE POLICY "Favorites are viewable by owner" ON public.favorites FOR SELECT
  USING (auth.uid() = user_id);
CREATE POLICY "Users can insert own favorites" ON public.favorites FOR INSERT
  WITH CHECK (auth.uid() = user_id);
CREATE POLICY "Users can delete own favorites" ON public.favorites FOR DELETE
  USING (auth.uid() = user_id);
```

**是否需要 migration**：**是**——新建追踪迁移，幂等重建上述三条策略 + `ENABLE RLS`。

**是否影响前端**：**否**。前端访问点全部自带 `user_id=currentUser.id`：
- `index.html:1585` `.select('card_id').eq('user_id', currentUser.id)` → 命中 SELECT 门控。
- `index.html:1571` / `card-detail.html:403` `.insert({ user_id: currentUser.id, card_id })` → 命中 INSERT `WITH CHECK`。
- `index.html:1568` / `card-detail.html:400` `.delete().eq('user_id', currentUser.id)` → 命中 DELETE `USING`。

**验证方案**
- 策略表核验：`favorites` 仅剩 3 条 owner-scoped 策略，无 `{public}`。
- 用户 A 的 JWT `GET /rest/v1/favorites?user_id=eq.<B>` → 空（B 的行被拒）。
- 用户 A 的 JWT `POST /rest/v1/favorites` 且 `user_id=B` → 403。
- anon 访问 → 全拒。

---

### 2.4 `secondary_market_list`（P1）

**当前状态（待核实）**
- 远程核验报告标注 `RLS OFF`。
- 仓库源真相：其为 `security_invoker=true` 的**只读视图**（迁移 `20260802040335`），仅 `GRANT SELECT` 给 `anon/authenticated/service_role`，**无 RLS 策略**（视图安全来自 `security_invoker` 沿用底层 `consignments` RLS）。

**风险（条件性）**
- 若远程仍是**旧 TABLE**（未被视图迁移覆盖）：任意角色可读写投影数据 → 真实暴露。
- 若远程已是**视图**：`security_invoker` 使其沿用 `consignments` RLS，公开 SELECT 是设计预期（橱窗），**非风险**；报告的 "RLS off" 对视图属误报。
- 不论哪种，都需确认没有向 `anon/authenticated` 授予 `INSERT/UPDATE/DELETE`（只读投影不应可写）。

**推荐策略**（先核实，后对账）
1. **核实对象类型**（只读，不修改）：
   ```sql
   SELECT c.relname, c.relkind, c.relrowsecurity,
          (SELECT array_agg(p.polname) FROM pg_policy p WHERE p.polrelid=c.oid) AS policies
   FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
   WHERE n.nspname='public' AND c.relname='secondary_market_list';
   ```
   - `relkind='v'` → 已是视图；检查 `security_invoker` 与 GRANT，确认无写权限即可，**无需加 RLS**。
   - `relkind='r'` → 仍是表；按下一步处理。
2. 若为表（陈旧）：删除该表并应用仓库视图迁移（或手动执行 `20260802040335` 的 DDL），使对象变为 `security_invoker` 视图。视图本身不要加 RLS 策略（靠底层）；仅保留 `GRANT SELECT` 给 `anon/authenticated/service_role`。
3. 若为视图：核实 `GRANT` 不含 `INSERT/UPDATE/DELETE` 给 `anon/authenticated`；若有则 `REVOKE`。

**是否需要 migration**：**视核实结果**——
- 若为表：需要一个追踪迁移完成「DROP TABLE + CREATE VIEW（security_invoker）」，把远程对齐到仓库源真相。
- 若为视图且 GRANT 干净：无需 migration，仅做一次只读确认即可关闭此项。

**是否影响前端**：**否**。二级市场橱窗本就公开可读（`market.html` / `my-listings.html` 等匿名浏览），恢复/确认视图不改动只读投影的列与权限。

**验证方案**
- 确认 `relkind='v'` 且 `security_invoker` 生效（PG17 可查 `pg_views` / 视图定义含 `WITH (security_invoker = true)`）。
- 用 anon key `GET /rest/v1/secondary_market_list?limit=1` → 返回数据（预期公开可读）。
- 用 anon key `POST/PUT/DELETE /rest/v1/secondary_market_list` → 应 **401/403（无写权限）**。
- 确认底层 `consignments` RLS 开启（CR-0107-02 已确认 `consignments RLS on`），视图经 `security_invoker` 不泄露非 active 行。

---

## 3. 执行顺序与回滚（计划，供 CEO 授权后参考）

建议顺序（与严重度、依赖一致）：
1. **P0 `sms_codes`** 先行（账户接管风险最高）。
2. **P1 `messages` → `favorites`**（同源真相恢复，可同批次）。
3. **P1 `secondary_market_list`** 核实后再决定（可能零改动）。

每步回滚预案：每个修复迁移均用 `DROP POLICY IF EXISTS` + 重建，回滚即反向执行「删新策略、恢复原孤儿策略」；但**恢复原孤儿策略会重新打开缺口**，故回滚仅在紧急回归时使用，且应在维护窗内快速重做正确版。

---

## 4. 与 CR-0107-02 迁移治理的衔接（重要）

本次四处暴露的**共同根因**是"远程对象未经追踪迁移管理"：
- `sms_codes` 完全无源真相；
- `msg_all` / `fav_all` 孤儿策略覆盖了 `supabase-full-setup.sql` 的源真相；
- `secondary_market_list` 视图迁移（`20260802040335`）未在远程以追踪方式落地。

因此，**本方案每个修复都应以"新建追踪迁移"为载体**，而不只是临时的 `supabase db query` 手工 SQL。这样：
- 修复被纳入 `supabase/migrations/`（符合 `MIGRATION_DEPLOY_ALLOWLIST.md` 唯一部署源约定）；
- 与 CR-0107-02 的"迁移状态对账（G2）"协同，逐步让 `db push` 可安全执行；
- 杜绝"修一次、漂移一次"的循环。

> 注：本任务**不生成**上述任何迁移文件，仅提供方案与建议 SQL 内容。

---

## 5. 约束遵守声明

- ✅ 未修改数据库（仅读取 CR-0107-02 报告与仓库源文件）
- ✅ 未生成 / 执行 migration
- ✅ 未部署
- ✅ 未 commit / 未 push
- ✅ 未触碰线上对象

---

## 附：可复现的只读核验查询（供 CEO 授权后执行阶段使用，本任务未执行）

```sql
-- sms_codes 策略现状
SELECT c.relname, p.polname, p.polcmd,
       pg_get_expr(p.polqual,p.polrelid) AS using_expr,
       pg_get_expr(p.polwithcheck,p.polrelid) AS with_check,
       (SELECT array_agg(r) FROM unnest(p.polroles) AS r) AS roles
FROM pg_policy p JOIN pg_class c ON c.oid=p.polrelid
JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname='public' AND c.relname IN ('sms_codes','messages','favorites','secondary_market_list');

-- secondary_market_list 对象类型
SELECT c.relname, c.relkind, c.relrowsecurity
FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname='public' AND c.relname='secondary_market_list';

-- RLS 开关复核
SELECT c.relname, c.relrowsecurity
FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname='public' AND c.relname IN ('sms_codes','messages','favorites');
```
