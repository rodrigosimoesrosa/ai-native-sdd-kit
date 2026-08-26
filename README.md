# [Project Name]

An AI-native, spec-driven project: every change traces to an approved specification, tests are the
fitness function, and architecture is decided once in `decisions/`, not re-litigated per feature.
*(What this product actually does, for whom — `docs/00-vision-and-architecture.md` — is not written
yet. Write that first if you're starting fresh; nothing below explains the product, only the process.)*

This file is the walkthrough: what to install, where things live, how a change actually gets made
end to end, and what's still unfinished in this project's own setup. For the governance this
process runs under, see [`AGENTS.md`](AGENTS.md).

## Prerequisites — install these first

Nothing below works until these are on your machine. None of this is specific to *this* project —
it's the same for anyone using the Spec Kit / `ai-paced` loop.

1. **[`uv`](https://docs.astral.sh/uv/)** — the Python tool runner Spec Kit installs through.
   `brew install uv`, or see uv's own install docs for other platforms.
2. **[GitHub Spec Kit](https://github.com/github/spec-kit)** (the `specify` CLI) — this is what makes
   every `/speckit-*` command in this repo exist at all ([ADR-0002](decisions/ADR-0002-adopt-spec-kit-as-sdd-engine.md)):
   ```bash
   uv tool install specify-cli --from git+https://github.com/github/spec-kit.git
   specify check   # confirms it's on PATH and which AI agents it can integrate with
   ```
3. **At least one AI coding tool** to actually drive the loop — this repo ships adapters for two,
   pick one (or both):
   - **[Claude Code](https://claude.ai/code)**: `curl -fsSL https://claude.ai/install.sh | bash`
     (or `npm install -g @anthropic-ai/claude-code` if you prefer npm).
   - **[opencode](https://opencode.ai)** (works with a fully local model — no cloud, no API key):
     `curl -fsSL https://opencode.ai/install | bash`. See
     [`adapters/opencode/README.md`](adapters/opencode/README.md) for pointing it at Ollama/LM Studio.
4. **Enable this repo's git hooks** — one command, one time per clone:
   ```bash
   bash scripts/setup-hooks.sh   # or: git config core.hooksPath githooks
   ```
   Without this, commits stay unattributed — no automatic `Provenance-*` trailers
   ([`methods/record-provenance.md`](methods/record-provenance.md)).
5. **Optional — to browse [`index.md`](index.md)'s knowledge graph visually**: open this repo's root
   folder as a vault in [Obsidian](https://obsidian.md) (or any other Markdown app that renders
   Mermaid diagrams) and it draws the graph for you. Not required — `index.md` is a plain, readable
   markdown file either way; this is only for a visual map instead of following links by hand.

## Where the source of truth lives

| It governs... | ...lives at |
|---|---|
| Rules every agent session reads | [`AGENTS.md`](AGENTS.md) — `CLAUDE.md` imports it (`@AGENTS.md`), same content either way |
| Ratified principles (Constitution) | `.specify/memory/constitution.md` — **not generated yet**, see [Getting started](#getting-started-do-these-in-order) below |
| Architecture decisions | [`decisions/`](decisions/) — one ADR per hard-to-reverse call, numbered, never rewritten once accepted |
| The actual work | [`specs/`](specs/) — one folder per feature: `spec.md → plan.md → tasks.md` (+ `graph.yml` sometimes) |
| How the loop runs | [`methods/`](methods/) — tool-agnostic capability docs (`sdd-loop`, `run-modes`, `write-graph`, `write-adr`, `verify-change`, `record-provenance`) |
| Tool-specific wiring | [`adapters/`](adapters/README.md) — Claude Code, opencode; the only place tool names are allowed outside `decisions/` |

If two of these ever disagree, the more specific one wins for its own domain, but **`AGENTS.md` +
the constitution are non-negotiable** — everything else operates within them (Constitution
Principle IV).

## The loop, concretely

Every feature goes through the same cycle
([`methods/sdd-loop.md`](methods/sdd-loop.md)). This is that cycle with the actual commands.

**1. Specify.** `/speckit-specify "describe the feature"` — creates a branch and
`specs/NNN-feature-name/spec.md` (behavior only: user stories, acceptance criteria, no
implementation detail). Run `/speckit-clarify` first if the description leaves real ambiguity.

**2. Plan.** `/speckit-plan` — generates `plan.md`, `research.md`, `data-model.md`, `contracts/`,
`quickstart.md` from the spec + the *already-decided* architecture in `decisions/`. **Before
requesting approval, add one line by hand**: `strategy: loop | graph` under Technical Context
(default `loop` if you skip it). No Spec Kit template does this for you — it's a project-specific
field on top of upstream, hash-tracked content
(`.specify/integrations/speckit.manifest.json`) this project doesn't edit. See
[Choosing loop vs. graph](#choosing-loop-vs-graph) below for what decides it.

**3. Tasks.** `/speckit-tasks` — turns the plan into `tasks.md`, a dependency-ordered, checkable
list (`- [ ] T001 ...`). Run `/speckit-analyze` if you want a cross-check before approval.

**4. If `strategy: graph` — author `graph.yml` now, not before.** Its nodes reference real task IDs
`/speckit-tasks` just generated, so it can only be written after this step, even though the *intent*
was declared back at Plan time. See [Choosing loop vs. graph](#choosing-loop-vs-graph).

**5. Approve.** A human reviews `tasks.md` (and `graph.yml`, if present) — this is the handoff
boundary ([`methods/run-modes.md`](methods/run-modes.md)). Nothing downstream may invent scope; it
only executes what was approved here.

**6. Implement.** Either:
   - **human-paced** — `/speckit-implement`, a person driving each step, or
   - **ai-paced** — `bash adapters/claude-code/run-ai-paced.sh` (or
     `adapters/opencode/run-ai-paced.sh` for a local model). The adapter detects
     `specs/<branch>/graph.yml` on its own and dispatches to the `graph` strategy automatically
     ([ADR-0010](decisions/ADR-0010-graph-execution-strategy-for-ai-paced.md)) — same command either
     way, no separate graph invocation to remember.

   Both drive the same verification gate and stop at the same four human gates: merge,
   architecture-change, dependency-add, release ([`run-modes.yml`](run-modes.yml)) — ai-paced never
   crosses them alone.

**7. Verify.** The gate ([`methods/verify-change.md`](methods/verify-change.md)) is the definition
of "done" — tests, linter, `check-knowledge.sh`, `check-adapter-boundary.sh`, all green, or it isn't
done yet.

**8. Record.** Commit — `Provenance-*` trailers stamp automatically (spec, task, agent, model; see
[`methods/record-provenance.md`](methods/record-provenance.md)) once `git config core.hooksPath
githooks` is set. If the work surfaced an architecture decision along the way, write an ADR
([`methods/write-adr.md`](methods/write-adr.md)) before merging, not after.

`scripts/metrics.sh` reads this whole trail back out of git history — commits/tokens per spec, per
task, per agent, per model — no external tracker.

## Choosing loop vs. graph

Default to **loop** — one task after another, single brain, single thread. It's simpler and it's
what most specs actually need. Reach for **graph**
([`methods/write-graph.md`](methods/write-graph.md), [ADR-0010](decisions/ADR-0010-graph-execution-strategy-for-ai-paced.md))
only when the plan genuinely has:

- **independent workstreams** that don't depend on each other (they'll run in parallel), or
- **a step that must route work backward on failure** — not just retry itself, but send an earlier
  stage back for rework (e.g. a review node that fails and sends the implementation node back).

If neither is true, `graph.yml` is complexity the spec doesn't need. A minimal one:

```yaml
strategy: graph
nodes:
  - id: schema
    tasks: [T001, T002]
  - id: api
    tasks: [T003, T004]
    depends_on: [schema]
  - id: frontend
    tasks: [T005, T006]
    depends_on: [schema]        # independent of "api" — runs in parallel with it
  - id: security_review
    tasks: [T007]
    depends_on: [api, frontend]
    role: security-review        # prefixed onto this node's brain prompt
    agent: opencode-deepseek     # optional — a different agent just for this node (ADR-0011);
                                 # omit to inherit whatever agent the run was launched with
edges:
  - from: security_review
    on: fail
    to: api                      # a failed review sends work back to "api", bounded (methods/write-graph.md)
```

A node's `agent` names an entry in [`adapters/agents.yml`](adapters/agents.yml) — a registry mapping
a symbolic name to a concrete (tool, provider, model) tuple, so a graph can deliberately spend a
stronger model on the node that needs it and a cheap local one on the nodes that don't. Optional;
most graphs don't need it.

**To see a `graph.yml` as a picture instead of reading the YAML:**
```bash
python3 scripts/graph-to-mermaid.py specs/<n>-<name>/graph.yml
```
prints a Mermaid flowchart — paste it into a markdown file, an Artifact, or Obsidian; it's the same
parser the walker itself uses, so the picture is never a second, drifting interpretation.

## Configuring which agent and model do the work

Two different places, depending on scope:

- **The whole run** (every task, loop or graph) — set when you launch it, as env vars on the
  [Implement](#the-loop-concretely) command:
  ```bash
  # Claude Code — model defaults to claude-sonnet-5
  PROVENANCE_MODEL=claude-sonnet-5 bash adapters/claude-code/run-ai-paced.sh

  # opencode — provider defaults to ollama, model to qwen2.5-coder:7b
  PROVIDER=ollama   MODEL=deepseek-coder:6.7b bash adapters/opencode/run-ai-paced.sh
  PROVIDER=lmstudio MODEL=qwen2.5-coder       bash adapters/opencode/run-ai-paced.sh
  ```
  See [`adapters/claude-code/README.md`](adapters/claude-code/README.md) and
  [`adapters/opencode/README.md`](adapters/opencode/README.md) for the full list of knobs
  (liveness timeouts, etc.).
- **One specific node in a graph** — [`adapters/agents.yml`](adapters/agents.yml), referenced by that
  node's `agent:` field (above). This is the only place a single graph run can use more than one
  agent/model at once.

## Getting started (do these in order)

The *process* is proven — every mechanism below has run for real, not just in a sandbox:
[`specs/001-metrics-json-output/`](specs/001-metrics-json-output/) and
[`specs/002-check-docs-structure/`](specs/002-check-docs-structure/) are two complete, real specs
(spec → plan → tasks → implemented → tests passing) built to validate the harness itself — one
`loop`, one `graph`, both driven by a real `claude` call, both now in this repo's git history as
worked examples. What's *not* done yet is **this project's own start** — the product hasn't been
specified, named, or even chosen a stack. That's what the steps below unblock, in the order they
actually unblock each other:

1. **Write `docs/00-vision-and-architecture.md`.** One page: what this project is, for whom, and
   why. Nothing else here explains the product — this is the one gap every other step assumes is
   filled. Not written yet.
2. **Run `/speckit-constitution`** to generate `.specify/memory/constitution.md` — the ratified
   principles every `/speckit-plan` Constitution Check gate checks against. Not generated yet
   (`docs/constitution.md` is a pointer to it, not a substitute — see that file).
3. **Decide this project's stack**, then write its own architecture ADRs — `ADR-0012` (pattern),
   `ADR-0013` (DI), `ADR-0014` (persistence), `ADR-0015` (networking), `ADR-0016` (quality
   gates/linter), `ADR-0017` (visual regression, if there's a UI). Still placeholders in `AGENTS.md`.
   Use [`decisions/ADR-TEMPLATE.md`](decisions/ADR-TEMPLATE.md) and
   [`methods/write-adr.md`](methods/write-adr.md).
4. **Set the 3 stack env vars** `ai-paced-run.sh` and `check-adapter-boundary.sh` require (they fail
   loud without them, on purpose — see their own `:?` lines): `GATE_CMD` (the test command),
   `DEPENDENCY_FILES_PATTERN` (this stack's manifest file(s), for the `dependency-add` gate),
   `APP_SOURCE_DIRS`/`APP_SOURCE_GLOBS` (where app code lives). Not set anywhere persistent yet.
5. **Fill in `AGENTS.md`'s remaining `<...>` placeholders** — package/module base, quality-gate tool
   (near the end of the file).
6. **Wire `verify-change`** for real — an in-session fast check (e.g. a `Stop` hook running
   `GATE_CMD`) plus a CI job running tests + linter + `check-knowledge.sh` +
   `check-adapter-boundary.sh` + `check-docs-structure.sh`. `adapters/claude-code/README.md`
   documents the pattern. Not wired yet.
7. **Specify this project's first real feature** — `/speckit-specify`, following
   [The loop, concretely](#the-loop-concretely) above. Everything before this step is one-time setup;
   this is where the project's own work actually starts.

Already true, no action needed: git hooks are enabled (`core.hooksPath=githooks` — commits
self-attribute provenance, tokens included); both `/speckit-*` skill sets are present and
hash-verified (Claude Code + opencode); 11 process-level ADRs are accepted (`ADR-0001`–`ADR-0011`).

## Going deeper

- [`index.md`](index.md) — the full knowledge graph, every doc cross-referenced.
- [`methods/`](methods/) — the *what/how* of each capability, tool-agnostic.
- [`decisions/`](decisions/) — every architecture call made so far, with its reasoning.
- [`docs/bootstrap-provenance.md`](docs/bootstrap-provenance.md) — how this repo was bootstrapped from
  a source project's neutral core, and what was genericized in the process. Historical record, not a
  how-to for using this project day to day — that's this file.
