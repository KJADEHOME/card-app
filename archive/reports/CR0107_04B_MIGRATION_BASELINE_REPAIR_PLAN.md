# CR-0107-04B Migration Tracking Baseline 修复方案

**项目**：`D:\codex\cardrealm\card-app`
**目标项目（Beta）**：`card app` · ref `xybpcsmjjcnkjwfsuder` · PostgreSQL 17.6
**制定时间**：2026-08-05
**性质**：**仅制定方案，不执行**。所有修复动作（插入追踪、rename、db push、commit/push）均列为"授权后步骤"，本任务**未执行任何一项**。
**证据基础**：本地 `supabase/migrations/` 清单（70 文件）+ 本任务即时只读探针（对 `information_schema` / `pg_proc` / `pg_constraint` / `pg_trigger` / `pg_class.relacl` 的 `SELECT`）+ `CR0107_04A_MIGRATION_BASELINE_AUDIT_REPORT.md`（同日基线审计）。

---

## 0. 执行摘要（结论先看这里）

| 项 | 结论 |
|---|---|
| 当前状态 | **禁止 `db push`**（本地 70 version 与远程 5 version 零重叠） |
| 0001–0061（62 文件） | 全部未追踪但对象已存在于 Beta → **用 `supabase migration repair --status applied` 写入追踪基线（不重跑 SQL）** |
| 4 个 timestamp drift | **`git mv` 把本地文件名时间戳改为与远程完全一致**，使本地 == 远程 |
| `payment_refund_authorization_hardening` | 远程有、本地无源 → **从 bonnie/Studio/git 历史恢复源码，按远程版本号 `20260801142033` 提交本地文件** |
| 本地独有 3 个 timestamped | **全部未充分部署（2 个完全未部署、1 个部分部署）→ 不基线化，交由后续 `db push` 正常部署** |
| 最终安全流程 | **baseline（repair + rename + 源码恢复） → `db push --dry-run` 校验 → `db push` 部署（含 03A-1 RLS）** |

> ⚠️ 本方案所有"执行"动作均**待 CEO 授权**；本任务仅产出方案与只读证据。

---

## 1. 证据基础：3 个本地独有 timestamped 的部署态判定（即时只读探针）

为客观判定 20260802074652 / 20260802100000 / 20260802113000 是否已部署，本任务读取其本地 SQL 提取目标对象，再对 Beta 远程做只读存在性探针。结果：

### 1.1 `20260802100000_recognition_product_identity`
| 探测对象 | 远程存在？ |
|---|---|
| products.region / product_code / edition / is_first_edition | **false** |
| sealed_products.region / is_first_edition | **false** |
| card_market.region / packaging_type | **false** |
| idx_card_market_recognition_identity | **false** |

→ **结论：完全未部署。** 其 9 个目标对象在 Beta 均不存在。

### 1.2 `20260802113000_card_collection_quantity_upsert`
| 探测对象 | 远程存在？ |
|---|---|
| user_collections.product_code / packaging_type | **false** |
| portfolio_items.product_code / packaging_type | **false** |
| portfolio_items_identity_key（约束） | **false** |
| fn_sync_collections_to_portfolio | **true** |
| fn_auto_sync_collection_to_portfolio | **true** |
| trg_collection_auto_sync_portfolio | **true** |
| fn_complete_card_entry_with_quantity | **false** |

→ **结论：部分部署（曾被非追踪路径中断/回滚）。** 函数与触发器已落地，但列与唯一约束缺失。该迁移本身已用 `IF NOT EXISTS`/`IF EXISTS`/`CREATE OR REPLACE` 守卫，**再次 push 可安全补全缺失列与约束**，无需改写。

### 1.3 `20260802074652_consignments_read_surface_lockdown`
| 探测对象 | 远程存在？ |
|---|---|
| secondary_market_list 视图 | true（由已追踪的 `20260802040335` 创建，定义一致，见 03A-2） |
| consignments RLS | true |
| consignments 授权（acl） | `authenticated=arwdxtm/postgres`（**全权**），**无**列级受限 SELECT |

