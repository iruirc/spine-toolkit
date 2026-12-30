# Configuration

`SPINE.md` in the project root is the toolkit's own configuration — the *project config*; a project
set up before the toolkit ran in more than one runtime still carries it as `CLAUDE-spine-toolkit.md`,
which is read the same way until `/setup` renames it
([`../conventions/task-settings.md`](../conventions/task-settings.md) → Project config). `spine-toolkit:setup`
creates and updates it and `/lang` rewrites one field of it; your own project instructions stay in
`CLAUDE.md`, which the toolkit only ever touches to insert the import line. The template it is
rendered from is [`../templates/spine-md/en.md`](../templates/spine-md/en.md).

Every setting a run resolves is one `[FIELD] = [value]` line — the same grammar a task's `Task.md`
uses for its own fields, and a line commented out with `#` is documentation, never a value. This
page is one section per field, in the order the template writes them.

## The chain

A run resolves each field by walking one chain, first hit wins:

```
Task.md  →  the epic's Task.md for a .step/ folder  →  the project config  →  the default
```

A missing field is the default, not an error: nothing stops because a setting was left unwritten. An
unrecognized value is named on stderr and the chain continues past it, so a typo in a task lands on
the project's choice rather than on the built-in default. `[PROGRESS]` is the one field whose bad
value is skipped in silence — the opening block names what it resolved to, so the mismatch with
the file is visible already.

The brackets are part of the form, and the line starts at the first column. `[SCALE] = lite` or an indented
`[SCALE] = [lite]` sets nothing: it is named on stderr with its file and line number
(`is not in the form the resolver reads`), with the line to write instead, and the chain goes on. Commented-out lines and fenced code
blocks are left alone.

[`../conventions/task-settings.md`](../conventions/task-settings.md) is the normative statement of
the chain — including the one extra step `[WALKTHROUGH]` inserts into it — and
`scripts/resolve-settings.sh` is its only implementation. To see what a given task actually resolves
to, run `scripts/resolve-settings.sh show <task-dir> --all`.

## The two blocks

**`## Project settings`** is what a task cannot change. No `Task.md` is read for these seven fields:
the config's line, or the default, is the answer.

**`## Task defaults`** is what a task can change, by writing the same field into its own `Task.md`.
The config's line is the project's default for these fields, and the task's own line beats it.

Every other block of the file — `## Persona`, `## Rules`, `## Platform`, `## Agents`, `## Stack`,
`## Modules`, `## EstimationDeltas`, `## DeliveryMode`, `## AILeverage`, `## Paths`, `## Redact`,
`## EnvironmentWrites`, `## TestScopes`, `## Orchestration` — is read by a skill for its own purposes and holds no resolved field. One exception
feeds every task: the folders `## Paths` names under `External packages` and `Roots`,
with the project root, are the only places a stage agent may search for a file. A second one:
`Known failures` names the project's registry of failures outside a task (`conventions/known-failures.md`),
written from the project root as `External packages` is, a leading `/` included, or from the home
folder with `~`, and `<tasks_root>/KnownFailures.md` when left out; the resolver prints its absolute path
as `known_failures`.

`Work` names the Work root, the one folder of the project that holds the task root, `tasks/`, and the
directions, `directions/`. It is written from the project root with a leading `/`, as
`External packages` is, in one of two forms:

```
- Work: /Work
- Work: /Work -> ../x-tasks
```

The first is a folder of the project, or a link the line says nothing about. The second declares that
`Work` is a link to `../x-tasks`, a task repository of its own; the target is written as `ln -s` takes
it, from the physical folder that holds the link (the project root for `/Work`), as the kernel reads a
link, and may lie anywhere. The line
is refused when its path starts with `~`, is the project folder itself, or leaves the project: the
script that read it stops with exit 2 and a message that starts `## Paths: Work '<value>'`. `/setup`
writes the line, on the user's answer to where the tasks live, through `scripts/work-root.sh init`; it
asks only in a project with neither a `Work:` nor a `Tasks:` line and no `Tasks` in its root, and it
lays out a `Work` folder in the project's git, the same folder ignored by git, or the link to an
existing task repository, committed with the config or ignored; ignored means the anchored `/Work`
in the project's `.gitignore`, added unless `Work`, `/Work`, `Work/` or `/Work/` is already there. A
target that is the project folder or a folder holding it is refused, since the link would loop. A relative path to that repository is
taken from the project root, never from the current folder, and written as given; an absolute one is
written relative to the project root, both resolved through any link above them.

A declared link is checked before a task root or a directions folder that lies under `Work` is used,
and every outcome but a link that reaches its target is a stop, exit 2, with a message that starts
`## Paths: Work '<value>':`. The rows are checked in this order and the first that holds is the one
reported, so a folder that may hold tasks is never advised away, and no link is advised before its
target exists:

| On disk | The message |
|---|---|
| `Work` is a folder | it is not the declared link: move what it holds into the task repository, remove the folder, then `ln -s <target> <Work>` |
| no target, whatever link is at `Work` or none | the task repository `<target>` (`<absolute path>`) does not exist |
| no `Work`, the target exists | there is no link; create it: `ln -s <target> <Work>` |
| `Work` links elsewhere, the target exists | both targets; replace it: `rm <Work> && ln -s <target> <Work>` |

The targets are compared after links are followed, so a relative and an absolute spelling of one
folder agree. A line with no arrow is never checked. Nothing creates the link by itself:
`scripts/work-root.sh check <project-root>` prints the state (`none`, `ok`, `missing-link`,
`missing-target`, `not-a-link`, `wrong-target`), and `scripts/work-root.sh link <project-root>`
creates a missing link, which `/setup` runs after a yes; the task skills only print the message.

`Link` declares any other link of the project into a folder or a file of another repository, as
`Work -> ../x-tasks` declares the task repository. The line may repeat, one for each link:

```
- Link: /Docs -> ../MyApp-Docs
- Link: /DocsMap.md -> ../MyApp-Docs/DocsMap.md
```

The path is written from the project root with a leading `/`, as `Work` is, and names a folder or a
file; the target is written as `ln -s` takes it, from the physical folder that holds the link, or
absolute. The line only declares that the link is there and reaches that target; which documents lie
behind it stays with the registry (`DocsMap.md`). `Work` with an arrow is already a declared link and
stays as it is: nothing moves it to `Link:`. A config with a `Link:` line is refused, never skipped,
when the line has no arrow or nothing after it, its path starts with `~`, is the project folder or
leaves it, repeats the path of `Work` or of another `Link:`, or lies under or over another declared
path, `Work`'s included. The script that read it stops with exit 2 and a message that starts
`## Paths: Link '<value>'`; a clash names both lines.

A declared link is checked in the four cases of `Work`, in the same order, the first that holds
reported: a folder or a file where the link should be (`not-a-link`), no target
(`missing-target`), no link (`missing-link`), a link to another place (`wrong-target`). The message
starts `## Paths: Link '<value>':`, says `the target` where `Work` says `the task repository`, and
gives the same commands, their paths quoted for the shell; the targets are compared after links are
followed. `scripts/links.sh check <project-root>` prints a line `<path> ok` or `<path> <kind>` for each
`Link:` line (`Work` stays with `work-root.sh`), and `scripts/links.sh link <project-root> [<path>]`
creates a `missing-link` and refuses any other case with `refused: <reason>`, exit 1, changing nothing.
`scripts/links.sh scan <project-root>` lists the links the project has not declared that the registry
reads through, the `[DOCS_MAP]` path and the fixed head of each `places` entry, with `tracked` or
`untracked` for git; `scripts/links.sh declare <project-root> <path> ignore|commit` writes the line,
`ignore` also takes the link out of git's index and adds the anchored `/<path>` to `.gitignore` unless
it is already there. `/setup` runs all four in step 6b: it creates a missing link after a yes, and
for each link `scan` finds asks whether to declare it and stop tracking it in git (the first
answer), declare it and keep it in git, or leave it undeclared.

A declaration gives three things:

- **A stop, not a silence.** A documentation path that lies under a declared link the disk does not
  hold stops the script with the message above and its command: the registry itself when `[DOCS_MAP]` is
  under the link, and the fixed head of every `places` entry. `docs-route.sh registry`, `route`, `check`
  and `audit` exit 2; `state` prints `on`, so the run meets the error by name. `spine-permissions.sh` exits 2 for
  any declared `Link:` the disk does not hold, under a documentation path or not, because each one is
  a folder Spine writes. Without the declaration a place that does not exist contributes nothing, and a registry
  that does not exist is no registry.
