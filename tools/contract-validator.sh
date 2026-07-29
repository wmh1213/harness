#!/bin/bash
# contract-validator.sh — 校验契约格式完整性和 THEN 可判定性
#
# 使用者：测试设计者（自检时），架构师（回检时）
# 使用时机：契约写完后，提交前
# 用法：./contract-validator.sh <模块名>
# 输出：逐契约校验结果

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

echo "# 契约格式校验: ${MODULE}"
echo ""

# 提取所有契约编号
CONTRACTS=$(grep -oE "CONTRACT-[0-9]+" "$PLAN_FILE" | sort -u || true)
TOTAL=$(echo "$CONTRACTS" | wc -l | tr -d ' ')

if [ "$TOTAL" -eq 0 ]; then
  echo "未找到任何契约。"
  exit 1
fi

echo "找到 ${TOTAL} 条契约，开始校验..."
echo ""

PASS=0
FAIL=0
FUZZY_WORDS="应该正确|符合预期|大致|基本|差不多|应该是|正常返回|正确处理"

for C in $CONTRACTS; do
  ISSUES=""

  # 提取该契约的内容（到下一个契约或文件结束）
  C_BLOCK=$(sed -n "/### ${C}/,/### CONTRACT-[0-9]/p" "$PLAN_FILE")

  if [ -z "$C_BLOCK" ]; then
    echo "${C}: ❌ 无法提取契约内容"
    ((FAIL++))
    continue
  fi

  # 检查1: 是否有 GIVEN
  if ! echo "$C_BLOCK" | grep -q "GIVEN"; then
    ISSUES="${ISSUES}\n  - 缺少 GIVEN 段"
  fi

  # 检查2: 是否有 WHEN
  if ! echo "$C_BLOCK" | grep -q "WHEN"; then
    ISSUES="${ISSUES}\n  - 缺少 WHEN 段"
  fi

  # 检查3: 是否有 THEN
  if ! echo "$C_BLOCK" | grep -q "THEN"; then
    ISSUES="${ISSUES}\n  - 缺少 THEN 段"
  fi

  # 检查4: THEN 中是否有模糊词
  FUZZY=$(echo "$C_BLOCK" | grep -E "$FUZZY_WORDS" || true)
  if [ -n "$FUZZY" ]; then
    ISSUES="${ISSUES}\n  - THEN 中包含模糊词: $(echo "$FUZZY" | head -2)"
  fi

  # 检查5: 是否有规则来源
  if ! echo "$C_BLOCK" | grep -qiE "规则来源|来源|source|reference"; then
    ISSUES="${ISSUES}\n  - 缺少规则来源标注"
  fi

  # 检查6: 是否有回溯验证
  if ! echo "$C_BLOCK" | grep -qiE "回溯验证|traceability|verification"; then
    ISSUES="${ISSUES}\n  - 缺少回溯验证"
  fi

  if [ -z "$ISSUES" ]; then
    echo "${C}: ✅ 格式完整"
    ((PASS++))
  else
    echo -e "${C}: ❌ 存在问题${ISSUES}"
    ((FAIL++))
  fi
done

echo ""
echo "## 校验结果"
echo "通过: ${PASS}/${TOTAL}"
echo "不通过: ${FAIL}/${TOTAL}"

if [ "$FAIL" -gt 0 ]; then
  echo ""
  echo "⚠️ 有 ${FAIL} 条契约格式不完整，修改后重新校验。"
  exit 1
fi
