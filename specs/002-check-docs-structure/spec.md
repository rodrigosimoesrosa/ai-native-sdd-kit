# Feature Specification: docs structure guardrail

**Feature Branch**: `002-check-docs-structure`

**Created**: 2026-08-25

**Status**: Draft

**Input**: User description: "Add scripts/check-docs-structure.sh, a new CI guardrail validating that
decisions/*.md ADRs carry their required sections (Context, Decision, Consequences, Alternatives
considered, Resulting actions) in order, and that methods/*.md capability docs carry their own
required shape (an Intent line, an Invariants-type section) — alongside the existing
check-knowledge.sh and check-adapter-boundary.sh guardrails."

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Catch a malformed ADR before merge (Priority: P1)

Someone writing a new decision record (`decisions/ADR-*.md`) forgets a required section — e.g. drops
"Alternatives considered" — before opening a PR. Today nothing catches this until a human reviewer
happens to notice. This guardrail catches it the same way `check-knowledge.sh` already catches a
broken link: automatically, before merge.

**Why this priority**: this is the more consequential of the two checks — a malformed ADR is a
governance artifact other decisions link to and reason about; catching it early is worth more than
catching a malformed method doc, though both matter.

**Independent Test**: run the ADR-structure check alone against a fixture ADR missing a required
section and confirm it fails with a message naming the specific missing section and file.

**Acceptance Scenarios**:

1. **Given** every `decisions/ADR-*.md` file (excluding `ADR-TEMPLATE.md`) has `## Context`,
   `## Decision`, `## Consequences`, `## Alternatives considered`, and `## Resulting actions`
   headings, each appearing after the previous one, **When** the ADR-structure check runs,
   **Then** it passes with no output naming that file.
2. **Given** an ADR is missing one of the five required headings, **When** the check runs,
   **Then** it fails, naming the file and the specific missing heading.
3. **Given** an ADR has all five headings but out of order (e.g. "Alternatives considered" appears
   before "Decision"), **When** the check runs, **Then** it fails, naming the file and the
   out-of-order heading.
4. **Given** an ADR has the five required headings plus other headings interspersed (e.g. "Update —
   2026-08-11", "Trigger to revisit" — real, legitimate, already-in-use extra sections), **When** the
   check runs, **Then** it passes — extra headings are never a failure.

### User Story 2 - Catch a malformed method doc before merge (Priority: P2)

Someone writing a new `methods/*.md` capability doc forgets the `**Intent:**` opening line, or never
states the doc's invariants. This guardrail catches that the same way it catches a malformed ADR.

**Why this priority**: real, but lower-stakes than User Story 1 — a method doc drifting from
convention is a readability/consistency issue, not a governance-integrity one.

**Independent Test**: run the methods-structure check alone against a fixture method doc missing the
Intent line and confirm it fails, naming the file and which requirement is missing.

**Acceptance Scenarios**:

1. **Given** every `methods/*.md` file except `README.md` (an index, not a capability doc) opens with
   a `**Intent:**` line and contains at least one heading whose text includes the word "Invariant" in
   any casing (covering both the plural `## Invariants` convention and a legitimate variant like
   `## The one invariant`), **When** the methods-structure check runs, **Then** it passes.
2. **Given** a `methods/*.md` file (other than `README.md`) is missing the `**Intent:**` opening line,
   **When** the check runs, **Then** it fails, naming the file and the missing requirement.
3. **Given** a `methods/*.md` file has no heading containing the word "Invariant" in any form,
   **When** the check runs, **Then** it fails, naming the file and the missing requirement.

### Edge Cases

- What happens when `decisions/` or `methods/` contains zero matching files (a fresh clone before
  any ADR/method exists)? → each check passes trivially (nothing to violate), same posture
  `check-knowledge.sh` already takes for an empty `specs/` directory.
- What happens to `decisions/ADR-TEMPLATE.md` itself (its bracketed placeholders are not real
  section content)? → excluded by name from the ADR-structure check, the same way
  `check-knowledge.sh`'s own required-files list never expects the template to be a real ADR.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: A new script, `scripts/check-docs-structure.sh`, MUST run two checks: ADR structure
  (`decisions/ADR-*.md`, excluding `ADR-TEMPLATE.md`) and methods structure (`methods/*.md`,
  excluding `README.md`).
- **FR-002**: The ADR-structure check MUST fail, naming the specific file and missing/out-of-order
  heading, when any of `## Context`, `## Decision`, `## Consequences`, `## Alternatives considered`,
  `## Resulting actions` is absent or appears out of the required relative order in a given ADR.
- **FR-003**: The ADR-structure check MUST NOT fail an ADR for carrying additional headings beyond
  the five required ones.
- **FR-004**: The methods-structure check MUST fail, naming the specific file and missing
  requirement, when a `methods/*.md` file (other than `README.md`) lacks an opening `**Intent:**`
  line, or lacks any heading containing the word "Invariant" (case-insensitive, any form).
- **FR-005**: `scripts/check-docs-structure.sh` MUST exit non-zero if either check fails, and exit 0
  only when both pass — the same pass/fail contract `check-knowledge.sh` and
  `check-adapter-boundary.sh` already establish.
- **FR-006**: The two checks MUST be independent of each other's outcome — a failing ADR check MUST
  NOT prevent the methods check from also running and reporting its own result in the same
  invocation.

## Requirements — non-functional

- **NFR-001**: No new dependency — bash, git, and coreutils only, matching every existing script in
  `scripts/`.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Running the guardrail against this repo's *current, real* `decisions/` and `methods/`
  content exits 0 — every real file already satisfies the checked conventions (verified as part of
  this feature, not assumed).
- **SC-002**: Introducing exactly one malformed fixture file (a missing section, or a missing Intent
  line) causes the guardrail to fail and name that exact file and requirement — not a generic
  "something's wrong" message.
- **SC-003**: The guardrail adds negligible run time — comparable to `check-knowledge.sh`'s own
  (well under a second against this repo's current size).

## Assumptions

- Scope is a new, additive script — `check-knowledge.sh` and `check-adapter-boundary.sh` are
  untouched; wiring `check-docs-structure.sh` into CI/a pre-commit hook is a follow-up, not part of
  this feature.
- "Required order" for ADR sections means each required heading's line number is strictly greater
  than the previous required heading's — other (non-required) headings may appear anywhere,
  including between two required ones.
