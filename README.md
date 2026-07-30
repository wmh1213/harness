# Harness

Harness 是一个面向 AI 编码智能体的项目无关开发工作流框架。它组合了显式角色、状态机、结构化交接、可配置质量门禁、项目知识库以及可审计的任务历史。

它本身不启动智能体。你的 AI 编码环境执行具体工作，Harness 控制工作流并验证各阶段的产出。

## 提供的功能

- 包含 13 个状态的交付生命周期，带有两条明确的回退路径。
- 独立的架构设计、实现、测试设计、测试执行和验收职责。
- JSON 任务清单和 Markdown 交接文档。
- 阻塞性和咨询性 Shell 门禁。
- 可配置的项目路径、命令、角色权限和架构规则。
- 可复用的项目知识库和经验沉淀循环。

## 安装

在此工具仓库中执行：

```bash
./bin/harness install /path/to/project my-project
```

安装器会创建：

- `/path/to/project/harness/` — 工作流实现和项目数据。
- `/path/to/project/harness.config.json` — 项目专属配置。

安装是非破坏性的：已有的知识库、运行时清单、测试计划、测试报告、经验记录和配置都会被保留。

## 配置

查看 `harness.config.json`：

```json
{
  "schema_version": 1,
  "project": {
    "name": "my-project"
  },
  "paths": {
    "design": "docs/design",
    "source_roots": ["src/main"],
    "test_roots": ["src/test"],
    "test_plans": "harness/test-plans",
    "test_reports": "harness/test-reports",
    "knowledge": "harness/knowledge"
  },
  "commands": {
    "compile": "./gradlew compileJava",
    "test_compile": "./gradlew compileTestJava",
    "test": "./gradlew test",
    "build": "./gradlew build"
  }
}
```

通过修改这些值，支持 Java、JavaScript、Python、Go、Rust、monorepo 等多种项目布局。命令可以为空。

运行诊断：

```bash
./harness/bin/harness check
./harness/bin/harness config show
./harness/bin/harness config get commands.test
```

## 使用

```bash
# 创建任务
./harness/bin/harness init TASK-001 payments "让 capture 操作幂等"

# 查看状态和当前门禁
./harness/bin/harness status TASK-001
./harness/bin/harness gates TASK-001

# 在推进前注册当前阶段的产出
./harness/bin/harness artifacts TASK-001 \
  harness/runtime/context/TASK-001-design-handoff.md

# 门禁通过后推进
./harness/bin/harness advance TASK-001 --notes "设计已完成并评审通过"

# 获取下一角色的上下文
./harness/bin/harness context TASK-001
```

## 生命周期

```text
REQUIREMENTS → DESIGN → DESIGN_REVIEW → CODE → CODE_REVIEW
→ TEST_PLAN → CONTRACT_REVIEW → TEST_CODE → TEST_VALIDATION → DONE
```

允许的回退路径：

```text
CONTRACT_REVIEW → TEST_PLAN
TEST_VALIDATION → DEFECT_ANALYSIS → DEFECT_CONFIRM
→ DEFECT_FIX → TEST_VALIDATION
```

参见 [agents/README.md](agents/README.md)、
[workflows/state-machine.md](workflows/state-machine.md) 和
[context/README.md](context/README.md)。

## 默认门禁

可移植的默认配置文件检查：

- 相关知识可被发现。
- 设计文档具有最低限度的结构和可追溯性。
- 配置的架构根路径避免禁止的依赖。
- 结果契约完整且可追溯。
- 边界覆盖可见。
- 已批准的契约具有可执行的测试和断言。

编辑 `harness/hooks/hooks.conf`，或将 `paths.hooks` 指向其他文件，以添加项目专属检查。

## 项目专属配置文件

专业化检查应作为可选配置文件提供，而非硬编码在核心逻辑中。你可以按团队或项目类型组织门禁规则，按需启用：

```bash
# 列出可用的配置文件
./bin/harness profile list

# 将某个配置文件应用到目标项目
./bin/harness profile apply <profile-name> /path/to/compatible-project
```

例如，可以为不同技术栈（Java / Python / Go）或不同业务领域准备各自的预设门禁配置，团队只需选择合适的配置文件应用到项目中即可。

## 环境要求

- Bash 3.2 或更高版本。
- Python 3，用于 JSON 处理。
- 标准 Unix 工具，如 `find`、`grep`、`sed` 和 `sort`。
