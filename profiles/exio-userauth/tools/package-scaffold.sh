#!/bin/bash
# package-scaffold.sh — 根据设计文档创建分包结构
#
# 使用者：架构师
# 使用时机：设计文档完成后，通知 PM 前
# 用法：./package-scaffold.sh <模块名> <接口列表>
# 输出：在 src/ 各模块下创建包目录和空接口文件
#
# 示例：./package-scaffold.sh retail "RetailAssessmentFacade,RetailScoreService"

set -e

MODULE="$1"
INTERFACES="$2"

if [ -z "$MODULE" ]; then
  echo "用法: $0 <模块名> <接口列表(逗号分隔)>"
  exit 1
fi

BASE_PKG="exio-userauth"
DOMAIN_BASE="exio-userauth-domain/src/main/java/io/ex/userauth/domain/${MODULE}"
APP_BASE="exio-userauth-application/src/main/java/io/ex/userauth/application"
UI_BASE="exio-userauth-userinterface/src/main/java/io/ex/userauth/userinterface"
INFRA_BASE="exio-userauth-infrastructure/src/main/java/io/ex/userauth/infrastructure"

echo "创建分包结构: ${MODULE}"
echo ""

# Domain 层
for SUB in entity bo dao service; do
  DIR="${DOMAIN_BASE}/${SUB}"
  mkdir -p "$DIR"
  echo "  创建: ${DIR}/"
done

# Application 层
APP_DIR="${APP_BASE}"
mkdir -p "$APP_DIR"
echo "  创建: ${APP_DIR}/"

# UserInterface 层
UI_DIR="${UI_BASE}"
mkdir -p "$UI_DIR"
echo "  创建: ${UI_DIR}/"

# Infrastructure 层
INFRA_DIR="${INFRA_BASE}"
mkdir -p "$INFRA_DIR"
echo "  创建: ${INFRA_DIR}/"

echo ""
echo "分包结构已创建。"
echo ""
echo "下一步："
echo "1. 在各包下创建基础接口文件（仅方法签名，不写实现）"
echo "2. 通知 PM 分包完成，解锁开发启动"
