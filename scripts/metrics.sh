#!/usr/bin/env bash
# Process health metrics from git (ADR-0005; vision §7 — measure, don't assert). Read-only.
# Usage: scripts/metrics.sh [--markdown|--json]
#   default   — human-readable text (for a terminal / CI logs)
#   --markdown — GitHub-flavored markdown (for a CI job summary / artifact)
#   --json     — one JSON document (spec 001-metrics-json-output), for a script to consume directly
set -uo pipefail
cd "$(git rev-parse --show-toplevel)" || exit 2

fmt="text"
case "${1:-}" in
  --markdown) fmt="markdown" ;;
  --json)     fmt="json" ;;
esac

commits="$(git rev-list --count HEAD 2>/dev/null || echo 0)"

# Diff totals across history.
read -r add del files <<EOF
$(git log --pretty=tformat: --numstat 2>/dev/null | awk '
  $1 ~ /^[0-9]+$/ { add += $1 }
  $2 ~ /^[0-9]+$/ { del += $2 }
  { files++ }
  END { printf "%d %d %d", add+0, del+0, files+0 }')
EOF
avg="$(awk -v f="$files" -v c="$commits" 'BEGIN { printf "%.1f", (c>0) ? f/c : 0 }')"

# Provenance trailer breakdowns (ADR-0005). Blank/"-" values are ignored.
trailer_counts() { # $1 = trailer key → "  <count> <value>" lines, most frequent first
  git log --format="%(trailers:key=Provenance-$1,valueonly)" 2>/dev/null \
    | sed '/^[[:space:]]*$/d; /^-$/d' | sort | uniq -c | sort -rn
}
per_spec="$(trailer_counts Spec)"
per_task="$(trailer_counts Task)"
per_agent="$(trailer_counts Agent)"
per_method="$(trailer_counts Method)"

# Run metrics (spec 006; ADR-0007 + ADR-0008 §3). Content-free. Blank / "-" (not-measured) skipped.
sum_trailer() { # $1 = key suffix → integer sum, ignoring blank/"-"/non-numeric
  git log --format="%(trailers:key=Provenance-$1,valueonly)" 2>/dev/null \
    | sed '/^[[:space:]]*$/d; /^-$/d' \
    | awk '{ if ($1 ~ /^[0-9]+$/) s+=$1 } END { printf "%d", s+0 }'
}
tok_total="$(sum_trailer Tokens)"
lat_total="$(sum_trailer Latency-Ms)"
ret_total="$(sum_trailer Retries)"
err_total="$(sum_trailer Errors)"
per_outcome="$(trailer_counts Outcome)"

# Stall-terminated runs (spec 007 / research D5): `timeout` is a distinct health signal — "the brain
# stopped responding" — counted separately from `error` ("the brain returned failures").
count_outcome() { # $1 = Provenance-Outcome value → number of commits carrying it
  git log --format="%(trailers:key=Provenance-Outcome,valueonly)" 2>/dev/null \
    | sed '/^[[:space:]]*$/d; /^-$/d' | grep -cxF "$1" || true
}
timeout_total="$(count_outcome timeout)"

# Tokens grouped by an arbitrary trailer key (Model, Task, Spec, ...). A commit with a comma-joined
# Task value (multiple tasks checked off in one commit — the discipline was broken) attributes its
# full token count to EACH task in the list — an honest over-count flag, not silent data loss.
tokens_by() { # $1 = trailer key (e.g. Task, Model, Spec)
  local _key="$1"
  git log --format='%H' 2>/dev/null | while IFS= read -r _h; do
    _v="$(git log -1 "$_h" --format="%(trailers:key=Provenance-$_key,valueonly)" 2>/dev/null | sed '/^[[:space:]]*$/d; /^-$/d' | head -1)"
    _t="$(git log -1 "$_h" --format='%(trailers:key=Provenance-Tokens,valueonly)' 2>/dev/null | sed '/^[[:space:]]*$/d; /^-$/d' | head -1)"
    [ -n "$_v" ] || continue
    [ -n "$_t" ] || continue
    case "$_t" in *[!0-9]*) continue ;; esac
    # Split on commas without a nested pipe — a `tr | while read` here silently drops lines because
    # it's a second piped `while read` nested inside the outer one (classic bash subshell/stdin trap).
    IFS=',' read -ra _parts <<< "$_v"
    for _one in "${_parts[@]}"; do
      [ -n "$_one" ] && printf '%s\t%s\n' "$_t" "$_one"
    done
  done | awk -F'\t' '{ a[$2]+=$1 } END { for (k in a) printf "  %d %s\n", a[k], k }' | sort -k2
}
tokens_by_model="$(tokens_by Model)"
tokens_by_task="$(tokens_by Task)"
tokens_by_spec="$(tokens_by Spec)"

