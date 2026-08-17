# CR-0106-B Secret Rotation — Final Verification Report

**Project:** Cardrealm Beta (`xybpcsmjjcnkjwfsuder` / `cardrealm.top`)
**Task:** TASK-CR-0106-B-FINAL — 收尾验证 (Closure Verification)
**Date:** 2026-07-31
**Status:** ⛔ **P0 NOT CLOSED — WAITING CEO REVIEW**
**Constraints honored:** 未修改业务代码 / 未修改数据库 / 未生成 migration / 未 commit / 未 push

---

## 0. Executive Summary

| Item | Verified Result | Status |
|---|---|---|
| A. Legacy `service_role` JWT invalidated | 旧 JWT 仍 **HTTP 200 在线** | ⛔ P0 未闭环 |
| B. Edge secrets rewired to new secret | `SB_SERVICE_ROLE_KEY` / `SERVICE_ROLE_KEY` 仍持有**泄露遗留 JWT** | ⛔ 未更换 |
| C. Payment function (`payment-webhook-verify`) | 功能正常，但使用**泄露遗留 JWT** | ⚠️ 可用但不合规 |
| D. ai-scan (`SB_SERVICE_ROLE_KEY`) | 功能正常（无 service_role 401），但使用**泄露遗留 JWT** | ⚠️ 可用但不合规 |
| **P0 closed?** | **No** | ⛔ |

> **重要更正（相对 CR0106B_SECRET_ROTATION_REPORT.md）**：上一报告推断 ai-scan 因 `SB_SERVICE_ROLE_KEY` 陈旧而「漂移已坏(401)」。**该结论错误**。经本次验证，Management API `/secrets` 返回的是密钥值的 **SHA‑256 哈希**（非明文）；而 `SB_SERVICE_ROLE_KEY` 的哈希与泄露遗留 `service_role` JWT 的 SHA‑256 **完全一致**，证明该密钥当前实际值就是那条仍在线的泄露 JWT。因此 ai-scan / payment 实际**可用**，只是仍在用被禁止的泄露凭据。旧报告中「测试 `1f73c842…` → 401」是把**哈希串当密钥测**，属误测。

---

## A. Legacy JWT Verification

**Test:** `GET /rest/v1/profiles?select=id&limit=1` with `apikey` + `Authorization: Bearer <legacy service_role JWT>`

```
JWT: [REDACTED_LEGACY_SERVICE_ROLE_JWT_REVOKE_REQUIRED]
RESULT: HTTP 200  →  [{"id":"6d6c978f-..."}]
```

- **200 = 网关用当前 JWT 签名密钥验签通过 + service_role 越权读成功** → 泄露 JWT **仍然有效**。
- **结论**: Dashboard 的 JWT 签名密钥重生成（Rotate Keys → Revoke）**尚未执行**。P0 未闭环。
- **更严重**: 该泄露 JWT 不仅「残留」，而且正被 `SB_SERVICE_ROLE_KEY` 在 Edge Function 中**活跃使用**（见 B）。

---

## B. Edge Secret Recovery

**Source of truth:** `GET /v1/projects/xybpcsmjjcnkjwfsuder/secrets`（返回值经证实为密钥的 SHA‑256 哈希）

| Secret | 返回哈希 (value 字段) | updated_at | 判定 |
|---|---|---|---|
| `SB_SERVICE_ROLE_KEY` | `1f73c842dbe5a12e7880994955b7d2177b2d7229b4d886ae39ac9c3e83a50c60` | 2026-06-30 | = 泄露遗留 JWT 的哈希 → **仍为泄露凭据** |
| `SERVICE_ROLE_KEY` | `1f73c842dbe5a12e7880994955b7d2177b2d7229b4d886ae39ac9c3e83a50c60` | 2026-06-29 | 同上 |
| `SUPABASE_SERVICE_ROLE_KEY`（内置） | `aa1ddc15ae500a26ca2a193e0f5134ecb6e3ab76701f4ca9fc3a294f740c625f` | 2026-07-31 | 平台托管，与泄露 JWT 不同（干净） |
| `svc_rotation_20260731`（新建专用） | 掩码 `sb_secret_VtVFs···` | 2026-07-31 | 存在但未接线 |

**关键证明（哈希一致性）:**
```
sha256(泄露遗留 service_role JWT) = 1f73c842dbe5a12e7880994955b7d2177b2d7229b4d886ae39ac9c3e83a50c60
SB_SERVICE_ROLE_KEY.value         = 1f73c842dbe5a12e7880994955b7d2177b2d7229b4d886ae39ac9c3e83a50c60
→ 两者相等 ⇒ SB_SERVICE_ROLE_KEY 当前明文 = 泄露遗留 JWT
```

**ai-scan 状态（代码路径 `ai-scan/index.ts` 第 9 行）:**
```js
const SB_SERVICE_KEY = Deno.env.get("SB_SERVICE_ROLE_KEY") || "";   // 仅读 SB_SERVICE_ROLE_KEY，无 fallback
```
- 因 `SB_SERVICE_ROLE_KEY` = 在线泄露 JWT，`callRPC()` 的 service_role 调用**全部成功** → **无 service_role 401**。
- 图片上传校验（Magic bytes / MIME / size）属本地逻辑，不受影响 → 正常。
- Gemini 调用用 `GEMINI_API_KEY`（独立密钥，未轮换）→ 正常。
- 卡片识别流程（cache/rate-limit/budget/record/cost/risk）依赖 `SB_SERVICE_KEY` → 全部成功（但用泄露凭据）。
- **结论**: ai-scan **功能恢复（可用）**，但**安全未恢复**——仍在用被禁止的泄露 JWT。要求「替换为新 secret」**未达成**。