- **One spelling for a place.** A place, a cover and a path of a change set that lie under the target
  of a declared link are read through the link, `../MyApp-Docs/notes/x.md` as `Docs/notes/x.md`, so a
  component lists the place once. A backticked path in a document under a link that is gone is one
  `broken-link` finding for that document and link, not a `broken-path` for each path
  ([`../conventions/docs-components.md`](../conventions/docs-components.md), "Paths in a document").
- **Write access.** The target of each declared link is one of the folders Spine writes, as `Work` is
  (`scripts/spine-permissions.sh`), and a documentation place under the link is writable by the
  place the link reaches, outside the project or not.

`Tasks` names the task root, the folder that holds the status folders (`TODO`, `ACTIVE`, `DONE` and the
rest) and `_calibration/`: `- Tasks: /Work/tasks`. Every skill and stage writes it as `<tasks_root>`
([`../conventions/task-settings.md`](../conventions/task-settings.md)); the resolver prints its absolute
path as `tasks_root`, and `scripts/resolve-settings.sh tasks-root` prints it alone. The root is the
first of:

1. the `Tasks:` line;
2. `<Work>/tasks`, from the `Work:` line;
3. `Tasks` in the project root, a folder or a link, when neither line is there: the old layout
   (Older layouts below);
4. `/Work/tasks`, the default of a new project.

`scripts/resolve-settings.sh tasks-layout` prints which of them chose it: `tasks-line`, `work`, `legacy`
or `default`. The resolver says nothing of the old layout; `/setup` and `/task-status` do. An empty line
is no line. The `Tasks:` value is written from the project root with a leading `/`, as
`External packages` is, and the name of its last folder is free; it overrides a `Work:` line, and the
link is then checked only when the root lies under `Work`. The root lies inside the project, through a
symlink if need be; the `Tasks:` line is refused, never replaced by the default, when the value starts
with `~`, leaves the project, is the project folder itself, or is the `Directions` folder or lies inside
it. A refusal stops the script that read the line with exit 2 and a message that starts
`## Paths: Tasks '<value>'`. `/setup` never writes a `Tasks:` line.

`Sibling checkouts` names the other clones of the same project, for documents shared between them: it may
repeat, and its value is a glob written from the project root with a leading `/`, as `External packages` is,
`- Sibling checkouts: /../*/MyApp`. Only the check of backticked paths reads it — a path a direction file or a
documentation component's `places` names is alive when it exists in the project or in any of these clones
([`../conventions/docs-components.md`](../conventions/docs-components.md), "Paths in a document").

`Not paths` names backticked names that are not paths though their first segment is a top-level folder —
an API route, a protocol method. It may repeat; its value is a pattern written as the name appears in a
document, without a leading `/`, and `*` stands for one whole segment: `- Not paths: api/*/*`. Only the
check of backticked paths reads it; which names it takes is in
[`../conventions/docs-components.md`](../conventions/docs-components.md), "Paths in a document".

`Directions` names the folder of the project's direction files (`conventions/directions.md`), written
from the project root with a leading `/`, as `External packages` is: `- Directions: /Work/directions`.
Without the line, directions are off: `task-new` does not ask for a direction and
`directions.sh dir`, `generate`, `check` and `tasks` do nothing and exit 0, `new` and `assign` refuse (exit 1) and `enable` turns directions on; a folder that does not exist counts as no line. A
`Work:` line does not turn them on: only this line does. The folder may be a symlink into another
repository. To turn directions on, answer the question of `/setup`, run `/direction-new <name>`, or run
`scripts/directions.sh enable <project-root> [<path>]`; each creates the folder and writes the line. The
default folder is `directions` beside the task root, in the folder that holds it, with no link:
`<Work>/directions` under a `Work:` line and in a new project (`/Work/directions`), and
`/Work/directions` for `- Tasks: /Work/tasks` too. Where the task root is `Tasks` in the project root (Older layouts below),
the default is `/Directions`. Under a `Work` declared as a link that is not in place, `enable` refuses
and creates nothing. A folder inside the task root is refused, and `directions.sh check` reports one
that is already there. The toolkit writes three keys of `## Paths` itself: this one, `Work:` through
`/setup`, and `Link:` through `scripts/links.sh declare`, which `/setup` runs.

For a task repository of its own the recommended layout is one entry: the line
`- Work: /Work -> ../x-tasks`, the link `Work -> ../x-tasks` with `/Work` in `.gitignore`, and `tasks/`
beside `directions/` in the task repository, with `- Directions: /Work/directions` once directions are
on. That is the layout `/setup` lays out for a task repository and `enable` writes by default. The line
travels with the config, so the link itself stays out of git: in a new clone `/setup` creates it, and a
missing one stops the toolkit with the `ln -s` command that puts it back. Committing the link is
allowed, and `/setup` offers it second, but it records the layout of one disk in the history: in
another person's clone or in CI the link may point nowhere.

Validation reads that registry and never writes it. Its status line takes four values: `PASSED`,
`PASSED_WITH_FLAKES`, `FAILED` and `FLAKY`. `PASSED_WITH_FLAKES` means the task's own checks passed
and the only failures were flaky tests outside the task, each green on a separate retry; the run
goes on as after `PASSED`, and its notes say `Validation passed with <n> flake(s) outside the task.`
An entry is added and removed only on the owner's word, in `manual`, after Validation. After
`PASSED_WITH_FLAKES` the orchestrator offers to add the flaky failures as `flaky` entries. After a
`FAILED` that only failures outside the task caused, it offers to add them as `permanent` and run
Validation again. When the test of a `permanent` entry passes, it offers to move the entry to
`## Removed`. Consent writes the row, logs the decision in the task's `Questions.md` and commits the
registry on its own. In `auto` the registry does not change.

An entry can also explain a failure inside the task, when its quoted message is in the failure's. A
`permanent` one then needs a green run of the failed classes where `Passes where` says. A `flaky` one
whose retry is green needs the owner's word: Validation ends `FAILED`, and in `manual` the first option
of the window after it accepts the failure in this task and repeats Validation. The same option can
offer to run a red module another way. The consent is not written into the registry, and an accepted
failure is asked about again once the code changes.

`Scene data` names the project's document of the generators and presets in the build that give a
manual-check scene its data, and of how the screen names them (`skills/manual-checks`). It is written
as `Known failures` is; left out, there is none, and `manual-checks` looks for them in the project's
`CLAUDE.md`. The resolver prints its absolute path, or `""` with no line, as `scene_data`.

A reconfiguring `/setup` treats every block after the two of fields three ways. `## Platform` and `## Orchestration` are
written anew from the template, and `## Stack` and `## Modules` by the platform, so a row typed into
`## Modules` by hand does not outlive a reconfigure. `## Persona` and `## Rules` come from the
template: when the project has edited them, `/setup` asks whether to keep the edit or take the new
template. The project's own blocks — `## Agents`, `## EstimationDeltas`, `## DeliveryMode`,
`## AILeverage`, `## Paths`, `## Redact`, `## EnvironmentWrites`, `## TestScopes`, and any block the project adds — are filled by hand and
survive `/setup` verbatim. Only the template's note in parentheses inside one of the five the template writes is renewed
from the new template; a block the project adds is kept whole.

### Older layouts

A project set up before the `Work` root keeps its tasks in `Tasks` in the project root, a folder or a
link, with no `Tasks:` or `Work:` line. It keeps working: the root is that `Tasks`, and the default
directions folder is `/Directions`. Beside a symlinked `Tasks` the default is the real `directions`
next to the target of `Tasks`, linked from the project as `Directions`, unless `Tasks` links to the
root of a git repository: then it is a plain `Directions` inside the project, with no link. The
directions default the same way under `- Tasks: /Tasks`. `/setup` and `/task-status` say that the project is on the old layout;
nothing moves it.

The two-link layout, `Tasks` and `Directions` each a link into a task repository, keeps working too.
So does one link to the root of the task repository itself (`Tasks -> ../x-tasks`), with the
directions, if any, in a plain `Directions` folder of the project, as above. What that layout cannot
do is carry `directions/` in the task repository beside the tasks: there they would stand among the
status folders, with `.git` and its files. Moving to `Work` is the way to keep both in one task
repository.

To move to the `Work` root from the project root, with the task repository `x-tasks` beside it holding
`tasks/` and `directions/`, and `Tasks` and `Directions` today links into it (`rm` on a link removes the
link, not what it points to):

```
rm Tasks Directions
ln -s ../x-tasks Work
```

then add `- Work: /Work -> ../x-tasks` to `## Paths`, remove a `Tasks:` line if there is one, and
replace the `Directions:` line already there (the first match wins, so a second one would leave the old
line in force) with the new one:

```
- Work: /Work -> ../x-tasks
- Directions: /Work/directions
```

and check that a task is found through the new link: `scripts/task-dir.sh <id>` prints
`<project root>/Work/tasks/<STATUS>/<id>-…`. A `mv` is needed only when the folders of the task
repository are not named `tasks` and `directions`. A plain `Tasks` folder in the project moves to
`Work/tasks` with `mkdir Work && git mv Tasks Work/tasks`, and `## Paths` gets `- Work: /Work`.

In the code repository the old links no longer belong there. Where `.gitignore` lists `Tasks` or
`Directions` (with or without a leading or a trailing `/`), replace those entries with one `/Work`;
if the old links are tracked instead, `git rm Tasks Directions` and add `/Work` to `.gitignore`.

## Project settings

### [LANG]

**Values:** `en` `ru` · **Default:** `en` · **Task override:** no · **Defined by:**
[`../conventions/i18n.md`](../conventions/i18n.md)

The language the toolkit writes prose in — every sentence an agent composes, in an artifact or in a
message. Structure stays English at either value: headings, field names and status words are what
skills parse, and they must survive a mid-project switch. The field is found by its name anywhere in
the file, and `/lang en|ru` is what rewrites it.

### [PROGRESS]

**Values:** `quiet` `normal` `live` · **Default:** `normal` · **Task override:** no ·
**Defined by:** the `orchestrator` skill

How much the orchestrator narrates a profile run: `quiet` — the final report only; `normal` — the
stages and their agents once, then a report after every stage; `live` — everything from `normal`
plus each stage's token cost, a totals line when the run finishes, and the command for a live agent
panel you can run in a second terminal pane.

### [SETTINGS_REPORT]

**Values:** `diff` `full` `off` · **Default:** `diff` · **Task override:** no · **Defined by:** the
`orchestrator` skill

How much of what the run resolved the opening block's settings show: `diff` — the fields this task
or this project chose a value for that is not the built-in default (a line that writes the default
down again is not a choice this run has to report), `full` — every field, `off` — none. The full list is
one `scripts/resolve-settings.sh show <task dir> --all` away at any time.

This field governs reporting only — the between-stage confirmations of `manual` mode are unaffected
by it.

### [DOCS_MAP]

**Values:** a path, relative to the project root · **Default:** `DocsMap.md` · **Task override:** no
· **Defined by:** the `docs-route` skill and
[`../conventions/docs-components.md`](../conventions/docs-components.md)

Where the registry of this project's documentation components lives. The file is optional: without
it the mechanism is off and the run says nothing about documentation. What goes inside the registry
is fixed by the skill and the convention, not by this field — the same division `[MANUAL_CHECKS]`
has with `ManualChecks.md`.

### [DOCS_STRICTNESS]

**Values:** `blocking` `advisory` `off` · **Default:** `advisory` · **Task override:** no ·
**Defined by:** the `docs-route` skill

The default for a component that declares none: `blocking` — a phase does not close while the
question a touched component raises is unanswered; `advisory` — the run names it and moves on;
`off` — the component is routed and reported but never asked about.

### [DOCS_FRESHNESS]

**Values:** `on` `off` · **Default:** `on` · **Task override:** no · **Defined by:** the `docs-route`
skill

Whether a component's files carry the Status / Synced / Owner / Source of truth header.

### [DEVICE_SOURCE]

**Values:** a command, `—` · **Default:** `—` · **Task override:** no · **Defined by:**
[`../conventions/stage-dispatch.md`](../conventions/stage-dispatch.md) → Device

The command that prints the device when `[DEVICE]` resolves to `auto`. It runs from the project
root, once at the start of every stage that builds or tests, and its first non-empty line is the
device. This is how one clone of a repository runs on its own device without a commit: the line
here is the same in every clone, and the command reads whatever the project keeps locally. A
command that fails or prints nothing leaves the choice to the platform, and the stage says so. `-`
reads as `—`.

## Task defaults

A task overrides any field below by writing the same field into its own `Task.md`.

### [WORKFLOW_MODE]

**Values:** `manual` `auto` · **Default:** `manual` · **Task override:** `[WORKFLOW_MODE] = [manual|auto]`
· **Defined by:** the `orchestrator` skill

Whether the run stops between stages. `manual` dispatches one stage at a time and gates on the
user's confirmation before the next; `auto` passes the whole stage range in a single call and takes
each suggestion without asking. Per-phase commits inside an implementing stage are autonomous at
either value — the mode governs the stage boundary, not the commit.

**Open questions in `auto`.** While it works, a FEATURE, BUG, REFACTOR, TEST or EPIC task may raise questions
about what you want. In `manual` you answer them between the stages. In `auto` they are settled like this:

- **A question with a recommendation** — one of its options is marked `(recommended)`. An agent, usually
  the one that writes the plan, takes that option, or another one when it has a reason, and the run goes on. The
  question gets the mark `[ASSUMED]` in the task's documents. The decision goes to the task's `Questions.md`,
  signed as the agent's and not as yours. When the agent takes another option, the reason stands beside it.
- **A question without a recommendation**, or one you put off earlier. No agent decides it. When a part of
  the work cannot start without the answer, the run stops once the plan is ready, before any code is written, and
  asks you, then goes on. When nothing in the plan needs the answer, the run does not stop and the question stays
  open.

The final report lists the decisions taken without you and the questions left without an answer, the ones you
put off included. `Done.md` keeps the decisions under `## Decided without the owner` and the open questions
under `## What is left and risks`. If you go on in `manual`, every stop shows the decisions again before it asks
you anything.

To change a decision, say so in your own words, at any stop or when you start the task again: "Q3: keep both
formats". Your answer is recorded over the agent's, and the plan is revised for it. Code that is already written
stays, and the change is made on top of it.

### [SCALE]

**Values:** `lite` `full` · **Default:** `full` · **Task override:** `[SCALE] = [lite|full]` ·
**Defined by:** [`../conventions/task-scale.md`](../conventions/task-scale.md)

How deep a task's pipeline goes. `lite` — investigation folds into the artifact that consumes it,
sections nothing downstream reads are dropped, and no estimation section is produced;
`full` — every stage gets its own agent and its own artifact. The floor is identical at both values:
one commit per green phase, a reproduction before a bug fix, a Validation stage with its own agent,
and a Review stage with an independent one. `lite` is cheaper, not looser.

A `lite` run can be raised to `full` once — by the stage that first measures the perimeter, or by
the planner — and is never lowered; the raise is written back into the task's `Task.md`.
`[SCALE] = [full]` in a `Task.md` also switches the raise off, the author having already decided.

A `QUICK` task is always `lite`: the value comes from its type, and a `[SCALE]` in its `Task.md` is
reported and ignored.

A project without this field runs `full`, which is what every project did before the setting
existed. The template ships `[SCALE] = [lite]`, so a project newly set up from it runs `lite` — the
one field whose shipped line and absent-field default differ, and they differ on purpose: `lite` is
what a new project is given, while a config that never named the setting was already running `full`.

### [DRIVE_APP]

**Values:** `auto` `off` · **Default:** `auto` · **Task override:** `[DRIVE_APP] = [auto|off]` ·
**Defined by:** the platform's validator and
[`../conventions/driver-contract.md`](../conventions/driver-contract.md)

Whether the Validation stage may drive the running app through this platform's own tooling: `auto` —
the profile decides (FEATURE: when the feature has a UI layer; BUG: always, to replay the
reproduction; REFACTOR: when UI code was touched; TEST: only for UI tests); `off` — agents do not
drive the app, and the checks that need it go to a person in `ManualChecks.md`. One run turns the
driver on in its own words ("drive it this time" → `drive_app=auto`), which outranks the task and
the project config (`../conventions/task-settings.md`). A platform whose validator has no such
tooling at all declares the deviation itself; this field is for the project's own choice.

`off` does not delete the check: the validator writes the cases a human has to run into a separate
`ManualChecks.md` in the task folder. For BUG
the deferred check is the reproduction replay itself.

### [QUESTIONS_DIALOG]

**Values:** `buttons` `discuss` `explain` · **Default:** `buttons` · **Task override:**
`[QUESTIONS_DIALOG] = [buttons|discuss|explain]` · **Defined by:**
[`../skills/orchestrator/SKILL.md`](../skills/orchestrator/SKILL.md) → Gating,
**The discussion** and **Explain**

How the orchestrator asks the owner to decide item by item, at the stops that list items:

- open questions after a research-style stage;
- open questions after Plan, in `manual`;
- the questions a phase waits for, before a code stage;
- the conditions of a blocked estimation gate, after Plan;
- the fix choice after Review;
- the findings of a Review that is not approved, when the owner resolves them one by one.

At `lite` the first is left only for BUG, after Reproduce, and the estimation gate runs only when
`[ESTIMATION]` turns it on.

`buttons` — a window per item, its options as buttons (at the fix choice, one
window of checkboxes). `discuss` — a message per item in chat: what it is about in plain words and
where it comes from, the options with their pros and cons, the recommendation and why; the owner
answers in their own words, the discussion takes as many turns as it needs, and the next item comes
only once this one is decided. `explain` — the message `discuss` gives each item, followed in the
same turn by the window `buttons` gives it; a question or an objection in "Other" is answered, and
the window is shown again. Under both, a message is short, puts the meaning before names from the
code, and states only what was checked against the code; when the check disproves the recommendation
of the artifact, the message says so, and the window marks the corrected one. The window that opens
a stop stays under all three values.

### [MANUAL_CHECKS]

**Values:** `auto` `always` · **Default:** `auto` · **Task override:**
`[MANUAL_CHECKS] = [auto|always]` · **Defined by:** the `manual-checks` skill

When the validator writes `ManualChecks.md`, the hand-run script for a human: `auto` — only when a
check it did not run itself needs a person: a device action, a visual judgment or an external
service; with no such case there is no file; `always` — every time, so a UI-bearing task ships a manual pass
even when the validator drove the app and covered the happy path. What goes inside that file is
fixed by the `manual-checks` skill, not by this field.

### [MANUAL_CHECKS_CHECK]

**Values:** `on` `off` · **Default:** `on` · **Task override:** `[MANUAL_CHECKS_CHECK] = [on|off]` ·
**Defined by:** the `manual-checks` skill, `## Check`

Whether `ManualChecks.md` is walked, before it is handed over, by a fresh validator that reads
only that file, and revised once from what it could not execute. It runs after a Validation that
passed and wrote or changed one holding a case; there is no `auto`. It costs one `light` dispatch,
and one more validator dispatch when it finds something.

### [MANUAL_CHECKS_STYLE]

**Values:** `brief` `full` · **Default:** `brief` · **Task override:** `[MANUAL_CHECKS_STYLE] = [brief|full]` ·
**Defined by:** the `manual-checks` skill

Who walks `ManualChecks.md`: `brief` — the developer who made the change or another developer. The
file is written for someone who knows the app but not the task, so it explains what the task changed
and what is new on the screen, and not the app itself. `full` — a separate tester, who knows the
product but not the code; the file explains the product too and carries a run record.
The field reaches the validator as `manual_checks_style` in the run's contract, and the skill says how
the file reads in each style. `/setup` asks the question when it writes a config.

### [MANUAL_CHECKS_PASS]

**Values:** `per-step` `end` · **Default:** `per-step` · **Task override:** `[MANUAL_CHECKS_PASS] = [per-step|end]` ·
**Defined by:** the `manual-checks` skill

When a person walks the `ManualChecks.md` of an epic: `per-step` — after each step, as every step
is handed over; `end` — once, at the end of the epic, in a single pass over the cases its steps
marked for it. With `end` the steps of the epic mark their cases for that pass and the epic runs an
`Acceptance` stage. The field reaches the run as `manual_checks_pass` in the contract and a step
inherits the epic's value unless its own `Task.md` names it. `/setup` does not
ask the question; the template ships `per-step`.

### [EVIDENCE_CLEANUP]

**Values:** `done` `keep` · **Default:** `done` · **Task override:** `[EVIDENCE_CLEANUP] = [done|keep]` ·
**Defined by:** [`../skills/orchestrator/SKILL.md`](../skills/orchestrator/SKILL.md) → **The task's evidence drafts.**

What happens to the drafts of evidence a task leaves in its folder once the task is finished. The evidence
folders are `reproduce-evidence`, `diagnose-evidence`, `research-evidence`, `analyze-evidence`,
`plan-evidence`, `review-evidence`, `acceptance-evidence`, `done-evidence`, `phase-evidence` and
`validation-evidence`. A draft is a file there that git ignores and that is one of these:

- any file in `raw/`: the raw logs and the screenshots nobody kept;
- outside `raw/`, a log that is not a scrubbed excerpt;
- outside `raw/`, a screenshot its folder's `kept.txt` does not list.

`done` — the orchestrator runs `scripts/evidence.sh clean` on the task folder after the commit of the task's
documents, once the task's last stage is done: it deletes the drafts for good, and then the folders that are
left empty. `keep` — nothing is deleted.

