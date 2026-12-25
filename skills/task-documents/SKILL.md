---
name: task-documents
description: "Use when writing or rewriting the documents a task leaves — Task.md, Research.md, Plan.md, Done.md, Review.md, Questions.md, Validation.md: which document answers what, the rules every one follows, and the template each carries. The reader never saw the research — an agent starting in a clean context is in the same position as a person opening the task a month later. Applied by task-new, by every investigating stage, by every Plan stage, and by the stages that write the report, the review, the decision log and the validation record."
---

# Task Documents

The documents a task leaves are written by one agent and read by another. The reader never saw the investigation: an executor starts in a clean context, a person opens the task a month later. Density that saves the writer a sentence costs every reader a search, and a rule written as a formula gets implemented literally, contradiction included. **Write for the reader who was not there.**

The reader and the style rules every task artifact follows are in the `artifact-reader` skill, and every document below follows them; this skill does not repeat them. What this skill adds is what each document answers and the template it carries.

## Layers

Three of the documents plan the work, and each answers its own question:

| Document | Answers | Carries | Never carries |
|---|---|---|---|
| `Task.md` | what and why | the problem on an example; decisions not reopened, one line each; expected behaviour; open questions; questions for Research; acceptance | code mechanics, the algorithm, test lists, per-work-item done criteria |
| `Research.md` | how it works today and which outcomes exist | the mechanics; every outcome, a corrupted state included; answers to the task's questions for Research | a decision the task already made, re-decided |
| `Plan.md` | how to do it | the order and why; each step or phase with what it waits for and what is true after it; risks | a retelling of the research; the history of superseded revisions |

A layer is a boundary of responsibility, not a style. Without it a document grows with every reading: the reader asks what the next document answers, and the writer answers it here.

The others record what happened: `Done.md` reports the task, `Review.md` judges it, `Questions.md` keeps the decisions taken on the way, and `Validation.md` says how it was checked. Each has its section below.

## Rules for every document

1. **Meaning first, the code in brackets.** "The client never limits the host (`P12`)" — never `P12` alone (`artifact-reader` → Style, rules 2 and 3).
2. **A rule with branches is a table of cases with the expected result**, on numbers or commands. A formula alone hides the case it does not cover.
3. **Terms come from the project's glossary**; a code identifier's meaning is given once.
4. **A correction goes into the item it corrects**, never appended as a notice. When it concerns another document it goes there; the trace of the decision goes to `Questions.md`.
5. **An open question is written as one:** the options, a recommendation, who decides and by which stage. "Decided at this step" with no options is a defect — it reads as a decision and holds none. Each option is a sub-item of the question, and the recommended one carries `(recommended)` — literally, at any `[LANG]`, or as `(recommended — <why>)` with its reason after a dash. The direct sub-items of an open question are its options only: who decides and by which stage go into the question's own line. With two or more options exactly one carries `(recommended)`; `scripts/lint-artifact-readability.sh` reports a question that breaks this. The open-questions gate offers up to three options as one-click answers, the recommended one marked. An option may open with a marker, `A.` or `1.`, which becomes its button's label. A single option is offered as an answer to accept. Open questions sit under a heading that begins `Open Questions` — `## Open Questions`, `## Open Questions for Plan` — written in English at any `[LANG]`, since the gate reads it. Each question is a list item opening with its ID, `- Q1. …`, right under that heading, with no subheadings inside the section. The question sections of `feature-requirements` — `Known unknowns`, `Designer questions`, `Backend questions` — are question sections too. The heading's case does not matter: `## Open questions` reads the same as `## Open Questions`. `scripts/lint-artifact-readability.sh` and the gate report a question with no options in `Open Questions` and `Known unknowns` as `options absent`. In `Designer questions` and `Backend questions` options are optional. A proposed answer is written as an option marked `(recommended)`, never in the question's own line. A question with no options whose text carries a proposal after its `?`, such as `Proposal:` or `Suggestion:`, the lint and the gate report as `options in the question line`.
6. **A document decides nothing its source did not.** A decision the writer reaches while writing becomes an open question, never a sentence stated as settled. The one exception is a run in `auto`, where nobody is asked. Plan decides the open questions there and records each through the script (Plan.md, below). In BUG, Diagnose does so for the questions the cause rests on.
7. **Every count agrees with every other place that states it.** State a number once and refer to it rather than restating it.

