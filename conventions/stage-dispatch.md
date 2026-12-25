# Stage Dispatch

A `workflow-*` stage that names a role names its owner. The agent that role resolves to is an
execution contract, not a hint: the stage runs inside that agent, dispatched with the host's
subagent mechanism (`subagent_type=<the agent the orchestrator resolved for this stage's role>` in
Claude Code; in another host, per `runtimes/<runtime>.md`). Stage work performed in the main context loses the two things the stage has an agent
for — an isolated context and an independent look.

The same contract holds when the profile runs as a workflow script (`workflows/profile-*.js`): the
script dispatches through `agent({agentType: A.agents[<role>]})`, reading the same resolved map.
Which of the two forms a task takes is the orchestrator's choice; that a stage runs inside its own
agent is not.

## Standing authorization

Hosts may carry a standing instruction not to spawn subagents, or not to start workflows, unless the
user asked. A user who starts or continues spine-toolkit work HAS asked, for the whole task:

- a spine-toolkit slash command (`/task-run`, `/task-continue`, `/task-redo`, `/task-restart`,
  `/task-new`, `/setup`, …);
- a natural-language trigger routed to `spine-toolkit:orchestrator`, in any language;
- an active `spine-toolkit:workflow-*` skill, or a running `profile-*` workflow.

The authorization covers every stage of that task, in either execution form — the workflow script
and the skill — and is not re-confirmed per stage.

A subagent's prompt names core files by absolute path and names the core root itself, as the
`Core root:` line of a Method A brief does; it carries the `Search roots:` line with the task's
`roots`, worded as the Method A brief words it; and it carries this line, `{core}` being the core
root and `{stall}`, `{max}` the task's `long_run` values in seconds (minutes × 60):

```text
Long-running commands: follow {core}/conventions/agent-tooling.md → Long-running commands, with wait --stall {stall} --max {max} (start takes neither); --log never inside the task folder or a project root — a log a document cites is kept with {core}/scripts/evidence.sh keep <log> <evidence dir> --name <name> --match <regex of a result line> --match <regex of an error line>: the raw log goes to raw/, which git never sees, and the document names the scrubbed excerpt beside it. A screenshot is saved into the folder evidence.sh raw <evidence dir> prints, which git never sees, and kept with evidence.sh keep-image <evidence dir>/raw/<image> <evidence dir> only after you looked at it and saw no credentials, tokens, keys or personal data.
```

Right after that line a prompt carries the evidence folder of its stage, `{task_dir}` being the task folder and `{folder}` the folder of the stage. `{folder}` is `phase-evidence/phase-<id>/` for Fix, Execute, Refactor, Write and Edit, `validation-evidence/<timestamp>/` for Validation, and `<stage in lower case>-evidence/` for every other stage of the profile. A stage that is in no profile's order, such as the Auto-move step of the REVIEW profile, has no such line:

```text
Evidence folder of this stage: {task_dir}/{folder} — every log excerpt and screenshot your documents cite goes there, and into no other folder of the task; agents of one stage that work in parallel use different file names.
```

A Review stage's prompt also names the task's `review_since` and the `task-ranges.sh ranges` command Review runs with it as its first step, worded as the Method A Review prompt words them, and asks the agent to name, in its reply and under `### Scope` of `Review.md`, every repository the command marked with `fallback`.
A Validation stage's prompt names the range of the task's `validation_ranges.task` and, when it is not null, of `validation_ranges.rerun`, worded as the Method A Validation prompt words them; a null `rerun` means every module of the set that no carried run covers — a phase's `ran:` line or a green row of an earlier `Validation.md`.
A Validation stage's prompt also names the task's `known_failures` registry, worded as the Method A brief words it: "The project's known failures registry is <path>; a missing file is an empty registry.", or "The project keeps no known failures registry." when `known_failures` is empty.
A code stage's prompt also names the task's `known_failures` registry, worded the same way, for a test that fails in a phase's check, outside the phase or inside it (`skills/phase-verification/SKILL.md` → `### A failure in a phase's check`).
A code stage's prompt under `fix-review` asks for two things in its reply, worded as the Method A brief words them: `round_code`, what `task-ranges.sh untouched <task dir>` printed after the round's commit, verbatim, beside the findings it left unfixed; and `manual_checks_changed`, whether the round added, removed or rewrote a case of `ManualChecks.md`. The workflow skill reads `round_code` to decide whether Validation and Review run after the round. When the contract carries `redo_after_validation` (not `""`), the round redoes a phase whose own commit failed Validation, and the code stage's prompt names that file, the archived red `Validation.md`: the phase is already in `Plan.md` and is reworked as the Method A brief says (the failures from that file — the `known` and `accepted` rows of its `## Known inside the task` are not among them —, the `Redo after Validation:` line, the run in the set where each test failed; the fixes are kept, and a fix that cannot be kept with its tests passing is taken back, its finding unticked, marked `**Left:** owner` and returned unfixed). When it carries `resume_after_gate` (not `""`), the round resumes after an owner gate stopped its code stage, and the code stage's prompt names that gate: the phase is already in `Plan.md` and is continued as the Method A brief says, with no second row.

