<!-- Archived from README.md on 2026-08-25, once this project graduated from "freshly copied
bootstrap kit" to "a project actively using it" — README.md itself said to do this
("rm README.md — replace with the new project's own README", see below). Preserved verbatim as
history (Principle IV) rather than deleted; README.md is now the real usage guide. -->

# Bootstrap Kit — AI-native SDD project starter

This directory is a **ready-to-copy skeleton** of the neutral core extracted from this project
(`aI-native-android-development-system`). It is the part of the project that is **not** about
Android: the governance, method, and tooling layer that makes an AI-native, spec-driven repo work
with *any* stack and *any* AI coding tool.

**Provenance:** copied and genericized from this repo on 2026-08-24. ~95% of the source files were
already stack-agnostic verbatim; the remainder (4 files) had Android/Gradle specifics replaced with
env-var placeholders — see [What was changed](#what-was-changed-from-the-source-repo) below.

## What this gives a new project

- A **constitution** template + the discipline to keep it authoritative (Spec Kit).
- The **spec → plan → tasks → implement → verify → record** loop (`methods/sdd-loop.md`), with
  test-first as the fitness function.
- **ADRs** (architecture decision records) as the single place architecture gets decided — 9
  process-level ADRs already written (neutral core, Spec Kit adoption, methods/adapters layout,
  run modes, provenance, LLM observability boundaries, timeout outcome) — nothing to rewrite, they
  describe the *method*, not this project's Android choices.
- Two **run modes** (`run-modes.yml`): human-paced (interactive) and **ai-paced** (an autonomous
  harness that executes an approved `tasks.md` to completion, gated, with 4 human-only gates:
  merge / architecture-change / dependency-add / release — never crossed autonomously).
- A **tool-neutral harness** (`scripts/ai-paced-run.sh` + `scripts/lib/`) with a **pluggable brain**
  — proven portable by having two real adapters (Claude Code, opencode/local-LLM) drive it.
- **Automated provenance**: every commit self-attributes spec/method/agent/model via a git hook
  (`githooks/prepare-commit-msg`), plus content-free run-health/token metrics.
- A **CI guardrail** (`scripts/check-adapter-boundary.sh`, `scripts/check-knowledge.sh`) that keeps
  the neutral core honestly neutral — tool coupling can only live in `adapters/`.
- The **Spec Kit engine** itself (`.specify/`) — templates, bash scripts, workflows — plus the
  `/speckit-*` command definitions for both Claude Code (`.claude/skills/`) and opencode
  (`.opencode/command/`), so both brains can drive the same loop from day one.

## How to copy this into a new project

```bash
# from the new (empty or existing) project's repo root:
cp -r /path/to/this/repo/docs/bootstrap-kit/. .
rm README.md   # this file — replace with the new project's own README
git config core.hooksPath githooks   # activates auto-provenance (or: bash scripts/setup-hooks.sh)
```

Everything copies flat into the new repo root: `.specify/`, `.claude/skills/`, `.opencode/command/`,
`adapters/`, `methods/`, `decisions/`, `scripts/`, `githooks/`, plus `run-modes.yml`. The files
`CLAUDE.md`, `AGENTS.md`, `index.md`, `decisions/ADR-TEMPLATE.md`, `specs/README.md` in *this*
directory are new — authored fresh for a generic project (see below) — copy them too.

## Required setup after copying (in this order)

1. **Set the 3 stack env vars** the harness needs (used by `scripts/ai-paced-run.sh` and
   `scripts/check-adapter-boundary.sh`). Put them wherever this project keeps its dev env (a
   `.envrc`, CI env, or a small `scripts/project-env.sh` you `source` before `ai-paced-run.sh`):

   | Variable | Purpose | Example (Node) | Example (Python) |
   |---|---|---|---|
   | `GATE_CMD` | the fast, deterministic test command the verification gate runs | `npm test` | `pytest -q` |
   | `DEPENDENCY_FILES_PATTERN` | manifest file(s) whose change escalates the `dependency-add` human gate | `package\.json\|package-lock\.json` | `pyproject\.toml\|poetry\.lock` |
   | `APP_SOURCE_DIRS` + `APP_SOURCE_GLOBS` | where app code lives + which files to scan for tool-coupling | `src` / `*.ts *.tsx` | `src app` / `*.py` |

2. **Run `/speckit-constitution`** (Claude Code skill or opencode command, already wired) to write
   this project's *own* `.specify/memory/constitution.md` — the one from the source repo was
   deliberately **not** copied (it's Android-specific); only the blank
   `.specify/templates/constitution-template.md` is here.

3. **Write this project's own architecture ADRs** — `ADR-0012` (architecture pattern), `ADR-0013`
   (DI), `ADR-0014` (persistence), `ADR-0015` (networking), `ADR-0016` (quality gates/linter),
   `ADR-0017` (visual regression policy) — the numbers reserved for them in `AGENTS.md`, right after
   [ADR-0010](../decisions/ADR-0010-graph-execution-strategy-for-ai-paced.md) and
   [ADR-0011](../decisions/ADR-0011-per-node-agent-selection-for-graph-strategy.md) (graph execution +
   per-node agent selection — harness/process decisions, not stack ones, but the next real ADRs
   written after the 9 agnostic ones this kit ships with, renumbered sequentially from the source
   repo's own ADR-0001/0002/0008/0009/0010/0012/0013/0014/0015). Use `decisions/ADR-TEMPLATE.md`
   and `methods/write-adr.md`. These are decisions for *this* stack — don't copy the Android ones.

4. **Fill in `AGENTS.md`** (and let `CLAUDE.md`'s `@AGENTS.md` import stay as-is) — replace the
   `<...>` placeholders with this project's package base, module layout, and quality-gate tool.

5. **Wire `verify-change`** for this stack — an in-session fast check (e.g. a `Stop` hook running
   `GATE_CMD`) plus a CI job running the same tests + linter + `check-knowledge.sh` +
   `check-adapter-boundary.sh`. `adapters/claude-code/README.md` documents the pattern used here.

6. Optional, once the loop is proven once by hand (human-paced): try **ai-paced** with either brain
   — `adapters/claude-code/run-ai-paced.sh` or `adapters/opencode/run-ai-paced.sh` — against a real,
   approved `specs/<n>-<name>/tasks.md`.

## What was changed from the source repo

Only 4 files had stack-specific content genericized (everything else is a verbatim copy):

| File | Was | Now |
|---|---|---|
| `scripts/ai-paced-run.sh` | hardcoded `./gradlew :core:test :domain:test` + `libs.versions.toml\|build.gradle` pattern | `GATE_CMD` / `DEPENDENCY_FILES_PATTERN` env vars, required at runtime (fails loud if unset — the gate can never silently no-op) |
| `scripts/check-adapter-boundary.sh` | hardcoded `core core-ui domain data feature app` dirs + `*.kt`/`*.kts` globs | `APP_SOURCE_DIRS` / `APP_SOURCE_GLOBS` env vars, same fail-loud contract |
| `adapters/README.md`, `adapters/claude-code/README.md` | "the Android app", `gradle-verify.sh`/`detekt` named directly | generic wording, Android kept only as a *labeled example* alongside other stacks |

**Note on the 9 copied ADRs:** they're the source repo's real, accepted decision records —
renumbered sequentially (`ADR-0001`-`ADR-0009`) to close the gaps left by the Android-specific ADRs
that weren't copied (see below); some still carry that repo's own PR links/history in their
`Status` line (e.g. `ADR-0009`, ex-`ADR-0015`). Their
*content* (the method/decision) is what's reusable; treat them as **inherited** decisions rather
than rewriting history — if this project later amends one, append an amendment (per
`methods/write-adr.md`) referencing the new context, don't edit the accepted text.

Not copied (project-specific, would mislead a new project):

- `.specify/memory/constitution.md` (the filled constitution) — only the blank template travels.
- The source repo's own ADR-0003/0004/0005/0006/0007/0011 (Android architecture/DI/persistence/
  networking/quality-gate/visual-regression decisions) — reserved here as `ADR-0012`-`ADR-0017`
  (see step 3 above) for this project's own equivalents; write them, don't copy the Android ones.
- `docs/` narrative content (vision doc, etc.), `config/detekt/`, the Gradle project itself,
  `scripts/gradle-verify.sh`, `scripts/tests/` (the harness's own test suite — copy from the source
  repo directly if wanted). **Exception:** `docs/constitution.md` — the thin, tool-agnostic pointer
  that makes the constitution visible in graph tools (Obsidian doesn't index dot-paths) — *is*
  copied; the 7 ADRs that link to it need it.

## Reuse estimate

Across the ~450KB of neutral-core machinery scanned, **only 6 lines total** (before the edits above)
referenced Android/Gradle/Kotlin — everything else was already stack-agnostic. The 6 ADRs and the
Gradle project itself are the real "replace this" surface; the governance/method/harness/adapter
layer is the reusable ~90%+.
