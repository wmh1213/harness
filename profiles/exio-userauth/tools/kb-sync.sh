#!/bin/bash
# kb-sync.sh — 将 lessons-learned 中的知识库更新建议同步到 .claude/memory/
#
# 用途：TEST_VALIDATION → DONE 的 ADVISORY 钩子
#       提示 PM 有未应用的知识建议，并自动提取到内存
# 用法：./kb-sync.sh <module>
# 退出码：0=完成（有建议则已同步，无建议则跳过）

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
HARNESS_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
PROJECT_ROOT="$(cd "${HARNESS_DIR}/.." && pwd)"
FEEDBACK_FILE="${HARNESS_DIR}/feedback/lessons-learned.md"
MEMORY_DIR="${PROJECT_ROOT}/.claude/memory"

echo "# 知识库同步检查"

if [ ! -f "$FEEDBACK_FILE" ]; then
  echo "  反馈文件不存在，跳过"
  exit 0
fi

# 提取所有"知识库更新建议"条目
SUGGESTIONS=$(grep -A5 "知识库更新建议" "$FEEDBACK_FILE" | grep -E "^-.*\S" || true)

if [ -z "$SUGGESTIONS" ]; then
  echo "  ✅ 没有未处理的知识库更新建议"
  exit 0
fi

echo ""
echo "  📋 发现以下知识库更新建议未处理："
echo ""
echo "$SUGGESTIONS" | while read -r line; do
  echo "    $line"
done

echo ""
echo "  💡 执行建议（自动写入 .claude/memory/）："

# 解析最新一条任务的知识库建议
LATEST_TASK=$(grep -E "^### \[.*\] \[TASK-[0-9]+\]" "$FEEDBACK_FILE" | tail -1)
if [ -n "$LATEST_TASK" ]; then
  TASK_ID=$(echo "$LATEST_TASK" | grep -oE "\[TASK-[0-9]+\]" | tr -d '[]')
  TASK_TITLE=$(echo "$LATEST_TASK" | sed 's/.*\] *//')

  # 获取该任务下的知识库建议文本
  KB_TEXT=$(sed -n "/$LATEST_TASK/,/^### /p" "$FEEDBACK_FILE" | \
    sed -n '/知识库更新建议/,/^### /p' | \
    grep -E "^-" || true)

  if [ -n "$KB_TEXT" ] && [ -n "$TASK_ID" ]; then
    # 写入 memory 文件
    MEMORY_FILE="${MEMORY_DIR}/feedback_kb_${TASK_ID}.md"
    {
      echo "---"
      echo "name: kb-suggestion-${TASK_ID}"
      echo "description: ${TASK_TITLE} 任务产生的知识库更新建议"
      echo "metadata:"
      echo "  type: feedback"
      echo "  source: lessons-learned"
      echo "---"
      echo ""
      echo "## 来源"
      echo "- 任务: ${TASK_ID}: ${TASK_TITLE}"
      echo "- 时间: $(echo "$LATEST_TASK" | grep -oE "[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}")"
      echo ""
      echo "## 知识库更新建议"
      echo "$KB_TEXT"
      echo ""
      echo "**处理状态**: 待应用"
    } > "$MEMORY_FILE"

    echo "  ✅ 已写入 ${MEMORY_FILE}"

    # 更新 MEMORY.md 索引
    INDEX_FILE="${MEMORY_DIR}/MEMORY.md"
    if [ -f "$INDEX_FILE" ]; then
      if ! grep -q "kb-suggestion-${TASK_ID}" "$INDEX_FILE"; then
        echo "- [${TASK_ID} 知识库建议](feedback_kb_${TASK_ID}.md) — ${TASK_TITLE}" >> "$INDEX_FILE"
        echo "  ✅ 已更新 MEMORY.md 索引"
      fi
    fi
  fi
fi

echo ""
echo "  ⚠️  知识库更新建议已记录到 .claude/memory/，请手动确认是否需要合并到 knowledge.md。"
echo "  下次 AI 会话时会自动加载这些建议。"
