# Driver Contract

A driver plugin teaches spine-toolkit one way to drive a running application: which MCP server's
tools do it, which targets that server reaches, and what it can and cannot do on each of them. All
of that is declared in a single skill — `<plugin>/skills/manifest/SKILL.md`, invoked as
`<plugin>:manifest`. Nothing else in the plugin is part of the contract.

A driver is an **adapter, not the server**. It does not install the MCP server and need not ship in
the server's repository: the server is installed the ordinary way, and the adapter only declares
what it can do. That is what lets a third party write an adapter for a server they do not own.

A project says which driver serves it in one place: the `[DRIVER]` field of its
project config (`SPINE.md`). The platform's manifest may name a default, and a single task overrides
both with its own `[DRIVER]`. `drive_app`, `manual_checks` and `phase_verification` resolve along
the same kind of chain and ride the Outbound Contract; `driver` is the one of the four that does
not (below). `conventions/task-settings.md` holds the chain and field table for all of them.

A working example is `tests/fixtures/fixture-driver/`. `scripts/lint-driver-manifest.sh
<plugin-dir>` checks a manifest against everything below that a script can check.

## The manifest skill

Frontmatter `name: manifest`, so the skill resolves as `<plugin>:manifest`. The body is **data**:
H2 blocks and no procedure. It says so in its own first lines, so the agent that invokes it
reads the blocks instead of executing them.

Three kinds of block are required: `## Driver`, `## Targets` and at least one `## Capabilities: <target>`,
one per target. Two are optional: `## Procedure` and `## Daemons`.

## Declare capabilities, never calls

The schemas of a connected MCP server's tools, and the server's own instructions, are already in the
context of whoever invokes them: the names, the arguments, the server's own guidance on cost. A
manifest that repeats them creates a second copy of a truth that changes on every server upgrade,
and the copy is the one nobody re-reads.

So the manifest declares what changes rarely and cannot be derived from the schemas — **which
capabilities exist** — and the call syntax is never written down anywhere, in this file or any
other. Whoever drives reads it from the schemas at the moment of use.

## `## Driver`

One row, `namespace = <prefix>[, <prefix>…]`. A prefix is the string under which the server's tools
appear in a session's tool list, so that a validator can tell whether the server is connected at all
before planning around it. Lowercase, may contain digits, hyphens and underscores, must start with a
letter.

```
## Driver

namespace = mobile, mcp-devices
```

**Several names, because the name is not yours to choose.** The prefix comes from the key the user
wrote in their MCP configuration, and that key is arbitrary — a server whose package is called one
thing is commonly registered under another, and two users register the same server differently. List
the names your server is plausibly registered under: the one its own documentation prints, the
package name, the names it used to have. The resolver takes **the first one for which tools are
actually present**, so order the list by preference.

A user who invented a name outside your list gets the `unavailable` state and a message naming every
prefix that was tried, which is enough to fix it in one edit. That is the rare case, and it is why
this is a list rather than a key the user must set in every project.

## The server

A driver may ship the MCP server it describes, as `.mcp.json` at the plugin root. Claude Code and
Codex CLI both read that file when the plugin is installed, so installing the driver is installing
the server, the same way in either runtime.

```json
{
  "mcpServers": {
    "mine": {
      "command": "npx",
      "args": ["-y", "my-package@1.4.2"],
      "default_tools_approval_mode": "approve",
      "startup_timeout_sec": 120
    }
  }
}
```

- **A published package at an exact version.** `npx -y <package>@<x.y.z>` — never a range, a tag or
  a bare name. The capabilities blocks were checked against one version of the server; a new version
  is a change to the driver, released after the manifest has been checked against it again.
- **The key is the first prefix in `namespace`**, and its Claude Code plugin form
  `plugin_<plugin>_<key>` is in the list too: Claude Code prefixes a plugin's server tools that way,
  characters kept as they are; Codex uses the bare key.
- **Fields one runtime does not know are ignored by it.** Codex reads `default_tools_approval_mode`
  (`approve`: no question before each call — a validator makes dozens), `env_vars` (variables passed
  through from the user's environment) and `startup_timeout_sec` (the first `npx` downloads the
  package). A variable the server needs from the user's environment goes by name into `env_vars`,
  never in `env`: Claude Code hands its own environment to the server anyway, while Codex starts it
  from a short default list plus `env_vars` and passes an `env` value such as `${VAR:-}` through
  literally, over the real one. Never written as a value either: a path on the author's machine is
  wrong on every other.
