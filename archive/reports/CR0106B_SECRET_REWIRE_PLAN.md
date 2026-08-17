# CR-0106-B 密钥重接计划（Secret Rewire Plan）

> 文档状态：计划草案 v1.0（仅规划，未执行任何删除/修改/部署）
> 项目：`D:\codex\cardrealm\card-app`
> 依据：`CR0106B_SECRET_REWIRE_AUDIT.md` + `CR0106B_FUNCTION_ENTRY_CLEANUP_REPORT.md` + 当前 `supabase/functions` 源码实测
> 范围：规划 `SB_SERVICE_ROLE_KEY` / `SERVICE_ROLE_KEY` / `SUPABASE_SERVICE_ROLE_KEY` 的重接
> 约束遵守：未删除 Secret、未修改 Secret、未部署、未 commit、未 push
> 状态：**WAITING CEO REVIEW**

---

## 0. 当前三个 Secret 的使用关系（源码 + 实测）

### 0.1 解析链（唯一权威入口）

三个函数现在**全部**经由 `_shared/supabase-api-keys.mjs` 的 `resolveSecretApiKey()` 取密钥，其优先级为：

```
resolveSecretApiKey():
  1. SB_SECRET_KEY                   （直接值，最高优先级；当前未设置）
  2. SUPABASE_SECRET_KEYS["default"] （JSON map；当前未设置）
  3. SB_SERVICE_ROLE_KEY            （自定义 secret；当前 = 泄露 JWT S9Nwx…）
  4. SUPABASE_SERVICE_ROLE_KEY      （平台内置；干净，最终兜底）
```

`adminApiHeaders(key)` 对 `sb_secret_` 前缀只发 `apikey` 头，对其余（JWT）发 `apikey` + `Authorization: Bearer`。

### 0.2 三个 Secret 的状态与去向

| Secret | 类型 | 存储值哈希(SHA-256) | 是否被函数读取 | 读取路径 | 处置 |
|--------|------|---------------------|----------------|----------|------|
| `SB_SERVICE_ROLE_KEY` | 自定义 | `1f73c842…50c60` | ✅ 间接（经解析器第 3 优先） | `resolveSecretApiKey()` | 🔴 **删除** |
| `SERVICE_ROLE_KEY`（裸名） | 自定义 | `1f73c842…50c60` | ❌ 主仓库无任何函数读取（死密钥） | 历史由 `set_price_updater_secrets.py` 写入 | 🔴 **删除** |
| `SUPABASE_SERVICE_ROLE_KEY` | 平台内置 | `aa1ddc15…c625f` | ✅ 间接（解析器第 4 优先）+ 本地脚本直读 | `resolveSecretApiKey()` / `scripts/fetch-tcgdex-prices.js` | ✅ **保留（勿动）** |

> 哈希证据（来自 CR-0106-B-FINAL）：`sha256("S9Nwx…JWT 原文")` == `SB_SERVICE_ROLE_KEY` 存储哈希 `1f73c842…`，即该自定义 secret 明文即泄露 JWT。裸 `SERVICE_ROLE_KEY` 哈希与之完全相同，是同一条泄露凭据。

### 0.3 函数 → Secret 映射（清理后当前仓库）

| 函数 | 入口文件 | 取密钥方式 | 当前解析到 |
|------|----------|-----------|------------|
| **ai-scan** | `index.ts` | `resolveSecretApiKey()`（第 15 行 `SB_SERVICE_KEY = resolveSecretApiKey()`）→ `callRPC`→`adminApiHeaders` | `SB_SERVICE_ROLE_KEY`（泄露 JWT） |
| **price-updater** | `index.ts` | `resolveSecretApiKey()`（第 102 行）→ `rpcCall` | `SB_SERVICE_ROLE_KEY`（泄露 JWT） |
| **payment-webhook-verify** | `index.ts` | `resolveSecretApiKey()`（第 7 行） | `SB_SERVICE_ROLE_KEY`（泄露 JWT） |
| card-price | `index.js` | 无 service_role 引用 | 不涉及（超出范围） |
| logistics-tracker | `index.js` | 无 service_role 引用 | 不涉及（超出范围） |
| `scripts/fetch-tcgdex-prices.js`（本地 Node） | — | `process.env.SUPABASE_SERVICE_ROLE_KEY` 直读 | 内置（干净） |

**结论**：三个线上函数当前都**经由解析器命中泄露 JWT**。重接的核心是让解析器跳过第 3 优先级、落到第 4 优先级（内置干净密钥）。