## Task.md of a root task

Written from the owner's words, before any investigation. Keep the layer: what is wrong, why it matters, what done looks like. Give an example only when the owner gave one — never invent numbers. No requirement codes, no mechanics. What the owner left open is written as an open question.

## Task.md of a step

Written by the epic's planner from the epic's `Task.md`, `Research.md` and `Questions.md`.

- `## 2. [Description]` — the problem on one example, with numbers where the source gives them. Then the epic's decisions this step does not reopen, one line each, and the step's open questions, written as rule 5 says. An epic decision that carries a label is written as the sentence first, the label in brackets. For example "the discount never exceeds the campaign cap (`u3`)", never "as decided in `u3`".
- `## 3. [Task]` — what the step delivers, in plain words, then three anchors. The headings stay English; the text follows the project language.
  - `### Expected behaviour` — a table of cases, situation → result. A command and its outcome is a case.
  - `### Questions for Research` — what the step's own investigation must find out: mechanics, rare outcomes, where things live. Questions, not answers.
  - `### Acceptance` — what must be true when the step closes.
- An anchor that does not apply carries `— <reason>`, never a bare dash.
- `## 1. [Files]` names where the work starts, by symbol, not by line number: a line number drifts between writing the step and running it. How the code works there is a question for Research.
- Every requirement and constraint of the epic that lands on this step appears in it. Shorter is not better when it drops one.
- `scripts/lint-step-anchors.sh` checks the three anchors. Mechanics go into `### Questions for Research`. A step whose requirements do not fit is too large: it is split; a requirement is never dropped.

## Research.md

`Research.md` opens with `## Short answer`: one or two sentences per question of `### Questions for Research`, in words, each naming the question it answers. A root task has no anchors; there the short answer takes the questions its `Task.md` asks. The sections below the short answer hold the evidence for it. Folded into another document at `lite`, the research section opens with the same answers.

- Answer every question under the task's `### Questions for Research`, by name.
- For a function or an operation, list every outcome — not found, over a limit, an invalid or corrupted input — not only the normal ones.
- For every quantity a rule uses, say where it comes from: a stored field, or the result of another rule.
- In a table of properties or risks, the "how it is ensured" cell is words, the identifier in brackets: "the total is computed in one place (`CartTotals`)", never `CartTotals` alone.
- Do not re-decide what the task already decided. A finding that contradicts a decision is an open question for the owner.
- A question a finding leaves to the owner or to Plan goes under `## Open Questions`, written as rule 5 says.

## Plan.md

`Plan.md` is two parts, in this order: what the owner needs to approve the plan, then what the implementer needs to carry it out.

`## For the owner` carries:

- the goal, in two sentences;
- the progress table, one line per phase (per step, in an epic), each described in plain words, because the table is read by people skimming status;
- the risks, each written as what a user would see, next to the phase that removes it;
- the decisions the owner must take, each an open question with its options and a recommendation, as rule 5 says.

`## For the implementer` is everything below its heading: the detail section of each phase with its checkboxes and its `**Verification:**` line, the files, the commands, `## Estimation` and `## Manual acceptance`. A check a machine could make, knowingly left undone, goes in `## Not automated`.