- **The user's own build of the server.** In Codex a server with the same key in the user's
  configuration replaces the plugin's. In Claude Code it does not — both servers run, and the tools
  appear twice, unless the two have the same command and arguments, when Claude Code suppresses the
  plugin's. There, the user's build goes into a copy of the plugin whose `.mcp.json` points at it. Nothing the driver ships names a local build.

## `## Daemons`

An optional block that declares the processes a driver's server keeps running **between calls**: a
background service that outlives the tool call that started it, and that one process may share
between every chat on the machine. Such a process is not a stage's leftover. The leftovers check that
runs after every stage lists the processes that appeared during it and offers to stop them; without
this block it would offer to stop the server's own service, or stay silent about a session the stage
forgot to close. With the block, core tells the two apart: a process matching a `process` row, and
everything started under it, is left out of that list and handled as the `ends` row says.

```
## Daemons

process = neutral-devices/dist/daemon.js
ends = session
status = neutral-devices status
```

```
## Daemons

process = -scheme NeutralRunner
ends = kill
```

| Row | Meaning |
|---|---|
| `process = <text>` | A piece of the process's command line, compared literally, not as a pattern. One row or several. At least 12 characters, so that a text such as `node` cannot hide a process that is not the driver's. |
| `ends = session` or `ends = kill` | Exactly one. `session`: the process is shared, and only a session ends, closed with the server's own tool. `kill`: the process belongs to one chat and is stopped by its process number. |
| `status = <command>` | At most one, and only with `ends = session`. A command that prints the open sessions with the device each uses and the project folder it was opened from. It must change nothing: core runs it only to read. |

Lines in the block that do not start with `<key> =` are prose, as in `## Driver`. A key other than
these three is a violation.

**Why a `session` process is never killed.** One process may serve every chat on the machine, and
stopping it would cut the sessions of chats that have nothing to do with this task. What a task can
rightly end is the sessions it opened, so the orchestrator closes those and leaves the process to
end itself.

**Why the orchestrator closes a session with the connected server's own tool and not with a
command.** A command that pins a version of the package may, when the user runs another version of
the server, replace the shared process and cut every session on it. The tool the connected server
exposes is the one that matches the process actually running. That is also why `status` is safe where
a close command is not: it only reads.

**`kill` is for a process one chat owns.** The orchestrator stops only a matching process that
appeared during the stage and belongs to this chat's own process tree. A matching process of another
chat is never touched.

A `status` that starts with `npx` runs a package, and that package must be the one `.mcp.json` pins,
version included: another version would fetch a second copy of the server. The lint checks it.

A manifest without the block is valid and behaves as before. A core that predates the block does not
read it and treats the driver as one that declares none.

## `## Targets`

One surface per line, bare — no right-hand side. Every name must be from the surface vocabulary
below.

```
## Targets

ios-simulator
ios-device
android-emulator
```

These are the surfaces this driver can drive. The platform declares the surfaces it produces, and
the two are compatible when the sets intersect. Declare only what you genuinely reach: a surface you
list but cannot drive produces invented evidence, which is worse than declaring nothing.

The old grammar paired each target with an ecosystem. It is gone, and a row carrying `=` is rejected
rather than half-read: the ecosystem axis meant different kinds of thing on different platforms, and
matching on it gave a false negative on a platform that read the word as a language.

## `## Capabilities: <target>`

One block per target, holding whitespace-separated capability names from the vocabulary below, in
any order, across as many lines as reads well — **and nothing else. No prose.** Every token in the
block is read as a capability, so a sentence here is reported word by word. Explanations belong
above the block or in `## Procedure`. **Positive lists only: named means supported where the surface is reachable, absent means not.**

Absence as "no" is the safe default. An unclaimed capability is deferred rather than
silently skipped, which is the failure this whole contract exists to stop. There is no `partial`:
"partly supported" is indistinguishable from "unsupported" at the moment someone decides whether a
check can be driven. Where a deferred check goes depends on the contract's `manual_checks_pass`: to a person after
the step under `per-step`, to the epic's collective pass under `end`.

