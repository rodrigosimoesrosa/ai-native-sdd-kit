# Tasks: docs structure guardrail

**Input**: Design documents from `/specs/002-check-docs-structure/`
**Prerequisites**: plan.md

**Tests**: Principle III (test-first, non-negotiable) — every implementation task is preceded by its
own test task, in its own file (file-isolated per node, `plan.md`'s Structure Decision — two nodes
running concurrently must never write the same file).

**Organization**: Two independent user stories (US1 P1, US2 P2) — each self-contained in its own
files — plus a Polish phase that combines both. `graph.yml` (authored next, after this file) makes
US1 and US2 run as two parallel graph nodes; nothing here is `[P]`-marked within a phase because each
phase's own three tasks are strictly sequential (test → implement → verify).

## Phase 1: User Story 1 - Catch a malformed ADR before merge (Priority: P1)

**Goal**: `scripts/lib/check-adr-structure.sh` fails loud, naming file + missing/out-of-order
heading, for any `decisions/ADR-*.md` (excluding `ADR-TEMPLATE.md`) missing one of the five required
headings or carrying them out of order — and passes for every real ADR in this repo today.

**Independent Test**: run `scripts/tests/test-check-adr-structure.sh` alone.

- [x] T001 [US1] Write `scripts/tests/test-check-adr-structure.sh`: fixture ADRs in a throwaway
      directory — one well-formed (all five headings, in order, plus an extra one interspersed, to
      cover FR-003), one missing `## Alternatives considered`, one with `## Alternatives considered`
      before `## Decision` (out of order) — assert pass/fail and that failure messages name the exact
      file and heading (FR-002). This MUST fail right now (red) — the script under test doesn't exist.
- [x] T002 [US1] Implement `scripts/lib/check-adr-structure.sh`: scans `decisions/ADR-*.md` excluding
      `ADR-TEMPLATE.md`, checks the five required headings are present with each one's line number
      greater than the previous required heading's (FR-002), never flags extra headings (FR-003).
- [x] T003 [US1] Run `scripts/tests/test-check-adr-structure.sh`; it MUST now pass (green). Fix
      `scripts/lib/check-adr-structure.sh` until it does — do not weaken the test. **PASS.**

**Checkpoint**: the ADR-structure check is complete and independently verified.

## Phase 2: User Story 2 - Catch a malformed method doc before merge (Priority: P2)

**Goal**: `scripts/lib/check-methods-structure.sh` fails loud, naming file + missing requirement, for
any `methods/*.md` (excluding `README.md`) missing the `**Intent:**` opening line or any heading
containing "Invariant" — and passes for every real method doc in this repo today (including
`methods/run-modes.md`'s `## The one invariant`, a real, legitimate non-plural match).

**Independent Test**: run `scripts/tests/test-check-methods-structure.sh` alone.

- [x] T004 [US2] Write `scripts/tests/test-check-methods-structure.sh`: fixture method docs — one
      well-formed (`**Intent:**` line + an `## Invariants` heading), one well-formed with a
      non-plural variant heading like `## The one invariant` (must still pass — covers the real
      `run-modes.md` case), one missing the Intent line, one with no Invariant-type heading at all —
      assert pass/fail and that failure messages name the exact file and requirement (FR-004). This
      MUST fail right now (red) — the script under test doesn't exist.
- [x] T005 [US2] Implement `scripts/lib/check-methods-structure.sh`: scans `methods/*.md` excluding
      `README.md`, checks for an opening `**Intent:**` line and at least one heading matching
      "Invariant" case-insensitively in any form (FR-004).
- [x] T006 [US2] Run `scripts/tests/test-check-methods-structure.sh`; it MUST now pass (green). Fix
      `scripts/lib/check-methods-structure.sh` until it does — do not weaken the test. **PASS** (after
      normalizing T004's test to source-and-call a function, matching T001's convention — the two
      nodes' tests, written independently and concurrently, had picked different calling interfaces;
      reconciled without weakening any assertion, since neither had implemented anything yet).

**Checkpoint**: the methods-structure check is complete and independently verified.

## Phase 3: Polish & Cross-Cutting Concerns

**Depends on**: Phase 1 AND Phase 2 both complete (this is the "combine" node — ADR-0010's
`depends_on: [adr_check, methods_check]`).

- [x] T007 Write `scripts/tests/test-check-docs-structure.sh`: asserts `scripts/check-docs-structure.sh`
      sources and runs both checks, exits non-zero if either fails and 0 only if both pass (FR-005),
      and that one check's failure doesn't prevent the other from also reporting (FR-006). Also runs
      it against *this repo's real* `decisions/` and `methods/` directly and asserts exit 0 (SC-001 —
      today's real docs already satisfy both checks, not merely assumed). This MUST fail right now
      (red) — the entrypoint doesn't exist yet.
- [x] T008 Implement `scripts/check-docs-structure.sh`: sources `scripts/lib/check-adr-structure.sh`
      and `scripts/lib/check-methods-structure.sh`, runs both, reports both results, exits non-zero
      if either failed.
- [x] T009 Run `scripts/tests/test-check-docs-structure.sh`; it MUST now pass (green), including the
      real-repo check (SC-001). Fix until it does — do not weaken the test. **PASS on first run**,
      including SC-001 against this repo's real `decisions/`/`methods/`.

## Dependencies

- Within each phase: test → implement → verify, strictly sequential.
- Phase 1 and Phase 2 are mutually independent — neither reads, writes, or requires anything the
  other produces (`graph.yml` runs them as parallel nodes).
- Phase 3 depends on both Phase 1 and Phase 2 being complete.
- No `[P]` markers — parallelism here is expressed at the graph level (`graph.yml`), not within a
  phase's own strictly-ordered three tasks.

## Implementation strategy

MVP = Phase 1 alone (the higher-priority, more consequential check — spec.md's User Story 1 is
independently valuable even without Phase 2). Phase 2 is the next increment. Phase 3 only makes
sense once both exist — it has no smaller useful slice of its own.
