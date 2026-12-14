---
name: task-walkthrough
description: "Use after Done's own commits — and at the end of an implementing stage (Execute / Fix / Refactor / Write) only under `[WALKTHROUGH_WHEN]` = `stage` — to write or refresh `Walkthrough.md`, the human-facing account of what a task actually landed. It opens with what changed, before and after, then goes to the depth the axis resolves to: `deep`, a section per commit with the failure each one is written against; `brief`, a summary with a commit log; or `off`, not written at all. Governed by `[WALKTHROUGH]`, `[WALKTHROUGH_WHEN]` and `[WALKTHROUGH_CHECK]` in Task.md and the project config."
---

# Task Walkthrough

`Walkthrough.md` is what a person reads to learn what a task did. It is not the closing report — that is `Done.md`, which exists for the toolkit's own bookkeeping: the estimate retrospective that feeds calibration, the objections, the review loop's `## Awaiting changes` anchor. This artifact has a different reader and a longer life; it is what becomes a PR description, a changelog entry, or a handover to someone who was not there.

By default it is written once, at **Done**, over the task's whole range. With `[WALKTHROUGH_WHEN] = [stage]` it is also written at the **end of the implementing stage** — before anything has been validated or reviewed — because that is when "what did you build?" is actually asked. That also survives the bad path: a `FAILED` validation stops the run before `Done`, and then this file is the only account of the work that exists.

Commit messages do not make this artifact redundant. `conventions/commit-messages.md` deliberately strips them of exactly what a reader needs: the body carries WHY and not WHAT ("the diff shows WHAT"), and provenance — task, phase, ticket — is banned outright.

> **Related skills:**
> - `feature-landscape` — the design-time picture of the same feature; this is the after-the-fact one
> - `feature-estimation` — `Done.md ## Estimate retrospective` accounts for effort; this accounts for substance
> - `ops-risks` — the risks Review checks against the diff, with proof; this is narrative

## When to use

- After `Done` has made its own commits — the one write at `[WALKTHROUGH_WHEN] = [done]`, the default, over the task's whole range; Done itself never edits this file
- End of the implementing stage too, only at `[WALKTHROUGH_WHEN] = [stage]`: `Execute` (FEATURE), `Fix` (BUG), `Refactor` (REFACTOR), `Write` (TEST), `Edit` (QUICK); the write after `Done` then refreshes it, since documentation and tracker commits land after it
- At `Done`, when Review left findings about a file that is already current and Done committed nothing outside `<tasks_root>/` — a patch, not a refresh; see **Patching**
- After Done, when a commit changed the task's `Done.md`, `ManualChecks.md` or `Questions.md` — the owner's pass of the manual checks, a recording, a decision — and the file is older than them; the session that made the change refreshes it, see **After Done**
- At `Done` only, for EPIC — see **EPIC**
- Not for RESEARCH or REVIEW — see **Not applicable**

## Reader

The reader and style rules every task artifact follows are in the `artifact-reader` skill; this section adds what is specific to `Walkthrough.md`.

**An engineer who did not write this code and was not on this task.** Not a reviewer, who has the diff; not the author, who has the context. Someone who arrives months later with a question about this area and finds this file. After reading it, this reader opens the code, and the file has to take them there: where control enters, who calls whom, what the algorithm computes. The rest of the file says why; `#### In the code` says how the code is built to do it.

Every rule below is derived from that one sentence, and it settles the arguments the limits cannot. A term this reader does not know gets defined. An alternative this reader would ask about gets named. A sentence this reader cannot parse without opening the repository gets a second, plainer sentence after it — at `deep`; see `## Style`. Writing for the author's own future self is the failure mode: it produces a file that is accurate, short, and useless to everyone else.

`brief` addresses the same reader with the area already known — the depth choice is an assumption about the reader's starting knowledge, not a second reader.

Before writing, read the example for the project's language: `examples/deep.en.md` or `examples/deep.ru.md`, and the English one for any other language. Match its density, not its content. Both show `deep`; a `brief` file keeps the same reader and drops the sections the table marks absent.

## The switch

`[WALKTHROUGH] = [brief|deep|off]` in `Task.md` → `off` when the run's `scale` is `lite` → the project config's `[WALKTHROUGH]` → `deep`. First hit wins; a missing field is not an error, it is the default. The axis moves the default only, so an explicit `[WALKTHROUGH] = [deep]` writes this file on a `lite` run (`conventions/task-scale.md`).

| Value | Meaning |
|---|---|
| `deep` | A how-to-read note, then what changed, item by item, each with its before and after. A summary in three leads (why, what was done, the main decisions), a glossary and a commit order. Then a section per commit, opened by `**In short:**`: the failure it is written against, how that is closed, how the code does it, `**How verified:**`, which alternative was rejected. The default. |
| `brief` | What changed, one line per item; then a summary, divergences and a commit log of one bullet each. The account for that reader when the area is already familiar. |
| `off` | Not written. |

`on` is the pre-depth value and resolves to `deep` — it said *whether*, never *how deep*, and the depth this artifact needs to be worth reading is the deep one; a project that wanted the old shape says `brief`. The substitution is announced by the orchestrator, which is the only component that sees the raw value.

The value applies to the whole file. There is no per-section override: a document half-explained is worse than either consistent depth, because the reader cannot tell which half to trust.

When the file is written is a second switch, `[WALKTHROUGH_WHEN] = [stage|done]`, resolved along the ordinary chain of `conventions/task-settings.md`: `done`, the default, writes it once after `Done`; `stage` also writes it at the end of the implementing stage. Under `done` a stage boundary before `Done` reads the file with `scripts/lint-walkthrough.sh --history-only`, since no writer has run yet to bring it up to the newest commit.

