# CR-0106-B 函数入口清理报告（Function Entry Cleanup）

> 文档状态：清理草案 v1.0（已执行删除、未部署、未改库、未改 secrets、未 commit、未 push）
> 项目：`D:\codex\cardrealm\card-app`
> 依据：`CR0106B_SECRET_REWIRE_AUDIT.md`
> 范围：消除 `supabase/functions` 中 ai-scan / price-updater 的 `index.ts` + `index.js` 双入口歧义
> 状态：**WAITING CEO REVIEW**

---

## 0. 结论速览

| 函数 | 保留入口（唯一） | 删除/弃用入口 | 业务逻辑 | 需重部署？ | 备注 |
|------|----------------|--------------|---------|-----------|------|
| **ai-scan** | `index.ts`（v4 Fallback-First，当前维护版） | `index.js`（SEC-004 旧版） | ✅ 保留当前 v4（.ts 是 .js 的超集/升级） | **是（见 §5 前置条件）** | 重部署会从旧版 .js 升级到 v4，需前端兼容确认 |
| **price-updater** | `index.ts`（v5 SH-005，当前维护版） | `index.js`（v5 平行旧版） | ✅ 等价（同一套 RPC/动作） | **是（见 §5 前置条件）** | .ts 与 .js 业务逻辑一致，仅密钥来源不同 |

**已执行动作**：删除 `supabase/functions/ai-scan/index.js` 与 `supabase/functions/price-updater/index.js`，每个函数目录现仅剩唯一 `index.ts` 入口。两个 `.js` 文件仍可由 git 历史恢复（`git checkout -- <path>`）。

---

## 1. Supabase 推荐入口方式（官方确认）

根据 Supabase 官方文档（Edge Functions Quickstart）：

- Supabase Edge Functions **仅支持以 TypeScript + Deno 运行时**编写；
- `supabase functions new <name>` 生成的入口文件为 `supabase/functions/<name>/index.ts`；
- `supabase functions deploy <name>` 部署时查找并打包 **`index.ts`**；
- 每个函数目录应**仅有一个入口文件**（TypeScript）。

**结论**：`index.ts` 是 Supabase 唯一推荐的入口方式；`index.js` 为遗留/非标准文件，并存会导致部署入口歧义，应移除。

---

## 2. 双入口分析与决策

### 2.1 ai-scan（两个版本逻辑已显著分叉，非同逻辑双语言）

| 维度 | `index.ts`（保留） | `index.js`（删除） |
|------|-------------------|-------------------|
| 版本标注 | v4 — Fallback-First Edition | SEC-004 Hardened Version |
| 修改时间 | 2026-08-02（最新） | 2026-07-09（陈旧） |
| 密钥来源 | `resolveSecretApiKey()`（共享解析器） | `Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")`（内置干净） |
| AI 识别 | `gemini-recognition.mjs` + `recognition-router.mjs`：分类 TCG/NON_TCG/UNKNOWN、OCR 优先路由、回退模型 | 单次基础 Gemini 调用，返回 `{name, series, rarity, isRare}` |
| 缓存/限流/成本 | 有（get_cached_scan_result / check_ai_rate_limit / check_ai_cost_budget / record_ai_cost） | 仅基于 `ai_scan_logs` 计数限流 |
| 响应形状 | `status: success|partial|failed` + 分类字段 | `{success, data:{name,series,rarity,isRare}}` |
| 体量 | 512 行 | 404 行 |

**决策**：保留 `index.ts`。它是当前维护的 v4 实现，功能为旧版 `.js` 的超集；删除 `.js` 不会丢失任何当前业务行为，反而消除了"部署到底是哪个版本"的歧义。

### 2.2 price-updater（两个版本业务逻辑等价，仅密钥来源不同）

| 维度 | `index.ts`（保留） | `index.js`（删除） |
|------|-------------------|-------------------|
| 版本标注 | v5 — SH-005 Security Hardening | v5 — SH-005 Security Hardening |
| 修改时间 | 2026-08-01（最新） | 2026-07-12（陈旧） |
| 密钥来源 | `resolveSecretApiKey()`（共享解析器，与 payment-webhook-verify 一致） | `Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")`（硬编码内置） |
| RPC 调用头 | `adminApiHeaders()`（对 `sb_secret_` 仅 apikey；对 JWT 加 Bearer） | 固定 `apikey` + `Authorization: Bearer` |
| 支持动作 | fluctuate / sync / seed / snapshot / market_seed / portfolio_sync / portfolio_refresh / price_snapshot / refresh_mark_prices | 完全相同 |
| 业务逻辑 | 与 .js 等价 | 与 .ts 等价 |

**决策**：保留 `index.ts`。两版业务动作与 RPC 调用完全一致，`.ts` 仅是采用了与全代码库一致的共享解析器写法（更安全、可统一重接），且更新；删除 `.js` 不改变任何业务行为。

---

## 3. 业务逻辑不变性确认