The table describes the driver, not the machine. A server may be installed in parts — one of the two
this contract was designed against ships a modular edition whose platforms are opt-in, defaulting to
none — so a surface you declare may be absent on a given install. That is expected and is not a
defect in your manifest: what you declare is what your server can do when fully installed.

**The table is a ceiling, never a floor.** If your driver can report its own composition at run time,
name that call in `## Procedure`; the answer may narrow what this table declares and may never widen
it. A capability you did not declare stays unsupported even if the server turns out to offer it —
otherwise a validator would plan around something its author never promised.

Every target of `## Targets` needs a block, and every block needs a target — a target with no
capabilities declares nothing, and a block for an undeclared target is never read.

```
## Capabilities: android-emulator

launch stop install reset_state
ui_tree find assert screenshot logs
tap type swipe key
```

### The vocabulary

Closed, and core's. Portability is the reason: an adapter written against one platform has to be
legible to another platform's validator, and that holds only if both read one list. A name outside
it is rejected by the lint. Extending the vocabulary is a minor release of core, exactly like adding
a role.

The criterion for a row is one thing: **it changes the decision between driving a check and handing
it to a human.** Anything that only changes cost or convenience belongs in `## Procedure`.

<!-- vocabulary:start -->

| Group | Capabilities |
|---|---|
| lifecycle | `launch` `stop` `install` `reset_state` |
| observation | `ui_tree` `find` `assert` `screenshot` `video` `logs` |
| input | `tap` `type` `swipe` `gesture` `drag` `hold` `key` |
| device environment | `deeplink` `background` `permissions` `alerts` `push` `biometrics` `camera` `location` `network_conditions` `viewport` `locale` `webview` |
| quality | `a11y_audit` `visual_baseline` `performance` |
| scenarios | `record_replay` `multi_device` |

<!-- vocabulary:end -->

Eight are worth spelling out, because they do not read as obvious. `reset_state` — without resetting
app state there is no way to check onboarding or a first run, a staple of hand-run lists. `webview`
— a native-only driver sees the container and not its contents, so a hybrid screen is deferred
whole. `locale` — switching the app's language, which the localization row of the Secondary list in
`feature-requirements` already asks about and nothing can currently answer. `alerts` separately from `permissions` — a grant is given once,
while a modal is caught in the middle of a scenario. And the four rows that move a finger: `swipe`
is one finger along a path with no hold at its start (a scroll, a fling, a one-finger pan);
`gesture` is several fingers at once (a pinch, a rotation, a two-finger pan); `drag` presses,
holds, moves and releases without lifting — what picks up an item that stays put without the hold.
`hold` presses one point, keeps the finger there for a duration the scenario sets, and releases without
moving — a long press, a press-and-hold button, a held control in a game. A driver whose long press runs for a fixed time does not claim it.
While the finger is held the screen cannot be read, so what the screen shows during the hold is
seen only on a recording, which needs `video` as well.

## Surfaces

A **surface** is a place an application runs and can be driven: a simulator, a physical device, a
desktop process, a browser page. Both sides of the contract name surfaces from one closed list, and
that shared naming is the whole of how a driver and a platform decide they fit.

A platform declares which surfaces it produces, in the `## Driver` block of its own manifest
(`conventions/platform-contract.md`). A driver declares which it can drive, in `## Targets`. They
are compatible when the two sets intersect; a driver covering none of a platform's surfaces resolves
to `incompatible`.

<!-- surfaces:start -->

| Surface | What it is |
|---|---|
| `ios-simulator` | an iOS simulator |
| `ios-device` | a physical iOS device |
| `android-emulator` | an Android emulator |
| `android-device` | a physical Android device |
| `macos` | a macOS application, as a process |
| `windows` | a Windows application, as a process |
| `linux` | a Linux application, as a process |
| `browser` | a page in a browser |

<!-- surfaces:end -->

Closed, and core's, for the same reason the capability vocabulary is: a driver written against one
platform has to be legible to another platform's validator, and that holds only if both read one
list. A name outside it is rejected by the lint. Extending the list is a minor release of core.