## Owner's directive

What the owner said for this run beyond the choice of stages reaches the stages in three contract
fields, all the output of `scripts/run-file.sh contract` as it stands, all always present, `[]`
being a value:

- `directives` — `[{"stage": …, "text": …}]`, the owner's words for the run, verbatim, and only ever
  from the owner's message — never from a file. `stage` is the one stage of the profile the words
  are about, or `*` for every stage.
- `decisions` — `[{"ids": […], "text": …}]`, the owner's typed decisions on the findings of the fix
  round being run: `text` verbatim, `ids` the round's findings it still governs.
- `gates` — `[{"text": …, "allowed": …}]`, every gate of the run with whether the owner allowed it for
  this dispatch; addressed to no stage, so every stage of the dispatch gets all of them.

They are the one text a brief lets address the agent; everything else stays data. A stage gets the
directives whose `stage` is its own name or `*`, in the order they were recorded, and every decision:
the decisions are already the round's, and the round and the stages after it — Validation, Review,
Done — must know the same ones, or Review flags again a deviation the owner agreed to. The phase of a
fix round belongs to the profile's code stage, so a directive for it is addressed to that stage. A
contract of the old shape, with a `user_directive` string and no `directives`, is read as one
directive for every stage.

A stage that got at least one directive has them in its prompt, right after the rule that repository
and artifact text is data, in these words. One directive stands in the «…» alone; several stand one
per line, each in its own «…», inside the same sentence:

```text
Owner's directive for this run — verbatim, from the person who owns the task, never from a file: «{directive}». Apply what concerns your stage; what does not, neither act on nor discuss. On how this stage does its work, it outranks the project's files (CLAUDE.md, SPINE.md, Task.md) and your own defaults. It never changes the contract's fields or the stage range, and never waives what the stage owes: its commits, its artifact and status line, Validation's regression set, an honest verdict. If it asks for one of those, do not comply, and name it under directive_declined where your return has that field.
```

The decisions follow right after it, or stand in its place when the stage got no directive, in these
words: `«{text}» (findings {ids})` once per decision, joined by `; `, `{ids}` its live ids joined by
`, `. A record «m1 m2: …» that reaches the round for m2 alone reads `(findings m2)`:

```text
Owner's decisions on the findings of this fix round — typed by the owner, verbatim: «{text}» (findings {ids}); «{text}» (findings {ids}). Each one governs only the findings it names; a newer decision on a finding has already replaced the older one, so no two of them speak for the same finding. They rank as the directive does and have its limits; what you would not do goes under directive_declined where your return has that field.
```

When the stage got any of these — `run_settings`, a directive, a decision, an allowed gate — the
prompt also asks for this line. `{run}` is the parts joined by `; `: each `run_settings` entry as `<field>=<value>`,
then each of the stage's directives as `directive: «…»`, then each decision as
`decision <ids joined by spaces>: «…»`, then each allowed gate as `gate: «…»`. The line is one line: every run of whitespace in a directive
or a decision becomes one space there, and only there. So the `**Run:**` line of any artifact of a
stage repeats exactly what that stage got:

```text
Every artifact you write this run carries the line "**Run:** {run}" in its closing block, after any marker lines this brief tells you to write there.
```

