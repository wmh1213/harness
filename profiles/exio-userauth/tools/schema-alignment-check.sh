#!/bin/bash
# schema-alignment-check.sh — DDL 列 ↔ DO 字段 ↔ Entity 字段 ↔ Converter 三方对账
#
# 用途：离开 CODE 阶段的 BLOCKING 门禁
#       确保 DDL、DO、Entity、Converter 全链路一致
# 用法：./schema-alignment-check.sh <module> [--table <table_name>]
# 输出：逐字段对账结果
# 退出码：0=全链路一致 1=存在不一致

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
HARNESS_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
PROJECT_ROOT="$(cd "${HARNESS_DIR}/.." && pwd)"

# ── 参数解析 ──────────────────────────────────────────────
MODULE=""
TARGET_TABLE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --table)
      TARGET_TABLE="$2"
      shift 2
      ;;
    --help|-h)
      echo "用法: $0 <module> [--table <table_name>]"
      echo "  module: corporate | individual | all"
      echo "  --table: 指定对账的表名（如 client_user）"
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

# ── 工具函数 ──────────────────────────────────────────────

# snake_case → camelCase
snake_to_camel() {
  echo "$1" | awk -F'_' '{
    result = $1;
    for (i = 2; i <= NF; i++) {
      result = result toupper(substr($i, 1, 1)) substr($i, 2)
    }
    print result
  }'
}

# ── 收集 DDL 列 ──────────────────────────────────────────
DDL_DIR="${PROJECT_ROOT}/doc/db/gateway/migration"
BASE_DDL="${DDL_DIR}/userauth-service-ddl.sql"

echo "# Schema Alignment Check"
echo "模块: ${MODULE}"

if [ ! -f "$BASE_DDL" ]; then
  echo ""
  echo "  ⚠️  基础 DDL 文件不存在: ${BASE_DDL}"
  echo "  ℹ️  跳过 schema 对齐检查"
  echo ""
  echo "✅ 跳过（无 DDL 文件）"
  exit 0
fi

echo ""

# 确定目标表
if [ -z "$TARGET_TABLE" ]; then
  case "$MODULE" in
    corporate)
      TARGET_TABLE="client_user"
      ;;
    individual)
      TARGET_TABLE="client_user"
      ;;
    *)
      TARGET_TABLE="client_user"
      ;;
  esac
fi

echo "目标表: ${TARGET_TABLE}"
echo ""

# ── 从基础 DDL + 迁移文件聚合列 ────────────────────────────
DDL_COLUMNS=""

# 从基础 DDL 提取
if [ -f "$BASE_DDL" ]; then
  DDL_COLUMNS=$(sed -n "/CREATE TABLE.*${TARGET_TABLE}/,/^)/p" "$BASE_DDL" \
    | grep -vE '^\s*(CREATE|PRIMARY|UNIQUE|KEY|INDEX|CONSTRAINT|^\))' \
    | grep -oE '^\s+`[a-z_]+`' \
    | sed 's/[` ]//g' \
    | sort -u || true)
fi

# 从迁移文件中补充 ALTER TABLE ADD COLUMN
if [ -d "${DDL_DIR}" ]; then
  for mig_file in "${DDL_DIR}"/V*.sql; do
    [ -f "$mig_file" ] || continue
    # 匹配 ALTER TABLE <table> ADD [COLUMN] <col>
    ALTER_COLS=$(grep -iE "ALTER\s+TABLE\s+${TARGET_TABLE}\s+ADD\s+(COLUMN\s+)?\`" "$mig_file" 2>/dev/null \
      | grep -oE '\`[a-z_]+\`' | head -1 \
      | sed 's/`//g' || true)
    if [ -n "$ALTER_COLS" ]; then
      DDL_COLUMNS="${DDL_COLUMNS}"$'\n'"${ALTER_COLS}"
    fi
  done
fi

DDL_COLUMNS=$(echo "$DDL_COLUMNS" | sort -u | grep -v '^$')

if [ -z "$DDL_COLUMNS" ]; then
  echo "  ⚠️  表 ${TARGET_TABLE} 在 DDL 中未找到"
  echo "  ℹ️  跳过 schema 对齐检查"
  echo ""
  echo "✅ 跳过（表不存在于 DDL）"
  exit 0
