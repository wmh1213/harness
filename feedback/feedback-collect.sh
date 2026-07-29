#!/bin/bash
# feedback-collect.sh — 任务完成后收集反馈并更新知识库
#
# 使用者：PM（任务完成后）
# 使用时机：state-engine 到达 DONE 状态后
# 用法：./feedback-collect.sh <task-id> [--collect|--update-kb]
# 输出：反馈记录 + 知识库更新建议

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
HARNESS_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
PROJECT_ROOT="$(cd "${HARNESS_DIR}/.." && pwd)"
RUNTIME_DIR="${HARNESS_DIR}/runtime/tasks"
FEEDBACK_FILE="${HARNESS_DIR}/feedback/lessons-learned.md"

# ── 命令实现 ──

cmd_collect() {
  local task_id="$1"

  if [ -z "$task_id" ]; then
    echo "用法: $0 collect <task-id>"
    exit 1
  fi

  local file="${RUNTIME_DIR}/${task_id}.json"
  if [ ! -f "$file" ]; then
    echo "错误: 任务 ${task_id} 不存在"
    exit 1
  fi

  if ! command -v python3 &>/dev/null; then
    echo "错误: 需要 python3"
    exit 1
  fi

  # 从 manifest 提取任务信息
  local summary=$(python3 << PYEOF
import json
with open('${file}') as f:
    d = json.load(f)

print(f"模块: {d.get('module','')}")
print(f"标题: {d.get('title','')}")
print(f"Case: {d.get('case','-')}")

history = d.get('history', [])
issues = d.get('issues', [])

# 统计
completed = [h for h in history if h.get('status') == 'COMPLETED']
rejected = [h for h in history if h.get('status') == 'REJECTED']
defect_stages = [h for h in history if h.get('stage','').startswith('DEFECT')]

print(f"完成阶段数: {len(completed)}")
print(f"回退次数: {len(rejected)}")
print(f"缺陷修复次数: {len([h for h in defect_stages if h.get('stage') == 'DEFECT_FIX'])}")

# 回退详情
if rejected:
    print("回退详情:")
    for h in rejected:
        notes = h.get('notes', '')
        print(f"  {h['stage']} — {notes}")

# 问题详情
if issues:
    print("问题记录:")
    for iss in issues:
        if isinstance(iss, dict):
            print(f"  [{iss.get('stage','')}] {iss.get('reason','')}")
PYEOF
)

  local ts=$(date +"%Y-%m-%d %H:%M")
  local module=$(python3 -c "import json; print(json.load(open('${file}')).get('module',''))" 2>/dev/null)

  # 生成反馈条目
  local entry="
### [${ts}] [${task_id}] $(python3 -c "import json; print(json.load(open('${file}')).get('title',''))" 2>/dev/null)

**任务信息**:
$(echo "$summary" | sed 's/^/    /')

**做对了**:
- （PM 填写：哪些决策是正确的、流程哪里顺畅）

**踩了坑**:
- （PM 填写：遇到了什么问题、哪个环节卡住了、回退原因是什么）

**知识库更新建议**:
- （PM 填写：知识库是否需要补充或修正）
- （如有，列出需要更新的文件和章节）

**质量指标**:
$(echo "$summary" | grep -E "回退|缺陷|完成" | sed 's/^/    /')
"

  echo "$entry"

  echo ""
  echo "---
以上反馈条目已生成。PM 确认后写入 harness/feedback/lessons-learned.md。
用法: 将上述内容追加到 ${FEEDBACK_FILE} 末尾。"
}

cmd_update_kb() {
  echo "# 知识库更新检查"
  echo ""

  # 从 lessons-learned.md 中提取所有"知识库更新建议"
  if [ ! -f "$FEEDBACK_FILE" ]; then
    echo "反馈文件不存在: ${FEEDBACK_FILE}"
    exit 1
  fi

  local suggestions=$(grep -A5 "知识库更新建议" "$FEEDBACK_FILE" | grep -E "^-.*\S" || true)

  if [ -z "$suggestions" ]; then
    echo "暂无知识库更新建议。"
    exit 0
  fi

  echo "以下知识库更新建议需要人工确认后执行："
  echo ""
  echo "$suggestions"
  echo ""
  echo "知识库目录："
  echo "  领域知识: harness/knowledge/domain/"
  echo "  架构知识: harness/knowledge/architecture/"
  echo "  约束规则: harness/knowledge/constraints/"
  echo "  设计模式: harness/knowledge/patterns/"
  echo ""
  echo "更新流程："
  echo "  1. PM 确认建议内容"
  echo "  2. 对应角色（架构师/开发）更新知识文件"
  echo "  3. 更新 harness/knowledge/index.md（如有新文件）"
}

# ── 主入口 ──

cmd="$1"
shift || true

case "$cmd" in
  collect)
    cmd_collect "$@"
    ;;
  update-kb)
    cmd_update_kb
    ;;
  *)
    echo "Harness 反馈收集"
    echo ""
    echo "用法: $0 <command> <args>"
    echo ""
    echo "命令："
    echo "  collect <task-id>   生成任务反馈条目（追加到 lessons-learned.md）"
    echo "  update-kb           检查知识库更新建议"
    ;;
esac
