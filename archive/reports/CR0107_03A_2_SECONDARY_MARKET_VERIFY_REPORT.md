# CR-0107-03A-2 secondary_market_list 远程对象只读核验报告

**项目**：`D:\codex\cardrealm\card-app`
**目标项目（Beta）**：`card app` · ref `xybpcsmjjcnkjwfsuder` · PostgreSQL 17.6
**日期**：2026-08-04
**任务性质**：**只读核验远程对象类型**。`WAITING CEO REVIEW`。
**依据**：`CR0107_03A_RLS_EXPOSURE_FIX_PLAN.md`（§2.4 要求先核实对象类型再决定动作）、本地迁移 `supabase/migrations/20260802040335_secondary_market_security_invoker.sql`。
**约束遵守**：✅ 未修改数据库 ✅ 未生成 migration ✅ 未部署 ✅ 未 commit ✅ 未 push。

---

## 1. 执行方法（不触碰仓库 / 不触碰线上写入）

- 在临时工作目录 `/tmp/sbverify_sm`（**非仓库目录**）执行 `supabase link --project-ref xybpcsmjjcnkjwfsuder`，使仓库 `supabase/config.toml` 不被改动。
- 通过 `supabase db query --linked` 走 Management API **只读 SELECT**（与 CR-0107-02 同源方法），未执行任何 DDL/DML。
- 仓库本地迁移文件仅作 diff 比对（只读读取）。

---

## 2. 核验原始结果（远程，只读）

| 列 | 值 |
|---|---|
| `relname` | `secondary_market_list` |
| **`relkind`** | **`v`（VIEW）** |
| `rls_on` (`relrowsecurity`) | `false`（视图本就无表级 RLS，正常现象） |
| `owner` | `postgres` |
| `reloptions` | **`[security_invoker=true]`** |
| `policies` | **`NULL`**（视图无 RLS 策略，正确） |
| `view_definition` | 见 §4（与本地迁移一致） |
| `grants` | 见 §5 |

---

## 3. 对象类型确认：**VIEW（非 TABLE）**

`relkind = v` → **不是表**。因此 CR-0107-02 远程核验报告中标注的「`RLS OFF`」属于**误报**：视图的 `relrowsecurity` 恒为 false，且不应当挂载表级 RLS 策略；其安全性来自 `security_invoker` 沿用底层 `consignments` 的 RLS（CR-0107-02 已确认 `consignments RLS on`）。

→ 进入「若为 view」核验分支（§4 / §5），**不进入「若为 table」分支**。

---

## 4. VIEW 专项核验

### 4.1 `security_invoker`（关键安全属性）
- 远程 `reloptions = [security_invoker=true]` → **已启用**。
- 含义：对该视图的查询以**调用者身份**执行，并**沿用底层 `consignments` 表的 RLS**。匿名/认证用户只能看到底层 RLS（及视图 `WHERE c.status='active'`）允许的行，不会穿透到非 active / 受限行。

### 4.2 视图定义（view_definition）
远程定义与本地迁移 `20260802040335` 的 `CREATE OR REPLACE VIEW ... AS SELECT ...` 主体**逐字段一致**：

```sql
SELECT c.id AS consignment_id, c.seller_id, NULL::text AS seller_name,
       c.card_name, c.card_name_en, c.card_image, c.series, c.rarity,
       c.card_category, c.condition, c.description, c.asking_price,
       c.quantity, c.shipping_fee, c.platform_fee_pct, c.status, c.tags,
       c.view_count, c.wishlist_count, c.listed_at,
       cm.final_price AS mark_price, cm.mark_price AS latest_mark_price,
       cm.price_source, cm.market_state, cm.activity_score,
       CASE WHEN cm.mark_price>0 AND c.asking_price>0
            THEN round((c.asking_price-cm.mark_price)/cm.mark_price*100,2)
            ELSE NULL END AS price_vs_mark_pct,
       CASE c.is_platform_sale WHEN true THEN 'platform' ELSE 'user' END AS listing_source
FROM consignments c
LEFT JOIN card_market cm
  ON cm.card_name=c.card_name AND cm.series=c.series
 AND cm.rarity=c.rarity AND cm.market=COALESCE(c.card_category,'pokemon')
WHERE c.status='active'
ORDER BY c.is_platform_sale DESC, c.created_at DESC;
```

