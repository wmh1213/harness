#!/bin/bash
# task-from-doc.sh — 从 markdown 任务清单创建 state-engine 任务
#
# 桥接两套体系：文档定义任务 (TASK-CORP-xxx) → harness 状态机管理
#
# 用法：
#   ./task-from-doc.sh init <doc-path> <task-id>
#   ./task-from-doc.sh status <doc-path>
#
# 示例：
#   ./task-from-doc.sh init doc/clientuser-dev-tasks.md TASK-CORP-003
#
# 效果：
#   1. 解析 doc 中 TASK-CORP-xxx 的 module/title
#   2. 调用 state-engine.sh init 创建 task manifest
#   3. 从任务描述生成 design-handoff 草稿
#   4. 更新 doc 追加状态追踪表

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
HARNESS_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
PROJECT_ROOT="$(cd "${HARNESS_DIR}/.." && pwd)"
STATE_ENGINE="${HARNESS_DIR}/workflows/state-engine.sh"
CONTEXT_DIR="${HARNESS_DIR}/runtime/context"
TASKS_DIR="${HARNESS_DIR}/runtime/tasks"

# ── 解析函数：委托给 Python ──

extract_task_meta() {
  local doc_path="$1"
  local task_id="$2"
  local harness_id="$3"

  python3 - "$doc_path" "$task_id" "$harness_id" << 'PYEOF'
import json, re, sys

doc_path = sys.argv[1]
task_id = sys.argv[2]
harness_id = sys.argv[3]

with open(doc_path, encoding='utf-8') as f:
    content = f.read()

# 找到任务 section：从 ### TASK-CORP-XXX： 到下一个 ### 或文件尾
pattern = r'^### ' + re.escape(task_id) + r'[：:](.+?)(?=\n^### TASK-CORP-|\Z)'
match = re.search(pattern, content, re.MULTILINE | re.DOTALL)
if not match:
    print(json.dumps({"error": f"在 {doc_path} 中未找到 {task_id}"}, ensure_ascii=False))
    sys.exit(1)

section = match.group(0)
body = match.group(1)

# 提取标题行
title_line = re.search(rf'^### {re.escape(task_id)}[：:]\s*(.*)', section, re.MULTILINE)
title = title_line.group(1).strip() if title_line else ""

# 提取模块（从 **模块** 元数据或者从代码块内 "xxx模块" 提取）
module_match = re.search(r'\*\*模块\*\*[：:]\s*(\S+)', section)
if module_match:
    module = module_match.group(1).strip()
else:
    # 从任务描述中提取：TASK-CORP-002（corporate 模块 — ...）
    inline = re.search(rf'{re.escape(task_id)}（(\S+)\s*模块', section)
    module = inline.group(1).strip() if inline else "general"

# 提取目标
goal_match = re.search(r'\*\*目标\*\*[：:]\s*(.*)', section)
goal = goal_match.group(1).strip() if goal_match else ""

# 提取验收标准
acceptance = re.findall(r'^- \[[ x]\]\s*(.*)', body, re.MULTILINE)

# 提取依赖
deps_match = re.search(r'← 依赖\s+(\S+)', section)
deps = deps_match.group(1).strip() if deps_match else ""

# 提取任务内容提示（从 **任务内容** 到下一个 ** 或文件尾）
prompt_match = re.search(r'\*\*任务内容\*\*[：:]\s*(.+?)(?=\n\*\*|\Z)', body, re.DOTALL)
prompt = prompt_match.group(1).strip() if prompt_match else ""

result = {
    "task_id": task_id,
    "harness_id": harness_id,
    "module": module,
    "title": title,
    "goal": goal,
    "acceptance": acceptance,
    "deps": deps,
    "prompt": prompt
}
print(json.dumps(result, ensure_ascii=False, indent=2))
PYEOF
}

# ── 命令：init ──

