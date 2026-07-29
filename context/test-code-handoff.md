# 测试代码交接模板

> 测试执行者完成测试代码后，使用此模板向测试验收者交接

## 填写说明

测试执行者在 `harness/runtime/context/{TASK-ID}-test-code-handoff.md` 中按以下格式填写。

---

## 模板

```
# 测试代码交接: {TASK-ID}

## 任务信息
- 模块：{module}
- 测试计划：`{paths.test_plans}/{module}-test-plan.md`
- 测试代码目录：`{paths.test_roots}` 下的实际位置

## 契约翻译对照表

| 契约编号 | 测试方法 | THEN 行数 | 断言数 | 状态 |
|---------|---------|----------|--------|------|
| CONTRACT-001 | contract_001_{简述} | {n} | {n} | ✅ 完整翻译 |
| CONTRACT-002 | contract_002_{简述} | {n} | {n} | ✅ 完整翻译 |
| ... | ... | ... | ... | ... |

断言数 = THEN 行数 → 翻译完整

## 运行命令

{commands.test}

## 断言校验

./harness/tools/assertion-check.sh {TASK-ID} {module}

{粘贴校验输出}

## 已知问题
- {如有编译警告、需要 Mock 的特殊配置、或其他测试验收者需要注意的点}
- {...}
```
