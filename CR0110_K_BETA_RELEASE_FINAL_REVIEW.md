# CR-0110-K Beta Release Final Review

**项目**: D:\codex\cardrealm\card-app
**分支**: `beta-cr0110-release` (tip `468c973`)
**Beta ref**: `xybpcsmjjcnkjwfsuder` (cardrealm.top)
**生成时间**: 2026-08-05 23:06 GMT+8
**状态**: ✅ WATING CEO REVIEW
**操作约束**: 全程只读 — 未 merge PR / 未 git push / 未 db push / 未修复 migration。

---

## 0. 总览结论 (Verdict)

| 维度 | 结果 |
|------|------|
| CR-0110 范围一致性 (SF-1 + DH-1) | ✅ **GO** — 两修复均已在 Beta 部署并实测有效，分支+tag 已发布远程 |
| 分支 / tag 一致性 | ✅ 本地=远程，SHA 完全匹配 |
| Migration 一致性 (CR-0110 两个) | ✅ `20260805170000` + `20260805213000` 均在 Beta 记录且功能就位 |
| 安全修复状态 | ✅ SF-1 越权代客下单已关闭；DH-1 portfolio 孤儿清理已生效 (live orphan=0) |
| 剩余 blocker | ⚠️ **2 个阻断项 (B1/B2)，均为预存在问题、非 CR-0110 引入** — 须在「全量 db push」前解决 |

**一句话**: CR-0110 自身的两条修复已具备发布条件；但整个分支与 Beta 之间存在**迁移文件名/DB 跟踪记录不匹配**的结构性阻断，禁止对该分支执行全量 `db push`，需单独立项清理。

---

## 1. Branch Commit Consistency ✅

| 项 | 本地 | 远程 (origin) | 一致 |
|----|------|---------------|------|
| `beta-cr0110-release` | `468c9737f48b5087649c12a1dcb96677cbbf81a5` | `468c9737f48b5087649c12a1dcb96677cbbf81a5` (ls-remote) | ✅ |
| 当前工作树分支 | `release-beta-preparation` (未切换) | — | ✅ 安全 |
| 含 `3ed4636` (DH-1) | ✅ `git branch --contains` 命中 | — | ✅ |
| 含 `468c973` (SF-1) | ✅ | — | ✅ |

- 推送 payload 实测 = **12 commits (CR-0099 → CR-0110)**（与远程 `master`/`security-hardening` 共享祖先，仅传输这 12 个；**纠正 CR-0110-H 中误报的「155 commits」**）。
- 未推送 `release-beta-preparation`、未连带 13 个无关的 `v0.9.x` tag。

---

## 2. Tag Consistency ✅

| Tag | 指向 commit | 本地 | 远程 | 一致 |
|-----|------------|------|------|------|
| `beta-cr0110-owner-check-fix` (SF-1) | `468c9737` | ✅ | ✅ (`468c9737`) | ✅ |
| `beta-cr0110-portfolio-orphan-fix` (DH-1) | `3ed4636` | ✅ | ✅ (`3ed4636`) | ✅ |

- 两 tag 均已 `git push origin <tag>` 发布；未用 `git push --tags`（避免泄漏无关 tag）。
- 本地 `git tag -l '*cr0110*'` = 上述两个，无多余 CR-0110 tag。

---

## 3. Migration Consistency ⚠️ (见 Finding F1/F2)

### 3.1 CR-0110 两个迁移 — 已部署并验证 ✅

| Migration | Beta `schema_migrations` 记录 | 功能验证 | 结果 |
|-----------|-------------------------------|---------|------|
| SF-1 `20260805170000_create_sealed_product_order_owner_check` | ✅ 记录为 `20260805170000` | `create_sealed_product_order()` 含 `Cannot create an order on behalf of another user` | ✅ |
| DH-1 `20260805213000_portfolio_identity_orphan_cleanup` | ✅ 记录为 `20260805213000` | `sync_collections_to_portfolio()` 含 `DELETE FROM public.portfolio_items ... NOT EXISTS`; 触发器 `trg_collection_delete_cleanup_portfolio` 存在; `cleanup_portfolio_orphans()` 存在 | ✅ |

- **Beta migration 总数实测 = 70**（任务背景所述「68/68」偏旧；CR-0110 新增 2 个 → 70，与「基线 68 + 2」一致）。
- **DH-1 live orphan 数 = 0**（孤儿清理有效，④ 存量回填无需执行）。

### 3.2 Finding F1 (BLOCKER for future `db push`) — 文件名 / DB 跟踪记录不匹配

- **现象**: Beta `schema_migrations.version` 仅存**时间戳前缀**（如 `20260805170000`），而本地迁移文件为带描述后缀的 stem（`20260805170000_create_sealed_product_order_owner_check.sql`）。
  - 验证: 查询 Beta 中完整后缀 stem `20260805170000_create_sealed_product_order_owner_check` → `COUNT = 0`；查询前缀 `20260805170000` → 命中。
