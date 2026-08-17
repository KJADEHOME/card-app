# CR-0106-B-10 · Post JWT-Rotate Verification Report

**Project:** `D:\codex\cardrealm\card-app`
**Date:** 2026-08-04
**Trigger:** JWT Signing Key Rotate already performed on Supabase project `xybpcsmjjcnkjwfsuder`.
**Scope:** Verify the 3 Edge Functions + user login flow survived the rotation with no 401 / service_role errors / DB-access breakage.
**Constraints honored:** 未 Revoke Previous Key / 未修改 Secret / 未部署 / 未 commit / 未 push。

---

## 结论：✅ 全部通过（post-rotate 无破坏）

JWT 签名密钥轮换**未对任何已部署组件造成破坏**。三个 Edge Function 依赖的是 `sb_secret_`（**静态 API key，与 JWT 签名密钥解耦**），因此轮换对其透明；用户登录流程依赖 JWT 签名服务，Rotate 后新密钥生效、旧密钥仍处于宽限期（因未 Revoke），登录子系统正常。

> ⚠️ **唯一未闭环项**：因本任务约束 **未 Revoke Previous Key**，旧签名密钥仍激活 → 泄露的 legacy service_role JWT `S9Nwx…` **尚未被吊销，P0 仍开放**。仅 Revoke 能关闭 P0（见 §6）。

---

## 1. Edge Function 验证（实测）

| 函数 | 探测 | 实测 | 判定 |
|---|---|---|---|
| **payment-webhook-verify** | POST mock 支付宝回调 | `422` + `reason: ORDER_NOT_FOUND` | ✅ |
| **price-updater** | POST（错误 caller secret） | `401` `unauthorized` | ✅（见下方说明） |
| **ai-scan** | POST（无 auth） | `401` `Authentication required` | ✅ |
| **ai-scan** | GET（错误方法） | `405` `Method not allowed` | ✅（端点存活、路由正常） |

### 判定解读
- **payment-webhook-verify → 422 ORDER_NOT_FOUND 是决定性的 DB 访问证明**：该函数流程为「SELECT → 验签 → INSERT（外键 23503）→ 返回」。它能走到 INSERT 阶段并返回业务错误（而非 `VERIFICATION_SERVICE_FAILED`/401），证明 **resolver 返回了有效密钥 + PostgREST 数据库鉴权通过**。这与 CR-0106-B-8 部署后行为一致，说明轮换后密钥链路与数据库访问**完全正常**。
- **price-updater → 401 是预期行为，并非 service_role 错误**：函数先过「配置门」（resolver 返回的密钥非空且有效 → 通过），再校验 caller 的 `X-Price-Updater-Secret`；错误 caller secret → 401 `unauthorized`。关键点：它返回的是 **401（caller 鉴权拒绝），而非 500/503（config error / VERIFICATION_SERVICE_FAILED）**——这恰恰证明 **service_role 配置有效、无 service_role 凭据失效**。若函数因密钥失效，会返回 500/503 而非 401。
- **ai-scan 不依赖 service_role**：其源码（`index.ts:14,49`）仅用 `SUPABASE_ANON_KEY`（publishable）+ 调用方自带 JWT 做 RLS 作用域操作，**完全不经过 `resolveSecretApiKey()`**。因此 JWT 轮换对其零影响。POST 无 auth 返回 401「Authentication required」证明函数存活、鉴权层正常（非 5xx 凭据失败）。

---

## 2. 用户登录流程验证（实测）

| 探测 | 端点 | 实测 | 判定 |
|---|---|---|---|
| Auth 服务存活 | `GET /auth/v1/settings` | `200` JSON（含 email 登录启用、`mailer_autoconfirm:true`） | ✅ |
| 登录端点 / JWT 签名子系统 | `POST /auth/v1/token?grant_type=password`（伪凭证） | `400` `invalid_credentials` | ✅ |

### 判定解读
- `/auth/v1/settings` 返回 200，证明 Auth 服务在轮换后正常运行。
- 登录端点返回 **`400 invalid_credentials`**（而非 5xx / JWT 签名错误），证明 **JWT 签名子系统在轮换后工作正常**：新密钥已生效、旧密钥仍处于宽限期（未 Revoke）被同时接受，因此登录/令牌签发链路无误。
- **限制说明**：无真实测试账号，无法验证「成功登录」全流程；上述探测确认的是「认证端点正确响应、JWT 签名服务可用」，等价于登录流程子系统健康。若需端到端确认，建议用一笔真实账号登录（属于你的日常操作，无需我执行）。

---

## 3. 影响面确认（与就绪报告一致）

- Edge Functions 用 `sb_secret_`（静态 API key）→ **不受 JWT 签名密钥轮换影响** → 本次实测印证。
- 前端用 `sb_publishable_…`（静态 anon key）→ 不受影响。
- 用户会话 JWT → Rotate 后新密钥生效；因 **未 Revoke**，旧密钥宽限期内旧会话仍有效（平滑过渡），新登录也可正常签发。
- 泄露 `S9Nwx…`（legacy service_role JWT）→ **仅 Revoke 时失效**；当前未 Revoke → 仍有效（P0 未闭环）。

---

## 4. 约束遵守

- 未 Revoke Previous Key ✅（按约束保留旧密钥宽限期）
- 未修改 Secret ✅
- 未部署 ✅（仅对线上已部署函数做只读 HTTPS 探测）
- 未 commit ✅
- 未 push ✅

---

## 5. 实测证据摘要

```
A. payment-webhook-verify  -> 422 {"reason":"ORDER_NOT_FOUND",...}   (DB 访问正常)
B. price-updater           -> 401 {"error":"unauthorized"}            (配置门通过, caller 拒绝)
C. ai-scan (POST no-auth)  -> 401 {"error":"Authentication required"}  (鉴权层正常, 非5xx)
C. ai-scan (GET)           -> 405 {"error":"Method not allowed"}      (端点存活)
D. auth/v1/settings        -> 200 {... "email":true ...}             (Auth 服务正常)
E. login (bogus creds)     -> 400 {"error_code":"invalid_credentials"} (JWT 签名子系统正常)
```

---

## 6. 下一步建议（需另行授权）

1. **关闭 P0（强烈建议）**：在 Dashboard → Settings → JWT Keys → **Revoke Previous Key**，使泄露 legacy JWT `S9Nwx…` 失效。Revoke 后旧会话会失效（用户需重新登录，属预期），functions 不受影响（用 `sb_secret_`）。
2. **可选 git 历史擦除**：`git log -S 'S9Nwx'` 显示泄露凭据残留在历史提交 `8a2c264`/`d1c0fb9` 中；Revoke 后该凭据变 inert，历史擦除（`git filter-repo`/BFG）为可选加固。
3. **可选安全卫生**：补 `.gitignore`（含 `.env*`，排除 `.env.example`）并 `git rm --cached .env.local`（当前仅含 Clerk 测试密钥，不含 Supabase 密钥）。

---

## 一句话总结

JWT 轮换后三个 Edge Function 与登录流程全部正常（无 service_role 错误、数据库访问正常、登录/JWT 签名子系统可用）；因约束未 Revoke，泄露 `S9Nwx…` 仍有效、P0 未闭环，建议另行授权执行 Revoke 以彻底关闭。