- **ai-scan**：保留的 `index.ts` 即当前线上意图的 v4 实现，删除的旧 `.js` 为其前身，无当前功能依赖旧 `.js`。**已读完全部源码逐段比对**（鉴权、图片安全校验、Gemini 路由、缓存/限流/成本、响应构造），确认 `.ts` 为功能超集。
- **price-updater**：`.ts` 与 `.js` 的 `switch(action)` 分支、RPC 名称、入参、响应结构逐行一致；差异仅在密钥获取与请求头（属接线层，非业务逻辑）。保留 `.ts` **不改变任何业务行为**。
- 两个函数各自依赖的辅助模块（`_shared/supabase-api-keys.mjs`、`gemini-recognition.mjs`、`recognition-router.mjs`、`recognition-types.ts`）均**未改动、未删除**，入口清理不影响它们。

> 注：本任务仅移除重复入口文件，未对保留的 `index.ts` 做任何代码修改（其既有工作树改动来自更早的会话，非本次引入）。

---

## 4. 已执行动作（可恢复）

```bash
# 删除重复入口（保留 index.ts 为唯一入口）
rm -f supabase/functions/ai-scan/index.js
rm -f supabase/functions/price-updater/index.js

# 如需恢复（git 历史仍在）：
git checkout -- supabase/functions/ai-scan/index.js
git checkout -- supabase/functions/price-updater/index.js
```

当前 `git status` 中两个 `.js` 显示为 `D`（已删除，未提交）。文件可由 git 完整恢复，删除非破坏性。

---

## 5. ⚠️ 关键安全依赖（与 CR-0106-B 重接强耦合）

本清理**只消除了"哪个文件被部署"的歧义，并未关闭密钥安全缺口（P0 仍开）**。原因：

- 保留的 `index.ts` 均通过 `_shared/supabase-api-keys.mjs` 的 `resolveSecretApiKey()` 取密钥；
- 该解析器当前优先级会使 `SB_SERVICE_ROLE_KEY`（= 泄露遗留 `service_role` JWT `S9Nwx…`）被命中 —— 即清理后函数**仍可能使用泄露凭据**，直到密钥重接完成。

**前置条件（必须在重部署前完成，来自 CR-0106-B 系列）**：

1. **删除**自定义 `SB_SERVICE_ROLE_KEY`（与裸 `SERVICE_ROLE_KEY`），使解析器回退到内置干净的 `SUPABASE_SERVICE_ROLE_KEY`；**或**将其指向新建的 `svc_rotation_20260731`。
2. （P0 闭环）Dashboard → Settings → JWT Keys → Rotate Keys → **Revoke** 遗留签名密钥，使 `S9Nwx…` 本身失效。
3. **以上完成后再重部署** ai-scan 与 price-updater，以锁定唯一 `index.ts` 入口。

> 反例警示：若当前线上实际跑的是旧 `.js`（用干净内置密钥），而你**未做重接就直接重部署** `.ts`，则部署后的函数会改为走解析器 → 命中泄露 `SB_SERVICE_ROLE_KEY`，反而**安全回退**。务必按 1→2→3 顺序执行。

**ai-scan 专项提示**：重部署 v4（`.ts`）相对旧 `.js` 是**行为升级**（响应新增 `status`/`card_type` 分类字段，AI 流程改为 OCR 优先路由）。上线前应确认前端（home.html / points.html 的识别回调节点）已兼容 v4 响应结构。

---

## 6. 验证清单（CEO / 运维执行）

1. [ ] `supabase/functions/ai-scan/` 仅含 `index.ts` + 辅助模块；`index.js` 已不存在。
2. [ ] `supabase/functions/price-updater/` 仅含 `index.ts`；`index.js` 已不存在。
3. [ ] 完成密钥重接（§5 步骤 1）：`SB_SERVICE_ROLE_KEY` 已删除或指向干净密钥。
4. [ ] 完成 P0 闭环（§5 步骤 2）：泄露 `S9Nwx…` JWT → 应 401。
5. [ ] 重部署 ai-scan / price-updater 后，用真实 `verify.mjs` 路径验证 service_role 调用正常、无 401。
6. [ ] ai-scan 上传图片识别返回 `status` 字段且分类正确；price-updater 触发 `fluctuate` 成功。
7. [ ] 前端识别回调兼容 v4 响应（ai-scan 升级项）。

---

## 7. 约束遵守声明

- ✅ 未部署（未执行 `supabase functions deploy`）。
- ✅ 未修改数据库 / 未生成 migration。
- ✅ 未修改 secrets（密钥值未触达；仅删除入口文件）。
- ✅ 未 commit / 未 push（删除仅停留于工作树，`git status` 可见 `D`）。
- ✅ 业务逻辑未改变（保留的 `index.ts` 为当前维护实现；price-updater 两版逻辑等价）。
- ⚠️ 仅做了代码层"删除重复入口文件"这一明确授权动作（任务要求 3）；密钥安全缺口的关闭依赖并行的 CR-0106-B 重接任务。

---

*本报告基于 `D:\codex\cardrealm\card-app\supabase\functions` 当前源码与官方文档。若仓库后续变更需重新审计。*