Whether a reader with none of the writer's context reads the file back is a third switch, `[WALKTHROUGH_CHECK]` — see `## Check`.

## Inputs

- `Task.md` as a whole — what was asked for, and in whose words
- `Research.md`, when the task has one — the domain the change lives in, and the alternatives already weighed
- `Plan.md` — the intent: the phase table and the per-phase checkboxes
- The task's own git commits — the fact: `git log` for the range, and at `deep` a `git show --stat` **and** a read of the substantive hunks of every commit, because a section per commit cannot be written from subjects
- The file's own previous content, when it already exists

Read the task and its research first, before any `git show`. Then write down the 3 to 8 concepts the reader needs to follow this task. At `deep` the new ones among them become `## Glossary` entries: a concept the reader does not know even knowing the product. The rest are words the top layer, `## What changed` and `## Summary`, uses as they are. At `brief` they are the words the file has to name in passing. The diff tells you what the code does; only the task and the research tell you what the reader is missing.

## Coverage anchor

Second line of the file, byte-for-byte:

```
[COVERS] = <first-sha>..<last-sha>
```

`[COVERS]` stays line 2. The run's `**Run:**` line and the `**Device:**` line go to the closing block at the end of the file (`conventions/stage-dispatch.md` → Closing block), never into the header.

Short shas of the task's own commits. This is what makes a refresh decidable without reading the whole file: the range already ends at the task's last commit → change nothing and say so; it is behind → refresh. The line is parsed by `scripts/docs-route.sh`, so its shape is fixed at both depths — a range spanning several repositories is described in the header's perimeter table, never by bending this line.

After Done, `[COVERS]` stays at Done's range: a branch takes foreign commits after it, so a later commit of the task is named on its own in `## Commits` and never widens the range — see **After Done**.

## Structure

The file opens with a header block rather than a title line, and the block holds four things and
nothing else:

1. the title, and the `[COVERS]` anchor as its second line;
2. one line `**Stage:** … · **Date:** … · **Branch:** …`;
3. the perimeter, one row per repository the task committed to:

   ```markdown
   | Repository | Range | Commits | ± lines |
   |---|---|---|---|
   | `MyApp` | `a1b2c3d..f6e5d4c` | 9 | +2358/−72 |
   ```

   `Repository` is the name of the checkout's folder, the project's own included; where two checkouts of the task share a folder name, it is the path from the project root. `scripts/task-ranges.sh names` prints these names. `Range` is the first and the last of the task's own commits in that repository, both included, as in `[COVERS]`; `Commits` is how many that range holds, counted along the first parent.

4. one line naming where the statement and the verdicts live — `Task.md`, `Validation.md`,
   `Review.md`, `Done.md` — by name, never restated. The build verdict has one home and this is not
   it.

Every other reference to a commit in the file names its repository by that name, as one token:
`MyApp@d770f52`, or `MyApp@1a2b3c4..9f8e7d6` for a range. That holds in a task of one repository
as much as in one of twenty, so the reader never has to guess where a sha lives, and the form does
not change when a task grows. Two places stay bare: the `[COVERS]` line, whose shape is fixed, and
the perimeter's `Range` cell, whose row already names the repository. `scripts/lint-walkthrough.sh`
reports a reference without its repository as `style: commit reference without repository`, and
one whose repository does not hold the commit as a `repository` line. A perimeter row whose name is
no repository of the task is a `style` line: a file written before these names keeps its facts.

What the header never holds is the bookkeeping of the run: which finding a later commit closed,
which edit is not committed yet, why the file was refreshed. A finding closed by a commit is already
a row of `## Plan vs. outcome` with the trigger `Review`; the rest belongs to `Done.md`.

At `deep` the header is followed by a quote block of two or three lines that tells the reader how to
use the file: which sections give the gist and read without the glossary, what the glossary serves,
how a commit section is built.

```markdown
> **How to read.** The gist is in What changed and Summary; they read without the glossary.
> Glossary serves the commit sections. Each commit section opens with one sentence on what it did
> and says how it was verified.
```

| Section | Content | `brief` | `deep` |
|---|---|---|---|
| header | The perimeter and where the verdicts live, as above | the four parts above | the four parts above |
| `## What changed` | Every observable change, before and after on one concrete case | 1 line per change | 1 item per change |
| `## Summary` | Why the task existed, and the idea of the solution, readable without the glossary | no count: three leads, not a list of changes, not a retelling of commits | no count: three leads, not a list of changes, not a retelling of commits |
| `## Glossary` | Every concept the commit sections use that the reader would not know even knowing the product | absent | 1–4 lines per term |
| `## Commit order` | Why the commits are in this order and what depends on what | absent | table (+ graph above four commits) |
| `## Plan vs. outcome` | One row per divergence, with its trigger | 1 row per divergence | same |
| `## Commits` | The log | 1 bullet, 1–3 sentences each | 1 section each |
| `## How it works` | Diagrams, and only the prose that connects them | ≤ 2 diagrams | ≤ 2 diagrams |
| `## Out of scope` | What was deliberately left out, and where it went instead | absent | 1 bullet per item |
| `## Follow-ups` | Deferred work, each pointing at the task that carries it, or `none` | 1 bullet per item | 1 bullet per item |

Two counts remain, the two diagrams of `## How it works` and a code excerpt of ≤ 12 lines (`## Style`). They bound **scope**, not comprehension; `## Glossary`'s 1–4 lines per term is the form of an entry, not a ceiling. When a diagram or an excerpt is at its limit and one more thing still belongs in it, the three moves are ranked, and the order is what decides:

