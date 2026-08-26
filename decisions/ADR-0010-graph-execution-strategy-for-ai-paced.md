# ADR-0010: Graph execution as a second `ai-paced` strategy

**Status:** Accepted
**Date:** 2026-08-25 | **Accepted:** 2026-08-25
**Deciders:** Project maintainer

**Related:** [ADR-0001 (neutral core, adapters)](ADR-0001-build-on-existing-tools-neutral-core.md), [ADR-0003 (methods/adapters layout)](ADR-0003-methods-and-adapters-layout.md), [ADR-0004 (run modes — this extends it)](ADR-0004-run-modes-human-paced-and-ai-paced.md), [ADR-0009 (harness liveness/timeout outcome)](ADR-0009-harness-liveness-timeout-outcome.md), [`methods/sdd-loop`](../methods/sdd-loop.md), [`methods/run-modes`](../methods/run-modes.md)

---

## Context

`ai-paced` (ADR-0004) executes an approved `tasks.md` as **one linear loop**: next unchecked task →
brain → gate → repeat. This fits work that is single-domain, single-tool, has no real branching, and
never needs to resume anywhere other than "the next task." It has proven itself for exactly that
shape of work.

Some specs are not that shape. Real work sometimes has independent workstreams that could run in
parallel, explicit review/approval steps, and conditional routing on failure — e.g. a security-review
step that should send work back to an earlier stage, not just retry the same task. Forced into a flat
checklist, this structure is lost: dependency is only ever "document order," there is no way to
express "these two groups of tasks are independent" or "if this fails, go back to that other stage,"
and there is no parallelism.

(Informal background, not a decision source in itself: the "Loop vs. Graph" framing — a control loop
reliably drives *one* agent's behavior; a graph topology reliably organizes the collaboration of
*several* loops/domains — is a useful vocabulary for naming the point where a linear loop stops being
enough. Discussed informally before this ADR; not an authoritative reference.)

The obvious first reach — adopt a general-purpose graph orchestration framework (e.g. LangGraph) —
is rejected up front as the wrong first move: it pulls a framework dependency into the neutral core,
which ADR-0001 exists to prevent, for a need that is small and bounded, not general-purpose.

## Decision

Add **graph execution as a second, explicit strategy under the existing `ai-paced` run mode**
(ADR-0004) — not a new run mode, not a fork of it:

```mermaid
flowchart TD
    Start["read graph.yml + tasks.md"] --> D1{"all nodes done &<br/>nothing running?"}
    D1 -- yes --> Success["✓ open change request<br/>→ human merge review"]
    D1 -- no --> D2{"node ready?<br/>(deps done, not running)"}
    D2 -- no --> D3{"anything running?"}
    D3 -- "yes — poll ~2s" --> D1
    D3 -- no --> Escalate
    D2 -- yes --> Dispatch["TASK_ID_FILTER=&lt;ids&gt;<br/>ai-paced-run.sh (×N parallel)<br/><i>same gate · brain · provenance</i>"]
    Dispatch --> Outcome{"gate exit code?"}
    Outcome -- "0 · pass" --> D1
    Outcome -- "≠0 · fail" --> D4{"on: fail edge<br/>defined?"}
    D4 -- no --> Escalate
    D4 -- yes --> D5{"edge count ≤<br/>max_fix_iterations?"}
    D5 -- no --> Escalate
    D5 -- yes --> Reopen["increment edge counter<br/>reopen target node"]
    Reopen --> D1
    Escalate["⛔ escalate → human<br/>merge · architecture · dependency · release"]
```

*A rendered, annotated walkthrough (loop-vs-graph comparison + a worked 5-round trace) was reviewed
as an artifact during design; the diagram above is the durable, git-native record.*

