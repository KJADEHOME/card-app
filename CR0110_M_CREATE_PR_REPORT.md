# CR-0110-M · Create Beta Release PR

**项目**: `D:\codex\cardrealm\card-app`
**源分支**: `beta-cr0110-release`
**目标分支**: `security-hardening`
**日期**: 2026-08-05
**状态**: 🟡 WAITING CEO REVIEW — PR **未以 API 创建**（本环境无 GitHub 凭据），已交付一键创建链接 + 完整 payload

---

## ⚠️ 关键阻塞：无法在本环境以 API 创建 PR

本任务要求「创建 Beta Release PR」。但在当前会话中：

| 检查项 | 结果 |
|--------|------|
| `gh` CLI | ❌ 未安装 |
| GitHub Personal Access Token（环境变量） | ❌ 无 |
| GitHub MCP 工具（`mcp__github__*`） | ❌ 当前会话未连接 |
| 本地凭据存储 `git credential fill https://github.com` | ❌ 无 HTTPS token（仅 SSH 密钥） |
| SSH 密钥 | ✅ 存在（`~/.ssh/id_rsa`、`id_ed25519`），仅供 `git` 传输 |

**结论**：GitHub REST API 创建 PR 需要 token 或 OAuth 凭据；本环境仅有 SSH 密钥（仅用于 `git push/fetch`，不能调用 API）。因此 **PR 无法在本环境自动创建，也未伪造 PR 号**。分支 `beta-cr0110-release` 已在 CR-0110-J 推送至 `origin`，故可直接在 GitHub Web 一键创建。

---

## 1. PR Number

> **未创建（BLOCKED）** — 待以下任一路径完成：
> - **路径 A（推荐）**：CEO 点击下方「一键创建 PR」链接，在 GitHub Web 端确认创建 → 创建后回填 PR 号。
> - **路径 B**：CEO 在 WorkBuddy 连接器页信任 `github` MCP server，或提供 GitHub PAT → 我以 API 直接创建并回填 PR 号。

---

## 2. Source Branch

```
beta-cr0110-release
  local : 468c9737f48b5087649c12a1dcb96677cbbf81a5
  remote: 468c9737f48b5087649c12a1dcb96677cbbf81a5  (已发布 origin / KJADEHOME/card-app)
```

## 3. Target Branch

```
security-hardening
  remote: dcbbbecca0e3552728b7ae0eed6cbd67539d4438  (refs/heads/security-hardening)
```

> 合并基线（merge-base）= `dcbbbecca…`（即 `security-hardening` tip），分支从该 tip 直接 fork。

## 4. Commit Range

```
完整 PR 范围:
  dcbbbecca0e3552728b7ae0eed6cbd67539d4438 (security-hardening tip)
    ..
  468c9737f48b5087649c12a1dcb96677cbbf81a5 (beta-cr0110-release tip)
  = 12 commits (CR-0099 → CR-0110)

CR-0110 核心范围:
  3ed4636 (DH-1: Fix portfolio identity orphan cleanup)
    ..
  468c973 (SF-1: Freeze sealed product owner check baseline)
  = 2 commits
```

### PR 内 12 个 commit

```
468c973 CR-0110: Freeze sealed product owner check baseline        <- SF-1
3ed4636 CR-0110: Fix portfolio identity orphan cleanup             <- DH-1
ec51f30 CR-0107: Fix 20260802113000 auto_sync ... SQL structure
e2390cb CR-0107: Normalize authoritative 0034 migration filename
29bd63f CR-0107: Restore migration baseline and reconcile history
606f1ba CR-0103-G Beta Deployment Verification
5cb5f46 CR-0103-F Staging Deployment Verification
3d27c4c CR-0103-D Final Beta Security Revalidation
512c3f8 CR-0103 Beta E2E Revalidation
46ad056 CR-0102-B Profiles RLS Security Fix
88a812e CR-0101 Beta Production E2E Validation
7917437 CR-0099 Beta Release Preparation
```

## 5. CI Status

> **不可用** — PR 尚未创建，GitHub Actions / CI 状态需 PR 存在后由 GitHub 呈现。创建后可在 PR 页面查看；如需我代查，请提供 GitHub PAT 或信任 `github` MCP。

