# Runtime: Codex CLI

This file maps the Claude Code tools spine-toolkit's skills name to Codex CLI (checked on 0.163.0).
The orchestrator and setup send you here from their Runtime paragraphs; every skill they load names the same
tools, so read this file once, before anything else, and apply it to all of them. The methodology
does not change: the same stages, the same artifacts, the same contract — only the tool that
carries each step.

`<runtime>` is `codex-cli`. Settings resolve with `--runtime codex-cli`, which selects
`runtimes/codex-cli.json`: a model name is passed to Codex as written, except the Claude Code names
`opus`, `sonnet`, `haiku`, `fable` and any full Claude id (`claude-sonnet-4-6`), which read as
`session`; every role defaults to `session`. The value `fast` is a tier, not a model: it resolves through
the project config's `[MODEL_TIERS]` line `fast@codex-cli: <model>`, and with no such line it reads as `session`
(`docs/configuration.md`).

## Tools

| A skill says | In Codex CLI |
|---|---|
| invoke / load a skill (`spine-toolkit:workflow-*`, `<platform>:manifest`, `<driver>:manifest`, `<platform>:*-setup`, `spine-toolkit:stack-detect`) through the `Skill` tool | Read its `SKILL.md` — `<core root>/skills/<name>/SKILL.md` for a `spine-toolkit:` skill, `<plugin root>/skills/<name>/SKILL.md` for a platform's or a driver's, the plugin root being `${CODEX_HOME:-~/.codex}/plugins/cache/<marketplace>/<plugin>/<version>/`; a plugin with no such folder is not installed — and follow it in this context. Skills the orchestrator drives are hidden from Codex's own skill list on purpose; they are still files you read. A line of a skill's `## References` that names `references/<file>.md` is `<file>.md` in that skill's own `references/` folder: when the line's condition holds, read it the same way. The `args` a skill would receive are the contract as text: keep the `key=value` lines in your context and treat them as that skill's input. |
| dispatch a stage to the agent its role resolved to (Task tool, `subagent_type=<plugin>:<agent>`) | `collaboration.spawn_agent` with `fork_turns: "none"`, `task_name: "<stage>_<task id>"` in lowercase letters, digits and underscores (`research_509`), and `message` = the stage brief `conventions/stage-dispatch.md` defines, opened by one line: ``Your role instructions are the body of `<platform root>/agents/<agent>.md` after its frontmatter; read that file first and follow it.`` — `<agent>` being the part of the resolved name after `<plugin>:`. Then `collaboration.wait_agent` with `timeout_ms: 3600000`, again after every update, until the agent has finished. Its final message is the stage report. In a task id every character outside `[a-z0-9_]` becomes `_`: step `540/1.step` researches as `research_540_1_step`. A panel stage (BUG's Diagnose, TEST's Analyze) names each lens `task_name: "<stage>_<lens>_<task id>"` — `diagnose_diagnostics_540`, `diagnose_security_540`, `analyze_architect_541`, `analyze_tester_541` — and BUG's synthesis `"<stage>_synthesis_<task id>"`; for a panel in parallel, spawn every lens first, then `collaboration.wait_agent` on each until it has finished. An agent that asked to leave the sandbox is waiting for the user, and from outside it looks idle: keep waiting — never interrupt it, never send it a status request, and never run its commands yourself. A stage's builds and tests run only in its own agent. |
| the dispatch's model and effort (`conventions/stage-dispatch.md` → Model and effort) | `session` → pass neither. Any other value → `model` and `reasoning_effort` on `spawn_agent` (Codex accepts them only with `fork_turns: "none"`, which every dispatch here uses). Unlike Claude Code, effort can be passed, so the "every stage runs at the session's effort" note does not apply. |
| `AskUserQuestion` / AUQ / structured question mechanism | The question is the locale key's text in full, its placeholders filled — never shortened or paraphrased, and with nothing added about where it comes from; the options are exactly the locale's — its option keys — in its order: never add, drop, rename, merge or reorder one, and never offer an alternative of your own in place of one. A FAILED validation still asks `stage_done_prompt` with its own options; a Review that is not `APPROVED` asks the window Gating gives it; a setup menu keeps its order. `functions.request_user_input` when its description says it is available in Default mode (the user enabled `default_mode_request_user_input`) — the CLI shows it as a menu. Whenever it is available, every question goes through it: one to three questions per call, each with every option the locale key has, in its order — the tool's "2-3 choices" is advice Codex does not check, and the menu draws four. Codex adds the free-form answer itself, so leave out an "Other" option. Only these cases go to a plain message instead — its description names only Plan mode, a call fails with `request_user_input is unavailable in Default mode`, or the menu came back empty (below): the question, then numbered options — the same ones, numbered from 1 in the same order — and one line saying the user may answer with its number or in their own words. Then end your turn and do nothing else until the answer comes. Every question a spine-toolkit skill asks — the manual-mode confirmations included — is a choice the methodology requires, not a permission request. Do not use `functions.request_user_input_async`: the CLI shows its options as an unnumbered list. In Default mode Codex gives the menu a timer: after two minutes without a key press it returns an empty answer. An empty answer is no answer — choose nothing and do nothing; ask the same question again as numbered text and end your turn, which waits without a timer. Under `questions_dialog = discuss` the messages of **The discussion** in `skills/orchestrator/SKILL.md` are plain text by design, not the fallback for a missing menu: `request_user_input` is not called for them, and the turn ends after each message to wait for the typed reply. Under `questions_dialog = explain` the message of **The discussion** before each item's window is plain text as well, and the window after it goes through the `request_user_input` menu by the rules above, with its fallback, in the same turn. The `multiSelect` window of **Stage leftovers** in `skills/orchestrator/SKILL.md` — `leftovers_prompt` followed by `leftovers_prompt_several`, offered when two actions or more are — never goes through the menu, which takes one answer: besides the cases above, it always goes to the plain message, its options numbered the same way, and an answer that names several numbers, `1 3`, checks each of them, read by the rules of that window. A leftovers window with one action goes through the menu as any other. Setup's `auq_permissions_blocked` always goes to the plain message too: it asks the user to type `/permissions`, which an open menu does not let them do. |
| the installed skills named `manifest` (setup's Platform Discovery) | Codex keeps every platform's manifest out of its skill list, so the list never shows one. List the files `${CODEX_HOME:-~/.codex}/plugins/cache/<marketplace>/<plugin>/<version>/skills/manifest/SKILL.md` instead: a file with a `## Roles` table is a platform's manifest — a driver ships a `manifest` skill too, without that table, and is not a platform. Each `<plugin>` found that way is one installed platform, counted once whatever its versions. |
| `Workflow` (Method A) | Absent. The orchestrator's choice already falls to Method B; `method_reason` is that the host has no `Workflow` tool. |
| an EPIC's push dispatch (`skills/workflow-epic/SKILL.md`) | Never. An EPIC always returns its steps as `pending_steps` in Codex: there is no `Skill` tool to run a nested orchestrator. Dispatch them as `skills/orchestrator/SKILL.md` dispatches `pending_steps`: in `manual` each one behind the step question `confirm_step_dispatch`, and in both modes behind the check of the epic's `Plan.md` (**Before a code stage: the answers it waits for.**), then, unless a step was postponed, the check of the step folders (`skills/orchestrator/references/epic.md` → **Before the epic closes.**) and the epic by State Detection item 4's rule. |
| the opening block (a `PreToolUse` hook) | No hook runs. The orchestrator's final report names the run: runtime `codex-cli`, Method B and why, once (see **What the user sees**). |
| `TaskStop`, the `watch` step, `agent-metrics.sh` | Do not apply: they belong to Method A or read Claude Code transcripts. |
| `scripts/long-run.sh` for a build or test that needs the simulator or a device, `scripts/stage-leftovers.sh` | By the project's rules, without escalation; with escalation only when Codex asks or refuses — see **Builds and the simulator**. |
| `git add` / `git commit` of the project's code | See **Git**. |

`<core root>` and `<platform root>` are found by content (`conventions/agent-tooling.md` → Plugin
Roots). Codex installs a plugin as a copy under `$CODEX_HOME/plugins/cache/<marketplace>/<plugin>/<version>/`;
the skill Codex loaded from there tells you the root of its own plugin.

## What the user sees

The user reads the same reports as in Claude Code, and nothing about the plumbing:

- A stage report says what the stage found or changed, its artifact and its checks — nothing else.
- Runtime `codex-cli`, Method B, and a leftovers check skipped because `ps` is refused are named
  only in the final report, once each; stale Spine permissions, in one line when the task starts.
- The resolver's stderr lines (`<source>: '<entry>' has no fast@codex-cli in [MODEL_TIERS], read as session`,
  `… is not a codex-cli model, read as session`, …) are a protocol for the orchestrator, never relayed to the
  user as they are: the user reads only the locale texts the orchestrator's table names.
