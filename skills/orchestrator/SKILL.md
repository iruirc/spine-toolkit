---
name: orchestrator
description: |
  Routes a user request to the appropriate profile workflow (FEATURE/BUG/REFACTOR/TEST/QUICK/REVIEW/EPIC/RESEARCH), resolves missing parameters (profile, mode, stack, start point), and manages stages and artifact archival.
  Use when (en): "run N", "do N", "execute N", "continue N", "only STAGE for N", "up to STAGE for N", "start from STAGE for N", "redo STAGE for N", "start from phase N.N for X", "redo phase N.N for X", "start over for N", "rerun validation for N", "catch up N", "fix review N"
  Use when (ru): "запусти N", "сделай N", "выполни N", "продолжи N", "только STAGE для N", "до STAGE для N", "начни с STAGE для N", "переделай STAGE для N", "начни с фазы N.N для X", "переделай фазу N.N для X", "начни заново для N", "перезапусти валидацию для N", "догони N", "исправь находки N"
---

# Orchestrator

Single entry point for routing tasks from `<tasks_root>/<STATUS>/<task_id>-*/` into the corresponding profile workflow. The skill accepts a minimal input (only `task_id`), fills in the remaining parameters via a deterministic algorithm, and hands control to `spine-toolkit:workflow-*` via a structured contract.

The skill itself does not perform the work of stages — it only resolves parameters, validates the command, confirms with the user (in `manual` mode), and dispatches control to the profile workflow.

**Runtime.** This skill and the skills it loads name Claude Code tools. `<runtime>` is the host you run in: `claude-code` in Claude Code, `codex-cli` in Codex CLI. Outside Claude Code, read `<core root>/runtimes/<runtime>.md` before anything else: it maps each tool named here to the host's own.

**Permissions.** Check once per run, after the Stack is resolved: run `<core root>/scripts/spine-permissions.sh check --runtime <runtime> --project <project root> --platform-root <platform root> --config-home <config home>`. `<config home>` is `${CODEX_HOME:-~/.codex}` in `codex-cli` and `~/.claude` in `claude-code`; leave `--platform-root` out when the project has no platform, and in `claude-code`, which ignores it. In `codex-cli` the check runs inside the sandbox and is not escalated: it reads this session's own write access to the folders Spine writes to, and outside the sandbox every root would read as writable. In `claude-code` it is an ordinary Bash call. Exit 1 → report `permissions_outdated` once, {items} one line per printed item in the key its kind maps to: `rules <file> missing` → `codex_perm_rules`, `outdated` → `codex_perm_rules_outdated` ({file}), `menu off` → `codex_perm_menu`, `mcp <server> prompts` → `codex_perm_mcp` ({server}), `root <path> missing` → `perm_root_missing` ({path}, {setting}), `unlisted` → `codex_perm_root_unlisted`, `stale` → `codex_perm_root_stale` ({path}). In `codex-cli`: {host} = `Codex`, {hint} = `perm_hint_codex`, {setting} = `perm_setting_codex`. In `claude-code`: {host} = `Claude Code`, {hint} = `perm_hint_claude_code`, {setting} = `perm_setting_claude_code`; it prints only `root <path> missing`. `perm_hint_claude_code` shows `/add-dir <path>` literally: `<path>` stands for one of the paths the {items} lines already name. Each item says what the check found, not what the host will do: it reads only Spine's own settings, never the session's approvals or rules of the user's own. Exit 0 and exit 2 say nothing. Either way the run carries on: without Spine's settings a step only asks, as it would have.

## Language Resolution

Before producing any user-facing string:

1. Read the project config from the project root (core's `conventions/task-settings.md` → Project config).
2. Find the `[LANG]` field.
3. Take the field's value, lowercase and trim it. That is `<lang>`.
4. If `<lang>` is `en` or `ru`, use it. Otherwise default to `en`.
5. Read this skill's `locales/<lang>.md`. Look up keys by H2 header.
6. If a key is missing, fall back to the same key in `locales/en.md`. If still missing, that's a bug — fail loudly with key name.

Caching: resolve `<lang>` once per skill invocation; do not re-read the project config per string.

## References

- `profile` is EPIC, or the task is an epic's step → read `references/epic.md` as soon as it holds — at the latest when Resolution resolves the profile.
- `action` is `redo`, `restart`, `restart-full`, `catch-up` or `fix-review`, or a `run` or `continue` whose range holds Review finds the last `R<n>` row of `Plan.md` at `⏸️` → read `references/restart.md` as soon as it holds — at the latest when Resolution resolves the action.

## Agent Tooling

Use `conventions/agent-tooling.md` for host-neutral interaction terms.

A user command that reaches this skill is standing authorization to dispatch the profile's stage agents for the whole task — see `conventions/stage-dispatch.md`.

In this skill, `AskUserQuestion` / `AUQ` means the structured question
mechanism. If the active host cannot provide a structured question tool, ask the
question with numbered options in a regular message and parse the user's reply.
Use the same locale key the AUQ call would have used, for example
`fallback_profile_question`.

Reply parsing: a digit, the profile name, or an unambiguous prefix (`bug`, `ref`, `test`).

## Resilient Input Contract

The minimum viable input is just `task_id`. All other fields are optional and resolved in the Resolution Algorithm.

| Field | Type | Source | Default / Error |
|---|---|---|---|
| `task_id` | string | NL/$ARGUMENTS (e.g. `026`, `052`, `001-foo`) | **required** — error using key `error_no_task_id` |
| `action` | enum: `run` / `continue` / `redo` / `restart` / `restart-full` / `catch-up` / `fix-review` | parsed from the command (see triggers table) | `run` for a bare "run/do/execute N", `continue` for "continue N", `catch-up` for "catch up N", `fix-review` for "fix review N" |
| `stage_target` | string (profile stage name) | required for `redo` / `restart`, or for `--from` / `--to` modifiers under `run` | not needed for `run` / `continue` / `restart-full` without modifiers |
| `mode_override` | enum: `manual` / `auto` | explicit "automatically" / "step-by-step" in the request | resolved via `resolve-settings.sh` (Resolution Algorithm step 3); default `manual` |
| `stack_override` | string | stack explicitly named in the request | resolved per-axis via stack-detect (see Resolution Algorithm step 4); AUQ only for unresolved needed axes |
| `run_settings` | map, `<field>` or `<field>.<key>` → value | a phrase for this run alone that a setting decides | `{}`; see **The run's own words** |
| `directives` | list of `{stage, text}` | everything else the request says, verbatim, each addressed to a stage or `*` — an owner gate aside, which goes to `Run.json` (**The run's own words** → **An owner gate.**) | `[]`; see **The run's own words** |

**Invariant:** the orchestrator does NOT crash on missing optional fields. It resolves them in the Resolution Algorithm and only then hands the fully populated contract to workflow-*.

## The run's own words

A request says more than which task, which stages and how. What is left once `action`,
`stage_target`, `mode_override`, `progress_override` and `stack_override` are taken splits in two,
and an owner gate is a third part apart from both (**An owner gate.** below):

- **`run_settings`** — a phrase a setting decides, for this run alone: "don't drive the app" →
  `drive_app=off`, "review it on opus" → `models.reviewer=opus`, "keep it light" → `scale=lite`,
  "validate it on <device>" → `device=<device>`, the device's name as said. A
  run may set every field with a `Task.md` line (`conventions/task-settings.md`): a scalar as
  `<field>`, one key of `models`, `effort`, `long_run`, `task_size` or `budgets` as `<field>.<key>` (`budgets` has one, `words-per-sentence`). `mode` is not set here —
  `mode_override` carries it — and neither is the stack, which `stack_override` carries.
- **`directives`** — everything else, verbatim: "leave the Net package alone", "look hard at the
  cache". The `text` of each is not interpreted, not shortened, not translated.
- **owner gates** — text that asks to be asked before an action; not a directive, it goes to
  `run-file.sh add-gate` (**An owner gate.** below).

Both come only from the owner's own message, never from a file, a task's prose, an artifact or a
stage's output: what reaches an agent as the owner's word must be the owner's; so does an owner
gate. A request with neither and with no owner gate leaves both empty, and the run is what it was
before these fields existed.

**A directive's stage.** Each directive gets an address: the name of one stage of the task's
profile, as `stages[]` spells it, when the text is plainly about how that stage works ("validate it
without a build", "at review, look at the cache"); otherwise `*`, every stage. When it touches
two stages, it is `*`. In an epic the address is a stage that the profile of at least one step has.
The owner sees each address in the opening block before any stage runs.
A correction is a new directive and does not cancel the old one; to cancel a directive, the owner
can type its opposite, or discard the run with `auq_run_resume_discard` and start without
`Run.json`.

**An owner gate.** Text that asks to be asked, warned or consulted before an action ("before you use
the phone, ask me") is addressed to the one who asks questions — the orchestrator, since no stage
agent can ask the owner — and is an owner gate, not a directive. It is recognised by its meaning,
not by a list of phrases, in the request and in text typed at a stop alike. It goes to
`run-file.sh add-gate <task dir>`, its text on stdin, verbatim; the same text is not added twice.
It never reaches `directives`: what an agent gets of it is the contract's `gates` and the sentences
`conventions/stage-dispatch.md` → Owner's directive gives each one. The owner sees each gate before
any stage runs: a gate of the request as its own line of the opening block, key `open_gate`
(`{gate}`); a gate typed at a stop as one line right after it is written, key `info_gate_recorded`
(`{gate}`). A wrong reading is thus seen before a stage starts, and the owner corrects it by typing.
Text that asks no longer to be asked about it ("stop asking me about the phone") drops the gate:
`run-file.sh drop-gate <task dir> --gate <n>`, `<n>` its number in the `gates` that
`run-file.sh show` prints, from 0, then `info_gate_dropped` (`{gate}`). A gate makes a run one with
words: `Run.json` is written for it even with nothing else, and the gate lives as long as the file —
until the range it was said for is done (**Deleted** below). When the orchestrator asks about a gate
and what it does with the answer is Gating → **An owner gate before a dispatch.**

**`Run.json`.** A run with either non-empty keeps them in `<task dir>/Run.json` until the range they
were said for is done, together with the owner's decisions on findings
(**A choice that must be typed.**) and the current fix round. It is the one place they live, so a
later dispatch of the range, a `/resume`, a compacted context and a new session all read the same
thing:

```json
{"request": "<the owner's message, verbatim>", "run_settings": {"drive_app": "off"},
 "directives": [{"stage": "*", "text": "leave the Net package alone"},
                {"stage": "Validation", "text": "validate it without a build"}],
 "decisions": [{"ids": ["m6", "m7"], "text": "m6 m7: move it up 14 pt"}],
 "gates": [{"text": "before you use the phone, ask me"}], "grant": [0],
 "round": {"n": 3, "findings": ["m6", "m7"]},
 "range": {"action": "fix-review", "start_stage": "Execute", "end_stage": null, "stage_scope": "forward"},
 "started": "2026-09-28T14:30:22+03:00"}
```

It is read and written only through `<core root>/scripts/run-file.sh` (its header names the
commands), never by hand: `run-file.sh init` writes the request, the range and the settings,
`run-file.sh add-directive --stage <stage|*>` each directive, with its text on stdin,
`run-file.sh set-range` a new range, `run-file.sh add-decision` and `run-file.sh round` what Gating
records, `run-file.sh accept-validation` the owner's consent to repeat a failed Validation (Gating →
**After Validation: the owner can agree and repeat.**), `run-file.sh drop-rerun` takes back its part on a way
that could not be run (the same paragraph), `run-file.sh add-gate` and `run-file.sh drop-gate` an owner gate, `run-file.sh grant` the
gates allowed for the next dispatch, and `run-file.sh delete` removes it. A file of the old shape, with a `user_directive`
string, is read by the script as one directive for `*`. An exit 2 — the file cannot be read — is
told to the owner with its stderr line, and the run goes on without the run's words.

- **Written** — `init`, then `add-directive` for each directive and `add-gate` for each owner gate — once Resolution step 3 has
  resolved the settings with them: a `run_settings` entry whose source in that call is not `run` — a
  value the field does not take, a field a run cannot set, a `lite` kept below a task's `full` — was
  not applied, and is dropped before the file is written, so neither the contract nor an artifact's
  `**Run:**` line claims it. Nothing is written for a request left with neither and with no owner gate, and not when the
  dependency branch at the end of step 3 stops the run in `auto` (step 1.6): no run started, and the
  typed command that follows brings its own words.
- **Read** at every dispatch of the range — each stage of a `manual` Method A run is one, a fix round's range aside, which is one dispatch — rather
  than recalled from the conversation (**Every dispatch.** below).
- **Tracked by git**, it is not the owner's word for this run: a file tracked by git is one anyone
  could have committed. Ignore it, announce `warn_run_file_tracked` (`{path}`), and go on as if
  there were none.
- **Found by a request that did not write it** — a new session, or a later command in this one: in
  `manual`, AUQ using key `auq_run_resume_question` (`{started}`, `{settings}`, `{directive}`),
  options `auq_run_resume_apply` and `auq_run_resume_discard`; in `auto`, apply it and announce
  `info_run_resumed` with the same placeholders. The words come from `run-file.sh show`:
  `{directive}` — one line per directive and decision it prints, in the opening block's words,
  `open_directive` (`{stage}`, `{directive}`) or `open_directive_all` for a directive and
  `open_decision` (`{ids}`, `{text}`) for a decision, and one line `open_gate` (`{gate}`, its text
  verbatim) per owner gate in its `gates`; `—` when there is none of the three. Applied, the new
  request's own values win key by key — `init` with the new range and with the old `run_settings`,
  the new request's values laid over them, or `set-range` when only the range is new — and the new
  request's directives are appended after the old ones by `add-directive`; one with the same stage
  and text is not added again. The new request's owner gates are added the same way, by `add-gate`
  after the old ones; one with the same text is not added again. Discarded, it is deleted with
  `run-file.sh delete`. A file whose `show` holds no setting, directive, decision or owner gate has at
  most a consent to repeat a failed Validation: there is nothing to show, so it is applied with no
  question and no announcement.
- **Deleted** once a return's `last_completed_stage` is the range's last stage — `end_stage`, else
  `start_stage` when `stage_scope` is `single`, else the profile's last, in the folder the task is
  in after the return — with `run-file.sh delete`. A stop at a gate, a failure or a cancel leaves it
  in place. A return whose `gate_needed` is not null never deletes it, whatever its
  `last_completed_stage` says — an epic reports `Execute` after a gated step — since the gate's stage
  has not run (Gating → **After a stage: `gate_needed`.**). The range compared is the one `Run.json`
  holds, the owner's: a dispatch cut short by a "no" at an owner gate ends before it, so its return
  never matches (Gating → **An owner gate before a dispatch.**). When the range's last stage is Plan, in
  `manual`, and in `auto` when the return carries `waiting_questions`, the file is deleted only once the
  stop after Plan is over, and never while Plan is due: the repeat reads the owner's directives and gates from it (Gating → **After Plan: its open questions.**).
  In `manual` a Validation that returned `FAILED` with `repeatable: true` never deletes it until its window is answered,
  even when Validation is the range's last stage: the repeat adds to the consent the file already holds (Gating →
  **After Validation: the owner can agree and repeat.**). An answer other than the repeat
  deletes it then, when the range is done. Nor does a `FAILED` whose `Validation.md` holds `**Could not run:**` lines,
  in either mode, before the withdrawal was tried and, where Validation is repeated at once, before that repeat returns
  (**A way that could not be run.**, the same paragraph): the consent to the failures goes with it.
- → references/epic.md, **An epic's run**

A stage never reads `Run.json` and never stages it (`conventions/stage-dispatch.md` → Owner's
directive).

**Every dispatch.** The Outbound Contract's `directives` and `decisions` are
the output of `run-file.sh contract` read right before that dispatch, as it is —
each stage of a `manual` Method A run is its own dispatch, and a `fix-review` is one dispatch from its code stage up to Review (Gating → **A fix round runs as one dispatch.**). Every dispatch of a
pending step of an epic, a fix round of it included, reads
`run-file.sh contract <step dir> --directives-from <epic dir>`: its `directives` are the epic's and its `decisions` those of its own round
(references/epic.md). Without `Run.json` both are `[]`. The run's words the conversation remembers
never reach the contract: a directive or a decision not in the file is not the run's.
The same output carries `validation_accepted` while the owner's consent to repeat a failed Validation
still holds, and lacks the field otherwise; the contract takes it as it is.
The contract's `gates` comes from the same output, and the orchestrator writes `run-file.sh grant`
before every dispatch, before that `contract`: `grant <task dir> --gate <n>` for each gate the owner
allowed for this dispatch (Gating → **An owner gate before a dispatch.**), an empty set — `grant`
with no `--gate` — when nothing is allowed. An old yes thus never outlives its dispatch, but where Gating
says it is granted again: a failure,
a `/resume` or a new session starts the next dispatch from its own `grant`. A pending step of an
epic is granted with `run-file.sh grant <step dir> --gates-from <epic dir>`: the gates are the
epic's, the grant the step's own (references/epic.md).

**A choice that must be typed.** Before the brief of every agent of a `Workflow` run, Claude Code
places the owner's last typed message as the only user voice, and the brief after it as script
output that cannot override it; an answer picked in an AUQ is not in it
(`conventions/stage-dispatch.md` → Owner's directive). So the brief of every Method A stage tells the
agent that an owner's decision from a window, recorded in the task's files, is not reopened by that
voice, and that a dispute with it comes back in `decision_conflicts` (Progress reporting). Under Method A the agent still fixes the
findings the contract's `fix_findings` names, but it declines a decision on a finding that only the
brief carries. So an AUQ answer never carries a decision on a finding and reaches neither
`directives` nor `decisions`. Picking findings in the window of **The fix choice.** (Gating) is not
a decision: the ids checked there go through `fix-choice.sh parse` into `fix_findings`.
An allowed owner gate is not a decision either, on a finding or on how to fix one: it is admission
to one dispatch. The orchestrator, which saw the answer, records it with `run-file.sh grant`, and the
agent gets it as a fact in the contract's `gates`, `"allowed": true`, with the sentence
`conventions/stage-dispatch.md` gives it — as it gets `fix_findings` — not as the owner's words to
interpret. So the brief's "do it without asking again" does not bend the rule above.
Only typed text carries a decision to the agent — a way of fixing a finding other than its
recommended one, an amendment, a departure from the recommendation. Typed text that opens a fix
round — the owner's reply at **The fix choice.**, to `fix_choice_ways_prompt`, to
`fix_choice_done_only` or to `fix_choice_as_is_only`, or a typed request such as "fix review 001 m1 m2" —
goes to `run-file.sh add-decision`, never to a directive.
`add-decision` records each finding `fix-choice.sh parse` names in it with only the words said of it — the reply's
text before the first id and the text of each list of ids the finding is in —; each finding it names
leaves every older decision, and the reply is recorded before the dispatch, so the round and every
stage after it see it. `parse` decides first; once a round is certain, the file gets the round's range —
`init` or `set-range`, as the `fix-review` paragraph of Gating says — and the same reply is recorded
with one `add-decision` call, with the same arguments as that `parse`.
Typed text at a stop that opens no round goes to `run-file.sh add-directive`, as a request's
directives do, addressed by **A directive's stage.** above: "continue 642: validate it without
a build" brings a directive for Validation. Words that dispute or confirm a decision an agent took go
to neither: Gating → **An agent's decision changed.** records them. Typed text that is an owner gate, or drops one, goes to
`run-file.sh add-gate` or `run-file.sh drop-gate` instead (**An owner gate.** above), never to a
directive.

**An answer that contradicts the typed one.** An AUQ answer never contradicts what the owner's last
typed message names. A different task reaches a Method A agent only typed: Resolution Algorithm
step 1.5 dispatches nothing for a task the owner did not type and asks for the command.
A profile or a stage range the typed message named ("only Review for 226", "as BUG") is not changed
by an AUQ either: ask the owner to type the new command. One the message left open is the AUQ's to
pick — the stage picker, `fallback_profile_question`, stage recovery. Only the task is checked
mechanically; the rest holds as this rule.

**A file the owner gives.** A file the owner gives at any stop of a run, by a path in the typed message, is
copied by the rule of `task-new` step 8, its **Attachments.** paragraph, before the next dispatch: into the
task folder's `Attachments/`, copied and never moved; when the owner named a step of an epic, into that
step's folder. `## 1. [Files]` of `Task.md` names the copy as `Attachments/<name>`, as at creation. A
picture with no path is not saved: say so with key `report_attachment_not_saved` (`{what}`), which
the orchestrator's locales hold with the text `task-new` uses. A copy that failed is told with key
`report_attachment_copy_failed` (`{what}`, `{reason}`), held the same way.

**The task's documents.** Once a return's `last_completed_stage` is `Done`, first run
`bash "<core root>/scripts/restart-task.sh" close <task dir>`: it takes the mark of a reopened task off `Done.md`
(Gating → **A `replan` holds every later stage.**) and changes nothing when there is none. When it prints phases, the run
passed over them, as a "catch up" or an "only Done" does, and the mark stays: announce `info_reopened_phases_left`
(`{task_id}`, `{phases}` its lines joined with `, `). The task then stays in `ACTIVE/`,
an epic's step stays in the epic's folder, and a `continue` runs them.
Stages commit code; the task's documents are the orchestrator's in every
profile, once a return's `last_completed_stage` is `Done` — after `Run.json`
is deleted and a catch-up's or a restart's task is back in `DONE/`, so the commit holds the folder as the run leaves
it, `Walkthrough.md` included. REVIEW has no Done: its documents are committed once the return's
`last_completed_stage` is `AutoMove` or `Auto-move`, two spellings of one stage, whatever the verdict,
since nothing later commits them; a REVIEW that stopped before that is not committed. `<task dir>` is
then the folder after the move. A folder where `git -C <task dir> rev-parse` fails, or
`check-ignore -q .` matches, is not committed: announce `info_task_docs_uncommitted` (`{path}`).
Both checks run with `-C <task dir>`, never from the project root: when the task root is
a repository of its own, the project's `.gitignore` listing it does not reach that repository and is
no reason to skip — the commit goes there. No stage decides the folder is ignored; `Done.md` does not
say so, and this commit runs whatever it says.

A folder that is committed is prepared and checked before the commit. A commit that a hook refused leaves its
files staged, and `hide` below never hides a staged file, so a changed `[EVIDENCE_COMMIT]` would not reach them.
A file added with `git add -N` is in the index by its name alone, and neither `git diff --cached` nor `foreign`
below sees it. So first run `git -C <task dir> reset -q -- .`, every time, whatever is staged: it takes back what
is staged in the task folder, makes such a file a new one again, and changes no file on disk. When the reset
fails, make no commit: announce what the command printed on stderr as is, and run neither `hide` nor `foreign`.

Then run `<core root>/scripts/task-moved.sh <task dir> -m '<message>'`, whatever the profile. A task folder
moves with a plain `mv`, so git may still hold it in the status folder it left: REVIEW moves it on `APPROVED`,
a catch-up and a restart move it out of `DONE/` and back, the owner moves it by hand. The script finds that old place in
`HEAD`, so it needs no memory of the move and works after a refused commit and in a new chat. It commits the
move alone, the files as git holds them, before the documents are committed: from there on git knows the
folder where it lies, `foreign` names a changed file as `foreign tracked`, and a file left out of the
documents commit keeps its older version. `<message>` is a `docs` subject by `conventions/commit-messages.md`
that says the task folder moved to its status folder. Exit 0 with nothing printed means there was nothing to
move. Its `moved from=<old> to=<new>` lines are not reported. Each `both path=<path>` line is an unfinished
move, one task folder in two status folders on the disk: report it with key `task_docs_two_folders`
(`{path}`, and `{kept}`, which is `<task dir>`), delete neither folder, and go on. Any other exit stops
the documents commit: announce what the command printed on stderr as is, and run neither `hide` nor `foreign`.
The next attempt starts from the beginning.

Then run `<core root>/scripts/evidence.sh hide <task dir>`: it hides from git the evidence files that
`[EVIDENCE_COMMIT]` keeps out of the commit. It takes that setting from `Task.md`, each step's own included, and
from the project config, and does not know a value the owner gave for this run alone. When
`sources.evidence_commit` in the `resolve-settings.sh json` output of Resolution is `run`, add
`--set evidence_commit=<value>` to the command, `<value>` being the `evidence_commit` field of the same output:
it then applies to the task folder and to every step. Exit 2 of `hide` stops the commit and is announced as
is: `foreign` is not run. On exit 0 go on: its `hidden files=<n>` line is not reported, and every line it
printed on stderr, such as a file it could not hide or an `[EVIDENCE_COMMIT]` line of a `Task.md` that gave no
value, is passed on to the owner as is.

Then, with `X` for `-- . ':(exclude,glob)**/Run.json'`, run
`<core root>/scripts/stage-leftovers.sh foreign <task dir>`: it prints `foreign path=<path>` for each
file the commit would add that the task folder may not hold — a log, a long-run sidecar, anything
outside the allowlist the script names. It prints `foreign tracked reason=<reason> path=<path>` for a file git
already holds whose new version must not be committed: a secret in it, a log that was not scrubbed, a
screenshot nobody approved. It prints `foreign blocked reason=<reason> path=<path>` for such a file when git holds
its name in another spelling, a Unicode form for one, than it now reads from the disk: an exclude does not keep
the new version out of the commit. `<reason>` is one word, and the path is everything after ` path=` in every kind of line.
In an evidence folder and in `Attachments/` it asks `<core root>/scripts/evidence.sh check`, and a file that `check` names is foreign: a log that is no scrubbed excerpt, a
screenshot not kept with `keep-image`, a text attachment with a secret in it. On exit 1 what follows depends on
`mode`, the run's resolved `[WORKFLOW_MODE]`.

To leave every path out of the commit, in either mode, run
`<core root>/scripts/task-size.sh exclude <task dir> '<path>'…` with every path `foreign` printed, all in one call, one
that ends in `/` with that `/`, and append each line it prints to `X` as one argument in single quotes. A path is one
argument in single quotes too, and in both an apostrophe is written as `'\''`. Take the lines as they are, and write no
exclude of your own: `git add` fails on a plain one when git ignores the file or its folder. Exit 2 of `exclude` stops
the commit, since a file that may not be committed would go into it: announce what it printed on stderr as is.

In `manual`, report each `foreign tracked` and each `foreign blocked` line with key `task_docs_changed_file` (`{path}`, `{reason}`),
`{reason}` being the text of key `local_reason_<reason>`, and each `foreign path=` line with key `task_docs_foreign_file`
(`{path}`), except a line whose path has the component `Attachments`: that one is reported with key
`task_docs_attachment_secret` (`{path}`), because the only reason `foreign` names an attachment is a secret in it. Then AUQ with key `task_docs_foreign_prompt`: `task_docs_foreign_option_exclude`, first
and with the suffix `auq_stage_recovery_recommended_suffix`: leave every path out of the commit as above and
leave the files on disk, so git keeps the older version of a changed one; `task_docs_foreign_option_remove` runs `rm -f` on
them, then `hide` and `foreign` again: it deletes only the files of the `foreign path=` lines, save a
path in double quotes and one that ends in `/`, and it is not offered when no line names a file it may delete, since deleting a committed file would take its older version out of the
commit too; `task_docs_foreign_option_commit_all` leaves `X` as it was.
They run again because a deleted `.gitignore` may have held the names `hide` wrote, and `hide` takes the same
arguments as the first time. Exit 2 of either stops the commit, as it does the first time. When this `foreign`
exits 0, go on to the size check below; when it exits 1, report its lines as above and ask again. With a `foreign blocked`
line or a path in double quotes in the list, `task_docs_foreign_option_exclude` makes no commit, since it cannot
leave that file out: report each `foreign blocked` line with key `task_docs_blocked_spelling` (`{path}`,
`{reason}`, the text of key `local_reason_<reason>`) and each other path in double quotes with key
`task_docs_auto_blocked` (`{path}`), as `auto` does below, and exclude nothing.

In `auto` there is no question and none of the messages above. When there is no `foreign blocked` line and no path is in double quotes,
leave every path out of the commit as above, one that ends in `/` included, leave the files on disk and
go on to the size check below; **What stayed on disk only.** names them in the final report. When there is a
`foreign blocked` line or at least one path is in double quotes, make no commit: report each of them with the
keys the option above uses, and exclude nothing and remove nothing, the other paths included.

In both modes, exit 2 of `foreign` stops the commit and is announced as is. A path in double quotes is one
whose name holds a control character, quoted as git quotes it: it is shown, never removed and never excluded, and `foreign` reports it again
until someone renames it. A path that ends in `/` is a folder holding a repository of its own: it is
excluded like any path, but never removed — it may hold work pushed nowhere.

Then check the size: what is once committed stays in the history for good. When anything above, `foreign`
included, left the run without a commit, `plan` is not run. Otherwise run
`<core root>/scripts/task-size.sh plan <task dir>`, with `--exclude '<path>'` for each path already excluded in `X`: it
takes plain paths, not what `X` holds, so keep the plain paths in a list beside `X`. In every command of this check a
path is one argument in single quotes, an apostrophe in it written as `'\''`. When `sources["task_size.git"]` in the
`resolve-settings.sh json` output of Resolution is `run`, add `--set task_size.git=<value>`, `<value>` being
`task_size.git` of the same output; `plan` takes no other key. It reads the limit of the task and of every step
itself, and prints a line `over root=<folder> history=<bytes> add=<bytes> limit=<bytes> left=<bytes>` for each folder
over its limit, followed by its picked files, `pick bytes=<n> linked=<yes|no> tracked=<yes|no> path=<path>`, the path
being everything after ` path=`. `tracked=yes` means that git holds an older version of the file.

- Exit 0: go on to the commit. An `over` line without a `pick` needs no question, since there is nothing to leave
  out; **The task's size.** below tells it.
- Exit 1: files are picked. What follows depends on `mode`, as above.
- Exit 2 of `plan` does not stop the commit: go on to it with `X` as it is, and report `task_size_failed`
  (`{reason}`, what it printed on stderr) in the final report.

What `plan` printed on stderr at exit 0 or 1 is passed on to the owner as is.

To keep picked files on this disk only, run
`<core root>/scripts/task-size.sh hold <task dir> '<path>'…` with the `tracked=no` ones, all in one call, and not at
all when there are none: it writes them into the task's `.gitignore`, so the next run does not pick them again. Exit 2
of `hold` does not stop the commit: the final report says why with key `task_size_hold_failed` (`{reason}`, its
stderr), and the next command keeps the files out of the commit all the same.

Then, whatever `hold` did, run `<core root>/scripts/task-size.sh exclude <task dir> '<path>'…` with every kept file,
`tracked=yes` or `tracked=no`, and append each line it prints to `X` as one argument in single quotes, quoted as a path
is. Take the lines as they are, and write no exclude of your own for these files: `git add` fails on a plain one when git
ignores the file or its folder. Add the plain paths to the list beside `X`. Exit 2 of `exclude` stops the commit,
since the big files would go into the history for good: announce what it printed on stderr as is.

In `auto` nothing is asked and none of the messages below is shown: keep every picked file and go on to the commit.

In `manual` nothing is committed before the answer. For each `over` line, one without a `pick` included, show key
`task_size_over` (`{root}`, `{git}` from `history`, `{add}`, `{limit}`), then a line with key `task_size_pick`
(`{path}`, `{size}` from `bytes`, `{linked}`: the text of key `task_size_pick_linked` at `linked=yes`, nothing at
`linked=no`) for each `pick` below it. `{root}` is the printed folder, and for `root=.` the name of the task's folder.
Every size is given as KB under one MB and as MB from there, 1 MB being 1 000 000 bytes. Then AUQ with key
`task_size_prompt`, one question for the whole task, an epic and its steps together:

- `task_size_option_hold`, first and with the suffix `auq_stage_recovery_recommended_suffix`: keep every picked file,
  then go on to the commit.
- `task_size_option_remove` (`{files}`, the number of `tracked=no` files, and `{linked}`, how many of those are
  `linked=yes`): a `tracked=yes` file is not deleted but left out of the commit, so give those, when there are any,
  to `exclude` as above. Run `rm -f -- '<task dir>/<path>'` for each `tracked=no` one, then run only `plan` again, with
  the same `--set` and an `--exclude` for each path in the list beside `X`; `foreign` would repeat a question
  already answered. Read its exit code as above. This option is left out when every picked file is `tracked=yes`.
- `task_size_option_commit`: go on to the commit with `X` as it is. Write that choice down nowhere: a committed file
  is in the history and is not picked again.

The owner may answer in their own words. Before any deletion such an answer asks for, say which files will be
deleted, each by its path, then delete them with the `rm -f` above, without another question; a `tracked=yes` file is
never deleted. Take the first of these that fits:

1. The answer asks to count again, the files being compressed, say. One that also names a deletion does the deletion
   first; no other file is touched. Then set `X` back to `-- . ':(exclude,glob)**/Run.json'`, empty the list beside it
   and begin again from `hide`, `foreign` and its question included.
2. The answer settles no file, a question for one: reply to it and ask the same question again.
3. The answer names a way for some files or for all. A file it does not name is kept, and so is one whose way is not
   clear from it. Files to keep, and `tracked=yes` files named for deletion, are kept as above, and files to commit
   are not excluded. After a deletion run `plan` again as `task_size_option_remove` does; a file the owner already said
   to commit needs no new answer, so when `plan` picks no other file, go on to the commit, and otherwise ask about the
   others only. Without a deletion go on to the commit.

Then the commit itself. When
`<tasks_root>/_calibration` exists, `git -C <task dir> rev-parse --show-toplevel` prints what
`git -C <tasks_root>/_calibration rev-parse --show-toplevel` prints, and
`git -C <task dir> check-ignore -q <tasks_root>/_calibration` does not match, append that folder's
absolute path to `X`: the calibration logs Done wrote go into the same commit, and nothing else
commits them. Never append the folder's old path to `X`: `task-moved.sh` committed the move, and `git add`
fails on a path git no longer knows. Then run `git -C <task dir> add -A X`, then
`git -C <task dir> commit -m '<message>' X` — one `docs` commit by `conventions/commit-messages.md`,
holding nothing else the index has; nothing changed, no commit. The direction files ride in that
commit: before the add, run `<core root>/scripts/directions.sh dir <project root>`, which prints nothing
when directions are off. When it prints a folder `D`, list its changed files with
`git -C D status --porcelain -- D`: each line is a two-letter status code, a space, then the path relative
to that repository's toplevel (`git -C D rev-parse --show-toplevel`), and for a rename the new name, the one
after `->`. When `D`'s toplevel equals the task folder's, append to `X` the absolute path of each listed
file. When it differs, and the list is not empty, announce `info_directions_uncommitted` (`{paths}`, those
files) and commit nothing there. When `D` is in no git repository, announce it with `{paths}` = `D`. An
empty list announces nothing. An epic's commit holds its step
folders: its `reset`, `task-moved.sh`, `hide`, `foreign`, `plan`, `hold` and `exclude` run on the epic's folder, which covers the
steps, and never once per step.

**The task's evidence drafts.** Once the task is finished and its documents are in git, the orchestrator
removes the drafts from the task's evidence folders: every file in `raw/` and, outside `raw/`, a log that is no
scrubbed excerpt and a screenshot not kept with `keep-image`, each only when git ignores it and
`task-size.sh hold` did not write it down. Every other file
stays, whether git holds it or not, since the documents may cite it; the one exception is
an ignored `.gitignore`, which goes once nothing is left beside or below it. The command deletes for good, so go through the
steps in this order; a step that says stop ends these steps with no `clean`, and nothing is reported unless
the step says so. **What stayed on disk only.** below has a condition of its own. `<task dir>` is the folder as the run leaves it.

1. **The setting.** `evidence_cleanup` is read from the `resolve-settings.sh json` run of Resolution, as
   `questions_dialog` is. At `done`, go on. At `keep`, stop.
2. **The last stage.** Go on only when the task's last stage is done; otherwise stop. For every profile but
   REVIEW that is a return whose `last_completed_stage` is `Done`. A REVIEW is finished, whatever stage the
   return names, only when both hold:
   - the task's folder lies in `DONE/` after the run: a REVIEW whose folder stays in `ACTIVE/` is still open;
   - its verdict, `[REVIEW_STATUS]` on line 1 of `<task dir>/Review.md`, is `APPROVED`: a REVIEW that
     already lay in `DONE/` and got `CHANGES_REQUESTED` again is still open.

   An epic's step dispatched as a run of its own is cleaned after its own Done, and the epic after its own,
   its steps included: `<task dir>` is then the epic's folder.
3. **A folder no commit takes.** When the folder is outside git or ignored, the case
   `info_task_docs_uncommitted` names, stop.
4. **The commit.** Right after the commit above, go on only when the task's documents are in git: the commit
   was made, or had nothing to commit because the documents were already there. Stop when `hide` exited 2,
   when the `reset` before it failed, when `task-moved.sh` exited with anything but 0, when `foreign` stopped the commit with exit 2, when `task-size.sh exclude` exited 2, when a run
   made no commit over a `foreign blocked` line or a path in double quotes, and when the commit failed. A `git add` that failed, and a
   `git commit` that exits with any code other than 0 and 1, are a failed commit. `git commit` exits 1 both when a hook refuses the
   commit and when there is nothing to commit; tell them apart with
   `git -C <task dir> diff --cached --quiet X`, run after the commit. Exit 0 means nothing is staged, so there
   was nothing to commit: go on. Exit 1 means the documents are staged and the commit failed: stop.
5. **The command.** Run `<core root>/scripts/evidence.sh clean <task dir>`. `clean` itself leaves a step whose
   own `Task.md` says `[EVIDENCE_CLEANUP] = [keep]`.
6. **The report.** In the final report, in this order:
   - `clean` prints `cleaned files=<n> bytes=<n>` when it removed something. With `<n>` files above 0, one
     line with key `evidence_cleaned` (`{files}`, `{size}`: the bytes as KB under one MB, as MB from there).
     `cleaned files=0 bytes=<n>` is no report, since only empty folders went.
   - Exit 2: `clean` removed what it could and could not remove the rest, or failed before it started. Report
     it with key `evidence_clean_failed` (`{reason}`, what it printed on stderr), also when it printed a
     `cleaned` line first, so that both are told.
   - When `clean` exits 0 and printed something on stderr, it kept files on purpose, over a mistyped setting for
     one, and nobody else says so: report that text with `evidence_clean_failed` too.
   - When it printed nothing, on stdout or stderr, say nothing.

   A failed `clean` stops nothing: the run goes on.

**What stayed on disk only.** The documents may link to files no commit took, so the final report names them.
Whether this runs depends on one thing: the documents are in git by the test of step 4 above. Make that test
even when step 1 or step 2 stopped first, so this runs in every profile, for a REVIEW that is still open and
at `keep` too. It does not run when the commit was stopped or failed, for a folder outside git or ignored, and
when this run never came to the documents commit: a `manual` run that ended at Plan, a REVIEW that stopped
before its auto-move.
Run `<core root>/scripts/evidence.sh local <task dir>` after `clean`, or, when a step stopped before `clean`,
where `clean` would have run. For an epic, run it in one call on the epic's folder: that covers its steps.

Each line it prints is one entry, or a count of what one cause keeps on this disk. In the final report,
after the lines about `clean`, give one line for each:

| Printed line | Key |
|---|---|
| `local evidence files=<n> by=setting` | `evidence_local_setting` (`{files}`) |
| `local evidence files=<n> by=<rule>` | `evidence_local_rule` (`{files}`, `{rule}`) |
| `local files=<n> by=<rule>` | `task_local_rule` (`{files}`, `{rule}`) |
| `local path=<path> by=uncommitted reason=<reason>` | `task_local_uncommitted` (`{path}`, `{reason}`) |
| `local path=<path> by=changed reason=<reason>` | `task_local_changed` (`{path}`, `{reason}`) |
| `local path=<path> by=size` | `task_size_held` (`{path}`) |
| `local path=<path> by=<rule>` | `task_local_path` (`{path}`, `{rule}`) |

A path and a rule may hold spaces and `=`, so do not split a line at spaces. A line that begins with
`local path=` and ends in ` by=uncommitted reason=<reason>`, where `<reason>` is one word, takes
`task_local_uncommitted`, and one that ends in ` by=changed reason=<reason>` takes `task_local_changed`:
` reason=` is the last field of both, and the path is everything between `local path=` and
that ending. One that ends in ` by=size` takes `task_size_held`, its path read the same way. In every
other line the first ` by=` separates the count or the path from the cause, and `{rule}` is everything after it. A path or a rule in double quotes is shown as printed, quotes included. `{reason}` is the text of key `local_reason_<reason>`:
`local_reason_unmarked`, `local_reason_secret`, `local_reason_unlisted`, `local_reason_changed` or
`local_reason_other`.

Two kinds of file the size check of this run left out need more than the table. A `by=uncommitted` line whose path is
one of them, `hold` having failed or a deeper `.gitignore` showing it to git, takes `task_size_held` instead: the
size, not `{reason}`, kept it out. For each `tracked=yes` file left out, add a line with key
`task_size_held_changed` (`{path}`), whatever `local` printed. Both belong to this paragraph, which does not run
without the documents in git: when the commit was stopped or failed no such line is given.

When it printed nothing, give no line of the table. Exit 2 is reported with what it printed on stderr, as is, and stops
nothing: the run goes on.

**The task's size.** The final report says in every run that came to the documents commit how much the task takes,
whatever became of that commit: at `keep`, for a folder outside git or ignored, and when the commit was stopped or
failed too. A run that never came to it, as the paragraph above says, does not say the size. Run
`<core root>/scripts/task-size.sh report <task dir>` after `clean` and `local`, or where they would have run when one
or both did not, so that drafts already removed are not counted. For each key of `task_size`, `git` and `disk`, whose
`sources["task_size.<key>"]` in the output of Resolution is `run`, add `--set task_size.<key>=<value>`, as for `plan`.
For an epic, run it in one call on the epic's folder: it measures each step on its own.

After the lines of the two paragraphs above, give in the final report, in the order printed:

| Printed line | Key |
|---|---|
| `size disk=<bytes> git=<bytes>` | `task_size_line` (`{disk}`, `{git}`), in every report, over a limit or not |
| `size disk=<bytes> git=none` | `task_size_line_no_git` (`{disk}`) |
| `git-over root=<folder> git=<bytes> limit=<bytes>` | `task_size_git_over` (`{root}`, `{git}`, `{limit}`) |
| `disk-over root=<folder> disk=<bytes> limit=<bytes>` | `task_size_disk_over` (`{root}`, `{disk}`, `{limit}`) |
| `big bytes=<n> git=<yes\|no> linked=<yes\|no> path=<path>` | `task_size_big` (`{path}`, `{size}`) |
| `free files=<n> bytes=<n>` and the `free path=<path>` lines after it | one `task_size_free` (`{files}`, `{size}`, `{paths}`) |

`{paths}` is the printed paths, each in backticks, joined with `, `, and `, …` after the last when `{files}` is more
than their number. `{root}`, the sizes and a path are written as in the question above, and a path in double quotes as
printed. The report only names files: delete none of them.

What it printed on stderr at exit 0 is passed on as is, unless `plan` said the same in this run. Exit 2 stops nothing:
give the lines it did print, by the table, then `task_size_failed` (`{reason}`, its stderr). A
`task_size_failed` of `plan` and a `task_size_hold_failed` stand here too, and a reason `plan` and `report` both gave
is told once.

## Routing

The orchestrator does not activate on every user request — light commands bypass it. Order of checks (first match wins):

1. **Project initialization** — "create project" / "initialize" → answer with key `routing_project_init` and stop. Orchestrator does not run. The trigger is what the user asked for, never the shape of the repository: which files make a project is a platform's knowledge, and routing precedes Resolution — no config, no manifest and no `agents` map yet, possibly no platform installed at all. That is also why the string points at the platform's `init` entry point in general terms rather than naming an agent it cannot resolve. An unconfigured project that reaches task work instead is caught at the head of check 4, which points at the same entry point.
2. **Task management** — "create task" / "new task" / "ft" / "create sub-task for N" → skill `task-new`. "Move task" / "to DONE" / "step N of epic M to <STATUS>" → skill `task-move`. Orchestrator does not run.
3. **Micro-edit** — "fix" / "rename" / "change" + ≤2 files with no interface changes → execute directly with a quick build check. Orchestrator does not run.
4. **Otherwise** — this is task work. The orchestrator runs:
   - Is there a project config (`SPINE.md`, or the pre-multi-runtime name)? No → answer with key `error_no_project_config` and stop. This precedes every question of the Resolution Algorithm on purpose: with no config there is no `## Platform`, so no manifest and no `agents` map, and nothing this branch resolves could be dispatched — asking about stack axes first would spend the user's answers on a dispatch that cannot happen. `error_no_platform_manifest` at step 5.8 is the neighbouring case, a config that exists but names no usable platform.
   - Is there a `Task.md` for `task_id`? Yes → read `[TASK_TYPE]`, `[WORKFLOW_MODE]` (if present), `## 4. [Stack]` (if present), `[STATUS]` (for steps).
   - No → Resolution step 1 stops with `error_task_not_found`. A task id with no task is more likely a typo or the wrong project than a request to create one, and check 4 never creates it: creating a task is check 2's, on an explicit request.
   - Determine the profile from `[TASK_TYPE]` (see Dispatch).
   - Confirmation/skip is governed in Resolution Algorithm, step 6 (single source of truth).
   - **Driver pre-flight.** Run this only when `drive_app` does not resolve to `off` **and** the
     resolved stage range includes Validation — or, for RESEARCH with `research_experiment=on`
     (read as the Outbound Contract's `research_experiment` paragraph says), the Research stage,
     whose experiment drives the app (`skills/workflow-research/SKILL.md` § 2c). On a run that
     reaches neither, or one told not to drive, skip it and warn of nothing; the driver's manifest is
     then read only for its `## Daemons` block (**Stage leftovers.**). Take `driver`
     from the same `resolve-settings.sh json <task dir>` call Resolution Algorithm step 3 already
     made, rather than reading `Task.md` or the project config directly a second time — then resolve
     it against the platform manifest's `## Driver → default`. A value of `auto` falls through to
     that default; an explicit `—` is the project choosing none, and ends the chain there. On `—`,
     say nothing: no driver is a supported configuration, not a problem. Otherwise invoke
     `<driver>:manifest`. If it does not resolve, report with key
     `warn_driver_plugin_missing`. If it resolves, read the `namespace` row of its `## Driver`
     block — it lists one or more prefixes — and look for a tool named `mcp__<prefix>__*` for each
     in turn. The first prefix with tools present is the one this session uses. If none of them
     has any, report with key `warn_driver_server_missing`, substituting the full list into
     `{namespaces}`. **Both are warnings, not stops** —
     the run proceeds, the build and the tests still produce their evidence, and the validator
     defers the UI checks to a human on its own — or the experiment writes the steps it could not
     drive as a protocol for a person. The warning exists so that this is learned before the
     implementing stage, or the experiment, rather than after it.

## State Detection

The source of truth is `Plan.md`, its progress table with the icons of `conventions/status-icons.md`.

Legend: `⚪` = todo (planned), `🔵` = in progress, `✅` = done, `⏸️` = paused, `⛔` = blocked, `⏭️` = skipped.

State Detection is **profile-aware** and **purely file-existence driven** — the orchestrator never parses inline content of `Task.md`. Per-profile mapping from filesystem markers in the task folder to a `start_stage`:

| Profile | `Plan.md` exists | `Review.md` exists | `Research.md` exists | `Reproduce.md` exists | None of the above |
|---|---|---|---|---|---|
| FEATURE | first `⚪` phase | n/a | `Plan` | n/a | `Research` |
| EPIC | first `⚪` phase | n/a | `Plan` | n/a | `Research` |
| BUG | first `⚪` phase | n/a | `Plan` | `Diagnose` | `Reproduce` |
| REFACTOR | first `⚪` phase | n/a | `Plan` | n/a | `Analyze` |
| TEST | first `⚪` phase | n/a | `Plan` | n/a | `Analyze` |
| QUICK | first phase neither `✅` nor `⏭️` | n/a | n/a | n/a | `Edit` |
| REVIEW | n/a | n/a | n/a | n/a | `Review` (single-stage profile) |
| RESEARCH | n/a | `Done` | `Review` (if `need_review=true`) else `Done` | n/a | `Research` |

Algorithm:

1. Task folder is in `<tasks_root>/DONE/` OR `Done.md` exists and `bash "<core root>/scripts/restart-task.sh" reopened <task dir>` does not print `true` → the task has been finished once. `true` means a changed decision sent the task back to Plan and its new Done has not run yet: outside `DONE/` this item does not fire, and the items below pick the stage. **An epic's step** is judged by its own `Done.md`, wherever the epic lies: a path inside a finished epic does not count as `DONE/`, so a step with the mark, or with no `Done.md`, as an interrupted restart leaves it, goes to the items below. A REVIEW step, which writes no `Done.md`, is still finished once its epic lies in `DONE/`. For every profile, first run `bash "<core root>/scripts/lint-walkthrough.sh" --stale <task dir>`: exit 1 means a record of the task was committed after its `Walkthrough.md` — the owner's pass of the manual checks, a decision, outside any run — so announce `warn_walkthrough_stale` with `{path}` the task folder and `{files}` the records its lines name, comma-separated, and go on; exit 0 and exit 2 add nothing. For FEATURE, BUG, REFACTOR, TEST and QUICK, first run `bash "<core root>/scripts/task-ranges.sh" ranges <task dir> --since done`:
   - every repository at 0 commits → finished: AUQ to confirm a full restart (=`action=restart-full`), reopen (move back into `ACTIVE/`; an epic's step stays in the epic and gets the mark instead, `bash "<core root>/scripts/restart-task.sh" reopen <task dir>`, and a REVIEW step, with no `Done.md` to mark, is not offered it), or exit;
   - any repository with commits after its `[DONE_COMMIT]` (a marker is read wherever it stands in `Done.md`, the first match per repository) → AUQ using key `auq_catch_up_question` with `{counts}` (repository: commits, one per line), `catch-up` first (key `auq_catch_up_option`, =`action=catch-up`), then the three options above;
   - otherwise, a repository `unknown` because `Done.md` predates the record → the same AUQ with the three options above first and `catch-up` last, the option carrying `warn_catch_up_whole_task`.
   - exit 2 is a stop: report the script's stderr.
   Other profiles: finished, the three options above.
2. Walk the columns of the row matching the current profile **left to right**; the first match determines `start_stage`. For BUG specifically: `Plan.md` wins over `Research.md`, which wins over `Reproduce.md`.
3. `Plan.md` exists but its progress table is missing or unparseable → consider stage `Plan` complete; start at the next stage in the profile's sequence (FEATURE/EPIC: `Execute`; BUG: `Fix`; REFACTOR: `Refactor`; TEST: `Write`; QUICK: `Edit`, which finishes an existing `Plan.md` rather than writing one); for REVIEW (no next stage), ask explicitly via AUQ. RESEARCH has no Plan stage at all — this branch is unreachable for RESEARCH. Add a warning to the user.
4. → references/epic.md, **EPIC after its steps**
5. **Inline-content note.** If `Task.md` carries embedded reproduce/research/analyze material but no artifact files exist in the task folder, State Detection still picks the first stage of the profile (per the rightmost column of the table); for BUG that stage checks a root cause `Task.md` names at file:line rather than rediscovering it. The user can override via the `confirm_dispatch` picker (Resolution Algorithm step 6) or by passing `--from <stage>`.
6. **A paused fix round.** FEATURE, BUG, REFACTOR, TEST and QUICK, checked before item 1 — a fix round after Done leaves commits after `[DONE_COMMIT]`, and item 1 would offer a catch-up that runs Validation —: when `Review.md` is in the task folder and the task has a last `R<n>` row at `⏸️` in its `Plan.md` progress table with an unticked finding item in that row's `Review fixes <n>` section that carries no line that starts with `→` or `⏭️` — a fix round that left findings unfixed, on which the owner has not decided yet; the verification checkboxes of the section never count — `continue` does not walk the table, whose "first `⚪` phase" would skip to Validation. It shows **The fix choice.** again (Gating → **After Review fixes: findings left.**), the findings being that row's unticked finding items with no such line in its detail section. With no `Review.md` this item does not fire: an interrupted restart from Validation or Review has moved the file away, and the choice needs it. The findings are then settled by `references/restart.md`, **A paused round before a new Review.** `continue` then walks the table, where a `⏸️` `R<n>` row is no phase to run, for QUICK too, and starts at Validation, from which the range goes on to Review.
7. **A stop after a round with no code.** FEATURE, BUG, REFACTOR, TEST and QUICK, checked before item 1 as item 6 is — a round that touched no code leaves no commit after `[DONE_COMMIT]`, and item 1 would call a task that has been through Done finished —: when the last `R<n>` row of the `Plan.md` progress table is `✅`; `## After review fixes` in `Validation.md` holds a line `R<n>:` for that `n`; `bash "<core root>/scripts/task-ranges.sh" untouched <task dir>` prints `none`; no unticked item in any `Review fixes <n>` section of `Plan.md` carries a line `→ Validation` — `bash "<core root>/scripts/fix-choice.sh" pending <task dir>/Plan.md` prints `false`, and a finding left to Validation, of this round or an earlier one, never lets it be skipped; line 1 of `Review.md` is `[REVIEW_STATUS] = APPROVED`; the progress table holds no other phase than a `✅` or `⏭️` one — a decision changed after the round adds one, and it has yet to run —; and there is no `Done.md`, or its `[REVIEW_FIXES]` is below `n` — `continue` announces `info_round_no_code` with `{n}` and `{skipped}`, Validation and Review, then shows `stage_done_prompt` again (Gating → **After Review fixes: no code.**), so the owner, who waits for Validation, learns the next stage is Done, `{stage}` being the round's code stage with its phase `Review fixes <n>`, and its continue dispatching Done with `round_code` `none`, what `untouched` printed. Any of these false → the items above decide as they would. After `CHANGES_REQUESTED` this item does not fire: the files cannot say whether Review already ran after the round, and `continue` walks the table to Validation, the cautious path.
8. **A round whose Validation failed.** FEATURE, BUG, REFACTOR, TEST and QUICK, checked before item 1 as item 6 is — the round's commit stands after `[DONE_COMMIT]` when the task has been through Done, and item 1 would offer a catch-up —: when the last `R<n>` row of the `Plan.md` progress table is at `⏸️`, line 1 of `Validation.md` is `[VALIDATION_STATUS] = FAILED`, its `## Verdict` holds no line that starts with `**Went past:**`, which says the owner has gone on past that stop, and every finding item of that row's `Review fixes <n>` section is ticked or already carries a line that starts with `→` or `⏭️` — the mark a go-on of an earlier stop gave a finding the owner decided on; the verification checkboxes of the section count for neither this item nor item 6 — a round whose own commit failed Validation, stopped at Gating → **After Validation: a fix round did not pass.** by its Stop option; the items tell it from item 6, whose `⏸️` comes from findings left unticked with no decision — `continue` does not walk the table, whose "first `⚪` phase" would skip to Validation. It shows that stop again: `round_validation_failed_info` with `{n}` the row's number and `{failures}` read from `Validation.md`, then the window of that stop. A session that ended while the window was open left the row at `✅`, and this item does not show it again: the owner asks for the redo or the revert in words, and `continue` walks the table. Where the owner can repeat that Validation, item 11 goes first and shows the window, whatever the row's icon.

9. **A folded stage is never picked.** When the stage items 2 to 5 pick is folded (**Folded stages** below), `start_stage` is the stage after it: at `lite` a BUG task whose `Reproduce.md` carries `## Diagnosis` starts at `Plan`, and a FEATURE, REFACTOR or TEST task with none of the files above starts at `Plan`.
10. **An answer the plan does not hold.** FEATURE, BUG, REFACTOR, TEST and EPIC, checked before every other item, item 1 for a finished task and items 6 to 8 and 11 included: when `<core root>/scripts/open-questions.sh waits <task dir>/Plan.md` prints a `replan`, `continue`, or a `run` that names no stage, picks the profile's code stage, whatever the table says. Resolution step 6.5 sends the run to Plan from there. With no `Plan.md` this item does not fire and the script is not run.
11. **A failed Validation the owner can repeat.** FEATURE, BUG, REFACTOR, TEST and QUICK, in `manual`, checked before item 1 and before item 8, and passed over while item 6 holds, since its stop is the later one. `continue`, or a `run` that names no stage, shows the window of that Validation again and dispatches nothing by itself, when all of these hold:
    - line 1 of `Validation.md` is `[VALIDATION_STATUS] = FAILED`, and the file has `[FAILED_COMMIT]` lines, which only a Validation the owner can repeat writes, and something to agree to: an `ask` row of `## Known inside the task` or a `**Rerun with:**` line;
    - `bash "<core root>/scripts/task-ranges.sh" ranges <task dir> --since failed` gives every repository as `ok` with 0 commits: the code is still the one that failed;
    - the `Plan.md` progress table holds no phase that has yet to run: every row is `✅` or `⏭️`, a `⏸️` of the last `R<n>` row aside;
    - the owner has not gone past it: `## Verdict` holds no line that starts with `**Went past:**` (**After Validation: the owner can agree and repeat.**). A `Done.md` says nothing here: a Validation typed again on a finished task brings the window too.

    When the last row of the table is `R<n>` and there is no `Done.md`, or its `[REVIEW_FIXES]` is below `n`, the window is the one of **After Validation: a fix round did not pass.** with that `n`; otherwise, a round Done has already closed included, it is `stage_done_prompt`, `{stage}` being Validation. On a finished task the window also comes before the menu of item 1, on every `continue`, until the owner goes past it or repeats. Its first option comes from **After Validation: the owner can agree and repeat.**, which reads what it needs from `Validation.md`. So the window also comes back after an `auto` run that ended at the failed Validation, and after a session closed with the window open. Exit 2 from either call is a stop: report the script's stderr.

**Folded stages.** At `lite` a profile's investigating stage gets no agent of its own: the workflow writes what it would have found into a neighbour's artifact (`conventions/task-scale.md`), and a dispatch of it alone does nothing but return a note. A stage is folded when:

| Profile | Stage | Folded when |
|---|---|---|
| BUG | `Diagnose` | `scale` is `lite` and `Reproduce.md` has a line `## Diagnosis` — a Reproduce that raised the scale leaves that section out, and `Diagnose` then runs |
| FEATURE | `Research` | `scale` is `lite` |
| REFACTOR | `Analyze` | `scale` is `lite` |
| TEST | `Analyze` | `scale` is `lite` |

`scale` is the value the step 3 call resolved. A path the orchestrator chooses passes over a folded stage: State Detection (item 9), the next stage of `stage_done_prompt` in `manual` (Gating), the stages the picker offers (`stage_picker_options`) and the start after the `lite` offer is taken (Resolution Algorithm step 6). A folded stage the owner names — `--from`, `redo`, `only` — is dispatched as named, and its run returns the note. In `auto` nothing changes: the folded stage passes inside the one run of the range, with no stop.

**Invariant:** `start_stage` produced by State Detection is always a member of the target profile's stage list. Defense-in-depth validation runs in Resolution Algorithm step 5.5 regardless.

**De-sync:**
- `Task.md` is newer than `Plan.md` → warn that the task description may have changed after planning; suggest `redo Plan`.
- Git contains commits touching task files without checkbox updates in `Plan.md` → warn about the desync; do not block, but flag it in the outbound contract.

## Resolution Algorithm

```
1. Validate & find task folder:
   • If task_id is not provided → error using key `error_no_task_id` and stop.
   • Otherwise — one call, with the task_id or the path the request gave:
       bash "<core root>/scripts/task-dir.sh" <task_id or path> --from <the session's folder>
     It looks in the task root the nearest project config at or above the session's folder names — a folder named
     <task_id> or <task_id>-* at the top or in a status folder, and a step's <step_id>, <step_id>.step or
     <step_id>-*.step at any depth — and turns a path into its spelling through the task root, the physical path
     behind a link on the way to the task root included. A path must name a folder that holds a Task.md: the task root itself or a
     status folder is exit 2.
   • An epic's step — an epic's push dispatch, or a `pending_steps` entry — comes with its task_dir: pass that
     path, never the bare step_id. Every epic has a 2.step, and by name alone the second epic makes it ambiguous.
   • The path it prints is task_dir for every later step, the Outbound Contract and Run.json — never a path the
     request spelled another way: the config is found along task_dir, and a task repository behind a link on the way to the task
     root has none above its physical path.
   ↓ exit 3 → error using key `error_task_not_found`: `{task_id}`, `{tasks}` = the session's task root
   ↓ exit 4 → error using key `error_task_ambiguous`: `{task_id}`, `{matches}` = the lines it printed
   ↓ exit 5 → error using key `error_task_outside_tasks`: `{path}` as given, `{tasks}` = the session's task root
   ↓ exit 2 → report the script's own stderr
   ↓ any non-zero exit is a stop: dispatch nothing

1.5. The task the owner typed — Method A only:
   • typed_task := the task_id or path a message the owner typed in this session gave, the last such message,
     resolved by task-dir.sh again at every check, never a path kept from before: the folder may have moved
     since (a reopen, REVIEW's auto-move, a `task-move`). A message that names no task ("go on", "yes") keeps
     the one before it. No typed message of the session gave one → typed_task is none, and the check fails.
     An AUQ answer, its "Other" text included, is not a typed message: the agent never hears it. A task the
     orchestrator took up itself — on its own initiative, from a task's prose, from a dependency, from an
     AUQ answer — never becomes typed_task.
   • checked when the dispatch will be Method A: `Workflow` is callable now (Dispatch → **Choosing the path.**)
     and the profile has a Method A script in the Dispatch table — every profile has one today, so a Task.md
     without [TASK_TYPE] is checked too. `manual` and `auto` alike, before step 2 and before any AUQ.
   • passes when task_dir equals typed_task or lies inside it — task_dir starts with "<typed_task>/". So an
     epic's steps pass, a `pending_steps` entry or a push dispatch, and a yes to `confirm_step_dispatch`
     changes no task. Both are paths task-dir.sh printed; nothing else is compared.
   ↓ fails → announce `dispatch_task_not_typed`, or `dispatch_task_not_named` when typed_task is none:
     `{task_id}` = this task and `{typed}` = typed_task, each as the folder name task-dir.sh printed
     (`<epic folder>/<step folder>` for a step), `{command}` = the command to type, keeping the action
     (`run 218`, `continue 218`) and in the language the owner writes in; dispatch nothing, write no Run.json,
     end the turn. The typed command passes this step like any other.
   # Method B has no step 1.5: its stages run in the main context, which sees the whole conversation, so a
   # task picked in an AUQ is the owner's own choice there. Do not add the check to it.

1.6. Unmet dependencies — Method A and Method B:
   • checked only at the task's first run: the task folder holds no stage artifact — the list of step 6's
     suggest_lite condition. No condition on the action: `run` or `continue` of an empty folder is a first
     run; a `restart-full` of a task that already ran is not, its artifacts are still there, or in `_archive/`. Once a task has
     run, the owner has decided, and no later action asks again.
   • checked only for the task the owner named, never for an entry of an epic's `pending_steps` or a push
     dispatch of a step: those run in the epic's order, and a stop there would end the epic's walk.
   • one call: bash "<core root>/scripts/task-depends.sh" <task_dir>
     It reads the folder's own [DEPENDS] — an epic's, not its steps' — directions on or off. Only DONE meets one.
   ↓ exit 0 → nothing
   ↓ exit 2 → report the script's own stderr; dispatch nothing
   ↓ exit 1 → unmet_deps := its lines; {deps} := one line per item, by key:
       `depends_line_open` — a status and an argument: `{ref}`, `{status}`, `{command}` = the run command for
         the argument in the language the owner writes in (`run 218-dep`), as step 1.5's `{command}`;
       `depends_line_closed` — UNABLE_FIX or SKIPPED, no argument: `{ref}`, `{status}`;
       `depends_line_missing` — `{ref}`.
     What happens next waits for `mode`: right after step 3.
   • The orchestrator never dispatches a dependency and never offers one as an AUQ option: that is a
     change of task, which reaches the agent only typed (step 1.5).

1.7. A way that could not be run — Method A and Method B, whatever the action:
   • when `Validation.md` holds `**Could not run:**` lines that this session has not handled yet, the script
     call and the announcement of Gating → **A way that could not be run.** come here: before State
     Detection, before any backup, `references/restart.md`'s included, and before the first dispatch.
     Only the withdrawal: the request then goes on as the owner asked for it.

2. Resolve TASK_TYPE → profile
   • Read Task.md, extract the [TASK_TYPE] field
   ↓ if missing → AUQ using key `fallback_profile_question`
   ↓ profile = workflow-<TASK_TYPE.lower()>

3. Resolve the settings — one call, every field:
     bash "<core root>/scripts/resolve-settings.sh" json <task dir> --runtime <runtime> [--set <field>=<value> ...]
   • `--runtime` names the host this skill runs in — `<runtime>` per the Runtime paragraph above — and selects
     the model and effort vocabulary in `runtimes/<id>.json` (`conventions/task-settings.md` →
     Runtime). It is stated, never inferred from the environment.
   • one --set per run_settings entry, from the request or from Run.json (The run's own words)
   • mode_override (NL: "automatically" / "step-by-step") wins over the `mode` field
   • progress_override (NL: "quietly" / "with live indication") wins over the `progress` field
   ↓ every other field is the value the script printed; do not re-derive one by reading a file
   ↓ a non-zero exit is a stop, not a default: report the script's own stderr and dispatch
     nothing. `docs-route.sh` and `lint-step-anchors.sh` end their own runs at exit 2 for the
     same reason, and a run that guessed a setting here would carry the guess into every stage.

   An unrecognized `progress` value resolves to "normal" without an error: the opening block names
   the resolved `Progress` value, so a typo shows up as a mismatch with the file rather than as
   silence. Every other value the script could not take at face value reaches this call on
   stderr; which key announces which line is in **Progress reporting**.

   When step 1.6 left unmet_deps, the mode decides — here, before step 5.6 records anything:
   • `auto` → announce `dispatch_depends_unmet_stop`: `{task_id}`, `{deps}`, `{command}` = the command that
     runs this task step-by-step anyway (`run 226 step-by-step`, mode_override): dispatch nothing, write no
     Run.json, end the turn.
   • `manual` → keep unmet_deps for step 6.

3.5. The standing preference — after step 3, before the first dispatch, in every run:
   • compare the settings step 3 printed with what the orchestrator knows outside this run's typed
     text: the host's memory (in Claude Code, Claude's memory), an earlier conversation
   • a field gets a window only when all three hold:
       – the preference is standing, a rule for later runs and not a one-off request, and it names
         the behaviour of one field of the `conventions/task-settings.md` table that a `Task.md` can set;
       – that field resolved to another value;
       – its entry in step 3's `sources` is not `run`: a field this run set itself asks nothing.
   ↓ a vague recollection that names no field's behaviour gives no window
   • a write is offered only into a file that is the field's source or ranks above it, in the
     chain run → `Task.md` → the epic's `Task.md` → the project config → default: a file ranked
     below the source would leave the field as it resolved, and the window would come back every run.
       – `auq_standing_preference_project` — when the source is `project` or `default`;
       – `auq_standing_preference_task` — from a task, any source but `run`;
       – `auq_standing_preference_epic` in its place from an epic's `.step` folder, whose `--to task`
         writes the epic's `Task.md`: any source but `task`;
       – `auq_standing_preference_skip` — always.
   ↓ neither write option left — a step whose own `Task.md` holds the value → no window and no
     paragraph, in `manual` and `auto` alike: the owner's own file decided
   • `manual` → one AUQ per diverging field, one after another: one stop, one decision.
     The question `auq_standing_preference_question`: `{field}` — the field as `Task.md` spells it
     (`[DRIVE_APP]`, `[MODELS] reviewer`); `{value}` — the resolved value; `{source}` — its entry in
     `sources` (`project`, `task`, `epic`, `default`); `{preference}` — the value the preference names;
     `{origin}` — where it comes from, in a few words of the project's language ("Project memory").
     Options, in this order, each only where the ranking above offers it:
       1. `auq_standing_preference_project` → write it into the project config
       2. `auq_standing_preference_task` → write it into the task's `Task.md`; at an epic's step,
          `auq_standing_preference_epic` in its place → the epic's `Task.md`
          (→ references/epic.md, **The standing preference.**)
       3. `auq_standing_preference_skip` → nothing changes; the run goes on with the resolved value,
          and no line to retype is offered: an owner who wants otherwise this time says it in the command
     Picking an option is the owner's consent, as in **After Validation: failures outside the task.**
     The answer passes nothing to an agent — only the file does, and the file is source `project`,
     `task` or `epic`, never the run's words. Text in "Other": answer it and show the window again,
     writing nothing.
   ↓ options 1 and 2 write the field, option 1 with `--to project`, option 2 with `--to task`:
       bash "<core root>/scripts/resolve-settings.sh" write <task dir> --to project|task --runtime <runtime> --set <key>=<preference>
     `--runtime` as in step 3: the check takes that runtime's model and effort vocabulary.
     `<key>` is the field's name in the `resolve-settings.sh json` output (`drive_app`, `models.reviewer`),
     not its `Task.md` spelling; the value written is `{preference}`, never `{value}`.
     Before the call, look at the file the option writes — the project config, the task's `Task.md`,
     at a step the epic's — with `git status --porcelain -- <file>` in the repository that holds it.
     exit 2 → report the script's own stderr, write nothing, go on with the resolved value.
     exit 0 → the one line of stdout is the file written. It had no uncommitted changes before the
     call → commit it as a commit of its own, by `conventions/commit-messages.md`, in that repository
     (a file outside git is edited without a commit). It had some → no commit, which would take the
     owner's own edits with it: announce `info_standing_preference_uncommitted` (`{file}`) and leave
     the file as it is. Then run step 3's call, `resolve-settings.sh json`, again with the
     same arguments; everything after — the Driver pre-flight, the contract, the opening block —
     takes the new output. With the divergence written, later runs show no window for it.
   • `auto` → no window, nothing written: for each diverging field announce
     `info_standing_preference_auto` (`{field}`, `{value}`, `{source}`, `{preference}`, `{files}`) and
     go on. `{files}` names only the files the ranking above offers, two of them joined by
     `info_standing_preference_or` with a space either side: `info_standing_preference_in_project`
     where the project option is offered, `info_standing_preference_in_task` where the task option
     is, `info_standing_preference_in_epic` where the epic option is. A field the ranking offers no
     file for gets no line, as it gets no window.
   • never: a value for this run taken from memory — `run_settings` stay what the owner typed —
     and nothing is written to `Run.json`.

4. Resolve stack (per-axis; replaces the old monolithic chain):
   4.0 if stack_override is set (stack explicitly named in the request):
          stack := stack_override
          skip to step 5            # explicit override wins, like mode_override
   4.1 envelope := workflow-<profile> frontmatter `metadata.stack_axes_envelope`
                   (absent → {may: all, never: []})
   4.2 if envelope.never == all:                       # review, epic
          stack := raw read of the project config's ## Stack  # ambient info-only
          # NO chain, NO AUQ, NO stack-detect; skip to step 5
          # 4.2 is load-bearing: stack-detect returns {} here, not the ambient text
   4.3 scope := task file scope
               (Task.md ## 1. [Files] | fallback: plan's affected paths)
   4.4 {needed, resolved, unresolved} :=
          Skill stack-detect (task_files=scope, envelope=envelope, task_id=task_id)
       # Called on every dispatch that reaches 4.4, configured project or not.
       # Reading ## Stack yourself is no substitute: it skips Task.md's
       # ## 4. [Stack], the ## Modules override, the path heuristics that
       # pick `needed`, and the `unresolved` list 4.4a and 4.5 act on.
       # stack-detect owns the manifest's ## Heuristics + the per-axis chain.
       # Path matching is free; it opens a file only for an axis the chain
       # left unresolved — that saves file reads, never the call itself
   4.4a if scope is empty (## 1. [Files] absent, blank, or comment-only
        AND no fallback affected paths):
          # defer: do NOT AUQ even for partially-unresolved axes — files
          # unknown yet (early Research/Reproduce/Analyze). Asking now would
          # cache a guessed axis into ## 4. [Stack] and poison later stages.
          stack := concatenated string of `resolved` (project-config hits only)
          note `unresolved` as deferred (informational, passed to workflow-*)
          skip 4.5 and 4.6; proceed to step 5
          # re-resolved automatically on a later stage dispatch once Diagnose/
          # Plan populates [Files] or the plan's affected paths exist
   4.5 for axis in unresolved:
          AUQ using locale key `auq_axis_<axis>_question`
              ↓ no such key (an axis beyond the six core names) →
                `auq_axis_generic_question`, placeholder `{axis}`
              options := the manifest's ## Axes values for axis
          resolved[axis] := user choice
       (multiple unresolved → group into one multi-question AUQ form)
   4.6 cache: upsert Task.md → ## 4. [Stack] with resolved values
              (AUQ becomes a one-time event per task)
   4.7 stack := concatenated string of resolved values "v1+v2+v3"
              (axes not in `needed` / still absent are omitted)
              # a catalog value may itself contain "+", so this string is display and
              # agent context only — never split it back into axes

5. Resolve start_stage (depends on action):
   action=run, stage_target=null  → state-detection: first unfinished stage
   action=run, stage_target=X     → start at X (--from), do not touch previous stages
   action=continue                → state-detection (same as run without stage)
   action=redo, stage_target=X    → start at X, re-execute ONLY this stage
   action=restart, stage_target=X → start at X, re-execute X and all subsequent stages
   action=restart-full            → start at the profile's first stage, re-execute all
   action=catch-up                → start at Validation, forward (Validation → Review → Done)
                                    ↓ no Done.md → error using key `error_catch_up_not_done` with `{task_id}`, dispatch nothing
   action=fix-review              → start at the code-changing stage (Fix / Execute / Refactor / Write / Edit), forward
                                    ↓ checked on the round's dispatch, before its code stage — a go-on of
                                      **After Review fixes: findings left.** does not re-check it:
                                      no Review.md, or its first line is neither `CHANGES_REQUESTED` nor `APPROVED`, or it is `APPROVED` and `Review.md` lists no finding
                                      → error using key `error_fix_review_nothing` with `{task_id}`, dispatch nothing

5.5. Validate start_stage against profile.stages:
   • profile_stages := ordered stage list of the target profile (canonical source: workflow-<profile> SKILL.md heading)
   • if start_stage ∈ profile_stages → continue
   • else (defense-in-depth — covers bugs in State Detection, user typos in `--from`, future code paths):
       if mode == manual:
           recommended := the stage State Detection (Section "State Detection") would have picked
           if recommended ∉ profile_stages:                                # State Detection itself was buggy
               recommended := profile_stages[0]                            # safe fallback to profile's first stage
           options := stage_picker_options(recommended, profile_stages)   ↓ see helper below
           AUQ using key `auq_stage_recovery_question`
              placeholders: `{profile}`, `{invalid_stage}`, `{profile_stages_list}`
              options: `options` (rendered with recommended-suffix on `recommended`)
           → user picks stage S → start_stage := S, continue
           → user picks Cancel → return {status: cancelled, reason: status_cancelled_user_no}
       if mode == auto:
           return {status: error, reason: error_stage_not_in_profile,
                   notes: locale `error_stage_not_in_profile` with placeholders filled}

5.6. Record the base, pick the review base and compute the validation ranges; read the prior verdict
     (FEATURE, BUG, REFACTOR, TEST, QUICK only; every other profile gets review_since="",
     validation_ranges={}, prior_review_status="", round_code="", redo_after_validation="", resume_after_gate="", validation_pending=false and no Base.md). It runs at every dispatch, so a
     Review dispatched on its own (manual) gets a review_since picked afresh, and counts its ranges
     itself after the commits the earlier stages made:
   • the range includes the profile's code-changing stage (Execute / Fix / Refactor / Write / Edit),
     and bash "<core root>/scripts/restart-task.sh" landed <task dir> prints `false`
       → bash "<core root>/scripts/task-ranges.sh" record <task dir>      # writes Base.md once
     # `true`: a phase already landed, by Plan.md or by a plan in _archive/. Today's tip is not the
     # task's start, so the base fallback decides
     # restart, restart-full and redo: this bullet runs after the owner's yes and before a document is
     # archived or the plan is reset, the bullets below after it (references/restart.md, **The Plan of a restart.**)
     # a dispatch step 6.5 checks records only once 6.5 lets it go: a cancel there must not leave the
     # task's range starting at an old commit
   • the range includes Review, or action=catch-up:
       review_since := bash "<core root>/scripts/task-ranges.sh" since <task dir> --action <action>
       ↓ action=catch-up:
           bash "<core root>/scripts/task-ranges.sh" ranges <task dir> --since done
           → every repository ok at 0 commits → announce `info_catch_up_nothing` with `{task_id}`
             and stop, dispatch nothing
   • otherwise review_since := ""
     # Review counts its own ranges, as its first step, from review_since (conventions/task-ranges.md):
     # a count taken here, before a stage that changes code has committed, says nothing about what
     # Review reads. review_since comes from `since` on every dispatch, never from the previous contract.
   • the range includes Validation, or action=catch-up:
       task  := bash "<core root>/scripts/task-ranges.sh" ranges <task dir> --since base
       rerun := bash "<core root>/scripts/task-ranges.sh" ranges <task dir> --since validated
                ↓ null when action is restart or restart-full, or action=redo with
                  stage_target=Validation (a redo runs every module no carried run covers),
                  or any repository came back rewritten or unknown
       validation_ranges := {task, rerun}
   • otherwise validation_ranges := {}
   • action=fix-review:
       prior_review_status := the value of [REVIEW_STATUS] on line 1 of <task dir>/Review.md,
                              "" when there is no Review.md or line 1 holds no [REVIEW_STATUS]
     # read before the round runs: the round never rewrites Review.md, and the workflow decides
     # from it whether Review is skipped after a round with no code
   • otherwise prior_review_status := ""
   • validation_pending := bash "<core root>/scripts/fix-choice.sh" pending <task dir>/Plan.md
     # true while an unticked item in any `Review fixes <n>` section of Plan.md carries a line
     # `→ Validation`: a check the next Validation owes, which no round without code skips.
     # false with no Plan.md. Read after the Plan.md edits of Gating, so a go-on counts its own lines.
   • round_code := the round's round_code, verbatim, on a dispatch that follows the no-code decision
                   of Gating → **After Review fixes: no code.**; "" on every other dispatch,
                   a redo of Validation included
   • redo_after_validation := the archive_paths entry for Validation.md on the redo dispatch of
                              Gating → **After Validation: a fix round did not pass.** (its redo option, or a
                              typed redo of phase R<n> while State Detection item 8 or 11 holds for it);
     otherwise redo_after_validation := ""
   • resume_after_gate := the text of the gate the owner just allowed, on the re-dispatch of a fix round
                          whose code stage returned `gate_needed` (Gating → **After a stage:
                          `gate_needed`.**); otherwise resume_after_gate := ""
   ↓ exit 2 from any call above is a stop, as for resolve-settings.sh: report its stderr, dispatch nothing

5.7. Read the verdict for Done — FEATURE, BUG, REFACTOR, TEST, QUICK and RESEARCH (every other profile gets
     done_review_status="", close_unresolved=false, close_unresolved_ids=[], review_rework="" and review_done_only=false). It runs at every
     dispatch, so it covers each way into a Done that starts the range: a `continue`, a typed "only Done" or
     "from Done", a `redo` of Done, the continue to Done after a fix round with no code, a catch-up, and a
     pending step of an epic that is dispatched at Done (its `<task dir>` is the step's folder):
   • start_stage == Done:
       if <task dir>/Review.md does not exist:
           done_review_status := "none"      # a run with need_review=false, or Review never ran
       else:
           done_review_status := the value of [REVIEW_STATUS] on line 1 of <task dir>/Review.md
           if line 1 holds no [REVIEW_STATUS], or a value other than APPROVED, CHANGES_REQUESTED or DISCUSSION →
               error using key `error_review_status_missing` with `{task_id}` and `{path}` := that
               file, and stop, dispatch nothing        # a file that exists is a review: never `none`
   • otherwise done_review_status := ""     # Review and Done in one range keep only the gate after Review
   • the other fields of the guard take their defaults on every dispatch here: close_unresolved := false,
     close_unresolved_ids := [], review_rework := "" and review_done_only := false. Only Gating sets them
     otherwise: `close_unresolved` and `close_unresolved_ids` on the dispatch of a close option,
     `review_rework` on the RESEARCH resolve dispatch, and `review_done_only` := true on the go-on of a
     done-only stop: `auto`'s go-on after `info_fix_done_only`, and the go-on of a stop shown as the
     `APPROVED` stop because Done closes its every Critical and Major finding — the `manual` stop after
     Review, or a refused Done's window in either mode (Gating → **The fix choice.**). A typed text sets none of them, save the go-on word at the typed line of a done-only stop, which is that stop's go-on.
     # read right before the dispatch: a verdict read before an earlier stage of the same Method B run
     # has rewritten Review.md is the old one. The workflow script has no access to the disk, so it
     # can only check what this step hands it (the Done guard in the workflow scripts).

5.8. Resolve agents (per-role) — the map every stage dispatches through:
   • platform := first non-empty line of ## Platform in the project config
   • load `<platform>:manifest` (the `Skill` tool in Claude Code; elsewhere per `runtimes/<runtime>.md`), read its ## Roles table
     ↓ if ## Platform is absent or empty, or the manifest skill does not load →
       error using key `error_no_platform_manifest` and stop
       (`{plugin}` := the ## Platform name, or `—` when the section is absent or empty)
   • core_compat := the field of that name in step 3's `resolve-settings.sh json` output
     ↓ if core_compat.status is `incompatible` →
       error using key `error_core_older_than_platform` and stop, before any stage
       (`{platform}`, `{platform_version}`, `{requires}`, `{core}` := the fields of core_compat)
     # `lag` and `unknown` go on: the opening block names a lag, and a platform agent stops its own
     # stage on a core script that is not there. Step 5.8 runs for Method A and B alike.
   • rows(role) := the ## Agents rows of the project config for the roles that block names,
                   the manifest's ## Roles rows for every other role     # the config overrides per role
     # a ## Agents row is a line whose left-hand side is one of the nine role words, bare or
     # axis-qualified. The block's shipped body is explanatory prose with angle-bracket
     # placeholders; nothing in it is a row, so a fresh config overrides nothing.
   • for each of the nine core roles, looking ONLY at rows(role):
         an axis-qualified row `role[axis=value]` whose `value` equals this project's resolved
         value for `axis`                                      (first in file order if several)
         # that value is stack-detect's for `axis` when it resolved it; otherwise the chain of
         # stack-detect step 4 read for this axis alone — `## 4. [Stack]` of Task.md, the matching
         # `## Modules` entry, `## Stack` of the project config —
         # even when the task's files did not make it needed. A UI task touches no file that flags
         # the axis a role fans out on, and its agent is still the project's. No hit → the axis did
         # not resolve; ask nothing here.
         > the bare `role =` row
         > `—`                                                             (declared absent)
   • agents := {role: chosen value} — all nine roles, in vocabulary order:
     architect, developer, tester, reviewer, refactorer, validator, security, diagnostics, init

6. Confirmation in manual mode:
   if mode == manual:
       suggest_lite := all of:
           • sources.scale of the step 3 call is `project` or `default` — not `task`, `epic`, `run` or `type`
             (a scale Task.md, the epic's Task.md or this run named is somebody's word), and scale is `full`
           • profile is FEATURE, BUG or REFACTOR
           • nothing of the task has run yet: action is `run` or `restart-full`, start_stage is
             profile_stages[0], and the task folder holds no stage artifact (Research.md, Plan.md,
             Validation.md, Review.md, Done.md, a reproduce or analysis file), nor one in `_archive/`, where
             a restart moves them. Step 6 runs for every action;
             a task past its first stage is under the ratchet, which only raises
           • Task.md reads as a small task by the signs of `conventions/task-scale.md` → Suggesting lite
             (qualitative, no counts); a Task.md silent on a sign does not show it
       if this dispatch is an entry of an epic's `pending_steps` — the orchestrator offers the step, nobody asked for it:
           → references/epic.md, **The step question**
       else if this is the first dispatch of a `restart` or `restart-full`, or of a `redo` of a code stage, QUICK's Edit included, or of a phase:
           no window here: the one question of references/restart.md, **The Plan of a restart.**, comes after
           step 6.5 and takes the place of `confirm_dispatch`. Its last paragraph names the restart that moves
           nothing and is asked `confirm_dispatch` as below
       otherwise:
           AUQ using key `confirm_dispatch` with placeholders `{profile}`, `{mode}`, `{stack}`, `{start_stage}`;
           when suggest_lite, the text of key `scale_lite_suggest` (placeholder `{reason}`: the signs that held, in
           a phrase) is appended to the question text
           when unmet_deps (step 1.6) is not empty, the text of key `dispatch_depends_unmet` (placeholders
           `{task_id}`, `{deps}`) is appended to the question text, before the text of key `scale_lite_suggest`
           when both hold; the options do not change
           when references/restart.md, **A paused round before a new Review.** holds, its note is appended last
           options (in this order):
               1. locale key `confirm_dispatch_yes`     → dispatch as resolved
               2. locale key `auq_confirm_dispatch_pick_stage` → open the picker:
                      recommended := start_stage (the stage that arrived from step 5/5.5 — by construction valid)
                      options := stage_picker_options(recommended, profile_stages)
                      AUQ using key `auq_stage_override_question`  (placeholder: `{profile}`)
                      → user picks S → start_stage := S, then dispatch
                      → user picks Cancel → return {status: cancelled, reason: status_cancelled_user_no}
               3. only when suggest_lite: locale key `scale_lite_suggest_option` → dispatch as resolved, at lite:
                      write `[SCALE] = [lite]` into Task.md immediately after the `[NEED_REVIEW]` line (where a
                      raise writes `full`), repeat the step 3 call with `--set scale=lite` added, and take every
                      field from it: scale-dependent fields move with the value. Nothing step 3 already announced
                      is announced again. `scale=lite` does not go into `run_settings` or Run.json: the owner's
                      word for this run is in Task.md now, and a rerun reads it from there. A start_stage
                      that is now folded (State Detection → **Folded stages**) moves to the stage after it:
                      a FEATURE or REFACTOR run starts at Plan
               4. locale key `confirm_dispatch_cancel`  → return {status: cancelled, reason: status_cancelled_user_no}
           # the lite option is the fourth only when it is offered: three options become four, and AUQ allows no more
           # the offer is a suggestion, never a lowering: any other answer writes nothing
   else:
       skip confirmation, go straight to Dispatch   # no suggestion in `auto`

   Confirmation is also skipped if both key parameters (profile AND mode) are explicitly stated in the user's original command; the `scale_lite_suggest` offer is skipped with it, since it is asked only inside that confirmation. That skip holds except when unmet_deps is not empty: the confirmation is then asked all the same, since it is where `manual` shows the dependencies. Nor does the skip hold for a `redo`, `restart` or `restart-full` that archives something: its one question is always asked (references/restart.md).
   → references/epic.md, **The step question**
   "Explicitly stated" = present as literal keywords in the request text.
   Example: `run 026 as BUG automatically` — confirmation skipped (both "BUG" and "automatically" are present).
   Example: `run 026` — confirmation required (neither profile nor mode is explicit).

6.5. The answers a code stage waits for, in either mode — after step 6, its confirmation given or skipped, and
     at every dispatch, as step 5.6 is; "dispatch" in step 6 goes through here. So does an `auto` run that comes
     back after Plan with `waiting_questions`:
   if (action is not fix-review and not catch-up) and (start_stage is Execute / Fix / Refactor / Write, or the dispatch is the first one of a pending step):
       → Gating, **Before a code stage: the answers it waits for.** Only when it lets the dispatch go: Base.md by
         step 5.6, the archiving, the grant, then Dispatch
   every other dispatch whose start_stage comes after Plan, a fix-review and a catch-up included:
       → the same paragraph, **A `replan` holds every later stage.**, before anything else is done for it
   the first dispatch of a `redo`, `restart` or `restart-full`, at any stage and in either mode:
       → references/restart.md, **The Plan of a restart.**, gives the order from here: its question comes before
         Base.md and the archiving
   the first dispatch of a run that goes on to Review, a `redo` of Review and a catch-up included, a fix-review not, in
   either mode, and any dispatch a `replan` or a dispute sends to Plan, when the last `R<n>` row of Plan.md is at `⏸️`
   and `start_phase` does not name it:
       → references/restart.md, **A paused round before a new Review.** Its edits come after step 5.6 and the window of
         an owner gate, right before the backup of Review.md
```

**Stack resolution (step 4) delegates to `spine-toolkit:stack-detect`.** The
orchestrator passes `{task_files, envelope, task_id}` and receives
`{needed, resolved, unresolved}`. `stack-detect` performs no AUQ and writes no
files — the orchestrator owns the per-axis AUQ (locale keys
`auq_axis_<axis>_question`, options from the manifest's `## Axes`), the
`Task.md → ## 4. [Stack]` cache write, and concatenated serialization. Which
axes exist, which values they take and which repo signals imply them are the
manifest's `## Axes` and `## Heuristics` — core names no axis but `ecosystem`;
projects override the global `## Stack` via the project config's `## Modules`.
The effective precedence is task-local `## 4. [Stack]` → module override →
global `## Stack` → import scan. When
`envelope.never == all` (review/epic), the project `## Stack` is read raw and
passed as ambient informational context only — no chain, no AUQ. Only 4.0 and
4.2 reach step 5 without that call: a profile whose envelope is not `never: all`
never takes the raw `## Stack` in its place, even when the config answers every
axis.

**Agent resolution (step 5.8) reads the platform's manifest.** The orchestrator is the only
place that can: a workflow script's sandbox has no filesystem, which is why the finished map
travels in the contract exactly as `stack` and `lang` do. It is read by **invoking**
`<platform>:manifest`, never by opening a file under the host's plugin cache — the table format
and everything a platform must declare live in `conventions/platform-contract.md`.

The resolution is redone on every orchestrator invocation and written to no project file: the
manifest is the source of truth, and a copy cached in a config would go stale the moment the
platform plugin updates. Three details the step's precedence list leans on:

- **Axis values** for an axis-qualified row come from the per-axis `resolved` map of step 4,
  before it is flattened into `stack`. Two paths through step 4 never build that map, and each
  has its own source. On **4.0** — the user named the stack outright, the case where the axis is
  most certain — the values are those `## Axes` values that appear in the `stack_override` string
  **as whole words**, matched case-insensitively except for a catalog value that is also ordinary
  English, one word or a phrase, which is matched case-sensitively so that the sentence's ordinary
  use of the word pins nothing. Classify a new platform's catalog value by value against that one
  test — would this value occur in an English sentence that is not about the stack? — because every
  catalog has some: framework and pattern names are drawn from ordinary vocabulary. An axis for
  which two or more **distinct** values match is left unresolved rather than guessed — naming two
  values of one axis in a contrast ("X, not Y") means one of them, and an unresolved axis degrades
  safely while a wrongly pinned one does not. So is an axis the override never names: 4.0 skips to step 5
  and reads no config, so there is nothing else to fall back to. On **4.2** (review/epic, no
  per-axis resolution) the values are the `axis: value` lines of the project `## Stack`, matched
  case-insensitively. An axis still without a value matches no axis-qualified row — such a role
  falls through to its bare row, or to `—`.

  One class of miss survives all of that and is deliberately not chased: a catalog value colliding
  with ordinary prose in a way case cannot separate — a value the catalog itself spells in
  lowercase, or a capitalized value at the head of a sentence, where the capital says "sentence"
  and not "framework". They all fail in the same direction, pinning an axis wrongly rather than
  leaving it unresolved, and
  telling them apart needs phrase-level analysis that would fail the same way more often.
- **The `## Agents` override** in the project config takes the same row grammar as the
  manifest's `## Roles`. It is a per-role replacement, not a merge: for a role it names, the
  manifest's rows for that role — bare and axis-qualified alike — are not consulted at all. The
  block ships in every config and normally holds no row: a block whose only content is its own
  explanatory prose names no role and overrides nothing, which is the state to expect, not an
  unfinished config.
- **`—` is an answer, not a failure.** A role no platform agent implements is a declared absence,
  and the stage that owns it still runs — announced as a deviation in the stage's first message with
  key `deviation_role_absent` (placeholders `{role}`, `{stage}`), under the "Declared deviation"
  rule of `conventions/stage-dispatch.md`. Method B runs it inline;
  a Method A script can neither announce nor run it and hands the stage back instead (**Dispatch**
  → "Method A — a stage whose role resolved to `—`"). Only an unreadable manifest is an error.

**Helper: `stage_picker_options(recommended, profile_stages)`** — deterministic picker, hard cap 4 total options (structured question option-count limit, observed empirically; exceeding it causes some hosts to silently truncate).

```
profile_stages := profile_stages less every folded stage other than recommended   # State Detection → Folded stages
N := len(profile_stages)
if N <= 3:
    options := profile_stages + [Cancel]                     # ≤ 4 options total
else:
    i := index_of(recommended) in profile_stages
    if i == 0:        neighbors := [profile_stages[1], profile_stages[2]]
    elif i == N - 1:  neighbors := [profile_stages[N-2], profile_stages[N-3]]
    else:             neighbors := [profile_stages[i-1], profile_stages[i+1]]
    options := [recommended, *neighbors, Cancel]             # exactly 4
```

Rendering rules:

- `recommended` carries the locale key `auq_stage_recovery_recommended_suffix` appended to its label. Other stages are unannotated.
- The Cancel option uses locale key `confirm_dispatch_cancel`.
- Stages are rendered **in profile order** (so neighbors render in their natural positions, not as "recommended + neighbors").
- If the user wants a stage that is not in the picker (far from `recommended`): pick Cancel and re-invoke with `--from <stage>`.

Worked examples for BUG profile (`profile_stages = [Reproduce, Diagnose, Plan, Fix, Validation, Review, Done]`, N=7):

- `recommended = Reproduce` (i=0) → picker = `[Reproduce (R), Diagnose, Plan, Cancel]`
- `recommended = Plan` (i=2) → picker = `[Diagnose, Plan (R), Fix, Cancel]`
- `recommended = Done` (i=6) → picker = `[Validation, Review, Done (R), Cancel]`

See also the "Stage Management" section for the triggers; `references/restart.md` details the semantics of `redo` / `restart` / `restart-full` and the "what gets archived" matrix.

## Outbound Contract

After Resolution, the orchestrator hands these fields to the dispatch path chosen in **Dispatch**. The fields are identical either way; only the encoding differs. Method B takes `key=value` form, **separated only by newlines** (a comma is NOT used as a field separator). Method A takes the same fields as a JSON object. **All fields are filled** — neither workflow-* nor a workflow script tries to recover anything.

Multi-valued fields (e.g. `archive_paths`) are encoded in **list syntax**: square brackets, commas inside. The three map-valued fields (`agents`, `models`, `effort`) are encoded in **brace syntax**: `{key: value, key: value}`.

Method A passes `need_test` and `need_review` as JSON booleans (`true`/`false`), never as the strings `"true"`/`"false"` — a workflow script compares them with `=== false`.

```
task_id=001
task_dir=/Users/<user>/App/Work/tasks/ACTIVE/001-feature-search
profile=feature
action=run|continue|redo|restart|restart-full|catch-up|fix-review
start_stage=Plan
start_phase=2.3
end_stage=null
stage_scope=single|forward|all
mode=manual|auto
lang=ru|en
stack=alpha
agents={architect: fixture-platform:fixture-architect, developer: fixture-platform:fixture-developer, tester: fixture-platform:fixture-developer, reviewer: fixture-platform:fixture-architect, refactorer: fixture-platform:fixture-developer, validator: —, security: —, diagnostics: —, init: —}
need_test=true|false
need_review=true|false
walkthrough=brief|deep|off
walkthrough_when=stage|done
walkthrough_check=on|once|gist|off
plan_check=on|off
done_check=on|off
estimation=on|off
estimation_unit=agent-run|days|both
estimation_from=run|task|epic|project|default|scale
walkthrough_current=true|false
docs=on|off
scale=lite|full
drive_app=auto|off
device=auto
device_source=—
device_from=default
driver_session=spine-001-4f9c2a
manual_checks=auto|always
manual_checks_check=on|off
manual_checks_style=brief|full
manual_checks_pass=per-step|end
report=auto|on|off
phase_verification=proportional|full
security=auto|on|off
words_per_sentence=30
models={light: sonnet, walkthrough: session, done: session, architect: session, developer: session, tester: session, reviewer: session, refactorer: session, validator: sonnet, security: session, diagnostics: session}
effort={walkthrough: session, done: session, architect: session, developer: session, tester: session, reviewer: session, refactorer: session, validator: session, security: session, diagnostics: session}
long_run={stall: 5, max: 30}
plugin_root=/Users/<user>/.claude/plugins/cache/<marketplace>/spine-toolkit/<version>
roots=[/Users/<user>/App, /Users/<user>/Packages/Net]
known_failures=/Users/<user>/App/Work/tasks/KnownFailures.md
test_scopes=[{"module": ":engine", "parts_below": "com/example/engine", "always": ["architecture"]}]
tasks_root=/Users/<user>/App/Work/tasks
review_since=reviewed
validation_ranges={"task": {"since": "base", "repos": {".": {"range": "9f8e7d6..HEAD", "commits": 5, "state": "ok"}}}, "rerun": {"since": "validated", "repos": {".": {"range": "4c5d6e7..HEAD", "commits": 1, "state": "ok"}}}}
fix_findings=[]
fix_round=0
after_done=false
prior_review_status=""
round_code=""
redo_after_validation=""
resume_after_gate=""
validation_pending=false
done_review_status=""
close_unresolved=false
close_unresolved_ids=[]
review_rework=""
review_done_only=false
directives=[]
decisions=[]
gates=[]
run_settings={}
progress=quiet|normal|live
method_reason=""
archive_paths=[<tasks_root>/ACTIVE/001-profile/_archive/Plan-2026-04-25T143022.md, <tasks_root>/ACTIVE/001-profile/_archive/Research-2026-04-25T143022.md]
```

Semantics of `stage_scope`:
- `single` — only `start_stage` (for `redo`)
- `forward` — `start_stage` → end (for `run --from`, `continue`, `restart <stage>`)
- `all` — every stage of the profile, from first to last (for `restart-full`)

`end_stage` — filled only when `--to <stage>` is used (e.g. "do 026 up to plan"); otherwise `null`.

`start_phase` — for phase-level resume inside a stage (e.g. `Execute:phase=2.3`). Filled only when the trigger names a phase ("start from phase 2.3", "redo phase 2.3"); otherwise `null`.

`task_dir` — the resolved task folder, absolute, `<task root>/<STATUS>/<task_id>-*/` (`task-dir.sh` prints it), without a trailing slash. The orchestrator already holds this path (it archives into it), and passing it explicitly is what keeps two agents from disagreeing about which folder they are working in. Required: a Method A script has no filesystem access and cannot glob for it, and refuses to start without it.

`lang` — the `<lang>` resolved by the Language Resolution section (`ru` | `en`; default `en`). Always filled. The subagent uses it for artifact **prose** and its final report; artifact **structure** stays EN regardless (see `conventions/i18n.md` → "Artifact authoring rule"). Passing it explicitly means workflow-* / subagents never re-read the project config for output language.

`agents` — the role-to-agent map resolved in step 5.8. Always filled, always all nine roles, always in vocabulary order (`architect`, `developer`, `tester`, `reviewer`, `refactorer`, `validator`, `security`, `diagnostics`, `init`). Method B encodes it as the single line above; Method A passes the same object as real JSON, so a script reads `A.agents.architect` and gets `"fixture-platform:fixture-architect"` for the reference platform above. Keys are bare role names: the manifest's `role[axis=value]` form is resolved away in step 5.8 and never reaches the contract. A role the platform declared absent arrives as the em dash `—` in both encodings — a value a consumer checks for before dispatching, not a missing key, and the reason this field is never partial and never omitted. This is what lets a stage name its owner by role: which agent that role means is a property of the platform, not of the profile.

`walkthrough` — whether the run writes `Walkthrough.md`, and at what depth. Always filled, for every profile, so a consumer reads one shape rather than testing for the field first. Resolved `Task.md` `[WALKTHROUGH]` → `off` when `scale` is `lite` (the `scale` field below owns that step) → the project config's `[WALKTHROUGH]` → `deep`; a missing field is the default, not an error. Three values: `deep` writes what changed, a glossary, the commit order and a section per commit; `brief` writes what changed, a summary, the divergences and a one-bullet-per-commit log; `off` writes nothing. `on` is the pre-depth value and resolves to `deep` at the link that carries it, ahead of the rest of the chain. It declared whether, never how deep, so there is no prior depth to preserve — `on` used to produce what `brief` now produces, so a chain that still carries it writes more than it did, and the run announces that once with key `warn_walkthrough_pre_depth`. It reaches a config `/setup` migrated with the value untouched, or a `Task.md` written before the depths existed; a config nobody migrated never gets that far, because the resolver refuses the old format outright. Any other value is reported and skipped, and the chain carries on past it: a typo in the task's own field lands on the project's `[WALKTHROUGH]` where it names one, and only a chain that names no usable value anywhere lands on `deep`. The run announces the skipped value once with key `warn_walkthrough_unrecognised` (placeholder `{value}`), which says what was skipped and not what was written; a silent fallback would hide a typo in a project's config for as long as nobody compared two walkthroughs. It travels in the contract because the script itself gates on it — a Method A run has no filesystem access and cannot read the value for itself. Always `off` for `profile=review` and `profile=research`, where the profile has no implementing stage and no diff of its own; if the task file sets it anyway, say once that it was not executed and why, rather than dropping it silently.

`walkthrough_when` — which stage writes `Walkthrough.md`: `done`, the default, writes it once, after Done's own commits, over the task's whole range; `stage` writes it at the end of the implementing stage too, and Done refreshes it. Resolved by the same run of `resolve-settings.sh json`; `conventions/task-settings.md` holds the chain. Always filled, for every profile, and only ever `stage` or `done`; it changes nothing where `walkthrough` is `off`, nor for an EPIC, whose file Done alone writes. It travels in the contract for the reason `walkthrough` does — a Method A script gates on it and has no filesystem to read it from.

`walkthrough_check` — whether a reader with none of the writer's context reads `Walkthrough.md` after each write that changed it, and the writer revises from what that reader could not follow — and, when `walkthrough_check` is `on` and that first read named more than three places, once more from a second fresh read, never a third; at `once` it is one read and one revision; at `gist` it is one read of the top of the file only, down to the first `##` heading after `## Summary`, and one revision of `## What changed` and `## Summary`. Resolved by the same run of `resolve-settings.sh json`; `conventions/task-settings.md` holds the chain and how `auto` becomes a value. Always filled, for every profile, and only ever `on`, `once`, `gist` or `off`: `auto` never reaches the contract, and wherever `walkthrough` is `off` this is `off` too. The protocol is `task-walkthrough` → `## Check`. It travels in the contract for the reason `walkthrough` does — a Method A script gates on it and has no filesystem to read it from.

`plan_check` — whether a reader who did not follow the task reads `Plan.md` back after Plan, and the writer makes one revision from the places that reader names, never a second round. Resolved by the same run of `resolve-settings.sh json`; `conventions/task-settings.md` holds the chain and how `auto` becomes a value. Always filled, for every profile, and only ever `on` or `off`: `auto` never reaches the contract, and it is `on` at `scale = full` and `off` at `lite`. The protocol is `artifact-reader` → `## Check`. It travels in the contract for the reason `walkthrough` does — a Method A script gates on it and has no filesystem to read it from.

`done_check` — the same for `Done.md` after Done, resolved, filled and gated the same way: `resolve-settings.sh json`, Always filled, only `on` or `off`, `auto` never reaches the contract, the protocol `artifact-reader` → `## Check`. The two are chosen apart. `[ARTIFACT_CHECK]`, the pre-split spelling, sets both where it is the nearest line; the resolver reads it and says so once per source where it says `on` or `off` (an `auto` there is read without a word), and the run announces that with key `warn_artifact_check_pre_split`.

`estimation` — whether the plan carries an estimate; the run forecast is in it when `estimation` is `on` and `estimation_unit` is `agent-run` or `both`. Resolved by the same run of `resolve-settings.sh json`; `conventions/task-settings.md` holds the chain and how `auto` becomes a value. Always filled, for every profile, and only ever `on` or `off`: `auto` never reaches the contract, and where the setting is `auto` it resolves to `on` at `scale = full` and `off` at `lite`. It travels in the contract for the reason `walkthrough` does — a Method A script gates on it and has no filesystem to read it from.

`estimation_unit` — in what the estimate is stated: `agent-run`, the default, the run forecast alone; `days`, the delivery estimate in days alone; `both`, the two side by side. Resolved by the same run of `resolve-settings.sh json`; `conventions/task-settings.md` holds the chain and field table. Always filled, for every profile, and only ever `agent-run`, `days` or `both`. It travels in the contract for the reason `walkthrough` does.

`estimation_from` — where `estimation` was set: the `sources.estimation` of the same run of `resolve-settings.sh json`, one of `run`, `task`, `epic`, `project`, `default`, `scale`. `scale` is what `auto` was derived from, so it says nobody chose the value and a plan that raises the scale turns the estimate on with it; any other value is somebody's choice, which the scale never overrides. Always filled, for every profile. `auto` never reaches the contract here either: the orchestrator passes the resolved `estimation` and this field, never the raw setting.

`walkthrough_current` — whether `Walkthrough.md` already names the task's newest commit, so that a Done which commits nothing outside the task root leaves its writer nothing to do. Measured right before the dispatch by `<core root>/scripts/lint-walkthrough.sh --current <task dir>`: exit 0 is `true`, any other exit `false`; a `style` finding does not count there. Always filled, for every profile; `false` without running the script wherever `walkthrough` is `off` or the stage range does not reach Done. Method A passes it as a JSON boolean. It travels in the contract for the reason `walkthrough` does — a Method A script gates on it and has no filesystem to read it from; a Method B run asks the same script after Done instead.

`docs` — whether this run has any documentation to route. Resolved by asking `<core root>/scripts/docs-route.sh state <project root> --task-dir <task dir>`, which walks the same chain the mechanism itself walks, in order: the lever resolves like every other field — the task's own `[DOCS]` decides alone when it is present, in either direction; for a `.step/` folder the epic's `[DOCS]` reaches it next; failing both, the project's `[DOCS]` decides (`conventions/task-settings.md`); and only if the run is on at all does the answer depend on whether anything is declared, in the project's registry or in one at any external package root. A registry that exists but does not parse answers `on`, deliberately — the run then meets the error by name instead of skipping a registry someone meant to be read. It travels in the contract for the reason `walkthrough` does — a Method A run has no filesystem access and cannot read the value for itself. The script is the single authority on the answer; do not re-derive it by reading the config, because the check spans the project's registry and one at every external package root.

`scale` — how deep this task's pipeline goes. Resolved `Task.md` `[SCALE]` →
the project config's `[SCALE]` → `full`; a missing field is the default, not an error.
Always filled, for every profile: `review` and `research` accept it and ignore it, having no
implementing stage to make cheaper, and it is never omitted, so a consumer reads one shape rather
than testing for the field first. It travels in the contract for the reason `walkthrough` does — a
Method A script gates on it and has no filesystem to read it from. What the two values mean, which
three levers one value moves, and what the floor is at both: `conventions/task-scale.md`.

`scale` also moves the default under `walkthrough`, and loses to that field's own switch
(`conventions/task-scale.md` → Explicit beats the axis): the chain reads `Task.md [WALKTHROUGH]` →
`off` when `scale` is `lite` → the project config's `[WALKTHROUGH]` → `deep`.

**Receiving a raise.** A stage may return `scale_escalation: {to: "full", reason: "<what it
found>"}` — the ratchet of `conventions/task-scale.md`, which owns the two points it may fire at
and the four criteria for firing. On receiving one:

1. write `[SCALE] = [full]` into the task's `Task.md`, immediately after the `[NEED_REVIEW]` line —
   the same write-back `[RESEARCH_AGENT]` gets, and for the same reason: a rerun must not have to
   rediscover the finding;
2. announce it with key `scale_escalated` (placeholders `{stage}`, `{reason}`);
3. dispatch whatever is left of the range with `scale=full`.

Nothing is re-dispatched that is already running: a Method A script that raised the value mid-range
carried on at the new one and says so in its return, so step 3 covers only stages not yet started.
The raise is **never lowered**, at any point, by anyone.

Two cases write nothing. A run already resolved to `full` has nothing to raise. And `[SCALE] =
[full]` already in `Task.md` is the author's own decision: report the stage's finding, change no
file. Because the value lives in the file, a later `redo` of any stage runs at `full` as well — the
size belongs to the task, not to one dispatch.

`drive_app` — whether the Validation stage may drive the running app through the platform's own tooling. Resolved by the same run of `resolve-settings.sh json`; `conventions/task-settings.md` holds the chain and field table. Always filled, for every profile. `auto` leaves the choice to the profile, which each `workflow-*` skill states for its own Validation stage; `off` means agents do not drive the app: the checks that need it go to a person in `ManualChecks.md`, and one run turns driving on in its own words ("drive it this time" → `--set drive_app=auto`), which outranks `Task.md` and the project config. The Driver pre-flight (**Routing**, check 4) reads this field to decide whether it runs at all. A RESEARCH experiment reads it too: at `off` it drives nothing (`skills/workflow-research/SKILL.md` § 2c).

`device`, `device_source` — the device every build, test and drive of a stage runs on, and the project's command that prints one. Resolved by the same run of `resolve-settings.sh json`; `conventions/task-settings.md` holds the chain and field table. Always filled, for every profile: `auto` and `—` when nobody named either. Passed as resolved: the command is not run here but by each stage, at its start, so a device changed between stages is the one the next stage uses (`conventions/stage-dispatch.md` → Device). When the run's `bash` call names `--set device=…`, single-quote the pair, writing a `'` inside it as `'\''`: a device's name holds spaces, and often an apostrophe.

`device_from` — where the device was set: the `sources.device` of the same run of `resolve-settings.sh json`, one of `run`, `task`, `epic`, `project`, `default`. Always filled, for every profile. A stage agent names it in its artifact (`conventions/stage-dispatch.md` → Device).

`driver_session` — the name this run's agents open their app-driving sessions under, so that the orchestrator can close what a stage left open and touch nobody else's (**Stage leftovers.**): what `<core root>/scripts/stage-leftovers.sh session-name <task dir>` prints for the run's own task folder. Always filled, for every profile, whatever `drive_app` is, and worked out before the first `snap`, whose files are named by it. Only the steps Method A runs nested inside the epic's run get the epic's name; a step dispatched through the orchestrator, by a Method B push or as a `pending_steps` entry, is a run of its own, with its own name. A stage agent gets it in the words of `conventions/stage-dispatch.md` → Driver session.

`manual_checks` — when the validator writes `ManualChecks.md`. Resolved by the same run of `resolve-settings.sh json`; `conventions/task-settings.md` holds the chain and field table. Always filled, for every profile. `auto` writes the file only for the checks the validator was told not to run itself; `always` writes it every time, even when the validator drove the app and covered the happy path.

`manual_checks_check` — whether a reader with none of the task's context walks `ManualChecks.md` after a Validation that passed and wrote or changed one holding a case, and the validator revises once from what that reader could not execute. Resolved by the same run of `resolve-settings.sh json`; `conventions/task-settings.md` holds the chain and field table. Always filled, for every profile, `on` or `off`. The protocol is `manual-checks` → `## Check`. It travels in the contract for the reason `walkthrough` does — a Method A script gates on it and has no filesystem to read it from.

`manual_checks_style` — who walks `ManualChecks.md`. Resolved by the same run of `resolve-settings.sh json`; `conventions/task-settings.md` holds the chain and field table. Always filled, for every profile, `brief` or `full`. It travels in the contract so the Validation brief of a Method A script can name it.

`manual_checks_pass` — when an epic's manual checks are walked. Resolved by the same run of `resolve-settings.sh json`; `conventions/task-settings.md` holds the chain and field table. Always filled, for every profile, `per-step` or `end`. With `end` the steps of an epic mark their cases for one pass and the epic runs its `Acceptance` stage; a step inherits the field.

`report` — whether the task leaves one topic report in a documentation component's places. Resolved by the same run of `resolve-settings.sh json`; `conventions/task-settings.md` holds the chain and field table. Always filled, for every profile. `auto` reaches the contract for TEST, FEATURE, RESEARCH and EPIC, because only the Plan stage can decide it, by `task-report` → `## When`; QUICK, BUG and REFACTOR resolve to `off` unless chosen, REVIEW always to `off`.

`phase_verification` — how much each phase checks before it commits. Resolved by the same run of `resolve-settings.sh json`; `conventions/task-settings.md` holds the chain and field table. Always filled, for every profile. `proportional` leaves the regression to Validation; `full` repeats it in every phase. The rungs themselves are `phase-verification`'s business, not this field's.

`security` — whether the security lens runs on a FEATURE, BUG or REFACTOR task. Resolved by the same run of `resolve-settings.sh json`; `conventions/task-settings.md` holds the chain and field table. Always filled, for every profile, and passed as resolved: `auto` reaches the contract, because what it becomes depends on what the task touches, and only the run's triage can find that out. `on` runs the lens without a triage; `off` runs neither. `scale` does not move it. The triage, the lens and what the writer does with them are the `security-lens` skill's.

`words_per_sentence` — how many words a sentence may run to in the lints of prose (`lint-artifact-readability.sh`, `lint-walkthrough.sh`). It is the `words_per_sentence` field of the `resolve-settings.sh json` call of Resolution step 3, which reads `[BUDGETS]` key by key: this run's `--set budgets.words-per-sentence`, the task's `Task.md`, for a `.step/` the epic's `Task.md`, then the project config, then 30. Always filled, for every profile; Method B writes `words_per_sentence=30`, Method A passes an integer. The resolver is the one reader of `[BUDGETS]`: do not re-derive the value from the config or from a `Task.md`. A resolver line `not recognized, skipped` about `[BUDGETS]` is announced once with key `warn_budget_unrecognised`, and a line `is a line ceiling, no longer read; delete the entry` once with key `warn_budget_retired` (both `{line}`). No artifact has a line ceiling: `conventions/task-scale.md` → Length is not measured.

`models` — the model each dispatch runs on: a key for each of the eight roles the profiles dispatch, `light` for the calls whose work the script's own prompt defines, `walkthrough` for writing `Walkthrough.md`, and `done` for writing `Done.md`. Resolved by running `<core root>/scripts/resolve-settings.sh json <task dir>`, whose `models` field walks, key by key, `Task.md` `[MODELS]` → for a `.step/` folder, the epic's `Task.md` `[MODELS]` → the project config's `[MODELS]` → the runtime's `model_defaults` (`runtimes/<id>.json`), which in Claude Code are `fast` for `light` and `validator`, `session` for every other role and for `walkthrough` and `done`. `fast` is a tier: the same run resolves it through the project config's `[MODEL_TIERS]` (`fast@<runtime>: <model>`), `session` when that has no line for the runtime, so the map carries final models and no tier name; that field is this field. Always filled, for every profile, `light`, `walkthrough` and `done` first and then the roles in vocabulary order without `init`, which no profile dispatches. Method B takes that map as it is; Method A passes the same object as real JSON, so a script reads `A.models.light` and gets `"sonnet"` from the shipped template in Claude Code, `"session"` where `[MODEL_TIERS]` has no line. It travels in the contract for the reason `walkthrough` does — a Method A script sets each dispatch's model and has no filesystem to read it from. The script is the one reader of `[MODELS]`, in the config and in a task file alike: do not re-derive the map from the config. How a dispatch turns the map into a model is `conventions/stage-dispatch.md` → Model and effort. Each entry the script reports on stderr as not recognized is announced once with key `warn_tuning_unrecognised`, its placeholders filled from that line: `{source}` is the text before `: '`, `{entry}` the text between the quotes. This call is the one place a tuning warning is announced — no other script forwards one.

`effort` — the reasoning effort each dispatch runs at, a key for each of the same eight roles, `walkthrough` and `done`. Resolved by the same run of `resolve-settings.sh json`, over `Task.md` `[EFFORT]` → the epic's for a `.step/` folder → the project config's `[EFFORT]` → `session`; that field is this field. Always filled, for every profile, `walkthrough` and `done` first and then the roles in vocabulary order. Method B takes that map as it is; Method A passes the same object as real JSON. It travels in the contract, has one reader, and has what it cannot use announced exactly as `models` does. Only Method A can pass it per dispatch; what a Method B run says instead is in **Dispatch**.

`long_run` — how long a command a stage agent runs may stay silent (`stall`) and may run at all (`max`), in minutes. Resolved by the same run of `resolve-settings.sh json`; `conventions/task-settings.md` holds the chain and field table. Always filled, for every profile. The script hands both to every agent as the `--stall` and `--max` of `scripts/long-run.sh`, in seconds; Method A passes the object as real JSON, and Method B puts the same values, in seconds, in its dispatch prompt (`conventions/stage-dispatch.md`). When `stall` is not below `max`, the resolver's stderr line — `long_run: stall <n> is not below max <m>, the budget fires first` — is announced to the user as is; the values still apply as written.

`roots` — the folders a stage agent may search for a file, the core root aside: the project root, then every folder `## Paths` in the project config names under `External packages` or `Roots`, absolute. Printed by the same run of `resolve-settings.sh json`; always filled, for every profile. Method A passes the list as real JSON, Method B names it in its dispatch prompt (`conventions/stage-dispatch.md`); either way it becomes the brief's `Search roots:` line, which `conventions/agent-tooling.md` → Finding files turns into a rule. Absent, the brief names only the project root and the core root and the run goes on: unlike a missing `plugin_root`, a shorter list narrows the search without breaking it.

`known_failures` — the project's registry of failures outside a task (`conventions/known-failures.md`): the absolute path of the file `## Paths` names under `Known failures` — written from the project root, a leading `/` included, or from the home folder with `~` — else `KnownFailures.md` in the task root (`tasks_root`); `""` when there is no project config. Printed by the same run of `resolve-settings.sh json`; always a string, for every profile. A path that does not exist is an empty registry. Method A passes it as a JSON string, Method B as the `key=value` line above; either way the Validation stage names it to the validator, which only reads it. Only the orchestrator writes the registry (**Gating** → After Validation: failures outside the task).

`test_scopes` — the modules the project checks by parts, from `## TestScopes` of the project config (`docs/configuration.md`): a list of `{module, parts_below, always}`, `[]` with no block. Printed by the same run of `resolve-settings.sh json`, which stops with exit 2 on a line of the block it cannot take; always a list, for every profile. Method A passes it as JSON, Method B as the `key=value` line above, the JSON on one line. Plan, the implementing stage and Review name it, by the `phase-verification` skill's `## Module parts`; Validation runs a declared module whole and does not need it.

`tasks_root` — the folder that holds the tasks, `<STATUS>` folders and `_calibration/`: the absolute path `resolve-settings.sh` finds in the order `conventions/task-settings.md` gives: the `- Tasks:` line of `## Paths` (a leading `/` is the config's folder), else `<Work>/tasks` from the `- Work:` line, else `Tasks` in the config's folder where it exists (the old layout), else `Work/tasks` there. Printed by the same run of `resolve-settings.sh json`; always a string, for every profile. A dispatched contract never carries an empty `tasks_root`: with no project config the orchestrator stops before it builds one, and a workflow script treats an empty value as a missing one. Required: a workflow script spells the root through it and refuses to start without it, so a run whose contract lacks it is not dispatched. An EPIC passes its own value on to every step it pushes. Method A passes it as a JSON string, Method B as the `key=value` line above; either way it is the root `task_dir` sits under, and the one place a stage names the folder of the tasks. It is what `<tasks_root>` stands for in every skill text (`conventions/task-settings.md`).

`review_since` — the base Review counts its ranges from: `base`, `reviewed` or `done`, the word `task-ranges.sh since` printed in Resolution step 5.6. Review runs `task-ranges.sh ranges` with it itself, as its first step (`conventions/task-ranges.md`), so no count taken before a stage that changes code reaches it. `""` when the range holds neither Review nor a catch-up, and for RESEARCH, REVIEW and EPIC. Method A passes it as a string; Method B names it and that command in the Review stage's prompt (`conventions/stage-dispatch.md`).

`validation_ranges` — what Validation covers: `task`, the task's whole range (`--since base`), and `rerun`, the commits after the last green Validation (`--since validated`), both the JSON `task-ranges.sh ranges` printed in Resolution step 5.6. `{}` for RESEARCH, REVIEW and EPIC, and when the range holds no Validation. `rerun` is null when there is nothing to narrow from — a restart, a `redo` of the Validation stage, or a repository whose record is rewritten or unknown — and null means every module of the set runs that no carried run covers — a phase's `ran:` line in `Plan.md` or a green row of an earlier `Validation.md` (`skills/phase-verification/SKILL.md` → `## Validation's regression`). Method A passes the object as real JSON; Method B names both ranges in the Validation stage's prompt (`conventions/stage-dispatch.md`).

`fix_findings`, `fix_round`, `after_done` — filled only when `action=fix-review`, as Gating sets them: the findings chosen, verbatim; the number of this fix phase across the task; whether `Done.md` exists, so that Done closes a catch-up the fixes interrupted. Any other action sends `[]`, `0` and `false`. Method A passes them as real JSON; Method B names the findings in the fix stage's prompt.

`prior_review_status` — the verdict the fix round answers: the value of `[REVIEW_STATUS]` on line 1 of `<task dir>/Review.md` when `action=fix-review`, read in Resolution step 5.6 before the round runs — `APPROVED`, `CHANGES_REQUESTED` or `DISCUSSION`. `""` with no `Review.md`, and for any other action and for RESEARCH, REVIEW and EPIC. After a round that touched no code (`round_code` is `none`), the workflow skips Validation, and Review too when this is exactly `APPROVED` (Gating → **After Review fixes: no code.**). Method A passes it as a string; Method B names it in the fix stage's prompt, and the code stage reads it from there.

`round_code` — the result of the last fix round, carried into a later run: what the round's code stage returned in `round_code`, verbatim, sent only on a dispatch that follows the no-code decision of Gating → **After Review fixes: no code.** — the continue to Done after a round whose Validation and Review were both skipped, at its stop and at State Detection item 7, a "go on" of **After Review fixes: findings left.** at either stop, in `manual` and `auto`, and `auto`'s go-on to `{next}` — and `""` on every other dispatch, a `redo` of Validation ("run Validation anyway") included. With its first line, trimmed, exactly `none`, the workflow skips Validation should the range hold it, and Review's brief gets the no-code sentence in place of "restate the open items". A `fix-review` overwrites it with its own round's value. `""` for RESEARCH, REVIEW and EPIC. Method A passes it as a string; Method B names it in the prompts of Validation and Review.

`redo_after_validation` — the path of the archived `Validation.md` a fix round failed, sent only when the owner redoes that round: the option `round_validation_failed_redo` of Gating → **After Validation: a fix round did not pass.**, or a typed redo of phase `R<n>` while State Detection item 8 or 11 holds for it. It is the path `archive_paths` gives for the `Validation.md` the backup before that dispatch archived. With it the round's code stage reworks its phase `R<n>`, already in `Plan.md`, from the failures inside the task that file names — the `known` and `accepted` rows of its `## Known inside the task` are not among them —, in a new commit, and runs each failed test in the set where it failed. `""` on every other dispatch, and for RESEARCH, REVIEW and EPIC. It is a fact of the stage, not an owner's decision: a way the owner typed reaches the agent by **A choice that must be typed.**, as any typed decision does. Method A passes it as a string; Method B names it in the code stage's prompt.

`resume_after_gate` — the text of the owner gate a fix round's code stage stopped at, sent only on the re-dispatch of that round once the owner allowed the gate (Gating → **After a stage: `gate_needed`.**). With it the round's code stage continues its phase `R<n>`, already in `Plan.md`, and adds no second row; a finding already ticked stays ticked. `""` on every other dispatch — a gate hit at the round's Validation or Review included, since no code stage runs again — and for RESEARCH, REVIEW and EPIC; a redo with `redo_after_validation` already says the row is there. Method A passes it as a string; Method B names it in the code stage's prompt.

`validation_pending` — whether a check waits for Validation: `true` when `bash "<core root>/scripts/fix-choice.sh" pending <task dir>/Plan.md` prints `true`, that is, an unticked item in any `Review fixes <n>` section of `Plan.md` carries a line `→ Validation`, read in Resolution step 5.6 at every dispatch. While it is `true` no round without code skips Validation, whatever `round_code` says. `false` with no `Plan.md`, and for RESEARCH, REVIEW and EPIC. Method A passes a JSON boolean; Method B names it in the Validation stage's prompt.

`done_review_status` — the verdict the Done stage sees when Done is the first stage of the dispatch: `APPROVED`, `CHANGES_REQUESTED` or `DISCUSSION`, the value of `[REVIEW_STATUS]` on line 1 of `<task dir>/Review.md`, read in Resolution step 5.7 at every dispatch; `none` when `Review.md` does not exist, as in a run with `need_review=false`; `""` when `start_stage` is not `Done`. The workflow script has no access to the disk, so it reads this field and nothing else: with `CHANGES_REQUESTED` or `DISCUSSION` and no `close_unresolved` — `CHANGES_REQUESTED` with `review_done_only` aside, which runs Done —, it refuses to run Done (`Done not run: Review is not APPROVED.`) and returns `ask_user` with `review_status`; a value outside these five, an empty or a missing one included, is a contract error. For FEATURE, BUG, REFACTOR, TEST, QUICK and RESEARCH; `""` for REVIEW and EPIC. Method A passes it as a string; Method B writes it as a plain value and reads the same line itself before Done.

`close_unresolved` — whether the owner closes the task with findings of a Review that is not `APPROVED` left open: `true` only on the dispatch of the owner's close option (Gating), never on a typed text; `false` on every other dispatch, and a `false` is a value, not an empty field. With `true` and a Review that is not `APPROVED`, Done runs, writes `## Open review findings` and checks it with `scripts/done-open-findings.sh`; with `true` and `APPROVED` it changes nothing. Method A passes a JSON boolean; Method B names it in the Done stage's prompt.

`close_unresolved_ids` — the ids of the findings the window showed as staying open, sent with `close_unresolved=true`; `[]` on every other dispatch and when the window listed none (a `DISCUSSION` with no finding in `### Findings` still needs the consent). Done names each of them in `## Open review findings`. Method A passes a JSON array of strings; Method B writes it as a JSON literal on its one line.

`review_rework` — RESEARCH only: the path of the archived `Review.md` the Research stage answers when the owner chose to resolve a Review that was not `APPROVED`, sent on the one dispatch of that resolution (Gating); `""` on every other dispatch and for every other profile. With it Research reworks `Research.md` to answer every finding of that Review; the owner's decisions are the entries of `Questions.md` tagged `[Review <name>]`, `<name>` being the file name of that archived copy, and are binding — entries of another tag answer another Review and bind nothing —, a finding with no entry of that tag is one the owner skipped and is closed by the agent's own judgment, and a finding the owner deferred stays open and is named in `Research.md`. Method A passes it as a string; Method B names it in the Research stage's prompt.

`review_done_only` — whether a `CHANGES_REQUESTED` Review may go on to Done although it is not `APPROVED`: `true` only on the go-on of a done-only stop, one where every Critical and Major finding is one the Done stage closes (Gating → **After Review: `CHANGES_REQUESTED`**, in `auto` and in `manual`), `false` on every other dispatch. The workflow script then lets Done run after `CHANGES_REQUESTED`, with no open-findings section; it never lets Done run after `DISCUSSION`. Method A passes a JSON boolean; Method B names it in the Done stage's prompt.

`archive_paths` — list of paths to backups already created in `_archive/` for stages that will be overwritten (filled before handing off control). Format: `[path1, path2, path3]`. Empty list = `[]`. Method A passes it as a JSON array of strings.

`directives`, `decisions`, `run_settings` — the run's own words (**The run's own words**): the directives, each `{"stage", "text"}` with its text verbatim; the owner's decisions on the findings of the round being run, each `{"ids", "text"}`; and the settings this run overrode as a flat map of `<field>` or `<field>.<key>` to the value, the way `--set` takes them. The two lists are the output of `run-file.sh contract` read right before the dispatch, as it is (**Every dispatch.**). Always present, for every profile: `[]` is a value, the exception to the invariant below, and `{}` is one too. The overridden values already sit in their own fields, resolved; `run_settings` is for a consumer that resolves a folder of its own, as an epic resolves its steps. Method A passes two JSON arrays and a JSON object; Method B writes each list as a JSON literal on its one line, so a line break in a text cannot end the field, and the map in brace syntax.

`gates` — the run's owner gates (**The run's own words** → **An owner gate.**), each `{"text", "allowed"}`: the gate's text verbatim, and whether the grant the orchestrator wrote for this dispatch names it (Gating → **An owner gate before a dispatch.**). It is the output of `run-file.sh contract` read right before the dispatch, as it is, `run-file.sh grant` written just before that (**Every dispatch.**); for a pending step of an epic, the epic's gates with the step's grant. Always present, for every profile: `[]` is a value, as for `directives`. What a stage does with it is `conventions/stage-dispatch.md` → Owner's directive. Method A passes a JSON array; Method B writes it as a JSON literal on its one line.

`validation_accepted` — what the owner agreed to when they chose to repeat a failed Validation (Gating → **After Validation: the owner can agree and repeat.**): `{"failures": [{"repository", "module", "test", "entry", "message"}], "rerun": [{"repository", "module", "how", "why"}]}`. It is taken from the output of `run-file.sh contract` as `gates` is, as it is, read right before the dispatch; for a pending step of an epic it is the step's own. With no consent, or once the code it was given for has changed and no way to run is left, that output has no such field, and it is left out of the contract: it is never sent empty. Only the Validation stage's brief carries it (`conventions/stage-dispatch.md` → Validation the owner agreed to). Method A passes a JSON object; Method B writes it as a JSON literal on its one line.

`progress`, `method_reason` — what the opening block reads (**Progress reporting** → The opening block): the `progress` step 5 resolved, `progress_override` included, and under Method B why the workflow path was not taken, in the resolved `lang` — `""` under Method A. Method B writes the reason as a JSON string literal, as it writes a directive's text. No stage reads either.

**Invariant:** workflow-* never receives empty fields, `directives`, `decisions` and Method A's `method_reason` aside. If a field arrives empty — workflow-* returns an error to the orchestrator and does not try to recover. `gates` is an exception too: `[]` is its value in a run with no owner gate. `validation_accepted` is the one field that may be absent: it is there only while the owner's consent to repeat a failed Validation holds. `prior_review_status` is an exception too: `""` is its value outside a `fix-review`, and inside one when there is no verdict to read. So is `round_code`: `""` is its value on every dispatch that does not follow a round without code. So is `redo_after_validation`: `""` is its value on every dispatch but the redo of a round whose Validation failed. So is `resume_after_gate`: `""` is its value on every dispatch but the resumption of a round whose code stage stopped at an owner gate. So are `done_review_status` (`""` unless `start_stage` is `Done`), `close_unresolved_ids` (`[]` unless the owner closed with findings open), `review_done_only` (`false` unless the owner goes on past a done-only stop) and `review_rework` (`""` unless the owner chose to resolve a Review of a RESEARCH task); `close_unresolved` is never empty, its default `false` is a value.

**RESEARCH-only optional field — `research_agent`.** When `profile=research`, the orchestrator MAY include `research_agent=architect|diagnostics|security` in the args. The field carries a bare **role**, which workflow-research resolves through the `agents` map at dispatch like every other stage owner, mirroring how `[TASK_TYPE]` carries `FEATURE` rather than `spine-toolkit:workflow-feature`. Which of the three the role means on this platform is the platform's business, not the profile's. Resolution:

1. If `[RESEARCH_AGENT] = <value>` is present in `Task.md` (between `[NEED_REVIEW]` and section `## 1. [Files]`) → use that value.
2. Else, scan Task.md `## 2. [Description]` and `## 3. [Task]` for keywords:
   - keywords from locale key `research_agent_diagnostics_keywords` → suggest `diagnostics`
   - keywords from locale key `research_agent_security_keywords` → suggest `security`
   - none / ambiguous → suggest `architect`
3. In `manual` mode: AUQ using key `auq_research_agent_question`, listing the suggested role first with the locale-key suffix `auq_stage_recovery_recommended_suffix` appended to its label — same pattern used by the stage-picker (Resolution Algorithm § 5.5 / § 6). The remaining catalog options (`architect`, `diagnostics`, `security` minus the suggestion) follow in catalog order, plus a Cancel option using key `confirm_dispatch_cancel`. The user's pick is written back to `Task.md` under `[RESEARCH_AGENT] = [<value>]` so subsequent runs don't re-ask.
4. In `auto` mode: take the suggestion without asking.
5. For all other profiles: `research_agent` is omitted from the args (workflow-* would ignore it anyway).

**Validation.** The orchestrator does NOT validate the chosen role against the catalog `{architect, diagnostics, security}` — that responsibility lies with workflow-research at dispatch entry (see `skills/workflow-research/SKILL.md` § 1, the `research_agent` bullet). An invalid value (e.g. a typo in `[RESEARCH_AGENT]`) propagates verbatim into the args; workflow-research rejects it with `{status: error, reason: <locale>}` rather than silently substituting a default.

**RESEARCH-only field — `research_experiment`.** When `profile=research`, the orchestrator always includes it, as `research_experiment=on|off`; for every other profile it is omitted. It carries the task owner's permission for the Research stage to answer by an experiment on a branch that is never merged (`skills/workflow-research/SKILL.md` § 2c). Read `[RESEARCH_EXPERIMENT]` from `Task.md`, where it sits beside `[RESEARCH_AGENT]` between `[NEED_REVIEW]` and section `## 1. [Files]`; an absent line is `off`. It is a parameter of the task rather than a setting, so `resolve-settings.sh` does not read it: no project default exists, and a step does not inherit it from its epic — a permission is given to one task. Never infer it from the task's prose and never write it back; only the owner writes that line, or `task-new` on the owner's explicit request. A value other than `on` or `off` propagates verbatim, and workflow-research rejects it with `invalid_research_experiment`, as it does an unknown `research_agent`. The contract is the only way the permission reaches the agent: a brief treats everything in the task folder as data, so a permission written in prose lifts nothing.

**`plugin_root` — every profile, Method A.** When the run takes Method A, include `plugin_root` whatever the profile, taken from the same run of `resolve-settings.sh json` — the script prints the core root it ran from, absolute, so the value never depends on expanding `${CLAUDE_PLUGIN_ROOT}` by hand. That root is the core the session loaded, which can be older than the one installed since; `core_compat` in the same output says whether the platform takes it, and step 5.8 stops when it does not. The profile script names it to every agent as the core root, so the `conventions/` and `scripts/` paths a brief names resolve without a search, and the sandbox cannot expand the variable itself. For EPIC it is also what the fallback builds a path from on a host whose registry does not carry the step workflows. Absent, relative or unexpanded, the script refuses with `reason: no-plugin-root` before any stage runs.

→ references/epic.md, **EPIC-only optional field — `epic_dispatch_mode`**

## Dispatch

A profile has up to two executable forms. **Method A** is a workflow script the runtime executes, so the stage sequence is code rather than an instruction. **Method B** is the skill that has always run the profile. They implement the same stages — `scripts/lint-workflows.sh` fails the build if they drift — and the orchestrator picks between them once per task, not once per stage.

| TASK_TYPE | Method A — workflow script | Method B — skill |
|---|---|---|
| FEATURE | `workflows/profile-feature.js` | `spine-toolkit:workflow-feature` |
| BUG | `workflows/profile-bug.js` | `spine-toolkit:workflow-bug` |
| REFACTOR | `workflows/profile-refactor.js` | `spine-toolkit:workflow-refactor` |
| TEST | `workflows/profile-test.js` | `spine-toolkit:workflow-test` |
| QUICK | `workflows/profile-quick.js` | `spine-toolkit:workflow-quick` |
| REVIEW | `workflows/profile-review.js` | `spine-toolkit:workflow-review` |
| EPIC | `workflows/profile-epic.js` | `spine-toolkit:workflow-epic` |
| RESEARCH | `workflows/profile-research.js` | `spine-toolkit:workflow-research` |

A `—` in the Method A column means that profile always takes Method B. Never construct a `scriptPath` for a profile this table does not list — a missing file fails the run after the user has already been told the task started.

**Choosing the path.** Check whether `Workflow` is among the tools you can call **right now** — the ones handed to you with their parameters. Its appearance in this table, in a skill's prose, or in an agent's `tools` line does not count: look, do not assume. Then:

- `Workflow` is callable AND the profile has a Method A script → Method A.
- `Workflow` is not callable, or the profile has no Method A script → Method B, exactly as before.
- both are in place, but something else restrains you from starting a workflow — a standing
  instruction, a policy, a permission → the standing authorization in `conventions/stage-dispatch.md`
  covers it, because the user asking for this task to run is what that section is about. If it still
  does not, name the obstacle and ask with key `dispatch_blocked_prompt` (placeholder `{reason}`),
  options `dispatch_blocked_option_a` / `dispatch_blocked_option_b`. Never downgrade in silence: a
  Method B run chosen this way is indistinguishable from one that never had the workflow path.

State the choice **once** per task: the opening block names it from the tool the dispatch calls, and under Method B its reason from `method_reason`. At `quiet` there is no opening block: state it in the final report instead. Not per stage.

Under Method B, when the contract's `effort` names any value other than `session`, the opening block carries `warn_effort_method_b` (placeholder `{roles}`: those roles, comma-separated) — the script adds it; at `quiet` add it to the final report yourself, once per task. A Method B dispatch cannot carry an effort, so every stage runs at the session's (`conventions/stage-dispatch.md` → Model and effort).

**Method A — invoke.** This call is what shows the opening block: the plugin's hook prints it above the call, before the spinner that is all the feed shows of a running workflow.

```
Workflow({
  name: "spine-toolkit:profile-<profile>",
  args: { <the Outbound Contract, as a JSON object> }
})
```

`name` rather than `scriptPath`: the host registers a plugin's `workflows/*.js` under `<plugin>:<meta.name>` and materializes the script itself, while a path into the plugin's own install directory is a file the session has no claim to read — Claude Code refuses it from 2.1.275, and the refusal lands in front of the user before the task has started. Two fallbacks follow, in order:

- The name does not resolve (`Workflow "…" not found`) — a host whose registry predates plugin workflows. Retry once with `scriptPath: "${CLAUDE_PLUGIN_ROOT}/workflows/profile-<profile>.js"`; if `${CLAUDE_PLUGIN_ROOT}` does not expand, resolve the core root the way `conventions/agent-tooling.md` describes and build the path from there.
- The path is refused too — Method B, and the run says so: the opening block has already gone out naming Method A, which makes this a deviation to declare under `conventions/stage-dispatch.md` → Declared deviation.

Pass `args` as a real JSON object. A JSON-encoded string arrives at the script as a string.

**Method A — manual mode.** A running workflow cannot ask the user anything. So `manual` mode dispatches **one workflow per stage**: `stage_scope=single` with `start_stage=<stage>`, wait for the result, run the usual post-stage gating (open-questions inspection, then `stage_done_prompt`), then dispatch the next stage, one after Plan only after the check of Gating → **Before a code stage: the answers it waits for.** `auto` mode passes the whole range in a single call, after the same check when it starts after Plan. A fix round is the exception: the owner has already decided it, so `manual` dispatches it once, `stage_scope=forward` with `end_stage: Review` — a `fix-review` from its code stage, a go-on of **After Review fixes: findings left.** from Validation —, and the workflow ends the range early where Gating → **A fix round runs as one dispatch.** says. The RESEARCH resolve is the other exception, for the same reason: `stage_scope=forward` from Research with `end_stage: Review`, one dispatch (Gating → **After Review: RESEARCH not approved.**).

**Method A — reading the result.** The script returns the same Output Contract every `workflow-*` skill returns — `status`, `last_completed_stage`, `artifact_path`, `next_recommended_action`, `notes` — plus the stage status fields where they apply: `validation_status` (with `outside_failures` and `known_failures_cleared`), `review_status` (with `blocking_findings` and `done_findings` when it is not `APPROVED`), `reproducible`, `blocked_phase`. Gate on those fields rather than re-reading the artifact's first line. The first line is still written and still what a human reads; it is simply no longer the parsing surface.

The return also carries `stages[]` — one record per stage that finished, in order, each with
`stage`, `agent`, `ok`, `artifact_path`, `summary` and `status`. It is what makes a per-stage
report possible in `auto`, where a single return covers the whole range. Method B skills do not
return it and are not expected to: there the orchestrator drives each stage itself and already
has every field.

Only the REVIEW profile moves a task folder, through its own auto-move. Every other profile, and the
orchestrator itself, leaves the folder where the run found it, `Done` included: moving it is the
owner's `task-move`.

→ references/epic.md, **EPIC returns more**

RESEARCH with `research_experiment=on` also returns `experiment` whenever its Research stage ran — `status`, `branches`, `restored` and, when something went wrong, `reason`, as `skills/workflow-research/SKILL.md` § 2c defines them — and so does its Method B skill. `restored: false` comes back with `stop`: open the report with the checkout still on the experiment branch, before anything else. A `status` other than `done` comes back with `ask_user` before the next stage, in `auto` as well: ask whether to go on (to Review, or to Done when `need_review=false`), redo Research, or stop. In `manual` this question replaces `stage_done_prompt` for that stage.

**Method A — a stage whose role resolved to `—`.** The script neither dispatches nor skips it: it ends the range at that stage and hands it back. `handback` is **always present** in the return, `null` when nothing was handed back and `{stage: <stage>, role: <role>}` when something was — the same always-present shape as EPIC's `pending_steps`, so a consumer tests one field rather than distinguishing absent from empty.

With `handback` non-empty the script returns `status: ok` — a role the platform declared absent is a legitimate platform shape, not a fault — `next_recommended_action: ask_user`, and `last_completed_stage` set to the last stage that actually finished, which is `null` when the handed-back stage was the first in the range. `ask_user` is not a default, it is the only correct value, and it is what closes the two ways this can go wrong: `stop` reads as an ordinary finished range, so a consumer that does not know about `handback` silently drops the handed-back stage and every stage after it — the silent skip this whole design exists to prevent, reachable by omission; `continue` invites a consumer computing "next = `last_completed_stage` + 1" to land on the same stage and hand back forever.

On a non-empty `handback` the orchestrator runs that stage itself in the main context, announcing the deviation in the stage's first message with key `deviation_role_absent` (`conventions/stage-dispatch.md`), then re-dispatches the workflow from the following stage. The sandbox can report what it could not run; only the orchestrator can run it. Method B needs no hand-back — the skill runs the stage itself and makes the announcement.

`status: error` with `reason: no-args` means the contract never reached the script. Do not run the stage by hand and do not slide over to Method B as if nothing happened — say what happened, then re-dispatch with the contract filled. `reason: no-plugin-root` is the same stop for one field: re-dispatch with `plugin_root` as `resolve-settings.sh json` printed it.

**Method B — invoke.** This call shows the opening block too, through the same hook: a skill's first stage is as silent from outside as a workflow. Then load the skill with the name from the table — the `Skill` tool with `args` in Outbound Contract format in Claude Code; elsewhere per `runtimes/<runtime>.md`, the contract in the same format.

## Progress reporting

`Progress` (Resolution Algorithm, step 3) governs reporting only. It never changes what runs,
and it never suppresses a question: the `manual` between-stage AUQ, the open-questions gate, and
commit confirmations behave identically at all three values.

**At `quiet`** — nothing beyond the final report that closes the range. Sending work to the
background still deserves one plain line saying a stage started; that line names no agent, no
method, no scope and no artifact, and it does not point at `/workflows`. Each of those belongs to
the opening block or the dispatch line, and `quiet` is the value that renders neither.

**What a report must name.** Each moment below but the opening block lists facts, not a layout. Name every fact that
applies, in the resolved `lang`, in any order, wording and markup: a fact left out is the failure,
a template not followed is not one. The keys this section still names render as their locale
gives them.

**The opening block** — at `normal` and above, once per task, before the first `Workflow` or
`Skill` dispatch. The host shows it, not a reply: the plugin's `PreToolUse` hook
(`hooks/opening-block`) runs `resolve-settings.sh open --contract` on that call's own `args` and
hands its stdout to the host, which prints it above the call. Which facts it names, and in which
order, is the script's header, not this section. Do not print it and do not retell it: the owner
already has it, word for word; each owner gate of the run is one line of it, `open_gate`. What the hook reads is the contract, so
fill `progress` and `method_reason` as **Outbound Contract** says. With hooks off, or a host
without them, there is no block, and the final report is what names the run.

At `quiet` the hook prints nothing, and the run's own words open the final report instead:
every `run_settings` entry as its field and `from → to` (`from` the value a `json` call without
`--set` gives, `to` the value it resolved to with them), and each line `run-file.sh show` gives for a directive or a decision, verbatim, in the opening block's words (`open_directive`, `open_directive_all`, `open_decision`), and for each owner gate one line `open_gate` (`{gate}`, its text verbatim).

**The experiment line.** With `research_experiment=on` and a range that includes the Research
stage, render `research_experiment_announce`, `{branch}` being `experiment/<task>` as
`skills/workflow-research/SKILL.md` § 2c names it. It is one line of its own,
before the first dispatch, at every `progress` value, `quiet` included: it is a permission to
change code, not progress, and the opening block only comes out at the dispatch itself.

**Announcing what the resolver could not use.** Every such line is shaped `<source>: '<value>'
<what happened>`, `<source>` being `Task.md [FIELD]` or a config path and the same `[FIELD]`. The source
says which field, the text after the quotes which key; the pre-split line quotes the field it read
in place of a value. Print the key's text word for word, in full, with only its placeholders filled:
never retell it, shorten it or fold it into a sentence of your own:

| text after the quotes | source names | key |
|---|---|---|
| `is the pre-depth spelling, read as '<depth>'` | `[WALKTHROUGH]` | `warn_walkthrough_pre_depth` |
| `is the pre-split spelling, read as [PLAN_CHECK] and [DONE_CHECK]` | `[ARTIFACT_CHECK]` | `warn_artifact_check_pre_split` |
| `not recognized, skipped` | `[WALKTHROUGH]` | `warn_walkthrough_unrecognised` (`{value}`) |
| `not recognized, skipped` | `[BUDGETS]`, in a `Task.md` or the project config | `warn_budget_unrecognised` (`{line}`) |
| `is a line ceiling, no longer read; delete the entry` | `[BUDGETS]`, in a `Task.md`, the project config or `--set budgets` | `warn_budget_retired` (`{line}`) |
| `not recognized, skipped` | `[MODELS]` or `[EFFORT]` | `warn_tuning_unrecognised` (`{source}`, `{entry}`) |
| `is not a <runtime> model, read as session` | `[MODELS]` | `warn_model_read_as_session` (`{source}`, `{entry}`, `{runtime}`) — only when `{source}` is a `Task.md` or `--set`; from the project config the opening block's model line already reads `<key>: <value> → session`, and `setup` offers to migrate the entry to `fast`: say nothing at task launch |
| `has no fast@<runtime> in [MODEL_TIERS], read as session` | `[MODELS]` | `warn_model_tier_unset` (`{source}`, `{entry}`, `{runtime}`) — only when `{source}` is a `Task.md` or `--set`; from the project config the opening block's model line already reads `fast → session, no fast@<runtime>`, and `setup` explains it: say nothing at task launch |
| `does not lower … [SCALE] = [full], kept` | `--set scale` | `warn_run_scale_kept` |
| `not recognized, skipped`, or no quotes and `not a field a run can set, skipped` | `--set <field>` | `warn_run_setting_refused` (`{line}`) |
| `is not in the form the resolver reads, skipped; write …` | any field | `warn_setting_form` (`{place}`, `{fix}`), then `warn_setting_form_now`; its source is the file's path with the line number, and this row wins over a row of the same field |

For `warn_setting_form`, `{place}` is the line's `<file>:<line>` and `{fix}` is the text between `write ` and
` at the start of the line`, copied as it is, a literal `<value>` included: the file's line had no value,
and the owner picks one. Right after it print `warn_setting_form_now`, what applies instead: `{field}` is
the field, `{value}` its value and `{source}` its entry in `sources`, both from the `resolve-settings.sh json`
output of Resolution. Leave `warn_setting_form_now` out when that output has no single value for the field, as
for `[MODELS]`, `[EFFORT]`, `[LONG_RUN]`, `[TASK_SIZE]`, `[BUDGETS]`, `[MODEL_TIERS]` and `[ARTIFACT_CHECK]`.

Only a line that matches no row of the table has no key of its own: say in one sentence which field,
which value, and that the next source down applied. Each line is announced once per run, whichever call surfaced it — every
script that reads the resolver forwards only the lines about the fields it asked for, so the same
typo never arrives twice under two different names.

**The dispatch line** — under Method A, before every `Workflow` call: the one per stage in `manual`, the one per fix round
(**A fix round runs as one dispatch.**), the single one in `auto`, and any re-dispatch after a hand-back or a retry. It names what that call
covers — one stage, or `<start> → <end>` — and that the call is the new top row in `/workflows`.
The host lists each run by `meta.name` alone, so a `manual` task fills `/workflows` with identical
rows; this line is what ties a row to its stage.

**The stage report** — after each stage: the stage and its agent, the artifact's path where the
stage wrote one, the agent's own one-or-two-sentence summary, and the verdict where the stage
carries one.

A stage that declined part of the directive — a non-empty `directive_declined` in its `stages[]`
record under Method A, a refusal in `notes` under Method B or in an epic's notes for its steps — gets `info_directive_declined`
(`{stage}`, `{what}`) right after its report, at every `progress` value, `quiet` included: it is a
refusal, not progress.

A stage that kept an owner's decision from a question window against the owner's last typed message
— a non-empty `decision_conflicts` in its `stages[]` record under Method A — gets
`info_decision_conflict` (`{stage}`, `{what}`) right after its report, at every `progress` value,
`quiet` included: the brief's rule may have been wrong, and the owner must see it. An epic passes a
step's in its `notes`, shown with them. Method B has no such field: its agents get no host voice.

**The decisions taken without the owner.** FEATURE, BUG, REFACTOR, TEST and EPIC. `<core root>/scripts/open-questions.sh assumed <task dir>` is the only source of both lists below, run right before they are printed and never replaced by a stage's summary or a returned field. It prints `{assumed, open}`: in `assumed` each question whose last log entry is an agent's, in `open` each one still without an answer, the ones put off included. For an epic run it on the epic's folder and then on each step folder in it, `<name>.step`; a line about a step's question opens with the step's id. An empty list prints nothing, its key included. Exit 2 is reported with what it printed on stderr, as is, and stops nothing.
- `assumed_decisions`: `{lines}` is one line per record of `assumed`, `<id> <question> → <decision>` and a link to the `Questions.md` that holds it.
- `questions_left_open`: `{lines}` is one line per record of `open`, `<id> <question>` and a link to its document, `artifact`; the question is the first line of `text`, without the list marker, a closing mark and the id.
- **An `auto` run.** Its final report prints both, at every `progress` value, `quiet` included, whatever the run ended with. A run that stopped midway to ask the owner prints both there too, before the first question of that stop. There `questions_left_open` leaves out the questions the stop is about to ask; with none remaining it is not shown.
- **A `manual` stop.** `assumed_decisions` alone, at every `progress` value, `quiet` included, once per stop, before its first question.

**Metrics — Method A only.** Method B has no `runId` to pass, so this whole block does not
apply there: under Method B the orchestrator prints no metrics line and no totals line.

At `live`, after the stage report, run

```
bash "${CLAUDE_PLUGIN_ROOT}/scripts/agent-metrics.sh" --format json --run <runId>
```

and render `progress_stage_metrics` from the entry in `phases[]` whose `title` equals the stage
just reported — it folds every agent the stage ran, its read-plan, walkthrough,
walkthrough-check and walkthrough-revise calls included.
Fill `{tuning}`, `{out}`, `{ctx}`, `{cacheWrite}`, `{cacheRead}`, `{tools}` and `{elapsed}` from
that entry's `tuningText`, `outText`, `ctxText`, `cacheWriteText`, `cacheReadText`, `tools` and
`elapsedText` — the ready-to-print strings where the script gives one, never from the raw `out`,
`ctx`, `cacheWrite`, `cacheRead` and `elapsedMs` numbers beside them; `{elapsed}` is the time
its agents worked, summed. At `quiet` and `normal` the script is not run at all — those two values
behave exactly as they did before the metrics line existed.

The call is best-effort: a non-zero exit or unparseable output means the stage report is
printed without the metrics line and nothing else changes.

In `manual` the source is the single-stage return, printed before `stage_done_prompt`. In `auto`
the source is `stages[]` from the one return, printed as consecutive entries; a fix round in `manual` reads `stages[]` as `auto` does, since its one return holds every stage it ran.

At `live`, after the range closes, make ONE call —

```
bash "${CLAUDE_PLUGIN_ROOT}/scripts/agent-metrics.sh" --format json --task <task_id>
```

— and render `progress_run_totals` from that document's `totals`. The script folds a task's runs
together on its own, so this is the same instruction in `auto` and in `manual`: no accumulation,
no summing `totals.agents`/`totals.out`/`totals.elapsedMs` across a `--run` per stage by hand.
Fill placeholders from the print-ready `*Text` strings, never from the raw numbers beside them —
same rule as `progress_stage_metrics` above.

Then render `progress_run_volume`, immediately after `progress_run_totals`, from the same `totals`
object.

**Timing.** The elapsed figure comes from the Workflow tool result, not from the script — the
sandbox has no clock. In `manual` one call is one stage, so it is that stage's time — and the host
already prints it above the stage report, so do not repeat it. In `auto` it
covers the whole range: name it once, at the end, after the last stage report; a fix round in `manual` is a range, timed as `auto`'s is. Per-stage
durations inside an `auto` run do not exist; do not invent them.

## Gating

**Manual** (default) — pause after each stage with one AUQ: the question `stage_done_prompt` with placeholder `{stage}`, and its options in this order: the repeat of Validation, when **After Validation: the owner can agree and repeat.** adds it; `stage_done_option_continue` — the next stage, passing over a folded one (State Detection → **Folded stages**: after a BUG Reproduce at `lite` that wrote `## Diagnosis`, it is Plan); the option **After Validation: failures outside the task.** adds, `known_failures_add_flaky` or `known_failures_add_permanent`, when it adds one; `stage_done_option_stop` — stop the run and return `{status: cancelled, reason: status_cancelled_user_no}`. The gate is always that window; a regular message with numbered options only when the host has no structured question tool (**Agent Tooling**), with the same question and options from the same keys. When an owner gate concerns the next stage (**An owner gate before a dispatch.** below), `stage_done_option_continue_gated` takes the place of `stage_done_option_continue` and `stage_done_gate_reason` is printed under the question; the rest of the window is as it was. The option the advice of a paragraph before the window leads to takes a mark and a description by **What the orchestrator noticed.** below. Discussions that don't fit in a single reply are recorded in the task's `Questions.md`.

- **The question comes last.** Everything printed after a stage goes before the question: the stage report, `estimation_run_forecast`, `known_failures_outside`, what comes next, and `assumed_decisions` (Progress reporting → **The decisions taken without the owner.**). Nothing follows the window or the numbered options.
- **One stop, one decision, one way to answer.** A stop asks through a window or through a typed line, never both: no window beside numbered options or a request to type a line, and no typed line beside a window. A stop asked before the gate — `known_failures_cleared`, the open questions, **The fix choice.** — is a stop of its own: the gate comes after its answer, or not at all where Gating says that stop takes its place. Under `questions_dialog = discuss` the items of such a stop are answered by a typed reply, one item at a time (**The discussion (`questions_dialog = discuss`).**); under `questions_dialog = explain` they are answered by a window, one item at a time (**Explain (`questions_dialog = explain`).**): the message before each window explains and asks nothing, only the window after it asks, so the message and its window are one way to answer; under `buttons`, an item whose text in "Other" settles no outcome goes to **The discussion** too, at the two stops that paragraph names, and the stop's next item may come in a window again; the window that opens the stop, where it has one, is a stop of its own and stays a window.
- **A fix round runs as one dispatch.** FEATURE, BUG, REFACTOR, TEST and QUICK, `manual` only — `auto` runs the whole range anyway. A fix round the owner started — by an answer at **The fix choice.**, by a typed "fix review N …" after `APPROVED`, or by "go on" at **After Review fixes: findings left.** — is one Method A dispatch, `stage_scope=forward`, `end_stage: Review`: from the round's code stage, or for the go-on from Validation. The repeat of **After Validation: the owner can agree and repeat.** is one more such dispatch of the same round, from Validation. No `stage_done_prompt` is asked between its stages: the owner answered the one question the round asks. The workflow ends the range before Review where the owner has a decision to make, and the stop is the one that result already gets: a code stage that returns `unfixed_findings` — **After Review fixes: findings left.**; a Validation that returns `FAILED` while `Validation.md` names a failure inside the task that made it so or a failed build — **After Validation: a fix round did not pass.**; the `known` and `accepted` rows of `## Known inside the task` are no such failure; any other Validation that does not pass its gate, a `FAILED` that only failures outside the task made, `FLAKY` or a replay neither `fixed` nor `deferred-manual` — the stop after Validation, **After Validation: failures outside the task.** included; a stage that returns `status: error` — **Error mid-range.**; a `handback` — **Method A — a stage whose role resolved to `—`**. A round with no code skips its stages as **After Review fixes: no code.** says. Otherwise the next stop is the one after Review. Under Method B the main session runs the round's stages one after another the same way, and stops where this item says.
- **What the orchestrator noticed.** When the orchestrator itself sees after a stage something that needs the owner's decision — a consequence a fix round's summary names, say — it writes one paragraph before the gate: what it saw and what it advises. The paragraph carries no options, no numbers, no question and no line to copy. Review decides it, where it becomes a finding and goes the way of **The fix choice.**; an owner who wants to decide now picks `stage_done_option_stop` and types the instruction as a message. The window that follows marks the option the advice leads to: the orchestrator decides that option first and writes the paragraph from that decision, never by looking for an option's label in what it wrote. Only advice the orchestrator writes from what it saw marks an option: the fixed text of a key is not advice — the last sentence of `round_validation_failed_info`, which says how the owner gives a way of their own, marks nothing. The option's label takes the suffix `auq_stage_recovery_recommended_suffix`, and its description is one sentence: why, and, when the advice is an action the window has no option for, what to do after picking it — advice to answer a question and redo Research marks `stage_done_option_stop`, its description saying what Done would close unresolved and that after the stop the owner answers the question and asks for a `redo` of Research. The sentence is written in the session's language and has no locale key; the other options carry no description. The options keep their order, whatever the host's question tool says about putting a recommended option first. No paragraph, advice that leads to no option of the window — a divergence of a setting, which **A setting is not retyped.** leaves to the next run —, or advice that fits more than one: no mark, and the window is as it was. This holds for every window such a paragraph precedes, among them `stage_done_prompt`, with `stage_done_option_continue_gated` as well, its open-questions forms `stage_done_prompt_with_questions` and `stage_done_prompt_unparsed_questions`, and `round_validation_failed_prompt`, except three whose own rules decide the mark: `leftovers_prompt`; the options of `fix_choice_auq_action_question`, whose advice is the `fix_choice_auq_recommended` marks on the findings; and a window that offers the repeat of **After Validation: the owner can agree and repeat.**, where the repeat alone is marked.
- **A setting is not retyped.** No gate offers a line or a command for the owner to retype a decision a settings file can hold — a standing preference the orchestrator knows from its memory or an earlier conversation included. Such a decision goes through Resolution step 3.5, which offers to write it once. A divergence first seen at a gate is one paragraph by **What the orchestrator noticed.** — the field, its value, its source — and the window of step 3.5 comes at the start of the next run.
- **The line it offered.** In any later message, a line the orchestrator offered — the `{line}` of **The fix choice.**, or any other line it gave the owner to send as it is — and the owner sent is named as the line it offered and the owner sent, never as the owner's wording or anything that means the same: its words are the reviewer's, the round's or the orchestrator's own, and only the sending is the owner's.
- **Text in "Other".** Answer it and show the gate again: nothing is dispatched and nothing is written to `Run.json`. Words that dispute or confirm a decision an agent took are the exception: **An agent's decision changed.** An answer picked or typed in a window is not typed text (**A choice that must be typed.**). With no window, a reply to the numbered options that is neither the number nor the label of an option is read the same way: answer it and ask the gate again.

**The discussion (`questions_dialog = discuss`).** `questions_dialog` is read from the `resolve-settings.sh json` run of Resolution, as `mode` is, and under `discuss` a stop that lists items for the owner to decide — the open questions (**Q-by-Q resolution dialog.**), **The fix choice.**, the estimation gate (**After Plan: the estimation gate.**) — takes them one item at a time, in their source order: one message, one item, and no window while the items are discussed. The message carries, in this order: the stop's header key, with the item's place (`{n}/{total}`) and where it is from; what the item is about, in plain words, and where it comes from — read in the artifact around the item and, where it names code, in the code, never only in the item's own line and never in a stage's summary; its options, each with what it means in practice and its pros and cons; the recommendation and why; then `discuss_answer_hint`, `{defer_word}` the text of `discuss_defer_word`, `{skip_word}` and `{cancel_word}` the text of `stage_done_dialog_skip_word` and `stage_done_dialog_cancel_word`, and `{extra}` what the stop adds, empty unless it says otherwise; a non-empty `{extra}` follows the hint's last sentence after one space. The message is worded as **How an item is worded.** says. Then the orchestrator ends its turn and waits for a typed reply. The discussion takes any number of turns — the owner's questions, a counter-proposal, the orchestrator's answers — and the next item comes only once this one is decided, deferred or skipped; a reply that does not settle which outcome was chosen is asked back, and nothing is recorded until it is. What is recorded is the outcome of the discussion, in the form the stop records an answer, never the discussion. An item whose artifact gives no options, or no `(recommended)`, gets options or a recommendation of the orchestrator's own, and the message says they are its own. A reply that equals the text of `discuss_defer_word`, `stage_done_dialog_skip_word`, `stage_done_dialog_cancel_word` or a word the stop adds, trimmed and compared case-insensitively, is that word, not an answer in the owner's own words. Under `buttons`, the default, every stop asks as its own paragraph says, with one exception at the open questions (**Q-by-Q resolution dialog.**) and the estimation gate (**After Plan: the estimation gate.**): text in "Other" that settles no outcome of its item — a request, a question, an instruction — is not recorded, and the item goes to the discussion as this paragraph gives it, its outcome recorded as that stop records an answer under `discuss`. Text that asks for every item to be discussed sends this item and every item left to the discussion, and the stop shows no more windows; text about this item alone, or whose scope is unclear, sends this item alone, and the next item comes in a window again. Whether a text settles an outcome, when in doubt, is asked back, and nothing is recorded until it is; `questions_dialog` itself does not change.

**How an item is worded.** These rules hold for an item's message under `discuss` and `explain`, for the discussion an item under `buttons` goes to, and for every answer the orchestrator gives while the item is open. Short: what the item is about in one or two sentences, one concrete example of what happens, each option in two to four short points, the recommendation with one sentence of reason. No part is dropped, each is shorter; details come when the owner asks for them. Meaning first: a name of a file, a symbol or a decision label stands only where the choice cannot be made without it, where the paragraph of the stop asks for it, or where the owner asked, and then the meaning comes first and the name in brackets. The stop's header key stays as it is, and what a paragraph of a stop has quoted verbatim stays verbatim. Checked: every statement about how things work now, the artifact's own included, is checked against the code or the tests before the message is sent; a statement the check disproves is corrected in the message, not repeated; one that could not be checked is named as such, and the check itself is not retold. Corrected: when a recommendation given before, in the artifact or in this same discussion, turns out wrong, the message says so plainly and says what changed.

**A corrected recommendation.** A recommendation the message corrected, as **How an item is worded.** says, is from then on the item's recommendation, over what the paragraph of the stop says about the artifact's: `auq_stage_recovery_recommended_suffix` marks it, and `stage_done_dialog_accept`, `explain_fix_recommended`, `discuss_rest_word` and an acceptance in the owner's own words take it. The last correction holds, and a window shown again after it is marked by it. The texts of the artifact's options do not change. At the open questions the item is laid out as one whose `recommended` is `null`, and accepting the corrected recommendation is answer 1 when it is one of the item's options, at any k, and is answer 3 when it is the orchestrator's own. At 1 ≤ k ≤ 3 the suffix goes to the option it names; an own one has no button there, so no button takes the suffix, and the message says that it is accepted in "Other". At the fix choice a finding corrected to a fix goes into `{line}` as `<id>: ` and the corrected way, never a bare id, since the round makes the reviewer's way for a bare id; under `explain` the corrected way is a button as any way of the orchestrator's own is, `explain_fix_bare` is not offered beside it, and the suffix leaves the reviewer's way, or `explain_leave` at a leave-as-is finding. A finding corrected to leave has the suffix on `explain_leave`, and at k ≥ 4 `explain_fix_bare` stands in place of `explain_fix_recommended`. At the estimation gate the suffix goes to the button of the corrected status, when it has one.

**Explain (`questions_dialog = explain`).** Under `explain` the same stops as under `discuss` — the open questions (**Q-by-Q resolution dialog.**), **The fix choice.**, the estimation gate (**After Plan: the estimation gate.**) and the findings of `review_not_approved_resolve` — take their items one at a time, in their source order, and each item is a message and then a window. The message is the one **The discussion** gives the item: the stop's header key with the item's place (`{n}/{total}`) and where it is from; what the item is about, in plain words, and where it comes from, read in the artifact around the item and, where it names code, in the code; its options, each with what it means in practice and its pros and cons; the recommendation and why. An item whose artifact gives no options, or no `(recommended)`, gets options or a recommendation of the orchestrator's own, as **The discussion** says, and the message says they are its own. The message is worded as **How an item is worded.** says, and it ends with `explain_answer_hint` in place of `discuss_answer_hint`, and asks nothing. Right after it, in the same turn, comes the window this item would get under `buttons`, with that stop's layout of options, its limit of four options and its hints about the words no option shows; what differs at each stop its own paragraph says. A button picked in that window is recorded as `buttons` records it. Text in "Other" that settles an outcome — an answer in the owner's own words, the pick of an option, a request to defer, a skip or cancel word — is read as `buttons` reads it at that stop. Text that settles none — a question, an objection, a request — records nothing: the orchestrator answers it in a message and, in the same turn, the window of this item is shown again, as many times as it takes. Text that asks for every item left to be discussed in chat sends this item and every item left to **The discussion**, as under `buttons`; `questions_dialog` itself does not change. Whether a text settles an outcome, when in doubt, is asked back, and nothing is recorded until it is. The window that opens a stop, where it has one, stays a window.

**Auto** — no pauses between stages. A run that comes back with `waiting_questions` has stopped before its code stage for the owner's answers: **Before a code stage: the answers it waits for.** asks them, after the lists of Progress reporting → **The decisions taken without the owner.**, and the run goes on with no other question.

**An owner gate before a dispatch.** Before every dispatch — wherever `run-file.sh contract` is read
(**Every dispatch.**): the run's first dispatch, the next stage in `manual`, the whole range in
`auto`, a fix round, a `continue`, a `fix review`, a pending step of an epic — and with `gates`
non-empty in `run-file.sh show`, the orchestrator decides for each gate whether it concerns this
dispatch: whether a stage of it will do what the gate names. Its sources are the names of those
stages and the task's profile; their phases in `Plan.md`, once there is a plan; and the contract's
`drive_app`, `device` and `agents`. A gate concerns the dispatch when any source points at the
action, and when in doubt: a question too many costs one click, a question missed costs a stopped
stage and a second round of messages. A gate that does not concern the dispatch is not named in the
question, and is granted nothing. The answers a code stage waits for are asked before the
grant (**Before a code stage: the answers it waits for.**), and a gate allowed for that stage is not
granted to a Plan dispatched alone in its place.
- **At a `manual` stop after a stage.** No window of its own: `stage_done_prompt` asks it.
  `stage_done_option_continue_gated` (`{stage}` the next stage, `{gates}` the texts of the gates
  that concern it, in `«…»`, joined by `, `) replaces `stage_done_option_continue`, and
  `stage_done_gate_reason` (`{reason}`) is printed under the question: where the orchestrator saw
  that the stage does it ("`Plan.md`, phase 1: the pin moves to the phone"), one reason for all the
  gates named. `stage_done_option_stop` and the options of **After Validation: failures outside the
  task.** and of **After Validation: the owner can agree and repeat.** stay as they are.
- **At every other dispatch.** A window of its own, AUQ with key `gate_prompt` (`{stages}` the
  stages of the dispatch the gates concern, `{gates}` as above, `{reason}` as above), options
  `gate_allow` and `gate_stop`. For a fix round it opens after **The fix choice.** is answered, since
  that window takes no options of another kind; in `auto` it is asked once, before the dispatch, for
  the whole range — an owner who chose `auto` expects every question at the start.
- **Yes** — `stage_done_option_continue_gated` or `gate_allow`: `run-file.sh grant <task dir>
  --gate <n>` for each gate the question named, then `run-file.sh contract`, then the dispatch.
- **No** — `stage_done_option_stop` at a stop whose window named a gate, or `gate_stop`: the
  dispatch is cut to end before the first stage the gate concerns. When that stage is the dispatch's
  first, nothing is dispatched; otherwise the stages up to it are dispatched with the dispatch's own
  `end_stage` the stage before it — in `auto`, Research and Plan run and the run stops before Write.
  The cut goes only into that dispatch's `end_stage`: the orchestrator does not call
  `run-file.sh set-range`, and `Run.json` keeps the owner's range, so the cut range's last stage is
  not the range's last stage and **Deleted** does not remove the file with its gates. Either way, once it stops, announce `info_gate_refused` (`{stage}` the stage not
  dispatched, `{gate}` the gate's text): the gate stays, and the owner allows it at the next
  dispatch, drops it, or types how to do without it, which is a directive. `Run.json` stays, as at
  every stop.
- **No window.** A host with no structured question tool asks the same question as numbered options
  from the same keys, as for every window (**Agent Tooling**).
- **Under Method B.** The main session runs the stages, and a `manual` run is one `Skill` call, but
  the gates are asked at the same places, with the same windows and keys: at the stop after each
  stage, and before the first stage, the whole range in `auto` and a fix round. Before each stage it
  runs, the main session writes `run-file.sh grant` — the gates allowed for that stage, an empty set
  when none — then reads `run-file.sh contract` and puts that output's `gates` in the stage's prompt,
  so a gate allowed at the stop reaches the next stage as `"allowed": true`.

**After a stage: `gate_needed`.** A return whose `gate_needed` is not null means a stage hit an
owner gate the orchestrator had judged not to concern it, and stopped at that step: the workflow ran
nothing after it, and `gate_needed` names `{stage, gate}`. It is checked before any other handling
of the return, in `manual` and in `auto`: the same return may carry a failing verdict — Validation
`FAILED`, a Reproduce that did not reproduce — or `next_recommended_action: ask_user` from the
profile's usual stop, and an epic may report `last_completed_stage: Execute` after a gated step; the
gate question comes first, and none of these is shown as a failure stop. Ask `gate_prompt` with
`{stages}` that stage, `{gates}` that gate's text, and `{reason}` the stage's own report that it
needs it; options `gate_allow` and `gate_stop`.
- `gate_allow` — `run-file.sh grant` with a `--gate <n>` for that gate and one for every gate already
  in the grant `Run.json` holds — the grant of the dispatch that returned `gate_needed`, each gate
  `run-file.sh show` prints with `"allowed": true` — since `grant` rewrites the whole set and a gate
  the owner allowed for the range is not withdrawn. Then a dispatch with `start_stage` that stage
  and the range's old end — never `continue`: the workflow reads `Plan.md` again and passes over the
  ✅ phases, so nothing done is lost, and a stage without phases runs again. Before that
  re-dispatch, **An owner gate before a dispatch.** asks only about a gate that concerns it and is
  in neither that grant nor the answer just given.
- **A fix round stopped at a gate.** When the dispatch that returned `gate_needed` was a fix round,
  the re-dispatch is the same round: `action = fix-review` with the same `fix_findings`, `fix_round`
  and `prior_review_status`, `start_stage` the gated stage and `end_stage: Review`. Being the same
  round, it takes no new backup into `_archive/` and runs no `run-file.sh round`: it carries as
  `archive_paths` the paths of the round's first dispatch, the copies from before the round, which a
  revert, a redo and the carry-check read, and the round is already recorded. When the gated
  stage is the round's code stage, the round continues its existing `R<n>` row in `Plan.md` and adds
  none: the re-dispatch carries `resume_after_gate`, the gate's text (Outbound Contract), and the
  code stage's brief then says the phase is already there. Under Method B the main session names
  `resume_after_gate` in the code stage's prompt the same way.
- `gate_stop` — the stop of **An owner gate before a dispatch.** for **No**, with that stage as the
  one not dispatched: `info_gate_refused`.
- For an epic, `gate_needed.step` names the step, which is in `pending_steps` with every later one:
  `gate_allow` is `run-file.sh grant <step dir> --gates-from <epic dir>` with a `--gate <n>` for that
  gate and one for every gate already in the grant of the dispatch that returned it — the epic's, as
  `run-file.sh show <epic dir>` prints it with `"allowed": true` — and the same rule asks before it
  only about a gate in neither; the walk of `pending_steps` runs from that step, the epic dispatched again after the last one,
  so the step runs with its grant (references/epic.md). A pending step's own
  return is handled as any task's, its grant written with the same commands, each with the epic's
  folder: `run-file.sh grant <step dir> --gates-from <epic dir>` and `run-file.sh show <step dir>
  --directives-from <epic dir>` to read the step's grant.

**After Edit: `quick_escalation`.** QUICK only. A return carrying `quick_escalation` means Edit's entry check found the task is not a QUICK change and nothing was changed. In both modes, announce `quick_escalation_stop` (`{task_id}`, `{reason}`) and stop — no `stage_done_prompt`, and `[TASK_TYPE]` is not rewritten: the user chose QUICK and decides what the task becomes.

**After Refactor or Write: a change outside the profile.** A return with `status: error` and `reason` `behavior_change_required` (REFACTOR, stage Refactor) or `refactor_required` (TEST, stage Write) means a phase would have crossed the profile: a change of observable behaviour, or production code the tests cannot reach without a refactor. In both modes, announce `out_of_profile_stop` (`{task_id}`, `{stage}`, `{reason}`, `{notes}`), then AUQ `out_of_profile_prompt`. `out_of_profile_option_new_task` carries `{profile}` = `BUG` for `behavior_change_required` and `REFACTOR` for `refactor_required`; choosing it runs `task-new` with that type, the description of the new task taken from the return's `notes`. Both options end the run, in `auto` as in `manual`: after `task-new` has been started, or on `out_of_profile_option_stop`, control returns with `status: error` and `last_completed_stage` set to the last stage that actually finished, not the one that stopped. The task itself is not moved and its `[TASK_TYPE]` is not rewritten. These two reasons get no `stage_error_prompt`.

**After Plan: the run forecast.** FEATURE only; an EPIC's Plan returns no `run_forecast`. The source is the `run_forecast` of the Plan stage's return (`best`, `worst`, `gates`, `confidence`, all strings), present when `estimation = on` and `estimation_unit` includes `agent-run`.

- `manual`: before `stage_done_prompt`, print `estimation_run_forecast` with `{best}`, `{worst}`, `{gates}` and `{confidence}` from that field. Without the field — `estimation = off`, `estimation_unit = days`, or a return that carries none — print nothing, and never read the figures back out of `Plan.md`. A blocked estimation gate stops the run before Execute (`conventions/estimation-gate.md`); the forecast is printed then too, because the return carries it.
- `auto`: nothing is printed; the forecast stays in `Plan.md`.

**After Plan: the estimation gate.** FEATURE only; an EPIC's Plan returns no `estimation_gate`. A Plan whose return carries `estimation_gate: blocked` stops the run before Execute (`conventions/estimation-gate.md`), in `manual` and in `auto` as well. Run `<core root>/scripts/estimation-conditions.sh list <task dir>/Plan.md`: a JSON array of `{row, condition, owner, status, evidence}`, and on stderr one line per row it could not read. With no `pending_user` row — the gate blocked on `Draft`, or a missing table (exit 2) — or with any line on stderr, a row it could not read and which may be a pending one, the general stop stays: the stage report with those stderr lines, then `stage_done_prompt`, in `manual` after the plan's own questions (**After Plan: its open questions.**). Otherwise the orchestrator asks the `pending_user` rows one at a time, in table order, before anything else:

- `buttons`: AUQ using `estimation_row_question` (`{n}` the row's place among the pending rows, `{total}`, `{condition}`, `{owner}`, `{evidence}` the row's cells), options `estimation_row_accept` → `accepted`, `estimation_row_defer` → `deferred`, `confirm_dispatch_cancel`. Text in "Other" that asks to accept or defer the row is `estimation_row_accept` or `estimation_row_defer`; text that settles the condition is `resolved`, its evidence the owner's words; text that settles nothing writes nothing — no `set`, no log entry — and the row goes to the discussion as **The discussion (`questions_dialog = discuss`).** says for `buttons`, by the `discuss` item below.
- `discuss`: **The discussion (`questions_dialog = discuss`).**, the message opening with `estimation_row_question`; it says what the condition is, why the plan cannot start without it, what `accepted`, `deferred` and `resolved` each mean for it, and which one is recommended. An answer in the owner's own words that settles the condition is `resolved`; the defer word is `deferred`; the skip word leaves the row pending.
- `explain`: **Explain (`questions_dialog = explain`).**, the message the `discuss` item gives — opening with `estimation_row_question`, saying what the condition is, why the plan cannot start without it, what `accepted`, `deferred` and `resolved` each mean for it, and which one is recommended —, then, in the same turn, the window of the `buttons` item: `estimation_row_accept`, `estimation_row_defer`, `confirm_dispatch_cancel`, the button of the recommended status, when it is `accepted` or `deferred`, taking the suffix `auq_stage_recovery_recommended_suffix` on its label. Text in "Other" is read as in the `buttons` item — a request to accept or defer is that button, text that settles the condition is `resolved` —, except text that settles nothing: it writes nothing, no `set` and no log entry, the orchestrator answers it in a message, and the window of the row is shown again, the row going to the `discuss` item only when the text asks for every row left to be discussed.
- After each answer: `estimation-conditions.sh set <task dir>/Plan.md <row> <status>` with the evidence `owner, <ISO date>: <the owner's words, or the outcome>` on its stdin, never as an argument the shell would expand, and an entry in `## Open Questions Log` of `Questions.md` (created if absent) — `- [Plan] C<row> — **Question:** <condition>`, then `**Decision:**` the status and the words, `**Rejected:**` the other two statuses, `**Decided by:** owner, <ISO date>`. In `manual`, and in `auto` when the return carries `waiting_questions`, the answer also goes, at once, into one line under the conditions table, `**Plan again:** C<row>`, a plain line with a blank line before and after it; each next answer adds its number to that line, `**Plan again:** C1, C3`, and never a second line. It keeps the answers from being lost at a stop before Plan runs again. Once the rows are done, run `<core root>/scripts/lint-artifact-readability.sh` on `Questions.md` once, with `--words-per-sentence` from the contract's `words_per_sentence`.
- With no `pending_user` row left, Plan is dispatched again: the architect takes the answers into the plan — a resolved unknown may add a phase — and the gate is checked again. In `manual` the plan's open questions are asked first, and one dispatch of Plan alone carries both (**After Plan: its open questions.**); in `auto` the dispatch has `start_stage=Plan`, in the run's mode and up to the run's end stage, or Plan alone in the two cases of **In `auto`.** (**Before a code stage: the answers it waits for.**); when the return carries `waiting_questions` too, those questions are asked before it, by the same paragraph, and one dispatch from Plan carries both. Either dispatch goes with the run's own `action` and archives nothing: Plan revises the plan that holds the answers, since `Plan.md` is there. The cancel option, the cancel word, a dismissed window, or a row left pending dispatches nothing: the remaining rows stay `pending_user` and the general stop follows.

**After Validation: failures outside the task.** FEATURE, BUG, REFACTOR, TEST and QUICK. The source is the stage's `validation_status`, `outside_failures` and `known_failures_cleared`: the return of Method A, or of Method B, which carries the same fields in `key=value` form. When this session holds no such return, read the rows of `## Outside the task` in `Validation.md` and its `KF-<N> no longer fails` lines instead. The registry is the file the contract names in `known_failures`; its form and its rules are `conventions/known-failures.md`.

- `manual`: before `stage_done_prompt`, print `known_failures_outside` with `{list}`, one line per item of `outside_failures` whose outcome is `flaky` or `red` — repository, module, test, outcome and entry — then one line per ID of `known_failures_cleared`. Items whose outcome is `known` are not printed: the owner accepted them already, and `Validation.md` keeps them. With nothing to list, print nothing.
- After `PASSED_WITH_FLAKES`, `stage_done_prompt` gets the option `known_failures_add_flaky`: the items whose outcome is `flaky` become `flaky` entries, then the run goes on. A fix round runs past such a Validation without a stop (**A fix round runs as one dispatch.**): after the round's report, `known_failures_outside` is printed, and the offer is a question of its own — AUQ using key `known_failures_flaky_prompt`, options `known_failures_add_flaky` and `known_failures_skip` —, since **The fix choice.** takes no third option. It is asked before the first stop after the round's Validation, whichever it is: the stop after Review, **Error mid-range.** when a later stage returns `status: error`, the stop of a `handback`, or `stage_done_prompt` after `APPROVED` with no findings; that `stage_done_prompt` does not add the option `known_failures_add_flaky`, so the offer is made once. The `known_failures_cleared` question of that Validation is asked the same way, before it.
- After `FAILED` where every failure that made it so is an item of `outside_failures` with outcome `red`, `stage_done_prompt` gets the option `known_failures_add_permanent`. `Validation.md` then names no failed build and no failure inside the task but the `known` and `accepted` rows of `## Known inside the task`: those did not make the status `FAILED` and do not take the offer away. The `red` items become `permanent` entries; a `red` item that matched a `flaky` entry replaces it — the `flaky` entry moves to `## Removed`, so no two entries match the same repository, module and test. Then the Validation stage runs again, as `redo Validation` does. That run repeats only the failed modules and carries the rest, so `PASSED` follows without rewriting a status after the fact.
- With `known_failures_cleared` not empty, the removal is a question of its own, asked before `stage_done_prompt`, whatever that prompt offers: AUQ using key `known_failures_cleared` with `{ids}`, options `known_failures_remove` (each of those entries moves, as a row with the date and this task's id, into the registry's `## Removed`) and `known_failures_keep` (nothing changes). So an add and a removal are two answers, never one.
- The owner's consent is picking the option; any other answer writes nothing. On consent, write the rows by the convention: the next `KF-<N>` is one past the highest in both sections; `Repository`, `Module` and `Tests` come from the item; `Cause` and `Passes where` from `Validation.md`; `Remove when` from `Validation.md` where it names the change that would let the test pass, else `—`, for the owner to fill in later; `Accepted` is `owner, <date>, <task id>/Questions.md`. Log the decision in the task's `Questions.md`, in the form `skills/task-documents/SKILL.md` gives, and commit the registry as a commit of its own, by `conventions/commit-messages.md`, in the repository that holds the file. A file outside git is edited without a commit.
- In `auto` the registry does not change: the failures stay in `Validation.md`, the final report prints `known_failures_outside` for each Validation that found any, and nothing is offered.

**After Validation: the owner can agree and repeat.** FEATURE, BUG, REFACTOR, TEST and QUICK, `manual` only. Some failures inside the task say nothing certain about its code: a `flaky` entry of the registry explains the failure and the retry was green, or the module can be run another way in which the failure should not repeat. The owner may agree to them, and Validation is then repeated. What may be agreed to is `skills/phase-verification/SKILL.md` → `### Known failures inside the task`. The source is the stage's `validation_status`, `repeatable`, `known_inside` and `rerun_with`: the return of Method A, or of Method B in `key=value` form. When this session holds no such return, `Validation.md` gives them: the `[FAILED_COMMIT]` lines stand for `repeatable: true`, the rows of `## Known inside the task`, their cells without backticks, for `known_inside`, and the line `**Rerun with:** <repository> <module> — <how> — <why>` of `## Verdict` for `rerun_with`.

- **When it is offered.** Only when `validation_status` is `FAILED` and `repeatable` is `true`. A failed build, an ordinary failure or a `red` one outside the task makes `repeatable` `false`, so the option is never beside `known_failures_add_permanent`. Nor is it offered over a return with neither an `ask` item nor a `rerun_with`, whatever `repeatable` says: there is nothing to agree to. It is not offered either while git tracks `<task dir>/Run.json`, since a consent in a tracked file does not count: announce `warn_run_file_tracked` (`{path}`) in its place.
- **What it is called.** By what the owner agrees to: `validation_repeat_accept` with an item of `known_inside` whose `outcome` is `ask` and no `rerun_with`; `validation_repeat_rerun` with a `rerun_with` and no such item; `validation_repeat_both` with both. `{entries}` is the registry ids of the `ask` items, each once, joined by `, `, and `{how}` is `how` of `rerun_with`, on one line. The option takes the suffix `auq_stage_recovery_recommended_suffix`, and no other option of the window is marked.
- **Where it stands.** First. After a fix round, in the window of **After Validation: a fix round did not pass.**: the repeat, `round_validation_failed_redo`, `round_validation_failed_revert`, `round_validation_failed_stop`. After any other Validation, in `stage_done_prompt`, before its usual options.
- **What is printed before it.** `validation_repeat_info`, last before the window. After a fix round whose `round_validation_failed_info` has just named the same failures and no other, `validation_repeat_info_round` with `{reason}` alone takes its place, so no failure is listed twice. `{failures}` is each failed test the consent covers, with its registry id in brackets where it has one: the `ask` items, and the failures of the module `rerun_with` names as `Validation.md` lists them. `{reason}` is one or two sentences: for an `ask` item the result of its retry, from its `Where it passed`, and for `rerun_with` its `why`.

When the owner picks it, that pick is the confirmation of the `redo`, and these steps follow in order:

1. The file for the consent: `run-file.sh init <task dir> --request <the owner's message that started the run> --range <the run's own range>` when `<task dir>/Run.json` does not exist, `run-file.sh set-range <task dir> --range <the run's own range>` when it does. The run's own range is the one the owner asked for, for a fix round the fix-review range, and never the range of the repeat: a repeat that fails again would then end that range, and an earlier consent would go with the file.
2. The consent: `run-file.sh accept-validation <task dir> --failures <json> --rerun <json>`, each argument only when it has something to carry. `--failures` is the list of the `ask` items, without `outcome`, and never a `known` one, which its own proof covers; `--rerun` is `rerun_with` as it is. The script ties the consent to the failures to the red `Validation.md`, the commits of its `[FAILED_COMMIT]` lines, so it runs while that file is still in the task folder: before step 3 and before the dispatch. When the owner committed code while the window was open, that consent is void from the start, and the repeat judges the failures anew. Exit 2 is a stop: report its stderr and dispatch nothing. The consent holds for this task alone: the registry is not written.
3. The decision goes into the task's `Questions.md`, in the form `skills/task-documents/SKILL.md` gives — the question, the option picked as the decision, the window's other options as the rejected ones, `owner` and the date. The red `Validation.md` is copied into `_archive/` by the backup rule, and that path is `archive_paths`. After a fix round a row `R<n>` at `⏸️` goes back to `✅`. The task's documents are committed as the orchestrator's other records are.
4. One dispatch, `action = redo`, `stage_target = Validation`. After a fix round it has `stage_scope = forward`, `end_stage: Review`, and is the round going on: **A fix round runs as one dispatch.** holds for it. After any other Validation it has `stage_scope = single`. Its `run-file.sh contract` is read after step 2, as at every dispatch, and carries the consent. It runs only the modules that were red and carries the others.

After `PASSED` or `PASSED_WITH_FLAKES` a round goes on to Review by itself, and after any other Validation the usual `stage_done_prompt` follows, whose continue goes on with the run's own `action`. Once that Review is done, what follows is the round's again, as after any round, and never `redo`: the continue to Done carries `action = fix-review`, `start_stage = Done`, the round's `fix_round` and `fix_findings`, and `after_done` by whether `Done.md` exists, so Done closes a catch-up the round interrupted and the task goes back into `DONE/`. It is the same round, so it takes no new backup, runs no `run-file.sh round` and carries as `archive_paths` the paths of the round's first dispatch, as a round re-dispatched after a gate does (**After a stage: `gate_needed`.**). When this session did not start the round, `fix_round` is the `n` of the last `R<n>` row, and `fix_findings` are the findings of the ticked items of its `Review fixes <n>` section, read verbatim from `Review.md` before the repeat is dispatched, since the repeat's Review rewrites that file. A repeat that comes back `FAILED` ends at the same window as before, for a round with the same `n`, unless all that made it so is a way that could not be run (**A way that could not be run.** below); the option is there again only when the new return allows it, and what the owner agreed to earlier still stands in `Run.json`, unless that file went with its range: a range of Validation alone ends with a `FAILED` that has no `repeatable`, one with a way that could not be run aside.

- **Going past it.** In either mode, right before a dispatch that starts at Review or Done, whether by the window's continue or by a typed request, and after every question that can still end the run with nothing dispatched — `confirm_dispatch`, an owner gate —, while `Validation.md` is `FAILED` with `[FAILED_COMMIT]` lines and no such line yet, add `**Went past:** owner, <date>` at the end of its `## Verdict` and commit it as the orchestrator's other records are. A new session then does not show the window again, nor the stop of a round (State Detection items 11 and 8). The next Validation rewrites the file, and the line goes with it. Stop, or a window closed without an answer, adds nothing.
- Method B: the same window and steps, in the main session; the repeat runs Validation, then Review after a round.
- `auto`: unchanged — nothing is asked, and the run ends after the failed Validation. A later `continue` in `manual` shows the window (State Detection item 11).
- **A way that could not be run.** The consent to a way does not depend on the code, so a way that cannot be run would fail every later Validation too. When a dispatch whose contract carried a `rerun` in `validation_accepted` comes back with `validation_status` `FAILED`, look in `## Verdict` of `Validation.md` for the lines `**Could not run:** <repository> <module> — <how> — <why>`. For each, run `run-file.sh drop-rerun <task dir> --repository <repository> --module <module>`, and when it prints `dropped`, announce `info_validation_way_dropped` with `{module}` and `{how}`, before any window; with no output nothing was withdrawn and nothing is announced. The session that sent the contract takes both names from its `validation_accepted`: a line that matches no entry of `rerun` while `rerun` has exactly one is about that one. The next Validation runs that module the ordinary way. A session that did not see that Validation does the same at Resolution step 1.7. This holds in `auto` too, where the run then ends as after any failed Validation. In `manual`, when such lines are all that made it `FAILED` and the script printed `dropped` for every one of them, no window is shown yet: the owner asked for the repeat, and no failure was judged. The backup of step 3 and the dispatch of step 4 are done once more, with no question of their own — an owner gate still asks (**An owner gate before a dispatch.**) —, and the module runs the ordinary way. The stop is then the one its result asks for, so after a fix round the owner has the redo and the revert again. A line with no `dropped` ends this: the names in it match no consent, so a repeat could carry the same way again. The usual stop is shown then, and the message before it names that line.

**After Validation: a fix round did not pass.** FEATURE, BUG, REFACTOR, TEST and QUICK. The stop takes a dispatch with `action = fix-review`, or the repeat of **After Validation: the owner can agree and repeat.** that followed one, whose Validation returned `FAILED` while `Validation.md` names at least one failure inside the task that made it so or a failed build. The `known` and `accepted` rows of `## Known inside the task` are no such failure; an `ask` row is one. The source is the stage's `validation_status` and `Validation.md`: the return of Method A, or under Method B the Validation stage's reply, which carries the same fields in `key=value` form. A `FAILED` where every failure that made it so is an item of `outside_failures` with outcome `red` stays at **After Validation: failures outside the task.**, and so does `FLAKY`. `{n}` is the round's `fix_round`.

- `manual`: after the stage report, and after what **After Validation: failures outside the task.** prints before its stop — `known_failures_outside` when the run also failed outside the task, and the `known_failures_cleared` question when it has one —, print `round_validation_failed_info` with `{n}` and `{failures}`, those failures inside the task and the failed build, joined by `, `. It is a paragraph by **What the orchestrator noticed.**: no numbers and no line to copy; its last sentence says in words how the owner gives a way of their own. When **After Validation: the owner can agree and repeat.** offers the repeat, its `validation_repeat_info` or `validation_repeat_info_round` follows, and its option stands first in the window, which then has four options, the most a window holds. Then, last, one AUQ: the question `round_validation_failed_prompt` with `{n}`, its options in this order — `round_validation_failed_redo`, `round_validation_failed_revert`, `round_validation_failed_stop`. The window replaces `stage_done_prompt`, and no second question follows it. A host with no structured question tool asks the same question and options as numbered options, by the rule at the top of Gating. Text in "Other" goes by **Text in "Other".**
  - `round_validation_failed_redo` — the round is done again with these failures as its input. Back up the artifacts by the `fix-review` row of `references/restart.md` → **Stage Management** (`Review.md`, `Done.md`, `Validation.md`), then send one dispatch, as **A fix round runs as one dispatch.** says: `action = fix-review`, `fix_round` `n`, `stage_scope = forward`, `end_stage: Review`, `fix_findings` the findings of the ids of the ticked finding items of the `Review fixes <n>` section of `Plan.md`, each read verbatim from `Review.md`, as step 6 of **The fix choice.** requires, `prior_review_status` read as for the round itself in Resolution step 5.6, and `redo_after_validation` the path `archive_paths` gives for the archived `Validation.md`, the red one. The round reworks its phase `R<n>`, already in `Plan.md`, in a new commit on top of its own; `fix_round` stays `n`. A redo that still cannot make the failures pass unticks the finding whose fix breaks them and returns it in `unfixed_findings`, and the owner gets **After Review fixes: findings left.** A typed redo of phase `R<n>` while this stop holds is the same dispatch (**Stage Management**, the trigger table), its words reaching the code stage as an owner's decision by **A choice that must be typed.**
  - `round_validation_failed_revert` — the round's code is reverted and its findings are left. The orchestrator runs these steps in order. Exit 2 from any of the three `round-revert.sh` calls below is a stop: report its stderr, change nothing beyond what the steps before it already did, and dispatch nothing.
    1. `bash "<core root>/scripts/round-revert.sh" check <task dir>`. Exit 1: announce `round_revert_dirty` with `{repos}`, the repositories its `dirty`, `rewritten` and `unknown` lines name, joined by `, `, then show the window again; nothing has changed.
    2. `bash "<core root>/scripts/round-revert.sh" apply <task dir> -m <message>`, the message a Conventional Commit by `conventions/commit-messages.md`, type `fix`, saying in plain words which change is reverted and that Validation did not pass after it, with no task id and no round id in it. `apply` repeats the check, so exit 1 with `dirty`, `rewritten` or `unknown` lines go the way of step 1. Each line it prints is `<repo>: <sha>`, the commit that reverts the round in that repository. Exit 0 with no output means the round changed only the task's documents and there is no code to revert: steps 3 to 6 still run, and the lines of step 3 say that no code was reverted. Exit 1 with `apply-failed <repo>` lines only: nothing has changed; announce `round_revert_conflict` with `{repo}` the repositories those lines name, then show the window again. Exit 1 with `rollback-failed <repo>` lines as well: the rollback of a partial revert itself failed, and the repositories those lines name stay reverted. Announce `round_revert_rollback_failed` with `{repos}` those repositories, joined by `, `, in place of `round_revert_conflict`; do not show the window again as if nothing had happened, touch neither `Plan.md` nor `Validation.md`, and end the run with `{status: error, reason: round_revert_rollback_failed, notes: <the rollback-failed repositories>}`, for the owner to put those repositories right by hand.
    3. `Plan.md`: every finding item the round ticked is unticked; under each, a line that its fix was reverted by commit `<sha>` — each repository's line from step 2 —, then `⏭️ left by owner, <date>`. An item that already carries a line starting with `→` or `⏭️` stays as it is: an earlier stop decided it, and the round did not fix it. The row `R<n>` goes to ✅, from `⏸️` too when State Detection showed the stop again.
    4. `Validation.md`: the red copy is backed up into `_archive/` by the backup rule of `references/restart.md`, and the file `bash "<core root>/scripts/round-revert.sh" green <task dir>` prints is copied in its place — the newest passing copy in `_archive/` whose `[VALIDATED_COMMIT]` sha, in every repository of the round, has the same tree outside the task root as the `[REVIEWED_COMMIT]` sha of `Review.md` the revert went back to, so the code is again what it checked. Exit 1, no such copy in `_archive/`: `Validation.md` stays as it is, and the next stage of step 6 is Validation.
    5. The decision goes into the task's `Questions.md`, in the form `skills/task-documents/SKILL.md` gives — the question, the revert as the decision, the redo and the stop as the rejected options, `owner` and the date —, and the task's documents are committed as the orchestrator's other records are. Announce `info_round_reverted` with `{n}` and `{commits}`, the lines of step 2 joined by `, `, or `—` when step 2 printed none.
    6. The next stage follows the `prior_review_status` rule of **After Review fixes: no code.**: `Done` when the round's `prior_review_status` is exactly `APPROVED`, otherwise `Review`. That value is read from line 1 of `<task dir>/Review.md`, as Resolution step 5.6 reads it — the file is still in the task folder, its backups being copies —, so the step works the same when State Detection item 8 or 11 shows the stop again in a new session. Show `stage_done_prompt`, `{stage}` the round's code stage with its phase `Review fixes <n>`, whose continue dispatches that next stage; Validation is skipped, since the restored copy already checked this code. A Review after `CHANGES_REQUESTED` gets `round_code` `""`: the revert changed code, and the reviewer reads it as after any round. When step 4 found no green copy, the continue dispatches Validation instead, and the range goes on as after any round.
  - `round_validation_failed_stop` — the row `R<n>` of the `Plan.md` progress table goes from ✅ to `⏸️`, or stays at `⏸️` when State Detection showed the stop again, and the change is committed as the orchestrator's other records are; nothing is dispatched, and the run returns `{status: cancelled, reason: status_cancelled_user_no}`, as `stage_done_option_stop` does. A later `continue` shows this stop again (State Detection item 8). A session that ends while the window is open does not show it again, since the row is still `✅`: the owner asks for the redo or the revert in words, and `continue` walks the table. A window that offered the repeat is shown again all the same (State Detection item 11).
- Method B: the same stop, in the main session, with the same options and steps; the redo names `redo_after_validation` in the code stage's prompt (`conventions/stage-dispatch.md`).
- `auto`: unchanged — the run ends after the failed Validation, and the final report names it.

**After Review: repositories read from the base.** A run whose result carries a non-empty `ranges_fallback` — the repositories Review measured from the task's base because their record of the previous review or Done was rewritten or never written — announces `warn_review_ranges_full` with `{repos}`, the list joined by `, `, whatever the verdict. Under Method B the orchestrator reads those repositories from the Review stage's reply, which names them (`conventions/stage-dispatch.md`), and announces the same.

**After Review: For Done carried.** Every profile, Method A and Method B alike. When the run's Review re-reviewed — `archive_paths` holds an `_archive/Review-*.md`, or the Review stage named its own copy under `### Scope` — run `<core root>/scripts/fix-choice.sh carry-check <that copy> <task dir>/Review.md --restore`, with `--done <the archived Done.md>` when `archive_paths` holds one, or with `--done <task dir>/Done.md` when it holds no archived one and that file exists, before any stop and before Done is dispatched. It puts back, word for word, the items of the previous `## For Done` the new review lost without a `**Dropped:**` line. Lines `restored` → announce `info_for_done_restored`, `{ids}` their ids joined by `, `, `{changed}` the ids of its `changed` lines; when there are none, leave out the key's last sentence. No `restored` line but some `changed` → announce `warn_for_done_reworded` with `{changed}` instead. No question: Done closes the restored items. When Done already ran in the same dispatch, it ran this check itself; any `restored` line left is announced with `warn_for_done_restored_after_done` instead, `{ids}` the same. Exit 2 → print its stderr lines and go on. **The fix choice.** runs after this, so `list` sees the restored items.

**The fix choice.** FEATURE, BUG, REFACTOR, TEST and QUICK, under Method A and Method B alike: the stop where the owner says which findings a fix round takes. The owner picks them in one AUQ window; the ids go into `fix_findings`, which the agent carries out (**A choice that must be typed.**). A way of fixing a finding is asked typed, and only for a finding that waits for the owner's decision: one a round left, an unticked item of the paused `R<n>` row, which a round given no new words would leave again; and one the window named with `fix_choice_reason_needs_way`. A deferred finding whose advice names a change waits for nothing: the window names it with `fix_choice_reason_not_now`, and a check sends it to the round, whose brief makes that change now. A finding the Done stage closes waits for nothing: it gets no checkbox (step 2), so a check never asks a round for more than Done does, and a round does more for it only when a typed reply names it with words of its own (step 5). A leave-as-is finding, defined below, waits for nothing either: it gets no checkbox, and at these stops a round takes it only when a typed reply names it with words of its own (step 5). A checked finding whose recommendation offers several ways does not wait for it: it goes to the round with the rest, and the round fixes it its `(recommended)` way, read from `Review.md` as any finding's recommendation is; only a way other than that one is the owner's decision, and it reaches the agent typed. A finding the Done stage closes is one `list` prints with `section=For Done`, or one `list` prints with `left=done`, which needs no item under `## For Done` — the round that left it marked it so, and Done closes it by the mark —, or a `Findings` item whose recommendation asks no code change, only a record in `Done.md` or another file of the task, and an item under `## For Done` covers it: a code stage writes none of those files, and Done closes every item under `## For Done` whatever a round does. A `Findings` item with no such item under `## For Done` is not one: Done would not see it. A finding whose recommendation asks a code or report change as well — a test included — is not one: a round closes that part, and it goes to the round as any other. A finding the next stage closes is one `list` prints with `left=validation`: the round that left it marked it so, as a check of the Validation stage that no code change closes, and Validation closes it by the mark. The window writes nothing to `Run.json`. In Codex, whose question menu has no multi-select (`runtimes/codex-cli.md`), the stop is always the typed line of step 3. Five stops show it:

| Stop | `{outcomes}` | Go-on option | Findings shown |
|---|---|---|---|
| `manual`, Review `CHANGES_REQUESTED` | `fix_choice_outcomes_blocking` | `fix_choice_auq_action_close_unresolved` | every finding of `Review.md` |
| Review `DISCUSSION`, or a Done refused | `fix_choice_outcomes_blocking` | `fix_choice_auq_action_close_unresolved` | every finding of `Review.md` |
| `manual`, Review `APPROVED` with findings | `fix_choice_outcomes_approved` | `fix_choice_auq_action_go_on_approved` | every finding of `Review.md` |
| a fix round left findings | `fix_choice_outcomes_incomplete` | `fix_choice_auq_action_go_on_incomplete` | the findings left |
| `auto`, the fix rounds spent | `fix_choice_outcomes_rounds_spent` | `fix_choice_auq_action_go_on_rounds_spent` | the findings left |

A `CHANGES_REQUESTED` stop whose every **Critical** and **Major** is a finding the Done stage closes is shown as the `manual` `APPROVED` stop, its `{outcomes}` and its go-on option: no round can close what blocks it, and Done closes it. This holds for the `manual` `CHANGES_REQUESTED` stop and, in either mode, for the window a refused Done shows (**After Review: `CHANGES_REQUESTED`.**). Its go-on dispatches Done with `review_done_only` := true, whether it is picked in the window or sent as the go-on word at the typed line, since the workflow refuses a Done after `CHANGES_REQUESTED` without it; so does the continue option of `stage_done_prompt` when the paragraph below announces such a stop with `info_fix_choice_done_only_approved`. The places that set it are exactly these: the go-on of a stop shown as the `APPROVED` stop this way, in either mode and a refused Done's window included, with the `stage_done_prompt` that `info_fix_choice_done_only_approved` puts in its place; and `auto`'s go-on after `info_fix_done_only` (**After Review: `CHANGES_REQUESTED`.**). No other answer and no other typed request sets it.

**The close option.** At the first two stops of the table, Review is not `APPROVED`, so no option goes on to Done as it is: the owner has findings fixed, closes the task with them open, or stops. Their go-on option is `fix_choice_auq_action_close_unresolved`, described by `fix_choice_auq_action_close_unresolved_desc` with `{ids}`. `{ids}` is the ids `list` prints outside `section=For Done`, comma-separated, in `list` order, each id once even when two findings share it, or `—` when there are none, as at a `DISCUSSION` with no finding under `### Findings`. The items under `## For Done` are not among them, because Done closes those. Picking the option goes by **Closing with open findings.** below, with `close_unresolved_ids` the ids its description showed. It carries no recommended mark of its own: only advice by **What the orchestrator noticed.** marks it. The close is a button and nothing else, because typed text never closes. So these two stops have no go-on word, and what step 3, step 5 and **The fix choice under `discuss`.** say of the `CHANGES_REQUESTED` stop that has none holds for both: a typed reply, or a discussion under `discuss` or under `explain`, that sends no finding to a round — a reply step 5 answers with `fix_choice_done_only` or `fix_choice_as_is_only` aside — prints `fix_choice_blocking_needs_fix` and shows the stop again — where the stop has no window, the single-choice question below again, so the close that key names can be picked. Where such a stop runs without the window of step 2 — the typed line of step 3, every stop in Codex, the discussion under `discuss` and under `explain`, a stop where no finding has a checkbox — one single-choice AUQ comes first. Its question is `fix_choice_auq_action_question`, and its options are `fix_choice_auq_action_name_findings`, `fix_choice_auq_action_close_unresolved` and `fix_choice_auq_action_stop`, in that order: `fix_choice_auq_action_name_findings`, not `fix_choice_auq_action_fix`, since nothing is checked there. The close option is described as above; the other two carry no description, since no finding is checked yet. `fix_choice_auq_action_name_findings` goes on to the typed line or the discussion; at a stop where no finding has a checkbox it goes to the typed line, or, under `discuss` and under `explain`, to the discussion of the leave-as-is findings, when the stop has any and `list` gave neither exit 2 nor a line with `id=?`, which keep the typed line; the other two act as in the window.

At the `manual` `APPROVED` stop, and at a `CHANGES_REQUESTED` stop shown as it, whose every finding `list` prints is one the Done stage closes or a leave-as-is finding, the window is not shown: none of them has a checkbox, so the window would ask a choice that changes nothing. Instead, announce `info_fix_choice_done_only_approved` with `{ids}`, the findings the Done stage closes, when there are any, then `info_fix_choice_as_is_only` with `{findings}`, one line `<id> — <title>: <advice>` per leave-as-is finding, when there are any, then ask `stage_done_prompt`, `{stage}` being the stage just finished, Review, whose continue option goes on to Done — after a `CHANGES_REQUESTED` stop shown as the `APPROVED` stop, with `review_done_only` := true, as the paragraph above says. A typed request that names findings is read as a typed reply of step 5, as **After Review: `APPROVED` with findings.** says: a leave-as-is finding it names with `bare=1` drops out, as one the Done stage closes does, and a round starts only when some finding goes. A line with `id=?`, or exit 2 from `list`, keeps the window: an unread finding is never one the Done stage closes, nor a leave-as-is finding. Nor does the rule reach the other two stops, whose findings a round left, and a stop where only some of them are such findings shows the window.

At a stop whose go-on is the close option, when no finding has a checkbox, print `fix_choice_auq_intro` and ask the single-choice question of **The close option.** in place of the window; a stop with no finding at all asks it as step 1 says. At the rounds-spent stop with no checkbox the typed line of step 3 stands in for the window, `{line}` being the stop's go-on word; this is the stop reached after Review `CHANGES_REQUESTED`, as the one that follows a round goes by the next paragraph.

At the two stops that show the findings a round left, a finding the next stage closes, and one `list` prints with `left=done`, gets no checkbox, as a finding the Done stage closes gets none at every stop (step 2): the stage the round's mark names closes it, and a round given it would leave it again. At such a stop after a round, its row `R<n>` at `⏸️`, whose every finding has no checkbox, the window is not shown: announce `info_fix_choice_left_next_stage` with `{ids}`, each finding with the stage that closes it, then ask `stage_done_prompt`, `{stage}` being the stage just finished, the round's code stage with its phase `Review fixes <n>`, as the APPROVED rule above names the stage just finished, whose continue option is the stop's go-on outcome, its `Plan.md` edits included — the range goes on from Validation, in one dispatch up to Review (`end_stage: Review`, **A fix round runs as one dispatch.**), or, when the round's `round_code` is `none` and, after these `Plan.md` edits, no unticked item in any `Review fixes <n>` section of `Plan.md` carries a line `→ Validation`, by **After Review fixes: no code.**: announce `info_round_no_code` and dispatch its `{next}` with the round's `round_code`, with no second question; `stage_done_option_stop` stops the run, and the row `R<n>` stays at `⏸️`. In `auto` that stop is never reached: **After Review fixes: findings left.** goes on without it, from Validation or by **After Review fixes: no code.** A line with `id=?`, or exit 2 from `list`, keeps the window here too: an unread finding has no mark. A stop where only some of the findings have no checkbox shows the window, with the others.

A deferred finding is one `list` prints with `deferred=1`, the reviewer's `**Not now:**` mark: its recommendation puts a change off, and its advice is its `not_now` line. Without the mark — a `Review.md` written before it, or a mark the reviewer left out — it is one whose recommendation the orchestrator reads in `Review.md` as a change put off until a condition, «narrow it when the numbers from the device come», «at the next edit of this section»; its advice is then the recommendation's words verbatim, and `check-line` does not cover it. Where that mark stands alone and its words put off no change at all, it makes a leave-as-is finding instead, as the next paragraph says.

A leave-as-is finding is one whose advice names no change, so a round has nothing to do for it until the owner says what. `list` prints it with `as_is=1`, the reviewer's `**Leave as is:**` mark, and its advice is its `as_is` line. Without that mark — a `Review.md` written before the mark, or a mark the reviewer left out — it is one whose `**Not now:**` line, or whose recommendation when it has no such line, the orchestrator reads in `Review.md` as no change now or later: «leave it as it is», «don't touch it», a reason only; its advice is then those words verbatim, and `check-line` never prints it as `as_is`: it prints such a `**Not now:**` line as `deferred`, and a bare recommendation not at all. `**Not now:**` is the stronger mark: one `list` prints with `deferred=1` and `as_is=1` is a deferred finding. A finding a round left, one the Done stage closes and one the next stage closes is never one, whatever mark it carries; nor is one `list` prints with `id=?`, which no reply can name.

1. Run `<core root>/scripts/fix-choice.sh list <task dir>/Review.md`, with `--only <id>…`, and with `--plan <task dir>/Plan.md --round <n>` only after a round, where the row `R<n>` stands at `⏸️`, `<n>` being its number: at the stop where a fix round left findings, and at the rounds-spent stop that follows a round. The rounds-spent stop reached after Review `CHANGES_REQUESTED` has no `R<n>` at `⏸️` and a new `Review.md` whose ids may repeat an earlier round's, so it runs `list` without `--plan` and `--round`, as every stop after Review does. When two findings share an id — a reviewer's slip, which exit 2 reports as `duplicate id <id>` — `list` prints both, each on its own line: two findings that one id names, each with its own `not_now`, `as_is`, `way` and `decision` lines. Each line `finding id=<id> section=<section> ways=<N> deferred=<0|1> as_is=<0|1> title=<title>` is one finding — with `--plan` it carries `left=<validation|done|owner|->` before `deferred=`, the round's mark: `validation`, the next stage closes it; `done`, the Done stage closes it; `owner`, a round fixes it only on the owner's decision; `-`, the round's section has no unticked item for it —; the `not_now text=<text>` line right after a finding with `deferred=1` is its advice, a deferred finding as defined above; the `as_is text=<text>` line right after a finding with `as_is=1`, after the `not_now` line of one that has both, is the reviewer's reason to leave it as it is, the advice of a leave-as-is finding as defined above; the `way id=<id> recommended=<0|1> text=<text>` lines under it are the ways its recommendation offers, and the `decision id=<id> recommended=<0|1> text=<text>` lines after them the decisions the round named for a finding it left to the owner, one of two or more with `recommended=1`. On exit 2 print `warn_fix_choice_unreadable`, `{warnings}` being its stderr lines: a finding without an id comes as a line with `id=?`, and a checkbox cannot name it; an unticked item of the round's section that opens with a finding id in a shape `list` cannot read leaves that finding at `left=-`, and its stderr line names the item, so the owner's answer does not stand on a mark that was not read. On exit 1 there is no finding to show. At a `CHANGES_REQUESTED` stop with no line from `list`, `{findings}` are the run's `blocking_findings`, one line each, under `warn_fix_choice_unreadable` with `{warnings}` empty, and only "all" or "stop" answers it. At a stop whose go-on is the close option — the first two rows of the table — with no finding at all, no line from `list` and no `blocking_findings`, the stop is still shown, because the owner still needs a way forward: it is the single-choice question of **The close option.** with only `fix_choice_auq_action_close_unresolved`, `{ids}` being `—`, and `fix_choice_auq_action_stop`, as there is nothing to fix. At any other stop exit 1 means the stop is not shown.
2. The window. Print `fix_choice_auq_intro`: `{verdict}` — the verdict of Review, or the announcement the stop opens with (`info_fix_incomplete`, `auq_fix_rounds_spent`); `{recommendation}` — which findings you advise fixing, in a sentence or two, and for each advised finding with ways, its recommended way in the words of its `way` line with `recommended=1`, verbatim, and for each advised finding with none of `**Ways:**`, `**Not now:**` and `**Leave as is:**` whose recommendation chooses between one change and leaving it as it is, that change in the finding's words; when any finding the window shows has ways, `{recommendation}` ends with `fix_choice_other_way_hint`; when any finding the window shows is one the Done stage closes and not one `list` printed with `left=done`, `{recommendation}` ends with `fix_choice_done_closes_hint`, after `fix_choice_other_way_hint` when both apply — a finding a round left with `left=done` drops out of a typed reply too (step 5), so the hint would offer what the stop refuses; when any finding the window shows is a leave-as-is finding, `{recommendation}` ends with `fix_choice_as_is_hint`, after the other two hints. A finding you do not advise names one of seven reasons, the key's text verbatim, then in a few words what makes it so: `fix_choice_reason_out_of_task` — it is about code or documents the task did not change; `fix_choice_reason_needs_way` — a fix needs a decision only the owner's typed words carry, as when the fix turns on a value or a choice between two behaviours that only the owner can give: name that value or choice itself, a choice by its sides as step 4 gives them, so the owner can type it and check the finding; `fix_choice_reason_cosmetic` — a fix changes nothing a user notices and nothing a reader of the code or the documents would understand differently; `fix_choice_reason_done_closes` — the Done stage closes it: say in a few words what Done will do, from its `## For Done` item or its recommendation, and when that item waits for the owner's word — a confirmation, a choice between answers — name that word, so the owner can type it as `fix_choice_done_closes_hint` says. A finding the Done stage closes is never advised: it is named with `fix_choice_reason_done_closes`, and a round given it would leave it unfixed. A finding the next stage closes is named with `fix_choice_reason_validation_closes`, then in a few words, from the prose under its item in `Plan.md`, what Validation will check; it is the fifth reason. A deferred finding whose advice names a change — an edit of code or a document, with a condition or without — is not advised and takes `fix_choice_reason_not_now`, followed by its advice verbatim, the sixth reason: the reviewer put off only the time of the change, and a check has the round make it now; when the orchestrator holds a view of its own on it, `fix_choice_not_now_view` follows at once, `{view}` one sentence without its final period, which the key adds, with no id and no line; that is the only place the window gives the orchestrator's view of a deferred finding, and the window never passes that view off as the reviewer's. In the same way a leave-as-is finding takes `fix_choice_reason_as_is`, followed by its advice verbatim, the seventh reason, and the orchestrator's own view of it, when it holds one, follows as `fix_choice_not_now_view` by the same rules. A finding with none of `**Ways:**`, `**Not now:**` and `**Leave as is:**` whose recommendation chooses between one change and leaving it as it is does not take `fix_choice_reason_needs_way` for that choice: a check of it means that change, the round makes it, and when you advise it, `{recommendation}` names that change in the finding's words, as it names the recommended way of a finding with ways. Such a finding is not read as deferred, nor as leave-as-is: the fix-or-leave reading comes before the reading of an unmarked recommendation as a deferral or as advice to change nothing. A finding a round left is not such a finding: it waits for the owner's decision as before. A deferred finding a round left is named as any finding a round left, and its line and `{findings}` follow the rules for a finding a round left: the round already had it, and what it left the finding for is what the owner decides now. A finding the Done stage closes, a finding the next stage closes, and one `list` printed with `left=done`, gets no checkbox, is never advised and does not count toward the questions or the rule of a stop with one finding. A leave-as-is finding gets no checkbox, is never advised and does not count toward the questions or the rule of a stop with one finding; like them, it counts toward the 12 findings of step 3. A finding whose id another finding shares that carries `**Not now:**` or `**Leave as is:**` is not advised: `check-line` reads the id as `deferred` or `as_is`, and a reply that names it sends both findings to the round. It takes `fix_choice_reason_needs_way`, and the few words after the reason say that its id also names the deferred finding «<title>», or the leave-as-is finding «<title>», so a reply with the id sends both. A finding none of the seven fits is advised, whatever its severity, and an advice to fix none of them names a reason for each. A finding a round left is advised or takes `fix_choice_reason_needs_way`, `fix_choice_reason_done_closes` or `fix_choice_reason_validation_closes`, never `fix_choice_reason_out_of_task` or `fix_choice_reason_cosmetic`, whatever made the round leave it — going past the task is the owner's decision too; the decision is named in the order step 3's `{line}` takes its way: the `decision` with `recommended=1`, verbatim, or the one `decision` when `list` prints one; when `list` prints no `decision` for it, the way verbatim from the finding's text in `Review.md` — its `recommended=1` way, else its recommendation's words, which the orchestrator reads in `Review.md` itself; and from its title only when neither names one: step 2 follows step 3's order up to the orchestrator's own way, which it never invents, and names the finding's title in its place. Then one AUQ call:
   - the findings with a checkbox, `multiSelect`, in the order `list` printed them: as few questions as hold them four to a question, at most three, the findings spread over them as evenly as they go, so no question has one option (five are three and two). A stop with one finding has no findings question: `fix_choice_auq_action_fix` fixes that finding. Each question's header is `fix_choice_auq_findings_header`, where {n} is the question's number and {total} the number of findings questions;
   - an option's label is the finding's id, followed by `fix_choice_auq_recommended` for a finding you advise; its description is the title from `list`, verbatim, and nothing else is written into it: no way to fix it, no reach, no gloss;
   - last, the question `fix_choice_auq_action_question`, single choice: `fix_choice_auq_action_fix`, the stop's go-on option from the table where it has one, and `fix_choice_auq_action_stop`. They come in that order, each labelled with its key's text verbatim — a stop with one finding included, whose fix option is not renamed after the finding — and none of them carries a recommended mark or moves up, whatever the host's question tool says about putting a recommended option first: the advice lives only in `{recommendation}` and in the `fix_choice_auq_recommended` marks on the findings. Each option's description is the text of the same key with `_desc` appended, verbatim, and nothing else is written into it. A stop with one finding gives `fix_choice_auq_action_fix` the description `<id> — <title>`, the finding's line from `list` verbatim, since no findings question shows it.
3. The typed line stands in for the window — print `fix_choice_prompt` and go to step 5 — when the stop has more than 12 findings, when `list` gave exit 2, at the `CHANGES_REQUESTED` stop whose findings are `blocking_findings`, at a stop where no finding has a checkbox and the paragraphs above send it here, when the AUQ answer carries text in "Other" on any question, and when the owner sends a typed message instead of an answer. Text in "Other" is not the typed reply: the agent would not hear it, so it is neither parsed nor recorded, and the stop waits for a typed message. `fix_choice_prompt` takes `{verdict}` and `{recommendation}` as above, without `fix_choice_other_way_hint` and `fix_choice_done_closes_hint`, and without `fix_choice_as_is_hint`: the typed line has no checkbox and already takes another way, more than Done does, or what to do with a leave-as-is finding, in the owner's words; `{findings}` — one line per finding, `<id> — <title>`, two findings that share an id each on its own line; a repeated id stands once in {line} and names every finding with it; when the words its findings take differ — one of them waits for the owner's decision and the ways the rules below give its findings are not all the same — its piece gives each finding its own words by its title, in the order of `Review.md`, the parts joined by `, `: `fix_choice_line_for_title`, `{title}` the finding's title and `{way}` its way — for a finding that waits, the way the rules below give it; for one that does not, its `recommended=1` way verbatim, else its recommendation's words, which the orchestrator reads in `Review.md` itself, else `fix_choice_line_as_review`; a repeated id one of whose findings carries `**Not now:**` or `**Leave as is:**` stays out of `{line}` wherever `check-line` exits 4 on it: not when its id is among the `--checked` ids; `{line}` — the reply you advise, one line the owner can send as it is: each finding a piece of its own, the pieces joined by `; ` — a bare id included, so the way after it is never read as its own —: the id, and for a finding that waits for the owner's decision, its way: for a finding a round left, the `decision` with `recommended=1`, verbatim, or the one `decision` when `list` prints one — its other `decision` lines are named in `{findings}`, after its title; the prose of the note under its item in `Plan.md` is not a source: it says why the round left the finding, and a line that sends it makes no decision —; when `list` prints no `decision` for it, the way verbatim from the finding's text in `Review.md` — its `recommended=1` way, else its recommendation's words, which the orchestrator reads in `Review.md` itself; when that names none either, a way of the orchestrator's own, announced with `fix_choice_own_way_none`; for the other findings that wait, the way verbatim from the finding's text in `Review.md` — its `recommended=1` way, else its recommendation's words, which the orchestrator reads in `Review.md` itself, as `list` does not print them. A stage's summary, a retelling in the conversation and the orchestrator's own view are not sources. At `fix_choice_prompt` the line leaves out a deferred finding no round left: the window did not advise it, and a round would be spent on a change the owner has not chosen. At `fix_choice_ways_prompt` such a finding, once checked, waits for nothing and stands in the line as any other checked finding. The line carries a deferred finding a round left by the rules for a finding a round left, as step 2 says, at both prompts. `fix_choice_own_way_none` is only for a recommendation that names no change, now or later. A way of the orchestrator's own — none in those sources, or another than theirs — is announced before the prompt with `fix_choice_own_way`, `{reviewer}` being the sources' way verbatim, `{mine}` its own and `{why}` what makes it better — `{mine}` is the way alone — no id, no quotes of the line, never the whole line — and `{why}` one sentence, so the line stays the one `{line}` —, or with `fix_choice_own_way_none` when the sources name no way, and the line then carries it, so the prompt never passes it off as the reviewer's advice; the notice goes into the prompt file of step 5 with the prompt, since it names the finding and a paste of it would read as the owner's choice. The line is written without the id of any other finding, so the typed reply that step 5 parses with `--only` names no finding outside the stop; the line leaves out a finding the Done stage closes and a finding the next stage closes, and at both prompts a leave-as-is finding, which has no change to send. `{line}` names exactly the findings `{recommendation}` advises; when `{recommendation}` advises none, `{line}` is the stop's go-on word in the project's language, the word its `{outcomes}` gives "go on" — at the `CHANGES_REQUESTED` stop, which has no go-on word, `{line}` is built as above, or, where no finding has a checkbox and so nothing can stand in it, is the word `{outcomes}` gives "stop". `{outcomes}` — the stop's key from the table. A typed message already sent is read at step 5 at once. Before printing `fix_choice_prompt` or `fix_choice_ways_prompt`, send the `{line}` on the stdin of `<core root>/scripts/fix-choice.sh check-line <task dir>/Review.md`, with the `--only` the `parse` of that prompt's reply takes, none when it takes none, and, before `fix_choice_ways_prompt`, `--checked` with the ids checked in the window, and before `fix_choice_prompt` at a stop that shows the findings a round left, `--checked` with the ids of the deferred findings a round left and of those it left that `list` prints with `as_is=1`, when there are any: such a finding follows the rules for a finding a round left, whatever its mark. Exit 0: print. Exit 4: rebuild the line for each finding of a `deferred` or `as_is` line — at `fix_choice_ways_prompt` it is one the window did not check, and it drops out; at `fix_choice_prompt` it drops out, and you drop it from `{recommendation}` too and name it with `fix_choice_reason_needs_way`, `fix_choice_reason_not_now` or `fix_choice_reason_as_is`, as step 2 says — and check it again; a rejected line is never printed, and a line left with no id is the stop's go-on word, as when `{recommendation}` advises none. Exit 3: drop the unknown id and check again. Exit 2: print `warn_fix_choice_unreadable` with its stderr lines, as at `parse`. A line that is the stop's go-on word, or "stop", holds no id and is not checked.
4. The window's answer:
   - `fix_choice_auq_action_stop` stops the run; the go-on option is the stop's own outcome below; the checked findings do not count for either;
   - `fix_choice_auq_action_fix` with no finding checked dispatches nothing, and the window is shown again;
   - otherwise the ids of the checked options, space-separated, go on the stdin of `<core root>/scripts/fix-choice.sh parse <task dir>/Review.md`, with the same `--only`. Exit 0 gives the findings of its `named` lines; any other exit prints `warn_fix_choice_unreadable` with its stderr lines and shows the window again. When none of the named findings waits for the owner's decision, it is a `fix-review` with them, a finding with ways included: the round fixes it its `(recommended)` way; a deferred finding the window named with `fix_choice_reason_not_now` goes too, and the round makes the change its advice names. Otherwise — some named finding is one the definition above says waits: a round left it, or the window named it with `fix_choice_reason_needs_way` — print `fix_choice_ways_prompt`: `{ids}` — the findings that wait, comma-separated; the other checked findings are named only in `{line}`. `{findings}` is a list: for each finding a line `- <id> — <title>`, and under it, each as an item of its own, why it waits and then its ways — why it waits being what the round left it for, or the decision the advice named; then its ways, each an item, the one with `recommended=1` marked, or the decision it needs, a choice by its sides as said below; code, paths and patterns go in backticks, and a long fragment of code on a line of its own, never inside a sentence. `{line}` — one line the owner can send as it is, the id and, for each, the way step 3 says, a repeated id as step 3 gives it, a way of the orchestrator's own announced before the prompt as step 3 says, and the other checked findings, each a piece of its own, joined as step 3 joins them. A decision that is a choice is given in `{findings}` by its sides, one per line, with no letter or number — a reply of a letter would reach the agent without the sides —, the recommended one marked, each side a whole way, never a bare yes or no: a side that accepts a risk names it — «accept the close check by descriptor number, though another file may take the number: …» —, and the other side is another way or `fix_choice_leave_word`; `{line}` carries the recommended side verbatim, so sending the line answers the choice in words the owner saw. `fix_choice_ways_prompt` is printed as its key says, verbatim: no opening of the orchestrator's own before it — the `fix_choice_own_way` and `fix_choice_own_way_none` notices step 3 prints before it are not an opening of its own —, no retelling of it, no other text in its place; after `{line}` nothing is printed until the owner's reply — no other way, no objection to the line, no word that the stop waits. `fix_choice_done_closes_hint` is never printed with `fix_choice_ways_prompt`, nor `fix_choice_as_is_hint`, nor `fix_choice_auq_intro` again: that question is about checked findings, and the two hints about findings with no checkbox. A doubt about a way of its own is a reason to offer the sources' way instead; another way goes into `{findings}`, before the line. And no text of this step advises a reply that leaves out a finding that waits: the way out is `fix_choice_leave_word`. A checked finding that waits for the owner's decision always comes to this prompt, and the step refuses in no other way. At a stop that shows the findings a round left, the stop's `Plan.md` edits follow this step, right before the dispatch: until then the row `R<n>` stays at `⏸️`, and each of them still waits for the owner's decision. Wait for a typed reply and run `parse` on it without `--only`, with `--prompt` as step 5 says, so a way that names another finding does not read as unknown. Exit 0 with every one of them named or left, whatever other finding it names: the round is a `fix-review` with every finding checked in the window less the ones it leaves, and the reply is recorded with `run-file.sh add-decision` only when a round is dispatched, without `--only`, as its `parse` ran. A finding the Done stage closes that the reply names with words of its own — `bare=0` — goes to the round with the others, as at step 5; with `bare=1` it stays out, and Done closes it; one `list` printed with `left=validation` or `left=done` stays out whatever its `bare=`, announced as step 5 says. A leave-as-is finding the reply names goes by the same `bare=` rule: with `bare=0` it goes to the round with the others, with `bare=1` it stays out, announced with `info_fix_choice_as_is_dropped`. A finding of a `leave` line drops out of the round as if it had not been checked: `parse` prints one for an id whose words are only a phrase of its list, `fix_choice_leave_word` among them — the owner's way out, which leaves the finding as it is. When some checked findings go and others are left, print `info_fix_choice_left_by_owner` with `{ids}`, the findings left, before the dispatch. When no checked finding is left for the round and no other finding the reply names goes to it, print `info_fix_choice_left_by_owner` with `{ids}`, the findings left, and take the stop's go-on outcome with its `Plan.md` edits, with no second question — the owner has just answered; at the `manual` `CHANGES_REQUESTED` stop, which has no go-on, print `fix_choice_blocking_needs_fix` and show the stop again. No round is dispatched then, and the reply goes to `run-file.sh add-decision` all the same, which takes the findings left off older decisions and records nothing new — the one reply recorded without a round, so a decision the owner has just set aside never reaches a later round. Some of them neither named nor left: print `fix_choice_ways_missing` with `{ids}`, the ones missing, and ask again. Exit 3: print `fix_choice_unknown` and ask again. Exit 1: "stop" stops the run; anything else dispatches nothing — answer what it asks, then ask again.
5. A typed reply — at the typed line, or sent instead of an answer to the window — goes to `<core root>/scripts/fix-choice.sh parse <task dir>/Review.md`, with the same `--only`, the reply on its stdin. A `named` line of an id two findings share stands for every finding with that id: the round takes them all, the reply's words for all of them, and so a leave-as-is finding that shares its id with one that is not goes wherever that one goes, whatever its `bare=`:
   - exit 0 — a `fix-review` with the findings of its `named` lines; a named finding the Done stage closes goes with them only when its line says `bare=0`; with `bare=1` it drops out of the round. By the same rule a named leave-as-is finding goes only when its line says `bare=0`; with `bare=1` it drops out, announced with `info_fix_choice_as_is_dropped`, `{ids}` the ones dropped, before the dispatch when others go: its advice names nothing to do, and a bare id adds nothing; when nothing is left to go, print `fix_choice_as_is_only` with `{ids}`, those same ones, in place of that announcement and wait for a typed reply, read as the paragraph after this list says; when findings the Done stage closes dropped out too, `fix_choice_done_only` is printed before it, with their `{ids}` — a reply that left a finding aside, which goes as the next sentence says. Of the findings it prints, a finding of a `leave` line drops out of the round, as one the reply does not name: when others go, print `info_fix_choice_left_by_owner` with `{ids}`, the ones left, before the dispatch, beside the keys of the other findings that drop out; when nothing goes and the reply left a finding, announce each group with its own key, `info_fix_choice_left_by_owner` for the findings left, and take the stop's go-on outcome with its `Plan.md` edits, with no second question, or, at the `manual` `CHANGES_REQUESTED` stop, print `fix_choice_blocking_needs_fix` and show the stop again — `fix_choice_done_only` is not printed when the reply left a finding, nor `fix_choice_as_is_only`, the leave-as-is findings that dropped out being announced with `info_fix_choice_as_is_dropped`, nor is `stage_done_prompt` asked, and the reply goes to `run-file.sh add-decision` as step 4 says for a reply that dispatches no round. At a stop that shows the findings a round left, a named finding `list` printed with `left=validation` or `left=done` drops out of the round whatever its `bare=`, as a finding the Done stage closes with `bare=1` does, and is announced with `info_fix_choice_left_next_stage`, `{ids}` being the ones dropped, each with the stage that closes it — never with `info_fix_choice_done_dropped`, which names only Done and stays for the findings of `Review.md` the Done stage closes; a reply whose every named finding is one of those, and that left none, announces the same and asks `stage_done_prompt`, as when the window is not shown. The two rules that follow are about the findings of `Review.md` the Done stage closes that drop out, never those dropped by their `left=` mark: when some of them drop out and others go, print `info_fix_choice_done_dropped` with `{ids}`, the ones dropped, comma-separated, before the dispatch; a reply whose every named finding is one of them prints `fix_choice_done_only` with `{ids}` and waits for a typed reply, read as the paragraph after this list says. A mixed reply announces each group with its own key: `info_fix_choice_left_next_stage` for the findings dropped by their `left=` mark, `info_fix_choice_done_dropped` for the findings of `Review.md` the Done stage closes. When every named finding drops out, the reply left none and both groups are among them, the round dispatches nothing: announce both keys, each with its own `{ids}`, then ask `stage_done_prompt` as for the `left=` case above, and `fix_choice_done_only` is not printed. In every typed reply of the fix choice that `parse` reads — to `fix_choice_prompt`, to `fix_choice_ways_prompt`, to `fix_choice_done_only` and to `fix_choice_as_is_only` — a finding that `parse` prints with `ref=1`, and that is one `list` prints with `deferred=1` or a leave-as-is finding, drops out of the round, whatever its `bare=`, when the window did not check it and no round left it: the reply names it only inside another finding's way, and its advice asks no change now. Before the dispatch, print `info_fix_choice_reference_dropped` with `{ids}`, the ones dropped, and no other key for them, beside the keys of the other findings that drop out; when nothing is left to go, the reply is read as one that dispatches nothing, as for the other findings that drop out;
   - exit 3 — print `fix_choice_unknown`, `{tokens}` being its `unknown` tokens joined by `, `; nothing is dispatched, and the stop is shown again;
   - exit 1 — the reply names and leaves no finding. "all", in whatever words, takes every finding, a repeat included: it is a `fix-review` with every finding the stop shows except those the Done stage closes and the leave-as-is findings; when it leaves some of them out and others go, print `info_fix_choice_done_dropped` with the `{ids}` of the first and `info_fix_choice_as_is_dropped` with the `{ids}` of the second, each when it has any, before the dispatch — a finding `list` cannot read, and a `blocking_findings` line that stands in for `list`, is never left out, and a leave-as-is finding that shares its id with one that goes, goes too and is not announced as dropped; when those are all it shows, print `fix_choice_done_only` with the `{ids}` of the first, then `fix_choice_as_is_only` with the `{ids}` of the second, each when it has any, and wait for a typed reply, read as the paragraph after this list says. At a stop that shows the findings a round left, "all" leaves out the findings the next stage closes as well, and the findings without a checkbox are announced as a reply naming them is, above. The reply to `fix_choice_done_only` or `fix_choice_as_is_only` is read as the paragraph after this list says, never by the exit rules of this step: a bare id there sends the finding to a round when the Done stage closes it, and never when it is a leave-as-is finding. "go on" is the stop's own outcome below. At the `manual` `CHANGES_REQUESTED` stop, "go on" has none: print `fix_choice_blocking_needs_fix` and show the stop again. "stop" stops the run. Anything else — a bare "yes", a question, another subject — dispatches nothing: answer what it asks, then show the stop again.

   The reply to `fix_choice_done_only` goes to `parse` without `--only`, with `--prompt` as step 5 says, and so does the reply to `fix_choice_as_is_only`, printed alone or after it. Of the findings the printed keys name, a bare id of a finding the Done stage closes sends it to a round: the owner was asked for the id, and its item says what to do. A leave-as-is finding goes only with `bare=0`, since what to do with it is written nowhere. When the reply names some of them and no finding it names goes, a bare id of a leave-as-is finding prints `fix_choice_as_is_only` again, with the `{ids}` it had, and waits: nothing is dispatched or recorded, and the next reply is read by this paragraph too, for the findings `fix_choice_done_only` named as well. Otherwise, exit 0 naming any of them — the reply is recorded with `run-file.sh add-decision` without `--only`, as its `parse` ran, and the round is a `fix-review` with every finding it names that goes, for a finding the Done stage closes a bare id included — except a finding the rule on `ref=1` above drops, announced with `info_fix_choice_reference_dropped` —; a leave-as-is finding named beside them with `bare=1` stays out, announced with `info_fix_choice_as_is_dropped` before the dispatch. "stop" stops the run; anything else — a reply naming none of them, a question, another subject — dispatches nothing: a round left with no finding dispatches nothing, so answer what it asks and show the stop again.

   A typed reply that starts a round is recorded with `run-file.sh add-decision` by **A choice that must be typed.** before the dispatch. `parse` decides first, as the steps above say; once a round is certain, the same reply goes in one `add-decision` call, with the same `--review` and `--only` as that `parse`, and the same `--prompt` when it had one — the reply on its stdin — after the file has the round's range (the `fix-review` paragraph below), so a way other than the recommended one reaches the agent only there, in `decisions`. A finding that waits for the owner's decision and that it names with no way or decision is not asked again: the bare id is the owner's word — a finding the Done stage closes and a leave-as-is finding, with `bare=1`, aside — the round takes the finding as it is, and if the agent leaves it unfixed, **After Review fixes: findings left.** follows. No prompt of the fix choice — a key, or the text written into `{recommendation}`, `{findings}` or around them — says or implies that a bare id leaves the finding unfixed or that a round will likely not fix it, a leave-as-is finding aside: `fix_choice_as_is_hint`, `info_fix_choice_as_is_only`, `info_fix_choice_as_is_dropped` and `fix_choice_as_is_only` say that it goes to a round only with what to do.

   Every typed reply of the fix choice is read against what the owner saw at the stop. Write to a temporary file made with `mktemp` everything the orchestrator printed at this stop since the owner's last typed message — an answer picked in the window is not one, so `fix_choice_auq_intro` and the window's text stay in the file after the window is answered, and a paste of them into the reply to `fix_choice_ways_prompt`, `fix_choice_done_only` or `fix_choice_as_is_only` is stripped as at the typed line — without the offered line — the `{line}` of `fix_choice_prompt` or `fix_choice_ways_prompt`, whose sending is the answer: the prompt, `fix_choice_prompt`, `fix_choice_ways_prompt`, `fix_choice_done_only` or `fix_choice_as_is_only`; the `fix_choice_own_way` and `fix_choice_own_way_none` notices printed before it; and, when the owner sends a typed message instead of an answer to the window, `fix_choice_auq_intro` and the window's text — its questions, option labels and descriptions — so that reply gets `--prompt` too. Pass `--prompt <file>` to the `parse` of the typed reply and to its `add-decision`, the same arguments for both: a reply line that repeats a line of the file is what the orchestrator printed pasted back, `parse` prints it as `dropped` and reads no id from it, and `add-decision` never records it as the owner's words — so a pasted own-way notice, which names its finding, neither names it nor enters `decisions`. When `parse` printed `dropped` lines, announce `info_fix_choice_echo_dropped`, `{lines}` being their texts, one per line, before anything else is said of the reply. A re-ask at the same stop — `fix_choice_ways_missing`, `fix_choice_unknown`, `fix_choice_as_is_only` printed again, the window shown again — adds what it printed to the file rather than deleting it, since the owner may paste the first prompt again with the next reply. The file is deleted when the stop ends: a round dispatched, after its `add-decision`; the run stopped; or the run gone on. The AUQ ids that go to `parse` get no `--prompt`: no prompt is pasted into them.
6. `fix_findings` are the findings `parse` named or, for "all", those `list` printed less the findings the Done stage closes, the leave-as-is findings and those the next stage closes, a line with `id=?` included, or the `blocking_findings` that stood in for them — verbatim from `Review.md` — never from a retelling; for a repeated id, every finding of a repeated id goes, each verbatim, for "all" a leave-as-is finding that shares its id with one that goes included.

**The fix choice under `discuss`.** Under `questions_dialog = discuss` every stop of the table above runs **The discussion (`questions_dialog = discuss`).** instead of the window of step 2 and of `fix_choice_ways_prompt` — and of the typed line step 3 gives a stop with more than 12 findings, and every stop in Codex. Two stops keep the typed line of step 3, as no line of `list` names their findings one by one: the `CHANGES_REQUESTED` stop whose findings are `blocking_findings`, which only "all" or "stop" answers, and a stop where `list` prints a line with `id=?` or gives exit 2. Where the paragraphs above show no window — every finding one a later stage closes or a leave-as-is finding — nothing is discussed and they apply as written, the typed line that stands in at the rounds-spent stop included, with one exception: at a stop whose go-on is the close option they ask the question of **The close option.**, and `fix_choice_auq_action_name_findings` there opens the discussion of the leave-as-is findings, when there are any. The findings discussed are exactly those the window would show with a checkbox, and the leave-as-is findings, which have no checkbox, all in `list` order: a finding the Done stage closes (`section=For Done`, `left=done`) and one the next stage closes (`left=validation`) are not discussed, and `discuss_fix_skipped`, `{ids}` their ids comma-separated, names them once before the first finding, or not at all when there are none. `fix_choice_auq_intro` is printed once, before `discuss_fix_skipped` and the first finding, `{verdict}` and `{recommendation}` as step 2 gives them, so the recommendation `discuss_rest_word` takes is one the owner has seen, but `{recommendation}` without `fix_choice_as_is_hint`: each leave-as-is finding is discussed, and the owner says there what to do with it. Where the question of **The close option.** comes with the intro before it, that intro is this one, without the same hint, and it is not printed again. A finding's message opens with `discuss_finding_header` (`{n}`, `{total}`, `{id}`, `{title}`); it says what the reviewer found, where in the code and why it is a problem, read in `Review.md` and in the code, never from a stage's summary; its ways come from the sources `{line}` takes in step 3 — `list`'s `decision` lines and `recommended=1`, the finding's `**Ways:**` and recommendation in `Review.md` —, a way of the orchestrator's own said to be its own as `fix_choice_own_way` and `fix_choice_own_way_none` say it; `fix_choice_leave_word` is always one of its outcomes; a deferred finding's advice is quoted verbatim, as `fix_choice_not_now` quotes it, and a leave-as-is finding's advice is quoted verbatim after `fix_choice_reason_as_is`. `discuss_answer_hint` takes as `{extra}` `discuss_rest_hint`, `{rest_word}` the text of `discuss_rest_word`. A finding's outcome is a fix by a named way, leave, or skip. For a leave-as-is finding the ways are the owner's own words or a way of the orchestrator's own, said with `fix_choice_own_way_none`; its recommended outcome is leave, even beside such a way, and skip means leave; a fix with no way named records nothing: the orchestrator asks what to do; it does not wait for the owner's decision, so leave keeps it out of the line. Skip, and leave for a finding that does not wait for the owner's decision, keep it out of the line as an unchecked finding is kept out of the window's answer; leave for a finding that waits for the owner's decision — one a round left, or one with `fix_choice_reason_needs_way` — goes into the line as `<id>: ` and `fix_choice_leave_word`, as `fix_choice_ways_prompt` takes it, so `parse` prints it as left and `info_fix_choice_left_by_owner` and `add-decision` see it as at that prompt; the defer word is leave at this stop, a finding's outcomes having no deferral; the cancel word stops the run, as `fix_choice_auq_action_stop` does. `discuss_confirm_word` and `discuss_rest_word` are words of this stop, read as **The discussion** reads its words. At any finding `discuss_rest_word` it gives every finding not yet decided its recommended outcome — a fix by its recommended way for a finding `{recommendation}` advises, leave for the others, and for a finding whose message corrected the recommendation the outcome **A corrected recommendation.** gives — and goes to the result. The result: after the last finding the orchestrator builds `{line}` from the outcomes by the rules of step 3, the pieces joined by `; `, — a deferred finding the owner chose to fix goes by its id, with the way the owner chose, if any; and one the owner left as `<id>: ` and `fix_choice_leave_word` when it waits for the owner's decision, as said above; a leave-as-is finding the owner chose to fix goes as `<id>: ` and the way the owner chose, never as a bare id; with no finding to fix, the stop's go-on word, except at a stop whose go-on is the close option, which has none: there no line is offered, `fix_choice_blocking_needs_fix` is printed, and the question of **The close option.** is asked again, so the close can be picked; `fix_choice_auq_action_name_findings` there clears every outcome and starts the discussion from the first finding —, sends it to `fix-choice.sh check-line` with the `--only` the typed reply of that stop takes and `--checked` with the findings whose outcome is a fix, a leave-as-is finding among them, and rebuilds it on exit 3 or 4 as step 3 says. The confirmation is skipped when it would check nothing: when `{line}` is only bare ids joined by `; `, with no way, no `fix_choice_leave_word` and no go-on word in it, when none of the findings it names waits for the owner's decision — a round left it, or the window would name it with `fix_choice_reason_needs_way`, as step 4 defines it —, and when `check-line` gave exit 0 on the line as first built, with no rebuild. Such a line is the window's answer of checked ids, which no step confirms: the orchestrator prints `info_discuss_fix_dispatch`, `{outcomes}` as for `discuss_fix_confirm`, asks nothing, and sends the ids to `parse` without `--prompt` and without `add-decision`, as step 4 sends checked ids — the line carries no words of the owner for the record, and no line was offered, so **The line it offered.** does not name it; from `parse` on the stop runs as step 4 says for checked ids. Every other line is confirmed: a way other than the recommended one or in the owner's words, the way of a leave-as-is finding, `fix_choice_leave_word` for a finding that waits, a bare id of a finding that waits, the go-on word, and a line rebuilt after `check-line`. Otherwise the orchestrator prints `discuss_fix_confirm`: `{outcomes}` one line per finding, `<id> — <outcome>`, `{line}` the line, `{confirm_word}` the text of `discuss_confirm_word`. A reply that is `discuss_confirm_word` sends `{line}` to `parse` and its `add-decision` as the owner's typed reply of step 5, without `--prompt`: the owner sent it by confirming, nothing was pasted, and the line printed in `discuss_fix_confirm` would otherwise read as echo; it is **The line it offered.**, and every later message names it so. A line of the owner's own sent instead goes to `parse` as it is, with `--prompt` naming a file of everything printed at this stop — the intro, each finding's message, `discuss_fix_confirm` —, as step 5 says. Any other reply continues the discussion. From `parse` on the stop runs as step 5 says.

**The fix choice under `explain`.** Under `questions_dialog = explain` everything **The fix choice under `discuss`.** says holds, except how each finding is asked and how the line is confirmed: the stops it covers, the findings discussed and `discuss_fix_skipped` for those a later stage closes, the one `fix_choice_auq_intro`, `discuss_finding_header` and the sources of a finding's message, a finding's outcomes — a fix by a named way, leave, skip —, `discuss_rest_word`, how `{line}` is built and sent to `check-line`, the rule that skips the confirmation with `info_discuss_fix_dispatch` (save the exception below for a stop with a finding the Done stage closes), and everything from `parse` on. The two stops that keep the typed line of step 3 under `discuss` — the `CHANGES_REQUESTED` stop whose findings are `blocking_findings`, and a stop where `list` prints a line with `id=?` or gives exit 2 — keep it under `explain` too, and so does the `fix_choice_auq_action_question` window **The close option.** puts before the discussion at the stops where Review is not `APPROVED`. `fix_choice_auq_intro` takes `{recommendation}` without `fix_choice_other_way_hint` and `fix_choice_done_closes_hint`, and without `fix_choice_as_is_hint`, as `fix_choice_prompt` does: each finding the discussion takes has a window whose "Other" takes another way, and a window dismissed without an answer stops the run, so no hint here sends the owner to a message instead of an answer. A typed message sent instead of answering a finding's window or the confirmation window is read as text in "Other" of that window. A finding the Done stage closes, not one `list` printed with `left=done`, gets what its item waits for — the confirmation or the choice `fix_choice_reason_done_closes` names — or more for a round to do, as `<id>: ` and what to do in "Other" of the confirmation window, as the confirmation below says; so at a stop with such a finding the confirmation is never skipped with `info_discuss_fix_dispatch`, and where nothing is discussed the paragraphs above apply as written. Each finding is its message, ending with `explain_answer_hint` in place of `discuss_answer_hint` as **Explain (`questions_dialog = explain`).** gives it, then, in the same turn, a single-choice window whose question is `explain_finding_question` (`{n}`, `{total}`, `{id}`, `{title}`). `k` here is the number of the finding's ways, from the sources `{line}` takes in step 3; the options by `k` are in the list below, whose first item is for a leave-as-is finding and the others for every other finding. A way's label is its own label, or `stage_done_dialog_option` with `{n}` its position, and its description is the way's text; the recommended way takes the suffix `auq_stage_recovery_recommended_suffix` on its label and does not move up, and where the message corrected the recommendation **A corrected recommendation.** says what takes it; a way of the orchestrator's own carries in its description `fix_choice_own_way`, or `fix_choice_own_way_none` when the sources name no way. The question ends with `stage_done_dialog_hidden_hint`, `{skip_word}` and `{cancel_word}` the text of `stage_done_dialog_skip_word` and `stage_done_dialog_cancel_word`, when `confirm_dispatch_cancel` does not fit, that is at k = 2 and k = 3, as in **Q-by-Q resolution dialog.**, with `stage_done_dialog_many_options_hint` at k ≥ 4, and always last with `discuss_rest_hint`, `{rest_word}` the text of `discuss_rest_word`, each after one space. The window's answers: a way's button is a fix by that way; `explain_fix_bare` is a fix with the bare id in the line; `explain_fix_recommended` is a fix by the recommended way; `explain_leave` is leave, `<id>: ` and `fix_choice_leave_word` going into the line for a finding that waits for the owner's decision, as the `discuss` paragraph says; `stage_done_dialog_skip` is skip; `confirm_dispatch_cancel`, or the window dismissed without an answer, stops the run as `fix_choice_auq_action_stop` does. Text in "Other": `fix_choice_leave_word`, the defer word — leave at this stop, as the `discuss` paragraph says — or a request in the owner's own words to leave the finding as it is is `explain_leave`; any other way in the owner's own words is a fix by that way; `discuss_rest_word` gives every finding not yet decided its recommended outcome and goes to the result, as under `discuss`; the skip and cancel words are those buttons; text that asks for every finding left to be discussed in chat sends this finding and every finding left to **The fix choice under `discuss`.**, as **Explain (`questions_dialog = explain`).** says, and `questions_dialog` itself does not change; a question, an objection or a request that settles no outcome records nothing — the orchestrator answers it in a message and, in the same turn, this finding's window is shown again. The confirmation: where `discuss` prints `discuss_fix_confirm`, `explain` prints `explain_fix_confirm` (`{outcomes}`, `{line}`, and no confirm word) and opens a single-choice window whose question is `explain_fix_confirm_question`, its options `explain_fix_confirm_send`, with the suffix `auq_stage_recovery_recommended_suffix`, `explain_fix_confirm_review` and `confirm_dispatch_cancel`. `explain_fix_confirm_send` acts as the reply `discuss_confirm_word` does: `{line}` goes to `parse` and its `add-decision` without `--prompt`, and it is **The line it offered.** `explain_fix_confirm_review` clears every outcome and starts the discussion again from the first finding. `confirm_dispatch_cancel`, or the window dismissed without an answer, stops the run as `fix_choice_auq_action_stop` does. Text in "Other" of the confirmation window that changes the outcome of the findings it names — `<id>: ` and `fix_choice_leave_word`, another way or a skip for a finding, or `<id>: ` and what to do for a finding the Done stage closes — changes those outcomes alone, a finding the Done stage closes taking the piece the owner gave it: the orchestrator rebuilds `{line}` by the rules of the result, sends it to `check-line` again — its `--checked` naming, beside the findings whose outcome is a fix, each finding the Done stage closes that the owner gave a piece here, since the owner asked for it, so a **Not now:** on it makes no exit 4 —, prints `explain_fix_confirm` and opens the confirmation window again. Only text that reads as a whole line for the round goes to `parse` as it is, with `--prompt` naming a file of everything printed at this stop — the intro, each finding's message and its window's question, option labels and descriptions, `explain_fix_confirm` and the confirmation window's question, option labels and descriptions —, as step 5 says. A question there is answered in a message and the confirmation window is shown again. Whether a text changes outcomes or is a line of its own, when in doubt, is asked back, and nothing is sent until it is. At a stop whose go-on is the close option a `{line}` with no finding to fix prints `fix_choice_blocking_needs_fix` and asks the question of **The close option.** again, as under `discuss`.
- **A leave-as-is finding.** Whatever `k` is: `explain_leave`, with the suffix `auq_stage_recovery_recommended_suffix`, and `confirm_dispatch_cancel`; no `explain_fix_bare`, since its advice names no change to make, and no `stage_done_dialog_skip`, since skip means leave here: the skip word in "Other" is `explain_leave`. A way of the orchestrator's own, when it has one, is the first button, with `fix_choice_own_way_none` in its description and without the suffix, which stays on `explain_leave`. The question ends with `discuss_rest_hint` alone. Any other fix is typed in "Other" with what to do; a fix with no way named is asked back, and the finding's window is shown again; in "Other" of the confirmation window it is asked back too, and the confirmation window is shown again.
- **k = 0.** `explain_fix_bare`, `explain_leave`, `stage_done_dialog_skip`, `confirm_dispatch_cancel`.
- **k = 1.** The way, `explain_leave`, `stage_done_dialog_skip`, `confirm_dispatch_cancel`.
- **k = 2.** Way 1, way 2, `explain_leave`, `stage_done_dialog_skip`; the cancel word is named by `stage_done_dialog_hidden_hint`.
- **k = 3.** Way 1, way 2, way 3, `explain_leave`; the skip and cancel words are named by `stage_done_dialog_hidden_hint`.
- **k ≥ 4.** `explain_fix_recommended`, the recommended way's text its description, then `explain_leave`, `stage_done_dialog_skip`, `confirm_dispatch_cancel`; the other ways, which the message gave, are taken in "Other", in the owner's words or by their number, as `stage_done_dialog_many_options_hint` in the question says. A finding with no recommended way among them gets `explain_fix_bare` in place of `explain_fix_recommended`.

**After Review: `CHANGES_REQUESTED`.** FEATURE, BUG, REFACTOR, TEST and QUICK. In `auto` the findings are the run's returned `blocking_findings` or, when this session holds no such return (Method B, a new session), every item of `Review.md` under `### Findings` → **Critical** and **Major**, one line each; in `manual` **The fix choice.** shows every finding of `Review.md`. `DISCUSSION`, and `CHANGES_REQUESTED` with no blocking finding, are not the ordinary `stage_done_prompt`. In both modes they show **The fix choice.** with `fix_choice_outcomes_blocking` and the go-on option `fix_choice_auq_action_close_unresolved`, the table's row for Review `DISCUSSION`. The rule that shows a `CHANGES_REQUESTED` stop as the `APPROVED` stop, when the Done stage closes its every **Critical** and **Major**, still applies before this one. The same stop follows a run that returns `ask_user` with the note `Done not run: Review is not APPROVED.`: the Done stage refused to start, and the run's `review_status` is the verdict. A refused Done shows **The fix choice.** in both modes, a `CHANGES_REQUESTED` with blocking findings included: the owner asked for Done, and `auto`'s round loop does not start again on its own. At that window the done-only rule holds in both modes: a refused `CHANGES_REQUESTED` whose every **Critical** and **Major** is a finding the Done stage closes is shown as the `APPROVED` stop, and its go-on sets `review_done_only` := true, as **The fix choice.** says for `manual`. Under Method B the main session refuses that Done itself, by the rule of the profile's workflow skill, and comes to the same stop. RESEARCH has a window of its own, **After Review: RESEARCH not approved.** below.

- `auto`: a finding the Done stage closes, as **The fix choice.** defines it, never goes to a round — one that asks a code or report change too still goes, and a finding `list` cannot read, or a `blocking_findings` line that matches no item of `Review.md`, stays in the round — so leave it out of the findings first, the run's `blocking_findings` and the findings read from `Review.md` alike. When none is left, no round runs and none is spent: announce `info_fix_done_only` with `{ids}`, the findings left out, comma-separated, then ask `stage_done_prompt`, `{stage}` being Review, whose continue option dispatches Done with `review_done_only` := true; it is not the stop for no blocking finding above, which offers no way to Done but the close. Otherwise, when some were left out, announce `info_fix_choice_done_dropped` with `{ids}`, the ones left out, comma-separated; then count the rows of the `Plan.md` progress table whose id is `R<n>` — a row titled `Review fixes <n>` with no such id counts too, as a `Plan.md` written before the id was fixed has them — whose `<n>` is above the `[REVIEW_FIXES]` line of `Done.md`, read wherever it stands in the file — every Done writes it, so a catch-up never inherits the rounds of the run before; with no `Done.md` count them all, and with a `Done.md` that predates the line count those below the last `Catch-up: commits after Done` row (all of them when there is none) — and count the `fix-review` rounds this session has dispatched for the task since its last Done; the larger is the rounds spent, so the loop never goes past `fix_rounds` of them whatever `Plan.md` shows. After a round, a `Plan.md` without the new `R<n>` row, `<n>` being the `fix_round` it was dispatched with, means the fix phase went unrecorded: announce `warn_fix_round_unrecorded` with that `{n}` and stop the loop with `auq_fix_rounds_spent`. With fewer than `fix_rounds` spent, announce `info_fix_round` with `{n}` — the rounds spent plus one, not `fix_round` — `{max}` — `fix_rounds` — and `{count}`, then dispatch `action=fix-review` with every finding left; `{count}` is their number. Otherwise announce `auq_fix_rounds_spent` with `{findings}` and show **The fix choice.** with `fix_choice_outcomes_rounds_spent`: a reply naming findings, or "all", is one more `fix-review` with them; "go on" stops, and the owner fixes the code and runs `redo Review`; "stop" stops. A deferred blocking finding goes to the round with the rest: the brief makes the change its `**Not now:**` line names. A blocking leave-as-is finding goes as it is: the round takes it as it is, and its brief, finding no change named, leaves it for the owner.
- `manual`: **The fix choice.** with `fix_choice_outcomes_blocking`, or as the `APPROVED` stop when only the Done stage can close what blocks it. `fix_rounds` does not apply: the owner chooses each round.

A `fix-review` carries `fix_findings` — the findings chosen, verbatim; `fix_round` — every `R<n>` row of `Plan.md` plus one, the rows counted as `auto` counts them, so no phase id repeats; and `after_done` — whether `Done.md` exists. With `after_done` the task moves out of and back into `<tasks_root>/DONE/` as for a `catch-up`. An epic's step does not move. `fix_findings` hold the findings verbatim: no decision, note or gloss is written into them; the owner's decision on a finding reaches the agent only through `decisions`, from typed text. The same holds before them: **The fix choice.** lists each finding by its id and title only, and a way to fix one reaches the agent only in the owner's typed reply. Right before the dispatch, in this order. First, copy `Review.md` and, when they exist, `Validation.md` and `Done.md` into `_archive/` by **Backup before overwriting / removing an artifact**, and put all their paths in `archive_paths`: the copy of `Validation.md` is the one that stood before the round, which a revert puts back and a redo reads its failures from (**After Validation: a fix round did not pass.**); a `catch-up` takes the backup of `Review.md` and `Done.md` alone before its dispatch. When the stop records a decision, the file first gets the round's range: `run-file.sh init --request <the typed reply> --range <the fix-review range>` when `<task dir>/Run.json` does not exist, `run-file.sh set-range --range <the fix-review range>` when it does, so the deletion rule ends the file with the range; then `run-file.sh add-decision` records the reply. Then, after any `add-decision` of the stop, when `<task dir>/Run.json` exists, `run-file.sh round --review <task dir>/Review.md --n <fix_round> --findings <id>…` records the round with the ids of `fix_findings`, after taking off every decision each id whose title in that `Review.md` is no longer the one it was decided on — a re-review that gives an id to another finding — so an older decision never speaks for a new finding — a finding with no id (`id=?`), or a `blocking_findings` line that matches no item of `Review.md`, is left out: `parse` never names it, so no decision speaks for it; with no file there is no decision to select, so no round is recorded and no empty `Run.json` is left behind — and then `run-file.sh contract` gives the contract's `directives` and `decisions` (**Every dispatch.**). `<the fix-review range>` is `{"action": "fix-review", "start_stage": <the profile's code stage>, "end_stage": null, "stage_scope": "forward"}`, as in the example of **The run's own words**. For a pending step of an epic, `<task dir>` is the step's folder — `init`, `set-range`, `add-decision` and `round` write its own `Run.json` — and the contract is read with `run-file.sh contract <step dir> --directives-from <epic dir>`, so the epic's directives reach the round too.

**After Review: RESEARCH not approved.** RESEARCH, in `manual` and `auto` alike. The stop comes after Review returns `CHANGES_REQUESTED` or `DISCUSSION`, and after a run that returns `ask_user` with the note `Done not run: Review is not APPROVED.`; under Method B the main session refuses that Done itself and comes to the same stop. First run `<core root>/scripts/fix-choice.sh list <task dir>/Review.md`. The findings of this stop are the lines `list` prints outside `section=For Done`, in `list` order. Exit 2 does not stop the run, since a stop with no window would leave the owner no way forward and the next Done would only be refused again: print `warn_research_review_unreadable`, `{warnings}` being its stderr lines, and show the window all the same with the findings `list` did print — a finding without an id among them comes as a line with `id=?` and is shown as `? — <title>`, and findings that share an id stand each on its own line in `{findings}`, while `{ids}` names the id once. A Review that cannot be read is still never closed blind: after exit 2 the close option is described by `review_not_approved_close_unreadable_desc` instead of `review_not_approved_close_desc`, with the same `{ids}`, and it says that the findings without an id are not in that list. Then one AUQ takes the place of `stage_done_prompt`. Its question is `review_not_approved_prompt`: `{verdict}` is the run's `review_status`, or `[REVIEW_STATUS]` on line 1 of `Review.md` when this session holds no such return; `{findings}` is one line per finding, `<id> — <title>`, or `—` when there are none. Its options, in this order, are `review_not_approved_resolve`, `review_not_approved_close` and `stage_done_option_stop`. The first two are described by the text of their key with `_desc` appended; `review_not_approved_close_desc` takes `{ids}` as **The close option.** gives it, the ids of the findings, comma-separated, or `—`; a line with `id=?` gives no id to `{ids}`. `stage_done_option_stop` carries no description and stops the run as at `stage_done_prompt`. No option carries a mark of its own: only advice by **What the orchestrator noticed.** marks one. Text in "Other" goes by **Text in "Other".** `review_not_approved_close` goes by **Closing with open findings.** below. `review_not_approved_resolve` runs three steps:

1. The backup. Before the first window, copy `Research.md` and `Review.md` into `_archive/` by **Backup before overwriting / removing an artifact**, as `redo Research` does (`references/restart.md`). The owner's pick of `review_not_approved_resolve` is the confirmation that reference asks for before archiving, so no second question comes. `<tag>` below is `Review <name>`, `<name>` being the file name of the archived copy of `Review.md`, as `Review-2026-04-25T143022.md`: it ties each decision to this Review alone, since every Review numbers its findings anew and a decision of an earlier round must never answer a finding of this one.
2. The dialog. Each finding of the stop is one window by the rules of **Q-by-Q resolution dialog.**, in `list` order: the question `stage_done_dialog_question`, `{section}` the finding's `section` from `list` and `{text}` its id and title. The finding's `way` lines from `list` are the item's `options`, in their order; the way with `recommended=1` is the item's `recommended` and takes the mark that dialog gives a `(recommended)` option. A finding with no way gets `stage_done_dialog_free_text_hint`, as an item with no options does there. The answers, defer, skip and cancel work as there, with two differences. `Review.md` is not edited, since step 1 archived it and the next Review writes a new one. Each answer goes only to `## Open Questions Log` of `<task dir>/Questions.md` (created if absent), as `- [<tag>] <id> — **Question:** <the finding's title>` — `?` for the id of a finding `list` printed with `id=?`, its title naming it —, then the `**Decision:**`, `**Rejected:**` and `**Decided by:**` lines that dialog writes. Entries of an earlier round keep their own tag and are never rewritten or removed. Cancel, or a window dismissed without an answer, ends the dialog and shows the `review_not_approved_prompt` window again; the entries already written stay, and so does the backup of step 1. A later pick of `review_not_approved_resolve` starts again at step 1, with a new backup and so a new tag: the entries under the old tag then bind nothing, and the owner answers each finding again. Under `questions_dialog = discuss`, **The discussion (`questions_dialog = discuss`).** runs over the same findings instead of the windows, and each outcome is recorded in the same form. Under `questions_dialog = explain`, **Explain (`questions_dialog = explain`).** runs over the same findings: each finding is a message, then, in the same turn, this step's window for it, laid out and read as **Q-by-Q resolution dialog.** lays out and reads an item's window under `explain` — text in "Other" that settles no outcome is answered and the window shown again —, and each decision is recorded in the same form, only in `## Open Questions Log` of `Questions.md`. After the last finding, run `lint-artifact-readability.sh` on `Questions.md` once, as that dialog does.
3. The dispatch. Put the two paths of step 1 in `archive_paths` and dispatch `action=redo`, `start_stage=Research`, `stage_scope=forward`, `end_stage=Review`, with `review_rework` := the path of the archived copy of `Review.md`, whose file name is the `<name>` of the tag: Research binds itself to the entries tagged `[<tag>]` and to no other. In `manual` it is one dispatch with no window between the two stages: Research's own stop, its open-questions check included, is not shown. The dispatch ends at `end_stage: Review`, and the rules after any Review apply. After an `APPROVED` re-review, `manual` asks `stage_done_prompt`, whose continue dispatches Done; `auto` goes on to Done, as after any `APPROVED` Review. A re-review that is still not `APPROVED` shows this window again.

**Closing with open findings.** FEATURE, BUG, REFACTOR, TEST, QUICK and RESEARCH, under Method A and Method B alike. It runs on a pick of either close option, `fix_choice_auq_action_close_unresolved` or `review_not_approved_close`, and on nothing else. No other place sets `close_unresolved` to `true`, and typed text never does, whatever it says. In this order:

1. Append the `review-close` entry to `## Open Questions Log` of `<task dir>/Questions.md` (created if absent), in the task's language and in the form **Q-by-Q resolution dialog.** gives an entry. The first line is `- [Review] review-close — **Question:** ` and the question whether to close the task with the Review verdict and the findings open, naming the verdict and the ids the option's description showed. `**Decision:**` is to close with them open; `**Rejected:**` is to resolve the findings first, then `; `, then to stop; `**Decided by:**` is `owner, <ISO date>`. A close after a later Review is a new entry, and an earlier entry is never rewritten.
2. Dispatch Done — `start_stage=Done`, `stage_scope=single` — with `close_unresolved: true` and `close_unresolved_ids` the ids the option's description showed, or `[]` when it showed `—`. Resolution step 5.7 reads `done_review_status` as at every dispatch.
3. After that run, when Done ran, run `<core root>/scripts/done-open-findings.sh <task dir>/Done.md <id>…` with those ids, or with no id when the list is `[]`, in the folder the task is in after the run. The Done agent ran it as its last step, but its word is not taken. Exit 0 says nothing. Exit 1 announces `warn_done_open_findings_missing`, `{missing}` being its output lines, one per line; it is a warning, and the run goes on as after any Done. Exit 2 prints its stderr lines and goes on. With `close_unresolved_ids` `[]` the script runs with the file alone and checks only that the section is there.

**After Review: `APPROVED` with findings.** FEATURE, BUG, REFACTOR, TEST and QUICK. An approving review may still list findings below Major. The owner may have some of them fixed:

- A typed request — "fix review 001 m1 m2", or the same in the owner's words — after `APPROVED` takes the findings it names verbatim from `Review.md`, of any severity, as `fix_findings`. A request that names none shows **The fix choice.** with `fix_choice_outcomes_approved`. A request that names findings is itself the typed text **A choice that must be typed.** asks for, and it is read as a typed reply of step 5 of **The fix choice.** before anything is dispatched: a leave-as-is finding it names with `bare=1` drops out, as one the Done stage closes does, each announced or asked about as that step says, and with no finding left to go no round starts. Otherwise it goes to `run-file.sh add-decision`, and the round starts at once, `parse`'s `--review` the task's `Review.md`, with no `--only`, after `init` or `set-range` gives the file the round's range, as the `fix-review` paragraph says.
- `manual`: when `Review.md` lists Minor findings or Suggestions, **The fix choice.** with `fix_choice_outcomes_approved` takes the place of `stage_done_prompt`; "go on" goes on to Done, unless every one of them is one the Done stage closes or a leave-as-is finding: then `stage_done_prompt` follows `info_fix_choice_done_only_approved` and `info_fix_choice_as_is_only`, each when it has findings to name, as **The fix choice.** says.
- In `auto` nothing changes: after `APPROVED` the range goes on to Done.

**After Review fixes: findings left.** FEATURE, BUG, REFACTOR, TEST and QUICK. A fix round whose phase left findings unfixed returns `unfixed_findings` — under Method B the code stage's reply names them — and its range ended before Validation; the row `R<n>` stands at `⏸️` with those findings unticked. Announce `info_fix_incomplete` (`{n}`, `{findings}`) right after the stage report, at every `progress` value: like a declined directive, it is a refusal, not progress.

- `manual`: **The fix choice.** with `fix_choice_outcomes_incomplete`, showing the findings left:
  - a reply naming findings, or "all" — a new round on them: the row `R<n>` goes to ✅, each unticked item it takes gets a line `→ R<n+1>` under it, and each one it leaves gets the line its `left=` mark gives it in the paragraph after this list; then `fix-review` with those findings, `fix_round` being `n+1`.
  - "go on" — the row `R<n>` goes to ✅ and each unticked item gets the line its `left=` mark gives it in the paragraph after this list; then the range goes on from Validation, in one dispatch up to Review (`end_stage: Review`, **A fix round runs as one dispatch.**) — or, when the round's `round_code` is `none` and, after these `Plan.md` edits, no unticked item in any `Review fixes <n>` section of `Plan.md` carries a line `→ Validation`, from the `{next}` of **After Review fixes: no code.**, with no second question: announce `info_round_no_code` and dispatch `{next}` with the round's `round_code`, since the owner has just answered.
  - "stop" — stop; the row stays at `⏸️`, and a later `continue` shows the stop again (State Detection item 6).
- `auto`: run `list` as step 1 of **The fix choice.** says, with `--plan` and `--round`. When every finding the round left is one it prints with `left=validation` or `left=done`, the round's mark leaves the owner nothing to decide, and there is no stop: the row `R<n>` goes to ✅, each `left=validation` item gets a line `→ Validation` and each `left=done` item a line `→ Done`, all of them unticked; announce `info_fix_choice_left_next_stage` with `{ids}`, each finding with the stage that closes it; and the range goes on from Validation — or, when the round's `round_code` is `none` and, after these `Plan.md` edits, no unticked item in any `Review fixes <n>` section of `Plan.md` carries a line `→ Validation`, by **After Review fixes: no code.**: announce `info_round_no_code` and dispatch its `{next}` with the round's `round_code`, with no question. A line with `id=?`, or exit 2 from `list`, makes the stop below. Otherwise — some finding left to the owner — stop the loop with `auq_fix_rounds_spent`, `{findings}` being the findings left, shown as **The fix choice.** with `fix_choice_outcomes_rounds_spent`. "all", or a reply naming findings, dispatches only those, after the row `R<n>` goes to ✅ with a line `→ R<n+1>` under each of them, and each one it leaves gets the line its `left=` mark gives it in the paragraph after this list, as a new round above does; "go on" gives each of them the line its `left=` mark gives it and the row ✅, so a later `continue` does not ask again.

The line an unticked item gets above is the one its `left=` mark gives it. On a new round and on "go on" alike, at both stops, the round's mark decides the line of an item the new round does not take: a finding `list` printed with `left=validation` gets a line `→ Validation`, one with `left=done` gets a line `→ Done`, and both stay unticked — the stage that closes such a finding ticks it. `⏭️ left by owner, <date>` goes only to a finding `list` printed with `left=owner`, or with `left=-`, that the owner did not take, a finding of a `leave` line included.

These `Plan.md` edits are the orchestrator's; they are committed with the task's documents, as its other records are.

**One reply with findings and a decision.** At any stop of **The fix choice.**, in `manual` and in `auto`, one reply may pick findings and also change a decision an agent took. The decision is recorded first, by **An agent's decision changed.**, and `<core root>/scripts/open-questions.sh waits <task dir>/Plan.md` is run before anything is written for the round the reply asks for. That call comes before every new round, whether or not the reply changed a decision: an earlier answer may still wait for Plan. With no `replan` the round goes as above. With a `replan` there is no round, and nothing may say there was one: no line `→ R<n+1>` is written, nothing about the findings goes to `Run.json`, neither `add-decision` nor `round`, and the row `R<n>` stays at `⏸️`, where a round was paused, until the dispatch to Plan. That dispatch prints `info_replan_dropped` for the `fix-review`, and references/restart.md, **A paused round before a new Review.**, settles a paused row and its findings, those the owner has just picked included: its note names them. At a stop with no paused row, one after Review, no note does: print `info_replan_findings_dropped`, `{ids}` the ids of the findings picked, comma-separated. In both cases the new Review judges the code anew.

**After Review fixes: no code.** FEATURE, BUG, REFACTOR, TEST and QUICK. A fix round touched no code when the first line of its `round_code`, trimmed, is exactly `none`: `task-ranges.sh untouched` printed that after the round's commit (`conventions/task-ranges.md`), so the round changed only the task's own files, Validation has nothing new to check, and an approving Review nothing new to read. The source is the run's result, which carries `round_code` whenever the dispatch is a `fix-review`; under Method B, the code stage's reply, which names it. A `round_code` that is empty, missing or anything else is a round with code, and the range goes on as after any round. The rule takes a code-stage return of a `fix-review` with no `unfixed_findings` — a round that left findings is **After Review fixes: findings left.**, whose go-on comes back here — and only while no unticked item in any `Review fixes <n>` section of `Plan.md` carries a line `→ Validation`: the contract's `validation_pending` is `false`, or, after the `Plan.md` edits of a go-on, `fix-choice.sh pending` prints `false`. Such an item is a check of the Validation stage, of this round or an earlier one, and Validation runs for it; a finding the round itself marked `**Left:** validation` already ends the range before Validation. `{n}` is the round's `fix_round`. When the contract's `prior_review_status` is exactly `APPROVED`, `{skipped}` is Validation and Review, joined by the word for "and" in the resolved `lang`, and `{next}` is `Done`; otherwise `{skipped}` is `Validation` and `{next}` is `Review`, which reads the task files the round changed against its findings. On the go-on paths of **After Review fixes: findings left.** the orchestrator does the skipping and the result holds no `stages[].skipped` entry: there `{skipped}` and `{next}` follow this `prior_review_status` rule, read from the round's own contract. Every dispatch that follows this decision carries the round's `round_code`, verbatim, in the contract: the continue to Done after a round whose Validation and Review were both skipped, at its stop and at State Detection item 7, the go-on of **After Review fixes: findings left.** at both its stops, in `manual` and `auto`, and `auto`'s go-on to `{next}`. The workflow of that later run reads it, skips Validation should its range hold it, and briefs Review with the no-code sentence. Every other dispatch carries `round_code` `""`, a `redo` of Validation included, so Validation and Review run as after any round.

- `manual`: as in `auto`, with no question. The round is one dispatch (**A fix round runs as one dispatch.**), and the workflow has already skipped inside it: announce `info_round_no_code` with `{n}` and `{skipped}`, the stages whose `stages[].skipped` is `round_no_code`, right after the stage report. When Review was skipped too — `prior_review_status` is `APPROVED` — the range ended at the round's code stage, and the stop is `stage_done_prompt`, `{stage}` being that stage with its phase `Review fixes <n>`, whose continue dispatches Done with the round's `round_code`; a later `continue` shows that stop again (State Detection item 7). An owner who wants Validation run anyway asks for it in words: a `redo` of Validation, which carries `round_code` `""`.
- `auto`: the workflow has already skipped, inside the same run: each skipped stage stands in the result's `stages[]` with `skipped: 'round_no_code'`. Announce `info_round_no_code` with `{n}` and `{skipped}`, the stages whose `stages[].skipped` is `round_no_code`, right after the stage report; there is no question. `auto` runs a round only after `CHANGES_REQUESTED`, so in practice only Validation is skipped.
- Method B: the code stage's reply names `round_code`; read it there and decide by the same rule, in both modes. A later run takes it from the contract's `round_code`, and the workflow skill passes the same value to Validation and Review.

**Error mid-range.** A stage that returns `status: error` ends the range where it stands, in `auto`
as much as in `manual`. `auto` means no pause between stages that *succeeded*; carrying on past a
failure would build the next stage on a foundation that is not there.

Report the stage, the reason, and whatever artifacts did get written, then AUQ with key
`stage_error_prompt` (placeholders `{stage}`, `{reason}`), except for the two reasons **After Refactor or
Write: a change outside the profile.** answers, which ask `out_of_profile_prompt` instead. `stage_error_option_retry` re-dispatches
that one stage with `stage_scope=single`; `stage_error_option_stop` returns control with `status:
error` and `last_completed_stage` set to the last stage that actually finished — not the one that
failed.

Two things deliberately do NOT happen on this path. The status-driven auto-move to `DONE` does not
fire: it reads the verdict on the first line of `Review.md`, and a run that stopped earlier never
wrote one — no verdict, no move. And the `_archive/` backups taken before dispatch are left in
place; they exist for exactly this case, and clearing them would remove the rope at the moment
someone reaches for it.

What the failed stage left running or changed is **Stage leftovers**'s, before `stage_error_prompt` or `out_of_profile_prompt`.

**Open-questions inline (research-style stages).** In `manual` mode, before rendering `stage_done_prompt`, the orchestrator inspects the just-completed stage's primary artifact (`Research.md` in every profile — the research-style stage writes that name whatever the stage is called — plus `Reproduce.md` for BUG) for open items: run `<core root>/scripts/open-questions.sh` on those of them that exist — a BUG task has no `Research.md` before Diagnose, and none at `lite`. It prints a JSON array of `{artifact, section, id, text, recommended, options}` — which sections count, what an open item is and what an option is are the script's; `text` is the item whole, sub-items included, `recommended` is the sub-item marked `(recommended)` or `null`, and `options` are the item's options in source order, each `{label, text, recommended}`, `label` being its marker (`A`, `1`) or `null`. It also writes to stderr one line per place that looks like an open question it could not read — `open-questions: <artifact>:<line>: <message>`, a section the gate does not read or a question written as a paragraph — and the orchestrator reads both streams. A stderr line whose message begins `options ` is not such a place: the question was read, and its options carry no `(recommended)` or more than one, or, in a section `Open Questions` or `Known unknowns`, it has no options (`options absent`), or it has no options and its text carries a proposed answer after its `?` (`options in the question line`). Those lines are `{option_warnings}`, one `<artifact>:<line>: <message>` per line, and wherever `stage_done_prompt_with_questions` is rendered, `stage_done_options_note` with `{option_warnings}` under it follows it when there are any. `{warnings}` below is the `<artifact>:<line>: <message>` of each such line that is not an option warning, one per line, and only those lines count as warnings in the table.

| open items | warnings | prompt | AUQ options |
|---|---|---|---|
| none | none | the unchanged `stage_done_prompt` | as for every stage |
| some | none | `stage_done_prompt_with_questions` | the four below |
| none | some | `stage_done_prompt_unparsed_questions`, placeholders `{stage}` and `{warnings}` | `stage_done_option_edit` → as option 3 below, the warnings included in the re-run; `stage_done_option_continue` → proceed, the unread questions reach the next stage unresolved; `confirm_dispatch_cancel` → as option 4 below |
| some | some | `stage_done_prompt_with_questions`, then `stage_done_unparsed_note` with `{warnings}` under it | the four below |

`stage_done_prompt_with_questions` takes placeholders `{stage}` and `{questions}` (the `id` of each open item, grouped by `section`). Its AUQ options:

1. `stage_done_option_continue` → proceed to the next stage; the open items stay as they are and go on unresolved.
2. `stage_done_option_resolve` → enter Q-by-Q resolution dialog (see below).
3. `stage_done_option_edit` → instruct the user to edit the artifact manually; on return, re-run open-questions inspection from scratch.
4. `confirm_dispatch_cancel` → return `{status: cancelled, reason: status_cancelled_user_no}`.

**Q-by-Q resolution dialog.** For each collected open item, in source order, AUQ using `stage_done_dialog_question` (placeholders `{n}` — the item's position —, `{total}`, `{section}`, `{text}` — the item's `text`). Each window carries exactly one item, never several, and the next window is shown only once the answer to this one is read. `k` here is the number of the item's `options`. The options:

- **1 ≤ k ≤ 3.** The item's options first, in source order, one per option: the label is its `label`, or `stage_done_dialog_option` with `{n}` its position when `label` is `null`; an option whose `recommended` is true takes the suffix `auq_stage_recovery_recommended_suffix` on its label and does not move up; the description is its `text`, verbatim, and nothing else. The places left, up to four options in all, go to `stage_done_dialog_defer`, `stage_done_dialog_skip` and `confirm_dispatch_cancel`, in that order. `stage_done_dialog_accept` is not offered: the recommendation is its own option's button. When `confirm_dispatch_cancel` does not fit, that is when k ≥ 2, the question text ends with `stage_done_dialog_hidden_hint`, `{skip_word}` and `{cancel_word}` being the text of `stage_done_dialog_skip_word` and `stage_done_dialog_cancel_word`.
- **k = 0 or k ≥ 4.** `stage_done_dialog_accept`, only when `recommended` is not `null`, with `recommended` as the option's description → the answer is `recommended`; then `stage_done_dialog_defer`, `stage_done_dialog_skip` and `confirm_dispatch_cancel`. The question text ends with `stage_done_dialog_free_text_hint` when k = 0 and with `stage_done_dialog_many_options_hint` when k ≥ 4.

What each answer does:

1. An option's button → the answer is that option's `text`. The log's `**Decision:**` is that `text`, and its `**Rejected:**` the `text` of the item's other options, verbatim, joined with `; `.
2. `stage_done_dialog_accept` → the answer is `recommended`; `**Rejected:**` is the item's other options, or `none offered`.
3. The user's own words come through AUQ's free-text option. Free text that equals the text of `stage_done_dialog_skip_word` or `stage_done_dialog_cancel_word`, trimmed and compared case-insensitively, is no answer: it is `stage_done_dialog_skip` or `confirm_dispatch_cancel`; free text that asks to defer the item is `stage_done_dialog_defer`. Free text that chooses one of the options is that option's button, answer 1, and free text that accepts the recommendation where `stage_done_dialog_accept` is offered is answer 2; a decision of the owner's own is the answer; `**Rejected:**` is every option's `text`, joined with `; `, or `none offered` when the item has none. Free text that settles no outcome — a request, a question, an instruction — is no answer either: nothing is recorded, neither the sub-bullet nor `[RESOLVED]` nor a log entry, and the item goes to the discussion as **The discussion (`questions_dialog = discuss`).** says for `buttons`.
4. Each of answers 1–3 above is appended as a sub-bullet under the original item, and the original bullet is prefixed with `[RESOLVED]`.
5. `stage_done_dialog_defer` → prefix the original bullet with `[DEFERRED]`; no answer recorded.
6. `stage_done_dialog_skip` → leave item untouched.
7. `confirm_dispatch_cancel`, or a window dismissed without an answer → abort the dialog; return to the `stage_done_prompt_with_questions` AUQ with the (possibly partially) updated list.

Edits land in the primary artifact in-place; an `## Open Questions Log` section is appended to `Questions.md` (created if absent) with one entry per resolved or deferred item, in the form `skills/task-documents/SKILL.md` gives under Questions.md: `- [<stage>] <id> — **Question:** <item text>`, the item's own line without its sub-items, then on the lines below it `**Decision:**` (the accepted recommendation or the owner's words; `deferred` for a deferral), `**Rejected:**` (as the answer above gives it) and `**Decided by:** owner, <ISO date>`. Only the log entry takes this form: the `[RESOLVED]` or `[DEFERRED]` prefix on the original bullet stays as it is. Then run <core root>/scripts/lint-artifact-readability.sh on `Questions.md` once, with `--words-per-sentence` taken from the contract's `words_per_sentence`; fix each finding once and name what is left in the stage summary.

Under `questions_dialog = discuss`, `stage_done_option_resolve` runs **The discussion (`questions_dialog = discuss`).** over the same items instead of a `stage_done_dialog_question` window per item. An item's sources are its `text`, `options` and `recommended` and its artifact's section around it; its message opens with `discuss_question_header` (`{n}`, `{total}`, `{section}`, `{id}`), and `discuss_answer_hint` takes no `{extra}`. The outcome maps onto the answers above: an option chosen is answer 1, its `text` the `**Decision:**`; accepting the recommendation of an item whose options gave no buttons, k = 0 or k ≥ 4, is answer 2, unless the message corrected it (**A corrected recommendation.**); an option of the orchestrator's own chosen is answer 3, its text the `**Decision:**` and the item's options, or `none offered`, the `**Rejected:**`; a decision in the owner's own words is answer 3, the `**Decision:**` the outcome of the discussion in those words; the defer word is answer 5; the skip word is answer 6; the cancel word is answer 7. Recording is the same — the sub-bullet and `[RESOLVED]` or `[DEFERRED]` in the artifact, the entry in `## Open Questions Log`, the lint of `Questions.md` — and so is everything after the dialog. An item one of the `{option_warnings}` lines names is still listed by `stage_done_options_note` under the window that opens the stop, and its message says the artifact offers no option, recommends none, or recommends more than one, and gives the orchestrator's own recommendation.

Under `questions_dialog = explain`, `stage_done_option_resolve` runs **Explain (`questions_dialog = explain`).** over the same items: each item is a message, then, in the same turn, its `stage_done_dialog_question` window. The message's sources are those of the `discuss` paragraph above — the item's `text`, `options` and `recommended` and its artifact's section around it —, and it opens with `discuss_question_header` (`{n}`, `{total}`, `{section}`, `{id}`). The window is the one this dialog gives the item by its k: at 1 ≤ k ≤ 3 the item's options as buttons, the recommended one with `auq_stage_recovery_recommended_suffix`; at k ≥ 4 `stage_done_dialog_accept`, then `stage_done_dialog_defer`, `stage_done_dialog_skip` and `confirm_dispatch_cancel`, the question ending with `stage_done_dialog_many_options_hint`. A recommendation the message corrected is laid out and recorded as **A corrected recommendation.** says. Three things differ from `buttons`. At k = 0 the options the message gave as the orchestrator's own become buttons, laid out as at 1 ≤ k ≤ 3: where `recommended` is not `null`, the first button is `stage_done_dialog_accept`, with `auq_stage_recovery_recommended_suffix` on its label, `recommended` its description and no `explain_own_option_desc`, and the orchestrator's own options follow it, up to two, with no suffix; where `recommended` is `null`, the orchestrator's own options take up to three places, the one the message recommends with `auq_stage_recovery_recommended_suffix`. An own option's label is `stage_done_dialog_option` with `{n}` its position among them, its description the option's text followed by `explain_own_option_desc`; the places left, up to four options in all, go to `stage_done_dialog_defer`, `stage_done_dialog_skip` and `confirm_dispatch_cancel`, in that order, and the question ends with `stage_done_dialog_hidden_hint` when `confirm_dispatch_cancel` does not fit. When the own options do not fit — more than two beside `recommended`, more than three without it — the window is `stage_done_dialog_accept`, its description `recommended` or, where that is `null`, the orchestrator's own recommendation, then `stage_done_dialog_defer`, `stage_done_dialog_skip` and `confirm_dispatch_cancel`, and the question ends with `stage_done_dialog_many_options_hint`. At k ≥ 4 with `recommended` `null`, `stage_done_dialog_accept` is offered all the same, its description the orchestrator's own recommendation. A `stage_done_dialog_accept` that carries `recommended` is answer 2; an own option's button, or a `stage_done_dialog_accept` that carries the orchestrator's own recommendation, is answer 3: its text the `**Decision:**`, and the `**Rejected:**` the item's options as answer 3 gives it, `none offered` at k = 0. And free text in "Other" that settles no outcome does not go to the discussion, as the last sentence of answer 3 says for `buttons`: it records nothing, the orchestrator answers it in a message and, in the same turn, the item's window is shown again, as **Explain (`questions_dialog = explain`).** says; only text that asks for every item left to be discussed in chat sends this item and every item left to **The discussion**. Answers 1–7 are otherwise as above, and so is recording — the sub-bullet and `[RESOLVED]` or `[DEFERRED]` in the artifact, the entry in `## Open Questions Log`, the lint of `Questions.md` — and everything after the dialog. An item one of the `{option_warnings}` lines names is still listed by `stage_done_options_note` under the window that opens the stop, and its message says what the artifact lacks — no option, no recommendation, or more than one — and gives the orchestrator's own recommendation.

After the dialog finishes (all items processed OR user aborted), re-run the open-questions inspection on the updated artifact and render the row of the table above for the new result, `stage_done_unparsed_note` included where it applies, until the row is the one with no open items and no warnings or the user picks `stage_done_option_continue` / `confirm_dispatch_cancel`. After Plan, when Plan is due, **After Plan: its open questions.** says what follows instead.

**After Plan: its open questions.** FEATURE, BUG, REFACTOR, TEST and EPIC, in `manual`, after every Plan stage that left a `Plan.md`. In `auto` it does not run. The inspection is **Open-questions inline**'s, over `Plan.md` in place of the artifacts named there: `<core root>/scripts/open-questions.sh --log <task dir>/Questions.md <task dir>/Plan.md`. The table and its windows, the dialog and the recording are the same, the `<stage>` of a log entry being `Plan`. With `--log` every record also carries `logged`: `{question, decision, decided_by}` of the last log entry with the item's number, or `null`. The rules below are added after Plan; where one of them differs from those paragraphs, it holds.
- **Same question.** Before any window, every item whose `logged` is not `null` is compared with it. When the item asks what `logged.question` asks, in the same words or others, the owner has already decided it: the item is not asked, its original bullet is prefixed with `[RESOLVED]`, or with `[DEFERRED]` when `logged.decision` is `deferred`, and there is no new log entry. When the decision is not a deferral and is not the item's `recommended`, or that is in doubt, or `recommended` is `null`, the plan probably left it out: the item also gets the line of **Any other answer.**, with `logged.decision`. That alone dispatches nothing: the window of the table comes, and its continue runs Plan. When `logged.decided_by` begins with `agent`, an agent decided it in `auto`, and only the mark is written: `[ASSUMED]` in place of `[RESOLVED]`, no `**Plan again:**` line even when the decision is not the `recommended`, and the item is not asked; an item whose `[ASSUMED]` the owner took off by hand is asked, as **Edited by hand.** says of the other marks. A different question under a repeated number, a `logged` whose question or decision is empty, or a doubt whether the two are one question: the item is asked as usual. Once a mark is written, run the script again and take the row of the table from its new output.
- **Matching answer.** An answer matches when it is the option the plan is written for: its button, a `stage_done_dialog_accept` that carries it, or a choice of it in the owner's words or in the discussion. That option is `logged.decision` when the log holds an entry for this question whose decision is not empty and not a deferral, whoever took it, an agent or the owner: the plan follows the log, and the item is asked again only because its mark was taken off by hand. When that last entry is a deferral, the entry before it that holds a decision counts, read in `Questions.md`: a deferral does not change the plan. With no such entry it is the `recommended` as `Plan.md` gives it. When a `**Plan again:**` line stood in the item when it was opened again, the plan had not taken the logged decision in, and no answer matches. In doubt the answer does not match. The plan is already written for a matching answer, so nothing is added to the recording.
- **Any other answer.** An answer that does not match by **Matching answer.**: another option, a decision in the owner's own words, a corrected recommendation (**A corrected recommendation.**) that is not the option the plan is written for, or any answer to an item with neither a logged decision nor a `recommended`. The plan is not written for it. Together with recording that answer, before the next item, write into the item the line `**Plan again:** <decision>`, `<decision>` being the log's `**Decision:**` put on one line. The line stands under the item's sub-bullets, indented deeper than the item's bullet, a plain line and never a list item, its key in English at any `[LANG]`. The orchestrator does not judge whether the answer touches a phase. A deferral and a skip are no answers and get no such line. The Plan stage removes the line once the answer is in the plan.
- **Edited by hand.** After `stage_done_option_edit`, compare the items with what they were before the edit. An item marked by hand is one that did not carry `[RESOLVED]` before the edit and carries it now, `[ASSUMED]` turned into `[RESOLVED]` included, or a `[RESOLVED]` item with a number and no log entry for that number. Its answer is the owner's decision: it is logged like any answer of the dialog, the `**Decision:**` taken from the item's own text, and when it does not match by **Matching answer.**, read against the entry that stood in the log before this one, **Any other answer.** adds its line. When the item holds no answer text, the mark comes off and the item is asked. An item whose `[RESOLVED]` or `[DEFERRED]` the owner removed is open again and is asked: a `**Plan again:**` line left in it comes off, and **Same question.** does not close it in that stop.
- **Plan is due.** Plan is due while `Plan.md` holds a `**Plan again:**` line, that is, while `<core root>/scripts/open-questions.sh waits <task dir>/Plan.md` prints a record whose `state` is `replan`. `{ids}` below are the `id` of those records, joined with `, `; for a record with no `id`, the `C<row>` numbers of its line when that is the line under the conditions table, otherwise `Plan.md:<line>`.
- **The repeat.** When the dialog has gone through all its items, whichever value of `questions_dialog` led it, and Plan is due, no window follows, a skipped item left open included: print `info_plan_again` (`{ids}`), then make one dispatch for all the answers, Plan alone, `start_stage=Plan` with `stage_scope=single`, as **Method A — manual mode** does. The only window before it is the one of **An owner gate before a dispatch.**, where a gate concerns Plan. The run's range is unchanged and goes on from the stop after that Plan, where this paragraph runs again from the start; `Run.json` is kept until then (**Deleted**). It is not a `redo`: nothing is archived and no confirmation is asked, but for what **A `replan` holds every later stage.** does before a Plan sent back from a later stage, and a held `redo` or `restart` keeps its action for the dispatch that follows. The repeat goes with the run's own `action` and no `start_phase`: Plan revises the `Plan.md` that is there and keeps its done phases whatever the action. When Plan is not due, what follows the dialog is the paragraph above.
- **A window while Plan is due.** The next stage of every window shown after Plan, the general stop included, is then Plan: `info_plan_due` (`{ids}`) is printed above it, and `stage_done_option_continue`, or its gated form, makes the dispatch of **The repeat.**, never the code stage. Answer 7 dispatches nothing by itself: the window of the table comes back, and the answers given stay recorded.
- **With `estimation_gate: blocked`.** The conditions are asked first, by **After Plan: the estimation gate.** With every one of them answered, these questions come next, then **The repeat.** for both; when no question is open and there are no warnings, it follows at once, with no `stage_done_prompt`. When a condition that was asked is left pending, the general stop follows and these questions are not asked at it. A blocked gate that asked no condition gets these questions before its general stop.

**Before a code stage: the answers it waits for.** FEATURE, BUG, REFACTOR, TEST and EPIC, in `manual` and in `auto`: the items below hold for both, and **In `auto`.** says what differs there. It is step 6.5 of Resolution, and comes before every dispatch whose `start_stage` is Execute, Fix, Refactor or Write — the next stage after a stop, a `continue`, a stage the owner named, a `start_phase`, a code stage resumed after a gate or an error — and before everything done for that dispatch: before step 5.6 records `Base.md`, before `run-file.sh grant`, before the window of **An owner gate before a dispatch.** and before a `redo` or `restart` archives anything. A `fix-review`, its round resumed after a gate included, and a `catch-up` skip it, but for **A `replan` holds every later stage.** Under Method B a `manual` run is one `Skill` call: the main session runs the check before it starts the code stage, though no new call is made. Run `<core root>/scripts/open-questions.sh waits <task dir>/Plan.md --log <task dir>/Questions.md`, on the `Plan.md` of the task being dispatched; with no `Plan.md` the check passes. For an epic that is the epic's `Plan.md` before its Execute; for a step, the step's own before the step's code stage, and also the epic's before the first dispatch of each pending step, whatever its stage, since a new Plan or an edit may have added a line. It prints a JSON array of `{id, line, phase, state, item}`. `[]` → dispatch. Otherwise read it in this order; `{stage}` in the keys is the stage held, or the pending step's id.
- **`unknown`, and no `replan`.** The line names no number, a number neither the plan nor the log holds, or something the script cannot read. A `deferred` record with `item: null` counts as `unknown` too when its question has no text: neither a `**Question:**` in the last entry of `Questions.md` with its number, nor an item with that number in another artifact of the task. Print `answer_wait_unknown`, `{lines}` being one line `Plan.md:<line>: <id, or — when it is null>` per such record: nothing is asked, nothing is dispatched, and the run returns `status: error` with the reason `answer_wait_unknown` and the printed text as its notes, as step 5.5 does with its own key. No stage ran, so the window of **Error mid-range.** is not shown; the next `continue` checks again. In `manual` this item is read first, whatever `open` or `deferred` stands beside; in `auto` it is read last. Beside a `replan` these records neither stop the run nor are asked, since the repeated Plan rewrites their lines.
- **`open` and `deferred`: which are asked.** First **Same question.** of **After Plan: its open questions.** for every `open` record whose `item.logged` is not `null`; no window of the table follows it here. It does not close an item the owner reopened by hand (**Edited by hand.**) and has not answered since: the orchestrator found those items itself after `stage_done_option_edit` and keeps their numbers for the session. A new session cannot tell them, and closes such an item by its log entry. Once a mark is written, run `waits` again and go on from its new output. Every `open` or `deferred` record left is asked, a deferral of the log included; in `auto`, those **In `auto`.** names. Print `answer_wait_intro`, `{waits}` being one line per question, its ID and the phases that wait for it (`Plan.md:<line>` where `phase` is `null`), then ask each question once, in the order of the lines, however many phases wait for it. A `deferred` record with `item: null` is asked by that last entry of `Questions.md`: the text is its `**Question:**`, or that of the item in the other artifact where the entry has none, the options are those of its `**Rejected:**`, split at `; `, where it has them and they are not `none offered`, `recommended` is `null`, and `{section}` is `Open Questions Log`.
- **How they are asked.** As the dialog of **Q-by-Q resolution dialog.** asks them, in the way `questions_dialog` names, with no window that opens the stop. Its windows have no `stage_done_dialog_defer` and no `stage_done_dialog_skip`, and no `stage_done_dialog_hidden_hint`: `confirm_dispatch_cancel` always fits. Under `buttons` an item whose window would hold `confirm_dispatch_cancel` alone, one with no option buttons and a `null` `recommended`, goes to **The discussion** at once. In every message of the discussion `answer_wait_discuss_hint` (`{cancel_word}`) takes the place of `discuss_answer_hint`. A reply or text in "Other" that defers or skips, the defer word and the skip word included, is no answer: record nothing, print `answer_wait_needs_decision`, `{phase}` the phases that wait for the question, as `{waits}` names them, joined with `, `, and ask the same question again.
- **Recording.** The dialog's, the `<stage>` of the log entry being `Plan`, together with **Matching answer.** and **Any other answer.** On a deferred item `[DEFERRED]` becomes `[RESOLVED]`, and the log gets a new entry, the old one kept. With `item: null` the plan has no bullet to mark: a bullet with that number in another artifact of the task gets the mark and the sub-bullet, and the line of **Any other answer.** goes into `Plan.md` under the first `**Waits for answer:**` line that names the question, as `**Plan again:** <id>: <decision>`, a plain line with a blank line before and after it.
- **When everything is answered.** Run `waits` again. An `open` or `deferred` record it still prints, as a repeated number leaves one, is asked by the items above. What follows is `manual`'s; `auto` goes on by **In `auto`.** With none left, any `replan`, from these answers or from before → **The repeat.** instead of the code stage: Plan alone, of the task whose `Plan.md` holds the line, with `info_plan_again`. A `replan` with nothing to ask goes there at once, with no window: the owner's word to go on was already given. After that Plan comes its normal stop, whose continue makes the dispatch that was held, its `start_phase` included while the new plan still has that phase, and this check runs before it again. When the held dispatch was an epic's pending step and the Plan that ran again is the epic's, the continue dispatches the epic's `Execute` instead (references/epic.md, Dispatch, **The epic's plan ran again.**). `[]` → the code stage.
- **A `replan` holds every later stage.** Before any other dispatch whose `start_stage` comes after Plan, in both modes, a `fix-review` and a `catch-up` included, run the same `waits`; only a `replan` counts there. With none the dispatch goes. With one it is dropped before its round is recorded or its backup taken, and an ordinary `continue` held at the code stage takes its place: the items above and below go on from there, up to the end stage the run had. The `continue` carries no fix-round fields, since a fix round would pass over the phase the answer adds. `run-file.sh set-range` writes the new range when there is a `Run.json`. When a `fix-review`, `catch-up`, `redo` or `restart` was dropped, print `info_replan_dropped` (`{action}`, `{task_id}`). Every dispatch a `replan` or a dispute sends to Plan, mid-run ones included, first does two things, unless a `redo` or `restart` still waits for its reset, which needs neither, or does them itself. It copies `Review.md`, `Validation.md` and `Done.md`, those that exist, into `_archive/` as the `fix-review` paragraph of **After Review: `CHANGES_REQUESTED`.** does, the range's later dispatches carrying the same `archive_paths`. And it applies references/restart.md, **A paused round before a new Review.**: the findings a paused round left are shown, `Plan.md` marks them as left, and the new Review of the range judges the code anew. A last `R<n>` row at `⏸️` whose round failed Validation, as State Detection item 8 reads it, goes to `✅` too, right before the dispatch: the range's own Validation checks that round's code too, and the old failure would otherwise be shown in place of the new phase. A task in `DONE/` moves out and back as for a `catch-up` (references/restart.md), a Done after a fix round of that range included. An epic's step does not move: the mark alone keeps it open. `Done.md` stays in the folder, since the round count, the closed findings and `after_done` are read from it, and is marked: after the move and the copies run `bash "<core root>/scripts/restart-task.sh" reopen <task dir>`, which writes the line `[REOPENED] = <date>` into it and does nothing when there is no `Done.md`. Without the mark a `continue` after a break would take the task for a finished one (State Detection item 1) and never reach the phase the new plan adds. The move, the copies and the mark come after the window of **An owner gate before a dispatch.**, right before the dispatch, so a "no" there leaves the task as it was. An exit 2 is a stop: show its stderr, dispatch nothing, and say that the task now lies in `ACTIVE/` when it was moved. Once a run returns with Done completed, `bash "<core root>/scripts/restart-task.sh" close <task dir>` takes the mark off, before the task goes back into `DONE/`; a phase it prints keeps the mark on and the task in `ACTIVE/` (**The task's documents.**).
- **Plan never repeats on its own.** In `auto`, once a Plan that found an answer already recorded has completed in this run, a `replan` for that answer is not sent to it again, nor is one **Same question.** has just written for it: nothing is dispatched, print `answer_wait_plan_kept`, `{lines}` being one line `Plan.md:<line>: <id, or — when it is null>` per such record, and return `status: error` with that key as the reason and the text as its notes. An answer the owner gives now, to any question, sends Plan again, and a new `continue` sends it once more.
- **In `auto`.** The questions asked are each `open` record whose `item.recommended` is `null` and every `deferred`, one with a recommendation included: an agent never lifts the owner's deferral. An `open` record with a recommendation is not asked, since Plan decides it. When anything was asked, or there is a `replan` or an `open` record with a recommendation, the range goes from Plan instead of the code stage: print `info_auto_plan_first`, `{ids}` being the numbers just answered, those of the `replan` records as **Plan is due.** names them and those left to Plan, each once, joined with `, `. Then make one dispatch in `auto`, `start_stage=Plan`, `stage_scope=forward`, `end_stage` the run's end stage — its `end_stage`, the `start_stage` of a `single` run, or else the profile's last —, with the run's own `action` and the held `start_phase`; it archives nothing beyond the copies **A `replan` holds every later stage.** names. An `unknown` beside any of these neither stops the run nor is asked, since Plan rewrites its line; `unknown` alone returns `answer_wait_unknown` as its item says. `[]` → the code stage. Two kinds of dispatch send Plan alone, `end_stage=Plan` and no `start_phase`, and once it returns the held dispatch follows without a stop, through this check again: a `redo` or `restart` held at a code stage whose plan has not been reset yet, since the reset belongs to the code stage (references/restart.md), and an EPIC, whose range is two calls (references/epic.md; there, for a held pending step, **The epic's plan ran again.** names what follows instead).
- **A return with `waiting_questions`.** An `auto` run comes back with it after Plan, before the code stage, with `next_recommended_action: ask_user`. The item above handles it, from a fresh `waits` call and not from the field; `{stage}` is the code stage of the profile. With `estimation_gate: blocked` in the same return, **After Plan: the estimation gate.** comes first; where it ends in the general stop, these questions wait for the next code stage. Plan has just had its turn, here and in the check right after a Plan sent alone, so every `open` record left is asked, whatever its `recommended`: sent back to Plan, it could return the same way without end. A `replan` left goes by **Plan never repeats on its own.** A gate the owner allowed in a window of this run stays allowed for the stages that window covered and is not asked about again there; any other stage, and a gate refused, is asked about as usual. A Plan sent alone is granted only what concerns Plan: the orchestrator keeps the rest for the session and writes it with the `grant` of the held dispatch; a new session asks again. The new Plan may raise a question of its own, and the run then comes back for it; one the owner has already answered is not asked again, **Same question.** closing it by its log entry. On `[]` a range that ends at Plan is over.
- **Cancel.** `confirm_dispatch_cancel`, the cancel word or a dismissed window dispatches nothing, neither the code stage nor Plan: the run returns `status: cancelled` with the reason `status_cancelled_user_no`. The answers given stay recorded, their `**Plan again:**` lines too, and the next `continue` starts from them.

**An agent's decision changed.** FEATURE, BUG, REFACTOR, TEST and EPIC, in `manual` and in `auto`. A question an agent decided in `auto` carries `[ASSUMED]`, and `<core root>/scripts/open-questions.sh assumed <task dir>` prints each such decision. The owner may dispute or confirm one in their own words, at any stop, "Other" of its window included, or in the request of a new run. Such words are a decision and not a directive: they do not go to `Run.json`. Which question they mean, or whether they decide it at all, is asked back when in doubt, and nothing is recorded until it is clear.
- **Disputed.** The log gets a new entry in the form of **Q-by-Q resolution dialog.**, the old one kept: `<stage>` is `Plan`, the `**Decision:**` is the owner's and `**Decided by:** owner, <ISO date>`. In every document of the task that holds the item, `[ASSUMED]` becomes `[RESOLVED]` with the decision as its sub-bullet. The item in `Plan.md` gets the line `**Plan again:** <decision>`, as **Any other answer.** writes it; when the plan does not hold the item, the line is `**Plan again:** <id>: <decision>`, a plain line before the plan's first `##` heading, with a blank line before and after it. Then Plan is dispatched, whatever stage would have come next, code already written included: done phases stay, and the change becomes a new phase. When the same reply picks findings for a fix round, **One reply with findings and a decision.** says what happens to them. In `manual` that is **The repeat.**; in `auto`, the dispatch of **In `auto`.** above. That dispatch and the range after it go as an ordinary `continue`, by **A `replan` holds every later stage.**; only a `redo` or `restart` that still waits for its reset at a code stage follows as it was held. Several decisions disputed at once are all recorded first, for one dispatch. With no `Plan.md` yet there is no line and no extra dispatch: the Plan to come reads the log.
- **Confirmed.** The owner agrees with the agent's decision: the entry and the mark only, no `**Plan again:**` line and no Plan. The stop then goes on as it was.

**Scope:** the inspection runs ONLY at stage-done boundaries that produce a research-style artifact, and after Plan by **After Plan: its open questions.** It does NOT run after Execute / Validation / Review / Done. **Before a code stage: the answers it waits for.** is a check of its own, in both modes, tied to a dispatch and not to a stage-done boundary. Of the `workflow-*` Output Contract the open questions use one field, `waiting_questions`, which only an `auto` run returns; `next_recommended_action` takes no new value.

**Step anchors.** After the Plan stage of an EPIC that chose decomposition, at any scale, run
`<core root>/scripts/lint-step-anchors.sh <task_dir>`, the core root being the directory that holds
`workflows/` (`conventions/agent-tooling.md` → Plugin Roots And Templates). It checks the three
anchors of every step's `Task.md` not yet started, and prints one line per finding on exit 1. Length
is not measured (`conventions/task-scale.md`).

→ references/epic.md, **Step anchors: an epic's step documents**

→ references/epic.md, **Step anchors: a step's `Task.md` sent back**

→ references/epic.md, **Step anchors: an EPIC range in `auto`**

**Artifact language.** After a stage returns and before rendering
`stage_done_prompt`, or once when an `auto` Method A range returns, over what the range wrote, run
`<core root>/scripts/lint-artifact-lang.sh`, at the task folder's path. When a REVIEW result reports
`moved-to-done` (`action_taken` under Method A, `moved-to-DONE` in the notes under Method B), the
folder has moved: this check and the ones that run at the same boundaries run at the task's new
`<tasks_root>/DONE/<folder>` path. It reads `lang` through `resolve-settings.sh`
and measures the prose of the task folder's own artifacts; which files, what counts as prose and
where a finding starts are `conventions/artifact-language.md`'s.
Exit 0 reports only what the script printed on
stderr, if anything. Exit 2 is reported as the script printed it, and the run carries on.

→ references/epic.md, **Artifact language: an epic's step folders**

On exit 1, act only when the `(lang …)` the findings end with is the contract's `lang`. The two are
separate readers of `[LANG]`; when they disagree, report it once with key `lang_readers_disagree`
(`{measured}`, `{lang}`) and send nothing. Otherwise report each finding with key `lang_mismatch`
(`{artifact}`, `{section}`, `{lang}`), then send each file it names back **once** to the role whose
call writes it — for a file in a step folder, the column its own `Task.md` `[TASK_TYPE]` names:

| Artifact | FEATURE | BUG | REFACTOR | TEST | QUICK | EPIC | RESEARCH | REVIEW |
|---|---|---|---|---|---|---|---|---|
| `Research.md` | architect | architect | architect | tester | — | architect | `research_agent` | — |
| `Reproduce.md` | — | diagnostics | — | — | — | — | — | — |
| `Plan.md` | architect | architect | architect | tester | developer | architect | — | — |
| `Validation.md`, `ManualChecks.md` | validator | validator | validator | validator | validator | — | — | — |
| `Review.md`, `ChangesRequested.md` | reviewer | reviewer | reviewer | reviewer | reviewer | — | reviewer | reviewer |
| `Walkthrough.md` | architect | developer | refactorer | tester | developer | architect | — | — |
| `Done.md` | architect | developer | refactorer | tester | developer | architect | architect | reviewer |
| `Docs.md` | developer | developer | refactorer | tester | developer | architect | — | — |

A `—` owner, whether a `—` cell above or a role the `agents` map resolved to `—`, sends nothing: the
finding is reported with key `lang_mismatch_unowned` (`{artifact}`, `{section}`, `{lang}`) instead.
A file already sent back in this run is not sent again: a later boundary reports its findings with
key `lang_mismatch_persists` instead.

The role resolves through the contract's `agents` map, on the model of the call that writes the file
(`conventions/stage-dispatch.md` → Model and effort: kind `walkthrough` for `Walkthrough.md`, `done`
for `Done.md`, `mechanical` for what REVIEW's `auto-move` writes — its `Done.md` and
`ChangesRequested.md` — and `stage` for the rest); the effort is the
session's, since this dispatch takes none. The brief names the language in words and asks for one
thing: the prose of the named sections rewritten in it. Headings stay as they are, except a title the
artifact's own skill calls prose, such as a manual check's case title; field labels, status words,
code, identifiers, paths, commit subjects and quoted logs and messages stay as they are too; no new
finding, no re-investigation, no change to any verdict line. Then run the script again. A finding
still there is reported with key `lang_mismatch_persists` (`{artifact}`, `{section}`) and the run
carries on — a second round would cost more than the file is worth to the run, and the finding stays
in front of the user. After an EPIC's Plan, run this script and the step anchors both
before sending either rewrite; when both name one file, the language goes first: an anchor is easier
to fill in the language the file keeps.

**Walkthrough integrity.** At the same boundaries, run `<core root>/scripts/lint-walkthrough.sh` on
every folder the language check measures there — the moved `<tasks_root>/DONE/<folder>`, each step folder of
an EPIC range. It checks `Walkthrough.md` against the task's history and against its own header: a
commit a reset or a squash dropped, a section the file's depth requires, a `deep` section holding
several commits, a commit of a declared range the body never names — and, as class `style`, how its
prose reads: a sentence over the word limit, identifiers where the skill keeps them out, a `deep`
commit section without its labels. Run it with `--words-per-sentence` taken from the contract's `words_per_sentence`, so that a `style` line follows the run's limit, a `--set budgets.words-per-sentence` included, and not the folder's. When the folder's `walkthrough_when` is `done`, a boundary before Done adds `--history-only`: no writer has run yet, so a file that stops short of the newest commits is not a finding, while a commit it names that the history lost still is; the boundary after Done runs it without the flag. `--current`, which measures `walkthrough_current`, does not count
the `style` class: its verdict is the history and the coverage only, so a style finding the writer
already had once never sends the writer back at Done. The writer runs it too; this run
is the measurement its word does not replace. On exit 1, report each line with key
`walkthrough_lint_finding` (`{line}`), except a `style` line, which is reported with key
`walkthrough_lint_style` (`{line}`). A `style` line never sends the file back: the writer's own run
of the script already handed it every style finding once, so what is left goes into the report.
Only when a line of any other class is among them, send the file back **once** to the role the
table above names for `Walkthrough.md`, on the model of kind `walkthrough`, asking for one thing:
apply `task-walkthrough` → `## Refreshing` to the lines named, nothing else;
name only the lines of the other classes. Then run the script again; a line of those classes still
there is reported with key `walkthrough_lint_persists` (`{line}`), a `style` line with
`walkthrough_lint_style` again, and the run carries on. A file already sent back in this run
is not sent again: a later boundary reports its lines with `walkthrough_lint_persists` instead, and
a `style` line with `walkthrough_lint_style` as always. Exit 2 is reported as the script printed it,
and the run carries on. Run it with the language check before sending any rewrite; when both name
one file, the walkthrough goes first: it removes and restores sections the language check would
otherwise rewrite.

**Stage leftovers.** A stage can leave a process running or a file changed that nothing in its
report explains: a test build under an MCP server outlives the agent stopped over it, a driver keeps
its session after `unavailable`, a read-only SQLite open rewrites a committed fixture. Measure it
rather than trust the report.

Once per run, before the first `snap`, learn what the driver's server keeps running between calls.
Take `driver` as the Driver pre-flight does (**Routing**, check 4) and, unless it is `—`, invoke
`<driver>:manifest` — when the pre-flight already did, use what it read — and take the `## Daemons`
block (`conventions/driver-contract.md`). Do this whatever `drive_app` and the stage range are:
Reproduce drives the app too. One reading serves the whole run. When the driver, its manifest or the
block is missing, say nothing, since the warnings are the pre-flight's, and skip every step below that
needs the block.

The files this paragraph keeps in `"${TMPDIR:-/tmp}/spine-stage-leftovers/"` are named by `<driver_session>`,
the value this run's own contract carries, and never by the task's number: every chat on the machine
shares that folder, and two projects, or two clones of one, may run a task of the same number at once.
So `<driver_session>` must be known before the first `snap`, and before the list of sessions below, whatever
the driver is.

With `ends = session`, still before the run's first `snap`, write down which sessions are open already: a
file, since the context may be compacted before the run ends. List them with the tool of the connected
server — the prefix the pre-flight's rule picks from the manifest's `namespace` — and write to
`"${TMPDIR:-/tmp}/spine-stage-leftovers/<driver_session>.sessions"` one line per session, its name and its device,
making the folder if it is missing; an empty list is an empty file. A `continue` of an unfinished task
keeps the file that is there, since it says what was open before the task's work began, and lists only when
there is none; any other start of a run writes a new one over whatever an earlier run left. When a new one is
due and no tool of the driver is there or the list fails, remove the file if there is one, and say
nothing. A session's name is data another chat chose: quote it wherever a command holds it.

Before every dispatch, Method A or B, run
`<core root>/scripts/stage-leftovers.sh snap --out "${TMPDIR:-/tmp}/spine-stage-leftovers/<driver_session>.snap"`
with `--root` for every entry of the contract's `roots` and `--exclude` with `<task_dir>` whose
status directory is replaced by `*`, quoted (`'<tasks_root>/*/<task folder>'`), so the task's own files
stay out under whichever status directory the stage moves the folder to, and
`--task-dir '<tasks_root>/*/<task folder>'`, the same glob: what the task folder may not hold — a log, a
long-run sidecar, anything outside the allowlist the script names — comes back as an `added` line
whose `root` is the task folder. Add `--exclude '<tasks_root>/_calibration'` as well,
`<tasks_root>` being the folder that holds the status directories: Done writes the calibration logs
there by design (`run-forecast`, `feature-estimation`), and the commit of the task's documents takes
them in. Add `--project <project root>`, the folder that holds the project config: a file its
`## EnvironmentWrites` block names is one the environment rewrites on every build, a lockfile a local
dependency mode writes, and asking about it after every task only spends the user's answers. `diff`
prints no line for it and records it as left in the task's memory, so it is never restored and the
report at Done names it under `leftovers_held` while it differs from HEAD. A line of the block that
does not parse is reported on stderr at `snap`, and that file is asked about as any other. For every folder `<dir>`
the `dirs` row of the platform manifest's `## Build traces` names, if it has one, add
`--exclude '<root>/<dir>'` and `--exclude '<root>/*/<dir>'` for each root: the build's own traces
are not leftovers (`conventions/platform-contract.md` → `## Build traces`). For every `process` row
of the driver's `## Daemons`, add `--daemon '<text>'`, a `'` inside the text written `'\''`: `diff`
then prints neither such a process nor anything running under it. After the stage
returns — at the artifact language check's boundaries, and also after `status: error`, after
`status: interrupted` and after a `TaskStop` of your own, before `stage_error_prompt` or `out_of_profile_prompt` — run
`<core root>/scripts/stage-leftovers.sh diff "${TMPDIR:-/tmp}/spine-stage-leftovers/<driver_session>.snap"` — the
file is the only argument. Exit 0 says nothing.

With a `## Daemons` block, after every `diff`, whatever it said, and before anything it printed is
reported or asked about, end what this run left in the driver, without a question. Run
`<core root>/scripts/stage-leftovers.sh daemons "<snap>"`. Exit 0: nothing to do. On exit 1 the `ends`
row decides:

- `ends = session`: with the same server's tools, list the open sessions and close those named
  `<driver_session>` or `<driver_session>-<number>`, never a session of another name: it is another
  task's or another chat's. When no tool of the driver is there and the `.sessions` file exists, the
  server was connected and no longer is: say it in one line for the whole run with `driver_end_failed`,
  `{what}` the driver's name, `{reason}` that the driver's server is not connected, and close nothing.
  Without the file there is nothing to do.
- `ends = kill`: pass each `new=1 own=1` line to `stage-leftovers.sh kill` as `<pid>:<start>`, and no
  other line: the others ran before the stage or are not this chat's. `kill` prints `killed` even when
  the system refused the signal. After `kill`, run `daemons "<snap>"` once more: a line with the same pid
  is a process that did not stop.

Say nothing when it worked. When a session could not be listed or closed, a process did not stop,
or `daemons` or `kill` exits 2, report it in one line with key `driver_end_failed` (`{what}`: the
session's name, the process's command, or the driver's name when neither is known; `{reason}`: what
the tool or the script printed, or that the process is still running), do not try again, and the run
carries on.

On exit 1 of `diff`, report each `process` line with key `leftover_process` (`{pid}`, `{age}`, `{parent}`,
`{cmd}`) and each `tree` line with key `leftover_tree` (`{root}`, `{path}`, `{change}`) — a line
that ends in `again=1` with key `leftover_tree_again` (`{root}`, `{path}`) instead — then AUQ
with key `leftovers_prompt`: `leftovers_option_kill` runs `stage-leftovers.sh kill` with each
line's `<pid>:<start>`; `leftovers_option_restore` runs
`stage-leftovers.sh restore "<snap>" <root> <path>…`, once per root, for the
`modified` and `deleted` lines only — an `added` file in a root is shown, never removed;
`leftovers_option_remove_added`, offered only when some `added` line's `root` is the task folder, runs
`rm -f -- <root>/<path>` for each `added` line whose `root` is the task folder, and for no other;
`leftovers_option_leave` acts on nothing. The first three are the actions, and they act on different
leftovers, so a window that offers two actions or more is one question with `multiSelect`, its text
`leftovers_prompt` followed by `leftovers_prompt_several`; a window that offers one action, single choice, is
asked as before. The checked actions run in this order whatever order they were checked in: `leftovers_option_kill`, `leftovers_option_restore`, `leftovers_option_remove_added`;
`leftovers_option_leave` checked together with an action counts for nothing, and an answer with nothing checked is `leftovers_option_leave`. Then, whatever the answer, run
`stage-leftovers.sh leave "<snap>" <root> <path>…`, which touches no file, with every line of a project root that was not restored
— not passed to `restore` — `modified`, `deleted` and `added` alike, never a line whose `root` is the task
folder: the next snapshot takes these files in and no later stage asks about them, so this is what
lets the report at Done name the ones the task never committed. Each path goes with the `root` of its line exactly as `diff`
printed it, the key the memory is written under. When `restore` exits non-zero, git could not
restore some path — an untracked file is one: report what it printed; the other paths were restored
and remembered, and the run carries on. `<snap>` is the file `snap` wrote; the task's memory sits beside it,
`<driver_session>.memo`, and holds what was restored and what was left. A path in double quotes is one whose name holds a control
character, quoted as git quotes it: show it, and leave it out of every option that acts on a path. A path that ends in `/` is a folder
holding a repository of its own: show it, and never remove it — it may hold work pushed nowhere. Act on nothing before the user answers, what `daemons` printed aside: the process may be another session's build
that reparented, the file an edit the user made while the stage ran.

Every option of `leftovers_prompt` carries no suffix `auq_stage_recovery_recommended_suffix`, and the
options keep the order above: the general rule of a recommended first option does not apply here,
since a restore of a file the build rewrites only asks the same question after the next stage. The
one exception is `again=1`: the file was restored and came back with the content the restore
removed, so the build or the environment writes it, not the stage's work. When some line carries it,
`leftovers_option_leave` goes first, with that suffix, and when `leftovers_option_restore` would take
such a path, its description gains `leftovers_option_restore_again`. A change with other content
is an ordinary line, and the first change of any file is always asked about with no suffix.

Once a return's `last_completed_stage` is `Done`, after the task's documents are committed or left
uncommitted, run `<core root>/scripts/stage-leftovers.sh held "<snap>"`. On exit 1 report each
`held root=<root> path=<path>` line in the final report with key `leftovers_held` (`{root}`,
`{path}`) — a file a stage changed that was not restored and the task never committed — then delete the memo; on exit 0
delete it too. Exit 2 is reported as printed, the memo stays, and the run carries on.

Once the task's last stage is done — a `last_completed_stage` of `Done`, or for REVIEW of `Review` or
`AutoMove` or `Auto-move`, two spellings of one stage — and `ends = session`, list the open sessions again,
after that stage's `daemons` step and whether or not `daemons` printed a process. An open session named
`<driver_session>` or `<driver_session>-<number>` is this run's own: report it with `driver_end_failed`, never with `driver_session_open`; `{reason}` is why it was not
closed, or that it is still open. One that this run already reported with `driver_end_failed`, at a
stage's `daemons` step, is not reported a second time. Then compare with `<driver_session>.sessions`: for each session
that no line of the file gives with the same name and device, and whose name does not start with `spine-`, add a line
to the final report with key `driver_session_open` (`{session}`, `{device}`). Sessions that were open before
the run and `spine-` sessions of other tasks are not mentioned, and a session that a step's own run
reported with `driver_session_open` is not reported again at the Done of its epic in the same chat. Without the file, or when the sessions
cannot be listed, say nothing about them. Then delete the file. Ask nothing. When the owner then asks to
close one, close it with the server's tool, by the name they said. When no tool of the server is there, say with `driver_end_failed`
that the driver's server is not connected, and close nothing: never close a session by a command.

Under Method A, once `Workflow` has accepted the call, start
`stage-leftovers.sh watch --dir <transcript dir> --stall <60 × long_run.stall> --idle <60 × long_run.max>`
through `Bash` with `run_in_background`, the transcript dir being the one the `Workflow` result
names. Its exit wakes you. When the workflow's own notification arrives first,
stop it with `TaskStop` on its background task — never through `pkill` or `pgrep`: its command
line names no task, and a pattern finds the watches of every session on the machine. A watch whose
session has closed exits by itself (6). Exit
4 means an agent's `mcp__*` call has had no answer for longer than `stall`: report its first line
with key `stage_call_hung` (`{agent}`, `{tool}`, `{age}`), the `proc` lines under it as printed,
and AUQ: `stage_call_hung_option_kill` (`stage-leftovers.sh kill` on the process the user picks —
the tool returns an error to the agent and the stage goes on; start the watch again),
`stage_call_hung_option_wait` (start it again with `--since <now>` in epoch seconds, so the same call
wakes you only after another `stall`) or `stage_call_hung_option_stop` (`TaskStop`
the workflow, then the `diff` above). Exit 5 means no transcript moved for `max`: say so and do not
restart it. Any other exit, except the one your own stop causes, means the watch itself failed and
the stage runs unguarded: report it with key `stage_watch_failed` (`{code}`) and the last line it
printed, do not restart it, and let the stage go on. Method B has no watch: the stage runs in this session, and nothing is left to wake it.

**Per-phase commits vs flow-level commits.** The "commit always confirmed with user" rule applies ONLY to flow-level wrap commits the orchestrator itself initiates (squash, merge, push) — these are user-confirmed regardless of mode. **Per-phase commits inside a workflow-* multi-phase stage (Refactor / Execute / Fix / Write) are autonomous** — the workflow-* skill creates one commit per green phase without a user prompt, in both manual and auto modes. The orchestrator MUST NOT misread "does not confirm commit with user" inside workflow-* skills as "does not commit at all"; per-phase commits are mandatory for the phase invariant ("each phase independently buildable+test-passing+committed") to hold against interrupts.

**Backup before overwriting / removing an artifact:** copy to `<tasks_root>/<STATUS>/<task_id>-*/_archive/<stage>-<timestamp>.md`, where `<timestamp>` is ISO-8601 without colons (`2026-04-25T143022`). The orchestrator makes the backup BEFORE calling workflow-* and passes the paths via `archive_paths` in the outbound contract. The copied file stays in the task folder. A `restart` and a `restart-full` make no such copy: `restart-task.sh archive` moves their documents (references/restart.md, **The Plan of a restart.**).

In `manual` mode, a structured confirmation is mandatory before the backup / removal.

## Stage Management

Triggers (free-form, parsed into `action` + `stage_target`):

| User text | action | stage_target | stage_scope |
|---|---|---|---|
| "run 026" / "do 026" / "execute 026" | `run` | null | `forward` (from the state-detection point) |
| "continue 026" | `continue` | null | `forward` |
| "do 026 up to plan" | `run` | null (`end_stage=Plan`) | `forward` (capped at the top) |
| "only plan for 026" / "only research for 026" | `run` | `<stage>` (`end_stage=<stage>`) | `single` |
| "start from Plan for 026" | `run` | `Plan` (as `--from`) | `forward` |
| "redo plan for 026" | `redo` | `Plan` | `single` |
| "start from phase 2.3 for 026" | `run` | `<stage>:phase=2.3` | `forward` (from the phase anchor) |
| "redo phase 2.3 for 026" | `redo` | `<stage>:phase=2.3` | `single` (at the phase level) |
| "redo phase R2 for 026" | `fix-review` with `fix_round` 2 and `redo_after_validation` while State Detection item 8 or 11 holds for `R2` (Gating → **After Validation: a fix round did not pass.**, its redo option); otherwise as `redo` of a phase: `redo` | while either holds: null; otherwise `<stage>:phase=R2` | while either holds: `forward` (up to Review); otherwise `single` (at the phase level) |
| "rerun validation for 026" | `redo` | `Validation` | `single` |
| "start over for 026" | `restart-full` | null | `all` |
| "catch up 026" | `catch-up` | null | `forward` |
| "fix review 026" | `fix-review` | null | `forward` |

> Note on the semantics of "rerun": `rerun <stage>` = `redo` of a single stage (an atomic redo). Do not confuse it with `restart`, which resets `<stage>` AND every subsequent stage. The user verb "rerun" here is closer in meaning to "redo atomically" than to "reset and walk through to the end again".

`run --from <stage>` archives nothing and starts from `<stage>`.

→ references/restart.md, **Action and archival semantics**

→ references/restart.md, **Catch-up from `DONE/`**

→ references/restart.md, **All redo / restart operations in manual mode require a structured confirmation BEFORE archiving.**

Command validation:
- "only Plan" / "start from Plan" without `Research.md` (for profiles that have a preceding `Research`) → error using key `error_research_required` with placeholder `{stage}`.
- "redo <stage>" with no `<stage>` artifact present → error using key `error_redo_no_artifact` with placeholders `{stage}` and `{from}`. `{from}` is the stage to run instead: Plan for Execute, Fix, Refactor and Write, whose phases it writes, and `<stage>` itself for any other. The artifact of a code stage (Execute, Fix, Refactor, Write, Edit), and of one phase, is `Plan.md`.
- An out-of-profile stage name → handled centrally in Resolution Algorithm step 5.5 (manual: stage picker; auto: hard error using key `error_stage_not_in_profile`).

## Subagent Context

The workflow-* subagent receives:

1. The full text of the task's `Task.md` (as is).
2. A short summary of previous stages (1–3 paragraphs): what was done, key decisions, open questions. Pulled from the most recent artifacts (`Research.md`, `Plan.md`).
3. Stack: the `stack` value from the Outbound Contract.
4. Mode: `mode` from the Outbound Contract.
5. Lang: the `lang` value from the Outbound Contract (resolved once via the
   Language Resolution section). The subagent writes artifact **prose** and its
   final report in `lang`; artifact **structure** (headings, field labels,
   status enums) stays EN. See `conventions/i18n.md` → "Artifact authoring
   rule". Passing `lang` explicitly means the subagent never re-reads
   the project config to decide output language. Name it in words —
   `English`, `Russian` — at the start of the prompt and again as its last
   line: a code on one line of a long English prompt is the line an agent loses.
6. Agents: the `agents` map from the Outbound Contract — the role-to-agent
   binding each stage dispatches through.

**The stack does not need to be re-sent in full text:** the skill does not read the project config — stack, mode, and paths come from the context the active agent host typically loads at session start (when `CLAUDE.md` is present at the project root and imports the project config via its `@./` line). The orchestrator parses this already-loaded context to resolve priorities.