1. **Declared explicitly, not auto-detected.** A spec's `plan.md` declares `strategy: loop | graph`
   (default `loop` — today's behavior, unchanged) during the **Plan** stage of the SDD loop
   (`methods/sdd-loop.md`). This is a human-reviewed design decision (Principle I), never inferred by
   the harness at runtime.
2. **Topology lives in a new, optional sibling file**, `specs/<n>-<name>/graph.yml`, layered *over*
   the existing `tasks.md` — which stays untouched, still the flat checklist Spec Kit generates. Nodes
   reference task IDs from `tasks.md`; edges declare `depends_on` (sequencing/parallelism) and optional
   conditional routing (`on: fail → to: <node>`).
3. **No new runtime dependency in the neutral core.** The graph is walked by a small, purpose-built,
   **Python-stdlib-only** script — not a general graph framework. Its only job is dependency
   resolution, bounded parallel dispatch, and conditional routing.
4. **Zero duplication of execution logic.** The walker does not reimplement the brain/gate/provenance
   loop — it delegates each ready node's execution to the existing `scripts/ai-paced-run.sh`, scoped to
   that node's task IDs via a new, optional, backward-compatible `TASK_ID_FILTER` env var (unset ⇒
   today's whole-file behavior, unchanged). Every human gate, retry bound, and provenance trailer
   `ai-paced` already has is inherited for free, per node.
5. **Method, no dedicated skill yet.** `methods/write-graph.md` documents the capability (when to
   choose graph over loop, how to author `graph.yml`) tool-agnostically — the same "no dedicated skill
   yet" posture `write-adr` has today. A slash command can follow later if warranted.
6. **Conditional edges are bounded by the same `max_fix_iterations` knob** `ai-paced` already has in
   `run-modes.yml` — no new config surface. The walker keeps an in-memory counter per `(from, to)` edge,
   incremented each time a failure actually routes across it; exceeding `max_fix_iterations` escalates
   to a human, mirroring the loop's own "exceeded N fix attempts" message. Unlike the per-task counter,
   **this one never resets on unrelated progress** — a specific edge cycling is a structural signal in
   its own right, not something an unrelated node succeeding in parallel should reset.

## Consequences

### Positive
- Specs with real parallelism or cross-domain structure get a way to express it, instead of inventing
  ad-hoc conventions inside a flat checklist.
- Zero cost to specs that don't need it — `loop` stays the default; `ai-paced-run.sh`'s existing
  behavior is unchanged when the new filter is unset.
- No framework lock-in: preserves ADR-0001's neutral core with **zero new runtime dependency**
  (stdlib only — no `pip install`, no `dependency-add` gate tripped).
- Full reuse of existing machinery — a graph-mode commit still carries `Provenance-Task`, still
  respects the four human gates, still bounded-retries per node exactly like a loop-mode task does.

### Negative / costs
- Adds Python as a required interpreter specifically for graph-mode specs (loop-mode specs still need
  only bash — the zero-toolchain property is preserved for the common case, not universally).
- `graph.yml` is new syntax with no precedent in Spec Kit; it is not generated by any `/speckit-*`
  skill (out of scope here).
- Conditional failure-routing (`on: fail`) can create a cycle if authored carelessly (A fails → routes
  to B → routes back to A). Bounded by the per-edge `max_fix_iterations` counter (see Decision §6) —
  mitigated, not eliminated: a high `max_fix_iterations` still allows a lot of wasted work before
  escalation, and the non-resetting semantics (by design) mean a slow-but-real cycle of progress
  elsewhere never masks it.
- Two ways to run the same run mode (`loop` vs. `graph`) is marginally more surface to reason about
  than one.

### Neutral
- Existing specs need no migration — the absence of `graph.yml` means `loop`, matching current
  behavior exactly.
- This ADR does not decide what "multiple agent roles" means beyond an optional `role` hint per node
  (e.g. a prompt persona); routing to genuinely different adapters/tools per node is left open for a
  future decision if the need arises.

## Alternatives considered

- **Adopt LangGraph (or another off-the-shelf graph framework).** Rejected — pulls a heavy dependency
  into the neutral core (violates ADR-0001), trips the `dependency-add` human gate, and solves problems
  (checkpoint backends, streaming, deployment) this bounded dev-process harness doesn't have.
- **Simulate the graph in pure bash (arrays/files), no Python.** Rejected — bash has no real data
  structures; a DAG with conditional edges and bounded parallel dispatch becomes fragile and hard to
  test past a handful of nodes.
- **Auto-detect loop vs. graph from `tasks.md`/`plan.md` shape at runtime.** Rejected — removes the
  human-approved, auditable decision point Principle I asks for; harder to predict and review.
- **Encode the graph inside `tasks.md` itself** (extended checklist syntax) instead of a separate
  `graph.yml`. Rejected — `tasks.md` is Spec Kit-generated and consumed by its own skills; overloading
  its syntax risks breaking compatibility with upstream Spec Kit, and couples two concerns (what to do
  vs. how it's wired) that are cleaner kept separate.

## Resulting actions

- [x] Write `methods/write-graph.md` — when to choose graph over loop, how to author `graph.yml`,
      including the per-edge `max_fix_iterations` bound on conditional `on: fail` routing (Decision §6).
- [x] Add the optional `TASK_ID_FILTER` env var to `scripts/ai-paced-run.sh` (backward-compatible;
      unset ⇒ unchanged behavior). Verified with a scoped-run test: an unset filter reproduces
      today's whole-file behavior byte-for-byte; a set filter touches only its own task IDs.
- [x] Write the Python stdlib-only graph walker — `scripts/ai-paced-graph-run.py`. Includes a
      restricted-subset `graph.yml` parser (no third-party YAML dependency, per Decision §3),
      graph validation (cycle detection, duplicate/unknown node and task references, unsupported
      edge conditions — all fail loud), and the walk loop from the design diagram above.
      End-to-end tested against a 4-node graph (independent-branch parallelism, a routed failure,
      and successful recovery) plus both escalation paths (edge bound exceeded; no matching
      `on: fail` edge). One real bug found and fixed during that testing: the graph-complete check
      originally ran before reaping the round's results, so the walker could report "stuck" on the
      very iteration the graph actually finished — moved after the reap step.
- [x] Document `strategy: loop | graph` as a `plan.md` field in `methods/run-modes.md`.
- [x] Add this ADR to `AGENTS.md`'s ADR list and `index.md` once accepted.
- [ ] **(Human)** Accept this ADR before any implementation lands — architecture-change gate, per
      `run-modes.yml`.
