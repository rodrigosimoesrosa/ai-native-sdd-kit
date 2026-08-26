# specs/ — one folder per feature

Created and driven by the Spec Kit `/speckit-*` commands (`.claude/skills/` for Claude Code,
`.opencode/command/` for opencode) — don't hand-author these from scratch; run the commands and let
the templates in `.specify/templates/` shape them.

```text
specs/NNN-feature-name/
├── spec.md              # /speckit-specify — the feature spec (WHAT/WHY, no implementation detail)
├── plan.md              # /speckit-plan — architecture + tech approach (constitution check gate)
├── research.md          # /speckit-plan Phase 0 — decisions & open questions resolved
├── data-model.md         # /speckit-plan Phase 1 — entities/relationships, if applicable
├── contracts/            # /speckit-plan Phase 1 — API/interface contracts, if applicable
├── quickstart.md         # /speckit-plan Phase 1 — how to validate the feature manually
├── tasks.md              # /speckit-tasks — the dependency-ordered, checkable task list
└── checklists/
    └── requirements.md   # /speckit-checklist — spec quality gate before planning
```

**Numbering:** sequential, three digits, kebab-case name (`001-first-feature`, `002-...`). The
number usually matches the feature branch name — the ai-paced harness resolves
`specs/$(git branch)/tasks.md` by default (override with `TASKS_FILE`).

**The loop:** `/speckit-specify` → `/speckit-clarify` (if needed) → `/speckit-plan` → `/speckit-tasks`
→ `/speckit-analyze` (optional cross-check) → **approve** → `/speckit-implement` (human-paced) or
the ai-paced harness (`scripts/ai-paced-run.sh`) → `/speckit-converge` if new work surfaces mid-way.
See [`methods/sdd-loop.md`](../methods/sdd-loop.md).

**Never skip the approval boundary:** ai-paced only ever *executes* an already-approved `tasks.md` —
it does not specify or plan (`run-modes.yml`).
