# Feature Specification: metrics.sh JSON output mode

**Feature Branch**: `001-metrics-json-output`

**Created**: 2026-08-25

**Status**: Draft

**Input**: User description: "Add a --json output mode to scripts/metrics.sh, alongside the existing
text and --markdown modes, so the same process metrics (commits and tokens per spec/task/agent/model,
outcome distribution) can be consumed programmatically instead of only read by a human or pasted into
a CI job summary."

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Consume metrics programmatically (Priority: P1)

Someone building tooling on top of this project's provenance ledger (a dashboard, an alerting rule, a
CI check that fails a build when timeouts spike) needs the same metrics `scripts/metrics.sh` already
computes, in a form their tool can parse directly — not scraped from text meant for a human to read.

**Why this priority**: without this, every consumer has to write its own git-log parsing (duplicating
logic this project already has, correctly, in one place) or fragile text-scraping of the human-readable
output. This is the whole value of the feature; there is no smaller useful slice.

**Independent Test**: run `scripts/metrics.sh --json` on a repo with at least one provenance-stamped
commit and confirm the output parses as valid JSON containing the same figures the text mode reports.

**Acceptance Scenarios**:

1. **Given** a repo with provenance-stamped commits, **When** `scripts/metrics.sh --json` runs,
   **Then** stdout is a single valid JSON document (no other text on stdout) containing every metric
   the text/markdown modes already report: commit/lines totals, ai-paced share, commits per
   spec/task/agent/method, run metrics (tokens/latency/retries/errors/timeouts), outcome distribution,
   and tokens per spec/task/model.
2. **Given** a repo with zero provenance-stamped commits (the hook was never enabled), **When**
   `scripts/metrics.sh --json` runs, **Then** it still emits valid JSON — empty collections, not an
   error — matching the text mode's existing "(none — run scripts/setup-hooks.sh)" case.
3. **Given** the three existing modes (default text, `--markdown`, and the new `--json`), **When** each
   runs against the same repo state, **Then** the underlying figures agree — the same commit count,
   the same per-spec breakdown — only the shape differs.

### Edge Cases

- What happens when a metric has no data (e.g. no `Provenance-Task` trailers exist yet in this repo)?
  → an empty array/object for that field, never an omitted key and never a fabricated zero mixed with
  real zeros (content-free invariant, ADR-0007/ADR-0008 — a JSON consumer must be able to tell
  "zero, measured" from "not measured" the same way the text mode's `-`/omission convention already
  does).
- What happens if `--json` is combined with `--markdown` (conflicting mode flags)? → the last flag
  wins, consistent with how a single-mode flag CLI conventionally behaves; no silent double-output.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: `scripts/metrics.sh` MUST accept a `--json` flag, alongside the existing default (text)
  and `--markdown` modes.
- **FR-002**: In `--json` mode, the script MUST emit exactly one valid JSON document to stdout and
  nothing else on stdout (diagnostics, if any, go to stderr).
- **FR-003**: The JSON output MUST include every metric already computed by the text/markdown modes:
  commit and line totals, ai-paced share, commits per spec, per task, per agent, per method, run
  metrics (tokens/latency-ms/retries/errors/timeouts), outcome distribution, and tokens per spec, per
  task, and per model.
- **FR-004**: The JSON output MUST distinguish "measured zero" from "not measured" for every numeric
  field that already carries this distinction in the other two modes (the same content-free
  `-`/omission convention already governs this — ADR-0007 §"0 vs not-measured").
  reflect the current git history, not a cached or stale prior run.
- **FR-005**: The JSON output MUST NOT include content-bearing data (no prompt/response text, no
  commit messages, no diffs) — only the same numeric/enum/identifier data the other two modes already
  surface (spec names, task IDs, agent/model/outcome labels, counts).

### Key Entities

- **Metrics document**: the JSON emitted by `--json` mode — one object per invocation, covering the
  same scope (repo-wide, from `HEAD`) the text/markdown modes already cover.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: `scripts/metrics.sh --json` output parses successfully with a standard JSON parser,
  100% of the time it exits 0.
- **SC-002**: Every figure present in the text mode's output for a given repo state is also present,
  and numerically identical, in that same state's `--json` output — zero discrepancies.
- **SC-003**: A consumer can go from "I need one of these metrics in my own tool" to "I have it parsed"
  without writing any text-scraping or markdown-table-parsing code — a JSON parse call is sufficient.

## Assumptions

- Scope is `scripts/metrics.sh` only — no new script, no change to what is measured, only a new output
  shape for what is already measured.
- The consumer is a script/program (CI job, dashboard, another tool in this repo), not a human reading
  a terminal — that's what the existing text/markdown modes are for; this feature does not replace or
  change them.
- No new dependency: JSON is assembled the same way this project's shell scripts already assemble
  output (no `jq`, no new interpreter) — consistent with `scripts/metrics.sh` staying a bash + git +
  coreutils script like every other script in `scripts/`.
