#!/usr/bin/env bash
# scripts/lib/check-adr-structure.sh (spec 002-check-docs-structure, FR-002/FR-003).
# Sourced, not executed — defines check_adr_structure() for a caller (a test, or
# scripts/check-docs-structure.sh) to invoke against any directory of ADR-*.md files.

REQUIRED_ADR_HEADINGS=("Context" "Decision" "Consequences" "Alternatives considered" "Resulting actions")

check_adr_structure() { # $1 = directory containing ADR-*.md files (ADR-TEMPLATE.md excluded)
  local dir="$1" f base heading line_num prev_line fail=0
  for f in "$dir"/ADR-*.md; do
    [ -e "$f" ] || continue
    base="$(basename "$f")"
    [ "$base" = "ADR-TEMPLATE.md" ] && continue
    prev_line=0
    for heading in "${REQUIRED_ADR_HEADINGS[@]}"; do
      line_num="$(grep -n "^## ${heading}\$" "$f" | head -1 | cut -d: -f1)"
      if [ -z "$line_num" ]; then
        echo "✗ $base: missing required heading '## $heading'"
        fail=1
        continue
      fi
      if [ "$line_num" -le "$prev_line" ]; then
        echo "✗ $base: '## $heading' appears out of order (must follow the previous required heading)"
        fail=1
      fi
      prev_line="$line_num"
    done
  done
  return "$fail"
}
