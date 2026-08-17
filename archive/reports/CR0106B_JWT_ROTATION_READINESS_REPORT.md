# CR-0106-B-9 · JWT Rotation Readiness Report

**Project:** `D:\codex\cardrealm\card-app`
**Date:** 2026-08-04
**Scope:** Final pre-rotation check — does any deployed artifact depend on the legacy JWT signing secret / leaked service_role JWT (`S9Nwx…`)?
**Constraints honored:** 未执行 JWT Rotate / 未 Revoke / 未修改 Secret / 未部署 / 未 commit / 未 push。

---

## 结论：✅ READY（可安全执行 Dashboard → JWT Keys → Rotate）

代码库与已部署 Edge Function **均不依赖**泄露的 legacy service_role JWT。轮换（以及后续独立的 Revoke）不会破坏现有部署；执行后泄露凭据 `S9Nwx…` 将被吊销，P0 闭环。

唯一需在轮换**之后**跟进的清理项：泄露凭据残留在 **git 历史**中（已从工作树移除，但提交记录仍在）。轮换+Revoke 会使该凭据失效（变 inert），历史清理为可选加固。

---

## 1. 代码中是否引用旧 JWT？

| 检查项 | 结果 | 证据 |
|---|---|---|
| 硬编码 service_role JWT（`eyJ…`）于工作树 | **无** | 全文 `eyJ[A-Za-z0-9_-]{20,}` 搜索：**0 文件命中** |
| 硬编码 `SUPABASE_SERVICE_ROLE_KEY` 旧值 | **无** | 所有引用均为 `Deno.env.get` / `process.env` 环境变量读取，无字面量 |
| 硬编码 JWT secret / 签名密钥 | **无** | `JWT_SECRET\|JWT_KEY\|signing secret` 搜索：**0 文件命中**（仅迁移/文档中的概念性描述） |
| 明文 `sb_secret_` / PAT / 泄露前缀 `S9Nwx` | **无** | 全文搜索：**0 文件命中** |
| 仅 env 读取的真实引用 | 安全 | `set_price_updater_secrets.py`（读 `os.environ`）、`scripts/fetch-tcgdex-prices.js`（读 `process.env`） |
| 测试占位符 | 无害 | `tests/supabase_api_keys_test.mjs` 含 `eyJlegacy.header.signature` / `eyJplatform.service.role.signature` —— 明显为**假**占位符，非真实凭据 |

**前端（HTML/JS）：** 全部 `createClient` 调用使用 `sb_publishable_DqgJ_yvf_…`（**publishable/anon key**），无一嵌入 service_role JWT。JWT 轮换不影响前端。

---

## 2. 部署风险分析

### 2.1 ⚠️ 泄露凭据残留在 git 历史（中等，需后续清理）
`git log -S 'S9Nwx'` 命中两条提交：
- `8a2c264 security: remove hardcoded service role credential` —— **已从工作树删除**该凭据；
- `d1c0fb9 feat: dashboard reads real price data …` —— 历史上曾引入。

即：泄露的 legacy service_role JWT 曾被提交，现已不在工作树，但**仍存在于 git 历史**。任何持有仓库访问权 / 旧 clone / fork 的人可提取。
**影响评估：** 执行 JWT Rotate + Revoke 后，该凭据对 Supabase API 失效（变为 inert），历史暴露不再可被利用。历史擦除（`git filter-repo` / BFG）为**可选加固**，建议作为后续独立任务，不阻塞本次轮换。

### 2.2 ⚠️ `.env.local` 被 git 跟踪，且仓库无 `.gitignore`（低-中，独立卫生项）
- 全仓库 `**/.gitignore` 搜索：**无任何 .gitignore 文件** → `.env.local` 被纳入版本控制。
- `.env.local` 当前内容：**仅 Clerk 测试密钥**（`pk_test_…` / `sk_test_…`），**不含** Supabase service_role JWT 或旧 `SUPABASE_SERVICE_ROLE_KEY`。
- 风险：当前无害，但该模式危险——若今后有人把真实 Supabase 密钥粘贴进 `.env.local`，会被提交泄露。
- **建议（独立任务）：** 添加 `.gitignore`（含 `.env*` 除 `.env.example`），并将 `.env.local` 从跟踪中移除（`git rm --cached`）。