---

## 6. PR Title（建议，与 CR0110_L 一致）

```
fix(security): CR-0110 Beta sealed-order owner check + portfolio orphan cleanup
```

## 7. PR Description（完整 payload，已用于一键链接）

```markdown
## Summary
CR-0110 Beta 发布：将两条安全修复基线合入 `security-hardening`。

- **SF-1** — `create_sealed_product_order()` 增加 `auth.uid() = p_user_id` 越权校验，封死「代客下单」漏洞（越权创建订单）。
- **DH-1** — `sync_collections_to_portfolio()` upsert 后追加孤儿 DELETE；新增 `user_collections` DELETE 触发器消除 portfolio 身份孤儿；新增一次性存量回填函数 `cleanup_portfolio_orphans()`（已定义未执行，当前 Beta live orphan = 0）。

两条修复的迁移均已部署到 Beta 并经只读探针验证一致；分支 `beta-cr0110-release` 及其两个 tag 已发布 origin。
本分支同时携带 CR-0099 → CR-0107 共 10 个前置 Beta 安全准备提交。

## ⚠️ 发布闸门（合并前必读）
- **B1 (HIGH)**: Beta `schema_migrations.version` 仅存时间戳前缀，本地文件带描述后缀 → 文件名不匹配。**合并后禁止对该分支执行全量 `db push`**（Beta 为 DB 权威源）。
- **B2 (MED)**: 10 个本地迁移在 Beta 无记录（多为回滚/诊断脚本），发布前应移出 `supabase/migrations/`。
- **B3 (P0)**: 历史泄露 `service_role` JWT 仍在线（CR-0106-B），需在 Supabase Dashboard 撤销。
- 本 PR 仅同步代码与迁移文件；不触发 DB 变更。

## Test Plan
- [x] SF-1 owner-check Beta 验证：函数体含 owner-check 文本
- [x] DH-1 orphan DELETE / DELETE 触发器 / cleanup 函数 Beta 在线；live orphan = 0
- [x] 分支与两个 tag 已发布 origin，本地/远程 SHA 一致

## Commit Range
`dcbbbecca` (security-hardening tip) .. `468c9737` — 12 commits (CR-0099 → CR-0110)
CR-0110 core: `3ed4636` (DH-1) .. `468c973` (SF-1)

## Known Blockers (详见 CR0110_K / CR0110_L)
- B1 migration naming mismatch (HIGH) — 禁止全量 db push
- B2 untracked migrations (MED)
- B3 service_role JWT security debt (P0)
```

---

## 8. 一键创建 PR 链接（预填标题 + 正文）

> 点击下方链接 → GitHub 会打开「Open a pull request」页面且已预填标题与正文 → 点 **Create pull request** 即可。

