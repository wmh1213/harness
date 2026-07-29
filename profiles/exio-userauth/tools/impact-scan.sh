#!/bin/bash
# impact-scan.sh — 代码变更影响范围分析
#
# 基于 git diff + grep 的机械分析，不依赖 AI。
# 检测：本次修改的共享方法，被哪些现有流程调用，测试覆盖是否完整。
#
# 用法：./impact-scan.sh
# 输出：调用链影响报告

set -e

SRC_DIRS="exio-userauth-domain/src exio-userauth-application/src exio-userauth-userinterface/src exio-userauth-infrastructure/src"

echo "# 影响范围分析"
echo "  基于 git diff（与 HEAD 对比）"
echo ""

# ── 1. 提取本次修改的 Java 文件和方法 ──
CHANGED_FILES=$(git diff HEAD~1 --name-only -- "*.java" 2>/dev/null || git diff --name-only -- "*.java" || true)

if [ -z "$CHANGED_FILES" ]; then
  echo "ℹ️  未检测到 Java 文件变更（或不在 git 仓库中）"
  exit 0
fi

echo "## 1. 变更文件"
echo "$CHANGED_FILES" | sed 's/^/   /'
echo ""

# ── 2. 提取被修改的共享方法 ──
echo "## 2. 修改的共享方法（有外部调用方）"
echo ""

FOUND=0
while IFS= read -r file; do
  [ -z "$file" ] && continue
  [ ! -f "$file" ] && continue

  # 从 diff hunk 头中提取方法名
  while IFS= read -r hunk; do
    # 匹配 @@ -xxx,xx +xxx,xx @@ methodName 或 class 上下文
    method=$(echo "$hunk" | grep -oE '[a-zA-Z]+\((.*)\)' | head -1 || true)
    [ -z "$method" ] && method=$(echo "$hunk" | grep -oE '\s+([a-zA-Z]+)\s*\(' | head -1 | tr -d ' (')
    [ -z "$method" ] && continue

    # 去掉参数名只留方法名
    method_name=$(echo "$method" | sed 's/(.*//')

    # 排除 getter/setter/toString/构造等
    case "$method_name" in
      get*|set*|toString|hashCode|equals|canEqual|builder|of|from|valueOf) continue ;;
    esac

    # 在 src/main 中搜索调用方（排除自身文件）
    CALLERS=""
    for src in $SRC_DIRS; do
      callers=$(grep -rl "\b${method_name}\(" "$src" 2>/dev/null | grep -v "$(dirname $file)" | head -5 || true)
      if [ -n "$callers" ]; then
        CALLERS="$CALLERS $callers"
      fi
    done

    if [ -n "$CALLERS" ]; then
      FOUND=$((FOUND + 1))
      echo "  🔸 ${method} (in ${file})"
      echo "     调用方:"
      echo "$CALLERS" | tr ' ' '\n' | sed 's/^/        /'

      # 检查调用方所在模块是否有对应的测试
      for caller in $CALLERS; do
        module=$(echo "$caller" | cut -d'/' -f1-2)
        test_file=$(find "${module}/test" -name "*Test*.java" 2>/dev/null | head -1 || true)
        if [ -z "$test_file" ]; then
          echo "        ⚠️  此调用方所在模块缺少测试文件"
        fi
      done
      echo ""
    fi
  done < <(git diff HEAD~1 -- "$file" 2>/dev/null | grep "^@@" || true)

done <<< "$CHANGED_FILES"

if [ "$FOUND" -eq 0 ]; then
  echo "  ✅ 未检测到共享方法变更（所有改动均为内部私有方法或新增代码）"
  exit 0
fi

echo "## 3. 结论"
echo "   检测到 ${FOUND} 个共享方法被修改，影响以上调用方。"
echo "   请在 CODE_REVIEW 前逐行确认每个调用方不受影响，"
echo "   或已有足够的测试覆盖来验证回归。"
echo ""
