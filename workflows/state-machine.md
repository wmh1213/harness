# 状态机定义

> 开发流程的可执行状态机 —— 定义合法状态、转移规则和回退路径

## 状态转移图

```
                          正常路径
                          ═══════

REQUIREMENTS ──> DESIGN ──> DESIGN_REVIEW ──> CODE ──> CODE_REVIEW ──> TEST_PLAN ──> CONTRACT_REVIEW ──> TEST_CODE ──> TEST_VALIDATION ──> DONE
   [PM]         [架构师]       [PM]            [开发]     [架构师]         [测试设计者]      [架构师]            [测试执行者]    [测试验收者]          [PM]


                          回退路径
                          ═══════

CONTRACT_REVIEW ──[不通过]──> TEST_PLAN          契约回检不通过，测试设计者修改

TEST_VALIDATION ──[不通过]──> DEFECT_ANALYSIS    验收不通过，开发分析错误原因
DEFECT_ANALYSIS ──> DEFECT_CONFIRM               架构师 review 错误原因
DEFECT_CONFIRM ──> DEFECT_FIX                    开发执行修复
DEFECT_FIX ──> TEST_VALIDATION                   重新验收
```

## 状态定义

| 阶段        | ID                | 执行者    | 前置条件                                | 产出物        | 自动工具                                                |
|-----------|-------------------|--------|-------------------------------------|------------|-----------------------------------------------------|
| 需求规划      | `REQUIREMENTS`    | PM     | 用户需求                                | 任务看板       | -                                                   |
| 系统设计      | `DESIGN`          | 架构师    | REQUIREMENTS 完成                     | 设计文档+分包    | knowledge-loader, spec-scaffold, design-selfcheck   |
| 设计审查      | `DESIGN_REVIEW`   | PM（人工） | DESIGN 完成 + spec-alignment-check 通过 | 设计确认签字     | spec-alignment-check                                |
| 代码实现      | `CODE`            | 开发     | DESIGN 完成                           | 代码 commits | knowledge-loader, layer-guard                       |
| 代码 Review | `CODE_REVIEW`     | 架构师    | CODE 完成                             | Review 结论  | layer-guard                                         |
| 测试计划      | `TEST_PLAN`       | 测试设计者  | CODE_REVIEW 通过                      | 测试计划       | contract-validator, coverage-matrix, boundary-check |
| 契约回检      | `CONTRACT_REVIEW` | 架构师    | TEST_PLAN 完成                        | 回检结论       | trace-check                                         |
| 测试编码      | `TEST_CODE`       | 测试执行者  | CONTRACT_REVIEW 通过                  | 测试代码       | assertion-check                                     |
| 测试验收      | `TEST_VALIDATION` | 测试验收者  | TEST_CODE 完成                        | 合规报告       | contract-validator, assertion-check                 |
| 缺陷分析      | `DEFECT_ANALYSIS` | 开发     | TEST_VALIDATION 不通过                 | 错误原因       | -                                                   |
| 缺陷确认      | `DEFECT_CONFIRM`  | 架构师    | DEFECT_ANALYSIS 完成                  | 修复计划       | -                                                   |
| 缺陷修复      | `DEFECT_FIX`      | 开发     | DEFECT_CONFIRM 完成                   | 修复代码       | layer-guard                                         |
| 完成        | `DONE`            | PM     | TEST_VALIDATION 通过                  | 完成报告       | -                                                   |

## 合法转移表

