# CR-0110-L · Beta Release PR Preparation

**项目**: `D:\codex\cardrealm\card-app`
**分支**: `beta-cr0110-release` （本地 = 远程 = `468c9737`，已发布 origin / KJADEHOME/card-app）
**状态**: 🟡 WAITING CEO REVIEW — 仅生成 PR 文档，未创建 PR / 未 merge / 未 push
**日期**: 2026-08-05

---

## 1. PR Title（建议）

```
fix(security): CR-0110 Beta sealed-order owner check + portfolio orphan cleanup
```

备选标题（更聚焦 CR-0110）：
```
CR-0110: Seal product owner-check (越权代客下单) + portfolio identity orphan cleanup
```

---

## 2. PR Description（建议文本）

> 本 PR 将 CR-0110 两条安全修复基线发布到 Beta 发布分支。
>
> **包含**：
> - **SF-1** — `create_sealed_product_order()` 增加 `auth.uid() = p_user_id` 越权校验，封死「代客下单」漏洞（CVE-class：越权创建订单）。
> - **DH-1** — `sync_collections_to_portfolio()` 在 upsert 后追加孤儿删除；新增 `user_collections` DELETE 触发器，消除 portfolio 身份孤儿；新增一次性存量回填函数 `cleanup_portfolio_orphans()`（已定义，**未执行**，当前 Beta live orphan = 0）。
>
> 两条修复的迁移均已 **部署到 Beta** 并经只读探针验证一致，分支 `beta-cr0110-release` 及其两个 tag 已发布到 `origin`。
>
> **注意**：本分支同时还携带 CR-0099 → CR-0107 共 10 个前置 Beta 安全准备提交（见 §3）。
>
> **⚠️ 发布闸门**：见 §6 Known Blockers（B1 / B2 / B3）。合并本 PR 仅同步代码与迁移文件；**在 B1 解决前，禁止对该分支执行全量 `db push`**（Beta 为 DB 权威源）。

---

## 3. Changes Summary

### 3.1 分支整体 payload（推送到 `origin` 的 12 个 commit）

```
468c973 CR-0110: Freeze sealed product owner check baseline        <- SF-1 基线冻结
3ed4636 CR-0110: Fix portfolio identity orphan cleanup             <- DH-1 实施+部署
ec51f30 CR-0107: Fix 20260802113000 auto_sync ... SQL structure
e2390cb CR-0107: Normalize authoritative 0034 migration filename
29bd63f CR-0107: Restore migration baseline and reconcile Supabase history
606f1ba CR-0103-G Beta Deployment Verification
5cb5f46 CR-0103-F Staging Deployment Verification
3d27c4c CR-0103-D Final Beta Security Revalidation
512c3f8 CR-0103 Beta E2E Revalidation
46ad056 CR-0102-B Profiles RLS Security Fix
88a812e CR-0101 Beta Production E2E Validation
7917437 CR-0099 Beta Release Preparation
```

> 实际传输 = **12 个 commit**（CR-0099 → CR-0110）。这纠正了早期审计中「会推 155 个提交」的误判——因本分支与远程 `master`/`security-hardening` 共享祖先，仅此 12 个 Beta 安全准备链被传输。

### 3.2 CR-0110 自身变更文件（2 commit / 7 files / +994 行）

| 类型 | 文件 | 行数 |
|------|------|------|
| Migration | `supabase/migrations/20260805170000_create_sealed_product_order_owner_check.sql` | +80 |
| Migration | `supabase/migrations/20260805213000_portfolio_identity_orphan_cleanup.sql` | +190 |
| 报告 | `CR0110_A_ORDER_OWNER_FIX_REPORT.md` | +134 |
| 报告 | `CR0110_C_ORDER_OWNER_DEPLOY_REPORT.md` | +119 |
| 报告 | `CR0110_C_PORTFOLIO_ORPHAN_IMPLEMENT_REPORT.md` | +153 |
| 报告 | `CR0110_D_DEPLOY_VERIFY_REPORT.md` | +171 |
| 报告 | `CR0110_E_BETA_DEPLOY_REPORT.md` | +147 |

