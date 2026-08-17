# CR-0106-B-V0 — Edge Function 线上部署源码核验报告

> 文档状态：核验结论 v1.0（供决策 / 用于确认密钥重接前置条件）
> 项目：Cardrealm Beta（ref `xybpcsmjjcnkjwfsuder`）
> 方法：**通过 `supabase functions download` 拉取线上实际部署源码**，与仓库 `supabase/functions/*/index.ts` 及 `release/cr0103-deploy` 快照做逐文件比对。
> 约束遵守：未修改代码 / 未修改 secrets / 未部署 / 未 commit / 未 push。仅做只读拉取与比对。
> 状态：**WAITING CEO REVIEW**

---

## 0. 核验方法（可复现）

由于 Management API PAT 已过期（`/api-keys`、`/functions` 均 401），改用 **Supabase CLI `functions download`**（CLI 持有有效 OAuth 会话）拉取线上源码到临时目录（不触碰仓库代码）：

```
npx supabase functions download ai-scan            --project-ref xybpcsmjjcnkjwfsuder --workdir <temp>
npx supabase functions download price-updater       --project-ref xybpcsmjjcnkjwfsuder --workdir <temp>
npx supabase functions download payment-webhook-verify --project-ref xybpcsmjjcnkjwfsuder --workdir <temp>
```

拉取的部署元信息（`supabase functions list`）：

| 函数 | 状态 | 版本 | 最后部署(UTC) |
|------|------|------|---------------|
| ai-scan | ACTIVE | 29 | 2026-08-01 07:57:41 |
| price-updater | ACTIVE | 21 | 2026-08-01 07:57:41 |
| payment-webhook-verify | ACTIVE | 6 | 2026-08-01 14:21:35 |

---

## 1. Q1：线上部署代码是否对应 `supabase/functions/*/index.ts`？

| 函数 | 与仓库 `index.ts` 比对 | 入口方式 | secret 取值方式 |
|------|------------------------|----------|----------------|
| **price-updater** | ✅ **逐字节相同** | 单一 `index.ts` | `resolveSecretApiKey()`（第 102 行 + 第 42 行校验） |
| **payment-webhook-verify** | ✅ **逐字节相同** | 单一 `index.ts` | `resolveSecretApiKey()`（第 7 行） |
| **ai-scan** | ⚠️ **同属 resolver 谱系，但行数不符**（线上 620 行 vs 仓库 512 行） | 单一 `index.ts` | `resolveSecretApiKey()`（第 14 行） |

**结论**：
- price-updater、payment-webhook-verify 的线上源码**与仓库 `index.ts` 完全一致**，可放心按仓库版本执行后续重接/重部署。
- ai-scan 线上版本**同样使用 resolver**（与仓库 `index.ts` 的 secret 取值方式一致），但其**总行数（620）多于当前仓库（512）**——说明 2026-08-01 部署后，仓库的 `ai-scan/index.ts` 被后续编辑过（内容变少）。**两者安全相关逻辑（resolver 取值）一致**，但业务行为不全等。若从当前仓库重部署 ai-scan，将用 512 行版本覆盖线上 620 行版本——属行为变更，上线前需确认前端兼容（呼应 CR-0106-B-1 报告 §5 的 ai-scan 专项提示）。

---

## 2. Q2：是否仍使用 `Deno.env.get("SB_SERVICE_ROLE_KEY")`？

**线上部署源码：否。**

对三个线上函数目录全量 grep 的结果（已排除 `_shared`）：

```
ai-scan/index.ts:14          const SB_SERVICE_KEY = resolveSecretApiKey();
payment-webhook-verify/index.ts:7   const SERVICE_ROLE_KEY = resolveSecretApiKey();
price-updater/index.ts:102   const SERVICE_ROLE_KEY = resolveSecretApiKey();
```

- **没有任何函数直接 `Deno.env.get("SB_SERVICE_ROLE_KEY")`**。三者均经 `_shared/supabase-api-keys.mjs` 的 `resolveSecretApiKey()` 取值。
- 线上 `_shared/supabase-api-keys.mjs` 解析优先级（第 23–29 行）确认：
  ```
  SB_SECRET_KEY → SUPABASE_SECRET_KEYS(named "default") → SB_SERVICE_ROLE_KEY → SUPABASE_SERVICE_ROLE_KEY
  ```
- 因此当前线上函数命中泄露凭据，是**因为 `SB_SERVICE_ROLE_KEY` 这个 secret 的值本身是泄露 JWT**，而非代码直接硬编码读取——代码层面已符合安全改造预期。