> ⚠️ **残留风险（务必先核对）**：`release/cr0103-deploy/supabase/functions/ai-scan/index.ts`（部署快照副本）第 9 行是 `Deno.env.get("SB_SERVICE_ROLE_KEY")` **直接读取、无 fallback**。若该快照版本正是线上实际部署版，则删除 `SB_SERVICE_ROLE_KEY` 会令 ai-scan 得到空密钥并抛 `SUPABASE_SECRET_KEY_MISSING`。**删除前必须先确认线上部署源码 == 仓库的解析器版 `index.ts`**（见验证 V0/V5）。

---

## 1. 删除哪些 Secret

| Secret | 原因 | 是否阻断业务 |
|--------|------|--------------|
| `SB_SERVICE_ROLE_KEY` | 明文即泄露遗留 JWT，正被 3 个函数活跃使用 | 删除后由解析器自动回退内置干净密钥（前提：线上为解析器版，见 §0.3 风险） |
| `SERVICE_ROLE_KEY`（裸名） | 同一条泄露 JWT，死密钥但危险 | 无函数读取，删除零影响 |

---

## 2. 保留哪些 Secret

| Secret | 说明 | 操作 |
|--------|------|------|
| `SUPABASE_SERVICE_ROLE_KEY` | 平台内置 service_role，平台自动重签，未泄露 | ✅ 保留，不可修改 |
| `svc_rotation_20260731` | 上一轮新建的专用 service_role secret（`sb_secret_VtVFs…`） | ✅ 保留；可选接线（附录方案 B/C） |
| `GEMINI_API_KEY` / 支付沙箱 7 项密钥（ALIPAY_*/WECHATPAY_*） | 其他业务密钥 | ✅ 保留，超出本次范围 |

---

## 3. 删除后的 fallback 行为

删除两个自定义 secret 后，解析器在每次调用时得到：

```
SB_SECRET_KEY            → ""（未设置）
SUPABASE_SECRET_KEYS     → ""（未设置）
SB_SERVICE_ROLE_KEY      → ""（已删除）
SUPABASE_SERVICE_ROLE_KEY → 返回（内置干净密钥）✅
```

逐项影响：

- **ai-scan**：`SB_SERVICE_KEY` = 内置干净密钥 → `adminApiHeaders` 拿到非空 key → 缓存/限流/成本 RPC 正常，无 401；Gemini 调用走 `GEMINI_API_KEY`（独立），不受影响。
- **price-updater**：所有 RPC 动作（fluctuate / sync / seed / snapshot / portfolio_* 等）用干净密钥，正常。
- **payment-webhook-verify**：验签 + `repository()` 查询用干净密钥，正常。
- **本地 `fetch-tcgdex-prices.js`**：直读 `SUPABASE_SERVICE_ROLE_KEY`（内置），完全不受影响。
- **不会触发 `SUPABASE_SECRET_KEY_MISSING`**：因 `adminApiHeaders` 收到的是非空内置密钥。
- **前端 `sb_publishable_*`**：完全独立，不受影响（仍 401+42501 = 已被 RLS 接受为 anon）。

> 前提校验：以上成立的条件是「线上 ai-scan 走解析器版」。若线上是 `release/cr0103-deploy` 那种直读版，则 ai-scan 会失效——已由 §0.3 风险标注，须在 V0/V5 步骤确认后再删除。

---

## 4. Deploy 顺序

> 重接（删 secret）本身**无需重部署即生效**；但据清理报告 §5，重部署是**锁定唯一 `index.ts` 入口、杜绝残留 `.js` 上线**的强制闭环步骤。故顺序如下：

### 前置（必须在 deploy 前完成）
1. **P0 闭环**：Dashboard → Settings → JWT Keys → Rotate Keys → **Revoke** 遗留签名密钥，使泄露 JWT `S9Nwx…` 本身失效（CEO 手动，无 API）。
2. **重接**：删除 `SB_SERVICE_ROLE_KEY` 与 `SERVICE_ROLE_KEY`（或按附录方案 B/C 指向干净密钥）。
3. **可选**：若支付沙箱未接线，先设好 7 项 ALIPAY_*/WECHATPAY_* 密钥（来自 Mock Sandbox 任务）。

### 重部署顺序（锁定入口）
| 次序 | 函数 | 依赖 | 验证重点 |
|------|------|------|----------|
| 1 | **price-updater** | 干净 service_role + DB RPC | `fluctuate` 成功，无 401 |
| 2 | **payment-webhook-verify** | 干净 service_role + 支付沙箱密钥 | 支付宝/微信 webhook `verified:true` |
| 3 | **ai-scan** | `GEMINI_API_KEY` + 干净 service_role | 上传图片识别返回 `status` 字段，分类正确；**确认前端兼容 v4 响应** |

