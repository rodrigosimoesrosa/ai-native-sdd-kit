# AGENTS.md

Guidance for any AI agent (Claude Code, opencode, …) working in this repo. All project knowledge
lives as versioned markdown in git (Constitution Principle IV) — read it on demand; nothing here is
optional context.

## Read first (entry point)

- [`index.md`](index.md) — the Knowledge Map (mermaid graph + links to everything below).
- `<docs/00-vision-and-architecture.md>` — what this project is and why. *(write this first — one
  page: problem, users, non-goals)*
- [`.specify/memory/constitution.md`](.specify/memory/constitution.md) — **the rules humans and
  agents build by**. Non-negotiable. *(generate with `/speckit-constitution` before anything else)*

## Core principles (condensed — canonical: `.specify/memory/constitution.md`)

- **I. Specs are the source of truth (NON-NEGOTIABLE).** No implementation without an approved
  spec. Code implements a spec, tests verify it; if they disagree, one is a bug — fix it.
- **II. Small, verifiable units with explicit boundaries.** Many small reviewable diffs, each
  mapped to a scoped spec.
- **III. Tests as executable specification (NON-NEGOTIABLE).** Acceptance criteria as tests,
  test-first. "Done" = the verification gate passes. Green is the default; red is broken work.
- **IV. Knowledge in git, with provenance.** Specs, ADRs, contracts, conventions are versioned,
  cross-linked files reproducible by `git clone`. Every change traces to its spec + decision record.
- **V. Neutral core, tools as pluggable adapters.** Project intelligence lives in tool-agnostic
  files ([ADR-0001](decisions/ADR-0001-build-on-existing-tools-neutral-core.md)); AI tooling is a thin, replaceable adapter with no domain logic inside it.

*(Adjust/extend these once `/speckit-constitution` has run — this list should mirror the generated
constitution, not diverge from it.)*

## Architecture is decided, not re-decided per feature

Implement **within** the recorded decisions in [`decisions/`](decisions/). If a task conflicts with
an ADR, **stop and escalate** — do not invent a new architectural decision.

- [ADR-0001](decisions/ADR-0001-build-on-existing-tools-neutral-core.md) — Neutral core, tools as pluggable adapters.
- [ADR-0002](decisions/ADR-0002-adopt-spec-kit-as-sdd-engine.md) — Spec Kit as the SDD engine.
- [ADR-0003](decisions/ADR-0003-methods-and-adapters-layout.md) — `methods/` + `adapters/` layout.
- [ADR-0004](decisions/ADR-0004-run-modes-human-paced-and-ai-paced.md) — Run modes: human-paced / ai-paced.
- [ADR-0005](decisions/ADR-0005-automated-provenance-and-metrics.md) — Automated provenance (commit trailers) + metrics.
- [ADR-0006](decisions/ADR-0006-llm-runtime-observability-adapter-scoped.md) — LLM runtime observability: adapter-scoped, never in the neutral core.
- [ADR-0007](decisions/ADR-0007-per-commit-token-cost-aggregate.md) — Per-commit token/cost aggregate via provenance trailers.
- [ADR-0008](decisions/ADR-0008-llm-diagnostic-telemetry-traces-logs-evals.md) — LLM diagnostic telemetry: adapter-scoped; content never crosses to git.
- [ADR-0009](decisions/ADR-0009-harness-liveness-timeout-outcome.md) — `timeout` run-health outcome, produced by the neutral harness.
- [ADR-0010](decisions/ADR-0010-graph-execution-strategy-for-ai-paced.md) — Graph execution as a second `ai-paced` strategy.
- [ADR-0011](decisions/ADR-0011-per-node-agent-selection-for-graph-strategy.md) — Per-node agent selection for the `graph` strategy.
- `ADR-0012` — `<this project's architecture pattern>` *(write it — e.g. Clean Architecture, hexagonal, layered)*
- `ADR-0013` — `<this project's dependency-injection strategy>` *(if applicable)*
- `ADR-0014` — `<this project's persistence strategy>`
- `ADR-0015` — `<this project's networking/auth strategy>` *(if applicable)*
- `ADR-0016` — `<this project's quality gates: linter + guardrails>`
- `ADR-0017` — `<this project's visual/snapshot-regression policy>` *(if there's a UI)*

## How the work is done (the neutral "how")

- [`methods/sdd-loop.md`](methods/sdd-loop.md) — the loop: `spec → plan → break down → implement → verify → record`.
- [`methods/verify-change.md`](methods/verify-change.md) — the definition of "done": a change is done only when checks pass.
- [`methods/run-modes.md`](methods/run-modes.md) + [`run-modes.yml`](run-modes.yml) — human-paced vs **ai-paced** driver + gate policy.
- [`scripts/ai-paced-run.sh`](scripts/ai-paced-run.sh) + [`adapters/`](adapters/README.md) — the tool-neutral ai-paced harness with a **pluggable brain**: set `GATE_CMD`, `DEPENDENCY_FILES_PATTERN`, `APP_SOURCE_DIRS`/`APP_SOURCE_GLOBS` for this stack before running.
- [`methods/write-adr.md`](methods/write-adr.md) — how to record a decision.
- [`methods/write-graph.md`](methods/write-graph.md) — the `graph` strategy of `ai-paced` (ADR-0010):
  [`scripts/ai-paced-graph-run.py`](scripts/ai-paced-graph-run.py) walks a `graph.yml` topology,
  dispatching each node through the unmodified `ai-paced-run.sh` via `TASK_ID_FILTER`. A node may
  also name a per-node `agent` (ADR-0011), resolved against [`adapters/agents.yml`](adapters/agents.yml).
  [`scripts/graph-to-mermaid.py`](scripts/graph-to-mermaid.py) renders any `graph.yml` as a Mermaid
  flowchart, reusing the walker's own parser.
- [`methods/record-provenance.md`](methods/record-provenance.md) — provenance trailers (Principle IV / ADR-0005).
- **SDD-loop commands** exist for both brains under the same `/speckit-*` names: Claude Code skills
  in [`.claude/skills/`](.claude/skills/) and opencode commands in [`.opencode/command/`](.opencode/command/).

## Human gates (never crossed autonomously)

From the constitution and `run-modes.yml`, these **always** require a human — an agent must stop
and escalate, never self-approve:

- **merge** — a person reviews and merges every change. Do not push or open a PR without approval.
- **architecture-change** — see ADRs above.
- **dependency-add** — do not add a third-party dependency that is not already declared (tracked by
  `DEPENDENCY_FILES_PATTERN`).
- **release**.

## Working rules

- **No implementation without an approved spec.** Specs live in [`specs/`](specs/); implement only
  an approved `specs/<feature>/tasks.md`.
- **Tests are the fitness function** (Principle III, NON-NEGOTIABLE): acceptance criteria as tests,
  test-first. Green is the default state; red is broken work.
- **Reuse, don't rebuild** — each spec's `tasks.md` names its reuse targets from prior specs.
- **Prefer many small, reviewable changes** mapped to a scoped spec.
- `<Package/module base, quality-gate tool — fill in once decided>`
- **Commit trailers** carry provenance (spec, method, agent/model) per ADR-0005 — automatic via the
  `githooks/prepare-commit-msg` hook once `core.hooksPath` is set.
