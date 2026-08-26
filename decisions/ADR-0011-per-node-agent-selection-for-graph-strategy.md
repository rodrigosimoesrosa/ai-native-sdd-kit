# ADR-0011: Per-node agent selection for the `graph` strategy

**Status:** Accepted
**Date:** 2026-08-25 | **Accepted:** 2026-08-25
**Deciders:** Project maintainer

**Related:** [ADR-0001 (neutral core, adapters)](ADR-0001-build-on-existing-tools-neutral-core.md), [ADR-0004 (run modes)](ADR-0004-run-modes-human-paced-and-ai-paced.md), [ADR-0006 (LLM runtime observability — adapter-scoped)](ADR-0006-llm-runtime-observability-adapter-scoped.md), [ADR-0007 (per-commit token/cost aggregate)](ADR-0007-per-commit-token-cost-aggregate.md), [ADR-0010 (graph execution strategy — this extends it)](ADR-0010-graph-execution-strategy-for-ai-paced.md), [`methods/write-graph.md`](../methods/write-graph.md)

---

## Context

[ADR-0010](ADR-0010-graph-execution-strategy-for-ai-paced.md) gave a graph node an optional `role` —
a free-form prompt-persona string prefixed onto that node's brain prompt (e.g. `security-review`).
That changes *what instruction the brain receives*; it does not change *which brain receives it*.
Every node in a graph run still executes through the one `AI_PACED_AGENT_CMD` the adapter script
(`adapters/claude-code/run-ai-paced.sh` or `adapters/opencode/run-ai-paced.sh`) builds **once**,
globally, before the walker (`scripts/ai-paced-graph-run.py`) even starts — every node inherits it
identically via `dispatch_node()`'s `env = os.environ.copy()`.

There is a real, recurring shape of work this doesn't fit: a plan where different nodes genuinely
warrant different brains — a fast, cheap local model (`opencode` + a small model) for mechanical
scaffolding nodes, a stronger cloud model (`claude-code`) for a node that needs to reason carefully,
or even two *different local models* for two different nodes (e.g. `opencode`+`qwen2.5-coder` for one
node, `opencode`+`deepseek-coder` for another) — deliberately spending capability where a node's task
demands it and saving cost where it doesn't.

"Agent" here is not atomic. `adapters/opencode/run-ai-paced.sh` already exposes `PROVIDER`/`MODEL` as
env-var knobs *for a whole run* — meaning "opencode+qwen" and "opencode+deepseek" are two different
*agents* in the sense this ADR cares about, even though they share one adapter/tool. Any design here
has to select at the (adapter, provider, model) granularity, not just "which CLI."

A second, smaller gap surfaced while investigating this: `adapters/claude-code/run-ai-paced.sh`
exports `PROVENANCE_MODEL` (default `claude-sonnet-5`) as a provenance **label**, but the `claude -p`
invocation it builds never passes a `--model` flag — model selection is whatever the `claude` CLI
defaults to, not something this script actually controls today. Per-node model selection for
Claude Code specifically requires closing that gap, not just wiring a registry around it.

## Decision

Introduce a **named-agent registry** and let `graph.yml` select an agent per node, on top of the
existing `role`:

1. **A registry file, `adapters/agents.yml`**, maps a symbolic agent name to a concrete
   (adapter, provider, model) tuple. It lives under `adapters/` — not `methods/` — because it names
   concrete tools and models; ADR-0001's "describe vs. invoke" exception for `decisions/`/`adapters/`
   covers this (methods/ still names no tool).

   ```yaml
   agents:
     claude-code-default:
       adapter: claude-code
       model: claude-sonnet-5
     opencode-qwen:
       adapter: opencode
       provider: ollama
       model: qwen2.5-coder:7b
     opencode-deepseek:
       adapter: opencode
       provider: ollama
       model: deepseek-coder:6.7b
   ```

2. **`graph.yml` nodes gain an optional `agent` field** (a name from the registry), sibling to the
   existing `role`. Absent — the default — a node inherits whatever `AI_PACED_AGENT_CMD` is already
   in the walker's environment (today's behavior, unchanged; a graph with no `agent` fields anywhere
   is unaffected by this ADR).