### 2.3 ⚠️ `release/cr0103-deploy/` 陈旧快照（低，卫生项）
`release/cr0103-deploy/supabase/functions/ai-scan/index.ts` 为 v4 "Fallback-First" 快照（620 行），与仓库 `supabase/functions/ai-scan/index.ts`（512 行）**不一致**。该副本仅读 `Deno.env.get("SB_SERVICE_ROLE_KEY")`（env 读取，非硬编码），无密钥风险，但未来部署易混淆。建议轮换后清理或重新对齐。

### 2.4 测试占位符（无风险）
`tests/supabase_api_keys_test.mjs` 中的 `eyJ…` 字面量为明显假值，不触网、不部署，不影响轮换。

---

## 3. 轮换影响面（会不会破坏现有部署？）

| 组件 | 使用的密钥类型 | 受 JWT 签名密钥轮换影响？ |
|---|---|---|
| Edge Functions（`ai-scan` / `price-updater` / `payment-webhook-verify`） | 运行时注入的 `sb_secret_`（**静态 API key**，非 JWT） | **否** —— `sb_secret_` 独立于 JWT 签名密钥 |
| 前端（所有 `*.html` / `js/`） | `sb_publishable_…`（**静态 anon key**） | **否** —— publishable key 不受签名密钥轮换影响 |
| 用户登录会话（access_token JWT） | 由 JWT 签名密钥签发 | **仅当 Revoke 时才失效**；单纯 Rotate 保留旧密钥宽限期，会话平滑无缝 |
| 泄露凭据 `S9Nwx…`（legacy service_role JWT） | 旧 JWT 签名密钥签发 | **是** —— Rotate + Revoke 后该凭据被吊销 → **P0 闭环** |

**关键结论：** 当前线上函数链路依赖 `sb_secret_`，与 JWT 签名密钥解耦；JWT 轮换对它们透明。轮换+Revoke 的唯一实质作用是使泄露的 `S9Nwx…` 失效。

---

## 4. Rotate 前检查清单（Pre-Rotation Checklist）

- [x] **代码扫描**：工作树无硬编码 service_role JWT / 旧 `SUPABASE_SERVICE_ROLE_KEY` / JWT secret（§1）
- [x] **前端核对**：仅使用 publishable anon key，无 service_role 嵌入
- [x] **Edge Function 核对**：仅 env 注入 `sb_secret_`，与 JWT 签名密钥解耦
- [x] **运行时密钥健康**：CR-0106-B-5/8 已确认 `sb_secret_` 有效、DB 访问正常、webhook 返回 `ORDER_NOT_FOUND`（非鉴权失败）
- [x] **确认无外部集成持有旧 JWT**：`set_price_updater_secrets.py` / `fetch-tcgdex-prices.js` 均从 env 读取，未硬编码；Dashboard 端 `SERVICE_ROLE_KEY` / `SB_SERVICE_ROLE_KEY` 已删除（前序任务）
- [ ] （建议）添加 `.gitignore` 并从跟踪移除 `.env.local`（独立卫生任务，不阻塞）
- [ ] （建议）记录轮换时间点，便于事后比对日志

---

## 5. 轮换后验证步骤（需另行授权，本任务未执行）

> 以下步骤仅在 CEO 于 Dashboard 执行 Rotate（及后续 Revoke）后运行。

1. **泄露凭据失效确认**：用 `S9Nwx…` 作为 `apikey` / `Authorization: Bearer` 直接请求 PostgREST（`/rest/v1/...`）—— 预期 **401**（吊销成功）；若仍 200 则 Revoke 未生效。
2. **Edge Function 存活确认**：重跑 CR-0106-B-8 的 `ORDER_NOT_FOUND` 用例（HTTP 422）与 price-updater / ai-scan 探测，确认仍正常（依赖 `sb_secret_`，应无变化）。
3. **前端登录冒烟**：确认用户可正常登录（Rotate 宽限期内旧会话有效；若已 Revoke，需重新登录属预期）。
4. **git 历史清理（可选）**：执行 `git filter-repo` / BFG 擦除含 `S9Nwx…` 的历史提交，并强制推送（⚠️ 破坏性，需单独评审与授权）。

---

## 约束遵守

- 未执行 JWT Rotate ✅
- 未 Revoke ✅
- 未修改 Secret ✅
- 未部署 ✅
- 未 commit ✅
- 未 push ✅

---

## 一句话总结

代码与部署**不依赖**泄露 JWT，JWT Rotate 可安全执行并会使 `S9Nwx…` 失效（关 P0）；唯一跟进项是泄露凭据残留在 git 历史（轮换后变 inert，建议后续擦除）以及缺失 `.gitignore`（建议独立补上）。
