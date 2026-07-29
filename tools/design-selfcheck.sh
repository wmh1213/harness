#!/bin/bash
# Validate the minimum structure and traceability of a design document.

set -e

HARNESS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
source "$HARNESS_DIR/lib/config.sh"

MODULE="${1:-}"
if [ -z "$MODULE" ]; then
  echo "Usage: $0 <module>"
  exit 1
fi

DESIGN_ROOT="$(harness_config_get "paths.design" "docs/design")"
DESIGN_FILE="$(harness_abs_path "${DESIGN_ROOT}/${MODULE}/design.md")"

if [ ! -f "$DESIGN_FILE" ]; then
  echo "Design document does not exist: ${DESIGN_ROOT}/${MODULE}/design.md"
  exit 1
fi

PASS=0
FAIL=0

check_section() {
  local label="$1"
  local pattern="$2"
  echo -n "$label ... "
  if grep -qiE "^#{1,6}[[:space:]].*(${pattern})" "$DESIGN_FILE"; then
    echo "✅"
    PASS=$((PASS + 1))
  else
    echo "❌ missing section"
    FAIL=$((FAIL + 1))
  fi
}

echo "# Design check: $MODULE"
echo ""
check_section "1. Overview" "overview|summary|context|模块概述|背景"
check_section "2. Requirements or rules" "requirements?|rules?|业务规则|需求"
check_section "3. Proposed design" "design|architecture|interfaces?|solution|接口设计|方案|架构"
check_section "4. Data or state" "data|state|model|storage|数据|状态|模型"
check_section "5. Failure handling" "error|failure|exception|fallback|错误|异常|失败|降级"
check_section "6. Verification" "acceptance|verification|testing|test plan|验收|验证|测试"
check_section "7. References" "references?|sources?|traceability|知识引用|来源|追踪"

echo -n "8. Contains at least one verifiable acceptance item ... "
if grep -qiE "given|when|then|must|shall|验收|必须|应当" "$DESIGN_FILE"; then
  echo "✅"
  PASS=$((PASS + 1))
else
  echo "❌"
  FAIL=$((FAIL + 1))
fi

echo -n "9. Contains at least one source or specification reference ... "
MIN_SOURCES="$(harness_config_get "checks.min_design_sources" "2")"
SOURCE_COUNT="$(grep -ciE "https?://|[^[:space:]]+\\.md|spec|requirement|source|reference|来源|参考" "$DESIGN_FILE" || true)"
if [ "$SOURCE_COUNT" -ge "$MIN_SOURCES" ]; then
  echo "✅ (${SOURCE_COUNT})"
  PASS=$((PASS + 1))
else
  echo "❌ (${SOURCE_COUNT}, requires ${MIN_SOURCES})"
  FAIL=$((FAIL + 1))
fi

echo -n "10. Read-only endpoints do not describe write side effects ... "
READ_ONLY_LINES="$(grep -iE "GET|read-only|只读" "$DESIGN_FILE" || true)"
if [ -z "$READ_ONLY_LINES" ] || ! echo "$READ_ONLY_LINES" | grep -qiE "create|write|update|delete|insert|创建|写入|更新|删除|提交"; then
  echo "✅"
  PASS=$((PASS + 1))
else
  echo "❌ possible write side effect on a read-only path"
  FAIL=$((FAIL + 1))
fi

echo -n "11. Write operations state an idempotency decision ... "
WRITE_COUNT="$(grep -ciE "POST|PUT|PATCH|create|insert|update|write|创建|写入|更新|提交" "$DESIGN_FILE" || true)"
if [ "$WRITE_COUNT" -eq 0 ]; then
  echo "✅ not applicable"
  PASS=$((PASS + 1))
elif grep -qiE "idempoten|unique|dedup|request.?id|state check|lock|not applicable|幂等|唯一|去重|状态检查|锁|不适用" "$DESIGN_FILE"; then
  echo "✅"
  PASS=$((PASS + 1))
else
  echo "❌ no idempotency decision found"
  FAIL=$((FAIL + 1))
fi

echo -n "12. Failure handling is explicit ... "
if grep -qiE "timeout|retry|rollback|compensat|fallback|error|failure|exception|超时|重试|回滚|补偿|降级|错误|异常|失败" "$DESIGN_FILE"; then
  echo "✅"
  PASS=$((PASS + 1))
else
  echo "❌"
  FAIL=$((FAIL + 1))
fi

API_PATH_REGEX="$(harness_config_get "checks.api_path_regex" "")"
if [ -n "$API_PATH_REGEX" ]; then
  echo -n "13. Interface paths match configured API regex ... "
  if grep -qE "$API_PATH_REGEX" "$DESIGN_FILE"; then
    echo "✅"
    PASS=$((PASS + 1))
  else
    echo "❌ expected pattern: $API_PATH_REGEX"
    FAIL=$((FAIL + 1))
  fi
fi

TOTAL=$((PASS + FAIL))
echo ""
echo "Result: ${PASS}/${TOTAL} passed"
if [ "$FAIL" -gt 0 ]; then
  echo "❌ Design check failed with ${FAIL} issue(s)."
  exit 1
fi
echo "✅ Design check passed."
