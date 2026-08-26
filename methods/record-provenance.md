# Method: record provenance

**Intent:** every change is traceable to *which specification, which method, and which agent or person
(and which model)* produced it — so "who/what made this, and on whose authority?" always has an
answer. Recorded in **version-control metadata**, never in application code.

## What to record, per change

- **Spec** — the unit of work the change serves.
- **Task** — the specific checklist item (e.g. `T003`) from that spec's `tasks.md` this commit
  completes — derived automatically by diffing `tasks.md`'s checked items against the last commit,
  never passed in explicitly (same auto-detection spirit as Spec, derived from the branch). Requires
  the **one task, one commit** discipline (`sdd-loop.md`, Implement stage) to stay 1:1; a commit that
  checks off more than one task records all of them, comma-joined — an honest signal the discipline
  was broken, not silently dropped. **Not globally unique**: `T001`/`T002`/... are only unique *within*
  a spec's `tasks.md`, so an aggregate keyed on Task alone conflates same-numbered tasks across
  different specs — read it together with Spec when that matters.
- **Method** — the capability/stage that produced it (or "manual").
- **Agent** — the agent or person who authored it (or "human").
- **Model** — the model, when an agent authored it.

## How

- Attach the record as **commit trailers** — structured `Key: value` lines in the commit message.
  Metadata, not code: it never appears in the application sources.
- **Automate it**: a commit hook stamps the trailers from the branch/spec and from context provided by
  the driver, so no one has to remember. It must not double-stamp.
- **Make it queryable**: the trailers form a ledger readable straight from history — grouped per spec,
  per agent/model — and the same history yields the process's health metrics.

## Invariants

- Provenance lives in the repository's own history (reproducible by cloning); no external tracker.
- It records authorship and authority; it never gates or blocks — that is the verification method's job.
- The autonomous driver (see [`run-modes`](run-modes.md)) supplies its identity so its changes are
  self-attributing; absent any context, the author defaults to a person.

## Run metrics (tokens + run-health)

Beyond authorship, a change may carry **content-free run metrics** — how much work it took and how
the run went (spec `006`; [ADR-0007](../decisions/ADR-0007-per-commit-token-cost-aggregate.md),
[ADR-0008 §3](../decisions/ADR-0008-llm-diagnostic-telemetry-traces-logs-evals.md)). Same channel as
provenance (commit trailers), same automation (the hook stamps them).

- **Keys:** `Provenance-Tokens`, `Provenance-Latency-Ms`, `Provenance-Retries`, `Provenance-Errors`,
  `Provenance-Outcome` (`ok` | `error` | `cancelled` — model-level `refusal`/`cutoff` deferred to
  ADR-0008). Cost/USD is deferred to a later phase.
- **`0` vs not-measured:** a measured `0` is recorded as `0`; an unmeasured value is **omitted**, and
  the metrics view skips it. Never fabricate a value; never block a commit.
- **Where the values come from:** a session does not commit, so writers put values in a transient
  sidecar inside `.git/` (`sdd-harness/run-metrics.env`, never tracked) — the neutral **harness** writes
  run-health, the tool **adapter** writes tokens ([ADR-0006](../decisions/ADR-0006-llm-runtime-observability-adapter-scoped.md)
  boundary). The hook reads it on the next commit, stamps present keys, and **deletes** it
  (consume-once → one session = one commit, no double counting).
- **Aggregation:** `scripts/metrics.sh` sums them per spec/task/agent/model; per-model token sums are
  labelled approximate (tokenizers differ across models).
- **Content-free invariant:** only numeric/enum values ever reach git — prompts/responses never do.