1. **Never compress.** Packing two or three claims into one sentence or one box so they fit the count is the wrong move at either depth, always. It buys back a line and charges the reader a re-read for it.
2. **Go over rather than drop.** A little past the limit costs less than a claim the reader needed and did not get. The limit is what yields first.
3. **Consistently far over means the scope is wrong.** Not once in one section — run after run. Then the section is covering more than it should, and the fix is to drop claims until what remains fits, never to shrink the sentences that remain.

A section with no number in the table — `## Summary` at both depths, `## Out of scope` and
`## Follow-ups`, whose length is the number of items the work left, the table and prose of
`## Commit order`, a commit's sub-heading — is bounded by its scope alone. An item of
`## Out of scope` or `## Follow-ups` is never dropped to shorten the list: each one points at the
task that carries it, and that pointer, not a count, holds the form. The first move holds there as
everywhere. For `## Summary`, `## Commit order` and a sub-heading the third is the only test left: a
section that grows run after run covers more than its row says, and the fix is fewer claims, never
shorter sentences.

The glossary and `## How it works` are not required: the first is left out when the reader needs no concept explained, the second when no diagram earns its place. Every other section of the depth is present, with `none` when it has nothing to say.

See `## Style`.

### `## What changed`

The first section after the header, at both depths. It answers "what did this task do" without the
reader opening anything below it. Its first line says whether a user sees anything new, at both
depths: a task with nothing visible says so before its first item. At `deep`
each observable change is a numbered `###` heading and a table of three rows:

```markdown
## What changed

A user sees one difference, at checkout.

### 1. A promo code no longer discounts the delivery fee

| | |
|---|---|
| **Before:** | A 10% code came off the whole total: an order of 1000 with a delivery fee of 300 cost 1170. |
| **After:** | The code comes off the goods alone: the same order costs 1200. |
| **Commits:** | 3, 4 |
```

- It is written in the words of the user or of the domain, with no identifier from the code and
  no word that has a `## Glossary` entry. It stands before `## Summary` and `## Glossary` because it
  has to be readable without either.
- An item that cannot be said without a new concept describes a mechanism, not a change. It is
  rewritten as its consequence: what a user sees because of the mechanism.
- `**Before:**` and `**After:**` describe one and the same concrete case — numbers, or the steps a
  user takes. The pair is the example; a change stated without one is a category, not a change.
- `**Commits:**` names the sections of `## Commits` that build the change.

What counts as a change depends on the profile:

| Profile | An item describes |
|---|---|
| FEATURE, BUG | observable behaviour |
| REFACTOR | structure, before and after, plus a `**Behaviour:** unchanged` row naming what proves it |
| TEST | a breakage that now fails a test where it used to pass unnoticed |
| EPIC | a change of the delivery as a whole, with `**Steps:**` in place of `**Commits:**` |

At `brief` every item keeps its before and after, on one numbered line, under the same first line:

```markdown
A user sees one difference, at checkout.

1. A promo code no longer discounts the delivery fee: 1170 → 1200 on the same order (commits MyApp@a1b2c3d, MyApp@e4f5a6b).
```

At `brief` the log is not numbered, so an item cites its commits by repository and short sha. They
go without backticks: this section holds no code span at either depth, and `scripts/lint-walkthrough.sh` names
one as a `style` line.

### `## Summary`

At `brief` it is at most eight lines of prose: why the task existed, and the idea of the solution.
At `deep` it is three parts, each opened by a bold lead rather than a heading:

```markdown
**Why.** Two later steps need the discount to know which lines are goods:

- the loyalty points are counted on goods alone;
- the invoice shows the delivery fee as a line of its own.

**What was done.**

| # | Part | In plain words |
|---|---|---|
| 1 | Line kinds | Every cart line says whether it is goods, delivery or a fee |
| 2 | Discount base | A promo code is applied to the goods lines only |

**Main decisions.**

1. The kind is stored on the line, not looked up from the catalogue: a deleted product would leave its line without one.
```

- `**Why.**` is the need, as a short list of what later work or the user requires.
- `**What was done.**` is a table of the parts of the solution, each said in plain words.
- `**Main decisions.**` is numbered, and every decision names the alternative it rejected. A
  decision may name code; each name is explained in place, in the same or the next sentence.

The section is self-contained: it stands above `## Glossary` and reads without it. Every new
concept is explained where it first appears, in the words of the sentence that uses it,
never by the glossary. A reader who stops after `## Summary` knows why the task existed and how
it was solved.

### `## Glossary` (`deep`)

It comes right after `## Summary`, and it serves the commit sections: the top layer above it reads without it. It holds only the concepts the reader does not know even knowing the product. Product words — the cart, a promo code, checkout — get no entry, and neither does a word the product's own screens use. A term earns an entry when the reader of a commit section would have to grep the repository to follow the next paragraph — a role in a relationship, a state that has a name in the code. That holds for every concept the commit sections lean on, even if it is not new to the code: a basic mechanism the text depends on and the product's screens never name, such as how undo records a change or a cache the change goes through, is an entry as much as a new type. The concepts listed before reading the commits (see `## Inputs`) are where the entries come from. A term earns nothing when it is general engineering vocabulary.

When the concepts are spatial — a layout, a timeline, things nested in other things — the section may open with a small ASCII sketch of them, before the first entry.

Per entry: what it is, and why it matters *here*. Ordinary-language name first, identifier second, in parentheses.

```markdown
**Reservation (`CartHold`)** — a claim on stock that a cart makes before payment. Not the order
line itself: it expires on its own after fifteen minutes, and an expired one leaves the cart intact
while the stock goes back. That expiry is where commit 3 gets its trouble.
```

The section is omitted entirely when no concept earns an entry. A glossary of words the document never uses is worse than none.

### `## Commit order` (`deep`)

Why this order and not another — dependency, not importance. It opens with a table, one row per commit:

