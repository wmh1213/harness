#!/bin/bash
# config-checklist-generator.sh — 扫描配置引用并生成部署配置清单
#
# 用途：离开 DONE 阶段的 BLOCKING 门禁
#       确保所有 @Value、Kafka、Redis、Dubbo、Gateway 配置都有部署清单
# 用法：./config-checklist-generator.sh [module]
# 输出：部署配置清单 markdown
# 退出码：0=清单生成成功 1=扫描失败

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
HARNESS_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
PROJECT_ROOT="$(cd "${HARNESS_DIR}/.." && pwd)"

# ── 参数解析 ──────────────────────────────────────────────
MODULE="${1:-all}"

if [[ "$1" == "--help" || "$1" == "-h" ]]; then
  echo "用法: $0 [module]"
  echo "  module: corporate | individual | all (默认 all)"
  exit 0
fi

echo "# 部署配置清单"
echo "模块: ${MODULE}"
echo "生成时间: $(date '+%Y-%m-%d %H:%M')"
echo ""

SRC_DIR="${PROJECT_ROOT}"
DDL_DIR="${PROJECT_ROOT}/doc/db/gateway/migration"

TOTAL_ITEMS=0

# ── 1. Apollo @Value 配置 ────────────────────────────────
echo "## 1. Apollo 配置项 (@Value)"
echo ""
echo "| 配置 Key | 默认值 | 引用文件 | 行号 |"
echo "|---------|--------|---------|------|"

APOLLO_COUNT=0
while IFS= read -r line; do
  [ -z "$line" ] && continue
  FILE=$(echo "$line" | cut -d: -f1)
  LINENO=$(echo "$line" | cut -d: -f2)
  # 提取 ${key} 或 ${key:default}
  KEY_AND_DEFAULT=$(echo "$line" | grep -oE '\$\{[^}]+\}' | head -1 | sed 's/^\${//;s/}$//')

  if [ -n "$KEY_AND_DEFAULT" ]; then
    KEY=$(echo "$KEY_AND_DEFAULT" | cut -d: -f1)
    DEFAULT=$(echo "$KEY_AND_DEFAULT" | cut -d: -f2-)
    [ "$DEFAULT" = "$KEY" ] && DEFAULT="(无)"
    REL_FILE=$(echo "$FILE" | sed "s|${PROJECT_ROOT}/||")
    echo "| ${KEY} | ${DEFAULT} | ${REL_FILE} | ${LINENO} |"
    APOLLO_COUNT=$((APOLLO_COUNT + 1))
  fi
done < <(grep -rn '@Value\s*(' "$SRC_DIR"/exio-userauth-*/src/main/java --include="*.java" 2>/dev/null \
  | grep -v test || true)

if [ "$APOLLO_COUNT" -eq 0 ]; then
  echo "| (无) | - | - | - |"
fi
echo ""
echo "  合计: ${APOLLO_COUNT} 项"
echo ""
TOTAL_ITEMS=$((TOTAL_ITEMS + APOLLO_COUNT))

# ── 2. Kafka Topics ──────────────────────────────────────
echo "## 2. Kafka Topics"
echo ""
echo "| Topic 名称 | 方向 | 引用文件 | 行号 |"
echo "|-----------|------|---------|------|"

KAFKA_COUNT=0

# @KafkaListener topics
while IFS= read -r line; do
  [ -z "$line" ] && continue
  FILE=$(echo "$line" | cut -d: -f1)
  LINENO=$(echo "$line" | cut -d: -f2)
  TOPIC=$(echo "$line" | grep -oE 'topics\s*=\s*"[^"]*"' | sed 's/topics\s*=\s*"//;s/"$//')
  if [ -z "$TOPIC" ]; then
    TOPIC=$(echo "$line" | grep -oE 'topics\s*=\s*"\$\{[^}]+\}"' | sed 's/topics\s*=\s*"//;s/"$//')
  fi
  [ -z "$TOPIC" ] && continue
  REL_FILE=$(echo "$FILE" | sed "s|${PROJECT_ROOT}/||")
  echo "| ${TOPIC} | Consumer | ${REL_FILE} | ${LINENO} |"
  KAFKA_COUNT=$((KAFKA_COUNT + 1))
done < <(grep -rn '@KafkaListener' "$SRC_DIR"/exio-userauth-*/src/main/java --include="*.java" 2>/dev/null || true)

# kafkaTemplate.send
while IFS= read -r line; do
  [ -z "$line" ] && continue
  FILE=$(echo "$line" | cut -d: -f1)
  LINENO=$(echo "$line" | cut -d: -f2)
  TOPIC=$(echo "$line" | grep -oE '\.send\s*\(\s*"[^"]*"' | sed 's/.*send\s*(\s*"//;s/"$//')
  [ -z "$TOPIC" ] && continue
  REL_FILE=$(echo "$FILE" | sed "s|${PROJECT_ROOT}/||")
  echo "| ${TOPIC} | Producer | ${REL_FILE} | ${LINENO} |"
  KAFKA_COUNT=$((KAFKA_COUNT + 1))
done < <(grep -rn 'kafkaTemplate.*send' "$SRC_DIR"/exio-userauth-*/src/main/java --include="*.java" 2>/dev/null || true)

if [ "$KAFKA_COUNT" -eq 0 ]; then
  echo "| (无) | - | - | - |"
fi
echo ""
echo "  合计: ${KAFKA_COUNT} 项"
echo ""
TOTAL_ITEMS=$((TOTAL_ITEMS + KAFKA_COUNT))

