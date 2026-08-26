# Method: write a graph (ai-paced, graph strategy)

**Intent:** express work that a single ordered checklist can't — independent workstreams, review
steps, conditional routing on failure — without inventing a second execution mode. Graph is a
**strategy inside `ai-paced`** ([`run-modes.md`](run-modes.md), ADR-0004), decided explicitly at plan
time, never a fork of the loop (ADR-0010).

## When to reach for graph instead of loop

Loop is the default and stays sufficient for most specs: one domain, one tool, tasks that only ever
depend on the one before them, no need to resume anywhere but "the next task." Reach for graph only
when the plan genuinely has:

- **independent workstreams** that don't depend on each other and could run in parallel (e.g. an API
  layer and a frontend layer that both only depend on a shared schema), or
- **a step that must be able to route backward on failure** — not just retry itself, but send work
  back to an earlier stage (e.g. a security-review step that fails and sends the API work back for
  rework), or
- both.

If the plan is a straight line, adding a graph is complexity the spec doesn't need — stay with loop.

## Who decides

**A human, during the Plan stage, before the breakdown is approved — never the harness at runtime,
never `ai-paced` itself.** In a human-paced session, the agent assisting may *propose* a strategy
against the criteria above; the human *approves* it as part of approving `plan.md`/`tasks.md`
(`methods/run-modes.md`'s handoff boundary). Once approved, `ai-paced` only ever executes what was
decided here — it does not choose, and cannot change, `loop` vs. `graph` on its own. The same holds
for a node's `agent` (ADR-0011): it is authored into `graph.yml` alongside the topology, reviewed and
approved at the same gate — never inferred, never chosen by the walker at runtime.

## How

1. **Decide the strategy at Plan time, not at Implement time.** Once the Plan stage produces
   `plan.md`, add a `strategy: loop | graph` line under Technical Context by hand, before requesting
   approval (default `loop` if omitted). This is a human-reviewed design decision (Principle I of the
   constitution) — never inferred by the harness at runtime from the shape of `tasks.md`. No template
   this project owns fills this in automatically — the plan template belongs to the tool adapter, not
   to this method (`methods/` names no tool, per the guardrail below) — the field is a manual addition
   to every `plan.md` that needs it, every time.
2. **`tasks.md` is unchanged, and comes first.** The Break-down stage still produces the flat,
   dependency-ordered checklist exactly as it does today. Graph mode never edits or replaces it.
   Crucially, **`graph.yml` is authored *after* `tasks.md` exists, not at Plan time** — its nodes
   reference real task IDs (`T001`, `T002`, ...) that `plan.md`'s forward declaration in step 1 can't
   know yet. So the sequence is: decide `strategy: graph` in principle at Plan time → break down into
   `tasks.md` → author the concrete `graph.yml` → approve both together → implement.
3. **Author `specs/<n>-<name>/graph.yml`**, a sibling of `tasks.md`, that layers a topology *over* it:
   - **`nodes`** — each has an `id`, a list of `tasks` (task IDs from `tasks.md` this node covers), an
     optional `depends_on` (other node ids that must be fully done first), and an optional `role` (a
     free-form prompt-persona string — e.g. `security-review` — prefixed onto that node's brain prompt;
     every shipped adapter reads it, but the vocabulary is yours: name an existing skill, describe a
     focus, whatever the brain you're using can act on), and an optional **`agent`** (a name from
     `adapters/agents.yml` — ADR-0011 — selecting which tool/provider/model runs *this* node;
     absent, the node inherits whatever agent the run was launched with, exactly as before ADR-0011).
     `role` and `agent` are independent: `role` changes *what instruction* the brain gets, `agent`
     changes *which brain* gets it — a node can set either, both, or neither.
   - **`edges`** — optional conditional routing: `from`, `on: fail`, `to` — when the `from` node's gate
     fails, work routes to the `to` node instead of just retrying `from` in place.

   ```yaml
   strategy: graph
   nodes:
     - id: schema
       tasks: [T001, T002]
     - id: api
       tasks: [T003, T004, T005]
       depends_on: [schema]
     - id: frontend
       tasks: [T006, T007]
       depends_on: [schema]          # independent of "api" — runs in parallel with it
     - id: security_review
       tasks: [T008]
       depends_on: [api, frontend]
       role: security-review
       agent: strong-reasoning-agent    # this node alone runs on a different agent (ADR-0011)
   edges:
     - from: security_review
       on: fail
       to: api                        # a failed review sends work back to "api", not a bare retry
   ```

   To see this as a picture instead of reading the YAML: `python3 scripts/graph-to-mermaid.py
   specs/<n>-<name>/graph.yml` prints a Mermaid flowchart (paste it anywhere Mermaid renders — a
   markdown file, an Artifact, this project's own `decisions/*.md` already do). It reuses this
   project's own graph.yml parser, so what it draws is exactly what the walker would actually
   execute — never a second, drifting interpretation.

4. **Nodes with satisfied dependencies run — including in parallel.** A node is *ready* once every
   node in its `depends_on` is done; readiness carries no other ordering constraint, so independent
   ready nodes execute concurrently, bounded by the walker's parallelism limit.
5. **Every node still goes through the same gate, brain, and provenance as loop mode** — a node is
   just loop mode's executor scoped to a subset of task IDs (see the walker, invoked per node with
   `TASK_ID_FILTER`). Graph adds *topology*; it does not add a second execution engine.
6. **Bound every conditional edge.** A `from → to` edge that keeps firing is a cycle, not progress.
   Each edge is bounded by the same `max_fix_iterations` knob `ai-paced` already uses for per-task
   retries (`run-modes.yml`) — no new config surface. The counter is **per edge**, counts actual
   traversals (a routed failure, not every gate run), and **never resets on unrelated progress**: an
   unrelated node succeeding in parallel does not reset a specific edge's count, because a specific
   edge cycling is a structural signal in its own right. Exceeding the bound escalates to a human,
   exactly like the loop's own "exceeded N fix attempts" — never a silent stop, never an infinite spin.
7. **The four human gates still apply, unchanged.** Merge, architecture-change, dependency-add, and
   release are escalated exactly as in loop mode — per node, and for the run as a whole.
8. **An `agent` name must exist in `adapters/agents.yml`, or the graph is invalid.** An unknown name
   fails loud before anything dispatches — same posture as an unknown `depends_on`/edge reference.
   Resolving an agent can have a side effect (e.g. a local-model config file gets written) — the
   walker resolves every node about to be dispatched in one round *before* launching any of them, so
   one node's resolution never races another's already-running process.

## Invariants

- `graph.yml` is **optional and additive** — a spec without it behaves exactly as loop mode does
  today; `tasks.md` alone is always a valid, complete plan.
- The topology is declared, never inferred — the harness does not guess loop-vs-graph from the shape
  of a plan.
- A node executes through the *same* verification gate and provenance machinery as a loop-mode task —
  no parallel or divergent execution path exists for graph mode.
- Every conditional edge is bounded; an unbounded routing rule is not a valid `graph.yml`.
- A node's `agent`, when set, must resolve against `adapters/agents.yml` — an unknown name is a
  validation error, not a silent fallback to some default.
- Content stays tool-neutral here, same as every method: no tool names, no command syntax — how a
  given tool actually walks the graph belongs in `adapters/<tool>/`.