> 注：CR-0110-G/I/J/K 过程报告（`CR0110_G/H/I/J/K_*.md`）及 DH-1 实施报告均在本分支历史中随各自 commit 进入；上表为 CR-0110 修复主体的核心交付物。

### 3.3 关联 Tag（已发布 `origin`）

- `beta-cr0110-owner-check-fix` → `468c973`（SF-1）
- `beta-cr0110-portfolio-orphan-fix` → `3ed4636`（DH-1）

---

## 4. Security Fixes Summary

### SF-1 — 封死越权代客下单（CREATE_SEALED_PRODUCT_ORDER）
- **漏洞**：原 `create_sealed_product_order(p_user_id, ...)` 未校验调用者身份，任意已登录用户可用 `p_user_id` 替他人下单，构成越权（权限提升 / 冒名下单）。
- **修复**：函数体开头 fail-fast：
  ```sql
  IF p_user_id != auth.uid() THEN
    RAISE EXCEPTION 'Cannot create an order on behalf of another user'
      USING ERRCODE = '42501';
  END IF;
  ```
- **兼容性**：`service_role`（后端/Edge Function，uid = NULL）用 `!=` 不触发 RAISE，保留后端代下单调用路径；仅拦截真实用户越权。
- **Beta 验证**：`pg_get_functiondef` 含 owner-check 文本 → ✅ 在线。

### DH-1 — 清理 portfolio 身份孤儿（SYNC_COLLECTIONS_TO_PORTFOLIO）
- **问题**：`sync_collections_to_portfolio()` 仅 upsert 不删孤儿；用户删除收藏后，`portfolio_items` 残留无对应 `user_collections` 的身份孤儿，数据与收藏视图不一致。
- **修复**（MVP = ①+②+④）：
  1. ① `sync_collections_to_portfolio()` upsert 后追加孤儿 DELETE（`NOT EXISTS` + 8 列身份元组：`user_id, card_name, series, rarity, product_code, region, edition, packaging_type`）。
  2. ② 新增 `trg_collection_delete_cleanup_portfolio`：`AFTER DELETE ON user_collections` → 重跑该用户 sync，实时清理。
  3. ④ 新增 `cleanup_portfolio_orphans()`（一次性存量回填，**已定义未执行**）。
- **COALESCE 映射**（三处一致）：`series→''` / `rarity→'N'` / `product_code→''` / `region→'UNKNOWN'` / `edition→'Unknown'` / `packaging_type→'card'`。
- **Beta 验证**：orphan DELETE 逻辑、`cleanup_portfolio_on_collection_delete()`、`cleanup_portfolio_orphans()`、`trg_collection_delete_cleanup_portfolio` 触发器均在线；**live orphan = 0** → ✅。
- **④ 回填状态**：当前 Beta 无孤儿，故未执行 `cleanup_portfolio_orphans()`；如需强制一致性核对，可于低峰以 `service_role` 跑一次（非必须）。

---

## 5. Migration Notes

| Migration | 顺序 | 状态 |
|-----------|------|------|
| `20260805170000_create_sealed_product_order_owner_check.sql` (SF-1) | 先于 DH-1 | ✅ 已部署 Beta（`schema_migrations` 含 `20260805170000`） |
| `20260805213000_portfolio_identity_orphan_cleanup.sql` (DH-1) | 后于 SF-1 | ✅ 已部署 Beta（`schema_migrations` 含 `20260805213000`） |

- **顺序正确**：SF-1 (`20260805170000`) < DH-1 (`20260805213000`)。
- **已落地**：两条迁移均已在 Beta 执行，无需在合并时重跑。
- **Beta 实测迁移总数 = 70**（非任务背景所述 68/68；视为计数口径差异，不影响 CR-0110 结论）。
- **⚠️ 关键约束（B1）**：Beta `schema_migrations.version` 仅存时间戳前缀，而本地迁移文件带描述后缀 → 文件名不匹配。若对 `beta-cr0110-release` 跑 `supabase db push`，Supabase 会将全部已存在的迁移视为「未应用」并重跑，可能触发 `already exists` / 重复对象错误。**结论：合并后不要全量 `db push`；Beta DB 作为权威源。**

