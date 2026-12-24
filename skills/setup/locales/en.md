# setup — en

## error_no_platform_installed
No platform plugin is installed. spine-toolkit needs one to know your stack — install one (spine-platform-swift for Swift, spine-platform-kotlin for Kotlin, or another platform plugin) and run `/setup` again.

## platform_choice_question
Several platform plugins are installed. Which one serves this project?

## auq_platform_confirm
Platform plugin `{plugin}` is the only one installed. Use it for this project?

## auq_platform_confirm_options
Yes | Cancel

## error_template_not_found
SPINE.md template not found. Check the spine-toolkit plugin root's `templates/` or the active host's installed plugin/cache templates.

## auq_create_tasks_structure
Create the task folders for managing tasks?

## auq_create_tasks_structure_options
Yes | No

## auq_work_location
Where do this project's tasks live? Spine keeps them in `Work/tasks` of the project; `Work` is a folder in the project or a link to a task repository of its own.

## auq_work_location_options
A `Work` folder in the project, in its git | A `Work` folder in the project, ignored by git | A task repository of its own

## auq_work_path
Path to the task repository: an existing folder, from the project root or absolute. Setup creates no repository.

## auq_work_link
Commit the `Work` link with the project, or add `/Work` to `.gitignore`?

## auq_work_link_options
Add `/Work` to `.gitignore` (recommended: `SPINE.md` declares the link, and `/setup` creates it in any clone) | Commit the link

## auq_create_work_link
`## Paths` of the project config declares the link `Work -> {target}`, and the project has no `Work`. Create the link?

## auq_create_work_link_options
Yes, create the link | No

## auq_create_link
`## Paths` of the project config declares the link `{path} -> {target}`, and the project has no `{path}`. Create the link?

## auq_create_link_options
Yes, create the link | No

## auq_declare_link
`{path}` is a link to `{target}`, and the documentation registry reads through it, but `## Paths` does not declare it, so a fresh clone has no such link. Declare it?

## auq_declare_link_options
Declare it and stop tracking it in git (recommended) | Declare it and keep it in git | Do not declare

## auq_create_docs_map
Create `DocsMap.md`, the registry of this project's documentation components?

## auq_create_docs_map_options
Yes | No

## auq_enable_directions
Directions are off in this project. Turn them on? The folder is created and `- Directions:` goes into `## Paths` of the project config. The folder is `directions` beside the task root (`/Work/directions` in a new project), or `/Directions` where the tasks live in the project's `Tasks`.

## auq_enable_directions_options
Yes, in {folder} | No

## auq_lang_label
Toolkit language for prompts

## auq_lang_options
en | ru

## auq_mode_label
Workflow mode

## auq_progress_label
How much a profile run narrates itself

## auq_manual_checks_style_label
Who walks the manual checks? You or another developer (brief), or a separate tester (full)

## auq_manual_checks_style_options
brief | full

## auq_reconfigure_toolkit
spine-toolkit is already configured (`SPINE.md` exists). What should I do?

## auq_reconfigure_toolkit_options
Cancel | Backup-and-overwrite | Overwrite

## auq_reconfigure_template_blocks
These blocks of `SPINE.md` differ from the toolkit's template — edited in the project, or written by an older template: {blocks}. Which version should the new `SPINE.md` carry?

## auq_reconfigure_template_blocks_options
Keep yours | Take the template's

## report_reconfigure_kept_blocks
Kept unchanged from the old `SPINE.md`: {kept_blocks}

## auq_migrate_old_format
Detected the old single-file format (`CLAUDE.md` contains toolkit sections). I will migrate to the two-file layout: move toolkit sections to `SPINE.md`, keep your sections in `CLAUDE.md`, insert the import line, and back up the original to `CLAUDE.md.bak`. Proceed?

## auq_migrate_old_format_options
Migrate-and-backup | Cancel

## auq_migrate_config_name
Found a pre-split config `CLAUDE-swift-toolkit.md`. I will rename it to `SPINE.md`, add the `## Platform` block naming `{plugin}`, reconcile `## Stack` against that platform's current axes, repoint the import line in `CLAUDE.md`, and back up the original. Everything the file already answers is kept, not re-asked. Proceed?

## auq_migrate_config_name_options
Migrate-and-backup | Cancel

## auq_migrate_spine_name
Your project carries its toolkit config under the old name `CLAUDE-spine-toolkit.md`. Rename it to `SPINE.md`? Nothing inside changes except the title line, and the import line in `CLAUDE.md` is updated to match. Keeping the old name is fine too: every reader accepts both.

## auq_migrate_spine_name_options
Rename | Keep the old name

## report_spine_name_migrated
✅ Renamed `CLAUDE-spine-toolkit.md` → `SPINE.md`; `CLAUDE.md` now imports `@./SPINE.md`.

