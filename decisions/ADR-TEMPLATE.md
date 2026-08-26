# ADR-NNNN: <short, decisive title>

**Status:** Proposed | Accepted | Superseded by [ADR-NNNN](ADR-NNNN-....md) | Amended by ...
**Date:** YYYY-MM-DD
**Deciders:** <who>

**Related:** [ADR-NNNN](ADR-NNNN-....md) *(optional — related/supersedes/amends/closes)*

## Context

What forces are at play — technical, business, constraints? What problem does this decision
resolve? Be concrete; a reader with no other context should understand *why this came up*.

## Decision

What was chosen, stated as a plain declarative sentence. Concrete enough that "does this task
comply?" has an unambiguous answer.

## Consequences

- **Positive:** what this makes easier/possible.
- **Negative / costs:** what this makes harder, what it forecloses. Be honest — every real decision
  costs something.
- **Neutral:** side effects that are neither win nor loss.

## Alternatives considered

- **<Alternative A>** — what it was, why it lost.
- **<Alternative B>** — what it was, why it lost.

## Resulting actions

- [ ] <concrete follow-up this decision implies — a task, a doc to update, a gate to add>

---

*Guidance: write one file per decision, numbered sequentially and immutable once accepted — a
change is a new ADR or an amendment appended here, never a rewrite of accepted text (see
[`methods/write-adr.md`](../methods/write-adr.md)). Record it when the decision is cross-cutting or
hard to reverse: an architecture choice, a dependency addition, a convention, or a correction to an
earlier decision — these are also the human-gate points (`run-modes.yml`).*