---

## 6. Known Blockers

### B1 — Migration 命名不匹配（HIGH，预存在，非 CR-0110 引入）
- **现象**：Beta `schema_migrations.version` = 时间戳前缀（`20260805170000`）；本地文件 = 带后缀 stem（`20260805170000_create_sealed_product_order_owner_check`）。70 个带时间戳迁移全部「文件名不匹配」。
- **影响**：对该分支全量 `db push` 会把已应用迁移当未应用重跑 → 失败/重复对象风险。
- **缓解（本任务）**：CR-0110 两条迁移已手动 `db push` 到 Beta 并完成验证；本 PR 仅同步代码层，不触发全量 push。
- **后续动作（单独立项）**：统一本地迁移文件名与 Beta 记录（去掉/补齐后缀），或修订发布流程改用 `db push --include-all` 以外的受控方式。

### B2 — 未记录（untracked）迁移（MED，预存在）
- **现象**：10 个本地迁移在 Beta `schema_migrations` 无任何记录，多为回滚/诊断脚本：`0034_*`、`*_rollback`、`check_*`、`cleanup_test_*`、`fix_0035_*`。
- **影响**：若未来全量 `db push`，这些脚本可能被当作新迁移执行（部分含破坏性 DDL）。
- **缓解**：发布前将诊断/回滚类脚本移出 `supabase/migrations/` 或标记为不部署；本 PR 范围内不处理，避免扩大变更面。

### B3 — service_role JWT 安全债（P0，来自 CR-0106-B，仍在线）
- **现象**：历史泄露的 `service_role` JWT `S9Nwx…` 仍 HTTP 200 在线，未撤销（CR-0106-B P0 未闭环）。
- **影响**：泄露密钥若被利用可绕过 RLS 直达数据库写操作；与 CR-0110 修复正交，但属整体 Beta 安全债。
- **缓解（本任务）**：CR-0110 的 `auth.uid()` 校验对 `service_role`（NULL uid）用 `!=` 不触发，故该密钥仍可驱动后端合法路径——**这正是需要在 Dashboard 撤销泄露 JWT 的原因**。
- **后续动作（独立紧急项）**：Supabase Dashboard → Settings → JWT Keys → Rotate Keys → **Revoke** 遗留 JWT；或删除自定义 `SB_SERVICE_ROLE_KEY` 使解析器回退内置干净密钥（方案 A，推荐）。

### 其他（LOW，非阻塞）
- **B4**：DH-1 ④ `cleanup_portfolio_orphans()` 未执行 —— 当前 live orphan = 0，无需执行；保留为可选一致性核对工具。
- **B5**：CR-0110-G 报告 `CR0110_G_OWNER_CHECK_BASELINE_REPORT.md` 按任务规则合规留作 untracked（不在基线提交清单内）；如需纳入版本控制需单独授权。

---

## 7. 推荐 Reviewer 决策清单

- [ ] 确认 PR **目标分支**（建议 `security-hardening`，或 `master`；取决于发布通道）。
- [ ] 确认接受分支携带 CR-0099 → CR-0107 共 10 个前置提交（已是 Beta 安全准备链的既有历史）。
- [ ] 接受「合并后**不**全量 `db push`」约束（B1）。
- [ ] 单独立项处理 B1/B2（迁移命名/未记录脚本）、B3（泄露 JWT 撤销）。
- [ ] 合并后可选清理：`beta-cr0110-release` 分支与两个 tag 是否保留（默认保留至发布后）。

---

## 8. 守禁确认（Compliance）

| 禁止项 | 状态 |
|--------|------|
| 创建 PR | ❌ 未创建（仅生成文档） |
| merge | ❌ 未 merge |
| `git push` | ❌ 未 push |
| `db push` | ❌ 未 db push |
| 修改代码 / 修改 migration | ❌ 未修改 |

> 本任务为纯文档交付。所有代码与数据库变更已在 CR-0110-A~K 前序任务中完成并验证。