To roll back: `mv SPINE.md CLAUDE-spine-toolkit.md` and put the import line in `CLAUDE.md` back to `@./CLAUDE-spine-toolkit.md`.

## report_spine_name_kept
Kept `CLAUDE-spine-toolkit.md`; the toolkit keeps reading it as before. Run `/setup` again whenever you want it renamed to `SPINE.md`.

## setup_done
✅ spine-toolkit configured in this project.

`SPINE.md` written:
  - Platform: {platform}
  - Stack: {stack}
  - Mode: {mode}
  - Progress: {progress}
  - Language: {lang}

Task folders: {tasks_status}
DocsMap.md: {docs_map_status}
Directions: {directions_status}
{notes}
Next steps:
  - create your first task: /task-new <description>
  - run a task: /spine-toolkit:task-run <id>
  - check status: /task-status

## report_migration_success
✅ Migrated to the two-file layout.

Moved to `SPINE.md`: {moved_sections}
Kept in `CLAUDE.md`: {kept_sections}
Filled with defaults: {filled_default_sections}
Fields left at their default: {filled_default_fields}
Warnings: {warnings}
Backup: {backup_path}
{notes}

To roll back: `mv {backup_path} CLAUDE.md && rm SPINE.md`

## report_block_migration
✅ `{config_name}` is now in the 2.0 field format. Nothing was asked: every value came from the file itself.

Moved into fields: {moved_fields}
Fields left at their default: {filled_default_fields}
Kept unchanged: {kept_blocks}
Backup: {backup_path}

To roll back: `mv {backup_path} {config_name}`

## report_walkthrough_check_off
[WALKTHROUGH_CHECK] is off in this project, so Walkthrough.md is never read back by a fresh reader; set it to auto to turn the check on, or to gist for a cheaper read of the top of the file only.

## stack_status_deferred
not set — this platform ships no setup skill; the orchestrator will ask per axis on the first task that needs one

## stack_status_deferred_by_caller
not set — the caller deferred it; the orchestrator will ask per axis on the first task that needs one

## tasks_status_created
created

## tasks_status_already_existed
already existed

## tasks_status_skipped
skipped

## tasks_status_work_refused
not set up: {reason}

## tasks_status_work_link_missing
not created: the `Work` link is missing; run `/setup` again to create it

## tasks_status_work_link_broken
not created: {reason}

## report_work_link_commit
Commit the `Work` link together with `SPINE.md`. The link records where the task repository lies on this disk; in another clone or in CI it may point nowhere.

## report_work_link_ignore
`/Work` is in `.gitignore`, and `SPINE.md` declares the link. In a new clone, `/setup` creates it, or the `ln -s` command the toolkit prints when the link is missing.

## report_link_broken
The declared link `{path}` is not in place ({kind}). Setup changed nothing there; put it right by hand, and `/setup` creates a missing link on a yes.

## report_link_declared
The link `{path}` is declared in `## Paths`: `/setup` in any clone creates it. Commit the config with this change.

## report_legacy_tasks_layout
The tasks live in the old layout, `Tasks` in the project root; it keeps working. Moving to the `Work` root is described under "Older layouts" in `docs/configuration.md` of spine-toolkit.

## report_tasks_commit_in_repo
The task folders were created in `{tasks_root}`, inside the task repository: commit them there.

## docs_map_status_created
created from the template — declare your components in it

## docs_map_status_already_existed
already existed, left untouched

## docs_map_status_skipped
skipped

## directions_status_created
enabled: the folder and the `Directions:` line are in place

## directions_status_already_on
already on, left as it was

## directions_status_skipped
skipped (turn on later with `/direction-new`)

## directions_status_refused
not turned on: {reason}

## report_agents_md_created
Created `AGENTS.md`: Codex reads the project config through it.

## report_agents_md_appended
Added the project config block to the end of `AGENTS.md` (backup: `{backup_path}`).

## report_agents_md_kept
`AGENTS.md` already points Codex at the project config; left as it was.

## report_agents_md_updated
`AGENTS.md` now names the renamed project config (backup: `{backup_path}`).

## auq_permissions
In {host}, Spine would stop to ask you before some of its own steps — a write to a folder, a command it runs. It can set {host} up so they run without asking:

{items}

Apply? {how}

## auq_permissions_options
Apply all | Choose one by one | Change nothing — keep confirming each step

## auq_permissions_blocked
In this session Codex rejects every request to leave its sandbox, without showing it to you. The usual reason is that it does not trust this folder yet. Spine cannot write its settings until you change the mode:

{items}

To let Spine write them:
1. Type `/permissions` and choose `Ask for approval`. It applies to this session at once, no restart.
2. Come back here and answer with one of the options below.

{how}

## auq_permissions_blocked_options
Switched — apply all | Switched — choose one by one | Change nothing

## auq_permission_item
{item}

Write this setting?

## auq_permission_item_options
Write | Skip

