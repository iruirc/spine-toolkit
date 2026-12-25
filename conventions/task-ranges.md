# Task ranges

Where every repository of a task stood at three moments, and which commits Review reads because of
it. `scripts/task-ranges.sh` is the only thing that finds the repositories, writes the records'
values and computes the ranges; agents paste what it prints and never run `git rev-parse` for a
record themselves.

## Repositories of a task

The git toplevel of the project root, and of every folder `## Paths` names under `External
packages` or `Roots`; a listed folder that is not a repository contributes the checkouts directly
inside it. A repository is named by its toplevel relative to the project root — `.` for the
project itself. A repository at or inside the task root is never one of them: the task's own
artifacts are not work to review. For the same reason a commit that touches only files inside the
task root is never counted, when the project repository tracks that folder.
Every checkout those globs reach counts, touched by the task or not, so pulling a dependency after
Done offers a catch-up.

## Batch

`task-ranges.sh batch <task-dir>` answers many questions over one setup. It is meant for a script
that asks many; an agent asks one command at a time. Each stdin line is one request, a JSON array of
strings without the task folder, such as `["count", "Packages/Core", "abc1234"]`; blank lines are
skipped. Each request gets one stdout line, in order, `{"code": …, "err": "…", "out": "…"}`: what the
single call would exit with and print to stdout and stderr. A request that fails, a line that is not
such an array, or `batch` inside `batch` is answered with code 2, and the next one is still
answered. The call itself exits 0, or 2 with no answers when it takes an extra argument, the task
folder is not a directory, stdin is closed, or the task has no config or a refused task root.

What it reads once per call is the config, the repositories and their names. A `record` in the batch
is seen by the requests after it. Every other question asks git afresh per request, as separate calls
would.

## Records

One line per repository, in this form:

```
[BASE_COMMIT] = .: 1a2b3c4d5e6f…
[BASE_COMMIT] = Packages/Core: 4d5e6f7a8b9c…
```

| Record | File | Written by | When |
|---|---|---|---|
| `[BASE_COMMIT]` | `Base.md` | the orchestrator, `record` | once, when a run first includes a stage that changes code and no phase has landed yet, by `Plan.md` or a plan in `_archive/` |
| `[REVIEWED_COMMIT]` | `Review.md`, in its closing block | the reviewer, from `tips --kind reviewed` | every Review |
| `[DONE_COMMIT]` | `Done.md`, in its closing block | Done, from `tips --kind done` | every Done |
| `[VALIDATED_COMMIT]` | `Validation.md`, in its closing block | the validator, from `tips --kind validated` | every Validation that ends PASSED or PASSED_WITH_FLAKES |
| `[FAILED_COMMIT]` | `Validation.md`, in its closing block | the validator, from `tips --kind failed` | a Validation that ends FAILED with `repeatable: true`, never otherwise |
| `[REVIEW_FIXES]` | `Done.md`, in its closing block, after the `[DONE_COMMIT]` lines | Done, from `tips --kind done` | every Done |
| `[REOPENED]` | `Done.md`, its last line | the orchestrator, `restart-task.sh reopen`; `close` takes it off | when a changed decision sends a task that has been through Done back to Plan, until its next Done |
| `[BASE_DIRTY]` | `Base.md`, after the `[BASE_COMMIT]` lines | the orchestrator, `record` | with `[BASE_COMMIT]`, for each repository that had uncommitted changes then |

`[BASE_DIRTY] = <repository>: <sha1>` is a fingerprint of what that repository held uncommitted
when the base was recorded: one sha1 over the path and content of every uncommitted path outside
the task root, untracked files included, staged or not alike. It is how `dirty` tells an
environment the project keeps uncommitted — dependencies switched to local checkouts, say — from
work of the task.

`[REVIEW_FIXES] = <n>` is one line for the task, not per repository: the highest `Review fixes <n>`
phase in `Plan.md` when Done ran, `0` with none. The orchestrator counts a later loop's fix rounds
from it (its Gating).

A line with no repository — `[REVIEWED_COMMIT] = <sha>`, as reviewers wrote it before — is the
project's.

Writers put these lines in the closing block (`conventions/stage-dispatch.md` → Closing block);
readers take them at any position, the first match per repository, because files written before
carry them on top.

## Ranges

`ranges --since base|reviewed|done|validated|failed` gives, per repository, `<sha>..HEAD` from the matching record
and the number of commits in it. `rewritten` means the recorded sha is no longer an ancestor of
`HEAD`; `unknown` means there is no record for that repository. With no `Base.md`, `base` falls back
to the nearest merge base with the repository's main branch, local or `origin`'s, so commits one
of them holds and the other does not stay out; a merge base that is `HEAD` itself — work
committed on the main branch — is `unknown` too. When a record has several lines for one
repository, the first wins.
`--fallback base`, allowed with `--since reviewed` and `--since done` only, measures each repository
that comes back `rewritten` or `unknown` the way `--since base` would, and adds `"since": "base"` and
`"fallback": "<the state before>"` to its entry; the other repositories keep their own record and get
neither field, and the top-level `since` stays the one asked for. Where the base gives no range either,
the entry is the one `--since base` gives, `range` null, with both fields. Without the flag the output
is what it always was.

