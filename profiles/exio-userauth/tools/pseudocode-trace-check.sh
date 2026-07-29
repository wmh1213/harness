#!/bin/bash
# pseudocode-trace-check.sh — 检查设计交接文档包含伪代码映射表
#
# 用途：离开 DESIGN_REVIEW 阶段的 BLOCKING 门禁
#       确保设计文档包含 Spec 伪代码 → Java 方法/分支 的映射表
# 用法：./pseudocode-trace-check.sh <module> [--handoff <path>]
# 输出：映射表存在性检查结果
# 退出码：0=映射表完整 1=映射表缺失或为空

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
  # 在 runtime/context 中查找最新的 design-handoff
  CANDIDATES=$(find "${HARNESS_DIR}/runtime/context" -name "*-design-handoff.md" 2>/dev/null | sort -r)
  if [ -n "$CANDIDATES" ]; then
    HANDOFF_FILE=$(echo "$CANDIDATES" | head -1)
  fi
fi

echo "# 伪代码映射表检查"
echo "模块: ${MODULE}"

if [ -z "$HANDOFF_FILE" ] || [ ! -f "$HANDOFF_FILE" ]; then
  echo ""
  echo "## 检查结果"
  echo "  ⚠️  未找到设计交接文档"
  echo "  查找路径: harness/runtime/context/*-design-handoff.md"
  echo "  ℹ️  无设计交接文档时跳过检查（适用于存量任务）"
  echo ""
  echo "✅ 跳过（无设计交接文档）"
  exit 0
fi

echo "文档: ${HANDOFF_FILE}"
echo ""

FAIL_COUNT=0

# ── 检查 1: 伪代码映射表 section 是否存在 ─────────────────
echo "## 1. 映射表 Section 检查"

if grep -q "伪代码映射表" "$HANDOFF_FILE"; then
  echo "  ✅ 找到「伪代码映射表」section"
else
  echo "  ❌ 缺少「伪代码映射表」section"
  echo "     设计交接文档必须包含此 section，格式如下："
  echo "     ## 伪代码映射表"
  echo "     | Spec 行/规则 | Java 类 | 方法 | 分支条件 | 测试契约 |"
  echo "     |-------------|---------|------|---------|---------|"
  echo "     | §4.8 L2310: if (investorType == RETAIL) | DeclarationMatrixCalculator | requiredDeclarations | investorType == RETAIL | CONTRACT-005 |"
  FAIL_COUNT=$((FAIL_COUNT + 1))
fi

# ── 检查 2: 映射表内容行数 ───────────────────────────────
echo ""
echo "## 2. 映射表内容检查"

# 提取伪代码映射表 section 的内容
TABLE_CONTENT=$(sed -n '/伪代码映射表/,/^## /p' "$HANDOFF_FILE" | grep -E '^\|.*\|$' | awk '!/---/' | tail -n +2)

if [ -z "$TABLE_CONTENT" ]; then
  echo "  ❌ 伪代码映射表为空（无数据行）"
  echo "     每个涉及业务规则伪代码的设计都必须填写映射行"
  FAIL_COUNT=$((FAIL_COUNT + 1))
else
  ROW_COUNT=$(echo "$TABLE_CONTENT" | wc -l | tr -d ' ')
  echo "  ✅ 映射表包含 ${ROW_COUNT} 行数据"

  # 检查每行是否包含必要的列引用
  EMPTY_COLS=0
  while IFS= read -r line; do
    # 简单检查：行中是否有至少 3 个 | 分隔符（至少 2 列有值）
    COL_COUNT=$(echo "$line" | awk -F'|' '{print NF-2}')
    if [ "$COL_COUNT" -lt 5 ]; then
      EMPTY_COLS=$((EMPTY_COLS + 1))
    fi
  done <<< "$TABLE_CONTENT"

  if [ "$EMPTY_COLS" -gt 0 ]; then
    echo "  ⚠️  ${EMPTY_COLS} 行列数不足（应至少 5 列：Spec 规则/Java 类/方法/分支条件/测试契约）"
  fi
fi

# ── 检查 3: 引用的 Java 类是否存在 ───────────────────────
echo ""
echo "## 3. Java 类引用验证（如已进入 CODE 阶段）"

if [ -n "$TABLE_CONTENT" ]; then
  JAVA_MISSING=0
  JAVA_CHECKED=0
  while IFS= read -r line; do
    # 提取 Java 类名（第 2 列）
    JAVA_CLASS=$(echo "$line" | awk -F'|' '{gsub(/^[ \t]+|[ \t]+$/, "", $3); print $3}')
    [ -z "$JAVA_CLASS" ] && continue

    # 尝试在代码库中查找
    FOUND=$(find "${PROJECT_ROOT}" -name "${JAVA_CLASS}.java" -not -path "*/test/*" -not -path "*/build/*" 2>/dev/null | head -1)
    JAVA_CHECKED=$((JAVA_CHECKED + 1))

    if [ -n "$FOUND" ]; then
      echo "  ✅ ${JAVA_CLASS} → $(basename "$FOUND")"
    else
      echo "  ℹ️  ${JAVA_CLASS} — 未找到对应 Java 文件（设计阶段正常）"
    fi
  done <<< "$TABLE_CONTENT"

  if [ "$JAVA_CHECKED" -eq 0 ]; then
    echo "  ℹ️  映射表中无 Java 类引用"
  fi
fi

# ── Summary ───────────────────────────────────────────────
echo ""
echo "## Summary"

if [ "$FAIL_COUNT" -gt 0 ]; then
  echo "  ❌ ${FAIL_COUNT} 项检查失败，阻断。"
  echo ""
  echo "  修复方式：在设计交接文档中添加「伪代码映射表」section，"
  echo "  逐行列出 Spec 伪代码规则到 Java 方法的映射。"
  exit 1
else
  echo "  ✅ 伪代码映射表检查通过。"
fi