```markdown
| Commit | Needs | Why here |
|---|---|---|
| 1. Line kinds | — | Every later commit reads the kind |
| 2. Discount base | 1 | The base is the sum of the goods lines |
```

Below the table, one `graph TD` when the task has more than four commits, showing which commit each one needs; at four or fewer, the table alone. A sentence naming which node collects most of the edges, and why that is not a coincidence, is worth more than the diagram.

### `## Plan vs. outcome`

Each row names its **trigger**: `implementation` (reality differed once the code was open), `Validation` (a check forced the change), `Review` (a finding forced it), `history` (commits the task made are no longer in its history). This is the section the artifact exists for — the plan is intent, the commits are fact, and nothing else in the task folder reconciles the two. Nothing diverged → the single line `Landed as planned.`

```markdown
| Planned | Landed | Why | Trigger |
|---|---|---|---|
| One `CartRepository` | Split into `CartReader` / `CartWriter` | The write path needed its own actor isolation | implementation |
| Optimistic delete | Delete waits for the server ack | Rollback raced the list diff | Review |
```

### `## Commits` — `brief`

Per commit: the repository and short sha, `MyApp@a1b2c3d`, the subject, then what it does, which files carry it, and what it unlocks for the next one. Not a re-reading of the diff — the reason the commit exists. A task across several repositories keeps one list, in the order the commits were made, so the reader sees a commit in one repository open the way for the next in another. The bullet ends on `**Changes:**`, the items of `## What changed` it serves. A bullet that serves none ends on `**Changes:** —` and says why the commit exists.

```markdown
- `MyApp@a1b2c3d` `feat(domain): add CartReader` — introduces the read side as a protocol over the existing
  store, so the UI can move off `CartService` before the write side is touched. `Sources/Domain/Cart*`.
  **Changes:** 1.
```

### `## Commits` — `deep`

One `###` section per commit — never one per phase: a heading names exactly one commit, with its repository. Four parts open every section: the heading, which names the commit as `MyApp@d770f52` and what the commit did *in the reader's words* rather than repeating the subject; the subject itself on its own line; the files with their line counts, where a commit of tests alone says so; and `**Changes:**` — the items of `## What changed` the commit serves, or `—` when it serves none, and then its section says why it exists: preparation, a characterisation, a guard.

```markdown
### 3. `MyApp@d770f52` — the one door untrusted data comes through

`feat(domain): sanitise untrusted cart payloads deterministically`

**Files:** `CartSanitizer` (+140), `CartStore` (+12), tests (+310).

**Changes:** 2.

**In short:** every stored cart now passes one check on its way in, so a damaged one can no longer crash the app.

#### What failure this is written against

1. A price in the stored cart is malformed.
2. The user opens the cart.
3. The app crashes, and it crashes every time: the stored value does not go away, so that cart can never be opened again.

#### How it is closed

- The cart is read through one check, and nothing else reads it (`CartSanitizer`).
- A malformed price is dropped with its line, and the rest of the cart opens.

#### In the code

The entry point is `CartStore.load`, in `cart/CartStore.src`. It now hands the stored bytes to `CartSanitizer.clean` before anything else reads them:

```
before:  CartStore.load ──► decode ──► Cart
after:   CartStore.load ──► CartSanitizer.clean ──► decode ──► Cart
                             └ drops a line whose price does not parse
```

`CartSanitizer.clean` is new, in `cart/CartSanitizer.src`. It keeps every line whose price parses and drops the rest, so one bad line never costs the whole cart.

**How verified:** a test loads a cart with a malformed price and expects it to open without that line. With the check removed on purpose, this test and two others went red.

#### Why the store is not the gate

…
```

Then the frame. Always present, in every commit that carries logic, in this order:

| Part | What it says |
|---|---|
| `**In short:**` | One sentence: what the commit did and why |
| `#### What failure this is written against` | What would break without it, down to what the user sees |
| `#### How it is closed` | The mechanism, one bullet per mechanism |
| `#### In the code` | The same mechanism in the code: the entry point, the call chains, new and changed types and methods each with its role, conditions each with its reason, the algorithm |
| `**How verified:**` | Which test proves it, what was broken on purpose to watch the test fail, and how many tests went red |

The one exception: a commit with no logic gets only `**In short:**` — a rename, a move, a constant changed. `scripts/lint-walkthrough.sh` names a `deep` commit section without `**In short:**`, and one with sub-headings but without `**How verified:**` or without `#### In the code`.

**What `#### In the code` holds.** `#### How it is closed` says the mechanism in the words of the domain. `#### In the code` says the same mechanism in the code, for the reader who opens it next. It is a list of things to take, not a template; the writer takes what the commit rests on:

- the entry point: the file, the type, the method, and where control comes from;
- call chains, written `a() → b() → c()`, including a place where a chain goes silent on purpose and why;
- new and changed types and methods, each with its role;
- the conditions a method checks — a guard, a branch — each with its reason;
- the algorithm: what it computes, on what data, with which constants and where they come from.

**The border is meaning, not length.** The sub-heading describes how the code is built, never the diff. "`discountBase` skips a line of kind `delivery`, because …" is the structure; "a guard was added at line 312" is the diff, and a hunk-by-hunk retelling stays banned. There is no line limit for the sub-heading: the mechanism of the commit sets its length. Half a page for a preparation commit and several pages for the commit that carries the algorithm are both right. The code excerpt limit of 12 lines stays; a schema is not an excerpt.

**Schemas.** A commit that changes the flow of calls, a state or an algorithm has at least one schema in its `#### In the code`. ASCII is the default, because the sub-heading is read beside the code, in an editor or a terminal, where mermaid stays source. Mermaid is allowed where it is clearly better, such as a `sequenceDiagram` of a long chain. These schemas do not count against the two diagrams of `## How it works`. The kinds that work:

| Kind | When |
|---|---|
| Before / after as one call chain | The commit moves where something happens |
| A state machine with each transition and who makes it | The commit adds or changes a state |
| The order of steps | The order is what makes it correct |
| Data flowing through a pass | A value is split, filtered or routed |
| A worked example on concrete data | The reader needs to see which input takes which path |
| An illustration of the algorithm | The commit computes something |

The other two sub-headings are a **menu, not a checklist**:

| Sub-heading | Earned when |
|---|---|
| `#### Why <X> and not <Y>` | A reader would ask why the obvious alternative was rejected. One heading per alternative, after `**How verified:**` |
| `#### What is deliberately absent` | Something a reader would expect to be here is missing on purpose. Last |

A commit that renames a symbol gets its `**In short:**` and nothing more; a commit that introduces a subsystem earns the frame and both of the menu. The depth of a section is a property of the commit, not of the document.

Two parts carry the weight, and both are usually missing when this artifact disappoints:

- **The failure** is written as a numbered chain the reader can follow to its consequence, not as a category, and the last step is what the user sees. In the example above, the part that matters is the last step: the cart crashes *every time*, so it is unopenable forever. "Guards against invalid input" says none of that. When a commit closes several failures, a table with the columns `What could break` and `What it would look like` replaces the chain.
- **The rejected alternative** is what the reader actually came for. `Why the store is not the gate` beats any amount of description of the gate.

For the hardest commit of the task, a table of cases — the case, what it should do, what it did before — is worth adding under `#### How it is closed`.

### Bookkeeping commits

A commit that carries no engineering decision gets no section and no bullet of its own: ticking the
plan, closing a phase in the task repository, a documentation commit that mirrors a code commit
already described. The test is whether the reader would ask "why" about it; if not, it is
bookkeeping. At both depths these close `## Commits`, one line per commit or per series:

```markdown
### Bookkeeping

- `MyApp@1a2b3c4..9f8e7d6` — nine phase-closing commits in the task repository: plan checkboxes, `Docs.md` rows.
```

### `## How it works`

A diagram only where prose is genuinely worse than a picture. One file changed does not earn one.

| Shape | Diagram |
|---|---|
| Components / layers and their dependencies | `graph TD` |
| A flow crossing several objects | `sequenceDiagram` |
| A state machine, a lifecycle | `stateDiagram-v2` |
| Schema or migration shape | `erDiagram` |

When the change has one user action that crosses several components, a `sequenceDiagram` of that one action is encouraged: it is usually the picture the reader was missing. Tables and ASCII sketches do not count against the two diagrams, here or anywhere in the file, and neither do the schemas of `#### In the code`.

### `## Out of scope` (`deep`)

What the task could plausibly have contained and deliberately did not, with where it went instead. Distinct from `## Follow-ups`, which is work this task created; this is work this task *declined*. A reader who cannot tell which of the two a missing piece falls into will open the wrong task to look for it.

## Style

The reader and style rules every task artifact follows are in the `artifact-reader` skill; this section adds what is specific to `Walkthrough.md`.

The table says how much. This says how, and it is the half that decides whether the file gets read twice.

- One fact per sentence, and every decision naming the alternative it rejected, are rules of `artifact-reader`.
- **Two layers.** `## What changed` and `## Summary` are the top layer, held to their subsections above: no glossary word in the first, every new concept explained in place in the second. The commit sections and the rest follow the general rules of `artifact-reader` — the domain word otherwise the code name, a verb and an actor, code is not animate, the link between facts is named — and the calques of its language file, `skills/artifact-reader/languages/prose.<lang>.md` for the project's language, nothing more.
- **Define before use.** An identifier appearing for the first time in the middle of an explanation stops the reader dead. At `deep`, define it where it appears, or, in a commit section, link it to `## Glossary`; at `brief`, where that section is absent, name what the identifier is and move on.
- **An identifier is a reference, never the subject.** A test case, a review finding, a decision, a question, a phase or a neighbouring step is never what a sentence is about. Say the thing in words, then cite the identifier in parentheses: "a separate test proves the cart keeps its reservation through a second payment (`CH4`)", not "`CH4` proves the reservation is kept". A neighbouring step is named by what it did — "the delivery price formula (step `04`)". `## Glossary` gets no entry for an identifier: what needs defining is the thing it points at.
- **After any sentence that needs the repository open to parse, write a plainer one.** "Put simply: …". This is not padding; it is the difference between a document that transfers understanding and one that proves the author had it. At `brief` this one does not apply — a commit bullet of one to three sentences has no room for a second pass at the same sentence.
- **A failure is a causal chain, then its consequence.** See `## Commits` — `deep`.
- **Inside `#### In the code` the code is the subject.** The sub-heading ends at the next heading of its level or above; `**How verified:**` after it is not part of it. Two rules above do not apply there: "an identifier is a reference, never the subject", and "after any sentence that needs the repository open, write a plainer one". Define-before-use holds as "every name gets its role where it first appears". One fact per sentence and the sentence length hold. Everywhere else, `## What changed` and `#### How it is closed` included, nothing changes.
- **The lint measures part of this.** `scripts/lint-walkthrough.sh` reports as class `style` a sentence over 30 words, a code span in `## What changed`, a sentence that opens on an identifier or holds more than two — except inside `#### In the code` — and a `deep` commit section without its labels, `missing #### In the code` among them. Tables, code blocks, quotes and headings are not measured. Known limit: a full stop after an abbreviation such as `e.g.` or `etc.` never ends a sentence, so a sentence that ends on one is counted together with the next; when the count looks one sentence too long, that is why. Passing the lint is the floor, not the goal: `## Check` reads for what it cannot count.
- **Code excerpts are allowed and are not diff-restating.** A signature, a doc comment, or the one line that carries the invariant — ≤ 12 lines, and only when the shape *is* the point. A hunk-by-hunk retelling is a different thing and is banned below.