# ai-paced share = ai-paced commits / commits that carry a Method trailer.
ai_paced="$(git log --format='%(trailers:key=Provenance-Method,valueonly)' 2>/dev/null | grep -c '^ai-paced$' || true)"
stamped="$(git log --format='%(trailers:key=Provenance-Method,valueonly)' 2>/dev/null | sed '/^[[:space:]]*$/d; /^-$/d' | grep -c . || true)"
share="$(awk -v a="${ai_paced:-0}" -v s="${stamped:-0}" 'BEGIN { printf "%d", (s>0) ? (100*a/s)+0.5 : 0 }')"

# JSON string escaping — backslash first, then double quote (order matters: escaping the quote
# first would double-escape the backslash it introduces).
json_escape() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }

# A "  <count> <value>" block (trailer_counts' shape) → a JSON array of {"value","<keyname>"}
# objects, in the SAME order the block already carries — trailer_counts/tokens_by already sort it
# the way every other mode reports it; this never re-sorts.
json_pairs() { # $1 = block text, $2 = key name for the numeric field ("count" or "tokens")
  local block="$1" keyname="$2" line n v v_esc out="" first=1
  [ -z "$block" ] && { printf '[]'; return; }
  while IFS= read -r line; do
    [ -z "$line" ] && continue
    n="$(printf '%s' "$line" | awk '{print $1}')"
    v="$(printf '%s' "$line" | sed -E 's/^[[:space:]]*[0-9]+[[:space:]]//')"
    v_esc="$(json_escape "$v")"
    [ "$first" -eq 1 ] || out="$out,"
    out="${out}{\"value\":\"$v_esc\",\"$keyname\":$n}"
    first=0
  done <<< "$block"
  printf '[%s]' "$out"
}

if [ "$fmt" = "json" ]; then
  printf '{'
  printf '"commits":%d,' "$commits"
  printf '"lines_added":%d,' "$add"
  printf '"lines_removed":%d,' "$del"
  printf '"files_changed":%d,' "$files"
  printf '"avg_files_per_commit":%s,' "$avg"
  printf '"ai_paced_share_pct":%d,' "$share"
  printf '"per_spec":%s,' "$(json_pairs "$per_spec" count)"
  printf '"per_task":%s,' "$(json_pairs "$per_task" count)"
  printf '"per_agent":%s,' "$(json_pairs "$per_agent" count)"
  printf '"per_method":%s,' "$(json_pairs "$per_method" count)"
  printf '"run_metrics":{"tokens":%d,"latency_ms":%d,"retries":%d,"errors":%d,"timeouts":%d},' \
    "$tok_total" "$lat_total" "$ret_total" "$err_total" "$timeout_total"
  printf '"outcome_distribution":%s,' "$(json_pairs "$per_outcome" count)"
  printf '"tokens_by_spec":%s,' "$(json_pairs "$tokens_by_spec" tokens)"
  printf '"tokens_by_task":%s,' "$(json_pairs "$tokens_by_task" tokens)"
  printf '"tokens_by_model":%s' "$(json_pairs "$tokens_by_model" tokens)"
  printf '}\n'
  exit 0
fi