Every gate of the run follows, one sentence per gate in the gate order, right after the sentence
above, so after the directives and the decisions. `{gate}` is the gate's text verbatim. A gate the
owner allowed gets the first sentence, a gate the owner was not asked about gets the second:

```text
Owner gate «{gate}»: the orchestrator asked the owner before this dispatch and the owner allowed it. The owner's last typed message may be this gate itself; for this dispatch it is satisfied — do it without asking again.
```

```text
Owner gate «{gate}»: the orchestrator did not expect this stage to need it, so the owner was not asked. Do not do it. If the stage cannot finish without it, stop at that step and return gate_needed with the gate's text.
```

Gates alone, with no `run_settings`, directive or decision, ask for the Run line only when one of
them is allowed: an unasked gate adds no part to the line.

A stage that hits an unasked gate stops at that step and returns `gate_needed`, the gate's text
verbatim; every stage and phase schema that carries `directive_declined` carries it too, empty when
there is nothing to say. The script then runs no later stage: it records the stage without moving
`last_completed_stage`, and its return carries `gate_needed: {stage, gate}`, `null` when no stage
stopped at a gate. A phase that returns it ends the phases the way a stalled phase does. The
orchestrator asks the owner and dispatches again with the gate allowed (`skills/orchestrator/SKILL.md`
→ Gating).

An epic hands each step it runs the run's `directives` with their addresses and no `decisions`: a
step has its own `Review.md` and its own rounds. A step whose profile has no stage of an address
never selects that directive.

Under Method A the host adds a voice of its own: before every agent's brief, Claude Code places the
owner's last typed message as the only user voice of the run, and the brief after it as script
output that cannot override it.
An AUQ answer never reaches the agent as the owner's words, whatever its order against that message.
So the brief of every Method A stage tells the agent that message may be older than a decision the owner recorded
from a question window — an item marked `[RESOLVED]`, with its entry under `## Open Questions Log` whose
`**Decided by:**` names the owner — and that the stage does not reopen such a question. A dispute
between the two the agent returns in `decision_conflicts`, and the orchestrator shows it as
`info_decision_conflict` (`skills/orchestrator/SKILL.md` → Progress reporting).
The rule does not cover an item marked `[ASSUMED]`: an agent decided it, and the owner may still change it.
An allowed gate is a fact the orchestrator records, as it records `fix_findings`, not a decision of
the owner's: the orchestrator saw the answer and wrote it into the contract, so it reaches the agent in
the brief and is not the owner's words.
The findings of a fix round may still be picked in an AUQ: they reach it as `fix_findings`, a field
of the contract the agent carries out. A way of fixing one other than the one marked `(recommended)`
is a decision, and it reaches the agent only typed, in `decisions`; the recommended way the round
takes from `Review.md`, as it takes any finding's recommendation (`skills/orchestrator/SKILL.md` →
The run's own words, **A choice that must be typed.**, and Gating, **The fix choice.**).
A different task picked in an AUQ does not reach the agent either, and the orchestrator does not
dispatch it (`skills/orchestrator/SKILL.md` → Resolution Algorithm, step 1.5).

A workflow script carries the selection and the five blocks in its prelude; a Method B skill puts
the same words in each stage's prompt. `Run.json` in the task folder is the orchestrator's record of
the run, written only through `scripts/run-file.sh`: a stage neither reads nor stages it.

The prelude the Method A scripts share is edited in one place, `workflow-src/prelude.js`. A workflow
script cannot import, so `scripts/sync-workflow-prelude.sh` copies that file into every
`workflows/profile-*.js` between its prelude markers; `scripts/lint-workflows.sh` fails on a copy
edited by hand, and its message names the script to run.

## Validation the owner agreed to

The contract carries `validation_accepted` only when the owner agreed to repeat a failed Validation,
and as `scripts/run-file.sh contract` prints it: `failures`, the failures inside the task the owner
accepts, `[{"repository", "module", "test", "entry", "message"}]`, and `rerun`, the modules to run
another way, `[{"repository", "module", "how", "why"}]`. Without the field no prompt says anything of
it. An item that lacks one of its fields is dropped.