```
https://github.com/KJADEHOME/card-app/compare/security-hardening...beta-cr0110-release?expand=1&title=fix%28security%29%3A+CR-0110+Beta+sealed-order+owner+check+%2B+portfolio+orphan+cleanup&body=%23%23+Summary%0ACR-0110+Beta+%E5%8F%91%E5%B8%83%EF%BC%9A%E5%B0%86%E4%B8%A4%E6%9D%A1%E5%AE%89%E5%85%A8%E4%BF%AE%E5%A4%8D%E5%9F%BA%E7%BA%BF%E5%90%88%E5%85%A5+%60security-hardening%60%E3%80%82%0A%0A-+%2A%2ASF-1%2A%2A+%E2%80%94+%60create_sealed_product_order%28%29%60+%E5%A2%9E%E5%8A%A0+%60auth.uid%28%29+%3D+p_user_id%60+%E8%B6%8A%E6%9D%83%E6%A0%A1%E9%AA%8C%EF%BC%8C%E5%B0%81%E6%AD%BB%E3%80%8C%E4%BB%A3%E5%AE%A2%E4%B8%8B%E5%8D%95%E3%80%8D%E6%BC%8F%E6%B4%9E%EF%BC%88%E8%B6%8A%E6%9D%83%E5%88%9B%E5%BB%BA%E8%AE%A2%E5%8D%95%EF%BC%89%E3%80%82%0A-+%2A%2ADH-1%2A%2A+%E2%80%94+%60sync_collections_to_portfolio%28%29%60+upsert+%E5%90%8E%E8%BF%BD%E5%8A%A0%E5%AD%A4%E5%84%BF+DELETE%EF%BC%9B%E6%96%B0%E5%A2%9E+%60user_collections%60+DELETE+%E8%A7%A6%E5%8F%91%E5%99%A8%E6%B6%88%E9%99%A4+portfolio+%E8%BA%AB%E4%BB%BD%E5%AD%A4%E5%84%BF%EF%BC%9B%E6%96%B0%E5%A2%9E%E4%B8%80%E6%AC%A1%E6%80%A7%E5%AD%98%E9%87%8F%E5%9B%9E%E5%A1%AB%E5%87%BD%E6%95%B0+%60cleanup_portfolio_orphans%28%29%60%EF%BC%88%E5%B7%B2%E5%AE%9A%E4%B9%89%E6%9C%AA%E6%89%A7%E8%A1%8C%EF%BC%8C%E5%BD%93%E5%89%8D+Beta+live+orphan+%3D+0%EF%BC%89%E3%80%82%0A%0A%E4%B8%A4%E6%9D%A1%E4%BF%AE%E5%A4%8D%E7%9A%84%E8%BF%81%E7%A7%BB%E5%9D%87%E5%B7%B2%E9%83%A8%E7%BD%B2%E5%88%B0+Beta+%E5%B9%B6%E7%BB%8F%E5%8F%AA%E8%AF%BB%E6%8E%A2%E9%92%88%E9%AA%8C%E8%AF%81%E4%B8%80%E8%87%B4%EF%BC%9B%E5%88%86%E6%94%AF+%60beta-cr0110-release%60+%E5%8F%8A%E5%85%B6%E4%B8%A4%E4%B8%AA+tag+%E5%B7%B2%E5%8F%91%E5%B8%83+origin%E3%80%82%0A%E6%9C%AC%E5%88%86%E6%94%AF%E5%90%8C%E6%97%B6%E6%90%BA%E5%B8%A6+CR-0099+%E2%86%92+CR-0107+%E5%85%B1+10+%E4%B8%AA%E5%89%8D%E7%BD%AE+Beta+%E5%AE%89%E5%85%A8%E5%87%86%E5%A4%87%E6%8F%90%E4%BA%A4%E3%80%82%0A%0A%23%23+%E2%9A%A0%EF%B8%8F+%E5%8F%91%E5%B8%83%E9%97%B8%E9%97%A8%EF%BC%88%E5%90%88%E5%B9%B6%E5%89%8D%E5%BF%85%E8%AF%BB%EF%BC%89%0A-+%2A%2AB1+%28HIGH%29%2A%2A%3A+Beta+%60schema_migrations.version%60+%E4%BB%85%E5%AD%98%E6%97%B6%E9%97%B4%E6%88%B3%E5%89%8D%E7%BC%80%EF%BC%8C%E6%9C%AC%E5%9C%B0%E6%96%87%E4%BB%B6%E5%B8%A6%E6%8F%8F%E8%BF%B0%E5%90%8E%E7%BC%80+%E2%86%92+%E6%96%87%E4%BB%B6%E5%90%8D%E4%B8%8D%E5%8C%B9%E9%85%8D%E3%80%82%2A%2A%E5%90%88%E5%B9%B6%E5%90%8E%E7%A6%81%E6%AD%A2%E5%AF%B9%E8%AF%A5%E5%88%86%E6%94%AF%E6%89%A7%E8%A1%8C%E5%85%A8%E9%87%8F+%60db+push%60%2A%2A%EF%BC%88Beta+%E4%B8%BA+DB+%E6%9D%83%E5%A8%81%E6%BA%90%EF%BC%89%E3%80%82%0A-+%2A%2AB2+%28MED%29%2A%2A%3A+10+%E4%B8%AA%E6%9C%AC%E5%9C%B0%E8%BF%81%E7%A7%BB%E5%9C%A8+Beta+%E6%97%A0%E8%AE%B0%E5%BD%95%EF%BC%88%E5%A4%9A%E4%B8%BA%E5%9B%9E%E6%BB%9A%2F%E8%AF%8A%E6%96%AD%E8%84%9A%E6%9C%AC%EF%BC%89%EF%BC%8C%E5%8F%91%E5%B8%83%E5%89%8D%E5%BA%94%E7%A7%BB%E5%87%BA+%60supabase%2Fmigrations%2F%60%E3%80%82%0A-+%2A%2AB3+%28P0%29%2A%2A%3A+%E5%8E%86%E5%8F%B2%E6%B3%84%E9%9C%B2+%60service_role%60+JWT+%E4%BB%8D%E5%9C%A8%E7%BA%BF%EF%BC%88CR-0106-B%EF%BC%89%EF%BC%8C%E9%9C%80%E5%9C%A8+Supabase+Dashboard+%E6%92%A4%E9%94%80%E3%80%82%0A-+%E6%9C%AC+PR+%E4%BB%85%E5%90%8C%E6%AD%A5%E4%BB%A3%E7%A0%81%E4%B8%8E%E8%BF%81%E7%A7%BB%E6%96%87%E4%BB%B6%EF%BC%9B%E4%B8%8D%E8%A7%A6%E5%8F%91+DB+%E5%8F%98%E6%9B%B4%E3%80%82%0A%0A%23%23+Test+Plan%0A-+%5Bx%5D+SF-1+owner-check+Beta+%E9%AA%8C%E8%AF%81%EF%BC%9A%E5%87%BD%E6%95%B0%E4%BD%93%E5%90%AB+owner-check+%E6%96%87%E6%9C%AC%0A-+%5Bx%5D+DH-1+orphan+DELETE+%2F+DELETE+%E8%A7%A6%E5%8F%91%E5%99%A8+%2F+cleanup+%E5%87%BD%E6%95%B0+Beta+%E5%9C%A8%E7%BA%BF%EF%BC%9Blive+orphan+%3D+0%0A-+%5Bx%5D+%E5%88%86%E6%94%AF%E4%B8%8E%E4%B8%A4%E4%B8%AA+tag+%E5%B7%B2%E5%8F%91%E5%B8%83+origin%EF%BC%8C%E6%9C%AC%E5%9C%B0%2F%E8%BF%9C%E7%A8%8B+SHA+%E4%B8%80%E8%87%B4%0A%0A%23%23+Commit+Range%0A%60dcbbbecca%60+%28security-hardening+tip%29+..+%60468c9737%60+%E2%80%94+12+commits+%28CR-0099+%E2%86%92+CR-0110%29%0ACR-0110+core%3A+%603ed4636%60+%28DH-1%29+..+%60468c973%60+%28SF-1%29%0A%0A%23%23+Known+Blockers+%28%E8%AF%A6%E8%A7%81+CR0110_K+%2F+CR0110_L%29%0A-+B1+migration+naming+mismatch+%28HIGH%29+%E2%80%94+%E7%A6%81%E6%AD%A2%E5%85%A8%E9%87%8F+db+push%0A-+B2+untracked+migrations+%28MED%29%0A-+B3+service_role+JWT+security+debt+%28P0%29%0A
```

---

## 9. 守禁确认（Compliance）

| 禁止项 | 状态 |
|--------|------|
| merge PR | ❌ 未 merge |
| squash | ❌ 未 squash |
| `git push` | ❌ 未 push（分支已在 CR-0110-J 推送） |
| `db push` | ❌ 未 db push |
| migration repair | ❌ 未修改 migration |

> 本任务仅完成 PR 元数据核验与 payload 准备；PR 实际创建因环境缺 GitHub 凭据而受阻，已交付替代路径。所有代码与数据库变更已在 CR-0110-A~K 前序任务中完成并验证。

---

## 10. 后续步骤（待 CEO 决策）

1. **创建 PR**：点击 §8 链接在 GitHub Web 创建，或将 `github` MCP 接入 / 提供 PAT 后由我创建。
2. **回填 PR 号**：创建后告知 PR 编号，我可更新本报告 §1 / §5。
3. **合并约束**：合并仅同步代码层；**B1 解决前禁止全量 `db push`**。
4. **独立处理**：B1（迁移命名）/ B2（未记录脚本）/ B3（泄露 JWT 撤销）须单独立项。
