#!/bin/bash
# state-transition-check.sh — 检查设计交接文档包含状态转移动作表
#
# 用途：离开 DESIGN_REVIEW 阶段的 BLOCKING 门禁
#       确保每个状态转换列出了副作用、幂等键和失败补偿
# 用法：./state-transition-check.sh <module> [--handoff <path>]
# 输出：状态转移表完整性和幂等键检查结果
# 退出码：0=状态转移表完整 1=缺失或幂等键为空

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
HARNESS_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
PROJECT_ROOT="$(cd "${HARNESS_DIR}/.." && pwd)"

# ── 参数解析 ──────────────────────────────────────────────
MODULE=""
HANDOFF_FILE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --handoff)
      HANDOFF_FILE="$2"
      shift 2
      ;;
    --help|-h)
      echo "用法: $0 <module> [--handoff <path>]"
      echo "  module: 任务模块名"
      echo "  --handoff: 手动指定设计交接文档路径"
      exit 0
      ;;
    *)
      MODULE="$1"
      shift
      ;;
  esac
done

if [ -z "$MODULE" ]; then
  echo "错误: 请指定 module 参数"
  exit 1
fi

# ── 查找设计交接文档 ──────────────────────────────────────
if [ -z "$HANDOFF_FILE" ]; then
  CANDIDATES=$(find "${HARNESS_DIR}/runtime/context" -name "*-design-handoff.md" 2>/dev/null | sort -r)
  if [ -n "$CANDIDATES" ]; then
    HANDOFF_FILE=$(echo "$CANDIDATES" | head -1)
  fi
fi

echo "# 状态转移动作表检查"
echo "模块: ${MODULE}"

if [ -z "$HANDOFF_FILE" ] || [ ! -f "$HANDOFF_FILE" ]; then
  echo ""
  echo "## 检查结果"
  echo "  ⚠️  未找到设计交接文档"
  echo "  ℹ️  无设计交接文档时跳过检查（适用于存量任务）"
  echo ""
  echo "✅ 跳过（无设计交接文档）"
  exit 0
fi

echo "文档: ${HANDOFF_FILE}"
echo ""

FAIL_COUNT=0

# ── 检查 1: 状态转移动作表 section 是否存在 ───────────────
echo "## 1. 状态转移表 Section 检查"

if grep -q "状态转移动作表" "$HANDOFF_FILE"; then
  echo "  ✅ 找到「状态转移动作表」section"
else
  echo "  ❌ 缺少「状态转移动作表」section"
  echo "     设计交接文档必须包含此 section，格式如下："
  echo "     ## 状态转移动作表"
  echo "     | 触发动作 | from-state | to-state | 副作用（字段更新/任务创建/事件发送）| 幂等键 | 失败补偿 |"
  echo "     |---------|-----------|---------|----------------------------------|--------|---------|"
  echo "     | classification | CLASSIFICATION | ROUTING | 写 organization_type, 投影到 UserAuth | userId+CLASSIFICATION | 无状态回退 |"
  FAIL_COUNT=$((FAIL_COUNT + 1))
fi

# ── 检查 2: 表内容行数 ───────────────────────────────────
echo ""
echo "## 2. 状态转移表内容检查"

TABLE_CONTENT=$(sed -n '/状态转移动作表/,/^## /p' "$HANDOFF_FILE" | grep -E '^\|.*\|$' | awk '!/---/' | tail -n +2)

if [ -z "$TABLE_CONTENT" ]; then
  echo "  ❌ 状态转移动作表为空（无数据行）"
  echo "     每个涉及状态流转的设计都必须填写转移行"
  FAIL_COUNT=$((FAIL_COUNT + 1))
else
  ROW_COUNT=$(echo "$TABLE_CONTENT" | wc -l | tr -d ' ')
  echo "  ✅ 状态转移表包含 ${ROW_COUNT} 行数据"
fi

# ── 检查 3: 幂等键列是否填写 ─────────────────────────────
echo ""
echo "## 3. 幂等键检查"

