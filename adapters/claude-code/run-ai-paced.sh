#!/usr/bin/env bash
# ai-paced with Claude Code as the brain (ADR-0004). Only this file is tool-specific; the harness
# (scripts/ai-paced-run.sh), gate, escalation, and provenance are shared/unchanged.
#
# Prereq: the `claude` CLI available and authenticated, with permission to edit files.
set -uo pipefail
cd "$(git rev-parse --show-toplevel)" || exit 2

command -v claude >/dev/null 2>&1 || {
  echo "✗ claude CLI not found. Install Claude Code, then re-run."
  exit 2
}

export PROVENANCE_AGENT="claude-code"
export PROVENANCE_MODEL="${PROVENANCE_MODEL:-claude-sonnet-5}"
# Brain-call liveness thresholds (spec 007; FR-004, research D3). Cloud/fast profile: tight — a
# hosted model that goes silent this long is stuck. The neutral core owns the mechanism; this
# adapter owns the values. Overridable via env; falls back to run-modes.yml then a hard floor.
export AI_PACED_BRAIN_IDLE_TIMEOUT="${AI_PACED_BRAIN_IDLE_TIMEOUT:-120}"
export AI_PACED_BRAIN_HARDCAP="${AI_PACED_BRAIN_HARDCAP:-900}"
# The role prefix is a bash parameter expansion, deliberately kept UNEXPANDED here (PROMPT is
# single-quoted) — AI_PACED_AGENT_CMD is built ONCE for the whole run, but in graph mode each node
# sets AI_PACED_NODE_ROLE differently before its own `bash -c "$AI_PACED_AGENT_CMD"` (ADR-0010); the
# expansion has to happen there, per node, not here, once, for every node alike.
PROMPT='${AI_PACED_NODE_ROLE:+You are acting in the specialized role "$AI_PACED_NODE_ROLE" for this task — if it names a Claude Code skill, invoke it; either way, let it focus your approach. }You are the autonomous executor of an approved plan. Implement the next task ($NEXT_TASK) from $TASKS for spec $SPEC by editing files in this repo. When it passes the checks, mark that task [x] in $TASKS. If checks fail, read $GATE_LOG and fix. Do not commit. Keep changes minimal and in-scope.'
# Token capture (spec 006 / ADR-0007): each brain invocation accumulates its token usage into the
# run-metrics sidecar. Best-effort — parses Claude Code's JSON `usage`; if absent, tokens are omitted
# (never faked). This is the only tool-specific piece; the neutral core stamps + aggregates it.
# --model: actually selects the model (ADR-0011 Decision §6) — PROVENANCE_MODEL used to be a label
# only, never passed to `claude`; a per-node agent (ADR-0011) needs this to be a real control, not
# cosmetic. --dangerously-skip-permissions: auto-approve tool permissions. REQUIRED for headless
# `claude -p` — without it the brain auto-denies every file edit and makes zero progress. Safe here:
# the brain is scoped to this repo/branch and every change passes the gate + human merge review
# (run-modes.yml).
BRAIN="claude --model \"$PROVENANCE_MODEL\" -p --dangerously-skip-permissions --output-format json \"$PROMPT\""
export AI_PACED_AGENT_CMD='. scripts/lib/run-metrics.sh 2>/dev/null || true; __o="$(mktemp)"; '"$BRAIN"' | tee "$__o"; __in="$(grep -oE "\"input_tokens\"[ :]*[0-9]+" "$__o" | grep -oE "[0-9]+" | head -1)"; __out="$(grep -oE "\"output_tokens\"[ :]*[0-9]+" "$__o" | grep -oE "[0-9]+" | head -1)"; __sum=$(( ${__in:-0} + ${__out:-0} )); [ "${__sum:-0}" -gt 0 ] && run_metrics_add_tokens "$__sum"; rm -f "$__o"'

# Resolve mode (ADR-0011 Decision §3): print the resolved env, no side effect beyond this point, no
# exec. The graph walker uses this to build ONE node's environment for a named agent, without
# triggering a whole run. `declare -p` is the safe serialization — round-trips through eval exactly,
# including a prompt string with quotes/newlines; a hand-rolled KEY=VALUE dump would not.
if [ "${AI_PACED_RESOLVE_ONLY:-0}" = "1" ]; then
  declare -p PROVENANCE_AGENT PROVENANCE_MODEL AI_PACED_BRAIN_IDLE_TIMEOUT AI_PACED_BRAIN_HARDCAP AI_PACED_AGENT_CMD
  exit 0
fi

# Graph strategy dispatch (ADR-0010): a spec that authored specs/<branch>/graph.yml declared
# `strategy: graph` at Plan time (methods/write-graph.md) — its existence IS that recorded
# decision, so branching on it here is following an already-made call, not making a new one.
# Absent, the run is loop mode, exactly as before this ADR existed.
branch="$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo -)"
if [ -f "specs/$branch/graph.yml" ]; then
  echo "▶ launching ai-paced (graph) — brain: claude-code ($PROVENANCE_MODEL)"
  exec python3 scripts/ai-paced-graph-run.py
fi

echo "▶ launching ai-paced — brain: claude-code ($PROVENANCE_MODEL)"
exec bash scripts/ai-paced-run.sh