if [ "$fmt" = "markdown" ]; then
  block() { # $1 = title, $2 = counts text
    printf '\n**%s**\n\n' "$1"
    if [ -n "$2" ]; then
      printf '| Value | Commits |\n|---|--:|\n'
      printf '%s\n' "$2" | awk '{ c=$1; $1=""; sub(/^ /,""); printf "| %s | %d |\n", $0, c }'
    else
      printf '_(no trailers yet — enable the hook: `scripts/setup-hooks.sh`)_\n'
    fi
  }
  {
    printf '## Process metrics (from git history)\n\n'
    printf '| Metric | Value |\n|---|--:|\n'
    printf '| Commits | %d |\n' "$commits"
    printf '| Lines added / removed | %d / %d |\n' "$add" "$del"
    printf '| File-changes | %d (avg %s per commit) |\n' "$files" "$avg"
    printf '| ai-paced share | %d%% of stamped commits |\n' "$share"
    block "Commits per spec" "$per_spec"
    block "Commits per task" "$per_task"
    block "Commits per agent" "$per_agent"
    block "Commits per method" "$per_method"
    printf '\n**Run metrics** (spec 006 · content-free)\n\n'
    printf '| Signal | Total |\n|---|--:|\n'
    printf '| Tokens | %d |\n' "$tok_total"
    printf '| Latency (ms) | %d |\n' "$lat_total"
    printf '| Retries | %d |\n' "$ret_total"
    printf '| Errors | %d |\n' "$err_total"
    printf '| Timeouts (stall-terminated) | %d |\n' "$timeout_total"
    block "Outcome distribution" "$per_outcome"
    tokens_block() { # $1 = title, $2 = column label, $3 = "sum tokens" text
      if [ -n "$3" ]; then
        printf '\n**%s**\n\n| %s | Tokens |\n|---|--:|\n' "$1" "$2"
        printf '%s\n' "$3" | awk '{ t=$1; $1=""; sub(/^ /,""); printf "| %s | %d |\n", $0, t }'
      fi
    }
    tokens_block "Tokens per spec" "Spec" "$tokens_by_spec"
    tokens_block "Tokens per task" "Task" "$tokens_by_task"
    if [ -n "$tokens_by_model" ]; then
      printf '\n**Tokens per model** _(approximate — not directly comparable across models: different tokenizers)_\n\n'
      printf '| Model | Tokens |\n|---|--:|\n'
      printf '%s\n' "$tokens_by_model" | awk '{ t=$1; $1=""; sub(/^ /,""); printf "| %s | %d |\n", $0, t }'
    fi
  }
  exit 0
fi

# --- text ---
echo "Process metrics (from git history):"
echo "  commits: $commits"
echo "  lines added: $add, removed: $del"
echo "  file-changes: $files (avg $avg per commit)"
echo "  ai-paced share: ${share}% of stamped commits"
emit() { # $1 = label, $2 = counts
  echo "  $1:"
  if [ -n "$2" ]; then printf '%s\n' "$2" | sed 's/^/    /'; else echo "    (none — run scripts/setup-hooks.sh)"; fi
}
emit "commits per spec (Provenance-Spec)" "$per_spec"
emit "commits per task (Provenance-Task)" "$per_task"
emit "commits per agent (Provenance-Agent)" "$per_agent"
emit "commits per method (Provenance-Method)" "$per_method"
echo "  run metrics (spec 006):"
echo "    tokens: $tok_total, latency-ms: $lat_total, retries: $ret_total, errors: $err_total, timeouts: $timeout_total"
emit "outcome distribution (Provenance-Outcome)" "$per_outcome"
tokens_emit() { # $1 = label, $2 = "sum tokens" text
  if [ -n "$2" ]; then
    echo "    $1:"
    printf '%s\n' "$2" | sed 's/^/      /'
  fi
}
tokens_emit "tokens per spec" "$tokens_by_spec"
tokens_emit "tokens per task" "$tokens_by_task"
if [ -n "$tokens_by_model" ]; then
  echo "    tokens per model (approximate — not directly comparable across models: different tokenizers):"
  printf '%s\n' "$tokens_by_model" | sed 's/^/      /'
fi

exit 0
