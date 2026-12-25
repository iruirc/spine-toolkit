---
name: phase-verification
description: "Use at Plan to decide how much each phase checks before it commits, at the implementing stage to run exactly that, and at Review to judge the choice. The rung follows from what a phase changes for the modules that depend on it, never from how risky the edit feels, and the regression belongs to Validation, whose set this skill also defines. Governed by `[PHASE_VERIFICATION]` in Task.md and the project config."
---

# Phase Verification

Every phase ends buildable, green and committed, so it can be reverted or bisected on its own. This skill decides how much "green" means. Too little, and a break surfaces at Validation across a dozen commits; too much, and every phase re-runs what Validation is about to run anyway. **The task's regression belongs to Validation. A phase checks what it can break.** What Validation runs is defined under `## Validation's regression`.

## Terms

- **Perimeter** — the modules a phase edits.
- **Dependent** — a module the phase does not edit that builds from the perimeter's source in this task's checkouts. A consumer pinned to a published version cannot see the change and is not a dependent here.
- **Part** — a piece of a module the project declares to be checked by parts; `## Module parts`.

## The rungs

Each rung includes the one above it.

| Rung | When | What runs |
|---|---|---|
| `internal` | nothing outside the perimeter can see the change | build and the tests of the perimeter |
| `surface` | what dependents build against changes, but not what they observe: new API nobody calls yet, removal of something nobody calls any more, build configuration | + a build of every dependent — the narrowest build that covers them all |
| `behaviour` | what dependents observe changes: the semantics of an existing call, a default value, a shared test fixture | + the tests of the dependents that observe it, by name — not all dependents |

