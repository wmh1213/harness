# 上下文管理系统

> Agent 间结构化交接 —— 每次阶段转移时自动生成上下文摘要，确保下游 Agent 获得完整信息

## 核心理念

每个 Agent 完成任务时，不是简单"通知 PM"，而是产出一个**结构化的交接文档**（handoff）。下一个 Agent 启动时，通过
`state-engine.sh context {task-id}` 获取上下文摘要，并阅读对应的交接模板。

## 交接流程

```
架构师完成 ──> 生成 design-handoff     ──> 开发阅读后开始编码
开发完成   ──> 生成 code-handoff       ──> 测试设计者阅读后开始写契约
测试设计者 ──> 生成 test-plan-handoff  ──> 测试执行者阅读后开始写测试代码
测试执行者 ──> 生成 test-code-handoff  ──> 测试验收者阅读后开始验收
测试验收者 ──> 生成 validation-handoff ──> PM 阅读后决定推进/回退
```

## 交接模板

| 模板                                             | 转移阶段                          | 产出者   | 消费者   |
|------------------------------------------------|-------------------------------|-------|-------|
| [design-handoff.md](design-handoff.md)         | DESIGN → CODE                 | 架构师   | 开发    |
| [code-handoff.md](code-handoff.md)             | CODE_REVIEW → TEST_PLAN       | 开发    | 测试设计者 |
| [test-plan-handoff.md](test-plan-handoff.md)   | CONTRACT_REVIEW → TEST_CODE   | 测试设计者 | 测试执行者 |
| [test-code-handoff.md](test-code-handoff.md)   | TEST_CODE → TEST_VALIDATION   | 测试执行者 | 测试验收者 |
| [validation-handoff.md](validation-handoff.md) | TEST_VALIDATION → DONE/DEFECT | 测试验收者 | PM    |

## 使用方式

### Agent 完成任务时

1. 按 `harness/context/{对应模板}` 的格式填写交接文档
2. 将交接文档保存到 `harness/runtime/context/{task-id}-{stage}-handoff.md`
3. 运行 `./harness/workflows/state-engine.sh artifacts {task-id} {交接文档路径}`
4. 运行 `./harness/workflows/state-engine.sh advance {task-id} --notes "{完成摘要}"`

### PM 启动下游 Agent 时

1. 运行 `./harness/workflows/state-engine.sh context {task-id}` 获取上下文摘要
2. 将上下文摘要和对应模板传递给下游 Agent
3. 下游 Agent 先阅读上下文和模板，再开始工作

## 交接文档存储

```
harness/runtime/context/
├── TASK-001-design-handoff.md       # 架构师的设计交接
├── TASK-001-code-handoff.md         # 开发的代码交接
├── TASK-001-test-plan-handoff.md    # 测试设计者的计划交接
├── TASK-001-test-code-handoff.md    # 测试执行者的代码交接
└── TASK-001-validation-handoff.md   # 测试验收者的结论交接
```