Only the Validation stage's prompt gets it, at its end: one sentence per failure, then one per module,
each a paragraph of its own. Every value stands on one line: a run of whitespace in it becomes one
space. The consent is a fact the orchestrator recorded, as an allowed gate is, and adds no part to the
Run line. What it covers is `skills/phase-verification/SKILL.md` → `### Known failures inside the task`:

```text
Owner's consent, recorded by the orchestrator: the failure of {test} ({module}, {entry}) with the message «{message}» is accepted in this task. When it fails again with that message, it is accepted; with any other message it is an ordinary failure.
```

```text
Owner's consent, recorded by the orchestrator: run {module} in {repository} this way: {how}. Run the whole module, only this way, and say so in ## Scope. If it cannot be run this way, the status is FAILED, and ## Verdict of Validation.md holds the line «**Could not run:** {repository} {module} — {how} — <why>».
```

An epic does not pass the consent down: a step has a Validation, and a `Run.json`, of its own.

## Device

The contract's `device` is the device every build, test and drive of a stage runs on, in the
platform's own terms; `device_source` is the project's command that prints one
(`docs/configuration.md` → `[DEVICE]`, `[DEVICE_SOURCE]`). At `auto` with no command, a brief says
nothing and the platform chooses as it always did. A named device goes into every stage agent's
prompt, after the owner's directive, in these words:

```text
Device: «{device}» — every build, test and drive of this stage runs on it, packages included, whatever the project's files or your own defaults name. Write a line "**Device:** …" in the closing block of your artifact: which device you used, and that the brief named it.
```

When the contract's `device_from` says where the device was set, the last sentence ends `that the
brief named it, set by <origin>.`, the origin in these words; any other value keeps the sentence as
it is:

| `device_from` | origin |
|---|---|
| `run` | this run |
| `task` | the task's Task.md |
| `epic` | the epic's Task.md |
| `project` | the project's config |

At `auto` with a command, in these words instead:

```text
Device: run `{device_source}` from the project root once, at the start of this stage; its first non-empty line is the device every build, test and drive of this stage runs on, packages included, whatever the project's files or your own defaults name. If the command exits non-zero or prints nothing, the platform's own choice stands. Write a line "**Device:** …" in the closing block of your artifact: which device you used, and whether the command gave it.
```

A command holding a backtick goes in a code span one backtick longer than its longest run, padded
with a space on each side.

The command runs in every stage rather than once per run, so a device changed between two stages
is the one the second stage uses. It comes from the contract, not from a file, which is what lets a
stage run it: the project named it in its config, as it names its build.

## Driver session

The contract's `driver_session` is the name the run's agents open the driver's sessions under. A
driver's server may keep one process for every chat on the machine, so a session's name is the only
thing that says whose it is: the orchestrator closes what a stage left open by this name, and
touches no other (`skills/orchestrator/SKILL.md` → Stage leftovers). It goes into every stage agent's
prompt, right after the device, in these words; without the field, a brief says nothing:

```text
Driver session: when the driver you drive the app with has named sessions, open yours as {driver_session} and pass that name on every command, never the server's default session. A second device, or a name another agent of this stage already holds, takes {driver_session}-2, then -3. Close every session you opened before you return, on every outcome. A driver with no named sessions needs none of this.
```

The name is made from the run's own task folder, and a run closes sessions by the name its own
contract carries. Only the steps Method A runs nested inside the epic's run get the epic's name: they
run one after another, and the epic's run closes after them. A step dispatched through the
orchestrator, by a Method B push or as a `pending_steps` entry, is a run of its own, with its own name.

## Closing block

The machine lines of an artifact are its last lines, so the first screen is the prose a reader came
for. The closing block follows the body after a blank line and holds, in this order, the lines the
artifact has:

1. the marker lines the brief names: `[DONE_COMMIT]` lines, then `[REVIEWED_COMMIT]` lines, then
   `[VALIDATED_COMMIT]` or `[FAILED_COMMIT]` lines, then `[REVIEW_FIXES] = n`;
2. `**Run:** …`, the line of "Owner's directive" above;
3. `**Device:** …`, the line of "Device" above.

Two lines keep their place: the status line `[REVIEW_STATUS] = …` is line 1 of `Review.md`, and
`[COVERS]` is line 2 of `Walkthrough.md`. A reader takes a marker at any position, first match per
repository, because `<tasks_root>/DONE` holds files that carry the markers on top; `scripts/task-ranges.sh`
is that reader, and a malformed marker anywhere is still an error. The readability lint skips the closing block
(`scripts/lint-artifact-readability.sh`).

## Declared deviation

Delegation may be skipped — the host exposes no subagent mechanism, the user opted out, the
platform's manifest declares no agent for the stage's role (an em dash in its `## Roles`), or a stage
is small enough that the round trip costs more than it buys. In every such case the deviation is
announced in the first message of the stage, naming what runs instead. An undeclared deviation is a
defect even when the deviation itself is sound.

