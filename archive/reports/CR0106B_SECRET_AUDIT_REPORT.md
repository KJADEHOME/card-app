# CR-0106-B Secret Exposure Cleanup Report

- 任务：TASK-CR-0106-B
- 日期：2026-07-31（Asia/Shanghai）
- 范围：仓库凭据扫描、明文清理、环境变量占位
- 状态：CLEANUP COMPLETE / ROTATION REQUIRED / WAITING CEO REVIEW

## 1. 扫描范围

全仓库扫描：

- 源码；
- HTML/JS/TS/Python；
- .env 与 .env.local；
- 文档和报告；
- SQL 和测试；
- release 目录；
- service_role、SUPABASE_SERVICE_ROLE_KEY、JWT、anon key、API key、secret、private key 和常见 token 格式。

扫描输出只记录类型、文件、行号和 JWT role，不输出 secret 值。

## 2. Confirmed Secret Exposures

### P0 — Supabase service_role JWT

发现位置：

scripts/fetch-tcgdex-prices.js 原第 10 行。

确认：

- 是完整 JWT；
- 解码 role=service_role；
- 项目 ref=xybpcsmjjcnkjwfsuder；
- 具有绕过 RLS 的高权限风险。

清理：

- 删除硬编码 JWT；
- 改为 process.env.SUPABASE_SERVICE_ROLE_KEY；
- Supabase URL 改为 process.env.SUPABASE_URL；
- 脚本启动时缺少变量会 fail closed。

轮换：YES — IMMEDIATE。

仅删除当前工作树明文不能撤销已经复制、提交、缓存或记录的 token。

### P0 — Moonshot/OpenAI-style API key

发现位置：

PRODUCTION_AUDIT_REPORT.html 原第 108 行。

确认：

- 报告中包含完整 sk-... 格式 API key；
- 文本说明该值曾作为 Moonshot fallback secret。

清理：

- 完整值替换为 [REDACTED_ROTATION_REQUIRED]；
- 报告结构和风险说明保留。

轮换：YES — IMMEDIATE。

## 3. Environment Files

.env.local 存在且包含本地 Clerk 配置变量，包括 secret 变量。

处理：

- 未读取或记录其值；
- 未删除正确存放在本地环境文件中的 secret；
- .env.local 已被 .gitignore 的 .env.* 规则覆盖；
- .env.example 通过例外规则允许跟踪。

新增 .env.example：

SUPABASE_URL=https://YOUR_PROJECT_REF.supabase.co
SUPABASE_SERVICE_ROLE_KEY=YOUR_SECRET
MOONSHOT_API_KEY=YOUR_SECRET

占位文件不包含真实凭据。

## 4. .gitignore

最终确认包含：

- .env
- .env.local
- .env.*
- !.env.example
- *.secret
- server/.env
- server/.env.local

这满足任务要求并继续允许提交安全的 .env.example。

## 5. Public Anon/Publishable Keys

复扫仍发现：

- home.html、points.html：legacy JWT，role=anon；
- 多个前端页面：sb_publishable_... key。

判定：

- anon/publishable key 按 Supabase 浏览器模型不是 service-role secret；
- 保留这些客户端配置不等于允许绕过 RLS；
- 其安全性依赖远程 RLS/ACL 正确配置；
- 远程 RLS 尚未在本任务验证，因此记录为 P1 configuration dependency，不作为“secret 泄露”删除。

报告不重复记录完整 key 值。

## 6. 清理后复扫

高风险模式复扫结果：

- service_role JWT：0。
- Supabase PAT sbp_：0。
- Google API key AIza...：0。
- sk-... API key：0。
- PEM private key：0。
- .env.example 中只有 YOUR_SECRET 占位。
- service-role 代码引用均为环境变量读取或权限设计文本。

PASS — 当前工作树未再发现已知模式的硬编码高权限 secret。

## 7. Rotation 与响应要求

必须轮换：

1. Supabase service-role secret：YES / P0 / IMMEDIATE。
2. Moonshot API key：YES / P0 / IMMEDIATE。

建议响应：

- 在提供商控制台吊销旧值并创建新值；
- 更新受控部署 secret，不写回仓库；
- 检查 Git history、远程分支、release 包、CI artifacts、日志和聊天复制；
- 审计旧 service-role token 使用记录；
- 轮换后执行只读验证；
- 若旧 JWT 采用长期项目签名密钥生成，应按 Supabase 当前密钥机制评估是否需要更广泛的 JWT secret/key rotation。

本任务没有权限执行外部 key rotation，状态为 ROTATION REQUIRED，而不是 ROTATED。

## 8. 文件变更

- scripts/fetch-tcgdex-prices.js：service-role JWT → 环境变量。
- PRODUCTION_AUDIT_REPORT.html：完整 API key → 脱敏标记。
- .env.example：新增安全占位。
- .gitignore：新增 *.secret。

没有修改支付、订单、Marketplace、AI 业务流程或数据库逻辑。

## 9. 限制

- secret scan 是模式扫描，不能证明从未有其他编码/分片凭据。
- 未清理 Git 历史；这样做会重写历史，超出本任务授权。
- 未调用 Supabase/Moonshot 管理 API。
- 未部署。
- 未 commit。
- 未 push。

最终状态：REPOSITORY PLAINTEXT CLEANUP PASS / KEY ROTATION REQUIRED / WAITING CEO REVIEW