# ── 3. Redis Key Patterns ────────────────────────────────
echo "## 3. Redis Key Patterns"
echo ""
echo "| Key 模式 | 操作类型 | 引用文件 | 行号 |"
echo "|---------|---------|---------|------|"

REDIS_COUNT=0
while IFS= read -r line; do
  [ -z "$line" ] && continue
  FILE=$(echo "$line" | cut -d: -f1)
  LINENO=$(echo "$line" | cut -d: -f2)
  # 提取 getBucket/getLock/getMap 后的字符串字面量
  KEY=$(echo "$line" | grep -oE '(getBucket|getLock|getMap)\s*\(\s*"[^"]*"' | sed 's/.*(\s*"//;s/"$//')
  [ -z "$KEY" ] && continue
  REL_FILE=$(echo "$FILE" | sed "s|${PROJECT_ROOT}/||")
  OP=$(echo "$line" | grep -oE 'getBucket|getLock|getMap')
  echo "| ${KEY}* | ${OP} | ${REL_FILE} | ${LINENO} |"
  REDIS_COUNT=$((REDIS_COUNT + 1))
done < <(grep -rn 'redisson.*get\(Bucket\|Lock\|Map\)' "$SRC_DIR"/exio-userauth-*/src/main/java --include="*.java" 2>/dev/null || true)

if [ "$REDIS_COUNT" -eq 0 ]; then
  echo "| (无) | - | - | - |"
fi
echo ""
echo "  合计: ${REDIS_COUNT} 项"
echo ""
TOTAL_ITEMS=$((TOTAL_ITEMS + REDIS_COUNT))

# ── 4. Dubbo References ──────────────────────────────────
echo "## 4. Dubbo 服务引用"
echo ""
echo "| 服务接口 | group | version | 引用文件 |"
echo "|---------|-------|---------|---------|"

DUBBO_COUNT=0
while IFS= read -r line; do
  [ -z "$line" ] && continue
  FILE=$(echo "$line" | cut -d: -f1)
  # 提取接口类名
  SERVICE=$(echo "$line" | grep -oE '@DubboReference[^)]*' | head -1 || true)
  REL_FILE=$(echo "$FILE" | sed "s|${PROJECT_ROOT}/||")

  GROUP=$(echo "$SERVICE" | grep -oE 'group\s*=\s*"[^"]*"' | sed 's/group\s*=\s*"//;s/"$//')
  VERSION=$(echo "$SERVICE" | grep -oE'version\s*=\s*"[^"]*"' | sed 's/version\s*=\s*"//;s/"$//')
  INTERFACE=$(echo "$line" | grep -oE 'private\s+\w+\s+\w+' | awk '{print $2" "$3}')

  [ -z "$SERVICE" ] && continue
  echo "| ${INTERFACE} | ${GROUP:-(默认)} | ${VERSION:-(默认)} | ${REL_FILE} |"
  DUBBO_COUNT=$((DUBBO_COUNT + 1))
done < <(grep -rn '@DubboReference' "$SRC_DIR"/exio-userauth-*/src/main/java --include="*.java" 2>/dev/null || true)

if [ "$DUBBO_COUNT" -eq 0 ]; then
  echo "| (无) | - | - | - |"
fi
echo ""
echo "  合计: ${DUBBO_COUNT} 项"
echo ""
TOTAL_ITEMS=$((TOTAL_ITEMS + DUBBO_COUNT))

# ── 5. Gateway Routes (SQL) ──────────────────────────────
echo "## 5. Gateway 路由注册 (service_api_config)"
echo ""
echo "| 路由路径 | 来源 SQL |"
echo "|---------|---------|"

GW_COUNT=0
if [ -d "$DDL_DIR" ]; then
  while IFS= read -r line; do
    [ -z "$line" ] && continue
    SQL_FILE=$(echo "$line" | cut -d: -f1)
    REL_SQL=$(echo "$SQL_FILE" | sed "s|${PROJECT_ROOT}/||")
    PATH_VAL=$(echo "$line" | grep -oE "'/api/v1/ip[^']*'" | sed "s/'//g")
    [ -z "$PATH_VAL" ] && continue
    echo "| ${PATH_VAL} | ${REL_SQL} |"
    GW_COUNT=$((GW_COUNT + 1))
  done < <(grep -rn 'service_api_config' "$DDL_DIR"/*.sql 2>/dev/null || true)
fi

if [ "$GW_COUNT" -eq 0 ]; then
  echo "| (无) | - |"
fi
echo ""
echo "  合计: ${GW_COUNT} 项"
echo ""
TOTAL_ITEMS=$((TOTAL_ITEMS + GW_COUNT))

# ── Summary ───────────────────────────────────────────────
echo "## Summary"
echo ""
echo "| 分类 | 数量 |"
echo "|------|------|"
echo "| Apollo 配置 | ${APOLLO_COUNT} |"
echo "| Kafka Topics | ${KAFKA_COUNT} |"
echo "| Redis Keys | ${REDIS_COUNT} |"
echo "| Dubbo 引用 | ${DUBBO_COUNT} |"
echo "| Gateway 路由 | ${GW_COUNT} |"
echo "| **合计** | **${TOTAL_ITEMS}** |"
echo ""

if [ "$TOTAL_ITEMS" -eq 0 ]; then
  echo "⚠️  未扫描到任何配置项，可能存在扫描问题。"
  exit 1
else
  echo "✅ 配置清单已生成（${TOTAL_ITEMS} 项），请确认所有项已纳入部署文档。"
fi
