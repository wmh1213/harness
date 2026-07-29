#!/bin/bash
# state-engine.sh — Harness 开发流程状态机 CLI
#
# 使用者：PM（编排时），各 Agent（完成/查询时）
# 使用时机：任务生命周期管理
# 用法：./state-engine.sh <command> <args>
# 命令：init, status, advance, reject, recover, artifacts, context, log, gates

set -e

HARNESS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=../lib/config.sh
source "${HARNESS_DIR}/lib/config.sh"

RUNTIME_DIR="${HARNESS_DIR}/runtime"
TASKS_DIR="${RUNTIME_DIR}/tasks"
HOOKS_DIR="${HARNESS_DIR}/hooks"
TOOLS_DIR="${HARNESS_DIR}/tools"
HOOKS_CONF="$(harness_abs_path "$(harness_config_get "paths.hooks" "harness/hooks/hooks.conf")")"

# 状态转移定义（正常路径）
NEXT_STATE=(
  "REQUIREMENTS:DESIGN"
  "DESIGN:DESIGN_REVIEW"
  "DESIGN_REVIEW:CODE"
  "CODE:CODE_REVIEW"
  "CODE_REVIEW:TEST_PLAN"
  "TEST_PLAN:CONTRACT_REVIEW"
  "CONTRACT_REVIEW:TEST_CODE"
  "TEST_CODE:TEST_VALIDATION"
  "TEST_VALIDATION:DONE"
  "DEFECT_ANALYSIS:DEFECT_CONFIRM"
  "DEFECT_CONFIRM:DEFECT_FIX"
  "DEFECT_FIX:TEST_VALIDATION"
)

# 回退路径
REJECT_TRANSITIONS=(
  "CONTRACT_REVIEW:TEST_PLAN"
  "TEST_VALIDATION:DEFECT_ANALYSIS"
)

# 每个状态对应的执行者
STATE_AGENT=(
  "REQUIREMENTS:PM"
  "DESIGN:ARCHITECT"
  "DESIGN_REVIEW:PM"
  "CODE:DEVELOPER"
  "CODE_REVIEW:ARCHITECT"
  "TEST_PLAN:TEST_DESIGNER"
  "CONTRACT_REVIEW:ARCHITECT"
  "TEST_CODE:TEST_EXECUTOR"
  "TEST_VALIDATION:TEST_VALIDATOR"
  "DEFECT_ANALYSIS:DEVELOPER"
  "DEFECT_CONFIRM:ARCHITECT"
  "DEFECT_FIX:DEVELOPER"
  "DONE:PM"
)

# 每个状态对应的交接模板
STATE_HANDOFF=(
  "DESIGN:design-handoff.md"
  "CODE_REVIEW:code-handoff.md"
  "CONTRACT_REVIEW:test-plan-handoff.md"
  "TEST_CODE:test-code-handoff.md"
  "TEST_VALIDATION:validation-handoff.md"
)

# ── 辅助函数 ──

get_agent() {
  local stage="$1"
  for entry in "${STATE_AGENT[@]}"; do
    if [[ "$entry" == "${stage}:"* ]]; then
      echo "${entry#*:}"
      return
    fi
  done
  echo "UNKNOWN"
}

get_next_state() {
  local current="$1"
  for entry in "${NEXT_STATE[@]}"; do
    if [[ "$entry" == "${current}:"* ]]; then
      echo "${entry#*:}"
      return
    fi
  done
  echo ""
}

get_handoff_template() {
  local stage="$1"
  for entry in "${STATE_HANDOFF[@]}"; do
    if [[ "$entry" == "${stage}:"* ]]; then
      echo "${entry#*:}"
      return
    fi
  done
  echo ""
}

is_valid_reject() {
  local current="$1"
  for entry in "${REJECT_TRANSITIONS[@]}"; do
    if [[ "$entry" == "${current}:"* ]]; then
      echo "${entry#*:}"
      return
    fi
  done
  echo ""
}

