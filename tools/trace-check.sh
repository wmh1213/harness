#!/bin/bash
# trace-check.sh — 回检契约 THEN 与知识库原文的对应
#
# 使用者：架构师（回检时）
# 使用时机：测试设计者提交契约后
# 用法：./trace-check.sh <模块名>
# 输出：每条契约的 THEN 与知识库原文并排展示

set -e

HARNESS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
source "$HARNESS_DIR/lib/config.sh"

MODULE="${1:-}"

if [ -z "$MODULE" ]; then
  echo "用法: $0 <模块名>"
  exit 1
fi

PLAN_ROOT="$(harness_config_get "paths.test_plans" "harness/test-plans")"
KNOWLEDGE_ROOT="$(harness_config_get "paths.knowledge" "harness/knowledge")"
PLAN_FILE="$(harness_abs_path "${PLAN_ROOT}/${MODULE}-test-plan.md")"
KNOWLEDGE_DIR="$(harness_abs_path "${KNOWLEDGE_ROOT}/domain")"

if [ ! -f "$PLAN_FILE" ]; then
  echo "错误: 测试计划不存在 ${PLAN_FILE}"
  exit 1
fi

echo "# 契约回检辅助: ${MODULE}"
echo ""
echo "以下为每条契约的 THEN 与知识库原文并排展示。"
echo "架构师需要判断 THEN 的语义是否与原文一致。"
echo ""

# 提取所有契约
CONTRACTS=$(grep -oE "CONTRACT-[0-9]+" "$PLAN_FILE" | sort -u || true)

for C in $CONTRACTS; do
  echo "---"
  echo "## ${C}"
  echo ""

  # 提取契约内容
  C_BLOCK=$(sed -n "/### ${C}/,/### CONTRACT-[0-9]/p" "$PLAN_FILE")

  # 提取规则来源
  SOURCE=$(echo "$C_BLOCK" | grep -iE "规则来源|来源|source|reference" | head -1)

  if [ -n "$SOURCE" ]; then
    echo "引用来源: ${SOURCE}"

    # 尝试从来源中提取文件名和章节
    REF_FILE=$(echo "$SOURCE" | grep -oE "domain/[A-Za-z0-9._/-]+\.md" | head -1)
    REF_SECTION=$(echo "$SOURCE" | grep -oE "§[0-9]+" | head -1)

    if [ -n "$REF_FILE" ]; then
      FULL_PATH="$(harness_abs_path "${KNOWLEDGE_ROOT}/${REF_FILE}")"
      if [ -f "$FULL_PATH" ]; then
        echo ""
        echo "知识库原文（${REF_FILE}）："
        if [ -n "$REF_SECTION" ]; then
          # 提取对应章节
          SEC_NUM=$(echo "$REF_SECTION" | tr -d '§')
          sed -n "/^## ${SEC_NUM}\\./,/^## [0-9]/p" "$FULL_PATH" | sed '$d' | head -20
        else
          # 显示文件头部
          head -20 "$FULL_PATH"
        fi
      else
        echo "⚠️ 引用的文件不存在: ${FULL_PATH}"
      fi
    fi
  else
    echo "⚠️ 未找到规则来源标注"
  fi

  echo ""
  echo "契约 THEN 部分："
  echo "$C_BLOCK" | sed -n '/THEN/,/回溯验证/p' | head -20

  echo ""
  echo "👉 架构师判断: THEN 的语义是否与原文一致？"
  echo ""
done
