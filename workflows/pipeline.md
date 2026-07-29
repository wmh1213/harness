# Pipeline 总控模板

> 一条 prompt 驱动完整的 Harness 流程 —— 复制到支持 Agent/任务委派的 AI 开发环境即可启动

## 使用方法

1. 先初始化任务：
```bash
./harness/workflows/state-engine.sh init TASK-001 {模块} "{任务标题}" "{Case}"
```

2. 复制下方的 prompt，替换 `{变量}` 后交给当前 AI 开发环境

---

## Pipeline Prompt

```
你是 `{project.name}` Harness 的 PM。请阅读 harness/agents/pm.md 了解你的完整职责。
项目名、路径、命令和可选 Skill 从 harness.config.json 读取。

现在执行任务 TASK-001（{模块}模块 — {任务描述}）。

按以下流程自动调度，每个阶段用 Agent 工具启动对应角色。每个 Agent 完成后：
1. 检查门禁：运行 ./harness/workflows/state-engine.sh advance TASK-001
2. 如果门禁拦截，将错误反馈给该 Agent 修复，直到通过
3. 通过后运行 ./harness/workflows/state-engine.sh context TASK-001 获取交接信息
4. 用交接信息启动下一个 Agent

调度顺序（严格按此执行）：

### 阶段 1：架构师 — 系统设计
用 Agent 工具启动，prompt 内容：
  "阅读 harness/agents/architect.md，你是 {project.name} 的架构师。
   任务：为 {模块} 模块做系统设计（{任务描述}）。
   模块：{模块}，关联 Case：{Case}。
   完成后填写交接文档 harness/runtime/context/TASK-001-design-handoff.md（按 harness/context/design-handoff.md 模板）。"

### 阶段 2：开发 — 代码实现
advance 后用 Agent 工具启动，prompt 内容：
  "阅读 harness/agents/developer.md，你是 {project.name} 的开发工程师。
   任务：实现 {模块} 模块。
   先阅读交接文档：harness/runtime/context/TASK-001-design-handoff.md
   使用当前 AI/开发环境的 worktree 功能或 git worktree 进入独立工作目录。
   运行 ./harness/bin/harness config show，并核对当前分支、工作目录和构建工具。
   完成后填写交接文档 harness/runtime/context/TASK-001-code-handoff.md（按 harness/context/code-handoff.md 模板）。"

### 阶段 3：测试设计者 — 编写契约
advance 后用 Agent 工具启动，prompt 内容：
  "阅读 harness/agents/test-designer.md，你是 {project.name} 的测试设计者。
   任务：为 {模块} 模块编写结果契约。
   先阅读交接文档：harness/runtime/context/TASK-001-code-handoff.md
   完成后填写交接文档 harness/runtime/context/TASK-001-test-plan-handoff.md（按 harness/context/test-plan-handoff.md 模板）。"

### 阶段 4：架构师 — 契约回检
advance 后用 Agent 工具启动，prompt 内容：
  "阅读 harness/agents/architect.md 第6步（测试契约回检）。
   任务：回检 {模块} 模块的测试契约与业务规则一致性。
   运行 ./harness/tools/trace-check.sh {模块}，逐条判定契约 THEN 与知识库原文是否语义一致。
   如果有不通过的契约，运行 ./harness/workflows/state-engine.sh reject TASK-001 '回检不通过原因'，
   然后重新启动测试设计者修改。"

### 阶段 5：测试执行者 — 编写测试代码
advance 后用 Agent 工具启动，prompt 内容：
  "阅读 harness/agents/test-executor.md，你是 {project.name} 的测试执行者。
   任务：将 {模块} 模块的结果契约翻译为测试代码。
   先阅读交接文档：harness/runtime/context/TASK-001-test-plan-handoff.md
   完成后填写交接文档 harness/runtime/context/TASK-001-test-code-handoff.md（按 harness/context/test-code-handoff.md 模板）。"

### 阶段 6：测试验收者 — 执行验收
advance 后用 Agent 工具启动，prompt 内容：
  "阅读 harness/agents/test-validator.md，你是 {project.name} 的测试验收者。
   任务：验收 {模块} 模块的测试。
   先阅读交接文档：harness/runtime/context/TASK-001-test-code-handoff.md
   逐条判定每条契约是 HONORED / VIOLATED / ERROR / MISSING。
   完成后填写交接文档 harness/runtime/context/TASK-001-validation-handoff.md（按 harness/context/validation-handoff.md 模板）。
   如果有 VIOLATED，运行 ./harness/workflows/state-engine.sh reject TASK-001 '不通过原因'。"

### 如果有回退（缺陷流程）
reject 后用 Agent 工具启动开发：
  "阅读 harness/agents/developer.md 第5步（缺陷处理）。
   任务：分析并修复 {模块} 模块的缺陷。
   不通过详情见：harness/runtime/context/TASK-001-validation-handoff.md
   填写错误原因后等待架构师确认。"

### 完成后
1. 运行 ./harness/feedback/feedback-collect.sh collect TASK-001
2. 清理本任务创建的独立 worktree（如有）
3. 向用户汇报完成

每个阶段严格等待上一个阶段 advance 成功后才启动下一个。
门禁拦截时让当前 Agent 修复，不要跳过。
```

---

## 快速示例

以 Payments 支付模块为例：

1. 初始化：
```bash
./harness/workflows/state-engine.sh init TASK-001 payments "支付幂等模块" "Payment Capture"
# 使用当前环境的 worktree 功能或 git worktree 创建独立开发目录
```

2. 复制上面的 Pipeline Prompt，把变量替换为：
- `{模块}` → `payments`
- `{任务描述}` → `支付捕获幂等处理，包括重复请求、并发请求和失败补偿`
- `{Case}` → `Payment Capture`

3. 交给当前 AI 开发环境，等待全流程完成
