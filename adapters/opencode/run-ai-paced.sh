#!/usr/bin/env bash
# ai-paced with a LOCAL model, brain = opencode → Ollama or LM Studio (ADR-0003/0004).
# This is the neutral-core/adapter guarantee applied to the *brain*: only this file is tool-specific;
# the harness (scripts/ai-paced-run.sh), the gate, escalation, and provenance are unchanged.
#
# Usage:
#   PROVIDER=ollama   MODEL=qwen2.5-coder:7b bash adapters/opencode/run-ai-paced.sh
#   PROVIDER=lmstudio MODEL=qwen2.5-coder    bash adapters/opencode/run-ai-paced.sh
#
# Prereqs: `opencode` installed (https://opencode.ai/install); the local server running with a model
# pulled/loaded; a context window of >= 64k tokens (opencode needs it for file-editing tools — the
# Ollama default 4k/16k is too small).
set -uo pipefail
cd "$(git rev-parse --show-toplevel)" || exit 2

PROVIDER="${PROVIDER:-ollama}"
case "$PROVIDER" in
  ollama)   BASE_URL="${OLLAMA_BASE_URL:-http://localhost:11434/v1}";   MODEL="${MODEL:-qwen2.5-coder:7b}" ;;
  lmstudio) BASE_URL="${LMSTUDIO_BASE_URL:-http://localhost:1234/v1}";  MODEL="${MODEL:-qwen2.5-coder}" ;;
  *) echo "✗ unknown PROVIDER='$PROVIDER' (use: ollama | lmstudio)"; exit 2 ;;
esac

# 1) opencode present?
command -v opencode >/dev/null 2>&1 || {
  echo "✗ opencode not installed. Install: curl -fsSL https://opencode.ai/install | bash"
  echo "  Then see adapters/opencode/README.md."
  exit 2
}

# 2) local model server reachable?
if command -v curl >/dev/null 2>&1 && ! curl -sf "$BASE_URL/models" >/dev/null 2>&1; then
  echo "✗ local model server not reachable at $BASE_URL"
  case "$PROVIDER" in
    ollama)   echo "  start it: 'ollama serve' + 'ollama pull $MODEL' (and set a 64k+ context window)." ;;
    lmstudio) echo "  start it: LM Studio → Developer → Start Local Server; load '$MODEL' with 64k+ context." ;;
  esac
  exit 2
fi
echo "✓ $PROVIDER reachable at $BASE_URL (model: $MODEL)"

# 3) opencode config (project-root opencode.json is read by opencode; it is gitignored). MERGED, not
#    overwritten (ADR-0011): a graph mixing agents on the same provider but different models (e.g.
#    opencode-qwen and opencode-deepseek both via ollama) must not have one resolve's config wipe out
#    the other's model entry — this used to `cat >` the whole file, silently dropping any sibling
#    entry, including a human's own hand-edited config.
python3 - "$PROVIDER" "$BASE_URL" "$MODEL" <<'PYEOF'
import json, os, sys
provider, base_url, model = sys.argv[1], sys.argv[2], sys.argv[3]
path = "opencode.json"
cfg = {"$schema": "https://opencode.ai/config.json", "provider": {}}
if os.path.exists(path):
    try:
        with open(path) as f:
            cfg = json.load(f)
    except (json.JSONDecodeError, OSError):
        pass
cfg.setdefault("provider", {})
p = cfg["provider"].setdefault(provider, {
    "npm": "@ai-sdk/openai-compatible",
    "name": f"{provider} (local)",
    "options": {},
    "models": {},
})
p.setdefault("options", {})["baseURL"] = base_url
p.setdefault("models", {})[model] = {"name": model}
with open(path, "w") as f:
    json.dump(cfg, f, indent=2)
    f.write("\n")
PYEOF
echo "  opencode.json has $PROVIDER/$MODEL (merged, other entries preserved)"

# 4) the pluggable brain + provenance attribution (ADR-0005)
export PROVENANCE_AGENT="opencode"
export PROVENANCE_MODEL="$PROVIDER/$MODEL"
# Brain-call liveness thresholds (spec 007; FR-004, research D3). Local/slow profile: loose — a
# local model on modest hardware is legitimately slow, so the bounds are wider than the cloud/fast
# adapter. The neutral core owns the mechanism; this adapter owns the values. Overridable via env;
# falls back to run-modes.yml then a hard floor.
export AI_PACED_BRAIN_IDLE_TIMEOUT="${AI_PACED_BRAIN_IDLE_TIMEOUT:-420}"
export AI_PACED_BRAIN_HARDCAP="${AI_PACED_BRAIN_HARDCAP:-3600}"
# The role prefix is a bash parameter expansion, deliberately kept UNEXPANDED here (PROMPT is
# single-quoted) — AI_PACED_AGENT_CMD is built ONCE for the whole run, but in graph mode each node
# sets AI_PACED_NODE_ROLE differently before its own `bash -c "$AI_PACED_AGENT_CMD"` (ADR-0010); the
# expansion has to happen there, per node, not here, once, for every node alike.
PROMPT='${AI_PACED_NODE_ROLE:+You are acting in the specialized role "$AI_PACED_NODE_ROLE" for this task — let it focus your approach. }You are the autonomous executor of an approved plan. Implement the next task ($NEXT_TASK) from $TASKS for spec $SPEC by editing files in this repo. When it passes the checks, mark that task [x] in $TASKS. If checks fail, read $GATE_LOG and fix. Do not commit. Keep changes minimal and in-scope.'
# --auto: auto-approve tool permissions. REQUIRED for headless `opencode run` — without it opencode
# auto-rejects every file read/edit and the executor makes zero progress. Safe here: the brain is
# scoped to this repo/branch and every change passes the gate + human merge review (run-modes.yml).
# Token capture (spec 006 / ADR-0007): accumulate token usage into the run-metrics sidecar.
# Best-effort — opencode's token exposure is runtime-dependent; when it does not report usage, tokens
# are simply omitted (never faked). This is the only tool-specific piece; the neutral core does the rest.
BRAIN="opencode run --auto --model '$PROVIDER/$MODEL' \"$PROMPT\""
export AI_PACED_AGENT_CMD='. scripts/lib/run-metrics.sh 2>/dev/null || true; __o="$(mktemp)"; '"$BRAIN"' | tee "$__o"; __in="$(grep -oE "\"input_tokens\"[ :]*[0-9]+" "$__o" | grep -oE "[0-9]+" | head -1)"; __out="$(grep -oE "\"output_tokens\"[ :]*[0-9]+" "$__o" | grep -oE "[0-9]+" | head -1)"; __sum=$(( ${__in:-0} + ${__out:-0} )); [ "${__sum:-0}" -gt 0 ] && run_metrics_add_tokens "$__sum"; rm -f "$__o"'

# Resolve mode (ADR-0011 Decision §3): print the resolved env, no exec. The graph walker uses this to
# build ONE node's environment for a named agent, without triggering a whole run. `declare -p` is the
# safe serialization — round-trips through eval exactly, including a prompt string with quotes.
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
  echo "▶ launching ai-paced (graph) — brain: opencode ($PROVIDER/$MODEL)"
  exec python3 scripts/ai-paced-graph-run.py
fi

echo "▶ launching ai-paced — brain: opencode ($PROVIDER/$MODEL)"
exec bash scripts/ai-paced-run.sh