---

## C. Payment Function Check

**代码路径 `payment-webhook-verify/index.ts` 第 6 行:**
```js
const SERVICE_ROLE_KEY = Deno.env.get("SB_SERVICE_ROLE_KEY") || Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
```
- `SB_SERVICE_ROLE_KEY` 已设置（= 泄露 JWT，在线有效）→ 采用它 → `repository()` 的 service_role 查询成功 → 验签/入库正常。
- **结论**: `payment-webhook-verify` **功能正常**，但同样使用泄露 JWT。**安全未恢复**。
- 注：若删除 `SB_SERVICE_ROLE_KEY`，该函数会 fallback 到干净的内置 `SUPABASE_SERVICE_ROLE_KEY`（见下方临时缓解）。

---

## D. Final Determination

- **旧 JWT 状态**: 在线有效（HTTP 200）→ 未失效。
- **新 secret 状态**: `svc_rotation_20260731` 已创建（掩码，API 不可读明文），**未**接入任何 Edge Function。
- **Edge Function 状态**: `SB_SERVICE_ROLE_KEY` / `SERVICE_ROLE_KEY` 仍为泄露 JWT；ai-scan 与 payment 功能正常但合规未达标。
- **ai-scan 状态**: 可用（无 401），但凭据违规。
- **是否关闭 P0**: **No** ⛔

---

## 待 CEO 执行的手动步骤（API 无法自动完成）

> Management API 屏蔽 secret 明文（创建/读取均掩码），且 JWT 签名密钥重生成**无 API 端点**（legacy `/api-keys/rotate` 已 404）。以下步骤为 Dashboard 唯一路径。

**步骤 1 — P0 闭环（必做，使泄露 JWT 失效）**
1. 打开 Supabase Dashboard → **Settings → JWT Keys**.
2. 找到 **JWT Signing Keys** → **Rotate Keys** → 选择 **Revoke previous key immediately**.
3. 确认后，泄露 `S9Nwx…` 与所有旧 `eyJ…` JWT 立即失效（不影响 `sb_publishable_*` / `sb_secret_*` 前端/新密钥）。

**步骤 2 — 接线新 secret（恢复 Edge Function 合规）**
1. Dashboard → **Settings → API Keys → Secret keys** → 找到 `svc_rotation_20260731` → **Reveal** 复制完整值（`sb_secret_VtVFs…`）。
2. 将 Edge Function 密钥 `SB_SERVICE_ROLE_KEY` 与 `SERVICE_ROLE_KEY` 均设为该值（Dashboard → Edge Functions → ai-scan / payment-webhook-verify → Secrets，或用 CLI `supabase secrets set`）。
3. 重新部署受影响函数（`npx supabase functions deploy ai-scan` 等）使 secret 生效。

**步骤 3 — Moonshot（仅文档，未动 Beta）**
- 登录 platform.moonshot.cn 控制台 → API Keys → 轮换泄露 key → 更新 Edge Function 密钥 `MOONSHOT_API_KEY`。

**步骤 4 — 验证（执行 1–3 后由我跑）**
- 泄露 `S9Nwx…` → 应 **401**（P0 关闭）
- 新 `SB_SERVICE_ROLE_KEY` 值 → 应 **200**
- 前端 `sb_publishable_DqgJ…` → 仍 401+42501（前端完好）

**临时缓解方案（可选，降低泄露面）**
- 若先执行步骤 1（JWT 失效）而未完成步骤 2，ai-scan/payment 将立即 401 中断。可提前**删除** `SB_SERVICE_ROLE_KEY` / `SERVICE_ROLE_KEY`：payment 自动 fallback 到干净内置 `SUPABASE_SERVICE_ROLE_KEY`；ai-scan 将失去 cache/rate-limit/budget 等 service_role 能力（仍可 Gemini 识别）直到步骤 2 完成。此为可逆操作，需 CEO 授权。

---

## 约束遵守声明
- 未修改任何业务代码（仅读取 `ai-scan/index.ts`、`payment-webhook-verify/index.ts` 以分析凭据路径）。
- 未执行任何 SQL / migration，未改动数据库。
- 未 commit / 未 push。
- 所有动作限于只读 Management API 侦察 + 本报告生成。

---

## SHA-256 审计锚点
| 锚点 | SHA-256 |
|---|---|
| 泄露遗留 `service_role` JWT（明文） | `1f73c842dbe5a12e7880994955b7d2177b2d7229b4d886ae39ac9c3e83a50c60` |
| `SB_SERVICE_ROLE_KEY` 存储值（API 返回哈希） | `1f73c842dbe5a12e7880994955b7d2177b2d7229b4d886ae39ac9c3e83a50c60` |
| 新建专用 secret 前缀 `sb_secret_VtVFs` | `1ace18ba11e61e313e4be24c2368662daed41675d463f17eee5767d53fb786e8` |
| 内置 `SUPABASE_SERVICE_ROLE_KEY`（API 返回哈希） | `aa1ddc15ae500a26ca2a193e0f5134ecb6e3ab76701f4ca9fc3a294f740c625f` |

> 哈希一致性（前两项相等）是「`SB_SERVICE_ROLE_KEY` = 泄露 JWT」这一结论的密码学证据。

---

*Generated by WorkBuddy — CR-0106-B-FINAL verification pass. No production state was mutated.*