task_file() {
  local task_id="$1"
  if [[ ! "$task_id" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]; then
    echo "错误: 非法任务 ID '${task_id}'，只允许字母、数字、点、下划线和连字符" >&2
    return 1
  fi
  echo "${TASKS_DIR}/${task_id}.json"
}

now_iso() {
  date -u +"%Y-%m-%dT%H:%M:%S"
}

json_get() {
  local file="$1" key="$2"
  if command -v python3 &>/dev/null; then
    python3 -c "import json,sys; d=json.load(open('$file')); print(d.get('$key',''))" 2>/dev/null || echo ""
  elif command -v jq &>/dev/null; then
    jq -r ".$key // empty" "$file" 2>/dev/null || echo ""
  else
    grep -o "\"$key\"[[:space:]]*:[[:space:]]*\"[^\"]*\"" "$file" | head -1 | sed "s/.*: *\"//;s/\".*//" || echo ""
  fi
}

json_set() {
  local file="$1" key="$2" val="$3"
  if command -v python3 &>/dev/null; then
    python3 -c "
import json
with open('$file') as f:
    d = json.load(f)
d['$key'] = '$val'
with open('$file', 'w') as f:
    json.dump(d, f, indent=2, ensure_ascii=False)
"
  elif command -v jq &>/dev/null; then
    local tmp=$(mktemp)
    jq ".$key = \"$val\"" "$file" > "$tmp" && mv "$tmp" "$file"
  else
    sed -i.bak "s/\"$key\"[[:space:]]*:[[:space:]]*\"[^\"]*\"/\"$key\": \"$val\"/" "$file" && rm -f "${file}.bak"
  fi
}

# ── 钩子执行 ──

run_hooks() {
  local target_stage="$1"
  local module="$2"
  local task_id="${3:-}"

  if [ ! -f "$HOOKS_CONF" ]; then
    return 0
  fi

  local blocking_fail=0
  local advisory_warn=0
  local hook_count=0

  while IFS= read -r line; do
    # 跳过注释和空行
    [[ "$line" =~ ^[[:space:]]*# ]] && continue
    [[ -z "${line// /}" ]] && continue

    # 解析：TARGET_STATE  BLOCKING|ADVISORY  tool_script  args_template
    local h_stage h_type h_tool h_args
    read -r h_stage h_type h_tool h_args <<< "$line"

    # 只匹配目标状态
    [ "$h_stage" != "$target_stage" ] && continue

    hook_count=$((hook_count + 1))

    # 替换 {module} 和 {task_id}
    local resolved_args="${h_args//\{module\}/$module}"
    resolved_args="${resolved_args//\{task_id\}/$task_id}"
    local tool_path="${TOOLS_DIR}/${h_tool}"

    if [ ! -f "$tool_path" ]; then
      if [ "$h_type" = "BLOCKING" ]; then
        echo "  ❌ 阻塞钩子工具不存在: ${h_tool}"
        blocking_fail=$((blocking_fail + 1))
      else
        echo "  ⚠️ 建议钩子工具不存在: ${h_tool}"
        advisory_warn=$((advisory_warn + 1))
      fi
      continue
    fi

    echo -n "  [${h_type}] ${h_tool} ${resolved_args} ... "

    # 运行工具（允许失败）
    local hook_args=()
    local hook_output
    read -r -a hook_args <<< "$resolved_args"
    hook_output="$(mktemp)"
    if (cd "$PROJECT_ROOT" && bash "$tool_path" "${hook_args[@]}") >"$hook_output" 2>&1; then
      echo "✅ 通过"
    else
      if [ "$h_type" = "BLOCKING" ]; then
        echo "❌ 失败（阻塞）"
        blocking_fail=$((blocking_fail + 1))
      else
        echo "⚠️ 警告（不阻塞）"
        advisory_warn=$((advisory_warn + 1))
      fi
      sed 's/^/      /' "$hook_output"
    fi
    rm -f "$hook_output"

  done < "$HOOKS_CONF"

  if [ "$hook_count" -eq 0 ]; then
    return 0
  fi

  if [ "$blocking_fail" -gt 0 ]; then
    echo ""
    echo "❌ ${blocking_fail} 个门禁未通过，推进被拒绝。修复后重新 advance。"
    return 1
  fi

  if [ "$advisory_warn" -gt 0 ]; then
    echo ""
    echo "⚠️ ${advisory_warn} 个建议检查未通过（不阻塞推进）。"
  fi

  return 0
}

# ── 命令实现 ──

cmd_init() {
  local task_id="$1" module="$2" title="$3" case="$4"

  if [ -z "$task_id" ] || [ -z "$module" ] || [ -z "$title" ]; then
    echo "用法: $0 init <task-id> <module> <title> [case]"
    echo "示例: $0 init TASK-001 retail \"Retail评分模块\" \"Case 3\""
    exit 1
  fi

  if [[ ! "$module" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]; then
    echo "错误: 非法模块名 '${module}'，只允许字母、数字、点、下划线和连字符" >&2
    exit 1
  fi

  local file=$(task_file "$task_id")
  if [ -f "$file" ]; then
    echo "错误: 任务 ${task_id} 已存在"
    exit 1
  fi

  local ts=$(now_iso)

  if command -v python3 &>/dev/null; then
    python3 - "$file" "$task_id" "$module" "$title" "${case:-}" "$ts" << 'PYEOF'
import json, sys

filepath, task_id, module, title, case_val, ts = sys.argv[1:7]

d = {
    "task_id": task_id,
    "module": module,
    "title": title,
    "case": case_val,
    "created_at": ts,
    "updated_at": ts,
    "current_stage": "REQUIREMENTS",
    "assigned_to": "PM",
    "branch": "",
    "worktree_path": "",
    "history": [],
    "issues": [],
    "pending_artifacts": []
}

with open(filepath, 'w') as f:
    json.dump(d, f, indent=2, ensure_ascii=False)
PYEOF
  else
    cat > "$file" << ENDJSON
{
  "task_id": "${task_id}",
  "module": "${module}",
  "title": "${title}",
  "case": "${case:-}",
  "created_at": "${ts}",
  "updated_at": "${ts}",
  "current_stage": "REQUIREMENTS",
  "assigned_to": "PM",
  "branch": "",
  "worktree_path": "",
  "history": [],
  "issues": [],
  "pending_artifacts": []
}
ENDJSON
  fi

  echo "✅ 任务 ${task_id} 已创建"
  echo "   模块: ${module}"
  echo "   标题: ${title}"
  echo "   Case: ${case:--}"
  echo "   状态: REQUIREMENTS"
  echo "   执行者: PM"
}

cmd_status() {
  local task_id="$1"

  if [ -n "$task_id" ]; then
    local file=$(task_file "$task_id")
    if [ ! -f "$file" ]; then
      echo "错误: 任务 ${task_id} 不存在"
      exit 1
    fi

    echo "# 任务状态: ${task_id}"
    echo ""

    if command -v python3 &>/dev/null; then
      python3 -c "
import json
with open('$file') as f:
    d = json.load(f)
print(f'标题: {d[\"title\"]}')
print(f'模块: {d[\"module\"]}')
print(f'Case: {d.get(\"case\",\"-\")}')
print(f'创建: {d[\"created_at\"]}')
print(f'更新: {d[\"updated_at\"]}')
print(f'当前阶段: {d[\"current_stage\"]}')
print(f'执行者: {d[\"assigned_to\"]}')
branch = d.get('branch', '')
worktree = d.get('worktree_path', '')
if branch:
    print(f'分支: {branch}')
if worktree:
    print(f'Worktree: {worktree}')
print()
history = d.get('history', [])
if history:
    print('## 历史记录')
    for h in history:
        arts = ', '.join(h.get('artifacts', []))
        print(f'  {h[\"stage\"]} [{h[\"status\"]}] — {h.get(\"completed_at\",\"\")} — {h.get(\"agent\",\"\")}')
        if h.get('notes'):
            print(f'    备注: {h[\"notes\"]}')
        if arts:
            print(f'    产出: {arts}')
else:
    print('尚无历史记录')
task_notes = d.get('task_notes', [])
if task_notes:
    print()
    print('## 任务备注')
    for note in task_notes:
        print(f'  - {note.get(\"timestamp\", \"\")}: {note.get(\"message\", \"\")}')
issues = d.get('issues', [])
if issues:
    print()
    print('## 问题')
    for iss in issues:
        stage_v = iss.get('stage', '') if isinstance(iss, dict) else ''
        reason_v = iss.get('reason', str(iss)) if isinstance(iss, dict) else str(iss)
        print(f'  - [{stage_v}] {reason_v}')
" 2>/dev/null
    else
      cat "$file"
    fi
  else
    # 显示所有任务
    echo "# 全部任务"
    echo ""

    local count=0
    for f in "${TASKS_DIR}"/*.json; do
      [ -f "$f" ] || continue
      local tid=$(basename "$f" .json)

      if command -v python3 &>/dev/null; then
        python3 -c "
import json
with open('$f') as fh:
    d = json.load(fh)
print(f'  {d[\"task_id\"]:12} {d[\"current_stage\"]:20} {d[\"assigned_to\"]:16} {d[\"title\"]}')
" 2>/dev/null
      else
        echo "  ${tid}"
      fi
      count=$((count + 1))
    done

    if [ "$count" -eq 0 ]; then
      echo "（暂无任务）"
    fi

    echo ""
    echo "共 ${count} 个任务"
  fi
}

cmd_advance() {
  local task_id="$1"
  shift || true
  local notes=""

  while [ $# -gt 0 ]; do
    case "$1" in
      --notes) notes="$2"; shift 2 ;;
      *) shift ;;
    esac
  done

  local file=$(task_file "$task_id")
  if [ ! -f "$file" ]; then
    echo "错误: 任务 ${task_id} 不存在"
    exit 1
  fi

  local current=$(json_get "$file" "current_stage")

  if [ "$current" = "DONE" ]; then
    echo "错误: 任务 ${task_id} 已完成，无法继续推进"
    exit 1
  fi

  local next=$(get_next_state "$current")
  if [ -z "$next" ]; then
    echo "错误: 状态 ${current} 没有合法的推进目标"
    echo "  可能需要使用 reject 命令回退"
    exit 1
  fi

  # 运行 pre-advance 门禁钩子（检查当前阶段的产出是否合格）
  local module=$(json_get "$file" "module")
  local task_id=$(basename "$file" .json)
  echo "检查门禁 [${current} 阶段完成校验]："
  if ! run_hooks "$current" "$module" "$task_id"; then
    exit 1
  fi

  local agent=$(get_agent "$next")
  local ts=$(now_iso)

  # 使用 python3 更新 JSON（最可靠的跨平台方式）
  if command -v python3 &>/dev/null; then
    python3 - "$file" "$next" "$agent" "$ts" "$notes" <<'PYEOF'
import json
import sys

file, next_stage, agent, timestamp, notes = sys.argv[1:6]
with open(file, encoding="utf-8") as fh:
    data = json.load(fh)

history_entry = {
    "stage": data["current_stage"],
    "agent": data["assigned_to"],
    "status": "COMPLETED",
    "completed_at": timestamp,
    "artifacts": data.pop("pending_artifacts", []),
    "notes": notes,
}
data["history"].append(history_entry)
data["current_stage"] = next_stage
data["assigned_to"] = agent
data["updated_at"] = timestamp
data["pending_artifacts"] = []

with open(file, "w", encoding="utf-8") as fh:
    json.dump(data, fh, indent=2, ensure_ascii=False)
    fh.write("\n")
PYEOF
  else
    # fallback：直接 sed 替换
    json_set "$file" "current_stage" "$next"
    json_set "$file" "assigned_to" "$agent"
    json_set "$file" "updated_at" "$ts"
  fi

  echo "✅ ${task_id}: ${current} → ${next}"
  echo "   执行者: ${agent}"
  if [ -n "$notes" ]; then
    echo "   备注: ${notes}"
  fi
}

cmd_reject() {
  local task_id="$1"
  local reason="${2:-}"

  local file=$(task_file "$task_id")
  if [ ! -f "$file" ]; then
    echo "错误: 任务 ${task_id} 不存在"
    exit 1
  fi

  local current=$(json_get "$file" "current_stage")

  local target=$(is_valid_reject "$current")
  if [ -z "$target" ]; then
    echo "错误: 状态 ${current} 不允许回退"
    echo "  允许的回退入口："
    echo "    CONTRACT_REVIEW → TEST_PLAN"
    echo "    TEST_VALIDATION → DEFECT_ANALYSIS"
    exit 1
  fi

  local agent=$(get_agent "$target")
  local ts=$(now_iso)

  if command -v python3 &>/dev/null; then
    python3 - "$file" "$target" "$agent" "$ts" "$reason" <<'PYEOF'
import json
import sys

file, target, agent, timestamp, reason = sys.argv[1:6]
with open(file, encoding="utf-8") as fh:
    data = json.load(fh)

data["history"].append({
    "stage": data["current_stage"],
    "agent": data["assigned_to"],
    "status": "REJECTED",
    "completed_at": timestamp,
    "artifacts": data.pop("pending_artifacts", []),
    "notes": "回退原因: " + reason,
})
data["issues"].append({
    "stage": data["current_stage"],
    "reason": reason,
    "timestamp": timestamp,
})
data["current_stage"] = target
data["assigned_to"] = agent
data["updated_at"] = timestamp
data["pending_artifacts"] = []

with open(file, "w", encoding="utf-8") as fh:
    json.dump(data, fh, indent=2, ensure_ascii=False)
    fh.write("\n")
PYEOF
  else
    json_set "$file" "current_stage" "$target"
    json_set "$file" "assigned_to" "$agent"
    json_set "$file" "updated_at" "$ts"
  fi

  echo "⏪ ${task_id}: ${current} → ${target}（回退）"
  echo "   执行者: ${agent}"
  echo "   原因: ${reason}"
}

cmd_recover() {
  local task_id="$1"
  local target="$2"
  shift 2 || true
  local reason=""

  while [ $# -gt 0 ]; do
    case "$1" in
      --reason) reason="$2"; shift 2 ;;
      *) shift ;;
    esac
  done

  if [ -z "$task_id" ] || [ -z "$target" ]; then
    echo "用法: $0 recover <task-id> <target-stage> --reason \"...\""
    echo ""
    echo "合法目标阶段："
    echo "  REQUIREMENTS | DESIGN | DESIGN_REVIEW | CODE | CODE_REVIEW"
    echo "  TEST_PLAN | CONTRACT_REVIEW | TEST_CODE | TEST_VALIDATION"
    echo "  DEFECT_ANALYSIS | DEFECT_CONFIRM | DEFECT_FIX | DONE"
    echo ""
    echo "recover 不走钩子门禁，会直接设置状态，请务必填写 --reason 记录原因。"
    exit 1
  fi

  if [ -z "$reason" ]; then
    echo "错误: recover 必须提供 --reason 参数记录修复原因"
    echo "  示例: $0 recover TASK-002 CODE --reason \"manifest 状态机被卡在 REQUIREMENTS，issues 记录确认任务可推进\""
    exit 1
  fi

  local file=$(task_file "$task_id")
  if [ ! -f "$file" ]; then
    echo "错误: 任务 ${task_id} 不存在"
    exit 1
  fi

  local current=$(json_get "$file" "current_stage")

  if [ "$current" = "$target" ]; then
    echo "提示: ${task_id} 已经在 ${target} 状态，无需恢复"
    exit 0
  fi

  local valid_stages=(
    "REQUIREMENTS" "DESIGN" "DESIGN_REVIEW" "CODE" "CODE_REVIEW"
    "TEST_PLAN" "CONTRACT_REVIEW" "TEST_CODE" "TEST_VALIDATION"
    "DEFECT_ANALYSIS" "DEFECT_CONFIRM" "DEFECT_FIX" "DONE"
  )
  local target_valid=0
  for s in "${valid_stages[@]}"; do
    if [ "$s" = "$target" ]; then
      target_valid=1
      break
    fi
  done
  if [ "$target_valid" -eq 0 ]; then
    echo "错误: 目标状态 ${target} 不合法"
    exit 1
  fi

  local agent=$(get_agent "$target")
  local ts=$(now_iso)

  if command -v python3 &>/dev/null; then
    python3 - "$file" "$target" "$agent" "$ts" "$reason" <<'PYEOF'
import json
import sys

file, target, agent, timestamp, reason = sys.argv[1:6]
with open(file, encoding="utf-8") as fh:
    data = json.load(fh)

data["history"].append({
    "stage": data["current_stage"],
    "agent": data.get("assigned_to", "UNKNOWN"),
    "status": "RECOVERED",
    "completed_at": timestamp,
    "artifacts": data.pop("pending_artifacts", []),
    "notes": f"recover → {target} | reason: {reason}",
})
data["issues"].append({
    "stage": data["current_stage"],
    "reason": "RECOVER: " + reason,
    "recover_to": target,
    "timestamp": timestamp,
})
data["current_stage"] = target
data["assigned_to"] = agent
data["updated_at"] = timestamp
data["pending_artifacts"] = []

with open(file, "w", encoding="utf-8") as fh:
    json.dump(data, fh, indent=2, ensure_ascii=False)
    fh.write("\n")
PYEOF
  else
    echo "⚠️ recover 需要 python3 来安全更新 manifest"
    exit 1
  fi

  echo "🔧 ${task_id}: ${current} → ${target}（recover，绕过门禁）"
  echo "   执行者: ${agent}"
  echo "   原因: ${reason}"
  echo "   ⚠️ 此操作未运行钩子门禁，请在 issues 中跟进修复"
}

cmd_artifacts() {
  local task_id="$1"
  shift
  local paths=("$@")

  if [ ${#paths[@]} -eq 0 ]; then
    echo "用法: $0 artifacts <task-id> <file-path> [file-path...]"
    exit 1
  fi

  local file=$(task_file "$task_id")
  if [ ! -f "$file" ]; then
    echo "错误: 任务 ${task_id} 不存在"
    exit 1
  fi

  if ! command -v python3 &>/dev/null; then
    echo "⚠️ 需要 python3 来更新 artifacts"
    exit 1
  fi

  local artifact_path artifact_absolute
  for artifact_path in "${paths[@]}"; do
    case "$artifact_path" in
      /*) artifact_absolute="$artifact_path" ;;
      *) artifact_absolute="${PROJECT_ROOT}/${artifact_path}" ;;
    esac
    if [ ! -e "$artifact_absolute" ]; then
      echo "错误: 产出物不存在 ${artifact_path}" >&2
      exit 1
    fi
  done

  python3 - "$file" "$(now_iso)" "$task_id" "${paths[@]}" << 'PYEOF'
import json, sys

filepath = sys.argv[1]
now_ts = sys.argv[2]
task_id = sys.argv[3]
new_arts = sys.argv[4:]

with open(filepath) as f:
    d = json.load(f)

pending = d.setdefault('pending_artifacts', [])
for artifact in new_arts:
    if artifact not in pending:
        pending.append(artifact)

d['updated_at'] = now_ts

with open(filepath, 'w') as f:
    json.dump(d, f, indent=2, ensure_ascii=False)

print(f'✅ 已为 {task_id} 当前阶段暂存 {len(new_arts)} 个产出物')
PYEOF
}

cmd_context() {
  local task_id="$1"

  local file=$(task_file "$task_id")
  if [ ! -f "$file" ]; then
    echo "错误: 任务 ${task_id} 不存在"
    exit 1
  fi

  if ! command -v python3 &>/dev/null; then
    echo "错误: context 命令需要 python3"
    exit 1
  fi

  python3 << PYEOF
import json

with open('${file}') as f:
    d = json.load(f)

current = d['current_stage']
module = d['module']
case = d.get('case', '-')
title = d['title']
history = d.get('history', [])
issues = d.get('issues', [])
pending_artifacts = d.get('pending_artifacts', [])
assigned = d.get('assigned_to', '')

handoff_map = {
    'CODE': ('design-handoff.md', '架构师'),
    'TEST_PLAN': ('code-handoff.md', '开发'),
    'CONTRACT_REVIEW': ('test-plan-handoff.md', '测试设计者'),
    'TEST_CODE': ('test-plan-handoff.md', '测试设计者'),
    'TEST_VALIDATION': ('test-code-handoff.md', '测试执行者'),
    'DEFECT_ANALYSIS': ('validation-handoff.md', '测试验收者'),
    'DONE': ('validation-handoff.md', '测试验收者'),
}
handoff_file, prev_role = handoff_map.get(current, ('', ''))

print(f'# 上下文摘要: ${task_id}')
print()
print(f'## 当前状态')
print(f'- 任务: {title}')
print(f'- 模块: {module}')
print(f'- Case: {case}')
print(f'- 当前阶段: {current}')
print(f'- 执行者: {assigned}')
print()

all_artifacts = []
for h in history:
    for a in h.get('artifacts', []):
        if a and a not in all_artifacts:
            all_artifacts.append(a)

if all_artifacts:
    print('## 上游产出物')
    for a in all_artifacts:
        print(f'- {a}')
    print()

if pending_artifacts:
    print('## 当前阶段待登记产出物')
    for artifact in pending_artifacts:
        print(f'- {artifact}')
    print()

print('## 已完成阶段')
for h in history:
    stage = h['stage']
    status = h['status']
    notes = h.get('notes', '')
    arts = ', '.join(h.get('artifacts', []))
    marker = '✅' if status == 'COMPLETED' else '⏪'
    agent = h.get('agent', '')
    print(f'  {marker} {stage} — {agent} — {notes[:60]}')
    if arts:
        print(f'     产出: {arts}')
print()

if issues:
    print('## 问题')
    for iss in issues:
        print(f'  - [{iss.get("stage", "")}] {iss.get("reason", "")}')
    print()

if handoff_file:
    print(f'## 交接模板')
    print(f'当前阶段的交接模板: harness/context/{handoff_file}')
    print(f'上游角色 {prev_role} 的产出已列出，请先阅读交接模板再开始工作。')
else:
    print('## 启动建议')
    print('阅读 harness/knowledge/index.md 获取知识导航。')
PYEOF
}

cmd_log() {
  local task_id="$1"
  local message="$2"

  if [ -z "$message" ]; then
    echo "用法: $0 log <task-id> <message>"
    exit 1
  fi

  local file=$(task_file "$task_id")
  if [ ! -f "$file" ]; then
    echo "错误: 任务 ${task_id} 不存在"
    exit 1
  fi

  if command -v python3 &>/dev/null; then
    python3 - "$file" "$message" "$(now_iso)" <<'PYEOF'
import json
import sys

file, message, timestamp = sys.argv[1:4]
with open(file, encoding="utf-8") as fh:
    data = json.load(fh)

if data["history"]:
    existing = data["history"][-1].get("notes", "")
    separator = " | " if existing else ""
    data["history"][-1]["notes"] = existing + separator + message
else:
    data.setdefault("task_notes", []).append({
        "message": message,
        "timestamp": timestamp,
    })

data["updated_at"] = timestamp
with open(file, "w", encoding="utf-8") as fh:
    json.dump(data, fh, indent=2, ensure_ascii=False)
    fh.write("\n")

print("✅ 已追加备注")
PYEOF
  else
    echo "⚠️ 需要 python3 来追加备注"
  fi
}

cmd_gates() {
  local task_id="$1"

  local file=$(task_file "$task_id")
  if [ ! -f "$file" ]; then
    echo "错误: 任务 ${task_id} 不存在"
    exit 1
  fi

  local current=$(json_get "$file" "current_stage")
  local next=$(get_next_state "$current")
  local module=$(json_get "$file" "module")

  if [ -z "$next" ]; then
    echo "任务 ${task_id} 当前状态 ${current} 没有下一阶段（已完成或无法推进）。"
    exit 0
  fi

  echo "# 门禁检查: ${task_id}"
  echo "  当前状态: ${current}"
  echo "  下一状态: ${next}"
  echo "  执行者: $(get_agent "$next")"
  echo ""
  echo "  advance 前将校验 ${current} 阶段的产出："
  echo ""

  if [ ! -f "$HOOKS_CONF" ]; then
    echo "无钩子配置（hooks.conf 不存在）。"
    exit 0
  fi

  local found=0
  while IFS= read -r line; do
    [[ "$line" =~ ^[[:space:]]*# ]] && continue
    [[ -z "${line// /}" ]] && continue

    local h_stage h_type h_tool h_args
    read -r h_stage h_type h_tool h_args <<< "$line"
    [ "$h_stage" != "$current" ] && continue

    found=$((found + 1))
    local resolved_args="${h_args//\{module\}/$module}"
    resolved_args="${resolved_args//\{task_id\}/$task_id}"
    local tool_path="${TOOLS_DIR}/${h_tool}"
    local tool_exists="✅"
    [ ! -f "$tool_path" ] && tool_exists="❌"

    local blocking_marker="🔒"
    [ "$h_type" = "ADVISORY" ] && blocking_marker="💡"

    echo "  ${blocking_marker} [${h_type}] ${h_tool} ${resolved_args}  工具: ${tool_exists}"

  done < "$HOOKS_CONF"

  if [ "$found" -eq 0 ]; then
    echo "  无门禁要求，可直接推进。"
  fi
}

# ── 主入口 ──

cmd="$1"
shift || true

case "$cmd" in
  init)     cmd_init "$@" ;;
  status)   cmd_status "$@" ;;
  advance)  cmd_advance "$@" ;;
  reject)   cmd_reject "$@" ;;
  recover)  cmd_recover "$@" ;;
  artifacts) cmd_artifacts "$@" ;;
  context)  cmd_context "$@" ;;
  log)      cmd_log "$@" ;;
  gates)    cmd_gates "$@" ;;
  *)
    echo "Harness 状态机 CLI"
    echo ""
    echo "用法: $0 <command> <args>"
    echo ""
    echo "命令："
    echo "  init <task-id> <module> <title> [case]  创建任务"
    echo "  status [task-id]                        查看状态（不传则显示全部）"
    echo "  advance <task-id> [--notes ...]         推进到下一阶段（自动运行门禁）"
    echo "  reject <task-id> <reason>               回退（仅允许的路径）"
    echo "  recover <task-id> <stage> --reason ...  强制恢复到指定阶段（绕过门禁）"
    echo "  artifacts <task-id> <path> [path...]    添加产出物"
    echo "  context <task-id>                       生成交接上下文摘要"
    echo "  log <task-id> <message>                 追加备注"
    echo "  gates <task-id>                         查看下一阶段的门禁要求"
    ;;
esac