> 说明：步骤 1–3 顺序考虑了依赖风险——price-updater 最独立先验证基础连通；payment 依赖外部密钥；ai-scan 是 v4 行为升级，留到最后并做前端兼容核对。

---

## 5. 验证步骤

- **V0（删除前基线 + 部署版本核对）**
  - 泄露 `S9Nwx…` → 仍 200（确认 P0 现状）；内置 `SUPABASE_SERVICE_ROLE_KEY` → 200。
  - Dashboard → Edge Functions → 逐一确认 ai-scan / price-updater / payment-webhook-verify 的**线上源码 == 仓库解析器版 `index.ts`**，并非 `release/cr0103-deploy` 直读版（消除 §0.3 风险）。
- **V1（解析链离线验证，不触达线上密钥）**
  - 运行 `tests/supabase_api_keys_test.mjs`：断言 `resolveSecretApiKey(env({SUPABASE_SECRET_KEYS:...}))` 与 `resolveSecretApiKey(env({SB_SERVICE_ROLE_KEY: legacy}))` 行为；并补充「`SB_SERVICE_ROLE_KEY` 为空时返回内置密钥」用例。
- **V2（删除后密钥层验证）**
  - 确认仓库无任何函数直接 `Deno.env.get("SB_SERVICE_ROLE_KEY")` 直读（grep 验收）。
  - `GET /rest/v1/profiles?select=id&limit=1` 以内置密钥 → 200 或 42501（= 密钥被接受、RLS 拒读）。
- **V3（P0 闭环验证）**
  - Dashboard Revoke 后，泄露 `S9Nwx…` → **401**（P0 关闭）。
- **V4（功能验证，重部署后）**
  - payment-webhook-verify：`curl` 发 `sample-alipay.json` / `sample-wechat.json` → `{"ok":true,"verified":true}`，无 service_role 401。
  - ai-scan：上传图片 → `status` 字段存在、分类正确，无 401。
  - price-updater：触发 `fluctuate` → 成功。
  - 前端 `sb_publishable_*` → 仍 401+42501（确认前端未受影响）。
- **V5（收尾核对）**
  - 再次确认三个函数线上源码均为解析器版；`git status` 仅含清理任务的 `.js` 删除（未提交）。

---

## 6. 风险与回滚

| 风险 | 触发条件 | 缓解 / 回滚 |
|------|----------|-------------|
| ai-scan 删除后失效 | 线上为 `release/cr0103-deploy` 直读版（无 fallback） | V0/V5 先核对；回滚=在 Dashboard 重新 `set SB_SERVICE_ROLE_KEY=<旧泄露值>`（JWT Revoke 前可逆） |
| 仅删未 Revoke | 删除后 JWT 仍有效 | 功能不中断，仅不安全；随后执行 Dashboard Revoke 关闭 P0 |
| Revoke 不可逆转 | 重签 JWT 会使 Beta 用户会话失效需重登 | Revoke 放最后一步；属预期内的 P0 闭环代价 |
| 解析器优先级误解 | 误以为删除后落到错误密钥 | V1 离线测试 + V2 实测验收 |

---

## 7. 约束遵守声明

- ✅ 未删除 Secret（仅规划删除项）。
- ✅ 未修改 Secret（未改任何值）。
- ✅ 未部署（`supabase functions deploy` 未执行）。
- ✅ 未 commit / 未 push（无 git 写操作）。
- ✅ 所有结论基于当前 `supabase/functions` 源码实测与既有审计报告。

---

## 附录：替代重接方案（B / C）

若 CEO 不希望依赖「平台内置密钥」而要建立显式专用密钥治理：

- **方案 B**：将 `SB_SERVICE_ROLE_KEY` 设为 `svc_rotation_20260731` 的完整值（需 Dashboard Reveal 该值）。解析器第 3 优先直接命中专用密钥，`adminApiHeaders` 以 `sb_secret_` 仅发 `apikey` 头，正确。
- **方案 C**：设 `SUPABASE_SECRET_KEYS={"default":"<sb_secret_…>"}` 或 `SB_SECRET_KEY=<sb_secret_…>`。解析器最高优先级命中专用密钥，治理最清晰。

两种方案均不删 `svc_rotation_20260731`，且仍需先删除裸 `SERVICE_ROLE_KEY` 死密钥、再 Revoke 遗留 JWT 方能闭环 P0。

*本计划基于 `D:\codex\cardrealm\card-app\supabase\functions` 当前源码（清理后状态）与既有 CR-0106-B 系列报告。仓库若变更需重做审计。*
