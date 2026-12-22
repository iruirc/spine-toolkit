# Platform Contract

A platform plugin teaches spine-toolkit one ecosystem: which agent owns each role, which stack axes
exist, how to read them off a repository, which of its skills cover which topic, and which skill core
calls to configure a project. All of that is
declared in a single skill — `<plugin>/skills/manifest/SKILL.md`, invoked as
`<plugin>:manifest`. Nothing else in the plugin is part of the contract.

A project says which platform serves it in one place: the `## Platform` block of its
project config (`SPINE.md`, core's `conventions/task-settings.md` → Project config) holds the plugin's name, and that name is the whole selection mechanism.
Nothing is inferred from the repository and nothing is auto-discovered while a task runs.

A working example is `tests/fixtures/fixture-platform/` — the fixture core's own tests bind
against, and the thing to copy when writing a new platform. `scripts/lint-manifest.sh
<plugin-dir>` checks a manifest against everything below that a script can check.

## The manifest skill

Frontmatter `name: manifest`, so the skill resolves as `<plugin>:manifest`. Core reads it by
**invoking it** — the ordinary skill mechanism, and the only channel between the two plugins. Core
never reads the host's plugin cache from disk (host internals, not a public contract), and
`plugin.json`'s `metadata` field is not an alternative: the host preserves it but does not hand it
back.

The body is **data**: five required H2 tables, two optional blocks (`## Driver`, `## Build traces`), and no procedure. It says so in
its own first lines, so the agent that invokes it reads the tables instead of executing them. Prose
between tables is for humans; only the rows are parsed.

**"Table" here means plain `name = value` lines under an H2, not Markdown pipe-table syntax** (the
`## Topics` rows use `name → value` instead, and the `## Heuristics` rows `signal → axes`). A row
starts at column one; whitespace around `=` and `→` is free, so the rows may be aligned or not:

```
## Roles

architect = spine-platform-kotlin:kotlin-architect
```

Plugin and agent names on the right-hand side are lowercase, may contain digits and hyphens, and
must start with a letter — `vue3-platform:vue3-architect` is legal, `Vue3_Platform` is not.

Paths in this document are relative to a plugin's own root: the directory holding that plugin's
`.claude-plugin/plugin.json`, which for an installed plugin is wherever the host unpacked it (the
plugin's own files reach it as `${CLAUDE_PLUGIN_ROOT}`). Nothing in the contract needs that
location resolved except `scripts/lint-manifest.sh <plugin-dir>`, which a platform author runs
against their own checkout.

## `## Roles`

One row per role, `role = plugin:agent`, left-hand sides drawn from core's role vocabulary — exactly
these nine:

```
architect  developer  tester  reviewer  refactorer  validator  security  diagnostics  init
```

All nine must appear. A platform that has no agent for a role writes an em dash:

```
validator = —
```

That is a **declared absence**, not a hole to fill in later: core dispatches around it through the
"Declared deviation" rule in `conventions/stage-dispatch.md` — the stage runs in the main
context and says so in its first message. A row with an empty right-hand side is neither, and the
lint rejects it.

A role may fan out across an axis with `role[axis=value]`, once per value:

```
developer[ui=Compose] = spine-platform-kotlin:kotlin-compose-developer
developer[ui=Views]   = spine-platform-kotlin:kotlin-views-developer
developer             = spine-platform-kotlin:kotlin-developer
```

The axis has to be one core resolves: an axis of `## Axes` other than `ecosystem`, and the value one
that axis lists. `ecosystem` is excluded from detection (see below), so a row qualified on it matches
nothing on any project, ever — and a role fanned out that way with no bare row falls through to the
em dash on every task, whose only symptom is a stage quietly announcing a deviation. So does a value
the catalog does not list. `lint-manifest.sh` rejects both, and rejects two rows with the same
left-hand side, where every row but the first is dead.

Core picks one row per role: an axis-qualified row whose value matches the project's resolved value
for that axis, else the bare `role =` row, else the em dash. Write the rows so that **at most one
axis-qualified row per role can match any one resolved stack** — where two could match, core takes
the first in file order and the manifest is simply ambiguous. A fanned-out role usually also wants a
bare row as the fallback for a project where that axis never resolved.

The right-hand side is always namespaced (`plugin:agent`), because the map it feeds travels into
subagent dispatch verbatim, and the agent it names must exist as `<plugin>/agents/<name>.md` —
`<name>` being the part after the colon.

That file's frontmatter carries no `model` and no `effort`. Which model and effort a stage runs on
belongs to the session and to the project's `[MODELS]` and `[EFFORT]`
(`conventions/stage-dispatch.md` → Model and effort), and a role whose work needs no heavier model,
such as reading build logs, gets a lighter one there as core's default. A model pinned here decides
for every project that leaves the role at `session`, whatever model its session runs.
`lint-manifest.sh` rejects either.

Core's stage briefs say what a role must accomplish and never how: "a build and a test run of the regression set are
mandatory", never the name of a build tool. Only the agent behind the role knows how this ecosystem's
projects get built and tested, and it brings that knowledge itself — which is why nothing here asks a
platform to declare how it builds or how it tests.

Driving a running app is the one exception, and it is narrow. The tool that does it is not the
platform's private business: a project may want a different one, and the person writing that one may
have nothing to do with this platform. So a platform may name a **recommended default** in
`## Driver` below — a plugin name, overridable by the project, not a tool this platform uses. What
that driver can do is the driver's own declaration: `conventions/driver-contract.md`.

What core makes of the table: it resolves one agent per role before any stage starts, and hands the
finished map to every executor. An em dash survives that resolution as itself, not as a missing key:

```
agents={architect: spine-platform-kotlin:kotlin-architect, …, validator: —, security: —}
```

in the newline-separated encoding, and `{"validator": "—"}` in the JSON one. Either way it is a
value the executor tests for before dispatching, so the stage still runs and still announces
itself — an absent role degrades loudly by construction.

## `## Axes`

The catalog of stack axes and their allowed values, `axis = v1, v2, v3`. This is the source of truth
for both `stack-detect` and the option list the orchestrator offers the user when an axis cannot be
resolved from the repository. Values are proper nouns and are **never localized**: that option list
is rendered in the user's language, and an ordinary-word value like `manual` or `Factory`, translated
into it, matches no catalog entry when the answer comes back.

`ecosystem` is the one axis core requires every platform to declare, and the only axis whose meaning
core fixes: it names the ecosystem this platform serves (`apple`, `android`, `jvm`). Declare it —
but know that **nothing in core reads its value today**. A project names its platform outright in
the config's `## Platform` block, and driver compatibility is decided by the `surfaces` row of
`## Driver` below, not by this axis: one value cannot describe a platform that serves several kinds
of target, and the word means a language to one platform author and a device family to another.
Reserved, not load-bearing. It stays out of detection either way: `stack-detect` excludes it, so no
`## Heuristics` row may pin it and no `## Roles` row may fan out on it.

Every other axis and every value is the platform's own choice; core recommends but does not impose
`ui`, `async`, `di`, `architecture`, `baseline`, `tests`.

One of those recommendations has a fixed meaning wherever a platform takes it. Where `tests` is
declared, its values name the frameworks a project's tests are written in — one per project, or one
per module through `## Modules`. Declaring the axis stays optional; declaring it under another name,
or with values that are not frameworks, is not. A platform that declares it answers topic
**testing** below, and `spine-toolkit:test-authoring` is what reads the two together on every test
a run writes.

## `## Heuristics`

How axis values are read off a repository. A `path:` row flags one or more axes as relevant to the
files in scope; an `import:`, `token:` or `file:` row pins one specific value — and what it pins must
be a value the axis lists under `## Axes`, since that is what `stack-detect` returns. A signal whose
value has to be computed (a deployment target read out of a build file) pins nothing: write it as a
flagging row and let the chain or the user supply the catalog value.

```
import: `androidx.compose` only (no android.view) → ui=Compose
path:   `ui/`, `*Screen.kt`                       → ui, architecture
```

Write the rows so that a repository signal matches **exactly one** of them — self-contained
conditions, not a list that only behaves if it is read top-down. Nothing in the contract states an
evaluation order, and a reader who assumes one will be wrong half the time.

A `path:` row may qualify one of its axes — `architecture (+ ui if a view binding is present)`. The
add-on flags its axis only for a file the same scan shows satisfies the condition, so write a
condition that scan can see: `stack-detect` corroborates it rather than taking it on trust.

## `## Topics`

Topic name → the platform's skills that cover it, as comma-separated backtick-quoted **bare** skill
names (a manifest is read one platform at a time, so its own skills need no `plugin:` prefix), or an
em dash for a topic this platform does not cover:

```
state management → `arch-viewmodel`, `arch-mvi`
persistence      → —
```

The topic vocabulary is open — a platform names the topics it actually has — but core's own
methodology skills ask for exactly these eleven, and match them literally:

```topics
state management
navigation
networking
persistence
dependency graph
concurrency
errors
packaging
deep links
release ops
testing
```

Rows beyond the eleven are the platform's own business; core never reads them. Every row is a topic
and nothing else: a skill core invokes by name belongs in `## Entrypoints`, not here, so a consumer
may iterate these rows generically without special-casing one of them.

**testing** is the one row with a required shape, because core resolves it per file rather than per
task: the skill it names carries one section per value of the `tests` axis, and a list of
the surfaces that force a framework whatever the axis says. `spine-toolkit:test-authoring` decides
which value a given file is written in and then reads that section for its syntax. A platform with no
`tests` axis writes an em dash here like any other topic it does not cover.

**What a consumer does with it.** Core's methodology skills name topics in bold and resolve them
here rather than naming a skill — an enumeration of which ones belongs in no file but their own,
since that is the sentence this paragraph replaced. To resolve a topic: invoke `<platform>:manifest`,
`<platform>` being the first non-empty line of the `## Platform` block of the project config,
and read the row whose left-hand side matches the topic. A row that is `—`, and a topic with no row
at all, mean the same thing — this platform covers that topic with no skill of its own. Both are a
declared absence, handled like the em dash in `## Roles`: the consumer proceeds on its own
knowledge and says so, and neither is an error. Core never invents a topic and never fuzzy-matches
one, so a platform that spells `deep links` as `deeplinks` has no row for the topic core asked for,
and the skills behind it go unconsulted on every task — which is why the ten names above are worth
copying before writing a platform, not after.

## `## Entrypoints`

The skills core invokes by name, `entrypoint = ` a backtick-quoted **bare** skill name of this
plugin, or an em dash for one it does not provide:

```
setup = `kotlin-setup`
```

One entrypoint is defined today. **`setup`** names the platform half of installation: core's `setup`
writes the config and every block that is core's, then hands this skill the two that are not —
`## Stack` and `## Modules`, whose content is the platform's `## Axes` and nothing core can know.
The handoff carries `{lang, state, config_path, stack}`. `stack` holds axis values core's own caller
had already collected — a platform's `init` agent asks the stack questions before it scaffolds — and
core forwards them unread, because only the platform can tell a catalog value from the caller's
private spelling of one. A setup skill that ignores `stack` asks every axis again, which is the bug
this field exists to close.

`—`, or no `setup` row, is a supported shape, not an error: core writes the core blocks, leaves
`## Stack` unset, and the orchestrator's per-axis question fills it one task at a time.

The table is separate from `## Roles` because an entrypoint is a **skill**, invoked once at install
time by core itself, where a role is an **agent** dispatched per stage on the user's behalf; and
separate from `## Topics` because a topic is a reading list a consumer iterates, where an entrypoint
is a single name core calls. It exists so the binding needs neither a naming convention (a skill
named `setup` in the platform would collide with core's own in every natural-language trigger) nor a
reserved magic string inside another table.

## `## Driver`

Optional, and a manifest with five tables is complete. One row:

```
default = <driver plugin name>
```

The driver plugin this platform recommends. Core resolves the chain `Task.md [DRIVER]` →
the project config's `[DRIVER]` → this row → `—`, so what is written here is the
value a project gets when it never chose one. That is what the row is for: a platform that used to
drive an app unconditionally names the driver it used, and its installed projects keep behaving as
they did.

An unknown key here is rejected by the lint: core reads `default` and `surfaces`, and nothing else,
so any other row is one that will never be read, which looks exactly like a typo in one that is.

And one more, required alongside it:

```
surfaces = <surface>[, <surface>…]
```

The surfaces this platform's projects run on, from the vocabulary core owns
(`conventions/driver-contract.md`). A driver is compatible with this platform when its `## Targets`
intersect this list; a driver covering none of them resolves to `incompatible` and drives nothing.

The two rows are required together, and the lint rejects the block that carries only `default`. The
compatibility test above is the whole reason: with no list to intersect, no driver can be found
compatible **or** incompatible, and the state the four-verdict vocabulary exists to distinguish has
no answer. A platform that recommends a driver knows what its projects run on; one that does not
declares no block at all, which stays a passing manifest.

A platform whose projects produce no drivable surface — a server, a command-line tool — declares no
`## Driver` block at all, and none of this applies to it.

What the named driver can actually do — which of your surfaces it reaches, and with which
capabilities — is not declared here and never is. That belongs to the driver's own manifest,
described in `conventions/driver-contract.md`.

## `## Build traces`

Optional, like `## Driver`. One row:

```
dirs = <dir>[, <dir>…]
```

Folders the platform's build tools write into the project on every run, which the project's
`.gitignore` may not list yet — Kotlin 2's `.kotlin/` is the case it exists for. Each is a path
relative to a root, with no `..` and no leading `/`. The orchestrator's leftovers check
(`skills/orchestrator/SKILL.md` → Stage leftovers) leaves each one out at any depth of every root,
so a build does not ask the user about its own traces after every stage. A folder whose content
the user could lose — sources, fixtures, a lockfile — never goes here. The lint does not read the
block: a mistake in it shows a trace the check would have hidden, never hides a real change.
Processes are not declared here: those a driver's server keeps running are named by the driver's own
manifest, in its `## Daemons` block (`conventions/driver-contract.md`).

## Depending on core

Only the manifest skill is contract, but the plugin carrying it has to be installable alongside
core, and that is one line of its `plugin.json`, in the object form with a semver range:

```json
{
  "name": "spine-platform-kotlin",
  "dependencies": [
    { "name": "spine-toolkit", "version": ">=2.0.0 <3" }
  ]
}
```

The string form `["spine-toolkit"]` is not permitted. It travels through the host's install
closure but fills none of its constraint map, so it reads exactly like a deliberate absence of
any constraint while providing none.

The lower bound is the oldest core in which every skill this platform names exists. The upper
bound is the next major. `marketplace` is not written: the resolver inherits the parent's, and
naming it breaks a fork or a mirror of the marketplace.

An unsatisfied range is not a warning. The host demotes the plugin and it does not load at all.
A major release of core therefore takes every platform off the loader at once, and each needs
its own release before it comes back — plan a major as a coordinated release, not a solo one.
Missing the dependency altogether is no better: a user can install the platform alone, and every
task then dies at the orchestrator's first step with no core to run it.

Read this before publishing from your own marketplace: a marketplace declares
`allowCrossMarketplaceDependenciesOn` — "Marketplace names whose plugins may be auto-installed as
dependencies. Only the root marketplace's allowlist applies — no transitive trust". So the
dependency above does **not** always pull core in: it does where the user's root marketplace
allowlists the marketplace core is published from, and nowhere else. Ship both plugins from one
marketplace, or say in your README that `spine-toolkit` is installed first.

## Naming core's skills

A core skill is named `spine-toolkit:<skill>` wherever it appears in a platform's files —
agents, skills, references, frontmatter. A bare backticked name is reserved for the platform's
own skills.

**Stable names.** Each profile has two forms, a skill and a Workflow script, and a platform may
name either one. The eight pairs below are part of the contract:

- `spine-toolkit:workflow-bug` / `spine-toolkit:profile-bug`
- `spine-toolkit:workflow-epic` / `spine-toolkit:profile-epic`
- `spine-toolkit:workflow-feature` / `spine-toolkit:profile-feature`
- `spine-toolkit:workflow-quick` / `spine-toolkit:profile-quick`
- `spine-toolkit:workflow-refactor` / `spine-toolkit:profile-refactor`
- `spine-toolkit:workflow-research` / `spine-toolkit:profile-research`
- `spine-toolkit:workflow-review` / `spine-toolkit:profile-review`
- `spine-toolkit:workflow-test` / `spine-toolkit:profile-test`

A pair may be removed or renamed only in a major release of core, which `## Depending on core`
already coordinates with the platforms.

`scripts/lint-core-refs.sh <plugin-dir> --core <path> [--ref <git-ref>]` checks both halves over
`<plugin>/agents` and `<plugin>/skills`, and nothing else: every `spine-toolkit:<skill>` written
there resolves to a skill that exists at the declared floor, and no hyphenated core skill name is
written bare. The rule is wider than the lint — a reference in `templates/` or `conventions/` is
required to be namespaced just the same, and nothing enforces it.

The second half reads hyphenated names only, so a single-word core skill — `lang`, `setup`,
`orchestrator` — written bare is never caught. Two of the three legitimately appear bare, `lang` as
a dispatch field and `setup` as an `## Entrypoints` row, which is why the check cannot be widened;
a *reference* to any of them is written namespaced regardless, and only review will say it was not.

## Conformance

```bash
scripts/lint-manifest.sh <plugin-dir>
```

checks that all five tables are present, that the Roles rows cover the nine-role vocabulary and no
more, that every named agent has a file in the plugin, that no role is mapped to nothing, that every
fan-out row keys on an axis core resolves and a value `## Axes` lists, that no two Roles rows share a
left-hand side, and that a `## Entrypoints` skill other than `—` exists in the plugin, and that a
`## Driver` block, if present, carries both a `default` and a `surfaces` row and no other, with
`default` well-formed as a plugin name and every surface drawn from core's vocabulary. What it deliberately does not check:
whether the skills named under `## Topics` exist — the reference fixture names placeholders on
purpose, so that check belongs to each real platform's own test suite. `## Entrypoints` is checked
and `## Topics` is not because core calls the one by name and merely lists the other: a typo in an
entrypoint is discovered at install time, after the config is already on disk, and is
indistinguishable there from the legitimate `—`.
