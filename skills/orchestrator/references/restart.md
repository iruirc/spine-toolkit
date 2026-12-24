# Orchestrator — redo, restart, catch-up

Read when `action` is `redo`, `restart`, `restart-full`, `catch-up` or `fix-review` (`SKILL.md` → **References**).
`SKILL.md` keeps a line `→ references/restart.md, **<heading>**` where each paragraph below stood, and
each `##` heading here names the section of `SKILL.md` it stood in. A word such as "below" or "step 6"
points into that section of `SKILL.md`.

## Stage Management

Action and archival semantics:

| Action | Semantics | What gets archived in `_archive/` | Where it starts |
|---|---|---|---|
| `run --from <stage>` | Skip previous stages | nothing | from `<stage>` |
| `redo <stage>` | Redo one stage | `<stage>` artifact | from `<stage>`, after = untouched |
| `restart <stage>` | Reset and rerun from stage to end | `<stage>` and all subsequent | from `<stage>` to end of profile |
| `restart-full` | Full reset | all artifacts (a RESEARCH task's `experiment/` stays in place) | from the profile's first stage |
| `catch-up` | Validate, review and close the commits after Done | `Review.md`, `Done.md` | from `Validation` to the end |
| `fix-review` | Fix Review's findings as one plan phase, then validate, review and close — after `CHANGES_REQUESTED`, or after `APPROVED` with the findings the owner chose | `Review.md`, `Done.md`, `Validation.md` — so each round leaves in `_archive/` the `Validation.md` that stood before it | from the code-changing stage to the end |

**The Plan of a restart.** The backup is a copy, so the old `Plan.md` stays in the task folder with its
phases ✅, and the code stage skips those. A Plan stage in the range of a `restart` or `restart-full` is
therefore written anew, every phase ⚪. Plan knows this from the contract's `action`, so in `manual`
every stage dispatch of such a run carries its `action`, not the first alone. In an epic a step whose
folder exists keeps its row and state. The one exception is a Plan repeated after an answer
(`SKILL.md` → Gating, **After Plan: its open questions.**).

**Catch-up from `DONE/`.** A `catch-up` of a task in `<tasks_root>/DONE/` first moves it back to `ACTIVE/` the way `/task-move` does — before any backup is taken, so `archive_paths` name files under `ACTIVE/` — and moves it back into `DONE/` once the run returns with `Done` completed. A catch-up stopped at `CHANGES_REQUESTED` goes on with `fix-review`: `after_done` gives its Done the catch-up phase, and the task moves back into `DONE/` the same way.

**All redo / restart operations in manual mode require a structured confirmation BEFORE archiving.**