- `seller_name` 被显式置 `NULL`（红名脱敏，与迁移注释一致）。
- 投影列契约与前端二级市场橱窗（`market.html` / `my-listings.html` 匿名浏览）匹配。

### 4.3 与本地迁移 `20260802040335` 的差异（diff）

| 维度 | 本地迁移（`20260802040335`） | 远程实际 | 是否漂移 |
|---|---|---|---|
| 视图类型 | `security_invoker=true` 视图 | `security_invoker=true` 视图 | ✅ 一致 |
| 视图 SELECT 主体 | 如上 | 如上 | ✅ 逐字段一致 |
| 权限处理 | `REVOKE ALL ... FROM PUBLIC, anon, authenticated, service_role;` 再 `GRANT SELECT ... TO anon, authenticated, service_role;` | 见 §5（anon/authenticated/service_role 仅 SELECT；无 PUBLIC 授权） | ✅ 一致 |
| RLS 策略 | 无（视图不挂策略） | `policies=NULL` | ✅ 一致 |

**结论：本地迁移与远程对象完全对齐，无 drift。** 该迁移已在远程以追踪方式正确落地（视图定义与授权均符合源真相）。

---

## 5. 授权（GRANT）核验 —— anon / authenticated 是否仅 SELECT

远程 `information_schema.role_table_grants` 实际授权：

| grantee | privilege | grantable | 评价 |
|---|---|---|---|
| `postgres`（owner） | INSERT / SELECT / UPDATE / DELETE / TRUNCATE / REFERENCES / TRIGGER | YES | 属主默认全权，预期内 |
| `anon` | **SELECT** | NO | ✅ 仅读 |
| `authenticated` | **SELECT** | NO | ✅ 仅读 |
| `service_role` | **SELECT** | NO | ✅ 仅读 |
| `PUBLIC` | （无条目） | — | ✅ 已 `REVOKE ALL FROM PUBLIC`，无私有权限 |

- **anon / authenticated 仅持有 SELECT**，无任何 INSERT / UPDATE / DELETE / TRUNCATE 授权 → 该只读投影**不可被公开写入/篡改**。
- `service_role` 亦仅 SELECT（与二级市场只读投影定位一致）。
- 无 `PUBLIC` 角色授权 → 不向全体角色敞开。

---

## 6. 结论与建议

- **`secondary_market_list` 远程状态安全、合规，且与本地追踪迁移完全一致。**
- 它是一个 `security_invoker=true` 的只读视图，anon/authenticated/service_role 仅 SELECT，无写路径，无 PUBLIC 暴露；安全性由 `security_invoker` + 底层 `consignments` RLS 双重保障（CR-0107-02 已确认 `consignments RLS on`）。
- **无需任何 remediation / 无需新建 migration。** CR-0107-03A 计划中 `secondary_market_list` 项（§2.4）经本次核实，确定为**误报 / 零改动**，可正式关闭。
- CR-0107-02 远程核验报告的「`secondary_market_list` RLS off（P1）」条目应**降为已关闭（false-positive）**——视图本就无表级 RLS，其保护机制正确就位。

---

## 7. 约束遵守声明

- ✅ 未修改数据库（仅 Management API 只读 SELECT）
- ✅ 未生成 / 执行 migration
- ✅ 未部署
- ✅ 未 commit / 未 push
- ✅ 仓库 `supabase/config.toml` 未被改动（link 在临时工作目录 `/tmp/sbverify_sm`）

## 8. 附：可复现查询（供 CEO 复核）

```sql
WITH obj AS (
  SELECT c.oid, c.relname, c.relkind, c.relrowsecurity, c.relowner, c.reloptions
  FROM pg_class c
  JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = 'public' AND c.relname = 'secondary_market_list'
)
SELECT o.relname, o.relkind, o.relrowsecurity AS rls_on,
       pg_get_userbyid(o.relowner) AS owner, o.reloptions,
       (SELECT pg_get_viewdef(o.oid, true)) AS view_definition,
       (SELECT json_agg(json_build_object('grantee', grantee, 'priv', privilege_type, 'grantable', is_grantable))
          FROM information_schema.role_table_grants g
          WHERE g.table_schema='public' AND g.table_name='secondary_market_list') AS grants,
       (SELECT json_agg(json_build_object('polname', p.polname))
          FROM pg_policy p WHERE p.polrelid = o.oid) AS policies
FROM obj o;
```

**状态：WAITING CEO REVIEW** —— 本项建议结论为「关闭（误报，无需修复）」。