- A question is the question and its options. Never paraphrase this file, a `SKILL.md`, a locale
  key or a path to a skill to the user, and never explain how the question is being asked.
- A locale text that names a command for the user to type — `/setup`, `/task-new <description>`,
  `/task-status`, `/lang <code>` — is written for Claude Code. In Codex write the skill instead:
  `$spine-toolkit:setup`, `$spine-toolkit:task-new <description>`, `$spine-toolkit:task-status`,
  `$spine-toolkit:lang <code>`. That is the one change you make to a locale text.

## Standing authorization

Codex allows spawning agents when the user or the applicable skill instructions ask for it. A
spine-toolkit skill the user invoked (`$spine-toolkit:orchestrator …`, `$spine-toolkit:setup`) is that
request for every stage of the task (`conventions/stage-dispatch.md` → Standing authorization).

## Builds and the simulator

Codex's `workspace-write` sandbox cannot reach the simulator or a device — CoreSimulator is refused
over XPC — and refuses `ps`. When `setup` wrote Spine's rules into `.codex/rules/` (`spine.rules`
and the platform's `spine-<name>.rules`), Codex runs these without a question and outside the
sandbox: `long-run.sh` and `stage-leftovers.sh`, every subcommand (`long-run.sh start -- <build>`
included), and the build and simulator commands the platform's rules name. Call them without escalation, and so that the rule can match:
- the first word is the program — the full path of the script, or the tool's name — followed by its
  arguments; the working directory is the call's parameter;