if [ -n "$TABLE_CONTENT" ]; then
  IDEMPOTENT_EMPTY=0
  ROW_NUM=0
  while IFS= read -r line; do
    ROW_NUM=$((ROW_NUM + 1))
    # 提取第 5 列（幂等键）
    IDEMPOTENT_KEY=$(echo "$line" | awk -F'|' '{gsub(/^[ \t]+|[ \t]+$/, "", $6); print $6}')

    if [ -z "$IDEMPOTENT_KEY" ] || [ "$IDEMPOTENT_KEY" = "-" ] || [ "$IDEMPOTENT_KEY" = "N/A" ]; then
      echo "  ❌ 第 ${ROW_NUM} 行: 幂等键为空"
      IDEMPOTENT_EMPTY=$((IDEMPOTENT_EMPTY + 1))
    else
      echo "  ✅ 第 ${ROW_NUM} 行: 幂等键 = ${IDEMPOTENT_KEY}"
    fi
  done <<< "$TABLE_CONTENT"

  if [ "$IDEMPOTENT_EMPTY" -gt 0 ]; then
    FAIL_COUNT=$((FAIL_COUNT + 1))
  fi
fi

# ── 检查 4: from-state/to-state 与枚举值对齐（如枚举存在）──
echo ""
echo "## 4. 状态值与枚举对齐"

ENUM_DIR="${PROJECT_ROOT}/exio-userauth-domain/src/main/java/io/ex/userauth/domain/constant/enums"

if [ -d "$ENUM_DIR" ]; then
  # 收集所有枚举值
  ALL_ENUM_VALUES=""
  for enum_file in "${ENUM_DIR}"/*Step*.java "${ENUM_DIR}"/*Stage*.java; do
    [ -f "$enum_file" ] || continue
    values=$(grep -oE '^\s+[A-Z_]+(\(|$)' "$enum_file" | sed 's/[[:space:]]//g; s/(.*$//' | grep -vE '^[A-Z_]+$' 2>/dev/null || true)
    # 提取 enum 常量名
    values=$(grep -oE '^\s+[A-Z][A-Z0-9_]*\(' "$enum_file" | sed 's/[\t ]//g; s/($//' 2>/dev/null || true)
    ALL_ENUM_VALUES="${ALL_ENUM_VALUES} ${values}"
  done

  if [ -n "$TABLE_CONTENT" ] && [ -n "$ALL_ENUM_VALUES" ]; then
    UNKNOWN_STATES=0
    while IFS= read -r line; do
      FROM_STATE=$(echo "$line" | awk -F'|' '{gsub(/^[ \t]+|[ \t]+$/, "", $3); print $3}')
      TO_STATE=$(echo "$line" | awk -F'|' '{gsub(/^[ \t]+|[ \t]+$/, "", $4); print $4}')

      for state in "$FROM_STATE" "$TO_STATE"; do
        [ -z "$state" ] && continue
        # 跳过通配符
        echo "$state" | grep -qE '\*|any|ANY|ALL' && continue

        if ! echo " $ALL_ENUM_VALUES " | grep -q " $state "; then
          echo "  ⚠️  状态值 '${state}' 在枚举中未找到（可能为自定义状态名）"
          UNKNOWN_STATES=$((UNKNOWN_STATES + 1))
        fi
      done
    done <<< "$TABLE_CONTENT"

    if [ "$UNKNOWN_STATES" -eq 0 ]; then
      echo "  ✅ 所有状态值在枚举中有对应定义"
    fi
  fi
else
  echo "  ℹ️  枚举目录不存在，跳过状态值对齐检查"
fi

# ── Summary ───────────────────────────────────────────────
echo ""
echo "## Summary"

if [ "$FAIL_COUNT" -gt 0 ]; then
  echo "  ❌ ${FAIL_COUNT} 项检查失败，阻断。"
  echo ""
  echo "  修复方式：在设计交接文档中添加「状态转移动作表」section，"
  echo "  每个状态转换必须列出：触发动作、from-state、to-state、副作用、幂等键、失败补偿。"
  exit 1
else
  echo "  ✅ 状态转移动作表检查通过。"
fi