→ **结论：未部署。** 该迁移的核心意图（REVOKE 后仅授予 consignments 列级受限 SELECT）未生效——`authenticated` 仍持全权。RLS=on 来自其它迁移，非本迁移。

**综合判定**：本地独有 3 个 timestamped **均不可基线化跳过**，必须交由后续 `db push` 部署（其中 `card_collection_quantity_upsert` 推一次即补全）。

---

## 2. 分析 1：0001–0061 如何安全写入 tracking baseline

**问题**：这 62 个编号迁移（0001–0061，含 `0034_` 四文件）的对象已存在于 Beta，但从未进入 `schema_migrations` 追踪。直接 `db push` 会重跑其 SQL 破坏 Beta。

**安全方法（推荐原生命令，不手写在 SQL 里 INSERT）**：

```bash
# 1) 生成本地全部 62 个 version（文件名去掉 .sql）
VERSIONS=$(ls supabase/migrations/00*.sql | sed 's#.*/##; s#\.sql$##')

# 2) 用 Supabase 原生 repair 命令标记为"已应用"——它只写追踪表，不执行 SQL
supabase migration repair --status applied $VERSIONS
```

- **为什么安全**：`supabase migration repair --status applied` 仅向远程 `supabase_migrations.schema_migrations` 写入"已应用"记录，**绝不执行迁移 SQL**，因此已存在的对象不会被触碰。
- **为什么用 repair 而非手写的 `INSERT`**：repair 走官方路径、带校验、幂等（重复执行安全）；手写 `INSERT` 易漏 `idempotency_key`/`name` 字段且不被 CLI 感知。
- **前置**：本地 `supabase/migrations/` 必须含这 62 个文件（已满足），且 CLI 已 `link` 到 Beta。
- **注意**：`0034_` 四文件每个都是独立 version（全名即 version），`repair` 会把四个全标记为已应用。

> 本任务**未执行** `migration repair`（约束禁止插入追踪）。此为授权后步骤。

---

## 3. 分析 2：4 个 timestamp drift 如何处理

| 逻辑迁移 | 本地 version | 远程 version |
|---|---|---|
| transaction_write_surface_lockdown | 20260801122058 | 20260801122630 |
| product_catalog_write_surface_lockdown | 20260801123516 | 20260801124633 |
| enforce_payment_callback_failed_reason | 20260802024426 | 20260802035915 |
| secondary_market_security_invoker | 20260802040335 | 20260802040518 |

**推荐方法（主）：`git mv` 把本地文件名时间戳改成与远程完全一致**

```bash
git mv supabase/migrations/20260801122058_transaction_write_surface_lockdown.sql \
      supabase/migrations/20260801122630_transaction_write_surface_lockdown.sql
# 其余 3 个同理，目标时间戳 = 远程版本
```

- 改名后本地 version == 远程已追踪 version → `db push` 视为已应用并跳过 → 零冲突。
- 其 SQL 内容与远程已生效意图一致（同名逻辑迁移），改名不改语义，安全。
- `git mv` 保留文件历史。

**备选方法（不想 rename 时）**：不改文件名，改对已生效的**本地 version** 执行 `supabase migration repair --status applied 20260801122058 ...`，使本地文件被识别为已应用而跳过；远程那条无本地文件的版本（`20260801122630` 等）作为无害孤儿保留（或事后 `repair --status reverted` 清理）。

> 本任务**未执行** rename / git mv（约束禁止）。授权后采用主方法。

---

## 4. 分析 3：`payment_refund_authorization_hardening` 如何恢复源码

**现状**：远程 `schema_migrations` 有 `20260801142033_payment_refund_authorization_hardening`（1 条语句，`created_by=bonnie@kjadehome.com`），但其 **SQL 源文件在仓库中不存在**（`grep -rl` 确认 `supabase/migrations/` 无任何匹配）。该加固已在 Beta 生效，却不在版本控制内——`db reset` 或新环境重建会丢失它。

