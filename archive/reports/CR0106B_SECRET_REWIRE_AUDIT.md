# CR-0106-B 密钥重接审计（Secret Rewire Audit）

> 文档状态：审计草案 v1.0（只读扫描，未改代码/未改库/未部署）
> 项目：`D:\codex\cardrealm\card-app`
> 范围：扫描 `supabase/functions`，定位 `SERVICE_ROLE_KEY` / `SB_SERVICE_ROLE_KEY` / `SUPABASE_SERVICE_ROLE_KEY` 的使用，评估重接与风险
> 约束遵守：未修改代码、未修改数据库、未部署、未 commit、未 push
> 状态：**WAITING CEO REVIEW**

---

## 0. 审计结论速览

| 函数 | 仓库入口文件 | 代码中读取的 Secret | 当前 Beta 实际解析到 | 需重新部署？ | 风险等级 |
|------|------------|-------------------|-------------------|------------|---------|
| **ai-scan** | `index.ts` **和** `index.js` 并存 | `.ts`→`resolveSecretApiKey()`；`.js`→`SUPABASE_SERVICE_ROLE_KEY`(内置) | 取决于线上入口：`.ts`=泄露 JWT；`.js`=内置(干净) | **是（锁定入口）** | ⚠️ 条件性（见 §3） |
| **payment-webhook-verify** | `index.ts`（唯一） | `resolveSecretApiKey()` | `SB_SERVICE_ROLE_KEY` = **泄露 JWT** | 否（仅改 Secret 值即可，建议重部署确认） | 🔴 高 |
| **price-updater** | `index.ts` **和** `index.js` 并存 | `.ts`→`resolveSecretApiKey()`；`.js`→`SUPABASE_SERVICE_ROLE_KEY`(内置) | 取决于线上入口：`.ts`=泄露 JWT；`.js`=内置(干净) | **是（锁定入口）** | ⚠️ 条件性（见 §3） |
| **card-price** | `index.js`（唯一） | 无 service_role 引用 | 不涉及 | 否 | ✅ 无（超出范围） |
| **logistics-tracker** | `index.js`（唯一） | 无 service_role 引用 | 不涉及 | 否 | ✅ 无（超出范围） |
| **_shared/supabase-api-keys.mjs** | 共享模块（非部署函数） | 定义 `resolveSecretApiKey()` 解析器 | — | 否 | 🟡 中（被 3 个函数依赖） |

> **核心发现**：3 个真正使用 service_role 的函数中，**payment-webhook-verify 当前在用泄露凭据（高）；ai-scan / price-updater 存在 `index.ts`/`index.js` 双入口歧义，风险取决于线上实际部署的是哪一个**。

---

## 1. 共享解析器（关键机制）

`_shared/supabase-api-keys.mjs` 的 `resolveSecretApiKey()` 解析优先级（第 23–30 行）：

```
1. SB_SECRET_KEY                 （直接值，最高优先级）
2. SUPABASE_SECRET_KEYS["<name>"] （JSON map，默认 name="default"）
3. SB_SERVICE_ROLE_KEY          （自定义 secret）
4. SUPABASE_SERVICE_ROLE_KEY    （平台内置，兜底）
```

`adminApiHeaders()`（第 41–45 行）对密钥格式敏感：
- 若密钥以 `sb_secret_` 开头 → 仅发 `apikey` 头；
- 否则 → 发 `apikey` + `Authorization: Bearer`。

**含义**：把 `SB_SERVICE_ROLE_KEY` 指向新建的 `svc_rotation_20260731`（`sb_secret_` 前缀）即可被解析器正确选用，且 `adminApiHeaders` 会以 `apikey` 头正确发送。

---

## 2. 当前 Beta Secret 状态（来自 CR-0106-B-FINAL，已实测）

| Secret 名 | 存储值哈希（SHA-256） | 实际内容 | 状态 |
|-----------|---------------------|---------|------|
| `SB_SERVICE_ROLE_KEY` | `1f73c842…50c60` | **泄露遗留 service_role JWT `S9Nwx…`** | 🔴 危险，仍在线（HTTP 200，P0 未闭环） |
| `SERVICE_ROLE_KEY`（裸名） | `1f73c842…50c60` | 同上泄露 JWT | 🔴 危险，代码中**无函数直接读取**（死密钥，仍须清除） |
| `SUPABASE_SERVICE_ROLE_KEY` | `aa1ddc15…c625f` | 平台内置 service_role（干净） | ✅ 干净，平台自动重签 |
| `svc_rotation_20260731` | `sb_secret_VtVFs…`（掩码） | 新建专用 service_role secret | 🟡 已建，未接线 |