## Refreshing

The file is living, not append-once. On a stage that runs it when the file already exists:

1. Read `[COVERS]`. Its end already at the task's last commit, and `scripts/lint-walkthrough.sh` exits 0 → change nothing, report that. `[COVERS]` can match `HEAD` over a body that names commits long gone.
2. Otherwise refresh, and treat the sections differently:
   - A line of class `unreachable` — a commit the task's history no longer holds, because a reset or a squash dropped it — first: its section or bullet in `## Commits` is removed, and a `### Bookkeeping` line or a perimeter row whose range starts or ends on it is rewritten to the commits that exist or removed. Append-only protects rework; it does not keep an account of what `git log` no longer shows. `## Plan vs. outcome` gains one row per repository with the trigger `history`: how many commits are gone, never why — the writer was not told.
   - A line of any other class, next: `section` — the section is written back from git and `Plan.md`; `missing` and `heading` — a section, or a `brief` bullet, or a `### Bookkeeping` line for a commit that carries no engineering decision, for each commit named, split out of a section that held several; `count` — the header's number follows the history; `range` — the range is rewritten to the commits that exist, in the repository that holds them; `style` — the place named is rewritten by `## Style`: a long sentence is split, an identifier leaves `## What changed` or the subject position, a `deep` commit section gains the `**In short:**` or `**How verified:**` it lacks, a `deep` commit section with sub-headings gains `#### In the code`, written from that commit's `git show`, a retired `#### What appeared`, the sub-heading `#### In the code` replaced, is folded into `#### In the code` — what it says that `#### In the code` does not yet say moves there and the old sub-heading goes, and a section that has no `#### In the code` yet gets it written from `git show` with that content in the same pass — a commit reference without its repository gains the `<name>@` its repository's name gives, a `glossary term in ## What changed` line has its item rewritten in the words of what a user sees — and when the word turns out to be a product word, its glossary entry goes — a `## Glossary above ## Summary` line moves `## Summary` above the glossary and rewrites it self-contained, and a `calque` line has the phrase replaced as the `## Calques` table of the language file whose table holds the phrase, `skills/artifact-reader/languages/prose.<lang>.md`, says; `repository` — the name is corrected from `scripts/task-ranges.sh names`, or the reference moves to the repository that holds the commit. Append-only is not broken: a missing commit is appended, and a `style` repair edits a commit section in place without dropping what it says.
   - `## Commits` — **append only**, at both depths, except when the resolved depth changed — see below. It is a log; a rework commit arrives with its own reason (`addresses Review finding 2`) and does not overwrite its predecessors. New bookkeeping commits join `### Bookkeeping`.
   - `## Plan vs. outcome` — **accumulates**, each new row carrying its trigger. A round of fixes after Review is precisely the divergence worth keeping.
   - `## What changed`, `## Glossary`, `## Summary`, `## Commit order`, `## How it works`, `## Out of scope`, `## Follow-ups` — **rewritten** to the current state. The reader needs what is true now, not archaeology.
3. Update `[COVERS]`, then run `scripts/lint-walkthrough.sh` again. It exits 2 when it cannot read the task's records: stop and say so. A line the rule above does not resolve is returned, not forced. Each run of the lint here takes `--words-per-sentence` from the contract's `words_per_sentence`, so the `style` class measures the run's own number.

A task past Done whose records changed is refreshed by `## After Done`, not by this section: no stage runs then, and its range must not move.

A refresh that finds the file at the other depth rewrites it to the resolved one rather than mixing the two. Raising `brief` to `deep` means going back to `git show` for the commits already logged — the existing bullets are not enough to expand from, and expanding them from memory invents content.

## Patching

At `Done`, Review's findings about `Walkthrough.md` reach the writer as one patch rather than a refresh when three things hold: the file is already current — `[COVERS]` ends at the task's last commit and nothing but `style` lines stood against it — Done committed nothing outside `<tasks_root>/`, and at least one finding is about this file. Otherwise the findings ride on a refresh, as above.

- **What to touch.** Only the places the findings name. A finding that needs a fact the file lacks takes it from the task's own commits, with `git log` and `git show`.
- **What not to touch.** `[COVERS]`, `## Commits`, and every section no finding names. No new commit arrived, so there is nothing to append and no range to move.
- **Then.** Run `scripts/lint-walkthrough.sh` once, with `--words-per-sentence` from the contract's `words_per_sentence`, and return what it printed. Return the findings the patch closed, worded as given; a finding left out stays open, and the run asks about it as it does for one Done left open.

No fresh reader follows a patch, at any `[WALKTHROUGH_CHECK]`. A patch is not a new version of the file: it changes the places a reviewer already named. A reader of the whole file would reopen sections already checked, at the cost of a full round, to judge a few lines.

## After Done

Under a per-step manual-checks pass the work on a task goes on after Done: the owner walks `ManualChecks.md`, records on a device, decides what happens next — a new step, part of the work moved to another task. It lands in `Done.md`, `ManualChecks.md` and `Questions.md`, in an ordinary session where no stage runs. The file still says what was true at Done, and the reader who opens it last never learns the result.

**Who.** The session that changed the records — the one the `walkthrough-stale` hook spoke to after its commit, or one the owner asked to refresh the walkthrough. It writes the file itself; nothing is dispatched and no contract exists. `scripts/lint-walkthrough.sh --stale <task dir>` says whether there is anything to do: exit 1 names each records commit the file is older than.

