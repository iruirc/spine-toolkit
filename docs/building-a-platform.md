# Building a Platform Plugin

spine-toolkit runs the process — stages, artifacts, the rules for moving between them. It knows no
language and no framework. A **platform plugin** supplies the other half: who does the work, and
what they know.

This is the how-to: from an empty directory to a platform a real project can be configured against.
The normative reference for every table and every cell is
[`../conventions/platform-contract.md`](../conventions/platform-contract.md) — read this document for
the shape, that one for the letter. A complete working example that core's own test suite binds
against lives in [`../tests/fixtures/fixture-platform/`](../tests/fixtures/fixture-platform/), and
the first real platform is [`spine-platform-swift`](https://github.com/iruirc/spine-platform-swift).

---

## 1. The split

Two plugins. They share no code, no imports, and no filesystem paths. Everything core learns about
an ecosystem arrives by **invoking one skill**:

```
<your-plugin>/skills/manifest/SKILL.md   →   invoked as   <your-plugin>:manifest
```

That skill is data: five required H2 tables, two optional blocks, and no procedure. Core never opens
the host's plugin cache, never reads your `plugin.json`, and never infers anything from the
repository it is working in.

| Core owns | Your platform owns |
|---|---|
| Seven profiles and their stages | Which agent runs a stage |
| The artifacts (`Research.md`, `Plan.md`, `Validation.md`, `Review.md`, …) | How this ecosystem builds, tests and runs |
| The nine **role** names | The **agents** behind them |
| The `ecosystem` axis name | Every other stack axis and every value |
| Eleven topic names its methodology skills ask for | The skills that answer them |
| The project config file `SPINE.md` and its core blocks | The `## Stack` and `## Modules` blocks |

Core's stage briefs are written to stay tool-agnostic on purpose — "a build and a test run of the regression set are
mandatory", never the name of a build tool. `tests/foundation/lib/dispatch-vocabulary.test.bats`
fails the build if an ecosystem's vocabulary leaks into a workflow skill, a profile script, the
orchestrator, or an agent brief. That guard is what makes a second platform possible at all.

## 2. What a run looks like from your side

```mermaid
sequenceDiagram
    participant U as User
    participant O as spine-toolkit:orchestrator
    participant C as SPINE.md
    participant M as your-platform:manifest
    participant A as your agent

    U->>O: "run 042"
    O->>C: read ## Platform
    C-->>O: your-platform
    O->>M: invoke
    M-->>O: Roles, Axes, Heuristics, Topics, Entrypoints
    O->>O: resolve stack (Heuristics, then config, then ask the user)
    O->>O: resolve role→agent (## Agents override wins, else Roles)
    O->>A: dispatch stage, brief + resolved contract
    A-->>O: stage artifact
    O->>U: stage report
```

Nothing between "invoke" and "dispatch" is yours to implement. You declare; core resolves.

## 3. Build it

### Step 0 — prerequisites

`git`, `bash`, `python3` (core's `lint-manifest.sh` parses `plugin.json` with it), and
`bats-core` ≥ 1.10 if you want a test suite. Nothing else.

### Step 1 — copy the fixture

```bash
core=/path/to/your/checkout/of/core      # the repo holding workflows/ and skills/orchestrator/
cp -r "$core/tests/fixtures/fixture-platform" spine-platform-kotlin
cd spine-platform-kotlin
```

You now have `.claude-plugin/plugin.json`, `<plugin>/skills/manifest/SKILL.md`, and two stub agents. That is
a legal platform already — it just declares nothing real. It also copies a `## Driver` block naming a
driver plugin that exists only inside core's test suite; Step 9 says what to do with it.

### Step 2 — `plugin.json`

```json
{
  "name": "spine-platform-kotlin",
  "description": "Kotlin/JVM knowledge for spine-toolkit: …",
  "version": "0.1.0",
  "author": { "name": "…" },
  "repository": "https://github.com/…/spine-platform-kotlin",
  "dependencies": [
    { "name": "spine-toolkit", "version": ">=2.0.0 <3" }
  ]
}
```

`name` and `dependencies` are the two that matter — the range floors on the oldest core your
skills need and ceilings at the next major. The orchestrator also holds the range against the core
a session runs: a session started before core was updated, and older than your floor, stops before
its first stage with `error_core_older_than_platform`. Without the dependency a user can install
your plugin alone, and every task then dies at the orchestrator's first step with no core to run it.

The name is also load-bearing inside the manifest: `lint-manifest.sh` rejects a `## Roles` row that
names an agent outside `<this plugin's name>:`, because that string travels into subagent dispatch
verbatim and a rename would leave it resolving to nothing.

### Step 3 — write the agents

One Markdown file per agent at `<plugin>/agents/<name>.md`, frontmatter `name` + `description` (plus
`color` or `tools` where your host supports them; leave `model` and `effort` out — the project's
`[MODELS]` and `[EFFORT]` choose them, `conventions/platform-contract.md` → `## Roles`):

```markdown
---
name: kotlin-architect
description: |
  Designs and reviews Kotlin application architecture…
  Use when (en): "design architecture", "review project architecture"
  Use when (<lang>): the same triggers, one line per language you support
---

You are a Kotlin architect…

**First**: read the project config — `SPINE.md` in the project root, or the pre-multi-runtime name where the project has not migrated.

## Invocation Context

You are dispatched by the spine-toolkit orchestrator during the Research / Plan / Analyze stage…
Write your output into the stage file the orchestrator names.
```

The frontmatter `description` is the one place in an agent file where a language other than English
belongs — triggers are bilingual regardless of the project's `[LANG]`, because a user types them
in whichever language they think in. The body stays English.

Three things every role agent needs:

1. **Read the project config first.** `SPINE.md` carries the resolved stack, the
   architecture, the conventions. An agent that skips it invents its own.
2. **Know it is being dispatched into a stage** and that its output becomes a named artifact
   (`Research.md`, `Plan.md`, `Validation.md`, `Review.md`, `Done.md`, `Walkthrough.md`). What a
   `Task.md`, `Research.md` or `Plan.md` carries, and what it leaves to the others, arrives in
   core's brief through `spine-toolkit:task-documents`; do not give your agent a document shape of
   its own.
3. **Bring the tooling.** Core's brief says "run the regression set"; only your agent knows this
   ecosystem's test runner, and only your validator can drive a running instance of the app. The
   same split holds per phase: core names a `**Verification:**` rung — `surface` means a build of
   every dependent — and your agent turns it into the narrowest command that covers it
   (`skills/phase-verification/SKILL.md`). Where your test runner can run a part of a module, say
   how under `## Module parts` of your `test-frameworks`: how a part, a source folder, becomes a
   filter, how an `always` name runs, what a filter that matches nothing does,
   how to find every reader of a file outside the parts, and the command that
   re-runs a test task without rebuilding what it depends on. Without that
   section a module the project declares in `## TestScopes` still runs whole.
4. **An agent that writes test code takes the framework from core and the syntax from you.** Which
   framework a given file is written in is `skills/test-authoring/SKILL.md`: the file being
   extended, then the surface, then the value the project gives your `tests` axis. What that
   framework looks like is yours, behind topic **testing** (Step 7). This binds your tester, the
   regression test your developer adds, the test your diagnostics agent sketches and the first test
   your init skill writes — and your validator, which reads failures of every value the axis allows.
   The same skill says what a good test is comes from core too — form, name, size, isolation, and the
   vocabulary of test doubles — so your tester says only what core cannot:
   what counts as a boundary here, what resets state, which library makes the double. Your reviewer
   judges tests by that skill's `## Review` section rather than by a list of its own.

Two artifacts have a machine-read first line — a contract shared between your agent, every
`workflow-*`, and the orchestrator. Get them wrong and the run stalls:

```
Validation.md   first line:  [VALIDATION_STATUS] = PASSED | FAILED | FLAKY
Review.md       first line:  [REVIEW_STATUS] = APPROVED | CHANGES_REQUESTED | DISCUSSION
```

The status line stays line 1 of `Review.md`. Every other marker line your reviewer writes goes in
the closing block, the last lines of the file after the findings and a blank line: the
`[REVIEWED_COMMIT]` lines `scripts/task-ranges.sh` prints, then `**Run:** …`, then `**Device:** …`
when the brief names them (`conventions/stage-dispatch.md` → Closing block). Each finding in
`Review.md` also carries an `**Impact:**` line: one sentence, what breaks and for whom, with no
code. A platform reviewer that follows both is expected from `spine-platform-swift` 1.31.0 and
`spine-platform-kotlin` 1.20.0. An older reviewer still works: it writes the marker lines under the
status line, and every reader takes a marker at any position, so a file in either layout parses the
same. Only the first screen of the review reads worse until the platform catches up.

### Step 4 — `## Roles`

All nine role names must appear. Map each to `plugin:agent`, or to an em dash for a role you do not
implement:

```
architect   = spine-platform-kotlin:kotlin-architect
developer   = spine-platform-kotlin:kotlin-developer
tester      = spine-platform-kotlin:kotlin-tester
reviewer    = spine-platform-kotlin:kotlin-reviewer
refactorer  = spine-platform-kotlin:kotlin-refactorer
validator   = spine-platform-kotlin:kotlin-validator
security    = —
diagnostics = spine-platform-kotlin:kotlin-diagnostics
init        = spine-platform-kotlin:kotlin-init
```

`—` is a **declared absence**, not a hole. Core dispatches around it: the stage runs in the main
context and announces the deviation in its first message. A row with an empty right-hand side is
neither, and the lint rejects it.

Where a role differs by stack, fan it out — one row per axis value, plus a bare fallback row:

```
developer[ui=Compose] = spine-platform-kotlin:kotlin-compose-developer
developer[ui=Views]   = spine-platform-kotlin:kotlin-views-developer
developer             = spine-platform-kotlin:kotlin-developer
```

Rules the lint enforces, and the reasons they exist:

- The axis must be one core resolves — any `## Axes` axis except `ecosystem`, which is excluded from
  detection, so a row qualified on it matches nothing on any project, ever.
- The value must be one that axis lists.
- No two rows may share a left-hand side; every row after the first would be dead.
- A fanned-out role with no bare row falls through to the em dash on every project where that axis
  never resolved — the only symptom is a stage quietly announcing a deviation.

Write the rows so at most one axis-qualified row per role can match one resolved stack. Where two
could match, core takes the first in file order and your manifest is simply ambiguous.

### Step 5 — `## Axes`

The catalog of stack axes and their allowed values. It is the source of truth for two consumers:
`stack-detect`, and the option list the orchestrator shows the user when an axis cannot be read off
the repository.

```
ecosystem    = jvm
ui           = Compose, Views
async        = coroutines, RxJava
di           = Hilt, Koin, manual
architecture = MVVM, MVI, Clean Architecture
baseline     = API 26+, API 24+, JVM 17
tests        = JUnit5, Kotest
```

- **`ecosystem` is mandatory** and is the one axis whose meaning core fixes. Declare it, but nothing
  in core reads its value today — a project names its platform outright in `## Platform`. Driver
  compatibility is decided by the `surfaces` row of `## Driver` (Step 9), not by this axis: one value
  cannot describe a platform that serves several kinds of target, and the word means a language to
  one platform author and a device family to another.
- **Values are proper nouns and are never localized.** The option list is rendered in the user's
  language; an ordinary-word value like `manual`, translated into Russian, matches no catalog entry
  when the answer comes back.
- Everything else is yours. Core recommends but does not impose `ui`, `async`, `di`, `architecture`,
  `baseline`, `tests`.

Keep the catalog small. Every axis is a question the user may have to answer.

### Step 6 — `## Heuristics`

How axis values get read off a repository. Two kinds of row:

```
import: `androidx.compose` only (no android.view) → ui=Compose     # pins a value
token:  `suspend fun`                             → async=coroutines
path:   `ui/`, `*Screen.kt`                       → ui, architecture # flags axes as relevant
```

- A pinning row (`import:`, `token:`, `file:`) must name a value the axis lists under `## Axes` —
  that is what `stack-detect` returns.
- A signal whose value must be *computed* (a deployment target read out of a build file) pins
  nothing. Write it as a flagging `path:` row and let the config or the user supply the catalog
  value. `spine-platform-swift` does exactly this for `baseline`, and says so in a note under the table.
- Write rows so a repository signal matches **exactly one** of them. Nothing in the contract states
  an evaluation order, and a reader who assumes one will be wrong half the time.
- Explicit non-detection is a legitimate row: `import: more than one of Compose/Views → ui
  unresolved (no detection)` is better than a rule that guesses.
- A `path:` row may carry a conditional add-on — `architecture (+ ui if a view binding is present)`.
  Write a condition the same scan can see; `stack-detect` corroborates it rather than trusting it.

### Step 7 — `## Topics`

Topic name → your skills that cover it, as comma-separated backtick-quoted **bare** names (no
`plugin:` prefix — a manifest is read one platform at a time):

```
state management → `arch-mvvm`, `arch-mvi`
navigation       → `nav-compose`
networking       → `net-ktor`
persistence      → `persistence-room`
dependency graph → `di-hilt`, `di-koin`
concurrency      → `concurrency-coroutines`
errors           → `error-architecture`
packaging        → `pkg-gradle-modules`
deep links       → `nav-deeplinks`
release ops      → `release-ops`
testing          → `test-frameworks`
```

The vocabulary is open — you may add rows of your own, and core never reads them. But core's
methodology skills (`feature-requirements`, `feature-landscape`, `feature-estimation`,
`ops-risks`, `test-authoring`) ask for exactly these eleven names and **match them literally**.
Copy them before
writing your platform, not after: a platform that spells `deep links` as `deeplinks` has no row for
the topic core asked for, and the skills behind it go unconsulted on every task, silently.

An em dash, or no row at all, means the same thing — you cover that topic with no skill of your own.
The consumer proceeds on its own knowledge and says so. Neither is an error.

`release ops` holds everything core deliberately does not know about shipping — store review, crash
reporting, push delivery, permission prompts, OS-version fragmentation, binary distribution — and is
the one most likely to be missing from an older manifest.

`testing` is the newest of the eleven, the one core resolves per file rather than per task, and the
only one with a shape. The skill behind it carries one section per value of your `tests` axis: how a
test is declared so the runner collects it, how it asserts, its lifecycle hooks, parameterization,
asynchronous tests, how a failure reads in the runner's output, and what a project needs to run that
framework at all. It also lists the surfaces that force a framework whatever the axis says. Core's
`test-authoring` picks the value; your section is what the agent writes from. Skip the row and every
agent of yours writes in whatever framework its own text happens to know.

### Step 8 — `## Entrypoints`

Skills core invokes by name. One is defined today:

```
setup = `kotlin-setup`
```

`setup` is the platform half of installation. Core's `/setup` writes the config and every block that
is core's, then hands your skill `{lang, state, config_path, stack}`. You fill `## Stack` and
`## Modules` — the two blocks core cannot know — and return `{stack_lines, notes}`.

**Read the `stack` field.** It carries axis values core's caller already collected (your `init`
agent asks the stack questions before it scaffolds). Core forwards them unread, because only you can
tell a catalog value from the caller's private spelling of one. A setup skill that ignores it asks
every axis a second time — that is the bug the field exists to close.

`—`, or no row, is supported: core writes its blocks, leaves `## Stack` unset, and the orchestrator's
per-axis question fills it one task at a time.

Do **not** name that skill `setup`. It would collide with core's own in every natural-language
trigger — which is exactly why the binding goes through this table instead of a naming convention.
The same applies to every other core skill name: `orchestrator`, `stack-detect`, `lang`,
`agent-status`, `task-new`, `task-move`, `task-status`, `direction-new`, `direction-assign`, `task-walkthrough`, `workflow-*`,
`feature-*`, `run-forecast`, `ops-risks`, `manual-checks`, `phase-verification`, `security-lens`, `task-documents`, `artifact-reader`.
The `workflow-*` skills and their `profile-*` Workflow scripts are named in pairs that stay stable; the
list is in `conventions/platform-contract.md` → `## Naming core's skills`.

The direction runs both ways: wherever your own files reference a core skill by name — an agent
brief, a reference doc, a manifest row — write it namespaced, `spine-toolkit:<skill>`. A bare
backticked name is reserved for your own skills. `scripts/lint-core-refs.sh` checks it; see
`## Naming core's skills` in `conventions/platform-contract.md` for the exact rule.

### Step 9 — `## Driver`, if you recommend one

Optional: a manifest with five tables is complete.
One row.

```
default = my-driver
```

It names the driver plugin your platform recommends for driving a running app during Validation.
Core resolves `Task.md [DRIVER]` → the project's `driver:` → this row → `—`, so what you write here
is what a project that never chose one gets. That is the block's whole purpose: a platform whose
validator already drives an app unconditionally names the driver it uses, and its installed projects
keep behaving exactly as they did.

**The fixture you copied ships `default = fixture-driver`, which nobody has installed.** Replace the
name with a real driver, or delete the block — left as copied, every one of your users gets a
missing-driver warning on every run.

Alongside it, declare what your projects run on:

```
surfaces = ios-simulator, ios-device, macos
```

Names come from core's surface vocabulary (`conventions/driver-contract.md`). A driver fits your
platform when its `## Targets` intersect this list. Declare the surfaces your projects genuinely
produce — a platform that also builds servers or command-line tools does not list a surface for
those, because there is nothing to drive there.

This row is **not** optional once you write the block: `default` and `surfaces` are required
together. Without a list to intersect, no driver can be called compatible or incompatible, and a
validator has no way to tell "wrong driver" from "right driver, unreachable" — which is the
distinction the whole four-state vocabulary exists for.

A platform whose projects produce no drivable surface at all declares no `## Driver` block.

What that driver can actually do — its targets, its capabilities — is never declared here; that is
the driver's own manifest. See `conventions/driver-contract.md`, and `docs/building-a-driver.md` if
you are writing the driver too.

If your build tools write a folder into the project on every run that older projects do not
ignore — Kotlin 2's `.kotlin/` — name it in an optional `## Build traces` block, `dirs = .kotlin`,
and the leftovers check after each stage leaves it out (`conventions/platform-contract.md` →
`## Build traces`).

### Step 10 — check it

```bash
"$core/scripts/lint-manifest.sh"  /path/to/spine-platform-kotlin
"$core/scripts/lint-core-refs.sh" /path/to/spine-platform-kotlin --core "$core"
```

Point them at your **checkout**, not the installed copy. `lint-manifest.sh` checks: all five
required tables present; the Roles rows cover the nine-role vocabulary and no more; every named
agent has a file in your plugin and lives in your namespace; no role mapped to nothing; every fan-out row keys on an axis
core resolves and a value `## Axes` lists; no two Roles rows share a left-hand side; a named
`## Entrypoints` skill exists; a `## Driver` block, if you wrote one, carries both its rows and only well-formed
`default` and `surfaces` rows, every surface drawn from core's vocabulary. `lint-core-refs.sh`
checks the other direction: every
`spine-toolkit:<skill>` under `<plugin>/agents` and `<plugin>/skills` exists in the oldest core your
dependency range admits, and no hyphenated core skill name is written bare.

`lint-manifest.sh` deliberately does **not** check `## Topics` — the reference fixture names
placeholder skills on purpose, so that check belongs to your own suite. Which brings us to:

### Step 11 — your own tests

Core's suite cannot reach into your tree, and yours must not reach into core's. What is worth
covering on your side:

- **Manifest structure** — run core's `lint-manifest.sh` against your plugin in CI.
- **Topics resolve** — every backtick-quoted skill name under `## Topics` exists as
  `<plugin>/skills/<name>/SKILL.md`. This is the check core cannot do for you, and the one that catches a
  renamed skill.
- **The ten topic names are spelled right** — grep for them literally.
- **Agents exist for every non-em-dash role** (the lint does this, but a local test fails faster).
- **Locale parity**, if you ship localized strings (Step 12).

`spine-platform-swift` runs core's lint by cloning core in CI rather than vendoring it:

```yaml
- name: manifest contract, checked by core's own lint
  run: |
    git clone --depth 1 https://github.com/iruirc/spine-toolkit.git /tmp/upstream
    /tmp/upstream/scripts/lint-manifest.sh .
```

### Step 12 — internationalization (only if you ship user-facing strings)

English is the source of truth. A skill with user-facing strings puts them in
`<plugin>/skills/<name>/locales/en.md` with a key-for-key `ru.md` beside it, and references them from the
skill body by key — never inlined. The active language is `[LANG]` in the project config;
`/lang` switches it. Skill triggers stay bilingual regardless of the setting.

The convention is `conventions/i18n.md`, and the lints are `lint-i18n.sh` and `lint-locales.sh`.
A platform with no user-facing strings of its own — agents and topic skills only — needs none of
this.

### Step 13 — adapted forks, if you take core's lints

Core's lints are useful to a platform, and the plugins share no code. `spine-platform-swift` takes them as
**adapted forks**: each records the core file it came from and that file's sha256 in its header.

```bash
# Adapted from spine-toolkit scripts/lint-manifest.sh sha256:6740aec3…
# Adapted from spine-toolkit's lint. Plugins share no code; update both or neither.
```

CI clones core and compares the recorded hash against the real one. When core's original moves, the
build goes red and a human decides whether the change belongs downstream. These are not copies to be
restored to match core — some differ in comments only, others differ in logic on purpose, which is
why equality is the wrong test.

### Step 14 — publish

```
/plugin marketplace add <you>/<your-marketplace>
/plugin install spine-platform-kotlin
```

One caveat worth reading before you publish from your own marketplace. A marketplace declares
`allowCrossMarketplaceDependenciesOn`, and *only the root marketplace's allowlist applies — no
transitive trust*. So your `dependencies` entry pulls core in **only** where the user's root
marketplace allowlists the marketplace core is published from. Either ship both plugins from one
marketplace, or say in your README that `spine-toolkit` is installed first.

### Step 15 — try it end to end

```bash
cd /some/kotlin/project
# /setup            → asks which platform serves this project, writes SPINE.md
# /task-new         → creates <tasks_root>/ACTIVE/001-…/Task.md (<tasks_root> is the task root, `Tasks` unless SPINE.md says otherwise)
# /task-run 001     → the orchestrator resolves your manifest and dispatches your agents
# /agent-status     → which agents ran, what they cost
```

`/setup` with no platform plugin installed stops and says so. With exactly one it asks you to
confirm that one. The answer lands in `## Platform`, and that single line is the whole selection
mechanism from then on.

---

## 4. The nine roles, and where each is dispatched

Core dispatches by role; which agent that means is yours. This is where each one is actually used:

| Role | Dispatched at |
|---|---|
| `architect` | FEATURE Research (after the `security` lens), Plan, Done · BUG Diagnose (panel with `diagnostics` and the `security` lens), Plan · REFACTOR Analyze (after the `security` lens), Plan · TEST Analyze (panel with `tester`) · EPIC Research, Plan · RESEARCH Research (default) |
| `developer` | FEATURE Execute · BUG Fix · QUICK Edit, writing the test too when `need_test` |
| `tester` | FEATURE Execute and BUG Fix when `need_test` · REFACTOR Refactor, for a test-only phase, when `need_test` · TEST Analyze (panel), Plan, Write |
| `reviewer` | Review, on every profile that has one, plus the whole REVIEW profile |
| `refactorer` | REFACTOR Refactor |
| `validator` | Validation, on FEATURE / BUG / REFACTOR / TEST / QUICK |
| `security` | the lens at FEATURE Research, BUG Diagnose and REFACTOR Analyze, or before Plan at `lite`, and its triage as a `light` call — whether either runs is `[SECURITY]` and `spine-toolkit:security-lens` · RESEARCH Research, when `research_agent=security` |
| `diagnostics` | BUG Reproduce, Diagnose (panel) · RESEARCH Research, when `research_agent=diagnostics` |
| `init` | Never dispatched by a workflow. Core's routing points the user at it for "create a project", and the platform usually also exposes it as a skill of the same name (`/swift-init`), which Codex gets too. |

A **panel** stage runs two or three agents on one stage, in the order its profile gives (BUG's Diagnose:
the lenses in parallel, then an `architect` synthesis; TEST's Analyze: `architect`, then `tester` —
`conventions/stage-dispatch.md`); it needs no announcement.

With `research_experiment=on` the RESEARCH Research role — `architect` unless `research_agent`
names another — also builds the project, runs it and drives it the way your validator does. The
brief carries those rules (`skills/workflow-research/SKILL.md` § 2c) and says why the experiment's
code is not implementation code, so an agent definition that forbids writing it need not change.

Validation is where the ecosystem gap is widest, so core states the *policy* per profile and leaves
the *means* to your validator:

| Profile | Build | Full test run | Drive a running app |
|---|---|---|---|
| FEATURE | mandatory | mandatory | mandatory when there is a UI layer |
| BUG | mandatory | mandatory | mandatory — replay the reproduction |
| REFACTOR | optional | mandatory, as regression, tests unmodified | only if a UI layer was touched |
| TEST | — | mandatory, new tests green on first run | optional |

A platform with no way to drive a running instance declares that deviation in its validator; the
cases move to `ManualChecks.md` for a human, and the run continues with nothing claimed.

The artifact's shape is core's, not yours: `skills/manual-checks/SKILL.md` holds the structure, the
required fields of a case, and the rules that decide whether a case is executable. Your
validator points at that skill instead of describing the file. What stays platform-side is when a
check is deferred and what this ecosystem measures it with — a measurement your validator can take
goes to `Validation.md` with its exact invocation, and one it cannot take is a `## Not covered`
line of `ManualChecks.md`; the file a person walks holds no instrument.

## 5. The smallest platform that is worth installing

Legal minimum: the five required tables, nine roles all set to `—`, `ecosystem` declared, no agents
at all. Every stage then runs in the main context and announces it. That passes the lint and teaches core nothing.

The smallest *useful* platform is roughly:

- `architect`, `developer`, `reviewer` mapped to real agents; the other six `—`;
- `ecosystem` plus one or two axes you can actually detect;
- the ten topic names present, most of them `—`;
- `setup = —`, letting the orchestrator ask per axis on the first task.

Grow it from there. Every `—` you replace is one more stage that gets an isolated context and an
independent look; every axis you add is one more question a user may have to answer.

## 6. Failure modes

These are the ones that fail *silently* — the lint cannot catch them, and nothing goes red:

| Symptom | Cause |
|---|---|
| A methodology skill never consults your skills for a topic | The topic name does not match one of the ten literally (`deeplinks` ≠ `deep links`). Core never fuzzy-matches. |
| An axis question's options never match the user's answer | A `## Axes` value that is an ordinary word got translated in the rendered option list. Use proper nouns. |
| A role silently degrades to the main context on every task | A fanned-out role with no bare fallback row, on a project where that axis never resolved. |
| A fan-out row never matches anything, anywhere | It keys on `ecosystem`, which is excluded from detection by construction. |
| The wrong agent runs a stage | Two fan-out rows can match the same resolved stack; core takes the first in file order. |
| Every task dies at the orchestrator's first step | The `spine-toolkit` dependency missing from `plugin.json`, or the cross-marketplace allowlist did not cover it. |
| A stack question gets asked twice during install | Your `setup` skill ignores the forwarded `stack` field. |
| Dispatch resolves to nothing after a plugin rename | `## Roles` right-hand sides still carry the old namespace. `lint-manifest.sh` catches this one — run it. |

And two that fail loudly, so you will find them anyway: an unreadable or missing manifest is the
orchestrator's `error_no_platform_manifest` (a session core below your range is its
`error_core_older_than_platform`), and a `## Entrypoints` typo surfaces at install time,
after the config is already on disk, where it is indistinguishable from the legitimate `—`.