| 当前状态            | 可转移到            | 转移条件                  | 执行命令      |
|-----------------|-----------------|-----------------------|-----------|
| REQUIREMENTS    | DESIGN          | 任务已拆解                 | `advance` |
| DESIGN          | DESIGN_REVIEW   | 设计完成+分包创建+自检通过        | `advance` |
| DESIGN_REVIEW   | CODE            | PM 人工确认设计正确+与 spec 一致 | `advance` |
| CODE            | CODE_REVIEW     | 代码编译通过                | `advance` |
| CODE_REVIEW     | TEST_PLAN       | Review 通过             | `advance` |
| TEST_PLAN       | CONTRACT_REVIEW | 契约格式校验通过              | `advance` |
| CONTRACT_REVIEW | TEST_CODE       | 契约回检通过                | `advance` |
| CONTRACT_REVIEW | TEST_PLAN       | 契约回检不通过               | `reject`  |
| TEST_CODE       | TEST_VALIDATION | 断言校验通过                | `advance` |
| TEST_VALIDATION | DONE            | 全部契约 HONORED          | `advance` |
| TEST_VALIDATION | DEFECT_ANALYSIS | 有契约 VIOLATED/MISSING  | `reject`  |
| DEFECT_ANALYSIS | DEFECT_CONFIRM  | 错误原因已填写               | `advance` |
| DEFECT_CONFIRM  | DEFECT_FIX      | 修复计划已确认               | `advance` |
| DEFECT_FIX      | TEST_VALIDATION | 修复代码编译通过              | `advance` |

## 真实依赖与单任务内并行（fork-join）

合法转移表定义的是**状态机 advance 的线性顺序**（引擎强制）。但各态的**真实数据依赖**并非全串行 —— 去掉人为串行后：

```
                          ┌─→ CODE ──────────→ CODE_REVIEW ─────────┐
    DESIGN_REVIEW ────────┤                                        ├──→ TEST_CODE → TEST_VALIDATION → DONE
                          └─→ TEST_PLAN ────→ CONTRACT_REVIEW ──────┘
```

依据：TEST_PLAN 的门禁 `contract-validator`、CONTRACT_REVIEW 前的 `trace-check` 都只读 `test-plan.md` + 知识库，**不读代码
**。故 TEST_PLAN 硬依赖是 DESIGN，CONTRACT_REVIEW 只依赖 TEST_PLAN。

PM 用「**产出并行 + advance 线性**」拿提速，**引擎不变**（详见 `harness/agents/pm.md` §3.0）：

| 并行点                           | 何时启动                | 收敛条件               |
|-------------------------------|---------------------|--------------------|
| CODE ∥ TEST_PLAN              | DESIGN_REVIEW 通过后   | 两份产出就绪             |
| CODE_REVIEW ∥ CONTRACT_REVIEW | 两份产出就绪后             | 两份 review 通过       |
| TEST_CODE（**不并行**）            | CONTRACT_REVIEW 通过后 | 独立串行，防契约 reject 返工 |

## 回退规则

只有两个允许的回退入口：

1. **契约回检不通过** — `CONTRACT_REVIEW → TEST_PLAN`
    - 原因：测试设计者的契约与知识库业务规则语义不一致
    - 处理：测试设计者修改后重新提交，重新进入 CONTRACT_REVIEW

2. **测试验收不通过** — `TEST_VALIDATION → DEFECT_ANALYSIS`
    - 原因：测试执行结果与契约 THEN 不匹配
    - 处理：开发分析→架构师确认→开发修复→重新验收

**禁止从其他状态回退。** 如果某个阶段产出有严重问题，需要 PM 重新评估任务。

## 上下文交接

每次状态转移时，`state-engine.sh context` 自动生成交接摘要。交接模板见 `harness/context/` 目录：

| 转移                            | 交接模板                                                      |
|-------------------------------|-----------------------------------------------------------|
| DESIGN → CODE                 | [design-handoff.md](../context/design-handoff.md)         |
| CODE_REVIEW → TEST_PLAN       | [code-handoff.md](../context/code-handoff.md)             |
| CONTRACT_REVIEW → TEST_CODE   | [test-plan-handoff.md](../context/test-plan-handoff.md)   |
| TEST_CODE → TEST_VALIDATION   | [test-code-handoff.md](../context/test-code-handoff.md)   |
| TEST_VALIDATION → DONE/DEFECT | [validation-handoff.md](../context/validation-handoff.md) |
