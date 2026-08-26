# Implementation Plan: docs structure guardrail

**Branch**: `002-check-docs-structure` | **Date**: 2026-08-25 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/002-check-docs-structure/spec.md`

**strategy**: graph *(methods/write-graph.md — two genuinely independent checks, ADR structure and
methods structure, share no code and no file — they can and should run in parallel; a third node
combines them into one entrypoint script, depending on both. This is the shape graph exists for, not
a straight line.)*

## Summary

Add `scripts/check-docs-structure.sh`, a new guardrail validating `decisions/*.md` ADR structure
(required sections, in order) and `methods/*.md` capability-doc structure (Intent line, an
Invariants-type heading) — two independent checks combined into one pass/fail entrypoint, alongside
the existing `check-knowledge.sh`/`check-adapter-boundary.sh` guardrails.

## Technical Context

**Language/Version**: bash (matches every existing guardrail in `scripts/`).

**Primary Dependencies**: None new — `grep`/`awk`/`sed`, same as `check-knowledge.sh` and
`check-adapter-boundary.sh`.

**Storage**: N/A — read-only, scans `decisions/` and `methods/`.

**Testing**: three test scripts, one per node (file-isolated, same reasoning as the implementation
split below) — `scripts/tests/test-check-adr-structure.sh` (fixture ADRs: well-formed, missing a
section, out of order — FR-002/FR-003), `scripts/tests/test-check-methods-structure.sh` (fixture
method docs: well-formed, missing Intent, missing an Invariant-type heading — FR-004), and
`scripts/tests/test-check-docs-structure.sh` (the combining entrypoint: FR-005/FR-006, plus SC-001
directly — running against *this repo's real* `decisions/`/`methods/` exits 0).

**Target Platform**: Same as every other script in `scripts/` — dev machine, CI.

**Project Type**: CLI tooling script (this repo's own SDD meta-tooling).

**Performance Goals**: N/A — same order of magnitude as `check-knowledge.sh` (SC-003).

**Constraints**: No new dependency (NFR-001).

**Scale/Scope**: One new script + one new test script. `check-knowledge.sh`/`check-adapter-boundary.sh`
are untouched (Assumptions, spec.md) — wiring this into CI is explicitly out of scope.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

`.specify/memory/constitution.md` is still pending (README.md's Project status) — checked against
`AGENTS.md` and the bearing ADRs instead, same posture as spec 001's plan:

- **Principle I** — ✅ this plan exists because an approved spec does.
- **Principle III (test-first, NON-NEGOTIABLE)** — ✅ `tasks.md` writes the test before either check's
  implementation, per user story, same as spec 001.
- **ADR-0010 (graph strategy)** — ✅ this is the shape ADR-0010 exists for: independent workstreams,
  no conditional routing needed (neither check can meaningfully fail the other, so no `on: fail` edge
  is warranted here — unlike the security-review example in `methods/write-graph.md`).
- **ADR-0001/ADR-0003 (no tool coupling)** — ✅ new script lives in `scripts/`, not `methods/`; no
  tool-specific logic introduced.

No violations; Complexity Tracking below is empty.

## Project Structure

### Documentation (this feature)

```text
specs/002-check-docs-structure/
├── plan.md              # this file
├── tasks.md             # /speckit-tasks output (next)
├── graph.yml             # authored after tasks.md exists (methods/write-graph.md step 2)
└── checklists/
    └── requirements.md  # spec quality checklist (done)
```

### Source Code (repository root)

```text
scripts/
├── check-docs-structure.sh                  # NEW — combining entrypoint (node "combine";
│                                             # sources both lib files below, reports both results)
├── lib/
│   ├── check-adr-structure.sh               # NEW — ADR-structure check (node "adr_check")
│   └── check-methods-structure.sh           # NEW — methods-structure check (node "methods_check")
└── tests/
    ├── test-check-adr-structure.sh          # NEW — node "adr_check"'s own test (file-isolated)
    ├── test-check-methods-structure.sh      # NEW — node "methods_check"'s own test (file-isolated)
    └── test-check-docs-structure.sh         # NEW — node "combine"'s own test
```

**Structure Decision**: Same as spec 001 — this project's own product source doesn't exist yet; this
feature lives entirely in `scripts/`, alongside its siblings. **Deliberately three files, not one**:
graph mode dispatches "adr_check" and "methods_check" as two genuinely concurrent processes (ADR-0010)
— each editing the SAME file would be a real write conflict, not just an aesthetic one. Splitting
into `scripts/lib/check-adr-structure.sh` and `scripts/lib/check-methods-structure.sh` (mirroring the
existing `scripts/lib/run-metrics.sh`/`scripts/lib/brain-watchdog.sh` pattern — small, sourced helper
files) makes the two nodes file-isolated by construction; `check-docs-structure.sh` only sources both
and combines their results, and is the one file the "combine" node touches, after both parallel
nodes are done.

## Complexity Tracking

*(empty — no Constitution Check violations to justify)*