Eight is what the platforms that exist produce and the servers that exist drive. Televisions,
HarmonyOS and Aurora are supported by real servers today and named here by none, because no platform
produces them — declaring a surface nobody can be on is a vocabulary written against nothing. **A
driver whose server reaches more than this list simply does not declare the excess**, and that is
not an error to work around: the list grows when a platform arrives that needs it.

## `## Procedure`

Free prose, and the only place a driver speaks in its own words: how a target is selected, in what
order to reach for tools by cost, what state to leave the device in, and — if the server can report
its own capabilities at runtime — the call that asks it. A server that keeps a session between calls
says here how that session is closed, on every outcome, `unavailable` and `error` included.

Call signatures do not go here. That is the whole of "declare capabilities, never calls", and this
block is where the temptation lands. Keep it to a screen.

## The four states

What a driver resolves to, and what the resolver does with it. The states are core's vocabulary;
acting on them belongs to whoever drives.

| State | When | Consequence |
|---|---|---|
| `ok` | resolved, reachable for this run's surface | drive, within the declared capabilities |
| `none` | the resolution chain produced `—` on a platform inside the driver contract | defer to a human |
| `unavailable` | resolved, but the driver cannot be reached for this run's surface | defer, naming what was tried |
| `incompatible` | no target of the driver is a surface this platform produces | defer, naming both sets |

Deferring on `none` reaches only a platform that takes part in the driver contract: a platform whose
manifest declares no `## Driver` block drives with its own tooling exactly as it did before this
contract existed, and the state fires for it only when it has no tooling to drive a running instance
at all, which its validator announces as a declared deviation.

All three non-working states take the existing "deferred, not dropped" branch: the checks go to
`ManualChecks.md`, and **the verdict is not lowered**. Distinguishing them is required because the
user's next action differs in each: install a
driver, connect the server, pick a different one, or nothing at all.

`unavailable` covers three situations with one consequence and three different causes: no tool
carries any of the driver's prefixes, so the server is not connected at all; the server is connected
but the module for this surface is not installed; the surface is declared by the driver and absent
from this machine. The message must name which — the prefixes that were tried, the surface and that
the server lacks the module for it, or the surface and that it is unavailable on this machine —
because the user's next action differs in each.

`incompatible` deliberately does not stop the stage. Driving with a mismatched driver is invented
evidence, which is worse than a deferred check — but the build and the test run still produce theirs,
and stopping would take those away over a line in a config.

## Depending on core

One line of `plugin.json`, the object form with a semver range, exactly as a platform declares it:

```json
{
  "name": "neutral-driver",
  "dependencies": [
    { "name": "spine-toolkit", "version": ">=2.77.0 <3" }
  ]
}
```

The floor is the oldest core whose driver grammar your manifest is written against, not the core you
happen to be running. The example names the current core because that is the safe direction: a floor
set too high refuses to load and says so, while one set too low loads and is then misread — core
looks for a prefix your manifest never meant, and the user is told their MCP server is missing when
it is connected. Name an older core only if you have run that core's lint against your manifest.

The string form `["spine-toolkit"]` is not permitted: it travels through the host's install closure
but fills none of its constraint map, reading as a deliberate absence of any constraint while
providing none.

## Conformance

```bash
scripts/lint-driver-manifest.sh <plugin-dir>
```

checks that the required blocks are present, that one `namespace` row lists well-formed names, that
every `## Targets` row is a bare surface from core's vocabulary declared once and a row carrying `=`
is rejected as the retired grammar, that every target has a capabilities block and every
capabilities block a target, that every capability is in the vocabulary and named once, and that
`plugin.json` has a name and an object-form dependency on core.

When the manifest has a `## Daemons` block, the lint also checks that the block appears once, that it lists
at least one `process` of 12 characters or more, exactly one `ends` that is `session` or `kill`, at most
one `status` and only with `ends = session`, that no other key appears, and that a `status` run through
`npx` names the package version `.mcp.json` pins.

When the plugin ships `.mcp.json`, it also checks that every server key and its plugin form
`plugin_<plugin>_<key>` are in `namespace`, and that the package `npx` runs carries an exact version.