**Inputs.** The records commits `--stale` named, read with `git show`; `Done.md` as it stands now; and the commits after Done the session knows to be the task's — the ones it made, or ones the owner named. Git cannot tell them: commits after `[DONE_COMMIT]` on the branch are mostly someone else's work. Settings come from `scripts/resolve-settings.sh json <task dir>`: `walkthrough` for the depth, and `words_per_sentence` for the lint. At `walkthrough` = `off` there is nothing to refresh.

- **Rewritten, where the facts changed.** `## What changed`, `## Summary`, `## Follow-ups`. The result of the manual acceptance, a measurement taken after Done, the owner's decision and where the work went belong there. A follow-up that is done or moved leaves `## Follow-ups`.
- **Accumulated.** `## Plan vs. outcome` gains one row with the trigger `after Done`.
- **Appended.** Each commit of the task after Done joins `## Commits` on its own: a `### Bookkeeping` line, or at `deep` a section of its own when it carries an engineering decision. Each is named by itself, never as a range. Its section follows the same frame, `#### In the code` included. The sub-headings of earlier commits are not rewritten when a later commit renames something: they describe the code within `[COVERS]`.
- **Untouched.** `[COVERS]`, the header's perimeter table, and every other section. A range from Done's last commit to a later one would take in every foreign commit between them, and the lint's `missing` class would ask for each.

**Then.** Write `[RECORDS_CHECKED] = <sha>` into the closing block, replacing an earlier one, `<sha>` being the newest commit `--stale` named. Write it even when nothing else changed: the commit of the file is what makes `--stale` and the toolkit's own check stop naming the task. Run `scripts/lint-walkthrough.sh --words-per-sentence <n> <task dir>` once and repair what it names by `## Refreshing`. Commit `Walkthrough.md` with the task's documents, then `--stale` must exit 0.

No fresh reader follows this refresh, at any `[WALKTHROUGH_CHECK]`. As with a patch, it changes a few named places of a file a reader already went through whole at Done.

## Check

`[WALKTHROUGH_CHECK]` decides whether the file is read back by someone who was not there; it reaches
a run as the contract's `walkthrough_check`, `on`, `once`, `gist` or `off`. `auto`, its default, is `once` at
`deep` and `off` at `brief`, and nothing is checked where `[WALKTHROUGH]` wrote nothing.

When it is `on`, `once` or `gist`, every write that changed the file is followed by a read. A refresh that changed
nothing is not checked. Nor is a patch for Review's findings — see **Patching**. The writer never checks its own file: the dispatcher does — the profile
script under Method A, the workflow skill's main context under Method B.

**The reader** is a fresh dispatch of the writer's own role; the fresh dispatch is where its lack of
context comes from. Of the task and the repository it reads `Walkthrough.md` and nothing else — no
other file of the task, no source file, no git — and returns two lists:

- `retelling` — one sentence in its own words for each item of `## What changed`;
- `unclear` — every place it had to guess, each as a quote of at most one line and what was
  missing. A place is unclear when it holds one of these:
  - a sentence it had to read twice;
  - a term used without a definition, or an identifier nobody explained;
  - an identifier as the subject of a sentence, where the thing it names should be, outside `#### In the code`;
  - a commit without its reason or its verification — no `**In short:**`, no `**How verified:**`,
    or, at `**Changes:** —`, nothing on why it exists;
  - a `## What changed` item no commit builds, or a commit whose section does not say which item it
    serves;
  - a `#### In the code` that does not name the file and the entry point, or from which it cannot
    say who calls whom;
  - a commit whose `#### How it is closed` shows it changes the flow of calls, a state or an
    algorithm, with no schema in its `#### In the code`.

The role is the writer's because the reader this file is for is an engineer of the same stack who
was not on the task. The `reviewer` is not the reader: its job is the diff, and the author's story is
kept away from it (see **Feeding it to the Review stage** below).

**Revision.** An empty `unclear` ends the check. Otherwise the writer gets both lists and fixes every
place named; where the retelling misreads a change, the text that led it there is fixed as well.
`[COVERS]` stays. `## Commits` is edited in place — this is the same version of the file, not a
refresh, so the append-only rule does not apply.

**At `once`, one read and one revision.** The revised file is not read again, however many places the
first read named. The run notes one line: how many places were named and whether the file was revised.

**At `on`, at most two rounds.** When the first read listed three places or fewer, what is left after the
revision is not checked again. When the first read listed more than three places, the revised file
is read once more by a fresh reader, and the writer revises once more from that second read —
never a third. The count that decides is the first read's, so a second read that lists more still
ends the check after its revision. When the first revision changed nothing or returned nothing, there
is no second read: a fresh reader would only meet the text the first one already judged. The run notes one line per round: how many places were named and
whether the file was revised.

**At `gist`, the top only.** One read and one revision, at `deep` and at `brief` alike, of the
top of the file only. The reader is the same fresh dispatch of the writer's role, but of the task and
the repository it reads `Walkthrough.md` only down to the first `##` heading after `## Summary`: the
header, `> **How to read.**`, `## What changed` and `## Summary`. It reads no glossary, no commit
section, no other file and no git; the brief sets that border, and the dispatcher does not pass the
text. It returns its own two lists:

- `retelling` — the gist of the task in two sentences, in its own words;
- `unclear` — every place it had to guess: a quote of at most one line, what was missing, and a kind:
  - `reread` — a sentence it had to read twice;
  - `unknown word` — a word or a name nobody explained;
  - `mechanism` — a `## What changed` item that describes how the code works, not what a user sees;
  - `missing link` — a link between neighbouring facts it had to guess.

The writer then fixes only `## What changed` and `## Summary`, and `## Glossary` where a word moves
between an explanation in place and an entry. Where the retelling misses the gist, the text that led
the reader there is fixed. `[COVERS]`, `## Commits` and every other section stay. There is never a
second round. The run notes one line: how many places were named and whether the file was revised.