`since --action <action>` prints the base Review reads from: `done` for `catch-up`,
`reviewed` for `fix-review`, `base` for `restart` and `restart-full` and whenever the task folder
holds no `Review.md`, `reviewed` otherwise. The orchestrator passes its answer on as the `review_since`
contract field (its Resolution Algorithm, step 5.6), and Review runs
`ranges --since <review_since> --fallback base` itself, as its first step — `--fallback` left out at
`base`. A count taken before a stage that changes code says nothing about what Review reads: the
range ends at `HEAD`, so a zero there is the state before the commit, never an empty range.
`scripts/round-revert.sh` reads `ranges --since reviewed` to undo a fix round's code in every repository, all or nothing, leaving the task root as it is and refusing a repository that `dirty` names or that holds uncommitted edits in a file the revert rewrites (the revert commit holds only the files of the reverse diff, so uncommitted work the base held stays uncommitted); its `green` takes an archived `Validation.md` only when, in each of those repositories, the copy's `[VALIDATED_COMMIT]` sha has the tree of the `[REVIEWED_COMMIT]` sha outside the task root.
`validated` reads `Validation.md` and has no fallback: with no `[VALIDATED_COMMIT]` line a
repository is `unknown`, never measured from a merge base, because a Validation that did not end
PASSED or PASSED_WITH_FLAKES has validated nothing.
`failed` reads the `[FAILED_COMMIT]` lines of `Validation.md` and has no fallback either. State
Detection reads it, to tell whether code changed since that failed Validation, and
`scripts/run-file.sh accept-validation` ties the owner's consent to those lines; the next Validation
never narrows from it, so `rerun` is still measured from `validated`.

`dirty` prints the name of each repository that has uncommitted changes, untracked files included,
outside the task root (a task root inside the repository is left out of the check), one per
line, and nothing when every repository is clean. A repository whose uncommitted state is still the
one its `[BASE_DIRTY]` line recorded is left out: that state was there before the task. Any change to
it after `record` — a new path, a path with other content, one gone — names the repository again; so
does uncommitted state in a repository with no `[BASE_DIRTY]` line, a `Base.md` written before the
line existed, or no `Base.md`.

`untouched` says whether anything outside the task root changed since Validation and Review. It prints
`none`, or one line per cause, by repository: `code <repo>: <n> commits since validated|reviewed`,
`code <repo>: unknown since validated|reviewed`, `code <repo>: rewritten since validated|reviewed`,
`code <repo>: uncommitted`. It reads both records the way `ranges --since validated` and
`--since reviewed` do, and the `dirty` rule for uncommitted work, so a record that is missing or
rewritten is `code`, never a clean pass. The exit is 0 either way. The fix round returns its output as
`round_code` (the orchestrator's Gating, **After Review fixes: no code.**).

`count <repo> <sha>` prints the number of commits
in `<sha>..HEAD` outside the task root, counted the way `ranges` counts; `rewritten` when `<sha>`
is not a commit of that repository or is not an ancestor of `HEAD`, and exit 2 when `<repo>` is not
a repository of the task. They are what the validation-scope lint, `scripts/lint-validation-scope.sh`, measures with.
The lint judges a `carried` row per repository: modules of one repository may be carried from
different Validations, so it reports a repository only when every `carried` row of it has commits
after its sha and the repository has no `ran` row. A `carried` sha that is not an ancestor of `HEAD`
(`rewritten`) is a finding of its own row.
A `none` row covers its repository where the change reaches no module, and the lint prints a
`reach` line for it, for Review to confirm from the diff.

`unreachable <sha>…` prints each sha that no repository of the task holds in `base..HEAD` —
reachable from `HEAD` alone where `Base.md` has no line or the base is `rewritten`. A sha a local
branch holds is not reported while `HEAD` is elsewhere, nor one of the tasks repository's own. It is
what `scripts/lint-walkthrough.sh` checks `Walkthrough.md` against.

`names` prints `<name> <path>` for each repository of the task, the tasks repository included and
last. The name is the folder of the checkout, the project root's included; where two checkouts
share a folder name, each one's name is its path from the project root. It is the name a commit
reference in `Walkthrough.md` carries, `<name>@<sha>`. `owners <sha>…` prints each sha followed by
the names of the repositories whose history of the task holds it, by the test `unreachable`
applies, and the sha alone when none does. `scripts/lint-walkthrough.sh` checks the name of every
reference against it.

`commits <a>..<b>` prints the commits of that range, `a` included, oldest first, along the first
parent — a merge's upstream side is not the task's — from whichever repository of the task, the
tasks repository included, holds both ends. It is how `scripts/lint-walkthrough.sh` reads the
ranges `Walkthrough.md` declares.

`last` prints `<repository> <sha>` for each repository of the task that holds a commit of its own
in `base..HEAD` outside the task root: the newest such commit along the first parent, or
`unknown` where the base is missing or `rewritten`. A repository with no such commit is left out.
It is what `scripts/lint-walkthrough.sh --current` checks `Walkthrough.md` against.

## Validation ranges

Validation reads the `validation_ranges` contract field, two ranges per repository, both from
`ranges`: `task`, the whole range of the task (`--since base`), and `rerun`, the range since the last
passing Validation (`--since validated`). `rerun` is null when there is nothing to narrow from — a
restart, a `redo` of the Validation stage, a repository whose record is rewritten or unknown — and
null means every module of the set runs that no carried run covers: a phase's `ran:` line in
`Plan.md`, or a green row of an earlier `Validation.md`. The orchestrator computes both in its Resolution Algorithm, step 5.6,
next to `review_since`. A Validation that ends PASSED or PASSED_WITH_FLAKES writes its
`[VALIDATED_COMMIT]` lines in its closing block, from `tips --kind validated`.

## Review and Done

Review reads exactly the ranges it is given. On a re-review it marks each Critical and Major of its
previous `Review.md` Resolved, Still open or Regressed — one still open or regressed is a finding of
this review too — and when no range holds a commit, and its own run committed no code before it, it
restates the open items instead of rescanning. A finding that editing files inside the task folder closes,
with no code commit, goes under `## For Done` in `Review.md` and never alone makes the verdict
`CHANGES_REQUESTED`. Done closes those items first and lists each under `## Review findings closed`.