- no `bash -lc`, no `cd … &&`, no variables, redirections or `$(…)`: Codex then matches the whole
  shell line, and the rule misses;
- never inside a script or another program — an interpreter's `-c '…'` that runs the tool, a script file,
  `sh -c`, a shell loop: Codex sees only the wrapper, and the rule misses. Call each simulator or
  device command directly, one command per call; a loop too long for that runs as
  `long-run.sh start -- <interpreter> <script>`, which the rule matches.

A compiler run outside a build needs no rule and no escalation: point its module or object cache at
a writable root (`/tmp`), because the sandbox refuses the default one under the home folder. The
platform's agents name the flag.

When Codex asks or refuses inside the sandbox anyway, the rules are not there or the command did
not match: run the same command with `sandbox_permissions: "require_escalated"` and a one-line reason
in the project's language. The user approves it in their window; the request names your agent's
thread. A command that needs the simulator or a device and has no rule at all — on another
platform, whatever the sandbox refuses the same way — goes the same way.
- `long-run.sh wait` inside the sandbox, where `kill -0` is not permitted, reads a command started
  outside it as running; the exit file says when it is done.
- `long-run.sh stop` run inside the sandbox exits 2 with `stop is not permitted here`: run it again
  outside it.
- A refused escalation is the user's decision, not a failure: the step is not run, it goes to
  `ManualChecks.md`, and the stage report says why.
- MCP tools (XcodeBuildMCP, a driver) need no escalation: their servers run outside the sandbox.
- A driver's tools are named `mcp__<prefix>__<tool>` with every character of the prefix outside
  `[A-Za-z0-9_]` replaced by `_`: look `agent-device` up as `mcp__agent_device__*`, `mcp-devices` as
  `mcp__mcp_devices__*`. MCP tools are not among the tools listed to you; they are in `ALL_TOOLS` of
  the `exec` tool. Look each prefix up by name — `ALL_TOOLS.filter(t => t.name.startsWith("mcp__<prefix>__"))`
  — never by words in descriptions: a server whose descriptions lack the word is missed, and the
  driver is reported absent while its tools are there.

## Spine's Codex settings