- Each `## Manual acceptance` line ends with `needs:` and what the person is needed for, by the `manual-checks` skill.
- For each phase: what it waits for, what is true after it, and what happens when it fails.
- Say why the order is what it is.
- A decision is stated in words, its label in brackets: "the cart keeps its items after sign-out (`u3`)", never "per `u3`".
- Carry no history of superseded revisions: the decision goes to `Questions.md`, the plan states the current one. When `Plan.md` already exists, revise it in place. A phase marked ✅ or 🔵 keeps its row, id, mark and ticked items. A phase marked ⏭️ keeps its row, id and mark: the owner has skipped it. So does a phase `R<n>` marked ⏸️ with its section: its findings wait for the owner's decision. What an answer changes in it becomes a new phase. This holds whatever the action, since the code of a marked phase is still committed. When there is no `Plan.md`, it is written new, every phase ⚪; an earlier plan, if any, is in `_archive/`. In an epic a step whose folder exists keeps its row in both cases, with the state its `Task.md` gives.
- A newly raised question under `Open Questions` is only one that waits for an answer; an answered or deferred one stays there with its mark. A decision already taken goes to `Questions.md`, and a change to the plan is made in the plan.
- The plan is written for the recommended option of each open question. An agent's earlier decision stands, whether the item is marked `[ASSUMED]` or only `Questions.md` holds it: the plan is written for the logged option.
- A new question takes the next free number across the task's documents and the log of `Questions.md`. A question carried over from another document keeps its number and its `[RESOLVED]`, `[DEFERRED]` or `[ASSUMED]` mark, and one still open there that a phase waits for is carried over. A mark opens the item, before the number and without bold: `- [RESOLVED] Q1. …`.
- A phase that cannot start without an answer has, in its detail section, a line of its own `**Waits for answer:** Q1, Q3`, with the numbers only, in English at any `[LANG]`. No other phase has one. In an epic a phase is a step.
- When `Questions.md` already holds the owner's answers, each goes into the plan. Its question stays, marked `[RESOLVED]`. Its number leaves every `**Waits for answer:**` line, a line left with no number is removed. So is every `**Plan again:**` line of the plan, under a question or under the estimation conditions table. When the log holds several entries for one question, the last one counts. A last entry that is a deferral is no answer: its question stays `[DEFERRED]` and keeps its number in the `**Waits for answer:**` line.

In `auto` Plan decides each open question of `Research.md`, `Reproduce.md` and the plan that has exactly one option marked `(recommended)`. It takes that option, whoever the question's line names, or another one with a reason, and is written for the options taken. Any other question is never decided, not with `--pick` either: it stays open for the owner. `(recommended)` is never added to a question in order to decide it. Only `--pick` with a reason changes an earlier decision of an agent. Once the plan is written, the script records the decisions; the mark and the log entry are never written by hand. `<docs>` is those of `Reproduce.md`, `Research.md` and `Plan.md` that exist, in this order.

1. For each option other than the recommended one, the reason on stdin and `n` its number from 1: `scripts/open-questions.sh assume --log <task dir>/Questions.md --stage Plan --pick <id>:<n> <docs>`. Every conflict it prints is settled before step 2.
2. Then for the rest: the same command without `--pick`.
3. Every printed line but `assumed` asks for something:
   - `owner <id>`: the owner's answer from `Questions.md` goes into the plan, and the question is marked `[RESOLVED]` in every document that holds it.
   - `deferred <id>`, `left <id>`: the question stays open, never guess. A phase that cannot start without it keeps its wait line.
   - `conflict <id>`: fix its cause as below. Unless the answer is the owner's or the question stays open, repeat the command that printed it. For a pick, read `<id>` and `<n>` again from the item as it now stands, so that they name the option the plan is written for, and give its reason. A question the owner has already decided never gets a new number.
     - The number stands in the log or in another document with another text. For the same question reworded, the logged decision stands. The owner's is handled as `owner <id>`; for the agent's, the item takes the log's wording. With nothing in the log, the copies take one wording. Only a different question, or a `C<number>`, which Plan keeps for the estimation gate, gets the next free number, in its wait lines too.
     - The log has a line with this number that the script cannot read: read it yourself. An owner's answer there is handled as `owner <id>`; with anything else there the question stays open.
     - The documents list different options: all take the later document's list.
4. Last, `scripts/open-questions.sh waits <task dir>/Plan.md --log <task dir>/Questions.md`. A `replan` record means an owner's answer is not in the plan yet: put it in and run it again. The stage returns every record it still prints, a `replan` included, in `waiting_questions`, `[]` when there are none.

Phases added later keep this shape: the progress table stays a top-level table in the first part. A review-fix round (`Review fixes <n>`) or a catch-up (`Catch-up: commits after Done`) adds its row there, and its detail section under `## For the implementer`. A review-fix round leaves a finding unfixed with its checkbox unticked, in the round's detail section, whose heading holds `Review fixes <n>`. Under the item come its prose, then a line of its own, never a list item: `**Left:** validation`, `**Left:** done` or `**Left:** owner`, the value lowercase and with no backticks.

- `validation`: the next Validation closes it, by a driver run, a manual run or any check of that stage. Code would not.
- `done`: Done closes it by a record in the task's own files, a lesson or a report line. Code would not.
- `owner`: a round fixes it only on the owner's decision.

