# Task Scale

One axis, two values, and the same guarantees at both. `scale` decides how deep a task's pipeline
goes; it never decides whether the work is checked.

## The two values

`full` runs every stage as its own agent writing its own artifact — the behaviour every project had
before this axis existed, and the value a project gets when its config says nothing.

`lite` folds the investigating stage into the artifact that consumes it and drops the sections
nothing downstream reads. It is cheaper, not looser.

There is no third value. A third needs two thresholds and a corpus calibrated for neither.

A `QUICK` task is always `lite`, whatever `[SCALE]` says: `scripts/resolve-settings.sh` resolves it
from the type. That is not a third value either. QUICK drops the floor's Reproduce and its Plan
stage, which no value of this axis may do, so it is a task type the user chooses, with an entry
check of its own in place of the ratchet (`skills/workflow-quick/SKILL.md`).

## Resolution

```
Task.md [SCALE]  →  the epic's Task.md [SCALE] for a .step/ folder  →  the project config [SCALE]  →  full
```

First hit wins. A missing field is the default, not an error. The orchestrator resolves this once
per dispatch and ships the result in the Outbound Contract, for the same reason `walkthrough`
travels there: a workflow script has no filesystem and cannot read the value for itself. Every
other resolved field takes the same shape; `conventions/task-settings.md` holds the full chain and
field table.

## Two levers, one value

The value moves two different things, and a skill's text has to keep them apart — otherwise
"make it lighter" reads as "make it worse".

| Lever | What it cuts | How it pays |
|---|---|---|
| Stage gating | which stages get an agent of their own | directly: every agent carries a full starting context on every one of its steps |
| Structure gating | which sections an artifact carries | through re-reading: a section enters the starting context of every later agent |

They do not get separate flags. Separate flags would be a matrix of states with nothing to
calibrate them against.

A folded stage is not a stop either. In `manual`, where every stage is a dispatch and a question of
its own, the orchestrator passes over the stage `lite` folded and goes to the one that does its work
(`skills/orchestrator/SKILL.md` → State Detection → Folded stages): a stop after a stage that did
nothing teaches the owner to answer stops without reading them.

The open questions of a folded stage are in `Plan.md`, and in `manual` they are asked after Plan
(`skills/orchestrator/SKILL.md` → Gating, **After Plan: its open questions.**).

## The floor

No value of `scale` removes any of these:

- one git commit per green phase, with the phase's tests run before it;
- `Reproduce` for BUG — a proven red run before the fix;
- `Validation` — a build and a test run, by an agent of its own;
- `Review` — by an independent agent, with a verdict on the artifact's first line.

`[NEED_REVIEW] = [false]` in `Task.md` still removes `Review`: it is the author's own switch, and
the axis does not override one (see "Explicit beats the axis").

An artifact that a `lite` run does write is shorter. An artifact that carries a guarantee is still
written, and still by the agent whose independence is the point.

## The ratchet

A `lite` run can be raised to `full`. Once a task is running it is never lowered, by anyone. The one
lowering is the owner's yes to the suggestion below, and that is asked before anything has run.

That includes the owner's word for one run: `--set scale=full` always applies, while
`--set scale=lite` does not beat a `[SCALE] = [full]` in the task's or the epic's `Task.md`, which
may be this ratchet's own write-back — the file does not say whose word it was. Over the project's
`[SCALE]` and the default, a run's `lite` applies (`conventions/task-settings.md` → The chain).

Two points, both before anything expensive:

| Point | Who decides | Why there |
|---|---|---|
| the end of the profile's first investigating stage | the agent that has just measured the perimeter | before it, nobody knows the perimeter |
| the entry to `Plan` | the planner, holding the work-item list | the last point before implementation |

Where `lite` has folded the investigating stage into `Plan`, both points collapse into the planner's
first act. Once an implementing stage (`Execute` / `Fix` / `Refactor` / `Write`) has started, the
ratchet is closed.

Raise if **any one** of these holds:

1. the perimeter is more than five production files, or spans more than one package;
2. the change crosses a package boundary or a public API other code depends on;
3. the work items do not fit in a single phase;
4. you cannot state the mechanism in one paragraph — for BUG, the root cause is not localized.

An agent raises the scale by returning `scale_escalation: {to: "full", reason: "<what you found>"}`
**and then writing its own artifact at the new depth**, in the same pass. One agent, one artifact,
no re-dispatch of work already done.

The orchestrator writes `[SCALE] = [full]` back into `Task.md` on receiving it, so a rerun does not
rediscover the same finding, and dispatches whatever is left of the range at `full`. Two cases
produce no write-back: a run already at `full` has nothing to raise, and `[SCALE] = [full]` already
in `Task.md` is the author's own decision, which a stage does not get to re-make. Because the value
lives in the file, a later `redo` of any stage runs at `full` too — the size is a property of the
task, not of one dispatch.

## Suggesting lite

A project whose config says nothing, or says `full`, runs every task at `full`, including one that
did not need it. The orchestrator offers the cheaper value once, where a person is already looking:
the confirmation of a manual run (`skills/orchestrator/SKILL.md`, Resolution Algorithm step 6). It
is a question, never a lowering. Nothing lowers a scale unasked, and the ratchet raises the task
back to `full` the moment a stage finds the perimeter larger than `Task.md` said.