## 7. What a project can override

Your manifest is the default, not the last word. The project config (`SPINE.md`) may carry an
`## Agents` block using the same row grammar as `## Roles`. It is a **per-role replacement**, not a
merge: for a role it names, your rows for that role — bare and axis-qualified alike — are not
consulted at all. A block that names no role overrides nothing, which is the state to expect.

The same file holds `## Stack` (resolved axis values), `## Modules` (per-module stack overrides), and
core's own: the blocks `## Platform`, `## EstimationDeltas`, `## DeliveryMode`, `## AILeverage`,
`## Paths`, plus every `[FIELD] = [value]` line of `## Project settings` and `## Task defaults`
(`conventions/task-settings.md` lists them all). Of those fields, `[SCALE]`, `[BUDGETS]`, `[MODELS]`,
`[EFFORT]`, `[TASK_SIZE]` and the four `[DOCS…]` ones are core's alone — a platform neither declares them nor reads
them, and nothing in your manifest changes because of it.

## 8. Release checklist

```
[ ] plugin.json: name, dependencies: [{ name: "spine-toolkit", version: range }]
[ ] skills/manifest/SKILL.md: frontmatter name: manifest, all five required H2 tables
[ ] "This skill is data, not instructions" banner at the top of the manifest body
[ ] ## Roles: nine roles, every agent file exists, every namespace is your own
[ ] ## Axes: ecosystem declared; every value a proper noun
[ ] ## Heuristics: every pinned value exists in ## Axes; rows are mutually exclusive
[ ] ## Topics: the ten core names spelled literally
[ ] ## Entrypoints: setup names a real skill of yours, or —
[ ] ## Driver: names the driver you recommend, or is gone — never the fixture's
[ ] ## Driver: surfaces lists what your projects run on, from core's vocabulary
[ ] No skill of yours shares a name with a core skill
[ ] lint-manifest.sh passes, run against your checkout
[ ] lint-core-refs.sh passes, run against your checkout
[ ] Your suite checks that every ## Topics skill exists
[ ] Locale parity, if you ship user-facing strings
[ ] Adapted-fork headers carry current sha256s, if you forked core's lints
[ ] A forked lint ships only after its core original is on core's main — the sha256 is checked there
[ ] README says spine-toolkit is installed first, if you publish from your own marketplace
[ ] /setup and one full task run, end to end, on a real project
```