3. **Each adapter script splits into a *resolve* step and a *drive* step.** Today
   `adapters/<tool>/run-ai-paced.sh` conflates "build `AI_PACED_AGENT_CMD` for one (provider, model)"
   with "`exec` a whole run" — the loop/graph dispatch ADR-0010 added has no way to ask "what would
   this agent's command be?" without triggering a full run. *Resolve* takes an agent's (provider,
   model) and **prints** the resulting env assignments (`AI_PACED_AGENT_CMD`, `PROVENANCE_AGENT`,
   `PROVENANCE_MODEL`, brain-liveness thresholds) instead of exporting-and-executing. *Drive* — the
   existing entry point a human runs directly — calls *resolve* for the default/env-selected agent,
   then dispatches to loop or graph exactly as ADR-0010 already does.

4. **The walker resolves an agent per node, only when `agent` is set.** For a node naming an agent,
   `dispatch_node()` invokes that agent's adapter in *resolve* mode, captures the printed env
   assignments, and layers them onto that one node's subprocess environment — never the parent
   process's. A node without `agent` is unaffected; its subprocess inherits the walker's own
   environment exactly as it does today.

5. **`PROVENANCE_AGENT`/`PROVENANCE_MODEL` are resolved per node, not just `AI_PACED_AGENT_CMD`.** A
   graph run may now legitimately produce commits attributed to different agents/models across its
   nodes — the *existing* per-commit provenance trailers (ADR-0005/0007) already capture this
   correctly once resolution is per-node; `scripts/metrics.sh`'s existing `tokens_by_model` breakdown
   (ADR-0007) requires no change to report it.

6. **`adapters/claude-code/run-ai-paced.sh` gains a real `--model` flag** on its `claude -p`
   invocation, sourced from the resolved agent's `model` (falling back to today's default) — closing
   the label-only gap described in Context. `adapters/opencode/run-ai-paced.sh` needs no equivalent
   fix; its `PROVIDER`/`MODEL` already flow into the real `--model` argument it builds.

7. **No new human gate.** Which agent executes a node is an implementation-level choice inside an
   already-approved plan (`methods/run-modes.md`'s handoff boundary) — the four mandatory gates
   (merge, architecture-change, dependency-add, release) are unaffected and unchanged. Introducing
   *this capability* is the architecture-change gate this ADR itself satisfies; using it afterward, on
   a case-by-case basis per graph, is not.

## Consequences

### Positive
- Lets a graph deliberately spend capability where a node's task demands it (a careful review node on
  a stronger model) and save cost where it doesn't (mechanical nodes on a cheap local model) — within
  one graph run, not one run mode swap for the whole plan.
- Fully backward compatible: no `agent` fields anywhere ⇒ byte-identical behavior to ADR-0010's graph
  strategy and to loop mode.
- Reuses ADR-0005/0007's existing per-commit provenance and token-by-model reporting — no new
  aggregation machinery.
- Closes a real, independently-worth-fixing gap (`--model` was a label, not a control, in the
  Claude Code adapter).

### Negative / costs
- Both adapter scripts grow a real structural split (resolve vs. drive) — more surface than
  ADR-0010's `TASK_ID_FILTER` (a single backward-compatible env var); more to read, more to keep in
  sync between the two adapters.
- A new file, `adapters/agents.yml`, with its own small schema to parse (the walker already carries a
  restricted YAML parser for `graph.yml`, per ADR-0010 Decision §3 — reused here, not duplicated).
- A graph mixing local and cloud agents mixes their failure characteristics (idle-timeout/hardcap
  profiles already differ between adapters — ADR-0010's brain-watchdog bounds still apply per node,
  just now possibly with different thresholds per node depending on which adapter resolved it).
- Slightly harder to reason about a graph run at a glance ("what actually executed this node?") —
  mitigated by `PROVENANCE_AGENT`/`PROVENANCE_MODEL` being stamped correctly per commit (Decision §5),
  so the answer is always one `git log` away, never guessed.

