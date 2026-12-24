---
name: setup
description: |
  Configures spine-toolkit in an existing project: picks the platform plugin that serves it, creates SPINE.md from the template, inserts an @./ import line into CLAUDE.md, asks where the tasks live and creates the task folders in the task root, offers the documentation registry and asks once whether to keep directions, and hands the platform half its own blocks. Migrates projects on the legacy single-file CLAUDE.md layout, on the pre-split config name, on the 1.x block format, and renames the pre-multi-runtime CLAUDE-spine-toolkit.md to SPINE.md on request.
  Use when (en): "set up spine-toolkit", "configure spine-toolkit", "install toolkit in project", "add spine-toolkit to project", "init toolkit here", "/setup"
  Use when (ru): "настрой spine-toolkit", "подключи spine-toolkit", "установи toolkit в проект", "добавь spine-toolkit к проекту", "инициализируй toolkit здесь", "/setup"
---

# Setup

Bootstraps spine-toolkit in an **already existing** project. Two-file layout:

- `SPINE.md` — toolkit-owned configuration, the *project config* (`conventions/task-settings.md` → Project config); its sections are the ones `templates/spine-md/en.md` carries. Created and updated by this skill. A project set up before the toolkit ran in more than one runtime carries the same file as `CLAUDE-spine-toolkit.md`; every reader accepts that name, and state G below renames it on request.
- `CLAUDE.md` — user-owned project instructions. Touched once to insert the `@./SPINE.md` line; otherwise unchanged.
- `AGENTS.md` — touched only when this skill runs in Codex CLI, which reads `AGENTS.md` and no `@`-import: one marked block pointing at the project config (see **AGENTS.md (Codex CLI)**).
- `.codex/rules/spine*.rules`, the project's `.codex/config.toml` and the user's Codex `config.toml` — touched only in Codex CLI, after the user agrees to it (see **Permissions**).
- `.claude/settings.local.json` — touched only in Claude Code, after the user agrees to it: the folders Spine writes outside the project (see **Permissions**).

This skill owns the config **format** and every block or field that is core's: `[LANG]`, `[WORKFLOW_MODE]`, `[PROGRESS]`, `[MANUAL_CHECKS_STYLE]`, `## Platform`, `## Agents`, and the file-level scaffolding. It owns none of the stack: `## Stack` and `## Modules` are filled by the platform half (step 5), because which axes exist and which values they take is the platform manifest's `## Axes`, not core's.

The skill creates no source files, modifies no code, and starts no workflow. Generating a project from scratch belongs to the platform plugin's `init` agent.

## Input

Normally invoked by the user with nothing. It also accepts answers a caller has already collected —
a platform's `init` agent, which asks the same stack questions before scaffolding a project, is the
case this exists for; a platform command that writes a config into a repository holding no code yet
is the other:

```
lang     = en | ru                    # skips q0
mode     = manual | auto              # skips qM
progress = quiet | normal | live      # skips qP
manual_checks_style = brief | full    # skips qMS
platform = plugin name                # skips Platform Discovery
stack    = {axis: value, …} | —       # forwarded to the platform half in step 5; — skips step 5
tasks    = create | skip              # skips step 6's folder question
work     = folder | folder-ignored | <path> | skip   # skips step 6's location question; skip writes no Work line
work_link = commit | ignore           # skips step 6's link question, after a <path>
links    = ignore | commit | skip     # skips step 6b's declare questions, one answer for every link
docs_map = create | skip              # skips step 6b's question
directions = <path> | skip            # skips step 6a's question
```

Every field is optional; an absent one means the question is asked as usual, so an empty input is
the ordinary `/setup` run. A caller that fills every field is asked nothing about the config — a
batch run relies on that; the overwrite and migration confirmations of states C, D and E, and step
6's `auq_create_work_link`, are consent, not config, and have no field. `stack` values must be spelled as the platform's `## Axes` catalog spells
them — the platform half matches them against that catalog and asks for whatever it cannot place, so
a value in the caller's own vocabulary costs one re-asked question, never a wrong config.

## Language Resolution

Special case for `setup`: the project config does not yet exist on first install (we are creating it). The skill therefore asks for the language as the very first question (q0) using keys `auq_lang_label` and `auq_lang_options`. Until that answer arrives, the q0 prompt is shown bilingually (English label / Russian label). From q0 onward, `<lang>` is the chosen value (`en` or `ru`), and every subsequent AUQ / error / report uses `locales/<lang>.md`. If q0 is skipped (text fallback, harness limitation), default to `en`.

The full resolution procedure used elsewhere — read the project config's `[LANG]` field — applies after `setup` has finished.

## Agent Tooling

**Runtime.** This skill names Claude Code tools. `<runtime>` is the host you run in: `claude-code` in Claude Code, `codex-cli` in Codex CLI. Outside Claude Code, read `<core root>/runtimes/<runtime>.md` before anything else: it maps each tool named here — the structured question, finding the installed platforms, loading `<platform>:manifest` and the platform's setup skill — to the host's own.

Use `conventions/agent-tooling.md` for host-neutral interaction and file-access
terms.

In this skill, `AUQ` means the structured question mechanism. If the active host
cannot provide a structured question tool, ask numbered options in a regular
message and parse the reply. Locale keys with the `auq_` prefix remain the
canonical prompt/option keys.

## Platform Discovery

A project names its platform outright in `## Platform`; discovery happens **once, here**, because the config that would answer the question is the file this skill is creating.

A platform plugin is one that exposes a skill named `manifest` — `<plugin>:manifest`, per `conventions/platform-contract.md`. Enumerate them from the skills available in this session; that listing is the host's own answer to "what is installed" and needs no filesystem walk. Nothing else identifies a platform: not the plugin's name, not the files in the repository.

```
platforms := installed skills named `manifest`, as their `<plugin>` prefixes
  0  → error using key `error_no_platform_installed`. Stop, no disk changes.
  1  → AUQ using key `auq_platform_confirm`, placeholder `{plugin}`
       (options: `auq_platform_confirm_options` — Yes / Cancel)
  ≥2 → AUQ using key `platform_choice_question`, options := the plugin names
```

Confirming rather than assuming on the single-platform path is deliberate: the name is written into the config and every later run resolves roles through it, so a wrong one is silent until the first dispatch.

## State Detection

The skill's behavior is determined by the project state, computed from five checks:

