#!/usr/bin/env bash
# scripts/check-docs-structure.sh (spec 002-check-docs-structure) — combines the ADR-structure and
# methods-structure checks (scripts/lib/check-adr-structure.sh, scripts/lib/check-methods-structure.sh)
# into one pass/fail entrypoint, alongside the existing check-knowledge.sh/check-adapter-boundary.sh
# guardrails. Each check runs regardless of the other's outcome (FR-006) — a broken ADR must never
# hide a broken method doc, or vice versa.
# Usage: scripts/check-docs-structure.sh [decisions-dir] [methods-dir]  (default: decisions/ methods/)
set -uo pipefail
cd "$(git rev-parse --show-toplevel)" || exit 2

lib_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/lib" && pwd)"
# shellcheck source=/dev/null
source "$lib_dir/check-adr-structure.sh"
# shellcheck source=/dev/null
source "$lib_dir/check-methods-structure.sh"

decisions_dir="${1:-decisions}"
methods_dir="${2:-methods}"

fail=0
check_adr_structure "$decisions_dir" || fail=1
check_methods_structure "$methods_dir" || fail=1

if [ "$fail" -eq 0 ]; then
  echo "✓ decisions/ and methods/ structure both check out."
else
  echo "docs structure check FAILED." >&2
fi
exit "$fail"