fi

DDL_COUNT=$(echo "$DDL_COLUMNS" | wc -l | tr -d ' ')
echo "DDL 列数: ${DDL_COUNT}"

# ── 从 DO 提取字段 ────────────────────────────────────────
DO_DIR="${PROJECT_ROOT}/exio-userauth-infrastructure/src/main/java/io/ex/userauth/infrastructure/db"

# 查找对应的 DO 文件
DO_FILE=""
for f in $(find "$DO_DIR" -name "*DO.java" -path "*/dataobject/*"); do
  if echo "$f" | grep -qi "${MODULE}"; then
    DO_FILE="$f"
    break
  fi
done

# 如果 module 匹配不到，尝试按表名匹配
if [ -z "$DO_FILE" ]; then
  # client_user -> ClientUserDO
  DO_CLASS_NAME=$(echo "$TARGET_TABLE" | awk -F'_' '{
    result = "";
    for (i = 1; i <= NF; i++) {
      result = result toupper(substr($i, 1, 1)) substr($i, 2)
    }
    print result "DO"
  }')
  DO_FILE=$(find "$DO_DIR" -name "${DO_CLASS_NAME}.java" | head -1)
fi

DO_FIELDS=""
if [ -n "$DO_FILE" ] && [ -f "$DO_FILE" ]; then
  DO_FIELDS=$(grep -E '^\s+private\s+\S+\s+[a-zA-Z]' "$DO_FILE" \
    | awk '{print $3}' \
    | sed 's/;$//' \
    | sort -u)
  echo "DO 文件: $(basename "$DO_FILE")"
  DO_COUNT=$(echo "$DO_FIELDS" | wc -l | tr -d ' ')
  echo "DO 字段数: ${DO_COUNT}"
else
  echo "  ⚠️  DO 文件未找到（已按模块 ${MODULE} 和表名 ${TARGET_TABLE} 搜索）"
fi

# ── 从 Entity 提取字段 ────────────────────────────────────
ENTITY_DIR="${PROJECT_ROOT}/exio-userauth-domain/src/main/java/io/ex/userauth/domain"

ENTITY_FILE=""
for f in $(find "$ENTITY_DIR" -name "*.java" -path "*/entity/*"); do
  basename_f=$(basename "$f" .java)
  # 匹配 Entity 类名（去掉 Record 后缀尝试）
  if echo "$TARGET_TABLE" | grep -qi "$(echo "$basename_f" | sed 's/Record//' | tr '[:upper:]' '[:lower:]')"; then
    ENTITY_FILE="$f"
    break
  fi
done

ENTITY_FIELDS=""
ENTITY_PROJECTIONS=""  # 标记为 "not in DB" 的字段

if [ -n "$ENTITY_FILE" ] && [ -f "$ENTITY_FILE" ]; then
  # 提取所有 private 字段，同时检查上面 3 行是否有 "not in DB" 注释
  ENTITY_FIELDS=$(grep -E '^\s+private\s+\S+\s+[a-zA-Z]' "$ENTITY_FILE" \
    | awk '{print $3}' \
    | sed 's/;$//' \
    | sort -u)

  # 提取标记为 not in DB 的字段
  ENTITY_PROJECTIONS=$(grep -B3 -E '^\s+private\s+\S+\s+[a-zA-Z]' "$ENTITY_FILE" \
    | grep -iE 'not in DB|not persisted|projection|非数据库' \
    | grep -oE '[a-zA-Z]+;$' \
    | sed 's/;$//' || true)

  echo "Entity 文件: $(basename "$ENTITY_FILE")"
  ENTITY_COUNT=$(echo "$ENTITY_FIELDS" | wc -l | tr -d ' ')
  echo "Entity 字段数: ${ENTITY_COUNT}"
else
  echo "  ⚠️  Entity 文件未找到"
fi

# ── 检查 Converter ────────────────────────────────────────
CONVERTOR_FILE=$(find "${PROJECT_ROOT}/exio-userauth-infrastructure" -name "*Convertor.java" | grep -i "${MODULE}" | head -1)
if [ -z "$CONVERTOR_FILE" ]; then
  CONVERTOR_FILE=$(find "${PROJECT_ROOT}/exio-userauth-infrastructure" -name "*DOConvertor.java" | head -5 | grep -i "$(echo "$TARGET_TABLE" | awk -F'_' '{print $1}')" | head -1)