1. Does `CLAUDE.md` exist in the project root?
2. Does `SPINE.md` exist in the project root — and if it does, does it carry a heading from the first column of the block-to-field mapping below?
2b. Does `CLAUDE-spine-toolkit.md` — the pre-multi-runtime name of the same file — exist in the project root, and in which format (the same heading check)? (That heading is the 1.x block format, the one `scripts/resolve-settings.sh` refuses to read. Scan raw lines exactly as the resolver does, fences included — not the Parser's rule below: a file the resolver refuses must never classify as already configured, or the two readers send the user round a loop.)
3. Does a pre-split `CLAUDE-swift-toolkit.md` exist in the project root?
4. Does `CLAUDE.md` carry a `Language`, `Stack` or `Mode` heading? (That is the legacy single-file layout, where all three lived in `CLAUDE.md`.)

| State | `CLAUDE.md` | `SPINE.md` | `CLAUDE-spine-toolkit.md` | Pre-split config | Toolkit sections in `CLAUDE.md`? | Action branch |
|---|---|---|---|---|---|---|
| **A · new_install** | absent | absent | absent | absent | — | Ask q0, qM, qP, qMS. Create both files. |
| **B · existing_md** | present | absent | absent | absent | no | Ask q0, qM, qP, qMS. Backup CLAUDE.md. Insert `@import` line. Create `SPINE.md`. |
| **C · already_configured** | present | present, 2.0 fields | any | — | no | AUQ `auq_reconfigure_toolkit` first, in the config's language; q0 and the platform only after Overwrite. State C keeps the project's blocks and asks before replacing an edited Persona or Rules (step 4). Self-heal `CLAUDE.md` if `@import` is missing. |
| **D · old_format** | present | absent | absent | absent | yes | AUQ `auq_migrate_old_format`. Run the migration algorithm (see below). |
| **E · renamed_config** | present | absent | absent | present | — | AUQ `auq_migrate_config_name`. Rename the file, reconcile blocks, rewrite the `@import` line. |
| **F · old_block_format** | present | present, 1.x headings | — | — | no | Migrate the config's format without asking. Back up, rewrite, report. |
| **G · legacy_name** | any | absent | present, 2.0 fields | — | no | AUQ `auq_migrate_spine_name`. Rename to `SPINE.md` and rewrite the `@import` line, or keep the name and report. |

A `CLAUDE-spine-toolkit.md` in the 1.x block format with no `SPINE.md` is **F on that file**: the
format migration rewrites it under the name it had, and the next `/setup` run is G.
**F is decided before G, and G before C**: a configured project whose file is 1.x is not already configured, it is a
project that cannot run. All five checks are file reads, so the state is known before step 0 asks
anything — which is what lets F, G and C take the language and the platform from the file instead of asking.

### Edge sub-states

- `CLAUDE.md` has the `@./SPINE.md` import line, but `SPINE.md` is absent: route to **state A** (create the toolkit file). Do not modify `CLAUDE.md`. A `@./CLAUDE-spine-toolkit.md` line whose file is absent routes to **state A** as well, with one difference: rewrite that line to `@./SPINE.md` once `SPINE.md` is written, or `CLAUDE.md` keeps importing a file that no longer exists.
- `SPINE.md` exists but `CLAUDE.md` is absent: create a stub `CLAUDE.md` from `templates/claude-md-stub/<lang>.md`. Toolkit file untouched.
- Both `SPINE.md` and `CLAUDE-spine-toolkit.md` exist: state **C** on `SPINE.md`. The new name wins; report the stale file rather than touching it, so nothing the user may still be reading is deleted behind their back — the resolver ignores it the same way and says so on stderr.
- Both `SPINE.md` (or `CLAUDE-spine-toolkit.md`) and a pre-split `CLAUDE-swift-toolkit.md` exist: state **C** (or **G**). The newer name wins; report the stale file rather than touching it.

## Algorithm

```
0. Ask the language (q0):
   AUQ using key `auq_lang_label` with options from `auq_lang_options` (`en` / `ru`).
   Store answer as <lang>; subsequent prompts/reports use locales/<lang>.md.
   Q0 is shown bilingually. If skipped, default <lang> = `en`.
   ↓ `lang` in the input → use it, ask nothing.
   ↓ state F → the config's own language value answers it, ask nothing.
   ↓ state G → the config already carries the language; ask nothing, and write nothing to it.
   ↓ state C → the config's `[LANG]` answers it, ask nothing; a config with no `[LANG]` line
     is asked as usual. Step 4's state C branch asks again after Overwrite.

1. Resolve the platform (see Platform Discovery).
   ↓ `platform` in the input → use it, skip discovery: the caller that named one is the
     platform itself.
   ↓ state F → the config already names the platform; skip discovery.
   ↓ state G → the config already names the platform; skip discovery.
   ↓ state C → the config's `## Platform` names it; skip discovery. A block still holding
     `<platform-plugin>` is discovered as usual. Step 4's state C branch discovers again
     after Overwrite. A named platform whose root is not found (`conventions/agent-tooling.md` →
     Plugin Roots) is not installed: report `warn_config_platform_not_installed` once, and every
     later step that takes the platform runs as with none — step 6d without `--platform-root`.
   ↓ none installed → render `error_no_platform_installed`. Stop.

2. Compute state (see State Detection table).

3. Locate templates:
   a. `templates/spine-md/en.md` — toolkit file template (English-only; the
      file body is always EN regardless of `<lang>`).
   b. `templates/claude-md-stub/<lang>.md` — minimal CLAUDE.md stub (localized).
   Lookup path: `<core root>/templates/...` — both templates are core's, and the core root is
   found as `conventions/agent-tooling.md` → Plugin Roots And Templates says, never as a version
   folder of the plugin cache found by listing.
   ↓ if the template is not there → render `error_template_not_found`. Stop.

4. Branch by state:

   STATE A (new_install):
     a. Ask qM (mode) using `auq_mode_label`, qP (progress) using `auq_progress_label` and qMS
        (manual checks style) using `auq_manual_checks_style_label` — each only if the input did not
        already answer it (same rule in states B and C).
     b. Render `templates/spine-md/en.md` with the Placeholder Replacements below.
        Write to <project>/SPINE.md.
     c. **If CLAUDE.md does NOT exist**: render `templates/claude-md-stub/<lang>.md` with
        `{project_name}` derived from the project directory name. Write to <project>/CLAUDE.md.
        **If CLAUDE.md DOES exist** (the broken-state edge sub-state): SKIP this sub-step.
        Do not overwrite the user's CLAUDE.md.

   STATE B (existing_md):
     a. Ask qM, qP, qMS.
     b. Render the toolkit template. Write to <project>/SPINE.md.
     c. If the `@./SPINE.md` line already exists anywhere in the file → skip
        c and d: CLAUDE.md is neither written nor backed up. Otherwise backup CLAUDE.md →
        CLAUDE.md.bak (collision suffix: .bak.YYYYMMDD-HHMMSS).
     d. Insert `@./SPINE.md` as a new line:
        - if the first non-empty line is an H1 (`# ...`), insert immediately after it
          (with one blank line before and after).
        - otherwise, insert at the very top of the file (with one blank line after).

   STATE C (already_configured):
     a. AUQ using key `auq_reconfigure_toolkit` with options `auq_reconfigure_toolkit_options`
        (Cancel / Backup-and-overwrite / Overwrite). Cancel comes first: the first option is
        the menu's default, so Enter alone never rewrites the config, and a rerun for the
        permission settings below needs nothing else.
        - Cancel → no change to the config or CLAUDE.md; run step 6c and step 6d, then step 6e, with the
          language and platform from the config; print the line step 6e names, then stop.
        - Backup-and-overwrite or Overwrite → continue.
     b. Ask the language (q0, as in step 0) and resolve the platform (Platform Discovery) —
        each only if neither the input nor step 0 or step 1 asked it in this run. A
        reconfiguration rewrites the config from the template, so both are asked again. A stop
        here — no platform installed, a Cancel on the platform question — leaves every file
        as it was.
     c. Ask qM, qP, qMS — qMS only when the config holds no `[MANUAL_CHECKS_STYLE]` line.
        A config that holds the line keeps its value, and the rewritten file carries it over. A
        `[ARTIFACT_CHECK]` line is carried over as the two lines it now is: its value replaces the
        template's `[PLAN_CHECK]` and `[DONE_CHECK]` lines where they stand (Block-to-field mapping).
     d. Parse the old config with state F's section parser and sort its blocks; nothing is written
        yet, so a stop here still leaves every file as it was.
        - Project settings and Task defaults are written anew from the answers: q0, qM, qP and
          qMS, the lines step c carries over, and the template's value for every other field.
        - Platform, Orchestration, Stack and Modules are written anew: Platform and Orchestration
          from the template, Stack and Modules by the platform half (step 5). A row typed into
          `## Modules` by hand does not survive a reconfigure; the platform regenerates the block.
        - The project's blocks — Agents, EstimationDeltas, DeliveryMode, AILeverage, Paths — and
          any heading in neither the canonical list nor the mapping are carried verbatim,
          in place, as state F step c places them; a heading the template lacks goes right after
          the block it followed in the old file, and a block the old file lacks stays the template's.
          Setup asks nothing about them: they hold what the project wrote, `## Paths`
          above all, whose `Known failures` line is the only place the registry's path is read
          from. Two exceptions: the `Work:` line of `## Paths` is added by `work-root.sh init`
          (step 6) and the `Directions:` line by `directions.sh enable` (step 6a), each on the
          user's answer, and every other line of the block is carried verbatim. Steps 6 and 6a run
          after the config is rewritten, so each line is appended to the `## Paths` already carried.
          Of a project block, the template's note — the paragraphs from a line opening with `(` to
          a line closing with `)`, such as `## Paths`' `(optional: …)` — is replaced by the new
          template's, so a note a newer toolkit rewrote reaches a configured project; its other
          lines are the project's and are carried verbatim. A block whose own lines are the
          template's — none at all, or `manual` under DeliveryMode — is not carried and is not in
          {kept_blocks}: the new template's block stands. All of a heading outside the template is
          the project's, so a heading the template lacks is carried whole, parentheses included.
        - Persona and Rules come from the template, and the project may have edited them. Compare
          each with the same block of the template; the `Communication language:` line is left out
          of the comparison, and is always rendered with the language q0 chose, under Keep yours
          too — `/lang` changes `[LANG]` alone, so that line may disagree with the config without
          anyone having edited it. Equal, i.e. unchanged → the new template, asked nothing.
          Different → one AUQ `auq_reconfigure_template_blocks` with {blocks} = the blocks that
          differ, options `auq_reconfigure_template_blocks_options` (Keep yours / Take the
          template's); Keep yours comes first, the menu's default, and carries the block like the
          project's blocks. A block the old file lacks takes the template, asked nothing.
     e. Backup-and-overwrite → rename SPINE.md → SPINE.md.bak (timestamp on collision). Then
        render the toolkit template, put every block step d carried in its place, and write it to
        SPINE.md (overwrite). Both answers carry the same blocks; only Backup-and-overwrite
        leaves a `.bak`.
     f. Self-heal CLAUDE.md: if the `@./SPINE.md` line is missing, run the
        insertion logic from State B step (d), with backup; a `@./CLAUDE-spine-toolkit.md` line
        left behind is rewritten to `@./SPINE.md` rather than joined by a second import.

   STATE D (old_format):
     a. Run the migration parser on CLAUDE.md. Compute moved/kept/defaulted/warning section sets.
     b. Show a summary preview (sections to move, kept, defaulted, warnings, backup path).
     c. AUQ `auq_migrate_old_format` with options `auq_migrate_old_format_options`
        (Migrate-and-backup / Cancel).
        - Cancel → stop, no disk changes.
        - Migrate-and-backup → continue.
     d. Backup CLAUDE.md → CLAUDE.md.bak (timestamp on collision).
     e. Build the new SPINE.md (toolkit_sections in canonical order; missing
        sections filled from template defaults) — EXCEPT `## Platform`, which is written with
        the platform resolved in step 1 whether or not the source has a section by that name.
        Neither branch of that carries a plugin name: a legacy config normally lacks the block
        entirely, and one that has it means something else, because the pre-split stack axis
        was itself called `Platform` and held a deployment target. Filling from the template
        default, or carrying the source's section over, writes a config that passes every
        existence check and fails at the orchestrator's step 5.8.
     f. Hand `## Stack` to the platform half (step 5) — a migrated `## Stack` was written
        against an older axis catalog, exactly as in state E.
     g. Build the new CLAUDE.md (preamble [stub or preserved] + @import line + user_sections
        in original order).
     h. Atomic write: write to *.new temp files, then rename.

   STATE E (renamed_config):
     a. Show a preview: the file to rename, the blocks that will be added, and the backup path.
     b. AUQ `auq_migrate_config_name` with options `auq_migrate_config_name_options`
        (Migrate-and-backup / Cancel).
        - Cancel → stop, no disk changes.
        - Migrate-and-backup → continue.
     c. Backup CLAUDE-swift-toolkit.md → CLAUDE-swift-toolkit.md.bak (timestamp on collision).
     d. Parse it with the same parser as state D. Keep every section whose heading matches the
        canonical list; fill missing canonical sections from the template default.
     e. `## Platform` is written with the platform resolved in step 1 whether or not the source
        has a section by that name — a pre-split config normally lacks the block, and one that
        has it means something else, because the pre-split stack axis was itself called
        `Platform` and held a deployment target. Everything else the file already answers is
        kept, not re-asked.
     f. Hand `## Stack` to the platform half (step 5) for reconciliation against its current
        `## Axes` — a platform that has renamed an axis since the config was written is the case
        this exists for.
     g. Atomic write to SPINE.md; remove the old file only after the write
        succeeds. Rewrite the `@./CLAUDE-swift-toolkit.md` line in CLAUDE.md to the new name
        (backup first); if the line is absent, insert it per State B step (d).

   STATE F (old_block_format):
     a. Parse the existing config — `SPINE.md`, or `CLAUDE-spine-toolkit.md` where that is the
        file the project has — with the section parser (it already splits on `## `).
     b. Map each moved block's value(s) onto the fields, per the mapping table below. A block
        the file does not carry contributes nothing; its field is written at the absent-field
        default named under that table — not always the template's line — and listed in
        {filled_default_fields}. A 1.9.0 config, which has no Budgets, Models or Effort block
        at all, migrates exactly as a full one does.
     c. Keep verbatim, in place: the blocks that stay — Persona, Rules, Platform, Agents, Stack,
        Modules, EstimationDeltas, DeliveryMode, AILeverage, Paths, Orchestration — and any
        heading in neither the canonical list nor the mapping, a near-miss like `Validaton`
        included. The resolver trips only on the ten exact names, so keeping one costs nothing
        while dropping it loses the user's own content. All of them go in {kept_blocks}.
     d. Back up the file, write the new one atomically under the name it had — `SPINE.md`, or
        `CLAUDE-spine-toolkit.md` where that is the file the project has — and report with
        `report_block_migration`, {config_name} being that name. CLAUDE.md is untouched: its
        import line already names this file. A legacy name is state G's business on the next run.
     e. Ask nothing, and skip every step that would: step 5's platform half, step 6, step 6b.
        Every value came from the file; what the file did not answer takes the default, which is
        what a 1.x project was already running on.

   STATE G (legacy_name):
     a. AUQ `auq_migrate_spine_name` with options `auq_migrate_spine_name_options`
        (Rename / Keep the old name).
        - Keep the old name → no change to the config or CLAUDE.md; run step 6c and step 6d, then step 6e, and report
          `report_spine_name_kept`; print the line step 6e names, then stop. Every reader
          keeps accepting the file under that name.
        - Rename → continue.
     b. `mv CLAUDE-spine-toolkit.md SPINE.md`. No backup: the rename is reversible by one `mv`,
        and nothing inside the file changes except the next step.
     c. Replace the file's first line — its H1 — with the H1 of `templates/spine-md/en.md`
        (`# SPINE.md — Spine Configuration`). Every other byte stays.
     d. In CLAUDE.md, replace the `@./CLAUDE-spine-toolkit.md` line with `@./SPINE.md`. No such
        line: insert `@./SPINE.md` per State B step (d), with backup — unless the file already
        carries `@./SPINE.md`, in which case leave it alone. A CLAUDE.md that does not exist is
        created from the stub as in the edge sub-state above, whichever answer was given: with
        Keep the old name the stub imports `@./CLAUDE-spine-toolkit.md`, the file the project has.
     e. Run step 6c (**AGENTS.md (Codex CLI)**), step 6d (**Permissions**) and step 6e (**Model tiers**). Report `report_spine_name_migrated`, whose rollback hint is
        `mv SPINE.md CLAUDE-spine-toolkit.md` plus restoring the import line. Stop. Every value
        is already in the file, so steps 5, 6 and 6b have nothing to ask (step 6e may still ask about models and tiers); run `/setup` again
        (state C) to reconfigure.

5. Hand the platform its own blocks:
   The `setup` row of the platform manifest's ## Entrypoints names the skill that owns them.
   Invoke `<platform>:<that skill>` with {lang, state, config_path, stack} — `stack` being the
   input's, empty when there was none. Forwarding it is what keeps a caller that already asked
   the stack questions from having them asked again; core never reads a value in it. It asks its
   own stack questions for the axes still without a value, writes ## Stack and ## Modules into
   the config, and returns
   {stack_lines, notes} — the axis lines, and any already-rendered notes about what it
   reconciled in a migrated ## Stack.
   ↓ the row is `—`, or absent → leave ## Stack and ## Modules as the template's placeholders and
     report `stack_status_deferred`; the orchestrator's per-axis AUQ fills them later, one task
     at a time. A platform without a setup skill is a supported shape, not an error.
   ↓ the input's `stack` is `—` → do not invoke it either: same placeholders, reported as
     `stack_status_deferred_by_caller` — the caller's repository has no stack to ask about yet.
   ↓ state F → do not invoke it either: that state asks nothing, and its ## Stack already holds
     the answers.

6. Optional task folders (orthogonal to state, except F):
   ↓ state F → skip; that state asks nothing (step 4(e)).
   Setup writes the `Work:` line of `## Paths`, through `work-root.sh init` on the user's answer, and
   never a `Tasks:` line: that line is the user's to write, and every line already in `## Paths` is
   carried verbatim. Every script below runs from the project root.
   Location. Where the tasks live: run `<core root>/scripts/resolve-settings.sh tasks-layout`; it prints which
      step of the order of the task root (`conventions/task-settings.md`) chose it. Exit 2 → go on
      with Root, which reports it.
      ↓ `default` (no `Work:` or `Tasks:` line, no `Tasks` in the project root) and the input's
        `work = skip` → no question and no `work-root.sh init`; no `Work:` line is written; go on with Root.
      ↓ `default` (no `Work:` or `Tasks:` line, no `Tasks` in the project root) → AUQ using key
        `auq_work_location` with options `auq_work_location_options`, unless the input's `work`
        already answers it (`work = folder`, `work = folder-ignored`, `work = <path>`). The first answer is `folder`, a `Work` folder in the project's own git;
        the second `folder-ignored`, the same folder with `/Work` in `.gitignore`; the third a task
        repository of its own, whose path comes from the free-text AUQ `auq_work_path`, relative to the
        project root or absolute, never to the current folder. After a path,
        or `work = <path>`, AUQ using key `auq_work_link` with options `auq_work_link_options`, unless
        the input's `work_link` already answers it (`work_link = commit`, `work_link = ignore`): the first is `ignore`, the recommended one, since
        `SPINE.md` declares the link and `/setup` creates it in any clone, while a committed link records
        this disk's layout and dangles elsewhere; the second is `commit`.
        Run `<core root>/scripts/work-root.sh init <project root> folder|folder-ignored|<path> [commit|ignore]`,
        the fourth word only after a path; each line it prints goes in `{notes}`.
        ↓ `refused: <reason>` (exit 1), a path where no task repository exists among them — setup
          runs no `git init` → tasks_status = `tasks_status_work_refused` with `{reason}`; the lines it
          printed before the refusal, if any, still go in `{notes}`; skip steps 6 and 6a.
        ↓ `commit` was the answer → `report_work_link_commit` goes in `{notes}`: the link is committed
          with the config, by the user; setup makes no commit.
        ↓ `ignore` was the answer → `report_work_link_ignore` goes in `{notes}`: a new clone gets the
          link from `/setup` or from the command the toolkit prints.
      ↓ `legacy` (a `Tasks` folder or link in the project root, and neither line) → no question;
        `report_legacy_tasks_layout` goes in `{notes}`. Setup moves nothing.
      ↓ `work` or `tasks-line` → no question.
      The input's `work` and `work_link` are read only under `default`; any other answer ignores them.
   Root. Run `<core root>/scripts/resolve-settings.sh tasks-root` and take what it prints as
      `<tasks_root>`, the task root. Exit 2 → run `<core root>/scripts/work-root.sh check <project root>`:
      ↓ `missing-link` (the `Work:` line declares a link, its target exists, the link does not) →
        AUQ using key `auq_create_work_link` with options `auq_create_work_link_options`, {target} =
        the target the line declares.
        ↓ Yes → `<core root>/scripts/work-root.sh link <project root>`.
          ↓ `refused: <reason>` (exit 1) → tasks_status = `tasks_status_work_link_broken` with
            `{reason}` = what follows `refused: `; nothing else is created; skip steps 6 and 6a.
          ↓ otherwise its line goes in `{notes}`; run `tasks-root` again: exit 0 → go on with
            Folders; exit 2 → the "anything else" branch below.
        ↓ No → tasks_status = `tasks_status_work_link_missing`; nothing is created; skip steps 6 and 6a.
      ↓ `missing-target`, `not-a-link` or `wrong-target` → tasks_status = `tasks_status_work_link_broken`
        with `{reason}` = the message of `tasks-root`; nothing on disk is touched; skip steps 6 and 6a.
      ↓ anything else (no project config, a refused `Tasks:` or `Work:` line) → print the message
        of `tasks-root`; tasks_status = `tasks_status_skipped`; skip this step.
   Folders.
   If <tasks_root> does not exist:
     AUQ using key `auq_create_tasks_structure` with options `auq_create_tasks_structure_options`, unless the input's `tasks` already answers it.
     ↓ Yes, or `tasks = create` → mkdir -p <tasks_root>/{TODO,ACTIVE,DONE,BACKLOG,RESEARCH,CHECK,UNABLE_FIX};
       .gitkeep in each; tasks_status = `tasks_status_created`. When the root lies in a task repository
       behind the `Work` link (`work-root.sh check` prints `ok` and <tasks_root> lies under `Work`), `report_tasks_commit_in_repo` with
       {tasks_root} goes in `{notes}`: the folders are committed there, not in the project.
     ↓ No, or `tasks = skip` → skip; tasks_status = `tasks_status_skipped`.
   If <tasks_root> exists (folder, symlink, or file) → tasks_status = `tasks_status_already_existed`
   (existing layouts, including manual symlinks, are NEVER overwritten).

6a. Optional directions (orthogonal to state, except F and G):
   ↓ state F → skip; that state asks nothing (step 4(e)).
   ↓ state G → skip; every value is already in the file (step 4 G(e)).
   ↓ step 6 stopped on the `Work` root (skip steps 6 and 6a) → skip: the directions would lie under
     the same root, and `enable` refuses there.
   The mechanics are `<core root>/scripts/directions.sh enable <project root> [<path>]` (`conventions/directions.md` →
   Turning directions on); setup writes nothing in `## Paths` itself, and it runs after the config
   exists, in a state C reconfigure after the config was rewritten.
   ↓ the config holds a `Directions:` line in `## Paths` → no question: run `<core root>/scripts/directions.sh enable <project root>`
     (it creates the folder when it is missing and changes nothing when it is there);
     directions_status = `directions_status_already_on`. The script's output lines go in `{notes}`.
   Otherwise, AUQ using key `auq_enable_directions` with options `auq_enable_directions_options`, unless the input's `directions` already answers it.
   **Options.** The labels of the question are those of `auq_enable_directions_options`, in order:
   the first is yes, in the default folder, shown by filling `{folder}` of the label with that folder: `directions` beside the task root, `/Work/directions` in a new project and `<Work>/directions` under a `Work:` line, or `/Directions` where the task root is the project's `Tasks`, as `enable` decides; the second is no. A custom path comes through the free-text
   "Other" answer. Setup's other questions keep their own layouts; these two keys' text is the one
   `direction-new` shows, byte for byte.
     ↓ Yes, or `directions = <path>` → `<core root>/scripts/directions.sh enable <project root> [<path>]`: no `<path>` after the
       first option, the path of the "Other" answer or of `directions = <path>` otherwise;
       directions_status = `directions_status_created`; each line the script prints goes in `{notes}`.
     ↓ No, or `directions = skip` → skip; directions_status = `directions_status_skipped`, which
       names `/direction-new` as the way to turn directions on later.
   ↓ `enable` refuses (`refused: <reason>`, exit 1, or exit 2 from a core older than the installed one) → the reason goes in `{notes}`,
     directions_status = `directions_status_refused` with `{reason}`; a refusal changes nothing on
     disk, and setup continues with the next step.

6b. Links and the optional documentation registry (orthogonal to state, except F):
   ↓ state F → skip; that state asks nothing (step 4(e)).
   Links. Every script below runs from the project root.
      Declared. Run `<core root>/scripts/links.sh check <project root>`; it prints `<path> <kind|ok>` per
      `- Link:` line of `## Paths`. Exit 2 (no config, or a refused `Link:` line) → its message goes in
      `{notes}`; skip Declared and Undeclared, and skip the Registry rule below: its question is not asked,
      nothing is created and docs_map_status = `docs_map_status_skipped`. A mistyped link line never leads
      setup to create a template file where a link belongs.
      ↓ `missing-link` (the line declares a link, its target exists, the link does not) → AUQ using key
        `auq_create_link` with options `auq_create_link_options`, {path} and {target} = those the line
        declares. This is consent, not config, and has no input field.
        ↓ Yes → `<core root>/scripts/links.sh link <project root> <path>`; the line it prints goes in
          `{notes}`.
          ↓ `refused: <reason>` (exit 1) → the refusal goes in `{notes}`; nothing else is created.
        ↓ No → nothing is created; `report_link_broken` with {path} and {kind} goes in `{notes}`.
      ↓ `missing-target` → `report_link_broken` with {path} and {kind} goes in `{notes}`; nothing on disk
        is touched.
      ↓ `not-a-link` or `wrong-target` → `report_link_broken` with {path} and {kind} goes in `{notes}`,
        then run `<core root>/scripts/links.sh link <project root> <path>`: it refuses
        (`refused: <reason>`, exit 1) and changes nothing, and the refusal, which names what to do, goes
        in `{notes}` after it.
      ↓ `ok` → no question.
      Undeclared. Run `<core root>/scripts/links.sh scan <project root>`; it prints `<path> -> <readlink>
      tracked|untracked` per link the registry reads through that `## Paths` does not declare. For each
      line, AUQ using key `auq_declare_link` with options `auq_declare_link_options`, {path} and
      {target} = the path and the readlink of the line, unless the input's `links` already answers it
      (`links = ignore`, `links = commit`, `links = skip`), one answer for every line. The options, in order:
      declare and stop tracking it in git (the recommended one), declare and keep it in git, do not declare.
        ↓ the first, or `links = ignore` → `<core root>/scripts/links.sh declare <project root> <path> ignore`.
        ↓ the second, or `links = commit` → `<core root>/scripts/links.sh declare <project root> <path> commit`.
        ↓ the third, or `links = skip` → nothing is written.
        ↓ after a declare: each line it prints goes in `{notes}`, then `report_link_declared` with {path};
          `refused: <reason>` (exit 1) → the reason goes in `{notes}`, nothing changes and
          `report_link_declared` is not added.
      An `untracked` line asks the same question: for it `ignore` only adds the `.gitignore` entry when
      it is missing.
   Registry. If the `[DOCS_MAP]` path lies under a declared link, the `auq_create_docs_map` question is
   never asked, whatever the state of the link: a missing link is mended in Declared, above, and the
   registry lives in the target. The status follows the file, checked after Declared:
   ↓ the registry exists → docs_map_status = `docs_map_status_already_existed`.
   ↓ it does not (the link is missing or its target holds no registry) → docs_map_status =
     `docs_map_status_skipped`; nothing is created.
   Otherwise:
   If the registry named by [DOCS_MAP] does not exist:
     AUQ using key `auq_create_docs_map` with options `auq_create_docs_map_options`, unless the input's `docs_map` already answers it.
     ↓ Yes, or `docs_map = create` → copy templates/docs-map/DocsMap.md to that path;
       docs_map_status = `docs_map_status_created`.
     ↓ No, or `docs_map = skip` → skip; docs_map_status = `docs_map_status_skipped`.
   If it exists → docs_map_status = `docs_map_status_already_existed` (never overwritten).
   Declaring what a project's documentation is stays the project's own work: the template ships
   two examples to delete, not a guess at this project's components.

6c. AGENTS.md, in Codex CLI only — see **AGENTS.md (Codex CLI)** below. Runs in every state,
   state F included: it asks nothing.

6d. Permissions, in both runtimes — see **Permissions** below. Runs after
   6c in every state but state F, which asks nothing: there it is left for the next run of `/setup`.
   It asks only when a setting is missing or stale.

6e. Model tiers — see **Model tiers** below. Runs after 6d, in every state but F, on the config
   this run wrote or found, in both runtimes. It asks before it changes anything, and only when
   the config needs a tier.
   ↓ state F → skip; that state asks nothing (step 4(e)).

7. Render the report:
   - States A/B/C/E → key `setup_done` with placeholders {platform}, {stack}, {mode},
     {progress}, {lang}, {tasks_status}, {docs_map_status}, {directions_status}, {notes}.
     State C adds `report_reconfigure_kept_blocks` with {kept_blocks} — the blocks step 4(d)
     carried, which leaves out a project block holding only the template's lines, Persona and
     Rules included when kept — on a line of its own after `setup_done`;
     with nothing carried there is no such line.
   - State D → key `report_migration_success` with placeholders {moved_sections},
     {kept_sections}, {filled_default_sections}, {filled_default_fields}, {warnings},
     {backup_path}, {notes}.
   - State F → key `report_block_migration` with placeholders {moved_fields},
     {filled_default_fields}, {kept_blocks}, {backup_path}, {config_name}.
   - State G → key `report_spine_name_migrated` after a rename, `report_spine_name_kept` after
     Keep; neither takes a placeholder.
   States D, E and F add one more line, on a line of its own right after that report: when the
   existing project config holds `[WALKTHROUGH_CHECK] = [off]` (read from the source the state
   parsed), `report_walkthrough_check_off`.
   The migration never writes `off` itself: a field the source did not answer is written at the
   template default `auto`, so the line appears only for a project that chose `off` on its own.
   Then, when step 6c changed or found `AGENTS.md`, the line it names, on a line of its own;
   then each line step 6d names, on a line of its own; then, when step 6e names a line,
   `report_models_migrated`, `report_models_migrated_keys_only`, `report_models_tier_added` or
   `report_models_not_written` (whichever step 6e names) on a line of its own. A path that stops
   before this step — Cancel in state C, Keep the old name in state G — prints that 6e line itself
   before it stops, so a change 6e made is never left unreported.
   {notes} is the platform half's returned notes, one per line, already rendered in <lang>;
   empty when it reconciled nothing. It is the only place those lines surface, so a rewrite
   the platform performed silently would be a rewrite the user never sees.
```

One report, rendered here: the platform half is a delegate, not a second entry point, so its
returned axis lines fill `{stack}` rather than printing a report of their own.

## AGENTS.md (Codex CLI)

Codex CLI reads `AGENTS.md`, not `CLAUDE.md`, and expands no `@./` import, so the project config
reaches it through a sentence. Which runtime you are in is this skill's Runtime paragraph
(**Agent Tooling**).

- In Claude Code: nothing — `AGENTS.md` is neither read nor written.
- In Codex CLI (`codex-cli`), after the state's branch wrote or kept the config:
  - `AGENTS.md` absent → create it from `templates/agents-md-stub/<lang>.md`; report
    `report_agents_md_created`.
  - present without the line `<!-- spine: project config -->` → back it up to `AGENTS.md.bak`
    (`.bak.YYYYMMDD-HHMMSS` on collision), then append the stub's block — the marker and the
    sentence, without the stub's H1 — after one blank line at the end; report
    `report_agents_md_appended` with {backup_path}.
  - present with that line, and the sentence under it names the config file the project has →
    leave it untouched, no backup; report `report_agents_md_kept`.
  - present with that line, but the sentence under it names a different config file (an earlier
    run kept `CLAUDE-spine-toolkit.md`, this one renamed it) → back it up as above, replace that
    file name in the sentence under the marker and nothing else; report
    `report_agents_md_updated` with {backup_path}.
- The block names the config file the project has after this run: `SPINE.md`, or
  `CLAUDE-spine-toolkit.md` when state G kept the old name — then write that name in place of
  `SPINE.md` in the block.

The template resolves like every other (`conventions/agent-tooling.md` → Plugin Roots). Nothing else
of `CLAUDE.md` is copied into `AGENTS.md`; `.codex/` belongs to **Permissions**.

## Permissions

Spine's stages commit, build, run tests and write to folders outside the project, and a runtime that
has not been told they may stops to ask before each of them. Spine's settings take that away; they
widen what runs without the user, so they are the user's to give, and this step writes nothing the
user has not agreed to. Codex CLI keeps them in `.codex/rules/`, the project's `.codex/config.toml` and
the user's Codex `config.toml`; Claude Code in `permissions.additionalDirectories` of the project's
`.claude/settings.local.json`. Which runtime you are in is this skill's Runtime paragraph
(**Agent Tooling**): `<runtime>` is `claude-code` or `codex-cli`.

Run `<core root>/scripts/spine-permissions.sh check --runtime <runtime> --project <project root>
--platform-root <platform root> --config-home <config home>`. `<platform root>` is the root of the
platform the project config names, found by content (`conventions/agent-tooling.md` → Plugin Roots);
with no platform, leave the flag out. `<config home>` is `${CODEX_HOME:-~/.codex}` in `codex-cli` and
`~/.claude` in `claude-code`, written out as the real path.

- In Codex CLI, `check` runs inside the sandbox, not escalated: it reads the session's own write
  access. `{config_path}` below is the `config.toml` of `<config home>`. {host} = `Codex`,
  {how} = `perm_how_codex`, {when} = `perm_when_codex`, {setting} = `perm_setting_codex`. `apply`
  runs with `sandbox_permissions: "require_escalated"`: `.codex/` is protected like `.git`, and
  `{config_path}` lies outside the project, so it takes one approval for every file — the user's, or
  Codex's automatic review where the session has it on. Codex reads rules and its config when a
  session starts, so what was written applies after a restart with `codex app-server daemon restart`,
  and only from a folder it trusts: the first start after `.codex/` appears asks about that.
  `perm_when_codex` names both. This skill does not commit `.codex/`: whether it goes into the
  repository is the user's call.
- In Claude Code, `check` and `apply` are ordinary Bash calls, nothing escalated: `apply` writes only
  `.claude/settings.local.json`, the project's local settings. When `apply` warns on stderr that git
  does not ignore that file, the write still happened: report `report_permissions_not_ignored` with
  {path} = `.claude/settings.local.json`, on a line of its own after `report_permissions_written`.
  {host} = `Claude Code`, {how} = `perm_how_claude_code`, {when} = `perm_when_claude_code`,
  {setting} = `perm_setting_claude_code`. Claude Code reads its settings when a session starts, so a
  folder written there applies from the next session; `/add-dir <path>` adds it to this one, which
  `perm_when_claude_code` says; the `<path>` there stays as written, and the user types one of the
  folders just listed in its place.

**A session that cannot ask (Codex CLI).** In a folder that is not trusted and holds neither `.git`
nor `.codex`, Codex starts without a word under an approval policy that rejects `require_escalated`
instead of asking, so `apply` cannot succeed, whatever the user answers. Your own permission
instructions say so before you ask: they list `sandbox_approval` among the categories that are
automatically rejected, or name the approval policy `never`. Take the newest ones: the user can change
the mode in the middle of a session. Do not probe with an escalated command, and do not guess from the
folder.

- They say so → AUQ `auq_permissions_blocked` with options `auq_permissions_blocked_options`, in
  place of `auq_permissions`; {items} is the same list, and with one item the second option is left
  out the same way. It is asked as plain text, because the user types `/permissions` before answering.
  - First and second option → as the first and second option of `auq_permissions` below. When your
    newest instructions still say so, the mode was not switched: skip `apply` and report
    `report_permissions_refused`, {error} being that the session still rejects the request.
  - Third option → write nothing; report `report_permissions_declined_blocked` in full: it is the only
    place the user learns that Codex will refuse Spine's commits and builds, not ask about them.
- They do not → `auq_permissions`, as below.
- `apply` refused by Codex itself, after either question — `you cannot ask for escalated permissions`,
  or a rejection by its automatic review → report `report_permissions_refused` with {error} = Codex's
  reason in one line, never `report_permissions_written`; do not try again in this run, and carry on
  with the next step. A user who answered No to Codex's own request made a choice: report
  `report_permissions_declined`.

What `check` exits with:

- Exit 0 → every setting is in place: no question, no report line.
- Exit 2 → report `report_permissions_error` with {error} = what it printed, and carry on.
- Exit 1 → it printed one item per line. In Codex CLI, first see whether this session can write them
  at all (**A session that cannot ask** above); when it cannot, that question replaces this one.
  AUQ `auq_permissions` with options `auq_permissions_options`; {items} is one line per item, each in
  the key its kind maps to. The runtime column says which runtime's `check` prints the item:

  | item | runtime | key | placeholders |
  |---|---|---|---|
  | `rules spine.rules missing` / `outdated` | `codex-cli` | `codex_item_rules_core` | — |
  | `rules spine-<name>.rules missing` / `outdated` | `codex-cli` | `codex_item_rules_platform` | {file} = `spine-<name>.rules` |
  | `menu off` | `codex-cli` | `codex_item_menu` | {config_path} |
  | `mcp <server> prompts` | `codex-cli` | `codex_item_mcp` | {server}, {config_path} |
  | `root <path> missing` | `claude-code`, `codex-cli` | `perm_item_root_missing` | {path}, {setting} |
  | `root <path> unlisted` | `codex-cli` | `codex_item_root_unlisted` | {path} |
  | `root <path> stale` | `codex-cli` | `codex_item_root_stale` | {path} |

  When `check` printed one item, the second option is not offered: the question carries the first
  and the third of `auq_permissions_options` only.
  - First option (apply all) → `spine-permissions.sh apply` with the same flags and every item
    `check` printed, each as one quoted argument, run as the runtime's note above says. Report
    `report_permissions_written`.
  - Second option (one by one) → for each item, AUQ `auq_permission_item` with {item} = its line
    from the table and options `auq_permission_item_options`; then one `apply`, run as the runtime's
    note above says, with the items the user chose to write. None chosen → as the third option.
  - Third option → write nothing; report `report_permissions_declined`.

The orchestrator runs the same `check` when a task starts and points the user back here when it
prints anything.

## Model tiers

Step 6e. `[MODELS]` names what runs each role, and since the `fast` tier a role can say `fast` instead
of a Claude model, with the model for `fast` named per runtime in `[MODEL_TIERS]`
(`conventions/task-settings.md` → Fields, `model_tiers`). A project written before that names
`sonnet` outright, which Codex cannot run, and a project created in Codex has no model for `fast`
there. This step offers both fixes; the file is edited by `<core root>/scripts/model-tiers.sh`, never
by hand. Which runtime you are in is this skill's Runtime paragraph (**Agent Tooling**); the config
is the file this run wrote, or found.

State F skips it (step 6e). Every other state runs it, including a Cancel in state C and Keep the
old name in state G.

1. Read the config's `[MODEL_TIERS]` line (none → empty) and keep it as the before-state. Run
   `<core root>/scripts/model-tiers.sh check <config> --runtime <runtime>`. It exits 0 and prints,
   each line only when true and in this order: `sonnet <key>[,<key>…]` — the `[MODELS]` keys whose
   value is `sonnet` — and `tier-missing fast@<runtime>`, only when `[MODELS]` has
   at least one `fast` entry and `[MODEL_TIERS]` has no line for the runtime: a tier no key uses
   needs no model. Any other exit → say nothing, change nothing, carry on: this step is an offer, never a gate.
2. A `sonnet …` line → AUQ `auq_models_migrate` with {keys} = the keys it printed, comma-separated,
   options `auq_models_migrate_options` (Yes / No). Yes → `<core root>/scripts/model-tiers.sh apply
   <config> --migrate`; it turns those entries into `fast` and ensures `fast@claude-code: sonnet`.
   No → write nothing. Call `apply --migrate` only after a Yes: it also ensures
   `fast@claude-code: sonnet`. After a Yes that succeeded, run `check` again and take its
   `tier-missing` line for step 3: the keys just moved to `fast` count now.
3. A `tier-missing fast@<runtime>` line:
   - In Codex CLI (`tier-missing fast@codex-cli`), whatever the state and whatever step 2 was
     answered, so a rerun that cancelled, a project that was migrated earlier and a config made by
     states D and E are all covered → AUQ `auq_models_codex_tier`, options
     `auq_models_codex_tier_options`. The question names no model: Spine cannot know what the
     account offers, and the answer is the user's own words.
     - A reply that is one model name, as `[A-Za-z0-9][A-Za-z0-9._:/+-]*` allows it →
       `<core root>/scripts/model-tiers.sh apply <config> --set fast@codex-cli=<model>`. It adds the
       entry when absent and never overwrites one.
     - A reply that is not one such token (spaces, a list, a sentence) → ask the same question again;
       never pass it to `apply`.
     - The first option, keep the session's model →
       `<core root>/scripts/model-tiers.sh apply <config> --set fast@codex-cli=session`. The line says
       the tier runs on the session's model, the settings column shows `fast → session`, and `check`
       stops asking: the answer was a choice, and a rerun of setup does not repeat the question.
     - The second option alone, with no name → ask the same question again, the name to come as the
       user's own words.
   - In Claude Code (`tier-missing fast@claude-code`: `fast` roles and no line for it) → nothing is
     asked in Claude Code: the role runs on the session's model, and the settings column shows the key
     as `fast → session, no fast@claude-code`. A Yes in step 2 adds the line through `--migrate`. A new
     project's config already holds `fast@claude-code: sonnet`, so `check` prints nothing for it.
   Any `apply` in steps 2 and 3 that exits 2 → report nothing about it, carry on as if that answer
   had not been given. One that exits 1 could not read or write the config, which that apply left as
   it was → step 4 names `report_models_not_written` for it; carry on with the rest of setup, never
   stop on it.
4. Read the `[MODEL_TIERS]` line again. {tiers} = the entries it holds now that the before-state of
   step 1 did not, as written and comma-separated; it may be empty. In step 7:
   - step 2 answered Yes and its `apply --migrate` succeeded → always `report_models_migrated`, even
     when {tiers} is empty: {keys} = the keys step 2 migrated, comma-separated, and {tiers}. With
     {tiers} empty (`fast@claude-code` was already there and no Codex line was added) →
     `report_models_migrated_keys_only` with {keys} instead;
   - otherwise {tiers} not empty → `report_models_tier_added` with {tiers};
   - otherwise nothing changed → no report line.
   And when an `apply` in steps 2 or 3 exited 1, `report_models_not_written` on a line of its own
   after the line above (or alone): {config} = the config's path, {reason} = that apply's stderr line
   without the leading `model-tiers: `.

Nothing else of the config is touched, and an existing `[MODEL_TIERS]` entry is never overwritten:
a project that chose its model keeps it.

## Migration Algorithm (states D, E and F)

### Parser

Splits the source file into a sequence of `[(heading, body), ...]` plus a `preamble` string.

Rules:
- Section boundary = a line that starts with the literal `## ` (h2). H1, h3+, indented `##` are NOT boundaries.
- A `## ` line inside a fenced code block (` ``` `) is NOT a boundary. The parser tracks fenced state.
- The `preamble` is everything before the first valid `## ` line (may be empty).
- A section body includes all lines until the next `## ` boundary (exclusive) or EOF.

### Section classification

Canonical toolkit headings = the `## ` headings of `templates/spine-md/en.md`, read from that file in the order it has them. Match case-insensitively and **exactly**, not by prefix.

Read the list rather than restating it here: a second copy falls behind the day the toolkit adds a section, and a section missing from the copy is silently never migrated into an existing project.

- `toolkit_sections` = sections whose heading matches the canonical list.
- `moved_blocks` = sections whose heading is in the first column of the mapping below. Their values
  become fields and the heading itself does not survive.
- `user_sections` = everything else, in original order.
- `unknown_warnings` = headings that look toolkit-like but don't match exactly (e.g. `Stacks`, `Mode (custom)`). Kept in `user_sections`. Surfaced in the report.

The canonical list and the mapping are one piece of knowledge read in two halves — what a toolkit
config holds that stays a block, and what it holds that became a field. A heading in neither is the
project's own. Neither half may be restated where the other is read: a heading missing from both
classifies as a user section, and the project's own value for it is dropped.

Exact match only — no prefix-matching. `## Stack Cookbook` is NOT classified as `Stack`.

### Block-to-field mapping

What a 1.x config's ten blocks become. Read by every migrating state: D and E find them in a legacy
or pre-split source, F finds them in a config that is otherwise current.

| Old block | Old key | New field | Value's shape in the old file |
|---|---|---|---|
| `Language` | — | `[LANG]` | the block's first value line |
| `Mode` | — | `[WORKFLOW_MODE]` | the block's first value line |
| `Progress` | — | `[PROGRESS]` | the block's first value line that is not `<key>: <value>` |
| `Progress` | `settings` | `[SETTINGS_REPORT]` | `settings: <value>` |
| `Scale` | — | `[SCALE]` | the block's first value line |
| `Reporting` | `walkthrough` | `[WALKTHROUGH]` | `walkthrough: <value>` |
| `Validation` | `drive_app` | `[DRIVE_APP]` | `drive_app: <value>`; spelled `mobile_mcp: <value>` before the rename, and that value is carried over, not dropped |
| `Validation` | `manual_checks` | `[MANUAL_CHECKS]` | `manual_checks: <value>` |
| `Validation` | `driver` | `[DRIVER]` | `driver: <value>` |
| `Validation` | `phase_verification` | `[PHASE_VERIFICATION]` | `phase_verification: <value>` |
| `Docs` | `enabled` | `[DOCS]` | `enabled: <value>` |
| `Docs` | `map` | `[DOCS_MAP]` | `map: <value>` |
| `Docs` | `strictness` | `[DOCS_STRICTNESS]` | `strictness: <value>` |
| `Docs` | `freshness` | `[DOCS_FRESHNESS]` | `freshness: <value>` |
| `Budgets` | every line | `[BUDGETS]` | one `<key>: <n>` line per entry → one comma-separated list, copied as written; `resolve-settings.sh` reports a line-ceiling entry as no longer read |
| `Models` | every line | `[MODELS]` | one `<key>: <model>` line per key → one comma-separated list |
| `Effort` | every line | `[EFFORT]` | one `<role>: <level>` line per role → one comma-separated list |

A value is copied, never re-derived: the old file's spelling is what 1.x resolved, and a migration
that improves on it changes a project's behavior behind its back. The exception is a value 1.x read
past — chiefly the pre-rename spelling of `drive_app` in the row above — which now lands on what the
user wrote rather than on the default 1.x fell to.

A field no block answered is written at **the value `scripts/resolve-settings.sh` resolves when the
field is absent**, which is not the same thing as the template's line. Thirty agree; `[SCALE]` does
not — the template ships `lite`, the resolver resolves `full`. `lite` is what a *new* project is
given; a 1.x config with no `Scale` block was running `full`, and writing `lite` would take
`[WALKTHROUGH]` to `off` with it, so the project would silently stop writing `Walkthrough.md`.
`[WALKTHROUGH_CHECK]`, `[PLAN_CHECK]`, `[DONE_CHECK]` and `[ESTIMATION]` agree by their declared default `auto` — the
resolver's own output for each is the derived `on`/`off`, which is never what the file is written with.

A `[ARTIFACT_CHECK] = [X]` line is written as two lines, `[PLAN_CHECK] = [X]` and `[DONE_CHECK] = [X]`,
with the same `X`, wherever setup rewrites a config that holds it: `[ARTIFACT_CHECK]` is the pre-split
spelling of the two. The two replace the template's own `[PLAN_CHECK]` and `[DONE_CHECK]` lines, in
their place, and are never appended after them: the resolver takes a field's first line, so an
appended one would be shadowed by the template's `auto`. The resolver still reads `[ARTIFACT_CHECK]`,
and says so on every run where it says `on` or `off`, until the line is gone.

### Preamble handling

This concerns the source that becomes `CLAUDE.md`, which is state D's. States E and F rewrite the
toolkit config, whose H1 and intro come from the toolkit template (see Output assembly), and leave
`CLAUDE.md` alone apart from the import line.

- **Toolkit preamble detected** if the H1 (first non-empty `# ...` line) matches any of these canonical strings (exact match, case-sensitive):
  - `# CLAUDE.md — Swift Toolkit` (legacy single-file template — both EN and RU legacy templates used the same H1 string; only the body was localized)
  - `# CLAUDE-swift-toolkit.md — Swift Toolkit Configuration` (pre-split two-file template)
  - `# CLAUDE-spine-toolkit.md — Toolkit Configuration` (pre-multi-runtime two-file template)
  - `# SPINE.md — Spine Configuration` (current)
  → Discard the preamble, replace it with the rendered `templates/claude-md-stub/<lang>.md`.
- **Otherwise**: preserve the preamble as-is. Insert `@./SPINE.md` after the H1 (or at the very top if no H1) before the first user section.

### Output assembly

`SPINE.md`:
```
<H1 + intro from templates/spine-md/en.md>

<toolkit_sections in canonical order>
```

For canonical sections missing from the source: fill from the template default (e.g. `## DeliveryMode\n\nmanual`). Track in `filled_default_sections` for the report.

The two field blocks are canonical sections no migrating source has, so they always arrive from the
template. The mapping then replaces the bracketed value of each field a moved block answered; a
field none answered is written at the absent-field default named under the mapping — the template's
line for thirty of them, `full` for `[SCALE]` — and listed in `filled_default_fields`. The moved
blocks themselves are not carried over: their headings are gone from the format, and one left in
the file is what the resolver refuses.

`## Platform` is the one exception, in migrating states D and E, and it is unconditional: it is
written from the platform resolved in step 1 and never appears in `filled_default_sections`, whether
the source lacks the section (the normal case — the block did not exist before the split) or carries
one (the pre-split stack axis was also called `Platform`, so such a section holds a version string,
not a plugin name). Its template default is a placeholder, not a value, so neither source can
supply it. A config carrying the placeholder is worse than one carrying nothing:
Routing check 4 sees a config, so the run proceeds to step 5.8 and fails there naming a plugin that
does not exist.

A `[MOBILE_MCP]` line in a Task.md of a task already in flight is **not** migrated
— core reads only `[DRIVE_APP]`, so such a task falls back to the project default; say so once in the
migration report rather than rewriting task folders.

`CLAUDE.md` (state D only — states E and F leave that file alone):
```
<preamble: stub or preserved>

@./SPINE.md

<user_sections in original order>
```

Empty `user_sections` → the file ends at the `@import` line (with a trailing newline).

### Safeguards

1. **Backup before a write**: the source file → `<name>.bak` (or `.bak.YYYYMMDD-HHMMSS` on collision) **before** any disk write to it. A file setup does not write gets no backup. State G's H1 rewrite is the one exception: the rename it follows is undone by one `mv`, and the hint says so.
2. **Atomic writes**: write to `*.new`, then atomic rename.
3. **Idempotency**: if the toolkit file exists AND CLAUDE.md has the `@import` line, state detection routes to C, not D or E — to G while the file still carries the legacy name, and to F rather than either while it is still in the 1.x block format.
4. **Rollback hint** in the report: `mv {backup_path} CLAUDE.md && rm SPINE.md`. State F rewrote one file under its own name, so its hint is `mv {backup_path} {config_name}`. State G's is `mv SPINE.md CLAUDE-spine-toolkit.md` and the import line back.
5. **Line endings**: normalize to LF on write.

## Core Questions

Labels from locale keys. Core asks four — minus any the input already answered; every stack
question belongs to the platform half.

- q0 — Language: `en` / `ru` (`auq_lang_label`, `auq_lang_options`)
- qM — Mode: `manual` (default) / `auto` (`auq_mode_label`)
- qP — Progress: `normal` (default) / `quiet` / `live` (`auq_progress_label`)
- qMS — Manual checks style: `brief` (default) / `full` (`auq_manual_checks_style_label`, `auq_manual_checks_style_options`)

## Placeholder Replacements

In `templates/spine-md/en.md` (the toolkit file is EN-only):

| Placeholder | Source | Substituted with |
|---|---|---|
| `<platform-plugin>` in `## Platform` | step 1 | the resolved platform plugin name |
| the `<one … line per axis …>` placeholder in `## Stack` | step 5 | the axis lines the platform half wrote |
| the bracketed value in `[WORKFLOW_MODE]` | qM | `manual` or `auto` |
| the bracketed value in `[PROGRESS]` | qP | `quiet`, `normal` or `live` |
| the bracketed value in `[MANUAL_CHECKS_STYLE]` | qMS | `brief` or `full`; in state C a config that already holds the line keeps its own value |
| first non-empty line under `## DeliveryMode` | template default | `manual`; do not replace this when applying qM |
| the bracketed value in `[LANG]` | q0 | `en` or `ru` |
| `<Communication Language>` in `## Persona` | q0 | `English` or `Russian` (the human-readable language name; drives Claude's communication language with the user) |

`## Agents` keeps its template body verbatim. That body is explanatory prose with angle-bracket
placeholders, so the block ships in every config holding no row — the state to expect. Setup never
writes a row into it.

In `templates/claude-md-stub/<lang>.md`:

| Placeholder | Source |
|---|---|
| `{project_name}` | basename of the project directory |

## Edge cases

- **No platform plugin installed** → `error_no_platform_installed`. Stop. No disk changes.
- **Templates not found** → `error_template_not_found`. Stop.
- **AUQ unavailable** → text fallback with numbered options.
- **User cancels** (Cancel on the AUQ in state D or E) → exit, no disk changes.
  Cancel on the AUQ in state C runs step 6c and step 6d, then step 6e, and changes nothing else: in Claude Code
  that is no change at all unless step 6d or step 6e is answered yes (each asks before it changes anything). Keep the old name in
  state G is not a cancel: the config and CLAUDE.md stay as they are, and steps 6c, 6d and 6e still run.
- **<tasks_root> already exists** → no overwrite; report `tasks_status_already_existed`.
- **The declared `Work` link is not in place** → only a missing link is mended, after a yes to
  `auq_create_work_link`; a missing task repository, a folder in the link's place or a link to
  another target is reported and left as it is (step 6, Root).
- **The declared links** (`- Link:` lines) → a link that is not in place is mended only after a yes to
  `auq_create_link`; a missing target, a folder or file in the link's place or a link to another target
  is reported with `report_link_broken` and left as it is. A link the registry reads through is
  declared only after an answer to `auq_declare_link` or the input's `links` (step 6b, Links).
- **An old `Tasks` layout** → reported with `report_legacy_tasks_layout`, never moved.
- **The registry already exists** → no overwrite; report `docs_map_status_already_existed`.

## What this skill does NOT do

- Does NOT create a project, a build manifest, sources, linter config, or `README.md` — that is the platform plugin's `init` agent.
- Does NOT ask a stack question or write `## Stack` / `## Modules` — that is the platform half.
- Does NOT modify source code or existing project configs.
- Does NOT start workflows or call `orchestrator`.
- Does NOT init git or make commits.
- Does NOT install dependencies.
- Does NOT create the first task — use `/task-new`.
- Does NOT modify user content in `CLAUDE.md` beyond inserting/preserving the `@import` line and (in state D) splitting toolkit sections out.