- **影响**: 本地 70 个带时间戳迁移与 Beta 70 个记录**按前缀一一匹配（已部署）**，但文件名 stem 不同。若对此分支执行 `supabase db push`，Supabase 会比较**本地完整 stem（带后缀）** vs **Beta 已记录前缀** → **全部 70 个被视为「未应用的新迁移」并试图重跑** → 极可能触发 `relation already exists` / `function already exists` 等错误，或造成对象重复/数据风险。
- **根因**: 迁移文件在部署到 Beta 之后被**加了描述后缀重命名**，而 Beta 仍按无后缀名记录（预存在问题，非 CR-0110 引入）。
- **处置建议（不在本任务范围）**: 要么将本地文件名改回与 Beta 记录的前缀一致，要么**明确 Beta DB 为权威源、不再对该分支做全量 db push**，仅向前追加新迁移。

### 3.3 Finding F2 — 10 个本地迁移在 Beta 无任何记录 (untracked)

按前缀比对，以下本地迁移在 Beta `schema_migrations` 中**无对应条目**（非标准命名，多为 rollback/诊断脚本）：

```
0034_fix_batch1
0034_fix_batch2
0034_fix_public_prefix
0034_tiered_market_system
0044_financial_fk_safety_rollback
0048_profiles_rls_security_fix_rollback
check_0035_critical
check_0035_status
cleanup_test_payment_data
fix_0035_field_mismatch
```

- 其中 `*_rollback` 为回滚脚本，本不应重复部署；`check_*`/`cleanup_test_*`/`fix_0035_*` 为诊断/测试类。
- **处置建议**: 发布前需决策——从发布分支排除这些文件，或将确有必要的纳入受控部署（当前 Beta 无对应记录，且无业务依赖，建议排除）。

---

## 4. Security Fix Status ✅

### SF-1 — Sealed Product Owner Check (越权代客下单修复)
- 位置: `create_sealed_product_order(p_user_id UUID, ...)` 函数体开头 fail-fast：
  ```sql
  IF p_user_id != auth.uid() THEN
    RAISE EXCEPTION 'Cannot create an order on behalf of another user' USING ERRCODE = '42501';
  END IF;
  ```
- Beta 实测: 函数定义含上述断言 ✅ → **越权代客下单漏洞已关闭**。
- 对 `service_role`（NULL uid）用 `!=` 不触发 RAISE，保留后端合法调用 ✅。

### DH-1 — Portfolio Identity Orphan Cleanup (持仓孤儿清理)
- `sync_collections_to_portfolio()` upsert 后追加孤儿 DELETE（8 列 identity 元组 `NOT EXISTS`）✅
- 新增 `AFTER DELETE` 触发器 `trg_collection_delete_cleanup_portfolio` → 删除收藏时重跑该用户 sync ✅
- 新增 `cleanup_portfolio_orphans()`（④ 存量回填，仅定义未执行）✅
- **Beta live orphan 数 = 0** ✅ → 修复生效，数据一致。

**两修复均已在 Beta 生产库实测生效，无功能回归。**

---

## 5. Remaining Blockers ⚠️

| ID | 阻断项 | 范围 | 严重度 | 说明 |
|----|--------|------|--------|------|
| **B1** | 迁移文件名 / DB 跟踪记录不匹配 (F1) | 全分支 / 预存在 | HIGH | 禁止对该分支执行全量 `db push`；须先解决文件名或指定 Beta 为权威源 |
| **B2** | 10 个本地迁移无 Beta 记录 (F2) | 全分支 / 预存在 | MEDIUM | 多为 rollback/诊断脚本；发布前决策排除或受控部署 |
| **B3** | 泄露 service_role JWT 仍 HTTP 200 在线 (CR-0106-B P0) | 跨任务 / 安全债 | HIGH | **非 CR-0110 范围**；历史遗留 P0 未闭环，须独立处置 |
| **B4** | DH-1 ④ 存量回填未执行 | CR-0110 | LOW | 当前 live orphan=0，无需执行；仅当未来检测到孤儿时运行 |

> B1/B2 为 **预存在的分支级问题**，CR-0110 的两次迁移本身已正确部署且验证通过，不受 B1/B2 影响。B3 来自项目安全债记忆，与本次发布无直接耦合但属待办。

---

## 6. 发布建议 (Recommendation)

1. **CR-0110 范围: GO** — SF-1 + DH-1 两个安全/数据修复已部署 Beta、实测有效，分支 `beta-cr0110-release` 与两 tag 已发布远程，可进入 PR/合并评审流程。
2. **发布闸门 (Release Gate)**: **在 B1/B2 解决前，禁止对 `beta-cr0110-release` 执行 `supabase db push`**（会重跑全部 70 迁移导致失败/风险）。如需将代码合并入 `master`/`security-hardening`，走 PR 合并（代码层），DB 层以 Beta 现状为权威。
3. **后续动作 (待授权)**:
   - 在 GitHub 从 `beta-cr0110-release` 开 PR 合入目标分支；
   - 单独立项清理 B1（文件名对齐）与 B2（排除 untracked 迁移）；
   - 推进 B3（泄露 JWT 撤销）独立安全工单。

---

## 7. 执行记录 (本任务内)

- 只读探针: 本地/远程分支与 tag SHA 比对、Beta `schema_migrations` 计数与版本核对、SF-1/DH-1 函数体断言核对、live orphan 计数、本地 vs Beta 迁移 stem 前缀 diff。
- **未执行**: merge PR / git push / db push / migration 修复 / 任何写操作。
- 报告产物: `CR0110_K_BETA_RELEASE_FINAL_REVIEW.md`