The offer is made only when all of these hold:

- the scale resolved to `full`, and the resolver's `sources.scale` is `project` or `default`. A
  scale from this run's `--set`, from the task's `Task.md` or from the epic's `Task.md` is somebody's
  word, and a QUICK task is `lite` already;
- the profile is FEATURE, BUG or REFACTOR, the three that have a `lite` run to offer;
- nothing of the task has run: the action is `run` or `restart-full`, the start is the profile's first
  stage, and the task folder holds no stage artifact, nor one in `_archive/`. A task past its first stage is under the ratchet,
  which only raises;
- `Task.md` reads as a small task. The signs are qualitative, and none is a count: the change has
  one point, the expected behaviour fits a short list or a table, and it adds no module, no public
  API and no migration. A `Task.md` that is silent on one of them does not show it, so the offer is
  not made.

An answer of yes writes `[SCALE] = [lite]` into `Task.md`, in the place a raise writes `full`, and
the run goes at `lite`. Any other answer writes nothing, and the question is asked again at the next
manual run: the project's value has not changed.

The offer is made in `manual` mode and nowhere else. `auto` asks no one, and a command that already
named its profile and its mode skips the confirmation, the offer with it.

## Explicit beats the axis

`scale` sets the default for an artifact that has its own switch, and loses to that switch when it
is set. `[WALKTHROUGH] = [deep]` in `Task.md` writes `Walkthrough.md` on a `lite` run, and so does
`--set walkthrough=deep` for one run. The reverse
does not hold: `full` turns nothing back on that the user turned off. An axis that silently
overrode an addressed decision would be the opacity this design exists to avoid. The same one-shot
resolution means a mid-run raise to `full` does not turn `walkthrough` back on either: the
orchestrator resolved it once before dispatch, and the script has no way to re-resolve it.
`[PLAN_CHECK]` and `[DONE_CHECK]` are switches of the same kind: `auto` reads `Plan.md` and `Done.md`
back at `full` only, and an explicit `on` or `off` stands at either scale.

## Length is not measured

No artifact has a line ceiling, at either value. `lite` once also capped how many lines `Plan.md`,
`Reproduce.md`, `Review.md`, `Validation.md` and `Done.md` could run to, and a step's `Task.md` at
every scale, and a script sent an artifact over its ceiling back for a trim. The ceilings went for
four reasons:

- The saving was small. Fifty lines more of a plan cost a later agent one or two thousand tokens;
  what makes `lite` cheaper is the two levers above.
- A trim cost more than it saved. It was a pass of its own, and since the `artifact-reader` skill
  forbids compressing sentences, the only way to meet a ceiling was to cover less — and a plan is
  what the implementer reads next.
- A line count measures tables and code blocks as much as text, so it said little about how much an
  artifact asks a reader to take in.
- The signal that a task is not `lite` already exists. A plan that honestly does not fit is almost
  always one the ratchet above raises to `full`.

A step's `Task.md` had a ceiling for another reason, its shape: it holds the what-and-why layer, and
mechanics go to `### Questions for Research`. Length measured that badly too — a short step full of
mechanics passed, and a long list of requirements was sent back although a requirement is never
dropped. A step whose requirements do not fit is too large and is split. Its shape is held by its
three anchors, which `scripts/lint-step-anchors.sh` checks between an epic's Plan and Execute, and by
review.

The same holds for the artifacts whose length is a function of the work. `Walkthrough.md` carries
a section per commit at `deep` and a bullet at `brief`, and `ManualChecks.md` a case per check.
`ManualChecks.md` carries no numeric limit at all, in either style, `brief` or `full`: not for a
case, not for a section, not for the file. It is bounded by its format, the fields of a case and the
sections of the file, and by the fresh reader's `redundant`, as the `manual-checks` skill says, like
the Walkthrough's section per commit at `deep`, which carries no count either and is bounded by the
sub-headings it earns. Both are read like the rest of an artifact, by the stage that reviews it.

`[BUDGETS]` holds one key, `words-per-sentence`: how many words a sentence may run to in the lints of
prose. It is a readability threshold, not a size, and it holds at both values. It walks the chain
alone: this run's `--set budgets.words-per-sentence`, the task's `Task.md`, for a `.step/` the epic's
`Task.md`, the project config, then 30. `scripts/resolve-settings.sh` is its one reader, and the
orchestrator ships the result as the contract's `words_per_sentence`. An entry naming one of the old
ceilings is reported once per source as no longer read, with `warn_budget_retired`, and changes
nothing.

## What the axis does not govern

Role `security` is a subject-matter question, not a size one. Whether the lens runs is decided by
`[SECURITY]` and the triage the `security-lens` skill defines, the same way at `lite` as at `full`:
a task that touches the perimeter gets the lens at any size, and one that does not gets none.

Documentation `strictness` is not a size question either. `lite` writes shorter artifacts; it
does not lower what a component demands, and `scripts/docs-route.sh` never reads this block.
A run that documents less because it was cheaper is a run that is looser, which is the one thing
this axis promises not to be.

Per-phase verification is not a size question either. `phase_verification` weighs what a full
regression costs against what a wrong rung costs, and a `lite` task that changes what other modules
observe needs the same rung a `full` one does (`skills/phase-verification/SKILL.md`).