The tests of the perimeter are every test of the modules it edits, in a declared module those of the parts it edits (`## Module parts`) (with no modules, the whole suite is the perimeter's tests, not finding 3 of `## Review`): Validation counts that run. A dependent's tests are named by class, never run whole; a full test plan of the app, or all tests, in a phase's checkbox at `proportional` is finding 3 of `## Review`.

## Choosing the rung

Ask in this order and stop at the first yes:

1. Does any call from outside the perimeter get a different result, a different error or a different state? → `behaviour`
2. Does anything visible outside the perimeter appear, disappear or change its signature? → `surface`
3. Otherwise → `internal`

Answer from a **usage search** of what the phase changes, not from memory: a `behaviour` line names the dependents the search found, a `surface` line states that nothing outside calls what changed. How to search is the platform agent's business. In a declared module, outside the perimeter includes another part of the same module.

**Doubt raises one rung, never to `full`,** and the line says what the doubt is — a changed value written into a serialized format no code search reaches, say. Over-claiming costs a few dependents' tests; under-claiming costs a bisect.

| Phase | Rung |
|---|---|
| adds `Money.round`, nothing outside calls it yet | `surface` |
| changes the rounding mode inside `Money.add`, which Checkout and Cart call | `behaviour` — Checkout, Cart |
| renames a private helper | `internal` |

## Module parts

A project whose code sits mostly in one large module declares it in `## TestScopes` of its config (`docs/configuration.md`), and the declaration arrives in the contract as `test_scopes`: per module, `parts_below`, a path from the module's source root, and `always`, test sets that run every time. An empty list, or a module not in it, changes nothing above.

Every file of the phase's diff in a declared module is mapped in this order, and the first rule that fits decides:

1. under a source or test root of the module, below `parts_below` by at least one folder → the part `<parts_below>/<folder>`, the first folder below it; a test file belongs to the part of the same path;
2. a file outside every part whose readers a usage search finds, all of them → the parts of those readers. A reader is a test that opens the file by path, code that loads it, in a file of keys every use of a key the phase adds, changes or removes, and, for a changed value, a test that holds the old text. A reader in an `always` set adds nothing; code that loads it belongs to the part it lies in, whose tests then run; a reader that is neither code nor a test, a build task say, has no part and runs in the phase as a checkbox of its own. The line names the file, its readers and how they were found. How to find them on a platform, its `test-frameworks` says under `## Module parts` (topic **testing**);
3. anything else in the module — a file whose readers are not all found or are in doubt, a reader outside every part, the module's build script or a file that configures the build, a file whose root is in doubt, any file where the platform's `test-frameworks` says nothing on finding readers → the whole module: the phase runs it whole as above, and the line names the file.

A test of another part that compares a message's literal text, with no reference to its key and no old text a search finds, is missed by the phase's check; Validation still runs it, since parts narrow a phase's check, never the regression.

| Rung | What runs inside a declared module |
|---|---|
| `internal` | build of the module, the tests of the parts the phase edits, the `always` sets |
| `surface` | the same: the module's build already covers every consumer inside it |
| `behaviour` | + the tests of the parts the usage search finds observing the change, by class |

A state of the whole process — a singleton, a global setting, a static field — breaks the isolation of parts: when code or a test the phase edits reads or sets one that code or a test of another part also sets, a run of the edited part alone can pass while the module run at Validation fails. The usage search looks for such a state as for any rung, and the phase runs the module whole; the **Verification:** line names the state, and its rung stays what the questions give, never `full`.

| Phase | What runs |
|---|---|
| edits a test of part `cli` that checks a message text which a test of part `i18n` configures | the module whole — the line names the message language the `i18n` test sets |

The phase's rung is the higher of what the questions give for its parts and for its dependent modules. A part that has no tests gets no checkbox, and the line says `` `<part>`: no tests ``; the build and the `always` sets still cover it. A run of parts gets no `ran:` line, as a run of named classes gets none, so Validation never carries it and runs the module whole itself.

The platform's `test-frameworks`, its `## Module parts` (topic **testing**), says how parts and `always` names become a command. Where the platform has no such section, the declaration does not apply to its modules: the phase runs the module whole, the line says `` `## TestScopes` does not apply: the platform has no module parts ``, and finding 3 does not follow.

## The line

The first line of every phase's detail section in `Plan.md`:

```
**Verification:** <internal|surface|behaviour|full> — <what this phase changes for its dependents, one clause>
```

Under it, one checkbox per check the line names; the platform agent writes the commands. The line is *what*, the checkbox is *how*. The line is written at `full` too, so a phase without one means the plan predates this rule or was written outside the pipeline — never a project's choice.

A check that runs a module whole and green gets one more line under its checkbox, written after the phase commit (the task root is no change) and committed with the next one: `ran: <repository> <module> HEAD <sha> tests <N> result "<result line>" log phase-evidence/phase-<id>/<module>.log`. `<sha>` is the phase commit; the log is the excerpt `evidence.sh keep` writes, with `--match` for each result-line form `test-frameworks` names (topic **testing**): `<core root>/scripts/evidence.sh keep <log> <task dir>/phase-evidence/phase-<id>/ --name <module> --match <regex of a result line> …`, the log taken from `$TMPDIR` without its sidecars. The raw log stays in `phase-evidence/phase-<id>/raw/<module>.log`, which git never sees. A result line is quoted exactly as the log has it; which line of the log is one, and where its count stands, the platform's `test-frameworks` says for the stack's `tests` value (topic **testing**). A log with several result lines gets one `result` per line, in the log's order; a result line that counts no tests is not quoted. `<N>` is the sum of the counts of the quoted lines. A run of named classes, and a run with any failure, get none. A log with no result line gets none either: it holds no count to quote, so the module was not shown to run. A line written before this form has `Executed <N>` where `tests <N>` stands, and no `result`: it is carried the same way, and a log that lacks the words is no finding against it. A phase already done, whose code was committed before it ran again, makes no commit and gets no `ran:` line: Validation runs its module. Validation carries the line (`## Validation's regression`).

### A failure in a phase's check

A test that fails in a phase's check is outside the phase when it does not reach the symbols the phase's diff changed: the definition, the usage search and the doubt of `### Failures outside the task`, read against the phase's diff instead of the task's. Doubt keeps it inside. An edit of the test's file by this phase makes its failure inside. A test that reaches only what an earlier phase of the task changed is outside this phase but inside the task: Validation judges it as inside, whatever the phase decided. The retry is that section's: the failed classes only, in a separate run, up to 3 times, and the first green stops; there is no second run of the module or of the parts. The command that re-runs a test task without rebuilding what it depends on is the platform's `test-frameworks` (topic **testing**); where it names none, the narrowest re-run of those classes the build tool has.

For a failure outside the phase, a green retry, or a `permanent` entry of the registry the contract names in `known_failures`, does not hold back the phase commit: its check counts as passed and is ticked, and the **Verification:** line names the test, its outcome and the entry, `KF-<N>` or `—`. A red retry leaves the phase not green. A test a TEST task adds goes by that profile's flake detection.

A failure inside the phase leaves the phase not green, unless a `permanent` entry explains it and is proved as `### Known failures inside the task` asks, by a run the stage's own agent makes: then the check counts as passed and is ticked, and the **Verification:** line names the test, `KF-<N>` and the run where it passed. A `flaky` entry does not help inside the phase: the phase is not green. A run with any failure gets no `ran:` line, whether or not the phase may commit: Validation runs that module itself and records any failure it sees there by its own rules. The phase reads the registry and never writes it.

## Who does what

- **Plan** chooses the rung and writes the line and its checkboxes.
- **The implementing stage** runs what the line names. A phase with no line resolves the switch below, derives its rung from its own diff by the questions above — or writes `full` — and adds the line before any check runs. A diff that reaches further than its line raises the line in the same phase commit and runs the higher check. Raising stays within `internal` → `surface` → `behaviour`; nobody lowers a rung.
- **Validation** runs the regression defined under `## Validation's regression`, not the whole workspace.

## Validation's regression

What Validation runs is the task's regression: everything the task's changes can reach.

1. every module the task changed: commits in its ranges, or uncommitted edits; a change to only a module's tests counts;
2. every module that depends on one of them, transitively, among the task's checkouts;
3. the application, or the build that ships them, when any module of the set is in its graph.

A module whose code and dependencies did not change is neither built nor tested: its result cannot differ from the last green run. A file several modules share (a dependency lock file, a common build or lint configuration) changes every module that reads it. A project without modules runs its whole suite, unless no build reads anything the task changed. The unit is the module: tests inside a module are not picked. Parts (`## Module parts`) narrow a phase's check, never the regression.

**A file no build reads reaches no module.** Such a file is in no target, no resources, no build phase and no build configuration, no build script reads it, and no test opens it by path: a document at the root, a `.gitignore`, a documentation registry. A change to it adds nothing to the set. A repository whose changed files are all of this kind has one `none` row, `no module reached`, and runs nothing; in a repository where other files changed too, only those give modules. A project without modules is no exception. How a platform proves that no build reads a file is its validator's to say. Doubt counts the file as read. Each such file is named in `## Scope` of `Validation.md` by the line `No build reads: <files> — <how checked>`, one line per repository.

**A re-run** recomputes the set from the task's ranges and runs only the modules no earlier green run covers. A green run of a whole module covers it when no commit after that run's sha, and no uncommitted edit, reaches the module or its dependencies. There are two sources: a phase's `ran:` line under its checkbox in `Plan.md`, written `carried <sha> (phase <N>)`, and a green `ran` row of an earlier `Validation.md`, the archived copy or the current file, whatever its status, written `carried <sha> (validation)`. Of several sources the latest wins. A `ran` row is green when its module's run had no failure other than those its `## Outside the task` records as `known` or `flaky` and its `## Known inside the task` as `known` or `accepted`; a module with a `red`, an `ask` or any other inside failure is red, and a module red in the latest Validation that ran it always runs again. A carried module keeps its source's count, HEAD and log. There is no separate list of when a full regression is needed: a changed build manifest or public API makes the module changed, its dependents join the closure, and the run widens by itself. The driver scenario repeats only when the new commits touch the UI layer or a path the scenario walks.

The owner's directive never narrows the regression. The owner may widen it: a run of the whole workspace is legitimate, but it is not Validation's and belongs before packages are released. The project's own whole-workspace script is not run by Validation without the owner asking.

### Failures outside the task

A failing test is **outside the task** when it does not reach the symbols the task's diff changed: neither its file nor anything it calls contains them. The module is not the boundary: every module of the set is reachable from the change by definition. Decide it by the same usage search the rungs ask for, and write the reason in one sentence. Doubt keeps it inside.

The registry of failures the owner has accepted is the file the contract names in `known_failures`; its form is `conventions/known-failures.md`, and a missing registry is an empty one. Read its first table only; a failure matches an entry by repository, module and test, inside the task by its message too, and an entry that lists a class covers its methods. Validation never writes it.

The first row below leaves out the tests a TEST task adds: whether one of them is unstable is decided by the TEST profile's flake detection, and it gives `FLAKY`. A failure outside the task that is not a `permanent` entry gets a retry: its failed classes only, in a separate run, up to 3 times, and the first green stops. There is no second full run. That it failed under the load of the full regression is written as an observation, not a condition.

| Failure | Status | `outcome` |
|---|---|---|
| inside the task, a TEST task's added tests aside | by `### Known failures inside the task` | by the same |
| outside, a `permanent` entry, still failing | `PASSED`, known, `KF-<N>` | `known` |
| outside, a `flaky` entry, the retry green | `PASSED`, known flaky, `KF-<N>` | `known` |
| outside, no entry, the retry green | `PASSED_WITH_FLAKES` | `flaky` |
| outside, the retry red, no entry or a `flaky` one | `FAILED` | `red` |
| TEST: a test the task added is unstable | `FLAKY` | — |

The status is the worst of the rows: `FAILED` > `FLAKY` > `PASSED_WITH_FLAKES` > `PASSED`. `PASSED_WITH_FLAKES` names its failures, it does not hide them.

Every failure outside the task is a row of `## Outside the task` in `Validation.md` (`skills/task-documents/SKILL.md`) and an item of the return field `outside_failures`: `{repository, module, test, outcome, entry}`, `entry` the entry's ID or `—`. A test of a `permanent` entry that passed in an ordinary run of this Validation is a line `KF-<N> no longer fails` under that table, and the ID goes into `known_failures_cleared`. An ordinary run is the regression's own run of the module, the way it goes with no consent of the owner. A run where `Passes where` says, or a run in a way the owner agreed to, says nothing about the entry.

### Known failures inside the task

A failure inside the task is `FAILED` unless an entry of the registry explains it and a proof or the owner's consent confirms that. The tests a TEST task adds are not judged here.

An entry explains the failure when it matches by repository, module and test, and by message: the text the entry's `Cause` quotes in backticks after `Message:`, or its translation, is a part of the failure's message, and of every one of them when the test failed with several; a run of whitespace in either compares as one space. An entry with no quoted message does not apply inside the task.

| Entry that explains the failure | Status | `outcome` |
|---|---|---|
| `permanent`, proved | does not spoil the status | `known` |
| `flaky`, the owner's consent covers the failure | does not spoil the status | `accepted` |
| `flaky`, no consent, the retry green | `FAILED` | `ask` |
| everything else: no such entry, no proof, a red retry | `FAILED` | — |

**The proof of a `permanent` entry** is one run of the failed classes only, where its `Passes where` says, on the same commit and with the same uncommitted edits. The validator finds the command by that description and the project's settings. There is no proof when the place is not named, no command for it was found, the run did not happen or skipped a failed test, any test in it is red, or the run that failed was already in that place. The reason is written in `Validation.md`, beside the failure. **The retry of a `flaky` entry** is the one of `### Failures outside the task`. An accepted failure needs none.

**The owner's consent** arrives in the contract as `validation_accepted`; without the field there is none. An item of its `failures` covers a failure only when repository, module, test and message all match, the message as an entry's does; the same test with another message is an ordinary failure. A module an item of its `rerun` names runs only that way, whole, and `## Scope` says so. Its failures are judged by the same rules, and a way that could not be run leaves `FAILED` and the line `**Could not run:** <repository> <module> — <how> — <why>` in `## Verdict` of `Validation.md`. This Validation does not run the module the ordinary way instead: by that line the orchestrator withdraws the consent, and the next Validation runs the module the ordinary way.

Every failure with an `outcome` here is a row of `## Known inside the task` in `Validation.md` and an item of the return field `known_inside`: `{repository, module, test, entry, outcome, message}`, `message` the text the entry quotes. `known` and `accepted` never turn `PASSED` into `PASSED_WITH_FLAKES`.

Two more return fields let the owner agree to a repeat, and both come only with `FAILED`:

- `rerun_with`, `{repository, module, how, why}` — another way to run one red module, when there is a reason to expect that its failures do not repeat there. `how` names the way in a few words, `why` gives the reason. It runs the whole module: a way that skips tests is never offered, nor is the way that has just failed or could not be run.
- `repeatable` — `true` only when a consent covers every cause of `FAILED`: each is an `ask` row or a failure inside the task in the module `rerun_with` names. An agreed way that could not be run, a failed build, a replay that did not pass, a `red` failure outside the task and an ordinary failure inside in any other module each make it `false`.

## Dependents with no aggregate build

Where no single build covers every dependent, build them one by one; there is no skipping. The saving comes from the `internal` phases, and `surface` is a build without tests. Never merge consecutive `surface` phases into one build at the last of them: adding a requirement to an interface breaks every implementer, the intermediate commit stops building, and bisect stops with it.

## The switch

The value arrives in the contract as `phase_verification`; `conventions/task-settings.md` holds the chain it was resolved along.

`proportional`, the default, is the rungs above. `full` runs the full regression in every phase — right where the whole suite takes a minute, or on a task whose author buys insurance against a wrong rung. `full` in a line is legal only when the switch resolves to `full`. There is no `off`: a planner choosing freely is the defect this skill exists for. `scale` does not move the switch.

## By profile

| Profile | Typical phases |
|---|---|
| FEATURE | new code nobody calls yet — `internal` or `surface`; wiring it into an existing flow — `behaviour` |
| BUG | the fix — `behaviour` when dependents see the repaired call, else `internal`; the regression test — `internal` |
| REFACTOR | a new primitive beside the old — `surface`; moving dependents onto it edits them, so their tests run as `internal`; the phase after which dependents it did not edit can see the change — `behaviour`; removing the old one — `surface` |
| TEST | a phase adding tests — `internal`; a change to a shared fixture or helper — `behaviour` |

## Review

Five findings, read against `Plan.md`, the diff and `Validation.md`:

1. a phase with no `**Verification:**` line;
2. an under-claimed rung — the questions above, asked of the phase's diff, give a higher rung than its line; in a declared module they are asked of another part of the same module too;
3. at `proportional`, a phase that repeats the full regression — a `full` line, or checkboxes that run the whole suite, a project without modules aside, where the whole suite is the perimeter's tests; or, at `proportional`, a phase that ran a declared module whole when every file of its diff in that module maps to a part, by its folder or by its readers (`## Module parts`), unless the platform has no `## Module parts` or the line names a shared process state;
4. a module outside the set that Validation ran — Minor, with its cost in time from the log;
5. a module of the set that Validation did not run — Major.

None of the first four blocks, and none goes into `blocking_findings`. Review runs after Validation has passed, so the code is already proven; these say the plan chose badly, and they exist so the next plan and the measurement can see it. Finding 5 blocks and goes into `blocking_findings`: it is the one exception, because a module no run has touched is not proven. A file the `No build reads:` line names that a build does read, reaching a module Validation did not run, is finding 5.