Under `owner` only, an optional line `**Decisions:**` follows the mark, written only when a decision exists after which a round fixes the finding. Then comes one plain list item `- <decision>` per decision. One ends in `(recommended)` when there are two or more. "Do not fix", "a separate task" and "go on" are never decisions. The marks, the values and `(recommended)` stay in English whatever the prose language.

At `lite` the folded research section is the first section under `## For the implementer`.

## Done.md

`Done.md` is the report a reader opens instead of the task. Its sections, in this order:

1. `## Summary` — two to four sentences with no identifiers: what changed and for whom; then one sentence on whether the user sees anything new. When the owner closed the task with Review findings still open (`close_unresolved`), one more sentence says so: the verdict was `<verdict>`, and the owner chose to close.
2. `## Why` — the problem the task solved, as a chain whose last step is what the user saw.
3. `## What is left and risks` — what the task did not do and what could still go wrong, written as what a user would see; when nothing is left, one sentence says so. In FEATURE, BUG, REFACTOR, TEST and EPIC the questions left without an answer stand here too. They are the `open` list that `scripts/open-questions.sh assumed <task dir>` prints, an epic's step folders included. Each gets one line: the id with a period, the question and what the missing answer means for the user. The line of a step's question opens with `<step id> (<id>).` instead. Only when the owner closed the task with Review findings still open (the contract's `close_unresolved` is `true`), `## Open review findings` goes before `## What is left and risks`. It holds one line per open finding: its id, what it is about, and what it means for the user, from its `**Impact:**` line in `Review.md`. The last line links the `review-close` entry of `Questions.md`. Those findings are not listed among the findings Done closed. `scripts/done-open-findings.sh <Done.md> <id>...` checks that the section names every id.
4. `## Decided without the owner` — FEATURE, BUG, REFACTOR, TEST and EPIC: the decisions an agent took in an `auto` run, from `scripts/open-questions.sh assumed <task dir>` and from nowhere else. Only when `assumed` is not empty, whatever mode Done runs in; it holds one line per decision, `- <id>. <question> → <decision>`, with a link to `Questions.md`, which holds the reasons. An epic also runs the script for each step folder, `<name>.step`, and a line about a step's question opens with the step's id: `- <step id> (<id>). <question> → <decision>`.
5. `## Objections` — a contested decision the owner insisted on, with the alternative the agents proposed; only when there is one.
6. `## Estimate retrospective` — when `Plan.md` carries `## Estimation`, in the unit of the axis: by the `run-forecast` skill at `agent-run`, by the `feature-estimation` skill at `days`, one section for both at `both`.
7. The service sections. First the phase table, whose `What` column is words with the identifier in brackets. Then what the profile's Done stage adds, such as the regression test or the coverage reached. Last the artifacts the task produced, the validation status and `## Review findings closed`. Each entry of `## Review findings closed` opens with the item's id; an item with a `**Dropped:**` line is recorded as dropped by the review, with its reason. When the task has a report (`task-report` skill), these sections link to it and repeat no number from it: the report holds the numbers, `Done.md` the link and the conclusion.
8. The closing block: the `[DONE_COMMIT]` and `[REVIEW_FIXES]` lines, `**Run:**`, `**Device:**` (`conventions/stage-dispatch.md` → Closing block). A `[REOPENED]` line is the orchestrator's: a `Done.md` rewritten by a later Done keeps it as it stands.

At `lite` the sections stay in the same order. `## Decided without the owner`, `## Objections` and `## Estimate retrospective` are left out when they would be empty. The phase table keeps one line per phase, and each section is a few sentences, never a list of commits.

A commit the text names carries its repository, as in `Walkthrough.md`: `repo@sha`, `MyApp@d770f52`, where `repo` is the name `scripts/task-ranges.sh names` prints. The `[DONE_COMMIT]` lines keep their own form.

When `Done.md` already exists, every claim in it is checked against the current artifacts and the git log before it is kept, as the workflow skill's Done stage says. This template does not change that reconciliation.

## Review.md

The status line `[REVIEW_STATUS] = …` stays line 1, and the verdict is unchanged. The sections are the reviewer's own; nine rules hold in them:

- Every finding carries `**Impact:**`: one sentence, what breaks and for whom, with no code. "**Impact:** a shopper who removes the last item still pays for it at checkout."
- The Summary and Previous findings name a finding in words, its ID in brackets: "the total no longer goes below zero (`M1`)", never "`M1` fixed".
- The `[REVIEWED_COMMIT]` lines go in the closing block.
- Every finding under `Findings` and `For Done` opens with its id: a bold line, `**M1. Title**` or `**M1 — Title**`, or a heading, `### M1. Title` or `### Title (M1)`. An id is one or two capitals or one small letter, then one or two digits. Case is part of it: `M1` and `m1` are two findings. No id is used twice in the file. `scripts/fix-choice.sh` reads the findings by these ids when the owner picks which to fix. `scripts/lint-artifact-readability.sh` reports a finding without one.
- A recommendation may leave a choice between ways. Its finding then lists them under the line `**Ways:**`, each way a plain list item, with no blank line between them. The recommended one ends in `(recommended)`, literally at any `[LANG]`, as the options of an open question do (rule 5). With one way there is no label. `scripts/fix-choice.sh` reads the ways. A round given such a finding fixes it the recommended way; an agent takes another way only from the owner's words. `scripts/lint-artifact-readability.sh` reports a label with fewer than two ways or without exactly one `(recommended)`. It also reports a finding that lists ways in prose, with no `**Ways:**`, `**Not now:**` or `**Leave as is:**` (`finding-ways: ways in prose`).
- A recommendation may name a change and ask for it later, when a condition comes. Its finding then carries one line `**Not now:**`, literally at any `[LANG]`, followed by the change and when to make it, in the task's language. One per finding, and never together with `**Ways:**`. Whether to change it now is the owner's choice at the fix choice, where the reviewer's way is to leave it. `scripts/fix-choice.sh` reads the mark, the orchestrator does not advise such a finding, and when the owner checks one, the round makes the change its `**Not now:**` line names. `scripts/lint-artifact-readability.sh` reports one without text, two in a finding and one beside `**Ways:**` as `finding-not-now`.
- A recommendation that names no change carries one line `**Leave as is:** <why>`, the label literally at any `[LANG]` and the reason in the task's language. One per finding, and never beside `**Ways:**` or `**Not now:**`. The mark stands only under Minor: a Critical or Major finding says what to change. A remark for which `**Impact:**` cannot be filled honestly is no finding: it goes under `## Scope` as one line. At the fix choice such a finding has no checkbox, and a round takes it only with a way the owner typed. `scripts/lint-artifact-readability.sh` reports a broken one as `finding-leave-as-is`. All three marks:

  ```markdown
  **m2 — `percent` divides by zero when `whole` is 0**
  **Impact:** a report on an empty sample crashes.
  **Ways:**
  - return 0.0 (recommended)
  - raise ValueError with a message

  **s1 — the changelog promises a successful export where it fails**
  **Impact:** a reader of the changelog expects the export to work where the platform blocks links.
  **Not now:** narrow the wording at the next edit of this section

  **m3 — the coverage threshold has no test of its own**
  **Impact:** a lowered threshold goes unnoticed until the next review.
  **Leave as is:** the threshold cannot be checked without the tests it guards, and they take seconds
  ```
- Where the profile applies `ops-risks`, `## Ops risks` holds one line per triggered risk, `- <label> — <the proof in words> (<ref>)`, or the single line `- none triggered — the diff touches <X>`, by that skill's `## Review`.
- A recommendation that concerns only future tasks and changes nothing in this one goes under `## For Done`. A finding that also describes a code defect of this task stays in `Findings`, and its lesson is a separate `## For Done` item. A re-review carries every open item of the previous review's `## For Done`: one whose id opens no entry of `## Review findings closed` in `Done.md`. It copies the item word for word, with the same id, and numbers its new items after the highest id in use. A moot item keeps its text and gets one line `**Dropped:**`, literally at any `[LANG]`, followed by the reason in the task's language. `scripts/fix-choice.sh carry-check` names an item lost or reworded.

## Questions.md

`Questions.md` keeps the decisions taken on the way. An entry of its log (`## Open Questions Log`) holds the question itself, not only its ID: the question, then the option chosen, then the rejected ones, then who decided and when.

```markdown
- [<stage>] <id> — **Question:** <text>
  **Decision:** <the option chosen, in words>
  **Rejected:** <the other options, each with why>
  **Decided by:** <who>, <ISO date>
```

For example:

```markdown
- [Plan] q2 — **Question:** does a promo code apply to items that are already discounted?
  **Decision:** no, the code applies to full-price items only.
  **Rejected:** applying it to every item, because two discounts on one item can break the campaign cap.
  **Decided by:** owner, 2026-11-07
- [Plan] q3 — **Question:** is an expired promo code refused or only warned about?
  **Decision:** it is refused.
  **Rejected:** the warning, because it lets an order through at the wrong price.
  **Decided by:** agent (Plan, auto), 2026-11-08
```

The second entry is an agent's: `scripts/open-questions.sh assume` writes it, and marks the question `[ASSUMED]`. An owner's later decision is a new entry with the same ID, and the last one counts.

The old form, an ID followed by `— RESOLVED: …` with no question, is not valid for a new entry; entries already written stay as they are. `scripts/lint-artifact-readability.sh` reports a log entry without its question.

## Validation.md

`Validation.md` is written by the platform's validator, and its structure is the validator's. The status line `[VALIDATION_STATUS] = …` stays line 1. Five rules hold below it:

- The Summary is plain language: what was built and run, what passed, what failed, and what that means for the user. It names no contract field — not `validation_status`, `VALIDATION_STATUS` or `manual_checks_changed`: those travel in the validator's return, not in the prose.
- A log is cited by the excerpt `<core root>/scripts/evidence.sh keep` writes, `<name>.log` in the stage's evidence folder, never by a temporary path that does not outlive the session. Validation's own evidence folder is `validation-evidence/<timestamp>/`. `keep` takes the log from `$TMPDIR` without its sidecars and scrubs the excerpt of secrets. The raw log goes to `raw/<name>.log` of that folder, which git never sees, and stays on the machine that ran it. A document quotes only the excerpt and never names the raw copy of a log. A screenshot is saved into the folder `<core root>/scripts/evidence.sh raw <evidence dir>` prints, `raw/` with the `.gitignore` that keeps git from seeing it, never into a `raw/` made by hand. It is kept with `evidence.sh keep-image <evidence dir>/raw/<image> <evidence dir>` only after it was viewed and shows no secret. A screenshot that was not kept stays in `raw/` and is named by its `raw/` path. The platform validators already keep their logs this way. The document says in words what the screenshot shows, because the picture may exist only on the machine of the run: in `raw/`, or left out of git by `[EVIDENCE_COMMIT]`.
- A `## Regression set` section holds the repositories the Validation covered, one table row per module, and `scripts/lint-validation-scope.sh` reads it. The header is exactly `| Repository | Module | Why | Run | Tests | HEAD | Log |`. `Repository` is the name `scripts/task-ranges.sh` prints, `.` for the project. `Why` is `changed`, `depends on <module>`, `ships <module>` or `no module reached`. `Run` is `ran` for a module run in this Validation. A module not run again is `carried <sha> (phase <N>)` from a phase's `ran:` line in `Plan.md`, or `carried <sha> (validation)` from an earlier Validation. Where each comes from is `skills/phase-verification/SKILL.md` → `## Validation's regression`. A bare `carried <sha>`, written before the source was named, is a Validation's. `Run` is `none` for a repository the task changed where the change reaches no module: every file it changed is one no build reads, by `skills/phase-verification/SKILL.md` → `## Validation's regression`. That repository has one row, the only row of its repository: `| <repo> | — | no module reached | none | 0 | <sha> | — |`. Its `HEAD` is the short sha the validator decided on. The validator decides it from the module graph, the lint prints a `reach` line for it, and Review confirms it from the diff. Its `HEAD` ages as a `ran` row's does, and a `PASSED` Validation records the repository's `[VALIDATED_COMMIT]` like any other. `## Scope` names each changed file no build reads by the line `No build reads: <files> — <how checked>`, one per repository, whether or not the repository has a `none` row. `Tests` is a number: the sum of the counts of the run's result lines, as `skills/phase-verification/SKILL.md` → `## The line` defines them. `HEAD` is the short sha of the repository the count was taken on. `Log` is the excerpt of the log in the task folder. In a `carried` row all three come from the run it is carried from: its count, its sha (the one in `carried <sha>`) and its log. A cell may be code-formatted in single backticks: the lint reads it as the plain value. A line `Not reached: <modules>` follows the table, or `Not reached: none`. A project without modules has one row with `Module` set to `—`. A repository the task changed has a row. Modules of one repository may be carried from different runs. The lint judges its `carried` rows together. The repository is current while one of them has no commits after its sha. When every one has and the repository has no `ran` row, the lint prints a `reach` line per row, not a finding. A row carried from a phase, `(phase <id>)`, gets its `reach` line whenever its sha has later commits, whatever `ran` rows its repository has. Whether those commits reach the module is the module graph, and Review confirms it from the diff. A `carried` sha that is not an ancestor of `HEAD` is a finding of its own row. A `ran` row is green when its module's run had no failure other than those `## Outside the task` records as `known` or `flaky` and `## Known inside the task` as `known` or `accepted`. A module with a `red`, an `ask` or any other inside failure is red, and only a green row is carried later. When the status is `PASSED` or `PASSED_WITH_FLAKES`, the closing block holds the `[VALIDATED_COMMIT]` lines from `scripts/task-ranges.sh tips <task-dir> --kind validated`. When it is `FAILED` and the validator returns `repeatable: true`, the block holds the `[FAILED_COMMIT]` lines from `tips <task-dir> --kind failed` instead; any other `FAILED` holds neither.
- A `## Outside the task` section follows `## Regression set` when Validation met a failure outside the task or a `permanent` entry that passed in an ordinary run (`skills/phase-verification/SKILL.md` → `### Failures outside the task`), and only then. The header is exactly `| Repository | Module | Test | Outcome | Entry | Why outside | Runs |`, one row per failed test. `Outcome` is `known`, `flaky` or `red`. `Entry` is the registry's `KF-<N>`, or `—`. `Why outside` is the one sentence the usage search gave. `Runs` lists each run's result in order, `fail, pass` say. A line `KF-<N> no longer fails` follows the table for each `permanent` entry whose test passed in an ordinary run. A `## Known inside the task` section follows `## Outside the task`, or `## Regression set` where that one is absent, when a registry entry explains a failure inside the task (`skills/phase-verification/SKILL.md` → `### Known failures inside the task`), and only then. The header is exactly `| Repository | Module | Test | Outcome | Entry | Message | Where it passed |`, one row per failed test. `Outcome` is `known`, `ask` or `accepted`. `Entry` is the registry's `KF-<N>`. `Message` is the text the entry quotes. `Where it passed` is the run that proved a `known` one, with its log, the retry that went green for an `ask`, and `—` for an `accepted` one. When the validator returns `rerun_with`, `## Verdict` holds the line `**Rerun with:** <repository> <module> — <how> — <why>`. When a way the owner agreed to could not be run, it holds the line `**Could not run:** <repository> <module> — <how> — <why>`, `<why>` being the reason. The orchestrator, not the validator, may add `**Went past:** owner, <date>` at its end, when the owner goes on without a repeat.
- A `## After review fixes` section, at the end of the file, holds one line per fix round. The round writes it, not the validator, and only when `<core root>/scripts/task-ranges.sh untouched <task dir>` printed `none` after the round's commit. The line is `R<n>: no code since the last green Validation — task-ranges.sh untouched printed none.` The section is added when it is missing. A later Validation rewrites the file as it always does, and the section goes with the rewrite. `scripts/lint-validation-scope.sh` does not read it.

## Worked example

One step, a promo code.

Before — the language of the research:

> **WI-7 — applying a promo code (R3, S4).** Rule: `total = cart ∩ conditions ∩ campaign window`. The discount is capped (P9). An empty intersection is an explicit state. The decision on a negative total is taken here.

After — the what-and-why layer:

> **A promo code lowers the order total, never below zero and never by more than the campaign cap.** Today a code worth 500 on an order of 300 gives −200, and the payment fails.
>
> Epic decisions: the discount never exceeds the campaign cap; a code outside the campaign dates does not apply.
>
> ### Expected behaviour
>
> | Order | Code | Campaign cap | Total |
> |---|---|---|---|
> | 1000 | 200 | 300 | 800 |
> | 1000 | 500 | 300 | 700 |
> | 300 | 500 | 1000 | 0 |
> | 1000 | 200, campaign over | 300 | 1000 |
>
> ### Questions for Research
>
> Where the total is computed today — once, or in every place that shows it.
>
> ### Acceptance
>
> Every row of the table is covered by a test; the total is never negative.

"The decision on a negative total is taken here" became a row of the table: the question it pretended to settle now has an answer a reader can check.