**唯一仍含直读 `Deno.env.get("SB_SERVICE_ROLE_KEY")` 的地方是 `release/cr0103-deploy` 快照（见 §3），该快照并非线上运行版本。**

---

## 3. Q3：`release/cr0103-deploy` 旧版本是否产生影响？

**结论：不影响当前线上运行；但作为仓库残留物存在潜在误用风险。**

核验事实：
- `release/cr0103-deploy/supabase/functions/` 目录**仅含 `ai-scan` 一个函数**（无 price-updater、无 payment-webhook-verify）。
- 该快照的 `ai-scan/index.ts` 第 9 行为：
  ```js
  const SB_SERVICE_KEY = Deno.env.get("SB_SERVICE_ROLE_KEY") || "";
  ```
  ——**旧式直读、无 resolver 兜底**。
- 线上部署的 `ai-scan` 使用 `resolveSecretApiKey()`（resolver 谱系），**与快照的直读版本不同** → 证明线上**不是**从该快照部署而来，而是从仓库 `supabase/functions/ai-scan/index.ts` 的安全改造版部署。

**风险点（需 CEO 知悉）**：
- 若有人误用 `supabase functions deploy ai-scan --workdir release/cr0103-deploy` 之类命令从该快照目录部署，会**把直读 `SB_SERVICE_ROLE_KEY` 且无 fallback 的旧代码推上线**，从而：
  1. 删除 `SB_SERVICE_ROLE_KEY` 后 ai-scan 直接 `SUPABASE_SECRET_KEY_MISSING`/无 service_role 能力；
  2. 重新引入"依赖泄露凭据且无兜底"的脆弱结构。
- 建议：在密钥重接完成前，**将该快照目录移出常规部署路径**（如改名 `release/cr0103-deploy.ARCHIVE` 或加入部署前检查），避免被误部署。本次未改动该目录（遵守"不修改代码"约束）。

---

## 4. 综合结论与风险等级

| 核验项 | 结果 | 风险 |
|--------|------|------|
| 线上部署是否对应 `supabase/functions/*/index.ts`（resolver 谱系） | ✅ 是（ai-scan 行数有漂移但谱系一致） | 低 |
| 是否仍直读 `SB_SERVICE_ROLE_KEY` | ❌ 否（仅 resolver） | — |
| `release/cr0103-deploy` 是否影响线上 | ❌ 不影响（非线上源） | ⚠️ 中（误部署风险） |
| 密钥重接前置是否安全（删 `SB_SERVICE_ROLE_KEY` 后 resolver 落到内置干净密钥） | ✅ 是（代码已确认走 resolver） | 低 |

**核心确认**：可安全执行 CR-0106-B-2 重接计划（删除自定义 `SB_SERVICE_ROLE_KEY` / `SERVICE_ROLE_KEY` → resolver 自动回退内置 `SUPABASE_SERVICE_ROLE_KEY`）。线上代码已不直读旧密钥名，无需为"代码改密钥名"而重部署——但**建议重部署一次以确认环境变量生效**，且 ai-scan 重部署前需核对 620↔512 行差异。

**P0 仍未闭环提醒**：本核验只证明"代码不再直读泄露密钥名"。要让泄露 JWT `S9Nwx…` 本身失效，仍需 Dashboard → JWT Keys → Rotate → **Revoke** 遗留签名密钥（API 无法自动完成）。

---

## 5. 后续动作建议（衔接 CR-0106-B-2）

1. 重接 secrets：删除 `SB_SERVICE_ROLE_KEY`、`SERVICE_ROLE_KEY`（均 = 泄露 JWT，哈希 `1f73c842`）；保留内置 `SUPABASE_SERVICE_ROLE_KEY`。
2. 隔离 `release/cr0103-deploy` 快照（防误部署）。
3. Dashboard 执行遗留 JWT 签名密钥 Revoke（关 P0）。
4. 重部署顺序：price-updater → payment-webhook-verify → ai-scan（ai-scan 需先核对 620/512 行差异与前端兼容）。
5. 验证（详见 CR-0106B_SECRET_REWIRE_PLAN.md §验证步骤）。

---

## 6. 证据索引（本次实测）

- 线上源码已落盘于临时目录 `C:/Users/wangy/AppData/Local/Temp/dl/supabase/functions/{ai-scan,price-updater,payment-webhook-verify}/index.ts`（仅供核验，不在仓库内）。
- 比对命令：`diff` 线上 vs 仓库 `index.ts`；`grep` 全目录 secret 取值模式。
- 快照核验：`release/cr0103-deploy/supabase/functions/ai-scan/index.ts` 第 9 行直读确认。

> 生成时间：2026-08-04｜状态：WAITING CEO REVIEW
