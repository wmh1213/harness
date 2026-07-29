# CODE 阶段完成前必答清单

> 开发者在声明"实现完成"之前，必须逐项回答以下 7 个问题。
> 任何一项为"是"但未完成对应验证的，不得进入 CODE_REVIEW。

---

## 1. 是否新增/修改了 REST 端点？

- **如果是** → 在设计交接的「API 覆盖率表」中能找到对应行吗？
- **验证**：运行 `endpoint-coverage-check.sh` 确认 Spec 与 Controller 完全对账。
- **如果遗漏**：补充 Controller 路由 + Facade 方法 + Spec 表行。

## 2. 是否新增了写接口？

- **如果是** → 是否有应用层幂等检查（existsByX / Redis setNx）+ DB 唯一约束兜底？
- **验证**：检查代码中是否有 `if (existsByX(...)) return;` 或 Redis 锁 + DDL 中是否有 UNIQUE KEY。
- **如果遗漏**：补幂等检查 + DDL UK。

## 3. 是否新增了状态转换？

- **如果是** → 每个转换是否有副作用测试（不仅限于 nextStep 查询测试）？
- **验证**：
  - 在设计交接的「状态转移动作表」中找到对应行。
  - 测试代码中验证了字段更新、任务创建、事件发送等副作用。
- **如果遗漏**：补副作用测试用例。

## 4. 是否新增/修改了 DB 字段？

- **如果是** → DDL、DO、Entity、Converter、Mapper 五处是否一致？
- **验证**：运行 `schema-alignment-check.sh` 确认全链路对齐。
- **如果遗漏**：同步修改所有层，不要只改 Entity 忘了 DDL 或 DO。

## 5. 是否新增了枚举/常量？

- **如果是** → 枚举值是否完全来自 Spec？是否禁止自造同义词？
- **验证**：运行 `enum-alignment-check.sh` 确认 Spec 与 Java 对齐。
- **如果遗漏**：改为使用 Spec 定义的枚举值，或更新 Spec。

## 6. 是否读取了配置？

- **如果是** → 配置中心、网关、消息队列、缓存、Webhook 等依赖是否进入部署清单？
- **验证**：运行 `config-checklist-generator.sh` 生成配置清单，确认无遗漏。
- **如果遗漏**：补配置清单、路由/资源变更和配置键文档。

## 7. 是否从 Individual 复制到 Corporate？

- **如果是** → 是否提供了「差异映射表」，明确哪些字段不能复用？
- **验证**：
  - `字段归属检查`）。
  - `字段命名一致性。
  - 方法签名不同（Individual 用 `getNextStep`，Corporate 用 `getCorporateNextStep`）。
- **如果遗漏**：补差异映射表，修正复用时遗漏的硬编码 Individual 引用。

---

## 完成确认

- [ ] 以上 7 项均已检查
- [ ] 所有自动门禁脚本已通过
- [ ] 准备提交 CODE_REVIEW