At `once`, at `on` and at `gist` alike, a failure of any read or revision dispatch of the check is noted and
stops nothing, as a failure of the write does.

## Not applicable

- **REVIEW** — the profile is `['Review']`; there is no implementing stage and no Done stage to write from, and the task produces no commits of its own.
- **RESEARCH** — its commits are commits of its own artifacts, and the account of what was done is `Research.md` itself. A walkthrough would be a copy.
- **EPIC on the `pure_research` branch** — same reason: no steps ran, no implementation followed.

In these three, `[WALKTHROUGH]` set by hand is reported once and not executed, never silently dropped.

## EPIC

An epic makes no commits of its own; its steps do, each writing its own `Walkthrough.md` when its own `[WALKTHROUGH_WHEN]` says. `[WALKTHROUGH_WHEN]` has no effect on the epic's own file. It is written after the `Done` agent rather than at the end of Execute: the epic has no Validation or Review to precede, a walk that stopped on a failed, cancelled or pending step has no delivery to describe yet, and whatever Done commits — a regenerated progress table — is in range by then. The epic-level file sits a layer above: how the steps compose into one delivery, in what order and why, what changed in the intent along the way — linking to the steps' walkthroughs rather than restating them.

The depth switch reads the same, with the step standing in for the commit: at `deep`, `## Commit order` becomes the order of the steps and their dependencies, and `## Commits` becomes a section per step — what that step made possible for the next one, and which of the epic's intentions moved while it ran. Both headings keep their names: what the section holds changes, not what it is called. The glossary belongs here more than anywhere: an epic is where a reader meets the domain vocabulary first. `## What changed` lists the changes of the delivery as a whole, each naming the steps that built it under `**Steps:**`.

## Localization

Prose in the project's language, structure in English — headings, the `[COVERS]` anchor, the trigger values. The English half covers `## What changed`, `## Glossary`, `## Commit order`, `## Out of scope`, `### Bookkeeping`, the five `####` sub-headings of a `deep` commit section, the table header rows `| # | Part | In plain words |`, `| Commit | Needs | Why here |` and `| What could break | What it would look like |`, the quote lead `> **How to read.**`, the `## Summary` leads `**Why.**`, `**What was done.**` and `**Main decisions.**`, and the labels `**Before:**`, `**After:**`, `**Behaviour:**`, `**Commits:**`, `**Steps:**`, `**Changes:**`, `**Files:**`, `**In short:**` and `**How verified:**`: later tasks cite them by their exact spelling, and a translated heading breaks that citation.
`conventions/i18n.md`, Artifact authoring rule.

## Anti-patterns to avoid

The reader and style rules every task artifact follows are in the `artifact-reader` skill; this section adds what is specific to `Walkthrough.md`.

- **Telegraphic compression.** Packing three claims into one sentence to stay inside a limit. A limit bounds how much a section may cover, never how hard it may be to read; go a line over rather than a comprehension short, and when a section runs far over line after line, follow the ranked rule under the `## Structure` table — the answer there is fewer claims, never shorter sentences. This is the failure that makes an accurate file useless.
- **Restating the diff.** A hunk-by-hunk retelling. The diff is readable and does not rot; prose about it does. Quoting a signature or a doc comment is not this — see `## Style`. The test: does the excerpt carry the *why*, or is it there because it was in the change?
- **Deep by reflex.** A five-part section for a commit that renamed a constant. Such a commit gets `**In short:**` alone, and the two menu sub-headings are earned one by one; an empty one filled to look complete is noise the reader has to wade through.
- **A glossary of unused terms.** Entries earn their place by appearing later in the document.
- **A Summary that leans on the glossary.** A new concept named in `## Summary` and explained only in `## Glossary` sends the reader below the gist to read the gist. Explain it where it first appears; the glossary is for the commit sections.
- **Feeding it to the Review stage.** The `reviewer` agent exists to read the diff independently; the author's narrative anchors it. Review's input is the diff and the task's evidence, such as `Validation.md`; this file is not. The reader of this file is a person.
- **Copying the validation verdict in.** It lives in `Validation.md` and `Done.md`. Link, do not duplicate.
- **A diagram per commit in `## How it works`.** Two diagrams is the ceiling there, plus the one in `## Commit order`, and most tasks want fewer. Tables and ASCII sketches are not diagrams in this count. A schema in a commit's `#### In the code` is expected, not a diagram over the budget.
- **Rewriting `## Commits` on refresh.** That erases the rework, which is the part worth having. The exceptions are a refresh at a depth the file was not written at, and when a commit is gone from history — see `## Refreshing`.
- **Bookkeeping in the header.** Which finding which commit closed, what is not committed yet, why the file was refreshed. The header is the perimeter; the run's history belongs to `Done.md`, and a finding a commit closed is already a row of `## Plan vs. outcome`.
- **An identifier as the subject.** "`CH4` proves …", "closes Minor 3". The reader was not there when the label was handed out. Say what it is, then cite it.
- **A table mapping commits to repositories.** Every reference already says where its commit lives, `MyApp@d770f52`; a second map of the same facts, far from the sections, is what the form exists to replace.
- **A change list that is a commit list.** A `## What changed` in commit order, or one restating the subjects, answers "what was committed" — the question the log below it already answers.

## What this skill does NOT do

- Does NOT judge the work — that is the `reviewer` agent, and the verdict is `Review.md`.
- Does NOT account for effort — that is `Done.md ## Estimate retrospective` via `feature-estimation`.
- Does NOT replace `Done.md`. The two are written by the same agent at Done and answer different questions.
- Does NOT participate in State Detection. Its presence or absence never moves a `start_stage`.
- Does NOT read itself back. `## Check` is another dispatch's work, never the writer's.