**恢复步骤（授权后）**：
1. **溯源（按优先级）**：
   - 向 `bonnie@kjadehome.com` 索取原始 SQL；
   - Supabase Studio → SQL Editor → History 查找该迁移；
   - `git log --all -S 'payment_refund_authorization_hardening'` 与 `git log --all -- '*payment_refund*'` 查历史提交/删除；
   - 若全失败 → 从 Beta **当前远程 schema 反向推导**（检查 `payment_orders` / 退款相关 RPC / RLS，归纳其"授权加固"内容）。
2. **提交本地文件**：文件名 version **必须 == 远程 `20260801142033`**，即
   `supabase/migrations/20260801142033_payment_refund_authorization_hardening.sql`。
   - 这样本地 version 命中远程已追踪记录 → `db push` 跳过（不重跑），且 `db reset` 可重建。
3. **校验幂等**：核对该 SQL 与 Beta 当前状态一致（用 `pg_proc`/`pg_policy` 比对），确保其为 `CREATE OR REPLACE`/幂等写法，避免任何"重跑风险"。
4. **兜底**：若 SQL 确实无法恢复，创建**等价、幂等**的同名迁移（version 仍 `20260801142033`），并在 PR 说明中标注"重建等价加固，非原始 SQL"，交 CEO 签核。

---

## 5. 分析 4：本地独有 3 个 timestamped 的部署判定

判定方法已在 §1 用只读探针完成。结论：

| migration | version | 部署态 | baseline 处理 | 后续动作 |
|---|---|---|---|---|
| consignments_read_surface_lockdown | 20260802074652 | **未部署**（consignments 仍全权） | **不基线化** | 交 `db push` 部署（收紧 consignments 列级授权） |
| recognition_product_identity | 20260802100000 | **未部署**（9 对象全缺） | **不基线化** | 交 `db push` 部署 |
| card_collection_quantity_upsert | 20260802113000 | **部分部署**（函数/触发器在，列/约束缺） | **不基线化** | 交 `db push` 部署 → 自动补全缺失列/约束（已幂等守卫） |

**关键原则**：这 3 个**绝不能**用 `migration repair --status applied` 标记为已应用——否则 Beta 将永久缺失其对象（或部分缺失，如 `card_collection` 的列）。它们必须走真实的 `db push` 落地。

**推送顺序**：这 3 个 version（20260802…）早于 03A-1 的 `20260804230000`，故 `db push` 会先部署它们、最后部署 03A-1（RLS 恢复），顺序正确、互不冲突。

**推送前附加检查（card_collection 部分态）**：
- 确认 `portfolio_items` 上不存在与 `portfolio_items_identity_key` 命名冲突的其它约束（迁移用 `DROP CONSTRAINT IF EXISTS` 已守卫）；
- `db push --dry-run` 应显示这 3 个 + 03A-1 共 4 个待推送，且无可重跑 0001–0061 的风险。

---

## 6. 最终安全流程：baseline → dry-run → RLS migration deploy

```
[授权后执行，本任务仅描述]

① 恢复 payment_refund 源码
   - 取回 SQL → 提交 20260801142033_payment_refund_authorization_hardening.sql
   - （version 命中远程 → push 时跳过；reset 可重建）

② 对齐 4 个 drift
   - git mv 4 个本地文件 → 时间戳 == 远程版本

③ baseline 0001–0061
   - supabase migration repair --status applied <62 个 version>
   - （仅写追踪，不跑 SQL；Beta 对象零触碰）

④ dry-run 校验
   - supabase db push --dry-run
   - 期望：待推送集合 == {20260802074652, 20260802100000,
                          20260802113000, 20260804230000(03A-1)}
   - 若仍出现 0001–0061 或 drift → 回查 ②③，禁止进入 ⑤

⑤ 部署（RLS + 3 本地独有）
   - supabase db push
   - 部署：consignments 列级授权收紧 + recognition 身份列 + card_collection 补全 + 03A-1 RLS 恢复

⑥ 部署后验证
   - 见 §7 清单
```

**禁止项（全周期）**：不得 `supabase db reset`（会按本地树重建、丢失未追踪加固）；不得对 0001–0061 直接 `db push`（未 baseline 前）；不得手写 `INSERT` 追踪表（用 `migration repair`）。

