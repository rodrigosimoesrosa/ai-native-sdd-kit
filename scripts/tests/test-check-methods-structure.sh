#!/usr/bin/env bash
# Test: scripts/lib/check-methods-structure.sh (spec 002-check-docs-structure, FR-004).
# Fixture method docs in a throwaway directory: two well-formed (plain "## Invariants", and the
# real run-modes.md-style non-plural "## The one invariant" variant — both must pass), one missing
# the opening **Intent:** line, one with no heading containing the word "Invariant" at all, plus a
# malformed README.md that must be skipped entirely (FR-004's explicit exclusion). Asserts pass/fail
# and that failure messages name the exact file and missing requirement.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
lib_script="$repo_root/scripts/lib/check-methods-structure.sh"

fail() { echo "FAIL: $*" >&2; exit 1; }

[ -f "$lib_script" ] || fail "scripts/lib/check-methods-structure.sh does not exist yet"
# shellcheck source=/dev/null
source "$lib_script"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# --- fixtures ---

cat > "$tmp/well-formed.md" <<'EOF'
# Method: well-formed example

**Intent:** does something useful, for illustration only.

## Invariants

- some invariant.
EOF

cat > "$tmp/well-formed-variant.md" <<'EOF'
# Method: well-formed variant example

**Intent:** does something useful too, for illustration only.

## The one invariant

- some invariant, using the real run-modes.md-style non-plural heading.
EOF

cat > "$tmp/missing-intent.md" <<'EOF'
# Method: missing intent example

This method doc forgot its opening intent line entirely.

## Invariants

- some invariant.
EOF

cat > "$tmp/missing-invariant.md" <<'EOF'
# Method: missing invariant example

**Intent:** does something useful, for illustration only.

## Stages

- some content, but no heading anywhere contains the word "Invariant".
EOF

# README.md is excluded by name (FR-004) — malformed on purpose, must never be reported.
cat > "$tmp/README.md" <<'EOF'
# Methods index

Just a list of links, no Intent line, no Invariant heading.
EOF

# --- Case 1: only the well-formed docs (plain + non-plural variant) must pass cleanly ---

pass_dir="$tmp/pass-only"
mkdir -p "$pass_dir"
cp "$tmp/well-formed.md" "$tmp/well-formed-variant.md" "$pass_dir/"

pass_output="$(check_methods_structure "$pass_dir" 2>&1)" && pass_status=0 || pass_status=$?
[ "$pass_status" -eq 0 ] || fail "well-formed fixtures (including the non-plural '## The one invariant' variant) should pass, got exit $pass_status:
$pass_output"

# --- Case 2: malformed docs must fail, naming the exact file and missing requirement; README.md
#     and the well-formed docs must never be named. ---

all_output="$(check_methods_structure "$tmp" 2>&1)" && all_status=0 || all_status=$?
[ "$all_status" -ne 0 ] || fail "directory with malformed fixtures should fail, got exit 0:
$all_output"

echo "$all_output" | grep -q "missing-intent.md" \
  || fail "failure output does not name missing-intent.md:
$all_output"
echo "$all_output" | grep -qi "missing-intent.md.*Intent" \
  || fail "failure output does not name the missing **Intent:** requirement for missing-intent.md:
$all_output"

echo "$all_output" | grep -q "missing-invariant.md" \
  || fail "failure output does not name missing-invariant.md:
$all_output"
echo "$all_output" | grep -qi "missing-invariant.md.*[Ii]nvariant" \
  || fail "failure output does not name the missing Invariant-type heading requirement for missing-invariant.md:
$all_output"

echo "$all_output" | grep -q "well-formed.md" \
  && fail "failure output must not name the well-formed fixture:
$all_output"
echo "$all_output" | grep -q "well-formed-variant.md" \
  && fail "failure output must not name the well-formed-variant fixture:
$all_output"
echo "$all_output" | grep -q "README.md" \
  && fail "failure output must not name README.md — it is explicitly excluded (FR-004):
$all_output"

echo "PASS: scripts/lib/check-methods-structure.sh fixtures match FR-004"
