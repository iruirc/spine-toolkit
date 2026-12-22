# Agent Tooling Compatibility

Use these terms when a skill needs host capabilities. They keep the toolkit
portable across Claude Code, Codex, and other agent hosts.

## Structured Questions

`structured question mechanism` means the active host's UI for asking the user
one or more bounded questions with options.

- If the host exposes a native question tool, use it.
- In Claude Code compatibility mode this may be `AskUserQuestion`; if that tool
  is lazy-loaded, discover/load it using the host's documented mechanism.
- If no structured question tool is available, ask a numbered question in plain
  text and parse the user's reply.
- Locale keys with the `auq_` prefix are historical names. They mean "question
  prompt/options" and are not tied to a specific host tool.

## Subagent Dispatch

`subagent dispatch` means the active host's mechanism for running a unit of work in a separate
agent context — the Task tool with `subagent_type=<plugin>:<agent>` in Claude Code; in another host,
per `runtimes/<runtime>.md` (the orchestrator's Runtime paragraph names `<runtime>`).

- Every `workflow-*` stage that names a role is dispatched this way, to the agent that role
  resolved to. The contract, including what to do when the host offers no such mechanism, is
  `conventions/stage-dispatch.md`.
- The model and effort a dispatch runs with come from
  `conventions/stage-dispatch.md` → Model and effort. In Claude Code the model travels as the
  dispatch's `model` parameter; the dispatch has no effort parameter. In another host, per
  `runtimes/<runtime>.md`.
- Some hosts carry a standing instruction not to spawn subagents unasked. A spine-toolkit command
  is the user asking; that skill's own text says so.

## File Access

`file-read mechanism`, `file-write mechanism`, and `file-edit mechanism` mean the
active host's approved way to read, create, or patch files.

- Follow the host's safety policy for writes and destructive operations.
- For template-based artifacts, preserve all bytes outside documented
  placeholders or insertion points.
- For Markdown artifacts parsed by the toolkit, preserve structural anchors from
  `conventions/i18n.md`.

## Plugin Roots And Templates

Two plugins ship `skills/` and `templates/`, so "the toolkit's directory" names nothing on its
own. Each root is identified by what only it carries:

- `core root` — the directory that contains `workflows/` and `skills/orchestrator/`.
- `platform root` — the directory that contains a `manifest` skill. (Not "and an `agents`
  folder": a platform that declares all nine roles absent legally ships none.)

Finding the core root, in this order:

1. The base directory of a loaded skill of the plugin, or `${CLAUDE_PLUGIN_ROOT}` where the host
   expands it.
2. In Claude Code without either: the `installPath` of the `spine-toolkit@…` entry in
   `installed_plugins.json` under `$CLAUDE_CONFIG_DIR/plugins/`, `~/.claude/plugins/` when the
   variable is unset. Of the entries under that key, take the one whose `projectPath` is nearest at
   or above the project root, else the one with `scope: user` and no `projectPath`.
3. Never a version folder under `plugins/cache/` found by listing, and never the checkout under
   `plugins/marketplaces/`: Claude Code keeps every version it has installed, and the first match is
   usually an old one. A core older than the installed one reads a newer project config wrong
   (`scripts/directions.sh` refuses to write from one). None of the above found: stop and report
   it.

A platform root is found the same way under the platform's own key.

A template belongs to exactly one plugin. Resolve it as `<root>/templates/...`, where `<root>` is
the core root for a core template and the platform root for a platform one, both found as above.

## Finding files

A file a stage needs is looked for only under the roots its brief's `Search roots:` line names —
the project root, every checkout `## Paths` lists under `External packages`, every folder it lists
under `Roots` — the core root, and the base directory of a skill you loaded. Never search from `/`,
from `~`, or from a folder above those roots. A file under none of them is missing: stop, and
report the file and the roots you searched instead of widening the search.

## Long-running commands

A command that can run longer than a minute — a build, a full test run, a UI test run — starts
through `scripts/long-run.sh start`, never in the foreground. Do not silence its output
(`-quiet`, `-q`): a quiet build is indistinguishable from a hung one. Then call `wait` until
it returns something other than `running`. On `done`, read the exit code and the tail. On
`stalled` or `timeout`, capture what shows why — the tail, the process tree, the platform's own
state — then `stop`, and report the command as hung or over budget, not as failed.
Pass `--stall` and `--max` to `wait`, exactly as your brief gives them — `start` takes neither and
exits 2 on them. Leave out `--log` and `start` picks a unique file in `$TMPDIR`; to name your logs, put them in one directory from `mktemp -d`.
`--log` is never inside the task folder — any folder with `Task.md` above it, `phase-evidence/` and `validation-evidence/`
included — or a project root: `start` writes its sidecars (`.pid`, `.start`, `.cwd`, `.exit`) beside the log, the task
folder is committed with `add -A`, and `start` exits 2 on such a `--log`. It is never a fixed path such as
`/tmp/v<task>.log` either, which another clone running the same task writes too. A log a document cites is kept with
`<core root>/scripts/evidence.sh keep <log> <evidence dir> --name <name> --match <regex of a result line> --match <regex of an error line>`:
the raw log goes to `raw/`, which git never sees, and the document names the scrubbed excerpt beside it. The evidence
dir is the folder the brief names for the stage: `phase-evidence/phase-<id>/` for a stage that implements a phase,
`validation-evidence/<timestamp>/` for Validation, `<stage in lower case>-evidence/` for every other stage. A file in `raw/`
stays on the machine and lives until the task's Done, unless `[EVIDENCE_CLEANUP]` is `keep`. The log is the one in `$TMPDIR`,
without its sidecars; each `--match` is a regex searched in every line, not a literal line.
An `evidence.sh` exit 2 whose message names `## Redact`, the project config or the task folder is a configuration
error: the step fails with that message; it is not an older core.
The document quotes its result line from the excerpt and never names the path in `$TMPDIR`;
a document never names the raw copy of a log in `raw/`. A screenshot is saved into the folder
`evidence.sh raw <evidence dir>` prints, `<evidence dir>/raw/`, which it makes with the `.gitignore` that keeps git
from seeing it — never into a `raw/` made by hand, which git sees until a `keep` runs there — and kept with
`evidence.sh keep-image <evidence dir>/raw/<image> <evidence dir>` only after you looked at it and saw no
credentials, tokens, keys or personal data; a screenshot that was not kept is named by its `raw/` path. One job at a time per folder: `start` refuses while a job it started from the same folder still runs, because two builds sharing derived data corrupt each other — wait for the first. Start a job that builds nothing — a log stream, an emulator, a server — with `--parallel`: it neither waits nor blocks a build. Give each `wait` call a tool timeout
above its `--for`, or pass a `--for` your tool's limit allows. `start` also records the job
for the orchestrator, which shows the user every job still running after the stage: `stop` what
you started. `stop` exits 2 and says so when the host refuses the signal — a sandbox looking at a
command started outside it; run it again where the command was started (`runtimes/<runtime>.md`).

Never wait on a running job with a bare `sleep`: it waits its whole length even when the job has
already finished, and on a host that delivers completion notifications between tool calls it
hides that notification too. Wait with `long-run.sh wait`, which returns when the job exits, or —
where the host wakes the session on a background job's exit — end the turn and act on the
notification. The plugin's `hooks/long-sleep-guard` refuses a foreground `sleep` over 60 s;
`SPINE_SLEEP_LIMIT`, in seconds, raises the limit.
