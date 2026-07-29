#!/bin/bash
# spec-alignment-check.sh — 检查设计文档是否引用了 spec
#
# 用途：DESIGN_REVIEW 门禁，确保架构师的设计已对照 spec
# 用法：./spec-alignment-check.sh <module>
# 退出码：0=通过（有 spec 引用），1=不通过

set -e

MODULE="$1"
CONTEXT_DIR="harness/runtime/context"
SPEC_FILE="docs/requirement-userauth-service.md"

if [ -z "$MODULE" ]; then
  echo "用法: $0 <模块名>"
  exit 1
fi

# 查找最新的设计交接文档
DESIGN_HANDOFF=$(ls -t "${CONTEXT_DIR}"/*-design-handoff.md 2>/dev/null | head -1)

if [ -z "$DESIGN_HANDOFF" ]; then
  echo "⚠️  未找到设计交接文档（harness/runtime/context/*-design-handoff.md）"
  echo "   如果此任务使用 doc/design/ 流程，请人工确认 spec 一致性。"
  exit 1
fi

echo "# Spec 对齐检查: ${MODULE}"
echo "  设计文档: ${DESIGN_HANDOFF}"
echo ""

# 检查是否引用了 spec 文件
if grep -q "requirement-userauth-service.md\|docs/requirement-userauth-service" "$DESIGN_HANDOFF" 2>/dev/null; then
  echo "✅ 设计文档引用了主 spec 文件"
else
  echo "❌ 设计文档未引用 docs/requirement-userauth-service.md"
  echo "   请在设计文档末尾标注对应的 spec 章节"
  exit 1
fi

# 检查是否引用了具体章节（如 3.2, 4.3 等）
SPEC_REFS=$(grep -oE '#{1,3}\s+[0-9]+(\.[0-9]+)+' "$DESIGN_HANDOFF" 2>/dev/null || true)
if [ -n "$SPEC_REFS" ]; then
  echo "✅ 设计文档引用了以下 spec 章节:"
  echo "$SPEC_REFS" | sed 's/^/    - /'
else
  echo "⚠️  未检测到具体 spec 章节引用"
  echo "   建议标注具体章节号，例如：对应 spec 3.2.5 EDD 触发条件"
fi

echo ""
echo "✅ Spec 对齐检查通过"
echo "   下一步：请 PM 人工确认设计方向无误后，执行 advance 进入 CODE 阶段"
