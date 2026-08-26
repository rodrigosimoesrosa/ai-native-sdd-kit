#!/usr/bin/env bash
# Test: scripts/metrics.sh --json (spec 001-metrics-json-output, FR-001..FR-005).
# Builds a throwaway git repo fixture with 3 provenance-stamped commits — the third carries every
# Provenance-* run-metric trailer as "-" (not measured, FR-004) — runs `scripts/metrics.sh --json`
# against it, and asserts (a) the output parses as JSON and (b) its fields match hand-computed
# values cross-checked against the existing text mode's output for the same fixture (SC-002).
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
metrics_sh="$repo_root/scripts/metrics.sh"

fail() { echo "FAIL: $*" >&2; exit 1; }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

cd "$tmp"
git init -q
git config user.email "test@example.invalid"
git config user.name "Test"

# Commit A — fully measured.
printf 'a\nb\nc\n' > file1.txt
git add file1.txt
git commit -q -m "$(printf 'commit A\n\nProvenance-Spec: 001-test\nProvenance-Task: T001\nProvenance-Method: ai-paced\nProvenance-Agent: claude\nProvenance-Model: claude-sonnet-5\nProvenance-Tokens: 1000\nProvenance-Latency-Ms: 200\nProvenance-Retries: 0\nProvenance-Errors: 0\nProvenance-Outcome: success\n')"

# Commit B — fully measured, second task/model contribution.
printf 'd\ne\n' > file2.txt
printf 'f\n' >> file1.txt
git add file1.txt file2.txt
git commit -q -m "$(printf 'commit B\n\nProvenance-Spec: 001-test\nProvenance-Task: T002\nProvenance-Method: ai-paced\nProvenance-Agent: claude\nProvenance-Model: claude-sonnet-5\nProvenance-Tokens: 500\nProvenance-Latency-Ms: 150\nProvenance-Retries: 1\nProvenance-Errors: 0\nProvenance-Outcome: success\n')"

# Commit C — every run-metric trailer "-" (not measured, FR-004): must be excluded from sums/
# breakdowns entirely, never counted as a measured zero.
printf 'g\n' > file3.txt
git add file3.txt
git commit -q -m "$(printf 'commit C\n\nProvenance-Spec: 001-test\nProvenance-Task: T003\nProvenance-Method: manual\nProvenance-Agent: human\nProvenance-Model: -\nProvenance-Tokens: -\nProvenance-Latency-Ms: -\nProvenance-Retries: -\nProvenance-Errors: -\nProvenance-Outcome: -\n')"

# LC_ALL=C: pin the locale so awk's printf "%.1f" always emits a "." decimal separator (a
# locale-dependent "," would be invalid JSON) — deterministic regardless of the invoking shell's
# locale.
output="$(LC_ALL=C bash "$metrics_sh" --json)"

printf '%s' "$output" | python3 -c 'import json, sys; json.load(sys.stdin)' \
  || fail "output is not valid JSON:
$output"

expected='{
  "commits": 3,
  "lines_added": 7,
  "lines_removed": 0,
  "files_changed": 4,
  "avg_files_per_commit": 1.3,
  "ai_paced_share_pct": 67,
  "per_spec": [{"value": "001-test", "count": 3}],
  "per_task": [
    {"value": "T003", "count": 1},
    {"value": "T002", "count": 1},
    {"value": "T001", "count": 1}
  ],
  "per_agent": [{"value": "claude", "count": 2}, {"value": "human", "count": 1}],
  "per_method": [{"value": "ai-paced", "count": 2}, {"value": "manual", "count": 1}],
  "run_metrics": {"tokens": 1500, "latency_ms": 350, "retries": 1, "errors": 0, "timeouts": 0},
  "outcome_distribution": [{"value": "success", "count": 2}],
  "tokens_by_spec": [{"value": "001-test", "tokens": 1500}],
  "tokens_by_task": [{"value": "T001", "tokens": 1000}, {"value": "T002", "tokens": 500}],
  "tokens_by_model": [{"value": "claude-sonnet-5", "tokens": 1500}]
}'

python3 -c '
import json, sys
actual, expected = json.loads(sys.argv[1]), json.loads(sys.argv[2])
if actual != expected:
    sys.stderr.write("field mismatch\nexpected: %s\nactual:   %s\n" % (
        json.dumps(expected, sort_keys=True), json.dumps(actual, sort_keys=True)))
    sys.exit(1)
' "$output" "$expected" || fail "fields did not match hand-computed expected values"

echo "PASS: scripts/metrics.sh --json matches hand-computed fixture values"
