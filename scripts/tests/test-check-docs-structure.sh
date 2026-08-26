#!/usr/bin/env bash
# Test: scripts/check-docs-structure.sh (spec 002-check-docs-structure, FR-005/FR-006, SC-001).
# Asserts the combining entrypoint sources and runs both checks, exits non-zero if either fails and
# 0 only if both pass, that one check's failure never prevents the other from also reporting, and
# — directly, not merely assumed — that this repo's REAL decisions/ and methods/ pass today.
set -uo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
entrypoint="$repo_root/scripts/check-docs-structure.sh"

fail() { echo "FAIL: $*" >&2; exit 1; }

[ -f "$entrypoint" ] || fail "scripts/check-docs-structure.sh does not exist yet"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# --- Case 1: both fixture sets well-formed → exit 0. ---
good_decisions="$tmp/good/decisions"
good_methods="$tmp/good/methods"
mkdir -p "$good_decisions" "$good_methods"
cat > "$good_decisions/ADR-0001-good.md" <<'EOF'
# ADR-0001: Good

## Context
Body.

## Decision
Body.

## Consequences
Body.

## Alternatives considered
Body.

## Resulting actions
Body.
EOF
cat > "$good_methods/good.md" <<'EOF'
# Method: good

**Intent:** does something, for illustration only.

## Invariants

- some invariant.
EOF

good_out="$(bash "$entrypoint" "$good_decisions" "$good_methods" 2>&1)"; good_rc=$?
[ "$good_rc" -eq 0 ] || fail "both-well-formed case should exit 0, got $good_rc:
$good_out"

# --- Case 2: decisions/ fixture broken, methods/ fixture fine → non-zero, methods/ still reported
#     as fine (or at least never named as a failure), decisions/ failure named. ---
bad_decisions="$tmp/bad/decisions"
mkdir -p "$bad_decisions"
cat > "$bad_decisions/ADR-0002-bad.md" <<'EOF'
# ADR-0002: Bad

## Context
Body.

## Decision
Body.

## Resulting actions
Body.
EOF

mixed_out="$(bash "$entrypoint" "$bad_decisions" "$good_methods" 2>&1)"; mixed_rc=$?
[ "$mixed_rc" -ne 0 ] || fail "a broken decisions/ fixture combined with a fine methods/ fixture should fail, got exit 0"
echo "$mixed_out" | grep -q "ADR-0002-bad.md" \
  || fail "combined failure output does not name the broken ADR fixture:
$mixed_out"
echo "$mixed_out" | grep -q "good.md" \
  && fail "combined failure output must not name the well-formed methods fixture:
$mixed_out"

# --- Case 3 (SC-001): this repo's REAL decisions/ and methods/ — must pass today, for real. ---
real_out="$(bash "$entrypoint" "$repo_root/decisions" "$repo_root/methods" 2>&1)"; real_rc=$?
[ "$real_rc" -eq 0 ] || fail "this repo's real decisions/ and methods/ should pass today (SC-001), got exit $real_rc:
$real_out"

echo "PASS: scripts/check-docs-structure.sh combines both checks correctly, including against this repo's real docs"
