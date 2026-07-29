# 测试计划交接模板

> 测试设计者完成契约后，使用此模板向测试执行者交接

## 填写说明

测试设计者在 `harness/runtime/context/{TASK-ID}-test-plan-handoff.md` 中按以下格式填写。

---

## 模板

```
# 测试计划交接: {TASK-ID}

## 任务信息
- 模块：{module}
- 测试计划：`{paths.test_plans}/{module}-test-plan.md`
- 契约数量：{N}
- 契约回检：✅ 通过 / ⚠️ 有修改（修改内容见测试计划）

## 契约概要

| 契约编号 | 名称 | GIVEN 摘要 | THEN 行数 |
|---------|------|-----------|----------|
| CONTRACT-001 | {name} | {简要} | {n} |
| CONTRACT-002 | {name} | {简要} | {n} |
| ... | ... | ... | ... |

## 测试代码规范

### 测试类放置
- 测试目录/命名空间：`{paths.test_roots}` 下的实际位置
- 文件：{project-specific test file}

### 命名规范
- 方法名：contract_{编号}_{简述}
- 示例：contract_001_retailNormalScoringMedTier

### Mock 对象清单
| Bean | 类型 | Mock 原因 |
|------|------|---------|
| {dependency} | RPC/HTTP/数据库/缓存/消息/其他 | {为什么需要 Mock/Stub/Fake} |

### 断言注释规则
每个断言上方必须写：
// THEN: {契约 THEN 部分的原文}

## 覆盖率矩阵

{从 ./harness/tools/coverage-matrix.sh {module} 输出中复制}

## 测试设计者的额外说明
- {如有特殊说明，如某些契约的 THEN 值需要从伪代码推导}
- {...}
```
