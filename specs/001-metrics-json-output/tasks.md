# Tasks: metrics.sh JSON output mode

**Input**: Design documents from `/specs/001-metrics-json-output/`
**Prerequisites**: plan.md

**Tests**: Principle III (this project's constitution substitute, `AGENTS.md` — non-negotiable,
test-first) requires a test before implementation for every task, overriding Spec Kit's generic
"tests are optional" default for this project.

**Organization**: One user story (P1) — the whole feature is that single slice; no Setup or
Foundational phase is needed beyond it.

## Phase 1: User Story 1 - Consume metrics programmatically (Priority: P1)

**Goal**: `scripts/metrics.sh --json` emits every metric the text/markdown modes already compute, as
one valid JSON document.

**Independent Test**: run `scripts/metrics.sh --json` against a repo with provenance-stamped
commits; the output parses as JSON and its figures match the text mode's for the same repo state.

- [x] T001 [US1] Write `scripts/tests/test-metrics-json.sh`: build a throwaway git repo fixture with
      2-3 commits carrying `Provenance-*` trailers (spec/task/agent/model/tokens — cover at least one
      "not measured" field to exercise FR-004), run `scripts/metrics.sh --json` against it, and
      assert (a) the output parses via `python3 -c "import json,sys; json.load(sys.stdin)"` and (b)
      specific fields match hand-computed expected values for that fixture. This MUST fail right now
      (red) — `--json` does not exist yet.
- [x] T002 [US1] Add `--json` flag recognition to `scripts/metrics.sh` (alongside the existing
      `--markdown` check) — parse-only step, no output change yet; confirm the script still exits 0
      with an unimplemented/placeholder JSON branch.
- [x] T003 [US1] Implement full JSON emission in `scripts/metrics.sh`'s `--json` branch: every field
      the text/markdown modes already compute (commit/line totals, ai-paced share, commits per
      spec/task/agent/method, run metrics, outcome distribution, tokens per spec/task/model) — reusing
      the same already-computed shell variables (`$commits`, `$per_spec`, `$tok_total`, etc.), not
      re-deriving anything from git a second time.
- [x] T004 [US1] Run `scripts/tests/test-metrics-json.sh`; it MUST now pass (green). Fix
      `scripts/metrics.sh` until it does — do not weaken the test. **PASS on first run** — matched
      the hand-computed fixture exactly.

**Checkpoint**: `scripts/metrics.sh --json` is complete and independently verified.

## Phase 2: Polish & Cross-Cutting Concerns

- [x] T005 Update the usage comment at the top of `scripts/metrics.sh` to document `--json` alongside
      the existing `--markdown` line, matching that line's style exactly. Done alongside T002/T003.

## Dependencies

- T001 before T002/T003 (test-first: the test must exist, and fail, before implementation starts).
- T002 before T003 (flag recognition before the branch has real content).
- T003 before T004 (implementation before the "now it passes" check).
- T005 after T004 (document the finished, verified behavior — not a moving target).
- No `[P]` tasks — every task touches `scripts/metrics.sh` or depends on the immediately preceding
  one; nothing here is independently parallelizable (consistent with `plan.md`'s `strategy: loop`).

## Implementation strategy

MVP = all of Phase 1 (T001-T004); Phase 2 (T005) is a one-line documentation follow-up, not a
separate increment. There is no smaller useful slice — the feature has exactly one requirement.
