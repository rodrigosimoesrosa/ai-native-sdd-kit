#!/usr/bin/env bash
# scripts/lib/check-methods-structure.sh (spec 002-check-docs-structure, FR-004).
# Sourced, not executed — defines check_methods_structure() for a caller (a test, or
# scripts/check-docs-structure.sh) to invoke against any directory of method-doc-style files.
# README.md is always excluded — it's an index, not a capability doc (methods/README.md itself).

check_methods_structure() { # $1 = directory containing *.md method docs
  local dir="$1" f base fail=0 first_nonblank
  for f in "$dir"/*.md; do
    [ -e "$f" ] || continue
    base="$(basename "$f")"
    [ "$base" = "README.md" ] && continue

    # The opening Intent line: the first non-blank line after the H1 title.
    first_nonblank="$(awk 'NR==1{next} /^[[:space:]]*$/{next} {print; exit}' "$f")"
    case "$first_nonblank" in
      '**Intent:**'*) : ;;
      *)
        echo "✗ $base: missing opening '**Intent:**' line"
        fail=1
        ;;
    esac

    if ! grep -qiE '^## .*Invariant' "$f"; then
      echo "✗ $base: no heading contains the word 'Invariant'"
      fail=1
    fi
  done
  return "$fail"
}
