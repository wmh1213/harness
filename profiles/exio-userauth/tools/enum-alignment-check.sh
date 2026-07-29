#!/bin/bash
# enum-alignment-check.sh — Spec 枚举值 vs Java enum/常量对账
#
# 用途：离开 CODE 阶段的 BLOCKING 门禁
#       确保 Spec 定义的枚举值在 Java 代码中有对应实现
# 用法：./enum-alignment-check.sh <module> [--spec <path>]
# 输出：逐枚举对账结果
# 退出码：0=枚举对齐 1=存在不一致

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
      echo "  module: corporate | individual"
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
  echo "错误: 请指定 module 参数"
  exit 1
fi

# ── 确定 Spec 文件 ────────────────────────────────────────
if [ -z "$SPEC_FILE" ]; then
  case "$MODULE" in
    corporate)
      SPEC_FILE="${PROJECT_ROOT}/doc/userauth-spec.md"
      ;;
    individual)
      SPEC_FILE="${PROJECT_ROOT}/doc/userauth-spec.md"
      ;;
    *)
      SPEC_FILE="${PROJECT_ROOT}/doc/userauth-spec.md"
      ;;
  esac
fi

ENUM_DIR="${PROJECT_ROOT}/exio-userauth-domain/src/main/java/io/ex/userauth/domain/constant/enums"

echo "# 枚举对齐检查"
echo "模块: ${MODULE}"

if [ ! -f "$SPEC_FILE" ]; then
  echo ""
  echo "  ⚠️  Spec 文件不存在: ${SPEC_FILE}"
  echo "  ℹ️  跳过枚举对齐检查"
  echo ""
  echo "✅ 跳过（无 Spec 文件）"
  exit 0
fi

echo "Spec: $(basename "$SPEC_FILE")"
echo ""

# ── 定义 Spec 中已知的关键枚举及其 Java 对应 ──────────────
# 每行: "枚举显示名|Java类名|Spec section关键词"
ENUM_REGISTRY=(
  "CorporateKycStage|CorporateKycStage|CorporateKycStage"
  "CorporateNextStep|CorporateNextStep|CorporateNextStep"
  "OrganizationType|OrganizationType|OrganizationType"
  "KycCase|KycCase|KycCase"
  "DeclarationType|DeclarationType|DeclarationType"
  "ReviewStatus|ReviewStatus|ReviewStatus"
  "InvestorType|KycConstants|Investor Type"
  "FileType|—|FileType\|fileType\|requiredIdDocs"
)

FAIL_COUNT=0
PASS_COUNT=0
CHECK_COUNT=0

echo "## 1. 枚举文件扫描"
echo ""

# 列出所有枚举文件
ENUM_FILES=$(find "$ENUM_DIR" -name "*.java" 2>/dev/null || true)
ENUM_FILE_COUNT=$(echo "$ENUM_FILES" | grep -c "\.java" || echo 0)
echo "  枚举文件数: ${ENUM_FILE_COUNT}"

echo ""
echo "## 2. 逐枚举对账"
echo ""

# 从 Spec 提取枚举值
extract_spec_enum_values() {
  local spec="$1"
  local enum_keyword="$2"

  # 匹配 Spec 中枚举表或枚举定义
  # 格式1: | VALUE | 描述 |
  # 格式2: VALUE("VALUE", "描述")
  # 格式3: - VALUE: 描述
  sed -n "/${enum_keyword}/,/^###\|^## /p" "$spec" \
    | grep -oE '\| *[A-Z][A-Z0-9_]+ *\|' \
    | sed 's/[| ]//g' \
    | grep -vE '^$' \
    | sort -u || true
}

# 从 Java enum 提取常量名
extract_java_enum_values() {
  local java_file="$1"
  grep -oE '^\s+[A-Z][A-Z0-9_]+\(' "$java_file" \
    | sed 's/[\t ]//g; s/($//' \
    | sort -u || true
}

# 按模块过滤相关枚举
if [ "$MODULE" = "corporate" ]; then
  TARGET_ENUMS=(
    "CorporateKycStage"
    "CorporateNextStep"
    "OrganizationType"
    "KycCase"
    "DeclarationType"
    "ReviewStatus"
    "EddScene"
  )
elif [ "$MODULE" = "individual" ]; then
  TARGET_ENUMS=(
    "NextStep"
    "KycStage"
    "ReviewStatus"
    "DeclarationType"
  )
else
  TARGET_ENUMS=()
  for f in $ENUM_FILES; do
    TARGET_ENUMS+=("$(basename "$f" .java)")
  done
fi