---

## 7. 部署后验证清单（授权部署后执行）

```sql
-- A) 追踪基线终态
SELECT count(*) FROM supabase_migrations.schema_migrations;  -- 应为 5+62+1(payment_refund 已存在)+... 见说明
-- 注：远程原 5 条 + repair 62 条 + payment_refund 已在原 5 内(20260801142033)
--     + 3 本地独有 + 03A-1 在 push 后新增 → 总数 = 5 + 62 + 3 + 1 = 71

-- B) 3 本地独有部署终态
SELECT EXISTS(SELECT 1 FROM information_schema.columns WHERE table_name='products' AND column_name='region');        -- 应 true
SELECT EXISTS(SELECT 1 FROM information_schema.columns WHERE table_name='user_collections' AND column_name='product_code'); -- 应 true
SELECT EXISTS(SELECT 1 FROM pg_constraint con JOIN pg_class c ON c.oid=con.conrelid
             JOIN pg_namespace n ON n.oid=c.relnamespace
             WHERE n.nspname='public' AND c.relname='portfolio_items' AND con.conname='portfolio_items_identity_key'); -- 应 true

-- C) consignments 授权收紧
SELECT array_to_string(relacl,', ') FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname='public' AND c.relname='consignments';
-- 期望：authenticated 不再持 arwdxtm 全权，转为列级受限（或按设计的最小授权）

-- D) 03A-1 RLS 终态（沿用 CR0107_03A_1 §6）
-- sms_codes 仅 1 条 service_role 策略、三表 rls_on=true、messages/favorites 各 3 条 owner 策略
```

行为核验（PostgREST）：沿用 `CR0107_03A_1_RLS_POLICY_RESTORE_REPORT.md` §6 的 anon 拒绝 / A↔B 互不可见 / 越权写入 403 清单。

---

## 8. 约束遵守声明（本任务）

- ✅ 未修改数据库（仅只读 `SELECT` 探针；未执行任何 DDL/DML）
- ✅ 未插入 `schema_migrations`（未执行 `migration repair` / `INSERT`）
- ✅ 未 rename migration / 未 `git mv`
- ✅ 未 `db push` / 未部署
- ✅ 未 `commit` / 未 `push`
- ✅ 未触碰仓库源文件（除本方案文档 `CR0107_04B_*.md` 外，`supabase/migrations/` 仅读取）
- 验证通道：`supabase db query --linked`（Management API，只读），link 在临时目录完成，仓库 `config.toml` 未改动

---

## 9. 附：探针查询（可复现）

```sql
-- recognition_product_identity 部署态
SELECT 'products.region' AS obj, EXISTS(SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='products' AND column_name='region') AS exists
UNION ALL SELECT 'card_market.packaging_type', EXISTS(SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='card_market' AND column_name='packaging_type')
UNION ALL SELECT 'idx_card_market_recognition_identity', EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='public' AND c.relname='idx_card_market_recognition_identity');
-- (其余 6 个对象同理，见 _q3a.sql)

-- card_collection_quantity_upsert 部署态（见 _q3b.sql）
SELECT 'user_collections.product_code', EXISTS(SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='user_collections' AND column_name='product_code')
UNION ALL SELECT 'portfolio_items_identity_key', EXISTS(SELECT 1 FROM pg_constraint con JOIN pg_class c ON c.oid=con.conrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='public' AND c.relname='portfolio_items' AND con.conname='portfolio_items_identity_key')
UNION ALL SELECT 'trg_collection_auto_sync_portfolio', EXISTS(SELECT 1 FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='public' AND t.tgname='trg_collection_auto_sync_portfolio');
-- (其余 6 项同理)

-- consignments 授权（判定 20260802074652 是否部署）
SELECT array_to_string(relacl, ', ') FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname='public' AND c.relname='consignments';
```

---

**状态：WAITING CEO REVIEW** —— 建议结论：本方案为"授权后修复路线图"。当前仍**禁止 `db push`**；待 CEO 批准 §6 的 ①–⑤ 步骤后，按 baseline → dry-run → deploy 顺序执行，并以 §7 清单验收。