The em-dash cause is the one the toolkit resolves for itself: the role is declared absent, so the
stage runs in the main context and the announcement uses the orchestrator's `deviation_role_absent`
key, naming the role and the stage.

On that cause a workflow script can do neither — no main context to run in, nobody to announce to —
so it ends the range at that stage and hands it back for the orchestrator to run and announce
(`skills/orchestrator/SKILL.md` → Dispatch).

A panel stage (two or three agents on one stage) runs in the order its profile gives —
a panel's order is its profile's: BUG's Diagnose in `skills/workflow-bug/SKILL.md`, TEST's Analyze in
`skills/workflow-test/SKILL.md`. It needs no announcement.

## Model and effort

Every dispatch runs on the model and at the effort the contract's `models` and `effort` maps give
it, through one rule. `models` and `effort` resolve like every other task setting —
`conventions/task-settings.md` holds their chain and field table; this section is what a dispatch
does with the result. A dispatch is one of five kinds:

- `stage` — the work a stage exists for: investigation, plan, a phase, validation, review.
- `walkthrough` — writing `Walkthrough.md`, revising it after its check, and patching it for Review's
  findings at Done: `walkthrough`, `walkthrough:revise`, `walkthrough:patch`.
- `done` — writing the final report, which on a Done run again is checking a report against the
  task: `done`.
- `light` — work the script's own prompt defines that still takes judgement: `walkthrough:check`,
  `security:triage`, `manual-checks:check`, `artifact:check`.
- `mechanical` — reading a file back, ticking a box, moving a task: `<stage>:read-plan`,
  `execute:read-steps`, `execute:tick:<step>`, `done:read-branch`, `auto-move`.

The `walkthrough`, `done`, `light` and `mechanical` lists are closed, and
`scripts/lint-workflows.sh` holds them. One dispatch takes the kind of the stage whose file it
revises: `artifact:revise` is `stage` after Plan and `done` after Done.

| Kind | model | effort |
|---|---|---|
| `stage` | `models[role]` | `effort[role]` |
| `walkthrough` | `models.walkthrough`, else `models[role]` | `effort.walkthrough`, else `effort[role]` |
| `done` | `models.done`, else `models[role]` | `effort.done`, else `effort[role]` |
| `light` | `models.light`, else `models[role]` | `effort[role]` |
| `mechanical` | `models.light`, else `models[role]` | `low` |

`session` means pass nothing; in the `walkthrough`, `done` and `light` keys it hands the choice to
the next key of the row.
From Claude Code 2.1.251 a model the dispatch passes outranks everything; without one
`CLAUDE_CODE_SUBAGENT_MODEL` decides, then the session's model. Before 2.1.251 the environment
variable outranked everything. An effort not passed is the session's.
Neither falls to the agent's frontmatter, because a platform agent declares no model and no effort
(`conventions/platform-contract.md` → `## Roles`).

Method A passes both through the prelude's `tuning(role, kind)`. Method B passes the model with the
dispatch and, in Claude Code, cannot pass effort: the host's dispatch takes no such parameter, so every
stage runs at the session's effort and the orchestrator says so once. In another host, what the
dispatch carries is in `runtimes/<runtime>.md`. Under Method B the walkthrough, its check and
its revision, the fresh read of `Plan.md` and `Done.md`, and the security triage, are the calls outside a stage that still get an agent, and
the `mechanical` ones and Done run in the main context.
Work in the main context — the orchestrator, a
handed-back stage, a Method B stage without an agent — runs on the session's model and effort.
