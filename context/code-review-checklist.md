# CODE_REVIEW 人工检视清单

> 人工 review 不再泛泛看代码，而是按"事故类型"逐项打勾。
> 每个维度有明确的检查项和判定标准。

---

## 维度 1：接口完整性

| 检查项 | 判定标准 | 状态 |
|--------|---------|------|
| Spec 里每个端点都有 Controller 暴露 | `endpoint-coverage-check.sh` PASS | ☐ |
| 每个 Controller 方法有 `@MethodLog` | grep 确认 | ☐ |
| Request/Response DTO 与 Spec 一致 | 字段名、类型、必填对齐 | ☐ |
| 权限注解正确 | 用户接口 `AuthClientContext.getUserId()`，Webhook `@PublicApi` | ☐ |

## 维度 2：业务规则可追溯

| 检查项 | 判定标准 | 状态 |
|--------|---------|------|
| 每个关键 if/else/switch 能追溯到 Spec 章节 | 伪代码映射表完整 | ☐ |
| Spec 枚举值与 Java enum 完全一致 | `enum-alignment-check.sh` PASS | ☐ |
| 无硬编码字符串替代枚举引用 | `enum-alignment-check.sh` 硬编码检查 | ☐ |

## 维度 3：副作用完整性

| 检查项 | 判定标准 | 状态 |
|--------|---------|------|
| 流程动作不只返回状态 | 还要检查字段更新、任务创建、事件发送 | ☐ |
| 状态转移动作表覆盖所有转换 | `state-transition-check.sh` PASS | ☐ |
| 每个写操作有幂等键 | 状态转移动作表中幂等键列非空 | ☐ |
| `dao.update() 调用检查 | ☐ |

## 维度 4：一致性链路

| 检查项 | 判定标准 | 状态 |
|--------|---------|------|
| DDL → DO → Entity → Converter 全链路一致 | `schema-alignment-check.sh` PASS | ☐ |
| 无孤儿字段（DO 有但 DDL 无，且无 "not in DB" 注释） | 检查报告无异常 | ☐ |
| MapStruct Converter 双向映射完整 | toEntity + toDO 方法均存在 | ☐ |
| DO 字段类型与 DDL 列类型匹配 | varchar vs String, int vs Integer | ☐ |

## 维度 5：幂等与重试

| 检查项 | 判定标准 | 状态 |
|--------|---------|------|
| 写接口有应用层幂等 | existsByX 检查或 Redis 锁 | ☐ |
| DB 层有唯一约束兜底 | DDL UNIQUE KEY | ☐ |
| RPC callback / Webhook 处理重复调用安全 | 相同 requestId 不产生重复副作用 | ☐ |
| 消息消费者处理重投递 | 幂等消费或去重 | ☐ |

## 维度 6：部署可用性

| 检查项 | 判定标准 | 状态 |
|--------|---------|------|
| 所有 @Value 配置已入部署文档 | `config-checklist-generator.sh` 清单完整 | ☐ |
| 网关路由已注册 | service_api_config INSERT SQL 已写 | ☐ |
| 消息 topic/queue 已声明 | 对应资源在部署环境已创建 | ☐ |
| Redis key 命名规范 | 按模块前缀隔离（如 `corporate:status:`） | ☐ |
| Webhook secret 已配置 | Sumsub callback URL + secret 已注册 | ☐ |
| 无需额外口头补配置即可部署 | 配置清单全覆盖 | ☐ |

---

## 审查结论

- **通过维度**: __ / 6
- **遗留问题**:
  1. ...
  2. ...
- **审查人**: ________
- **日期**: ________