> 哈希证据：上一轮已证明 `sha256("S9Nwx…JWT 原文")` == `SB_SERVICE_ROLE_KEY` 的存储哈希 `1f73c842…`，即该自定义 secret 明文即泄露 JWT。

---

## 3. 重点：ai-scan / price-updater 双入口歧义

两个函数目录**同时存在 `index.ts` 与 `index.js`**，二者读取的 secret 完全不同：

- **`index.ts`**（v4 Fallback-First / v5 SH-005）：`import { resolveSecretApiKey }` → 走解析器 → 当前落到 `SB_SERVICE_ROLE_KEY`（泄露 JWT）→ **高**风险。
- **`index.js`**（SEC-004 加固 / 旧版）：`Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")` → 直接读内置干净密钥 → **低**风险。

**哪个是线上实际部署的？** 无法仅凭仓库确定（Supabase 约定以 `index.ts` 为入口；但 `index.js` 注释写明"Management API 可直接部署"，且历史部署记录为 JS 版）。**此点必须由 CEO 在 Supabase Dashboard → Edge Functions 查看每个函数的已部署版本/源码确认。**

- 若线上是 `.js`：该函数已用干净内置密钥，**无需重接**，风险低。
- 若线上是 `.ts`：该函数正在用泄露 JWT，**必须重接**，风险高。

> 无论哪种，最稳妥做法是**统一入口**（删除或弃用其中一个入口文件、重新部署一次），消除歧义，避免后续误部署。

---

## 4. 重接方案（供 CEO 决策，本次未执行）

对使用 `resolveSecretApiKey()` 的函数（payment-webhook-verify、以及若 ai-scan/price-updater 线上为 `.ts`）：

| 方案 | 操作 | 安全性 | 备注 |
|------|------|--------|------|
| **A（推荐·最简）** | 在 Beta **删除**自定义 `SB_SERVICE_ROLE_KEY` 与 `SERVICE_ROLE_KEY` | ✅ 最佳 | 解析器自动回退到内置干净 `SUPABASE_SERVICE_ROLE_KEY`；同时把泄露凭据移出密钥库 |
| B | 将 `SB_SERVICE_ROLE_KEY` 设为 `svc_rotation_20260731` 的完整值 | ✅ 好 | 接线到新建专用密钥；需 Dashboard Reveal 该值 |
| C | 设 `SUPABASE_SECRET_KEYS={"default":"<sb_secret_…>"}` 或 `SB_SECRET_KEY` | ✅ 好 | 解析器优先级最高，直接命中专用密钥 |

对直接使用内置密钥的 `.js` 入口：无需改动（已干净）。

**P0 闭环前置条件（本审计之外）**：Dashboard → Settings → JWT Keys → Rotate Keys → **Revoke** 遗留签名密钥，使泄露 JWT `S9Nwx…` 本身失效。重接只解决"函数不再使用泄露凭据"，不撤销 JWT 本身的有效性。

---

## 5. 重新部署判断

- **仅修改 Secret 值/删除 Secret**（方案 A/B/C）：Supabase 通常在后续调用自动生效，**不强制重部署**；但为绝对稳妥，建议重部署一次确认生效。
- **消除双入口歧义**（ai-scan / price-updater）：**必须重部署**，以锁定正确的入口文件。
- **card-price / logistics-tracker**：无 service_role 使用，无需任何操作。

---

## 6. 验证清单（重接后由 CEO/运维执行）

1. 泄露 `S9Nwx…` JWT → 经 Dashboard Revoke 后应 **401**（P0 关闭）。
2. payment-webhook-verify → 发一条签名回调，应 `verified:true` 且无 service_role 401。
3. ai-scan → 上传图片识别应正常，无 service_role 401。
4. price-updater → 触发一次 `fluctuate`，应成功调用内部 RPC。
5. 用 `GET /rest/v1/profiles?select=id&limit=1` 以新密钥验证 → **200**。
6. 内置 `SUPABASE_SERVICE_ROLE_KEY` 仍 **200**（前置条件未变）。

---

## 7. 约束遵守声明

本审计仅执行只读扫描与源码阅读，未修改任何业务代码、未修改数据库、未生成 migration、未部署、未 commit、未 push。线上部署源码因 PAT 权限/过期无法拉取，相关确认项已写入 §3 由 CEO 在 Dashboard 核对。

---

*本审计基于 `D:\codex\cardrealm\card-app\supabase\functions` 当前源码。若仓库后续变更，需重新审计。*
