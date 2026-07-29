#!/bin/bash
# valid-cascade-check.sh — 校验 Request DTO 中 @Valid 级联校验的完整性
#
# 使用者：开发工程师（编码时），架构师（review 时）
# 使用时机：代码提交前 / code review 前
# 扫描范围：所有 *Req.java 中带 List<X> 字段的 Request DTO
# 检查项：
#   1. List<X> 字段缺少 @Valid，但内部类字段有 @NotBlank/@NotNull → 级联失效
#   2. 内部类字段有校验需求但缺少 @NotBlank/@NotNull → 校验遗漏
# 输出：列出所有违规位置
#
# 用法：
#   ./valid-cascade-check.sh              # 全量扫描
#   ./valid-cascade-check.sh --changed    # 只检查本次 git 修改的 Request DTO
#   ./valid-cascade-check.sh <模块路径>   # 扫描指定目录

set -e

# ── 参数解析 ──
CHANGED_ONLY=false
CUSTOM_DIR=""

for arg in "$@"; do
  case "$arg" in
    --changed)
      CHANGED_ONLY=true
      ;;
    *)
      CUSTOM_DIR="$arg"
      ;;
  esac
done

SEARCH_DIR="${CUSTOM_DIR:-exio-userauth-userinterface/src/main/java}"

# ── 收集待检查文件 ──
if [ "$CHANGED_ONLY" = true ]; then
  FILES=$(git diff --name-only -- '*.java' | grep -E '.*Req\.java$' | grep -v test || true)
else
  FILES=$(find "$SEARCH_DIR" -name "*Req.java" -path "*/request/*" | grep -v test)
fi

if [ -z "$FILES" ]; then
  echo "没有找到 Request DTO 文件。"
  exit 0
fi

HAS_ERROR=0

echo "================================================================"
echo "检查项 1：List<X> 缺少 @Valid（内部类有校验注解时）"
echo "================================================================"

for file in $FILES; do
  # 找出文件中所有 static inner class 定义及其包含的校验注解
  # 先构建 "内部类名→有无校验注解" 的映射
  declare -A inner_class_has_validation

  current_inner=""
  while IFS= read -r line; do
    # 检测内部类开始
    if echo "$line" | grep -qE '^\s*(public\s+)?static\s+class\s+(\w+)'; then
      current_inner=$(echo "$line" | grep -oE 'static\s+class\s+(\w+)' | awk '{print $3}')
      inner_class_has_validation["$current_inner"]=0
      continue
    fi

    # 检测内部类结束（遇到下一个同缩进的 public/protected/private/}）
    if [ -n "$current_inner" ] && echo "$line" | grep -qE '^\s*(public|protected|private|}\s*$)'; then
      # 这里不重置，因为字段可能在 } 之后才结束，我们用缩进来判断
      :
    fi

    # 如果在内部类中且当前行有校验注解
    if [ -n "$current_inner" ] && echo "$line" | grep -qE '@NotBlank|@NotNull|@NotEmpty|@Size|@Pattern|@Email'; then
      inner_class_has_validation["$current_inner"]=1
    fi
  done < <(grep -n '' "$file" 2>/dev/null || true)

  # 检查每个 List<X> 字段
  while IFS= read -r list_line; do
    line_num=$(echo "$list_line" | cut -d: -f1)
    field_decl=$(echo "$list_line" | cut -d: -f2- | sed 's/^[[:space:]]*//')

    # 提取 List 泛型参数 X
    inner_type=$(echo "$field_decl" | grep -oE 'List<(\w+)>' | sed 's/List<//;s/>//')

    # 检查这个内部类是否有校验注解
    needs_valid=0
    for class_name in "${!inner_class_has_validation[@]}"; do
      if [ "$class_name" = "$inner_type" ] && [ "${inner_class_has_validation[$class_name]}" -eq 1 ]; then
        needs_valid=1
        break
      fi
    done

    # 只有内部类有校验注解时才需要 @Valid，跳过无需级联的 List
    if [ "$needs_valid" -eq 0 ]; then
      continue
    fi

    # 检查这个 List 字段上方最近注释是否有 @Valid
    prefix=$(sed -n "1,$((line_num-1))p" "$file")
    has_valid=0
    if echo "$prefix" | grep -q '@Valid' 2>/dev/null; then
      last_valid_line=$(echo "$prefix" | grep -n '@Valid' | tail -1 | cut -d: -f1)
      if [ -n "$last_valid_line" ] && [ $((line_num - last_valid_line)) -le 5 ]; then
        has_valid=1
      fi
    fi

    if [ "$has_valid" -eq 0 ]; then
      echo "MISSING_VALID: $file:$line_num List<$inner_type> 内部类有校验注解但 List 字段缺少 @Valid"
      HAS_ERROR=1
    fi
  done < <(grep -nE 'private\s+List<.*>\s+\w+;' "$file" 2>/dev/null || true)

  unset inner_class_has_validation
done

echo ""
echo "================================================================"
echo "检查项 2：内部类字段缺少 @NotBlank/@NotNull（当存在 @Valid 级联时）"
echo "================================================================"

for file in $FILES; do
  # 只有文件中有 @Valid 才检查（有级联校验需求）
  if ! grep -q '@Valid' "$file" 2>/dev/null; then
    continue
  fi

  in_inner_class=false
  while IFS= read -r line; do
    # 检测内部类开始（处理内部类的嵌套结构）
    if echo "$line" | grep -qE 'public static class \w+'; then
      in_inner_class=true
      continue
    fi

    # 检测内部类结束（非嵌套的 public 声明或 ）
    if [ "$in_inner_class" = true ] && echo "$line" | grep -qE '^\s*public\s+(static\s+)?(class|interface|enum)'; then
      in_inner_class=false
      continue
    fi

    if [ "$in_inner_class" = true ] && echo "$line" | grep -qE '^\s*private\s+String\s+\w+'; then
      line_num=$(echo "$line" | cut -d: -f1)
      field_name=$(echo "$line" | grep -oE 'String\s+(\w+)' | awk '{print $2}')

      # 向上5行检查是否有 @NotBlank
      start=$((line_num - 5))
      [ "$start" -lt 1 ] && start=1
      preceding=$(sed -n "${start},$((line_num-1))p" "$file")
      if ! echo "$preceding" | grep -qE '@NotBlank|@NotNull'; then
        echo "MISSING_NOTBLANK: $file:$line_num 字段 \"$field_name\" 在 @Valid 级联范围内但缺少 @NotBlank/@NotNull"
        HAS_ERROR=1
      fi
    fi
  done < <(grep -n '' "$file")
done

# ── 汇总 ──
echo ""
if [ "$HAS_ERROR" -eq 0 ]; then
  echo "✅ 全部检查通过。"
  exit 0
else
  echo "❌ 存在级联校验注解缺失，请修复后再提交。"
  exit 1
fi