## codex_item_rules_core
- `.codex/rules/spine.rules` in the project: commits after a finished phase, builds and test runs Spine starts, and its leftovers check run without a question and outside the sandbox — the project's git hooks too. `long-run.sh start -- <command>` runs any command that way, whatever it is.

## codex_item_rules_platform
- `.codex/rules/{file}` in the project: the platform's build, test, simulator or emulator commands run without a question and outside the sandbox, the project's build scripts with them.

## codex_item_menu
- The question menu: Spine's questions come as a menu you pick from with the arrow keys instead of numbered text. Adds `default_mode_request_user_input = true` under `[features]` in `{config_path}`; it applies to every Codex session, and Codex warns the feature is "under development".

## codex_item_mcp
- The MCP server `{server}` has no approval mode, so Codex may ask before each of its calls — a validation makes dozens. With it set, Codex does not ask. Adds `default_tools_approval_mode = "approve"` to its section in `{config_path}`.

## perm_item_root_missing
- `{path}`: a folder Spine writes to — tasks, external packages or documentation. {setting} does not cover it, so this session cannot write there without a question. With it there, Spine's stages write to it without one.

## codex_item_root_unlisted
- `{path}`: a folder Spine writes to — tasks, external packages or documentation; this session can already write there, but `writable_roots` does not cover it, so in a session started from another folder Codex may ask. Goes into `writable_roots` of the project's `.codex/config.toml`.

## codex_item_root_stale
- `{path}`: no longer a folder Spine writes to — tasks, external packages or documentation; removed from `writable_roots` of the project's `.codex/config.toml`.

## report_permissions_written
{host} settings written. {when}

## report_permissions_refused
Codex settings not written: Codex refused the write ({error}). To write them:
1. Type `/permissions` and choose `Ask for approval`.
2. Run `/setup` again. If it asks what to do with the existing config, choose Cancel: the config stays as it is and setup goes on to these settings.

## report_permissions_declined_blocked
Codex settings left as they were. While the session is in this mode, Codex refuses the commits, builds and test runs Spine has to make outside the sandbox. To change that, type `/permissions`, choose `Ask for approval`, and run `/setup` again; Cancel at its first question keeps the config.

## perm_how_codex
Codex may ask you once to approve writing these files. It all takes effect after a restart: exit Codex, run `codex app-server daemon restart`, and start Codex again. To undo a setting, delete the file or the line it names.

## perm_how_claude_code
Spine writes `.claude/settings.local.json`; to undo, remove the path from `additionalDirectories`.

## perm_when_codex
They take effect after a restart: exit Codex, run `codex app-server daemon restart`, and start Codex again. If it then asks `Trust this folder?`, choose `Trust and continue`: Codex reads these rules only in a folder it trusts.

## perm_when_claude_code
They take effect in the next Claude Code session; for this one, `/add-dir <path>` adds a folder now.

## perm_setting_codex
`writable_roots` of the project's `.codex/config.toml`

## perm_setting_claude_code
`permissions.additionalDirectories` of `.claude/settings.local.json`

## report_permissions_not_ignored
`{path}` is not ignored by git, and it holds paths of this machine: add it to `.gitignore` so it is not committed.

## report_permissions_declined
{host} settings left as they were: {host} will keep asking before those steps.

## auq_models_migrate
`[MODELS]` in the project config names `sonnet` for {keys}. Those roles can use the `fast` tier instead: it is `sonnet` in Claude Code and a model you choose in Codex, so one config serves both. Replace them with `fast` and add `fast@claude-code: sonnet` to `[MODEL_TIERS]`?

## auq_models_migrate_options
Yes | No, keep as is

## auq_models_codex_tier
Which model should the `fast` tier use in Codex? Type its name exactly as your Codex account spells it, or keep the session's model. The answer goes into `[MODEL_TIERS]` as `fast@codex-cli: <model>`, or `fast@codex-cli: session` to keep the session's model, and you can change it there at any time.

## auq_models_codex_tier_options
Keep the session's model | Name a model

## report_models_migrated
Model tiers: roles moved to `fast`: {keys}. Added to `[MODEL_TIERS]`: {tiers}. The model behind `fast` is that line: edit it to change the model.

## report_models_tier_added
Model tiers: added to `[MODEL_TIERS]`: {tiers}. The model behind `fast` is that line: edit it to change the model.

## report_models_migrated_keys_only
Model tiers: roles moved to `fast`: {keys}. `[MODEL_TIERS]` already had the model behind `fast`; edit that line to change the model.

## report_models_not_written
Model tiers: could not write {config} ({reason}), so that answer is not in the file. Check that the file and its folder are writable, then run `/setup` again.

## warn_config_platform_not_installed
The project config names the platform `{platform}`, which is not installed here. Its agents, rules and checks are left out of this run; install it and run `/setup` again, or choose Overwrite to pick another.

## report_permissions_error
Could not check Spine's permission settings: {error}