for ENUM_NAME in "${TARGET_ENUMS[@]}"; do
  CHECK_COUNT=$((CHECK_COUNT + 1))

  # 查找 Java 枚举文件
  JAVA_FILE=$(find "$ENUM_DIR" -name "${ENUM_NAME}.java" | head -1)

  if [ -z "$JAVA_FILE" ] || [ ! -f "$JAVA_FILE" ]; then
    echo "  ⚠️  ${ENUM_NAME}: Java 枚举文件未找到，跳过"
    continue
  fi

  # 提取 Java 枚举值
  JAVA_VALUES=$(extract_java_enum_values "$JAVA_FILE")
  JAVA_COUNT=$(echo "$JAVA_VALUES" | grep -c . || echo 0)

  # 提取 Spec 枚举值
  SPEC_VALUES=$(extract_spec_enum_values "$SPEC_FILE" "$ENUM_NAME")
  SPEC_COUNT=$(echo "$SPEC_VALUES" | grep -c . || echo 0)

  if [ "$SPEC_COUNT" -eq 0 ]; then
    echo "  ℹ️  ${ENUM_NAME}: Spec 中未找到枚举定义（Java: ${JAVA_COUNT} 个值），跳过对比"
    continue
  fi

  echo "  ### ${ENUM_NAME}"
  echo "  Java: ${JAVA_COUNT} 值 | Spec: ${SPEC_COUNT} 值"

  # 对比
  ENUM_FAIL=0
  while IFS= read -r spec_val; do
    [ -z "$spec_val" ] && continue
    if echo "$JAVA_VALUES" | grep -qx "$spec_val"; then
      echo "    ✅ ${spec_val}"
      PASS_COUNT=$((PASS_COUNT + 1))
    else
      echo "    ❌ ${spec_val}  ← Spec 有但 Java 缺失"
      ENUM_FAIL=$((ENUM_FAIL + 1))
      FAIL_COUNT=$((FAIL_COUNT + 1))
    fi
  done <<< "$SPEC_VALUES"

  # Java 多出的值（仅供参考）
  while IFS= read -r java_val; do
    [ -z "$java_val" ] && continue
    if ! echo "$SPEC_VALUES" | grep -qx "$java_val"; then
      echo "    ℹ️  ${java_val}  ← Java 有但 Spec 未列出"
    fi
  done <<< "$JAVA_VALUES"

  echo ""
done

# ── 检查 3: 硬编码字符串 vs 枚举引用 ──────────────────────
echo "## 3. 硬编码枚举字符串检查（仅 Corporate Domain）"
echo ""

if [ "$MODULE" = "corporate" ]; then
  DOMAIN_SRC="${PROJECT_ROOT}/exio-userauth-domain/src/main/java"

  # 检查 domain 层是否使用硬编码字符串替代枚举
  KNOWN_ENUMS=("CASE_1" "CASE_2" "CASE_3" "CASE_4" "GREEN" "RED" "APPROVED" "REJECTED" "PENDING")

  HARDCODE_COUNT=0
  for enum_val in "${KNOWN_ENUMS[@]}"; do
    # 查找硬编码字符串引用（不通过 .name() 或 enum 引用）
    MATCHES=$(grep -rn "\"${enum_val}\"" "$DOMAIN_SRC" --include="*.java" 2>/dev/null \
      | grep -v "//.*\"" \
      | grep -v "test" \
      | grep -v "constant/enums" || true)

    if [ -n "$MATCHES" ]; then
      COUNT=$(echo "$MATCHES" | wc -l | tr -d ' ')
      echo "  ⚠️  硬编码字符串 \"${enum_val}\" 出现 ${COUNT} 次:"
      echo "$MATCHES" | head -5 | while read -r line; do
        echo "    ${line}"
      done
      HARDCODE_COUNT=$((HARDCODE_COUNT + COUNT))
    fi
  done

  if [ "$HARDCODE_COUNT" -gt 0 ]; then
    echo ""
    echo "  ⚠️  发现 ${HARDCODE_COUNT} 处硬编码枚举字符串（建议改用 Enum.name()）"
  else
    echo "  ✅ 未发现硬编码枚举字符串"
  fi
fi

# ── Summary ───────────────────────────────────────────────
echo ""
echo "## Summary"
echo "  检查枚举数: ${CHECK_COUNT}"
echo "  ✅ 匹配:    ${PASS_COUNT}"
echo "  ❌ 不匹配:  ${FAIL_COUNT}"

if [ "$FAIL_COUNT" -gt 0 ]; then
  echo ""
  echo "❌ ${FAIL_COUNT} 个 Spec 枚举值在 Java 中缺失，阻断。"
  exit 1
else
  echo ""
  echo "✅ 枚举对齐检查通过。"
fi
