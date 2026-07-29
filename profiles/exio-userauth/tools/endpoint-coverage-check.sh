#!/bin/bash
# endpoint-coverage-check.sh — Spec API 汇总表 vs Controller @RequestMapping 端点对账
#
# 用途：离开 CODE_REVIEW 阶段的 BLOCKING 门禁
#       确保所有 Spec 定义的 REST 端点都在 Controller 中有对应实现
# 用法：./endpoint-coverage-check.sh <module> [--spec <path>]
# 输出：逐端点 PASS/FAIL 对比结果
# 退出码：0=全部覆盖 1=存在遗漏端点

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
HARNESS_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
PROJECT_ROOT="$(cd "${HARNESS_DIR}/.." && pwd)"

# ── 参数解析 ──────────────────────────────────────────────
MODULE=""
SPEC_FILE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --spec)
      SPEC_FILE="$2"
      shift 2
      ;;
    --help|-h)
      echo "用法: $0 <module> [--spec <spec-path>]"
      echo "  module: corporate | individual | all"
      echo "  --spec: 手动指定 Spec 文件路径"
      exit 0
      ;;
    *)
      MODULE="$1"
      shift
      ;;
  esac
done

if [ -z "$MODULE" ]; then
  echo "错误: 请指定 module 参数 (corporate | individual | all)"
  exit 1
fi

# ── 确定 Spec 文件 ────────────────────────────────────────
if [ -z "$SPEC_FILE" ]; then
  CORPORATE_SPEC="${PROJECT_ROOT}/doc/userauth-spec.md"
  INDIVIDUAL_SPEC="${PROJECT_ROOT}/doc/userauth-spec.md"

  case "$MODULE" in
    corporate)
      SPEC_FILE="$CORPORATE_SPEC"
      ;;
    individual)
      SPEC_FILE="$INDIVIDUAL_SPEC"
      ;;
    all)
      SPEC_FILE="ALL"
      ;;
    *)
      # 尝试按名称匹配
      SPEC_FILE="$CORPORATE_SPEC"
      ;;
  esac
fi

# ── 从 Spec 提取端点 ─────────────────────────────────────
extract_spec_endpoints() {
  local spec="$1"
  if [ ! -f "$spec" ]; then
    echo "⚠️  Spec 文件不存在: $spec" >&2
    return
  fi

  # 提取 "接口汇总表" section 中的端点行
  # 格式: | GET | /api/v1/ip/corporate/status | 说明 | 权限 |
  sed -n '/接口汇总表/,/^### [^#]/p' "$spec" \
    | grep -E '^\| *(GET|POST|PUT|DELETE)' \
    | awk -F'|' '{
        gsub(/^[ \t]+|[ \t]+$/, "", $2);
        gsub(/^[ \t]+|[ \t]+$/, "", $3);
        method=$2; path=$3;
        gsub(/^\/api\/v1\/ip/, "", path);
        print method "\t" path
      }'
}

# ── 从 Controller 提取端点 ────────────────────────────────
extract_controller_endpoints() {
  local controller_dir="${PROJECT_ROOT}/exio-userauth-userinterface/src/main/java/io/ex/userauth/userinterface/controller"

  if [ ! -d "$controller_dir" ]; then
    echo "⚠️  Controller 目录不存在: $controller_dir" >&2
    return
  fi

  find "$controller_dir" -name "*Controller.java" | while read -r file; do
    # 排除 Webhook Controller（内部回调，不在 Spec API 表中）
    local basename
    basename=$(basename "$file")
    if echo "$basename" | grep -qiE "webhook|callback"; then
      continue
    fi

    # 提取 class 级 @RequestMapping 前缀
    local prefix=""
    prefix=$(grep -E '@RequestMapping\s*\(\s*"([^"]*)"' "$file" | head -1 | grep -oE '"[^"]*"' | tr -d '"' || true)

    # 提取 method 级 @GetMapping/@PostMapping/@PutMapping/@DeleteMapping
    # 情况1: @GetMapping("/path") 或 @GetMapping(value = "/path")
    grep -oE '@(Get|Post|Put|Delete)Mapping\s*\(\s*(value\s*=\s*)?"[^"]*"' "$file" 2>/dev/null \
      | sed -E 's/@(Get|Post|Put|Delete)Mapping\s*\(\s*(value\s*=\s*)?"/\1\t/' \
      | sed 's/"$//' \
      | while IFS=$'\t' read -r method path; do
          method=$(echo "$method" | tr '[:lower:]' '[:upper:]')
          local full_path="${prefix}${path}"
          echo -e "${method}\t${full_path}"
        done

    # 情况2: @GetMapping 无参数（映射到前缀本身），匹配 @GetMapping 或 @GetMapping()
    grep -E '^\s+@(Get|Post|Put|Delete)Mapping\s*(\(\s*\))?\s*$' "$file" 2>/dev/null \
      | grep -oE '(Get|Post|Put|Delete)Mapping' \
      | sed -E 's/Mapping//' \
      | while read -r method; do
          method=$(echo "$method" | tr '[:lower:]' '[:upper:]')
          echo -e "${method}\t${prefix}"
        done
  done
}