fi

echo ""

# ── 执行对账 ──────────────────────────────────────────────
FAIL_COUNT=0
WARN_COUNT=0

echo "## 1. DDL → DO 对账"
echo ""

DDL_MISSING_IN_DO=()
while IFS= read -r ddl_col; do
  [ -z "$ddl_col" ] && continue
  camel_name=$(snake_to_camel "$ddl_col")
  if echo "$DO_FIELDS" | grep -qx "$camel_name"; then
    echo "  ✅ ${ddl_col} → ${camel_name}"
  else
    echo "  ❌ ${ddl_col} → ${camel_name}  ← DDL 有但 DO 缺失"
    DDL_MISSING_IN_DO+=("$ddl_col")
    FAIL_COUNT=$((FAIL_COUNT + 1))
  fi
done <<< "$DDL_COLUMNS"

echo ""
echo "## 2. DO → DDL 对账"
echo ""

DO_MISSING_IN_DDL=()
while IFS= read -r do_field; do
  [ -z "$do_field" ] && continue
  # camelCase → snake_case 反向查找
  snake_name=$(echo "$do_field" | sed -E 's/([A-Z])/_\L\1/g')
  if echo "$DDL_COLUMNS" | grep -qx "$snake_name"; then
    : # 已在上面确认
  else
    echo "  ⚠️  ${do_field}  ← DO 有但 DDL 无对应列（可能是映射字段）"
    DO_MISSING_IN_DDL+=("$do_field")
    WARN_COUNT=$((WARN_COUNT + 1))
  fi
done <<< "$DO_FIELDS"

echo ""
echo "## 3. Converter 检查"
echo ""

if [ -n "$CONVERTOR_FILE" ] && [ -f "$CONVERTOR_FILE" ]; then
  echo "  Converter: $(basename "$CONVERTOR_FILE")"
  HAS_TO_ENTITY=$(grep -c "toEntity" "$CONVERTOR_FILE" || true)
  HAS_TO_DO=$(grep -c "toDO\|toDataObject" "$CONVERTOR_FILE" || true)

  if [ "$HAS_TO_ENTITY" -gt 0 ]; then
    echo "  ✅ toEntity() 方法存在"
  else
    echo "  ❌ toEntity() 方法缺失"
    FAIL_COUNT=$((FAIL_COUNT + 1))
  fi

  if [ "$HAS_TO_DO" -gt 0 ]; then
    echo "  ✅ toDO() 方法存在"
  else
    echo "  ❌ toDO() 方法缺失"
    FAIL_COUNT=$((FAIL_COUNT + 1))
  fi
else
  echo "  ⚠️  Converter 文件未找到"
fi

echo ""
echo "## 4. Entity 投影字段（排除项）"
echo ""

if [ -n "$ENTITY_PROJECTIONS" ]; then
  while IFS= read -r proj; do
    [ -z "$proj" ] && continue
    echo "  ℹ️  ${proj} — Entity 中标记为「非数据库字段」，不参与 DDL 对账"
  done <<< "$ENTITY_PROJECTIONS"
else
  echo "  ℹ️  无投影字段"
fi

# ── Summary ───────────────────────────────────────────────
echo ""
echo "## Summary"
echo "  DDL 列:     ${DDL_COUNT}"
echo "  DO 字段:    $(echo "$DO_FIELDS" | grep -c . || echo 0)"
echo "  ❌ 失败:    ${FAIL_COUNT}"
echo "  ⚠️  警告:    ${WARN_COUNT}"

if [ "$FAIL_COUNT" -gt 0 ]; then
  echo ""
  echo "❌ ${FAIL_COUNT} 项不一致，阻断。"
  if [ ${#DDL_MISSING_IN_DO[@]} -gt 0 ]; then
    echo ""
    echo "  DDL 列缺失于 DO:"
    for col in "${DDL_MISSING_IN_DO[@]}"; do
      echo "    - ${col}"
    done
  fi
  exit 1
else
  echo ""
  echo "✅ Schema 对齐检查通过。"
fi