### Neutral
- `adapters/agents.yml` is optional infrastructure — a project that never sets `agent:` in any
  `graph.yml` never needs to author it.
- This does not change what "agent" can mean beyond (adapter, provider, model) — routing a node to a
  fundamentally different EXECUTION MECHANISM (not a CLI+model but, say, a hosted API call with no
  adapter script at all) is out of scope; extend the registry schema then, if that need arises.

## Alternatives considered

- **Let `graph.yml`'s `agent` field hold a raw shell command directly** (skip the registry). Rejected
  — duplicates the adapter's liveness/token-capture/provenance wiring per graph author, or omits it
  silently; the registry keeps that logic in one place per adapter, written once.
- **Resolve the whole registry once, upfront, into a single merged env file the walker reads.**
  Rejected — collapses distinct agents' env vars into one namespace (e.g. two agents' differing
  `AI_PACED_BRAIN_IDLE_TIMEOUT` would collide); per-node, on-demand resolution keeps each node's
  environment self-consistent.
- **A general plugin system for arbitrary custom brains.** Rejected as premature — no concrete need
  for anything beyond the two shipped adapters has appeared yet; the registry schema can grow when one
  does, per Neutral above.

## Resulting actions

- [x] Split `adapters/claude-code/run-ai-paced.sh` and `adapters/opencode/run-ai-paced.sh` into
      *resolve* and *drive*. Implemented as a single additive early-exit branch
      (`AI_PACED_RESOLVE_ONLY=1` → `declare -p` the resolved vars, `exit 0`) rather than splitting
      into separate files/functions — smaller diff, and backward compatibility is then trivially
      provable (unset ⇒ byte-identical to before this ADR). Resolution round-trips through a second
      `bash -c 'eval "$(cat)"; env -0'` on the walker side (`resolve_agent_env`) — robust against any
      content in a resolved value (quotes, the multi-line-ish prompt string), not a hand-rolled
      `KEY=VALUE` parse.
- [x] Add the `--model` flag to the Claude Code adapter's `claude -p` invocation (Decision §6) —
      verified against the real `claude --help` output first.
- [x] Create `adapters/agents.yml` with the three example entries. **Deviation from the illustrative
      dict-of-dicts in Decision §1**: implemented as a list of mappings with a `name` field instead —
      lets `scripts/ai-paced-graph-run.py` reuse its `graph.yml` parser verbatim
      (`parse_restricted_yaml`, generalized to take which top-level keys are block-sequences) instead
      of a second, subtly-different parser.
- [x] Extend `scripts/ai-paced-graph-run.py` to resolve and layer a per-node agent's env when `agent`
      is set; extend `validate_graph()` to check `agent` names against the registry. **Found and
      fixed during implementation**: the original `opencode.json` write was a full overwrite
      (`cat >`) — two agents sharing a provider but different models (exactly `opencode-qwen` +
      `opencode-deepseek` above) would silently erase each other's entry. Now merged, never
      overwritten. Also restructured node dispatch into resolve-all-then-launch-all per round, so no
      node's process can start while another node's resolve might still be writing that file.
- [x] Extend `methods/write-graph.md` with the `agent` field, an updated example, a "who validates
      agent names" invariant, and the `agent`/`role` distinction (independent axes — the example
      `agent:` value in the doc is deliberately a placeholder name, not a real registry entry, to
      keep `methods/` tool-neutral per the guardrail it's itself subject to).
- [x] Add this ADR to `AGENTS.md`'s ADR list and `index.md` once accepted.
- [x] **(Human)** Accept this ADR before any implementation lands — architecture-change gate, per
      `run-modes.yml`. Accepted 2026-08-25.

**Verification:** end-to-end tested in an isolated sandbox — a 3-node graph (no agent / agent A /
agent B, same adapter, different models, dispatched concurrently) with a fake adapter, confirming the
right model ran the right task via ground-truth logging, not just exit codes; the unknown-agent and
resolve-failure paths both fail loud with a clear message and no traceback; the `opencode.json` merge
fix verified in isolation (two models under one provider both survive two sequential merges).