Every other file in the evidence folders stays on this machine, whatever line of a `.gitignore` hides it: a
general one such as `*.log`, or one that ignores the evidence folder whole. The committed documents may cite
such a file (an excerpt, a kept screenshot, its `kept.txt`, a document, a script), and git holds no copy of
it. The one exception is an ignored `.gitignore`: it goes last, once nothing is left beside or below it. A log
that cannot be read stays too, and so do the screenshots of a `kept.txt` that cannot be read. `clean`
also keeps a file that the size limit holds back from git ([`[TASK_SIZE]`](#task_size)). It keeps what git
tracks, a file git neither tracks nor ignores (for instance one the owner left out of the commit), a
repository inside an evidence folder, and everything outside the evidence folders: `Attachments/`,
`experiment/`, `_archive/`. Nothing is deleted when the task folder is outside git or ignored whole, when the
commit failed, or when the task's settings cannot be read.

An epic's step run on its own is cleaned after its own Done, and the epic after its own, its steps included,
except a step whose own `Task.md` says `[EVIDENCE_CLEANUP] = [keep]`: it is left whole, its steps with it,
while a `keep` a step only inherits from its epic or the project does not spare it. The final report says how
many files went and how much space they held.

A screenshot cited from `raw/` lives only until Done; a project that needs those files after Done sets
`keep`.

A file the project's `.gitignore` names, an attachment in `Attachments/` included, does not reach the commit
of the task's documents, although a document may link to it. `done` leaves every file but the drafts and every
attachment on this machine, but the link leads nowhere in another clone.

### [EVIDENCE_COMMIT]

**Values:** `all` `text` `none` · **Default:** `all` · **Task override:** `[EVIDENCE_COMMIT] = [all|text|none]` ·
**Defined by:** [`../skills/orchestrator/SKILL.md`](../skills/orchestrator/SKILL.md) → **The task's documents.**

Which files of a task's evidence folders go into the commit of the task's documents. An evidence folder is a
`<stage>-evidence/` folder of the task, such as `validation-evidence/`; `[EVIDENCE_CLEANUP]` above lists all
of them. It holds what a stage saved to back its claims: excerpts of logs (an *excerpt* is the part of a log
that `scripts/evidence.sh keep` copies out and scrubs of secrets), screenshots that were viewed and kept, and
other documents.

- `all` — everything in these folders that git does not ignore, save a file that must not be committed (below).
- `text` — the same without the kept screenshots, which stay on the machine of the run.
- `none` — nothing from these folders.

Before it commits, the orchestrator runs `scripts/evidence.sh hide`: it writes the names of the files to leave
out into a marked block of each evidence folder's `.gitignore`, and keeps your own lines there. The block is
written anew at every such commit, so a changed value takes effect at the task's next commit. A file that is
already in git stays there: the value removes nothing from the repository, and a later change to such a file
is still committed, unless `scripts/evidence.sh check` finds that the new version must not be: it holds a secret,
the log was not scrubbed, or the screenshot was not approved. Then git keeps the older version: `manual` asks
first, `auto` leaves the new one out and the final report names it. Outside git, or when git ignores the task
folder whole, nothing is hidden.

A step of an epic (a `<name>.step/` folder inside the epic's folder) may set its own value in its own
`Task.md`; otherwise it takes the epic's. A value you give for one run applies to the task and to all its steps.

What the two evidence settings do in each folder of a task:

| Folder in the task folder | What `[EVIDENCE_COMMIT]` does | What `[EVIDENCE_CLEANUP] = [done]` does |
|---|---|---|
| an evidence folder, outside `raw/` | decides what is committed, as above | deletes the drafts that git ignores |
| `raw/` inside an evidence folder | nothing: the `.gitignore` the toolkit puts in it keeps git from seeing it at any value | deletes every file git ignores |
| `Attachments/`, your own files | nothing: committed unless a file holds a secret | nothing |
| `_archive/`, earlier copies of documents | nothing: committed | nothing |
| `experiment/`, the experiment of a research task | nothing: committed, save the helper files of a long run (`.pid`, `.exit` and the like) | nothing |
| a step, `<name>.step/` | the same rules inside it, by the step's value | the same, unless the step's own `Task.md` says `keep` |
| any other folder | nothing: only documents (`.md`) may be committed | nothing |

The table leaves out the lines of your project's own `.gitignore`: a file they hide is not committed, whatever
the value. It leaves out the size limit too: in any of these folders a big file that takes the task over its
[`[TASK_SIZE]`](#task_size) limit may stay out of git.

**A file that must not be committed.** `scripts/evidence.sh check` names such a file in an evidence folder: a
log that was not scrubbed or still holds a secret, a screenshot nobody kept, a script, and any other file that
is not a document, an excerpt, a kept screenshot or the `kept.txt` that lists those screenshots. It names a text
attachment with a secret too. No value hides such a file. What happens to it, and to any other file a task
folder may not hold, such as a log beside `Task.md`, depends on `[WORKFLOW_MODE]`, which says whether you take
part in the run. In `manual` the orchestrator asks you: leave it out of the commit (recommended), delete it, or
commit it all the same. A file that git already holds is never deleted. In `auto` nothing is asked: the file is left out of the commit, stays on disk, and the
final report names it. Among such files, only one makes `auto` commit nothing at all, and `manual` too when you chose to leave the files out: a file whose name holds a
control character, such as a line break, or bytes that are not UTF-8. The report then asks you to rename it.

**What you see afterwards.** A hidden file is on the machine of the run only, so a document's link to it leads
nowhere in another clone. It also goes with the working copy: `git worktree remove` and `git clean -fdX` delete
it without a warning, so copy what you need out of the working copy first.

Once the documents are committed, the final report says what stayed on disk. The evidence files that this
setting or a line of a `.gitignore` kept there it only counts. Every other file it names one by one with the
reason; when one ignore line hides more than five of them, it gives that line and their number instead. The
cleanup at `[EVIDENCE_CLEANUP] = [done]` never deletes a file this setting hid.

**Moving to this setting.** A project may already ignore an evidence folder with a line such as
`validation-evidence/` in a `.gitignore`. Git ignores that folder before the setting is asked, so at `all` and
at `text` the excerpts would stay out of git. To move, remove the line and set the value you want.

### [TASK_SIZE]

**Values:** `git` and `disk`, each a whole number of MB, `0` for off · **Default:** `git: 10, disk: 200` ·
**Task override:** `[TASK_SIZE] = [<key>: <MB>, …]` ·
**Defined by:** [`../skills/orchestrator/SKILL.md`](../skills/orchestrator/SKILL.md) → **The task's documents.**
and **The task's size.**

How much a task folder may take in git (`git`) and on disk (`disk`). 1 MB is 1 000 000 bytes. A `Task.md`
overrides the value key by key: `[TASK_SIZE] = [git: 50]` leaves `disk` as it was. `0` turns a key off. An
epic's keys reach its steps, and a step's own `Task.md` may override them. Each step folder is measured on its
own files, and the epic's folder without them.

**What `git` counts.** Every version of the folder's files that the repository's history holds, plus what the
next commit of the task's documents would add, both compressed as git stores them. A new or changed file
under Git LFS (Large File Storage, which keeps file contents outside the repository) weighs nothing where LFS
is set up; a version that was committed whole, before LFS took the file, still counts in full. The history is
looked up by the folder's name, so a renamed task is counted under its new name only.

**What `disk` counts.** Every file in the folder, committed or not: `raw/`, `_archive/` and whatever git ignores
are included. A nested repository is not counted, and a link counts as itself, not as what it points at.

**Before that commit**, when a folder is over its `git` limit, the biggest new or changed files are picked
until the rest fits. Documents (`.md`) and files under 100 KB compressed are never picked, nor are `.gitignore`
and `kept.txt`, the list of kept screenshots, so a folder can stay over the limit. At
[`[WORKFLOW_MODE]`](#workflow_mode) `manual` you are asked what to do with the picked files: keep them on this
disk only (recommended), delete those not in git yet, or commit them as they are. You can also answer in your
own words. At `auto` nothing is asked and every picked file is kept on disk.

**A kept file.** A file git does not hold yet is written into a marked block (`# spine task_size`) of the
`.gitignore` of its task or step folder, so it is not picked again, and the evidence cleanup does not delete it.
Such a file exists on this machine alone: a link to it leads nowhere in another clone, and `git worktree remove`
and `git clean -fdX` delete it without a warning.

A file git already holds stays there in its older version, and another clone sees that one. The new version is
left out of this commit only, and nothing is written into the `.gitignore`. The next commit of the task's
documents weighs it again, and while the folder is over the limit it is picked again: `manual` asks again, and
`auto` leaves it out again.

To commit a file from the block later, first raise the limit, then delete the file's line from the block: the
next commit of the task's documents takes the file if it now fits. With the line alone deleted the file is
picked again. The limit to raise is the one in the task's `Task.md`; for a file of a step whose own `Task.md`
sets `git`, it is the step's.

**The final report** says how much the task takes on disk and in git. Its git figure is the history alone: a
file not committed yet, a kept one too, is not in it. It warns about each folder whose history is over the
`git` limit or whose files are over the `disk` limit. For a folder over its `disk` limit it names the biggest
files and folders, and the files that can be deleted: git does not hold them, and no document of this task
names them. A file in the block above is not among these. Only the documents in the task's folder are
checked, for a step those of its epic too; before you delete a file, make sure that no other document needs
it. The report deletes nothing itself. Deleting files frees the disk but does not shrink the repository: what
was once committed stays in its history.

**What is already committed.** The limit stops the growth and does not shrink a history. To shrink it, type
`/spine-toolkit:task-history-clean`: nothing else starts it. It takes out of the history the big files, 100 KB or
more as git stores them, of the tasks in `DONE/`, and the big old versions of files that no branch holds any more.
Documents (`.md`) stay. The files of the tasks stay on this disk, hidden from git by the same block; an old
version is left in the backup alone. You choose whether files that a document names go too, and may keep any file
or task in git.

It needs two things: the tasks in a git repository of their own, apart from the project's, and the program
`git-filter-repo`. It first makes a backup and a cleaned copy beside the repository and checks the copy, which takes
free disk space of three times the `.git` folder. Then it shows the result and asks before it replaces anything. A run
in progress or a change not committed stops it.

The commits that held such files, and all the later ones, get new ids; the ids in the documents are corrected. The
command never pushes: it prints the commands that overwrite the history on the server, and you run them. Other
copies of the repository have to be cloned anew. Until you push, the backup can be put back, and the command
says how.

### [REPORT]

**Values:** `auto` `on` `off` · **Default:** `auto` — stays `auto` for `TEST`, `FEATURE`, `RESEARCH` and `EPIC`, `off` for `QUICK`, `BUG` and `REFACTOR`, always `off` for `REVIEW` ·
**Task override:** `[REPORT] = [auto|on|off]` · **Defined by:** the `task-report` skill

Whether the task leaves one topic document, the report, in a documentation component's places, with
the numbers in it and links to it from `Done.md`, `Research.md` and `Plan.md`. `auto` lets the Plan
stage decide whether the results spread over enough artifacts to need one; `on` asks for it; `off`
writes none. A `REVIEW` task has no Plan, so an `on` there is ignored.

### [DRIVER]

**Values:** a driver-plugin name, `auto`, `—` · **Default:** `auto` · **Task override:**
`[DRIVER] = [<driver-plugin>|auto|—]` · **Defined by:**
[`../conventions/driver-contract.md`](../conventions/driver-contract.md)

Which driver plugin drives the running app: `auto` — the driver this platform recommends, which is
what keeps a project that never touched this field behaving as it always did; a plugin name — that
one instead of the recommendation; `—` — none at all. `—` is a deliberate choice, not a failure: the
checks that needed driving are handed to a human exactly as `[DRIVE_APP] = [off]` hands them over,
and the verdict is not lowered. What a driver can and cannot do is its own declaration, and what it
cannot do becomes a manual check automatically.

This field is the orchestrator's pre-flight concern alone: it never rides the Outbound Contract, so
no workflow script gates on it.

### [DEVICE]

**Values:** `auto`, or a device in the platform's own terms · **Default:** `auto` · **Task
override:** `[DEVICE] = [<device>]` · **Defined by:**
[`../conventions/stage-dispatch.md`](../conventions/stage-dispatch.md) → Device

The device every build, test and drive of a stage runs on, packages included. The value goes to the
platform's agents as written: what it means — a name, an identifier, a destination — is the
platform's to say. `auto`, in any case, hands the choice to `[DEVICE_SOURCE]`, and without one to
the platform, which is what a project that never touched this field keeps doing. A run sets it like
any other field a task can: "validate it on <device>" is `--set device=<device>`. A value cannot hold
a `]`, which closes the field, and the brief quotes it in `«»`, so a `»` inside reads as its end.

### [PHASE_VERIFICATION]

**Values:** `proportional` `full` · **Default:** `proportional` · **Task override:**
`[PHASE_VERIFICATION] = [proportional|full]` · **Defined by:** the `phase-verification` skill

How much each phase checks before it commits: `proportional` — only what the phase can break, at the
rung its `**Verification:**` line in `Plan.md` names, with the regression left to Validation (its set is defined under `## Validation's regression` in the skill);
`full` — the full regression in every phase, for a project whose whole suite is cheap enough that
repeating it costs nothing. There is no `off`. The rungs and how a planner picks one are fixed by
the `phase-verification` skill, not by this field.

### [FIX_ROUNDS]

**Values:** a whole number ≥ 0 · **Default:** `2` · **Task override:** `[FIX_ROUNDS] = [<n>]` ·
**Defined by:** the orchestrator's Gating

How many rounds of `fix-review` a run in `auto` starts by itself after Review returns
`CHANGES_REQUESTED`: each round fixes the findings as one plan phase, validates, reviews the new
commits and closes. When the rounds are spent, the orchestrator stops and asks. A finding the Done stage closes never takes a round and never spends one. The count starts
over after every Done, so a later `catch-up` gets rounds of its own. `0` turns the automatic loop off. `manual` always asks, whatever the value.

### [WALKTHROUGH]

**Values:** `brief` `deep` `off` · **Default:** `deep`, and `off` when `scale` resolves to `lite` ·
**Task override:** `[WALKTHROUGH] = [brief|deep|off]` · **Defined by:** the `task-walkthrough` skill

Whether a task writes `Walkthrough.md`, and at what depth. The artifact is the human-facing account
of what actually landed, written for an engineer who did not write the code and was not on the task.
Written once at Done by default; `[WALKTHROUGH_WHEN]` below says when else. `deep` and `brief` both
carry diagrams where they help and follow-ups; the difference is below.

`deep` — what changed, each change before and after on one concrete case; then a glossary of the
terms it uses, the commit order and why, and a section per commit: what appeared, the failure it is
written against, how that is closed, which alternative was rejected. This is the value that makes the
file worth opening a year later, and it is the default.

`brief` — what changed, one line per change; then a summary, divergences and a one-bullet-per-commit
log, for a reader who already knows the area.

`off` — never written.

`on` is the pre-depth value and is read as `deep` — more than it used to write; a project that wants
the old shape says `brief`.

Not applicable to RESEARCH and REVIEW, whose deliverable is the artifact itself. A `lite` task writes
nothing unless it says otherwise: the project's own line is read *after* the `lite` gate and cannot
out-rank it, while the task's own `[WALKTHROUGH]` is read before it and wins outright.

### [WALKTHROUGH_WHEN]

**Values:** `stage` `done` · **Default:** `done` · **Task override:** `[WALKTHROUGH_WHEN] = [stage|done]` ·
**Defined by:** the `task-walkthrough` skill, `## The switch`

Which stage writes `Walkthrough.md`. `done` writes it once, after Done's own commits, over the task's
whole range: one writer dispatch, and one check where `[WALKTHROUGH_CHECK]` asks for it. `stage`
writes it at the end of the implementing stage too, so it is readable before Validation and Review,
and Done refreshes it if later commits moved past it; a run that stops at a failed Validation then
still leaves an account of the work. Under `done` a stage boundary before Done checks only that the
commits the file names are still in the history, not that it reaches the newest one.

No effect where `[WALKTHROUGH]` resolves to `off`, and none on an EPIC, whose file Done alone writes;
each step of an epic reads its own. Not applicable to RESEARCH and REVIEW.

### [WALKTHROUGH_CHECK]

**Values:** `auto` `on` `once` `gist` `off` · **Default:** `auto` — `once` at `deep`, `off` at `brief` ·
**Task override:** `[WALKTHROUGH_CHECK] = [auto|on|once|gist|off]` · **Defined by:** the `task-walkthrough`
skill, `## Check`

Whether `Walkthrough.md` is read back by a reader with none of the writer's context, and revised
from what that reader could not follow. The reader is a fresh agent of the writer's role that
opens the file and nothing else. It retells every item of `## What changed` and names each place it
had to guess; an empty list ends the check, otherwise the writer fixes the places named. At `once`
that is one read and one revision, however many places the read named. At `on` there are at most two
rounds: when the first read named more than three places, a second fresh reader reads the revised
file and the writer revises once more, never a third time. At `gist` the reader reads only the top of
the file, down to the first `##` heading after `## Summary`, and returns the gist in two sentences and
the places it had to guess, each with its kind; the writer revises only `## What changed` and
`## Summary`, once. The run notes how many places each round found.

`auto` follows the depth `[WALKTHROUGH]` resolves to: `once` at `deep`, `off` at `brief`. `on`,
`once` and `gist` check a `brief` file too; `off` never checks. Where `[WALKTHROUGH]` resolves to `off` — a `lite` task
included — nothing is checked, whatever this field says. The check costs one `light` dispatch per
write that changed the file, and one more writer dispatch when it finds something; at `on`, a second
round adds one of each.

### [PLAN_CHECK]

**Values:** `auto` `on` `off` · **Default:** `auto` — `on` at `full`, `off` at `lite` ·
**Task override:** `[PLAN_CHECK] = [auto|on|off]` · **Defined by:** the `artifact-reader` skill,
`## Check`

Whether `Plan.md` is read by a reader who did not follow the task, and revised from what that reader
could not follow. The reader is a fresh agent of the writer's role that opens the artifact and
nothing else, retells it and names each place it had to guess; the writer revises once, never a
second round.

One file is read: `Plan.md` after Plan. `QUICK` and `RESEARCH` read no `Plan.md`, and an `EPIC` reads its
`Plan.md` only on the decomposition branch. The file gets one read and at most one revision,
no second round however many places the read named; a reader that returns nothing, and an entry it
gives without a quote, are noted and stop nothing.

`auto` follows the scale: `on` at `full`, `off` at `lite`, a `QUICK` task being `lite`. An explicit
`on` or `off` stands at either scale. The check costs one `light` dispatch, and one more writer
dispatch when it finds something.

### [DONE_CHECK]

**Values:** `auto` `on` `off` · **Default:** `auto` — `on` at `full`, `off` at `lite` ·
**Task override:** `[DONE_CHECK] = [auto|on|off]` · **Defined by:** the `artifact-reader` skill,
`## Check`

The same check for `Done.md`, chosen apart from the plan's: it reads `Done.md` after Done, in every
profile but `REVIEW`, and an `EPIC` reads it on either branch.
The file gets one read and at most one revision, no second round; `auto` follows the scale as
`[PLAN_CHECK]` does. A project that wants its plans read back but not its reports writes
`[DONE_CHECK] = [off]` beside `[PLAN_CHECK] = [auto]`.

### [ESTIMATION]

**Values:** `auto` `on` `off` · **Default:** `auto` — `on` at `full`, `off` at `lite` ·
**Task override:** `[ESTIMATION] = [auto|on|off]` · **Defined by:**
[`../conventions/task-settings.md`](../conventions/task-settings.md), the `run-forecast` skill and
[`../conventions/estimation-gate.md`](../conventions/estimation-gate.md)

Whether the task carries an estimate. `auto` follows the scale as `[PLAN_CHECK]` does: `on` at `full`, `off` at
`lite`. An explicit `on` stands at `lite`, so a light task can carry a forecast; an explicit `off` stands at
`full`. What the estimate is counted in is `[ESTIMATION_UNIT]`.

With `off` the plan carries no `## Estimation`, there is no readiness gate before Execute, and `Done.md` has no
estimate retrospective. With `on`, the readiness gate of
[`../conventions/estimation-gate.md`](../conventions/estimation-gate.md) stands at every unit. A `lite` task whose
plan raises the scale estimates when the value followed the scale, and does not when it was written as `off`. A step
keeps its own value over its epic's. At `manual`, a FEATURE's Plan prints the forecast (best, worst, gates, confidence)
before the prompt for the next stage; an epic's roll-up is informational and is not printed.

### [ESTIMATION_UNIT]

**Values:** `agent-run` `days` `both` · **Default:** `agent-run` ·
**Task override:** `[ESTIMATION_UNIT] = [agent-run|days|both]` · **Defined by:**
[`../conventions/task-settings.md`](../conventions/task-settings.md), the `run-forecast` skill and
[`../conventions/estimation-gate.md`](../conventions/estimation-gate.md)

The unit of the estimate. A project without this line gets `agent-run`; nothing is migrated.

- `agent-run`: how long the agents' run from Execute to Review takes, as a best and a worst scenario, and how many
  gates it stops at. The `run-forecast` skill writes it as `### Run forecast` under `## Estimation` in `Plan.md`, and
  at Done the retrospective sets the measured run against it and logs a row in
  `<tasks_root>/_calibration/agent-run-log.md`.
- `days`: the estimate in engineering days, by the `feature-estimation` skill, as before.
- `both`: both, in the one `## Estimation` section and the one retrospective.

The `## DeliveryMode` and `## AILeverage` sections of the config only refine the estimate in days: they are read
when the unit is `days` or `both`, and at `agent-run` their values change nothing. `## EstimationDeltas` is the
days estimate's too. The coefficients of the agents' run are `## AgentRunCoefficients`, below.

### [SECURITY]

**Values:** `auto` `on` `off` · **Default:** `auto` · **Task override:** `[SECURITY] = [auto|on|off]` ·
**Defined by:** the `security-lens` skill

Whether a FEATURE, BUG or REFACTOR task gets the security lens: one look at what the task adds or
changes that an attacker can reach, before its code is written. `auto` asks a `light` triage first
and runs the lens only when the task touches credentials, the network, stored data, an external
entry point, authentication, personal data, permissions or a third-party dependency; `on` runs it
on every task, `off` on none. `scale` does not move it: a `lite` task that touches any of these gets
the lens, and a `full` one that touches none of them does not. The triage costs one `light`
dispatch, the lens one dispatch of the `security` role.

### [DOCS]

**Values:** `on` `off` · **Default:** `on` · **Task override:** `[DOCS] = [on|off]` · **Defined by:**
the `docs-route` skill

Whether the documentation mechanism runs at all. `off` in the config suspends it project-wide: the
three commands a run invokes do nothing and say nothing, while `registry` still reads the file, so a
suspended project can still inspect what it suspended. A task that names `[DOCS]` explicitly
overrides the project in either direction, and names the components it creates in `[DOCS_NEW]`, by bare name — a
`Task.md` field with no config counterpart, since a project does not create a task's components for
it.

### [MODELS]

**Values:** `<key>: <value>` entries, comma-separated; keys `light`, `walkthrough`, `done` and the
eight role names, values the runtime's `models` list in `runtimes/<id>.json` (Claude Code: `opus` `sonnet`
`haiku` `fable` `session`), or `fast`, a tier [`[MODEL_TIERS]`](#model_tiers) resolves · **Default:**
the runtime's `model_defaults`, `session` elsewhere (Claude Code: `fast` for `light` and `validator`,
`session` for `walkthrough`, `done` and the other seven roles; Codex CLI: `session` throughout, and it
takes any name, with the Claude Code names and `claude-*` read as `session`) · **Task override:**
`[MODELS] = [<key>: <value>, …]` ·
**Defined by:** [`../conventions/stage-dispatch.md`](../conventions/stage-dispatch.md) → Model and
effort

Which model a subagent runs on. A role's key covers every stage its agent runs. `light` covers the
calls whose work the script's own prompt defines — reading `Plan.md` back, ticking an epic step,
moving a reviewed task, reading `Walkthrough.md` back for its check — and falls back to the role's
key when it says `session`. `walkthrough` covers writing `Walkthrough.md` and revising it after the
check, and falls back to the writer's role — not to `light` — when it says `session`, as `done` does:
`walkthrough: sonnet` puts that one file on a cheaper model and moves no other call. Up to 2.29.1 a
`session` walkthrough ran on `light`, so `Walkthrough.md` now costs more unless a project pins
`walkthrough`. `done` covers writing `Done.md`, and falls back to the writer's role — not to `light` —
when it says `session`: a Done checks its report against the task, and `done: sonnet` runs that check
on its own model without moving the role's other stages. Under Method B, Done is written in the main
context, on the session's model. `session` passes no model, so `CLAUDE_CODE_SUBAGENT_MODEL`, then the session's model decide. `validator`
starts on `fast`: building, running the tests and reading their logs need no heavier model. A `platform` left
from 1.11.0 reads as if its line were absent, so a 1.11.0 `validator: platform` now resolves to the
default `fast`: it runs on the session's model, where 1.11.0 ran it on `sonnet`, until `[MODEL_TIERS]`
has `fast@claude-code: sonnet` — which `/setup`'s migration adds when the file also names `sonnet`. `haiku` has a 200k context and no effort setting, too
small for a phase or a walkthrough. On Amazon Bedrock, Google Cloud's Agent Platform and Microsoft
Foundry `sonnet` means Sonnet 4.5. The orchestrator and any stage it runs in the main context stay on
the session's model. An epic's keys reach its steps.

`fast` is a tier, not a model: it names the cheap model of the runtime the run is in, and
`[MODEL_TIERS]` says which, so one `[MODELS]` serves Claude Code and Codex CLI alike. A project with
neither `[MODELS]` entries for `light` or `validator` nor a `[MODEL_TIERS]` line now runs them on the
session's model, where they used to run on `sonnet`; the shipped template keeps `sonnet` in Claude Code
with `[MODEL_TIERS] = [fast@claude-code: sonnet]`. What one value becomes in each runtime:

| `[MODELS]` value | Claude Code | Codex CLI |
|---|---|---|
| `session` | session's model | session's model |
| `fast`, with `fast@<runtime>` | that line's model | that line's model |
| `fast`, no line | session's model | session's model |
| `sonnet` | Sonnet | session's model |
| `gpt-…` | skipped, next source down | as written |

`sonnet` stands for any Claude name, `gpt-…` for any Codex name; an entry skipped as not recognized leaves the key to the next source down.

The settings column — `resolve-settings.sh show` and the opening block of a run — spells a tier as
`validator: fast → sonnet`, or `validator: fast → session, no fast@codex-cli` when the runtime has no
line, and a Claude name the runtime reads as `session` as `validator: sonnet → session`. Both of the
last two are always in the column, even where `session` is also the runtime's default, so a role that
lost its model in Codex is never hidden among the keys at their default.

The eight roles are `architect`, `developer`, `tester`, `reviewer`, `refactorer`, `validator`, `security` and `diagnostics`.

### [MODEL_TIERS]

**Values:** `fast@<runtime>: <model>` entries, comma-separated; the tier is `fast`, the runtime an id
from `runtimes/` (`claude-code`, `codex-cli`), the model a name that runtime accepts, or `session` · **Default:**
none · **Task override:** no, project config only · **Defined by:**
[`../conventions/stage-dispatch.md`](../conventions/stage-dispatch.md) → Model and effort

Which model `fast` means, per runtime. The line is read from the project config only: `Task.md`, an
epic's `Task.md` and `--set` never set it, so a task cannot move a tier the project fixed. Tier and
runtime are matched without regard to case; the model is lowercased too, except where the runtime's
`models` is `"any"` (Codex CLI), which keeps its spelling. A `[MODELS]` entry that
says `fast` takes the model of the line for the runtime the run is in. With no such line the entry
reads as `session`: the toolkit never picks a model for you, and the resolver says
`'<entry>' has no fast@<runtime> in [MODEL_TIERS], read as session` on stderr for each key a source
set to `fast`. A key left at its built-in default says nothing.

`fast@<runtime>: session` is accepted and says the tier runs on the session's model in that runtime,
as a missing line would, except that it is written down: the resolver says nothing about it, the
settings column reads `fast → session`, and `/setup` does not ask for that runtime's model again. It
is what `/setup` writes in Codex CLI when you keep the session's model. `/setup` asks for a runtime's
line only when at least one `[MODELS]` entry says `fast`.

A line is reported as `not recognized, skipped`, on every run and whichever runtime it names, when:

- the tier is not `fast`;
- no `runtimes/<id>.json` exists for the runtime;
- the model is outside that runtime's `models` list (`fast@claude-code: gpt-6-mini`);
- the model is one the runtime reads as `session` (`fast@codex-cli: sonnet`), or is a tier name
  (`fast@codex-cli: fast`).

```
[MODEL_TIERS] = [fast@claude-code: sonnet]
[MODEL_TIERS] = [fast@claude-code: sonnet, fast@codex-cli: gpt-6-mini]
```

The first line is the shipped template's. The second serves a project that opens both runtimes with
the same `[MODELS] = [light: fast, validator: fast]`.

### [EFFORT]

**Values:** `<key>: <value>` entries, comma-separated; keys `walkthrough`, `done` and the eight role
names, values the runtime's `effort` list in `runtimes/<id>.json` (Claude Code: `low` `medium` `high` `xhigh`
`max` `session`) · **Default:** `session` · **Task override:**
`[EFFORT] = [<key>: <value>, …]` · **Defined by:**
[`../conventions/stage-dispatch.md`](../conventions/stage-dispatch.md) → Model and effort

The reasoning effort a subagent runs at, per role. `session` passes none, so the session's level
applies. The mechanical calls always run at `low`; writing and revising `Walkthrough.md` run at the
`walkthrough` level, and writing `Done.md` at the `done` level, each at its writer's where that says
`session`. A level the model does not support drops to the nearest one it does. When the Workflow
tool is unavailable and a profile runs through its skill, no effort can travel with a dispatch:
every stage runs at the session's level, and the run says so once.

The eight roles are `architect`, `developer`, `tester`, `reviewer`, `refactorer`, `validator`, `security` and `diagnostics`; `light` is a `[MODELS]` key only.

### [LONG_RUN]

**Values:** `<key>: <minutes>` entries, comma-separated; keys `stall` and `max`, whole minutes > 0 ·
**Default:** `stall: 5, max: 30` · **Task override:** `[LONG_RUN] = [<key>: <minutes>, …]` ·
**Defined by:** [`../conventions/agent-tooling.md`](../conventions/agent-tooling.md) → Long-running commands

How long a command a stage agent runs through `scripts/long-run.sh` may print nothing before it
counts as hung (`stall`), and how long it may run at all (`max`). Raise them for a project whose
clean build or full UI test run is slower, or whose link step is silent for minutes. An epic's keys
reach its steps.

### [BUDGETS]

**Values:** one entry, `words-per-sentence: <n>`, a positive whole number · **Default:**
`words-per-sentence: 30` · **Task override:** `[BUDGETS] = [words-per-sentence: <n>]` ·
**Defined by:** `scripts/resolve-settings.sh`

Optional: how many words a sentence may run to in the lints of prose, for example
`[BUDGETS] = [words-per-sentence: 25]`. It is a readability threshold on both scales; the orchestrator
ships it as `words_per_sentence`. A value that is not a positive whole number, or another key, is
reported, and the next source down decides. Artifacts have no line ceiling
([`../conventions/task-scale.md`](../conventions/task-scale.md), Length is not measured): an entry
naming one, such as `Plan.md: 200`, is reported as no longer read and changes nothing; delete it.

## AgentRunCoefficients

A block of the project config, not a field: a table that replaces the default coefficients of the
`run-forecast` skill, in minutes. It is read only when the unit includes `agent-run`.

```markdown
## AgentRunCoefficients
| Key | Value | Reason |
|---|---|---|
| execute_per_phase | 12–30 | median 18 over 6 finished tasks; phases touch two modules |
```

The keys are `execute_per_phase` (default 8–20), `validation_per_module` (5–15), `driver_scenario` (15–30),
`review` (10–25) and `fix_round` (30–60). The value is a range of whole minutes, `N–M`. A row replaces that key's
default and leaves the others alone; a malformed row, an unknown key or a placeholder is ignored, and the plan's
`### Assumptions` says which default stood in. The forecast's confidence is `Low (uncalibrated)` while any
coefficient it used is a default. `scripts/run-calibration.sh` proposes rows from
`<tasks_root>/_calibration/agent-run-log.md` once it holds three usable rows; the architect shows the proposal to the
owner at Plan, and nothing is written to the config without the owner.

## TestScopes

A block of the project config, not a field: the modules whose phases check the parts they edit
rather than the whole module. It is for a project that keeps nearly all its code in one large
module, where every phase would otherwise run that module's whole suite.

```markdown
## TestScopes
| Module | Parts below | Always |
|---|---|---|
| :engine | com/example/engine | architecture |
```

`Module` is the module's name as the platform writes it. `Parts below` is a path from the module's
source root, with no leading, trailing or doubled `/`, no `.` or `..` segment and no `~`; a part is the first folder below
it, `com/example/engine/io` here. `Always` names the test sets a phase in that module runs every
time, separated by commas, or nothing; what such a name is, the platform's `test-frameworks` says.
One row per module; a module the block does not name is checked as before. A name in backticks
reads as the name it quotes. Every line of the block is a table row that starts and ends with `|`:
a note in it, parentheses included, is refused like any other line that is not a row. The row above
the `|---|` separator is the header, whatever its words.

How a phase maps its diff onto parts, and what each rung runs inside a declared module, is
`skills/phase-verification/SKILL.md` → `## Module parts`. A file outside every part — a shared resource,
say — goes to the parts of its readers when a usage search finds them all, and sends the phase to the
whole module otherwise. Validation still runs a declared module whole. `scripts/resolve-settings.sh json` prints the block as `test_scopes`, `[]` without it; a line
it cannot take — prose, a row of other than three cells, an empty `Module` or `Parts below`, a path
that breaks the rule above, a module named twice — stops it with exit 2 and names the line, so the
owner never believes parts run while the whole module does. `/setup` never writes the block and
never rewrites it.

## Redact

A block of the project config, not a field: the project's own patterns for `scripts/evidence.sh`, the
script that keeps a log a document cites as a scrubbed excerpt in the task folder and leaves the raw
log in a `raw/` folder git never sees. The script's rules already catch the common forms of a
secret — key and value pairs, `Authorization` and cookie headers, credentials in a URL, a JWT, a
private key block, the known token prefixes; its header and its rules are the reference. This block
adds what only the project knows, such as the shape of its own keys.

```markdown
## Redact
- `acme_live_\w+`
- `internal-[0-9a-f]{32}`
```

Every line of the block is a list line, a regex in single backticks: ``- `<regex>` ``. The whole match
is replaced with `***`, on every line of the log before the excerpt is chosen. The block holds list
lines only: a line that does not parse — prose, a note in parentheses, a regex that does not compile,
or one that matches the empty string — stops `evidence.sh` with exit 2 and names the config line, so
no pattern is skipped in silence. Leave the block out, or empty, when the script's rules are enough.
`evidence.sh` reads it through `scripts/resolve-settings.sh raw <task dir> Redact`.

## EnvironmentWrites

A block of the project config, not a field: the files the project's environment rewrites on every
build, whose change the orchestrator's leftovers check (`skills/orchestrator/SKILL.md` → Stage
leftovers) should not ask about after each stage of each task. A lockfile that a local dependency
mode rewrites is the case it exists for.

```markdown
## EnvironmentWrites
- `App.xcworkspace/swiftpm/Package.resolved`
- `*/Package.resolved`
```

Every line is a list line, a path in single backticks: ``- `<path>` ``, written from the project root,
the folder that holds the config; a leading `/` is that root too, and `..` reaches a checkout beside
it. `*` stands for any run of characters inside one path component, never across a `/`; every other
character is itself. A change to such a file is not shown and not restored: it is remembered as
left, and the report at Done names it while it still differs from HEAD, so it never reaches a commit
unseen. Unlike a platform's `## Build traces`, the file is not excluded, because its content matters.
A line that does not parse is reported and skipped, and that file is asked about as before.
`scripts/stage-leftovers.sh snap --project <project root>` reads the block through
`scripts/resolve-settings.sh raw <project root> EnvironmentWrites`.

## Older spellings

A field name an earlier release wrote, still read so that a project does not change behavior on update.
The template no longer writes it.

### [ARTIFACT_CHECK]

**Values:** `auto` `on` `off` · **Default:** none — it is not written by the template ·
**Task override:** no field of its own; a `Task.md` line is read the way a config line is ·
**Defined by:** `scripts/resolve-settings.sh`

The pre-split spelling of `[PLAN_CHECK]` and `[DONE_CHECK]`, from when one field said both. It is
still read: at each link of the chain, a `Task.md` or the project config, each of the two fields
takes its own line first and `[ARTIFACT_CHECK]` after it, so `[ARTIFACT_CHECK] = [off]` in the
project and `[PLAN_CHECK] = [on]` in a `Task.md` check the plan and not the report. The resolver
says once per source that it read the pre-split spelling, where the line says `on` or `off`; an
`auto` there is what the two fields say by default, so it is read without a word. To migrate,
replace the `[ARTIFACT_CHECK] = [X]` line by hand with the two lines `[PLAN_CHECK] = [X]` and
`[DONE_CHECK] = [X]`; where the file already holds those two lines, put `X` in them and delete the
`[ARTIFACT_CHECK]` line.
