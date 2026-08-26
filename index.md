# Knowledge Map

Entry point for humans and agents. Everything here is versioned markdown (Constitution Principle
IV) — this graph exists so "where do I look?" always has an answer in one hop.

```mermaid
graph TD
  AGENTS[AGENTS.md, imported by CLAUDE.md] --> CONST[.specify/memory/constitution.md]
  AGENTS --> ADRS[decisions/ ADRs]
  AGENTS --> METHODS[methods/]
  METHODS --> RUNMODES[run-modes.yml]
  METHODS --> ADAPTERS[adapters/]
  ADAPTERS --> CLAUDECODE[adapters/claude-code/]
  ADAPTERS --> OPENCODE[adapters/opencode/]
  METHODS --> HARNESS[scripts/ai-paced-run.sh]
  METHODS --> GRAPHWALKER[scripts/ai-paced-graph-run.py]
  SPECS[specs/NNN-feature/] --> TASKS[tasks.md]
  SPECS --> GRAPHYML["graph.yml (optional)"]
  TASKS --> HARNESS
  GRAPHYML --> GRAPHWALKER
  AGENTSYML["adapters/agents.yml (optional)"] --> GRAPHWALKER
  GRAPHWALKER -->|dispatches nodes via TASK_ID_FILTER| HARNESS
  HARNESS --> GATE[verify-change gate]
  GATE --> PROVENANCE[githooks/prepare-commit-msg]
```

## Read first

1. `<docs/00-vision-and-architecture.md>` — what this project is and why. *(one page, write early)*
2. [`.specify/memory/constitution.md`](.specify/memory/constitution.md) — the rules. Generate with
   `/speckit-constitution` before anything else.
3. [`AGENTS.md`](AGENTS.md) — the rules + links every agent reads. `CLAUDE.md` imports it
   (`@AGENTS.md`) so Claude Code sessions get the same content automatically.

## Governance

- [`decisions/`](decisions/) — one ADR per non-trivial, hard-to-reverse decision. Numbered,
  immutable once accepted (amendments append, never rewrite).
- [`decisions/ADR-TEMPLATE.md`](decisions/ADR-TEMPLATE.md) — start here for a new ADR.

## Method (the neutral "how")

- [`methods/sdd-loop.md`](methods/sdd-loop.md), [`methods/verify-change.md`](methods/verify-change.md),
  [`methods/run-modes.md`](methods/run-modes.md), [`methods/write-adr.md`](methods/write-adr.md),
  [`methods/write-graph.md`](methods/write-graph.md), [`methods/record-provenance.md`](methods/record-provenance.md).
- [`run-modes.yml`](run-modes.yml) — the gate policy both run modes share.

## Execution

- [`specs/`](specs/) — one folder per feature: `spec.md → plan.md → tasks.md` (+ `research.md`,
  `data-model.md`, `contracts/`, `checklists/` as needed). See [`specs/README.md`](specs/README.md).
- [`scripts/ai-paced-run.sh`](scripts/ai-paced-run.sh) — the autonomous executor of an *approved*
  `tasks.md`. Needs `GATE_CMD`, `DEPENDENCY_FILES_PATTERN`, `APP_SOURCE_DIRS`/`APP_SOURCE_GLOBS` set
  for this stack — see [`README.md`](README.md)'s Getting started for what's still unset here.
- [`scripts/ai-paced-graph-run.py`](scripts/ai-paced-graph-run.py) — the `graph` strategy (ADR-0010):
  walks an optional `specs/<n>-<name>/graph.yml`, dispatching each ready node to the same
  `ai-paced-run.sh` above, scoped via `TASK_ID_FILTER`. Stdlib-only, no new dependency.
  [`scripts/graph-to-mermaid.py`](scripts/graph-to-mermaid.py) renders one as a diagram. A node may
  also name a per-node `agent` (ADR-0011), resolved against
  [`adapters/agents.yml`](adapters/agents.yml).

## Tooling (the only tool-coupled layer)

- [`adapters/`](adapters/README.md) — one directory per AI tool; packaging/invocation only.
- [`.specify/`](.specify/) — the Spec Kit engine (templates, scripts, workflows).
- [`.claude/skills/`](.claude/skills/), [`.opencode/command/`](.opencode/command/) — the `/speckit-*`
  commands, one implementation per brain, same names.

## Verification & provenance

- `scripts/check-knowledge.sh`, `scripts/check-adapter-boundary.sh` — CI guardrails keeping the
  neutral core actually neutral.
- [`githooks/prepare-commit-msg`](githooks/prepare-commit-msg) — auto-stamps `Provenance-*` commit
  trailers (spec/method/agent/model + content-free run metrics). Enable with
  `git config core.hooksPath githooks`.
