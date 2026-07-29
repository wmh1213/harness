#!/bin/bash
# List project knowledge relevant to a module.

set -e

HARNESS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
source "$HARNESS_DIR/lib/config.sh"

MODULE="${1:-}"
if [ -z "$MODULE" ]; then
  echo "Usage: $0 <module>"
  exit 1
fi

KNOWLEDGE_PATH="$(harness_config_get "paths.knowledge" "harness/knowledge")"
KNOWLEDGE_DIR="$(harness_abs_path "$KNOWLEDGE_PATH")"
DESIGN_PATH="$(harness_config_get "paths.design" "docs/design")"

if [ ! -d "$KNOWLEDGE_DIR" ]; then
  echo "Knowledge directory does not exist: $KNOWLEDGE_PATH"
  exit 1
fi

echo "# Knowledge checklist: $MODULE"
echo ""

if [ -f "$KNOWLEDGE_DIR/index.md" ]; then
  echo "## Index"
  echo "- $KNOWLEDGE_PATH/index.md"
  echo ""
fi

echo "## Module matches"
matches=0
while IFS= read -r file; do
  relative="${file#"$PROJECT_ROOT"/}"
  echo "- $relative"
  matches=$((matches + 1))
done < <(find "$KNOWLEDGE_DIR" -type f -name "*.md" \
  \( -iname "*${MODULE}*" -o -path "*/${MODULE}/*" \) 2>/dev/null | sort)
if [ "$matches" -eq 0 ]; then
  echo "- No module-specific knowledge file found."
fi
echo ""

echo "## Shared architecture, constraints, and patterns"
for section in architecture constraints patterns; do
  if [ -d "$KNOWLEDGE_DIR/$section" ]; then
    while IFS= read -r file; do
      echo "- ${file#"$PROJECT_ROOT"/}"
    done < <(find "$KNOWLEDGE_DIR/$section" -maxdepth 1 -type f -name "*.md" | sort)
  fi
done
echo ""
echo "## Design"
echo "- ${DESIGN_PATH}/${MODULE}/"