# ── 主逻辑 ────────────────────────────────────────────────
echo "# 端点覆盖率检查"
echo "模块: ${MODULE}"
echo ""

FAIL_COUNT=0
PASS_COUNT=0
MISSING=()

# 收集 Spec 端点
SPEC_ENDPOINTS=""
if [ "$SPEC_FILE" = "ALL" ]; then
  SPEC_ENDPOINTS=$(extract_spec_endpoints "$CORPORATE_SPEC")
  SPEC_ENDPOINTS="${SPEC_ENDPOINTS}"$'\n'"$(extract_spec_endpoints "$INDIVIDUAL_SPEC")"
else
  SPEC_ENDPOINTS=$(extract_spec_endpoints "$SPEC_FILE")
fi

# 收集 Controller 端点
CONTROLLER_ENDPOINTS=$(extract_controller_endpoints)

# 规范化端点用于比较（去掉尾斜杠，统一大小写）
normalize() {
  echo "$1" | tr '[:upper:]' '[:lower:]' | sed 's:/*$::'
}

echo "## 1. Spec → Controller 逐端点对账"
echo ""

while IFS=$'\t' read -r method path; do
  [ -z "$method" ] && continue

  normalized=$(normalize "${method} ${path}")

  # 在 Controller 端点中查找匹配
  found=false
  while IFS=$'\t' read -r c_method c_path; do
    [ -z "$c_method" ] && continue
    c_normalized=$(normalize "${c_method} ${c_path}")
    if [ "$normalized" = "$c_normalized" ]; then
      found=true
      break
    fi
  done <<< "$CONTROLLER_ENDPOINTS"

  if $found; then
    echo "  ✅ ${method} ${path}"
    PASS_COUNT=$((PASS_COUNT + 1))
  else
    echo "  ❌ ${method} ${path}  ← Spec 有但 Controller 缺失"
    MISSING+=("${method} ${path}")
    FAIL_COUNT=$((FAIL_COUNT + 1))
  fi
done <<< "$SPEC_ENDPOINTS"

echo ""
echo "## 2. Controller 端点不在 Spec 中（仅供参考）"
echo ""

WARN_COUNT=0
while IFS=$'\t' read -r method path; do
  [ -z "$method" ] && continue
  normalized=$(normalize "${method} ${path}")

  found=false
  while IFS=$'\t' read -r s_method s_path; do
    [ -z "$s_method" ] && continue
    s_normalized=$(normalize "${s_method} ${s_path}")
    if [ "$normalized" = "$s_normalized" ]; then
      found=true
      break
    fi
  done <<< "$SPEC_ENDPOINTS"

  if ! $found; then
    echo "  ℹ️  ${method} ${path}  ← Controller 有但 Spec 未列出"
    WARN_COUNT=$((WARN_COUNT + 1))
  fi
done <<< "$CONTROLLER_ENDPOINTS"

echo ""
echo "## Summary"
echo "  Spec 端点: $((PASS_COUNT + FAIL_COUNT))"
echo "  ✅ 已覆盖: ${PASS_COUNT}"
echo "  ❌ 缺失:   ${FAIL_COUNT}"
echo "  ℹ️  额外:   ${WARN_COUNT}"

if [ "$FAIL_COUNT" -gt 0 ]; then
  echo ""
  echo "❌ ${FAIL_COUNT} 个 Spec 端点在 Controller 中未找到实现，阻断。"
  echo ""
  echo "缺失端点:"
  for ep in "${MISSING[@]}"; do
    echo "  - ${ep}"
  done
  exit 1
else
  echo ""
  echo "✅ 所有 Spec 端点均有 Controller 实现。"
fi