When a task starts, the orchestrator runs `spine-permissions.sh check --runtime codex-cli` (see its **Permissions**
paragraph); each line on its output is a fact about Spine's own settings — the rules file is not
there, the question menu flag or the MCP server's approval mode is not set, a writable root is not
listed — not proof that a step will ask: the check does not see the session's approvals or the
user's own rules. A root this session can write but no `writable_roots` lists is `unlisted`: nothing
changes for this run. The check learns that by creating and removing a dotfile there, so it runs inside
the sandbox, never escalated: outside it every root would read as writable. Report them, one line each, and carry on: `setup` writes them, after the user
agrees.

## Git

In the sandbox the project's `.git` is read-only. When `setup` wrote `.codex/rules/spine.rules`,
`git add` and `git commit` run without a question and outside the sandbox — as `git add …` and
`git commit …` from the repository's own folder, without `-C`, one command per call: that is what
the rule matches. Codex matches plain words only, so set the call's working directory to the
repository instead of `cd … &&`, and pass the message as `-m '<subject>' -m '<body>'` in single
quotes — no `$(…)`, no heredoc. For the commit of a task's documents the working directory is `<task dir>`, not
the top of the repository: `.` and every exclude in its `git add` and `git commit` are relative to it. Run from
the top, `.` takes the whole repository, and an exclude misses the file it names. Without the rule, or when the
command is refused, run the same command with escalation. A task root that is a repository of its own
(`<tasks_root>` with its own `.git`) is writable: its documents commit there, inside the sandbox, even when the
project's `.gitignore` lists it. The `git -C <task dir> reset -q -- .` the orchestrator runs before it commits a
task's documents is outside the rule.
When the documents go to the project's own repository, first run
`git -C <task dir> diff --cached --ita-visible-in-index --quiet -- .`, which only reads and needs no escalation.
Exit 0 means the reset has nothing to take back: skip it. On any other exit, an unknown option included, run the
reset as written, with escalation. `task-moved.sh`, which commits the
move of a task folder, only reads when nothing moved: run it in the sandbox first, and only when it exits
with 1 or 2 because `.git` cannot be written, run the same command again with escalation and go by that second run.

## Scripts

`stage-leftovers.sh` and `long-run.sh` take the nearest `codex` process above them as the session.
They read the process table with `ps`, which Codex's `workspace-write` sandbox refuses
(`Operation not permitted`); by Spine's rules they run outside it — see **Builds and the simulator**.

## Known limits

- **Hooks need review after an update.** Codex fingerprints a plugin's hooks by the whole plugin
  (`trusted_content_hash`), so every Spine update asks to trust its hooks again, though they did not
  change. Trust them (`t`); nothing in Spine's settings avoids it.
- **A folder Codex does not trust.** Codex asks `Trust this folder?` at start only where it finds
  `.git` or `.codex`. In any other folder it has not been told to trust, a new project above all, it
  starts without a word and rejects every escalation: `you cannot ask for escalated permissions if the
  approval policy is …`. That is the session's mode, not the user's decision. `/permissions` →
  `Ask for approval` lifts it at once, in the same session. Codex also ignores `.codex/rules/` there, so
  rules already written work only after a restart and `Trust and continue`. `setup` tells the user both
  (`skills/setup/SKILL.md` → Permissions).
- **`source-command-setup` in the skill list.** Codex turns a plugin command whose body takes no
  `$ARGUMENTS` into a skill of its own; `setup` takes none, so the list shows `source-command-setup`
  beside `spine-toolkit:setup`. Both run the same skill.
- **Stage leftovers without the rules.** Called by Spine's rule, `stage-leftovers.sh` runs outside
  the sandbox and works as in Claude Code.
  `snap` exiting 2 with `ps is not permitted here` means the rule is missing or did not match:
  leftovers cannot be measured in this run — skip `snap`, `diff` and `daemons` for the rest of it and
  say so once in the final report. The two lists of the driver's sessions come from its own tool, not
  from `ps`: take them all the same. With `daemons` skipped, no stage has closed the run's own sessions:
  when the list after the last stage holds an open session named `<driver_session>` or
  `<driver_session>-<number>`, close it first, by that name, with the tool of the driver's server, and
  report it with `driver_end_failed` only when that failed.
- **Concurrency.** Codex runs at most four agents at once, the main one included. Spine dispatches
  stages one at a time, so this binds only a panel that fans out; three lenses and the main agent are
  four, which fits. Dispatch a wider panel in batches.