cmd_init() {
  local doc_path="$1"
  local task_id="$2"

  if [ -z "$doc_path" ] || [ -z "$task_id" ]; then
    echo "用法: $0 init <doc-path> <task-id>"
    echo "示例: $0 init doc/clientuser-dev-tasks.md TASK-CORP-003"
    exit 1
  fi

  # harness_id 如 TASK-CORP-003 → CORP003
  local harness_id
  harness_id=$(echo "$task_id" | sed 's/TASK-//;s/-//')

  # 解析
  echo "📖 解析任务: ${task_id}..."
  local meta
  meta=$(extract_task_meta "$doc_path" "$task_id" "$harness_id")

  local module
  module=$(echo "$meta" | python3 -c "import json,sys; print(json.load(sys.stdin).get('module','general'))")
  local title
  title=$(echo "$meta" | python3 -c "import json,sys; print(json.load(sys.stdin).get('title',''))")
  local goal
  goal=$(echo "$meta" | python3 -c "import json,sys; print(json.load(sys.stdin).get('goal',''))")

  echo "   模块: ${module}"
  echo "   标题: ${title}"
  echo "   目标: ${goal}"

  # 检查是否已存在
  if [ -f "${TASKS_DIR}/${harness_id}.json" ]; then
    echo "⚠️  任务 ${harness_id} 已存在，跳过 init"
    exit 1
  fi

  # 调用 state-engine.sh init
  echo ""
  echo "🚀 创建 state-engine 任务: ${harness_id}..."
  bash "$STATE_ENGINE" init "$harness_id" "$module" "${title}" "clientuser"

  # 记录来源
  bash "$STATE_ENGINE" log "$harness_id" "来源文档: ${doc_path} | 原始任务: ${task_id}"

  # 生成设计交接草稿
  echo ""
  echo "📝 生成设计交接草稿..."
  local handoff_file="${CONTEXT_DIR}/${harness_id}-design-handoff.md"

  # 把 meta 写入临时文件，避免 shell 内嵌传递
  echo "$meta" > "/tmp/${harness_id}-meta.json"

  python3 -c "
import json, sys

with open('/tmp/${harness_id}-meta.json') as f:
    meta = json.load(f)

harness_id = '${harness_id}'
doc_path = '${doc_path}'
task_id = '${task_id}'
handoff_file = '${handoff_file}'

lines = []
lines.append(f'# 设计交接: {harness_id}')
lines.append('')
lines.append('## 任务信息')
lines.append(f'- 来源文档: {doc_path}')
lines.append(f'- 原始任务: {task_id}')
lines.append(f'- 模块: {meta[\"module\"]}')
lines.append(f'- 标题: {meta[\"title\"]}')
lines.append('')
lines.append('## 目标')
lines.append(meta['goal'] if meta['goal'] else '（待补充）')
lines.append('')

if meta['acceptance']:
    lines.append('## 验收标准')
    for a in meta['acceptance']:
        lines.append(f'- {a}')
    lines.append('')

if meta['deps']:
    lines.append('## 依赖')
    lines.append(f'- 依赖其他任务: {meta[\"deps\"]}')
    lines.append('')

lines.append('## 知识引用（待架构师补充）')
lines.append('- doc/exio-clientuser-spec.md')
lines.append('')
lines.append('## Spec 对照清单（待架构师填写）')
lines.append('| 检查项 | 对应 spec 章节 | 确认结果 |')
lines.append('|--------|---------------|---------|')
lines.append('| 业务规则与 spec 一致 |  |  |')
lines.append('| 接口设计符合 spec |  |  |')
lines.append('| 表结构变更与 spec 一致 |  |  |')
lines.append('')

with open(handoff_file, 'w', encoding='utf-8') as f:
    f.write('\n'.join(lines))

print(f'   已写入: {handoff_file}')
"

  # 注册 artifact
  bash "$STATE_ENGINE" artifacts "$harness_id" "$handoff_file"

  # 生成测试计划交接草稿骨架
  echo ""
  echo "📝 生成测试计划交接草稿..."
  local test_plan_file="${CONTEXT_DIR}/${harness_id}-test-plan-handoff.md"

  python3 -c "
import json

with open('/tmp/${harness_id}-meta.json') as f:
    meta = json.load(f)

harness_id = '${harness_id}'
task_id = '${task_id}'
test_plan_file = '${test_plan_file}'

lines = []
lines.append(f'# 测试计划交接: {harness_id}')
lines.append('')
lines.append('## 任务信息')
lines.append(f'- 来源: {task_id}')
lines.append(f'- 模块: {meta[\"module\"]}')
lines.append(f'- 标题: {meta[\"title\"]}')
lines.append('')

if meta['acceptance']:
    lines.append('## 测试契约（待 Test Designer 补充）')
    for a in meta['acceptance']:
        lines.append(f'- [ ] {a}')
    lines.append('')

lines.append('## GIVEN / WHEN / THEN')
lines.append('（Test Designer 在此编写结构化测试契约）')
lines.append('')

with open(test_plan_file, 'w', encoding='utf-8') as f:
    f.write('\n'.join(lines))

print(f'   已写入: {test_plan_file}')
"

  bash "$STATE_ENGINE" artifacts "$harness_id" "$test_plan_file"

  # ── 更新文档状态追踪表 ──
  echo ""
  echo "📌 更新文档状态..."
  local rel_path
  rel_path=$(python3 -c "import os; print(os.path.relpath('${TASKS_DIR}/${harness_id}.json', start='${PROJECT_ROOT}'))")

  # 如果还没有状态追踪表，追加
  if ! grep -q "任务状态追踪" "$doc_path"; then
    cat >> "$doc_path" << ENDSTATUS

---

## 任务状态追踪

> 由 task-from-doc.sh 自动维护，与 state-engine task manifest 同步。

| 任务 | 状态 | Harness 链接 |
|-----|------|-------------|
ENDSTATUS
  fi

  # 追加状态行（如已存在则跳过）
  local status_line="| ${task_id} | 🚧 开发中 | [${harness_id}](${rel_path}) |"
  if grep -q "^| ${task_id} " "$doc_path"; then
    # 已有该任务的记录，更新
    sed -i.bak "s|^| ${task_id} |.*|${status_line}|" "$doc_path" && rm -f "${doc_path}.bak"
  else
    echo "$status_line" >> "$doc_path"
  fi

  echo ""
  echo "✅ 完成！${task_id} 已接入 harness 状态机"
  echo "   查看状态: bash ${STATE_ENGINE} status ${harness_id}"
  echo "   推进阶段: bash ${STATE_ENGINE} advance ${harness_id} --notes '...'"
  echo "   查看门禁: bash ${STATE_ENGINE} gates ${harness_id}"
}

