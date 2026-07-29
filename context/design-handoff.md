# 设计交接模板

> 架构师完成设计后，使用此模板向开发工程师交接

## 填写说明

架构师在 `harness/runtime/context/{TASK-ID}-design-handoff.md` 中按以下格式填写。

---

## 模板

````markdown
# 设计交接: {TASK-ID}

## 任务信息
- 模块：{module}
- 关联 Case：{case}
- 设计文档：`{paths.design}/{module}/design.md`

## 设计要点

### 核心接口
| 层 | 接口 | 方法签名 | 说明 |
|----|------|---------|------|
| Facade | {ClassName} | {method(params): ReturnType} | {desc} |
| Service | {ClassName} | {method(params): ReturnType} | {desc} |
| DAO | {ClassName} | {method(params): ReturnType} | {desc} |

### 数据模型
| 表名 | 操作 | 关键字段 |
|------|------|---------|
| {table} | 新增/复用 | {fields} |

### 外部依赖
| 依赖 | 类型 | 用途 | 异常策略 |
|------|------|------|---------|
| {service} | RPC/HTTP/数据库/缓存/消息/其他 | {desc} | {重试/补偿/降级/失败} |

## 关键决策
| 决策 | 原因 | 来源 |
|------|------|------|
| {决策内容} | {为什么这样设计} | {知识库引用} |

## 注意事项
- {架构师提醒开发注意的点，如幂等处理、并发控制、边界条件}
- {...}

## 已创建的分包
```

{module}/
├── domain/
│ ├── entity/{...java}
│ ├── service/{...java}
│ └── dao/{...java}
├── infrastructure/
│ └── ...
├── application/
│ └── ...
└── userinterface/
└── ...

```

## 知识引用
- {列出本次设计引用的所有知识库文件和章节}
- 参考 `{paths.knowledge}/index.md` 查找对应模块的知识文件

## Spec 对照清单（PM 审查用）
> 此节由架构师填写，PM 在 DESIGN_REVIEW 阶段逐项确认

| 检查项 | 对应 spec 章节 | 确认结果 |
|--------|---------------|---------|
| 业务规则与 spec 一致 | 3.X | ✅/❌ |
| 接口设计符合 spec | 4.X | ✅/❌ |
| 表结构变更与 spec 一致 | 5.X | ✅/❌ |
| 安全设计符合要求 | 6.X | ✅/❌ |
| 缓存策略与 spec 一致 | 7.X | ✅/❌ |
````
