# 钩子中间件

> 状态转移时自动触发工具校验 + 文件写入权限守卫

## 两个组件

### 1. 状态转移钩子

集成在 `state-engine.sh advance` 中。推进到某个状态前，自动运行该状态的门禁工具。

- **BLOCKING**（阻塞）— 工具校验不通过则拒绝推进
- **ADVISORY**（建议）— 工具校验不通过仅警告，不阻止

钩子定义在 [hooks.conf](hooks.conf) 中，按目标状态配置。

**触发时机：** `./harness/workflows/state-engine.sh advance {task-id}`

```
advance 执行流程：
1. 确定目标状态
2. 读取 hooks.conf 中该状态的所有钩子
3. 逐个执行（替换 {module} 为实际模块名）
4. BLOCKING 失败 → 拒绝推进
5. 全部通过 → 执行推进
```

**查看门禁：** `./harness/workflows/state-engine.sh gates {task-id}`

### 2. 文件写入守卫

`file-guard.sh` 检查指定角色是否有权写入指定路径。

**用法：**

```bash
./harness/hooks/file-guard.sh <角色> <文件路径> [文件路径...]
```

**权限规则：**

| 角色             | 允许写入                                                | 禁止写入                               |
|----------------|-----------------------------------------------------|------------------------------------|
| PM             | （不允许写文件）                                            | 所有                                 |
| ARCHITECT      | `roles.ARCHITECT` 配置的路径                         | 其他路径 |
| DEVELOPER      | `roles.DEVELOPER` 配置的路径                         | 其他路径 |
| TEST_DESIGNER  | `roles.TEST_DESIGNER` 配置的路径                     | 其他路径 |
| TEST_EXECUTOR  | `roles.TEST_EXECUTOR` 配置的路径                     | 其他路径 |
| TEST_VALIDATOR | `roles.TEST_VALIDATOR` 配置的路径                    | 其他路径 |
