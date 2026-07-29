#!/bin/bash
# coverage-matrix.sh — 从契约自动生成覆盖率矩阵
#
# 使用者：测试设计者
# 使用时机：所有契约写完后
# 用法：./coverage-matrix.sh <模块名>
# 输出：覆盖率矩阵（正向/反向/临界值/幂等/缺失数据）

set -e

HARNESS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
source "$HARNESS_DIR/lib/config.sh"

MODULE="${1:-}"

if [ -z "$MODULE" ]; then
  echo "用法: $0 <模块名>"
  exit 1
fi

PLAN_ROOT="$(harness_config_get "paths.test_plans" "harness/test-plans")"
PLAN_FILE="$(harness_abs_path "${PLAN_ROOT}/${MODULE}-test-plan.md")"

if [ ! -f "$PLAN_FILE" ]; then
  echo "错误: 测试计划不存在 ${PLAN_FILE}"
  exit 1
fi

echo "# 覆盖率矩阵: ${MODULE}"
echo ""

# 提取所有业务规则（R1, R2...）
RULES=$(grep -oE "R[0-9]+" "$PLAN_FILE" | sort -u || true)

if [ -z "$RULES" ]; then
  echo "未找到业务规则编号（R1, R2...），请先在计划头部定义规则清单。"
  exit 1
fi

echo "| 规则 | 正向 | 反向 | 临界值 | 幂等 | 缺失数据 |"
echo "|------|------|------|--------|------|---------|"

for R in $RULES; do
  POSITIVE=""
  REVERSE=""
  BOUNDARY=""
  IDEMPOTENT=""
  MISSING=""

  # 查找引用了该规则的所有契约
  CONTRACTS_FOR_RULE=$(grep -B5 "$R" "$PLAN_FILE" | grep -oE "CONTRACT-[0-9]+" | sort -u || true)

  for C in $CONTRACTS_FOR_RULE; do
    C_BLOCK=$(sed -n "/### ${C}/,/### CONTRACT-[0-9]/p" "$PLAN_FILE")

    if echo "$C_BLOCK" | grep -qi "正常\|happy\|正向"; then
      POSITIVE="${POSITIVE} ${C}"
    elif echo "$C_BLOCK" | grep -qi "反向\|不成立\|反面\|否定"; then
      REVERSE="${REVERSE} ${C}"
    elif echo "$C_BLOCK" | grep -qi "临界\|边界\|boundary\|=${R}的边界值"; then
      BOUNDARY="${BOUNDARY} ${C}"
    fi

    if echo "$C_BLOCK" | grep -qi "幂等\|重复\|idempoten"; then
      IDEMPOTENT="${IDEMPOTENT} ${C}"
    fi

    if echo "$C_BLOCK" | grep -qi "缺失\|不存在\|未提交\|missing"; then
      MISSING="${MISSING} ${C}"
    fi
  done

  # 格式化输出
  P_STR=$(echo "$POSITIVE" | tr '\n' ' ' | sed 's/^ *//')
  R_STR=$(echo "$REVERSE" | tr '\n' ' ' | sed 's/^ *//')
  B_STR=$(echo "$BOUNDARY" | tr '\n' ' ' | sed 's/^ *//')
  I_STR=$(echo "$IDEMPOTENT" | tr '\n' ' ' | sed 's/^ *//')
  M_STR=$(echo "$MISSING" | tr '\n' ' ' | sed 's/^ *//')

  [ -z "$P_STR" ] && P_STR="❌"
  [ -z "$R_STR" ] && R_STR="❌"
  [ -z "$B_STR" ] && B_STR="❌"
  [ -z "$I_STR" ] && I_STR="-"
  [ -z "$M_STR" ] && M_STR="-"

  echo "| ${R} | ${P_STR} | ${R_STR} | ${B_STR} | ${I_STR} | ${M_STR} |"
done

echo ""
echo "❌ = 缺少该维度契约，需要补充"
echo "- = 该维度不适用"
