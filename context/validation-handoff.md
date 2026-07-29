# 验收结论交接模板

> 测试验收者完成验收后，使用此模板向 PM 交接

## 填写说明

测试验收者在 `harness/runtime/context/{TASK-ID}-validation-handoff.md` 中按以下格式填写。

---

## 模板

```
# 验收结论交接: {TASK-ID}

## 合规概要
- 总契约数：{N}
- HONORED：{N}
- VIOLATED：{N}
- ERROR：{N}
- MISSING：{N}
- **结论：✅ 通过 / ❌ 不通过**

## 验收报告
{paths.test_reports}/{module}-compliance-report.md

## 不通过项（如有）

| 契约 | THEN 行 | 预期值 | 实际值 | 差异说明 |
|------|---------|--------|--------|---------|
| CONTRACT-{n} | {THEN 行描述} | {预期} | {实际} | {差异} |

## 错误项（如有）

| 契约 | 错误类型 | 堆栈关键行 |
|------|---------|-----------|
| CONTRACT-{n} | {异常类型} | {类:行号} |

## PM 后续动作
- ✅ 通过 → 运行 advance 推进到 DONE
- ❌ 不通过 → 运行 reject 进入 DEFECT_ANALYSIS

## 重新验收范围（如有缺陷修复）
- 只需重新执行的契约：{列出契约编号}
- 全量重跑的触发条件：{修复涉及共享状态}
```
