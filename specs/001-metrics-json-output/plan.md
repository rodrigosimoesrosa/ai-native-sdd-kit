# Implementation Plan: metrics.sh JSON output mode

**Branch**: `001-metrics-json-output` | **Date**: 2026-08-25 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/001-metrics-json-output/spec.md`

**strategy**: loop *(methods/write-graph.md — a straight-line change to one script, no independent
workstreams, no conditional routing; graph would be complexity this spec doesn't need)*

## Summary

Add a `--json` mode to `scripts/metrics.sh`, a sibling of the existing default (text) and
`--markdown` modes, computing the exact same figures and emitting them as one JSON document instead
of human-formatted text — so a script (CI job, dashboard) can consume the provenance ledger without
scraping text or markdown tables.

## Technical Context

**Language/Version**: POSIX-ish bash (matches every other script in `scripts/` — no version bump,
no new interpreter).

**Primary Dependencies**: None new. Same as the existing modes: `git`, `awk`, `sed`, coreutils —
already required by this script and every sibling in `scripts/`.

**Storage**: N/A — reads git history only, writes nothing (read-only, same as today).

**Testing**: A new bash assertion script, `scripts/tests/test-metrics-json.sh` — builds a throwaway
git repo with a couple of provenance-stamped commits (mirroring the fixtures already used to validate
`scripts/metrics.sh` during ADR-0007's implementation), runs `scripts/metrics.sh --json`, and asserts
(a) the output parses as JSON via `python3 -c "import json,sys; json.load(sys.stdin)"` — no `jq`
dependency introduced — and (b) specific figures match what the text mode reports for the same fixture.

**Target Platform**: Wherever this project's other scripts already run — a developer's machine, CI.
No new platform constraint.

**Project Type**: CLI tooling script (this repo's own SDD meta-tooling, not the eventual product) —
`scripts/` category, same as `metrics.sh`'s existing siblings.

**Performance Goals**: N/A — same read-once-over-git-log cost as the existing modes; no new
performance characteristic.

**Constraints**: No new dependency (mirrors the `scripts/ai-paced-graph-run.py` precedent, ADR-0010
Decision §3 — "compose with what's already required," extended here to a shell script: no `jq`, JSON
assembled with the same `printf`/`awk` techniques the other two modes already use).

**Scale/Scope**: One existing file modified (`scripts/metrics.sh`), one new test script. No other
file needs to change — the metrics *computed* don't change, only a third *shape* to emit them in.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

`.specify/memory/constitution.md` has not been generated yet for this project (README.md's Project
status tracks this as pending; `/speckit-constitution` was deliberately deferred until the project's
structure settles — a decision made earlier, not revisited here). In its absence, this gate checks
against `AGENTS.md`'s condensed principles (the governing document today) and the ADRs that bear on
this feature:

- **Principle I (specs are the source of truth)** — ✅ this plan exists because an approved spec does;
  no implementation starts before `tasks.md` is approved (methods/run-modes.md's handoff boundary).
- **Principle III (tests as executable specification, NON-NEGOTIABLE)** — ✅ `scripts/tests/test-metrics-json.sh`
  is written test-first, in `tasks.md`, before the `--json` mode itself; it is what
  `GATE_CMD` (once this stack's env vars are set) or a direct invocation verifies.
- **ADR-0001/ADR-0003 (neutral core, no tool coupling)** — ✅ `scripts/` already carries tool-specific
  logic by design (it's the harness, not `methods/`); this change doesn't touch `methods/` and adds
  no new tool coupling.
- **ADR-0007/ADR-0008 (content-free provenance)** — ✅ FR-004/FR-005 (spec.md) require the JSON output
  to preserve the same measured/not-measured distinction and never surface content-bearing data —
  carried into `tasks.md` as an explicit acceptance check, not left implicit.

No violations; Complexity Tracking below is empty.

## Project Structure

### Documentation (this feature)

```text
specs/001-metrics-json-output/
├── plan.md              # this file
├── tasks.md             # /speckit-tasks output (next)
└── checklists/
    └── requirements.md  # spec quality checklist (done)
```

No `research.md`, `data-model.md`, `contracts/`, or `quickstart.md` — this feature has no unresolved
unknowns to research (Technical Context above has zero `NEEDS CLARIFICATION`), no data entities, and
no external interface contract beyond the CLI flag itself (documented directly in `tasks.md`'s
acceptance checks instead of a separate contracts file — proportionate to a one-file change).

### Source Code (repository root)

```text
scripts/
├── metrics.sh                    # MODIFIED — gains a --json branch alongside the existing
│                                  # text/--markdown ones
└── tests/
    └── test-metrics-json.sh      # NEW — the test-first fixture + assertions (Testing, above)
```

**Structure Decision**: No `src/`/`backend/`/`frontend/` — this project's own product source doesn't
exist yet (`docs/00-vision-and-architecture.md` and this stack's own ADRs are still pending, per
README.md's Project status). This feature lives entirely in `scripts/`, this repo's existing SDD
meta-tooling layer, alongside `metrics.sh`'s siblings.

## Complexity Tracking

*(empty — no Constitution Check violations to justify)*
