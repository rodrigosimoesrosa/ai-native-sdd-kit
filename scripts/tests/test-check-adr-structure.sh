#!/usr/bin/env bash
# Test: scripts/lib/check-adr-structure.sh (spec 002-check-docs-structure, FR-002/FR-003).
# Fixture ADRs in a throwaway directory: one well-formed (all five required headings, in order,
# plus an extra heading interspersed — covers FR-003's "extra headings never fail"), one missing
# "## Alternatives considered", one with "## Alternatives considered" before "## Decision" (out of
# order). Asserts pass/fail and that failure messages name the exact file and heading (FR-002).
set -uo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
lib="$repo_root/scripts/lib/check-adr-structure.sh"

fail() { echo "FAIL: $*" >&2; exit 1; }

[ -f "$lib" ] || fail "scripts/lib/check-adr-structure.sh does not exist yet"
# shellcheck source=/dev/null
source "$lib"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# --- Fixture 1: well-formed — all five required headings in order, plus an extra one interspersed. ---
good_dir="$tmp/good"
mkdir -p "$good_dir"
cat > "$good_dir/ADR-0001-good.md" <<'EOF'
# ADR-0001: Well-formed fixture

## Context
Body.

## Decision
Body.

## Trigger to revisit
An extra, non-required heading interspersed between required ones (FR-003).

## Consequences
Body.

## Alternatives considered
Body.

## Resulting actions
Body.
EOF

good_out="$(check_adr_structure "$good_dir")"; good_rc=$?
[ "$good_rc" -eq 0 ] || fail "well-formed ADR (with an interspersed extra heading) was rejected:
$good_out"
case "$good_out" in
  *ADR-0001-good.md*) fail "well-formed ADR should produce no output naming the file, got:
$good_out" ;;
esac

# --- Fixture 2: missing "## Alternatives considered" entirely. ---
missing_dir="$tmp/missing"
mkdir -p "$missing_dir"
cat > "$missing_dir/ADR-0002-missing-section.md" <<'EOF'
# ADR-0002: Missing a required section

## Context
Body.

## Decision
Body.

## Consequences
Body.

## Resulting actions
Body.
EOF

missing_out="$(check_adr_structure "$missing_dir")"; missing_rc=$?
[ "$missing_rc" -ne 0 ] || fail "ADR missing '## Alternatives considered' was not rejected"
case "$missing_out" in
  *ADR-0002-missing-section.md*) : ;;
  *) fail "failure message did not name the file:
$missing_out" ;;
esac
case "$missing_out" in
  *"Alternatives considered"*) : ;;
  *) fail "failure message did not name the missing heading 'Alternatives considered':
$missing_out" ;;
esac

# --- Fixture 3: all five present, but "## Alternatives considered" appears before "## Decision". ---
order_dir="$tmp/order"
mkdir -p "$order_dir"
cat > "$order_dir/ADR-0003-out-of-order.md" <<'EOF'
# ADR-0003: Out-of-order fixture

## Context
Body.

## Alternatives considered
Body.

## Decision
Body.

## Consequences
Body.

## Resulting actions
Body.
EOF

order_out="$(check_adr_structure "$order_dir")"; order_rc=$?
[ "$order_rc" -ne 0 ] || fail "ADR with 'Alternatives considered' before 'Decision' was not rejected"
case "$order_out" in
  *ADR-0003-out-of-order.md*) : ;;
  *) fail "failure message did not name the file:
$order_out" ;;
esac
case "$order_out" in
  *"Alternatives considered"*) : ;;
  *) fail "failure message did not name the out-of-order heading 'Alternatives considered':
$order_out" ;;
esac

echo "PASS: scripts/lib/check-adr-structure.sh correctly validates required-heading presence and order"