# ── 命令：status ──

cmd_status() {
  local doc_path="$1"

  if [ ! -f "$doc_path" ]; then
    echo "错误: 文档不存在 $doc_path"
    exit 1
  fi

  echo "# 任务状态总览: $(basename "$doc_path")"
  echo ""

  # 提取所有 TASK-CORP-xxx
  local task_ids
  task_ids=$(grep -oE "^### TASK-CORP-[0-9]+" "$doc_path" | sed 's/^### //')

  if [ -z "$task_ids" ]; then
    echo "（未找到 TASK-CORP-xxx 任务定义）"
    exit 0
  fi

  echo "| 任务 | Harness ID | 状态 | 阶段 |"
  echo "|------|-----------|------|------|"

  for tid in $task_ids; do
    local hid
    hid=$(echo "$tid" | sed 's/TASK-//;s/-//')
    local tfile="${TASKS_DIR}/${hid}.json"

    if [ -f "$tfile" ]; then
      local stage
      stage=$(python3 -c "import json; print(json.load(open('$tfile')).get('current_stage','?'))")
      echo "| ${tid} | ${hid} | ✅ harness 管理 | ${stage} |"
    else
      echo "| ${tid} | - | ⏹ 文档定义 | 未初始化 |"
    fi
  done

  echo ""
  echo "初始化任务: ./task-from-doc.sh init ${doc_path} TASK-CORP-xxx"
}

# ── 主入口 ──

cmd="$1"
shift || true

case "$cmd" in
  init)
    cmd_init "$@"
    ;;
  status)
    cmd_status "$@"
    ;;
  *)
    echo "task-from-doc.sh — 从 markdown 任务清单创建 harness 任务"
    echo ""
    echo "用法:"
    echo "  $0 init <doc-path> <task-id>    初始化任务到 harness"
    echo "  $0 status <doc-path>            查看文档中所有任务的状态"
    echo ""
    echo "示例:"
    echo "  $0 init doc/clientuser-dev-tasks.md TASK-CORP-003"
    echo "  $0 status doc/clientuser-dev-tasks.md"
    ;;
esac
