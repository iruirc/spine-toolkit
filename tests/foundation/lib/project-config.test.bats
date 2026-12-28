#!/usr/bin/env bats
# changed: sweep skills conventions templates workflows commands
bats_require_minimum_version 1.5.0
# The project config is core's format: `setup` writes it, the orchestrator and
# stack-detect read it. A block missing from the template is a block no project
# ever has, so every consumer of it silently takes its absent branch — which is
# how `## Platform` spent three tasks being read from a file nothing wrote it to.
#
# The last two close the reference classes a prose grep cannot see. A bare
# relative path resolves under the naming plugin's own root, so a path belonging
# to the other plugin simply finds nothing and carries no prefix to grep for. And
# a path written from the monorepo root reaches the sibling tree without ever
# spelling a trailing slash, which is how two bats files kept core's suite bound
# to platform/ for twelve tasks.

load "$(dirname "$BATS_TEST_FILENAME")/../helpers/config-doc"

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  TPL="$ROOT/templates/spine-md/en.md"
}

# The three scans below ask what files core HAS, and that is the index plus
# whatever is untracked and not ignored — never a tree walk, which also reads
# ignored scratch (a build directory, an agent's workspace) and reddens these
# checks over a file that was never core's. Paths come back repo-relative.
# Exit 1 is "no match"; anything above it is git failing, and a failed scan must
# not read as a clean one.
core_grep() {
  local rc=0
  git -C "$ROOT" grep --untracked --full-name "$@" || rc=$?
  [ "$rc" -le 1 ] || { echo "git grep exited $rc — the scan did not run" >&2; return 1; }
}

@test "the config template declares every block and every field the toolkit reads" {
  for block in Platform Agents Stack Modules EstimationDeltas; do
    grep -q "^## $block\$" "$TPL" || { echo "missing block: ## $block"; return 1; }
  done
  for f in LANG PROGRESS SETTINGS_REPORT BUDGETS DOCS_MAP DOCS_STRICTNESS DOCS_FRESHNESS \
           WORKFLOW_MODE SCALE DRIVE_APP MANUAL_CHECKS MANUAL_CHECKS_CHECK MANUAL_CHECKS_STYLE MANUAL_CHECKS_PASS DRIVER PHASE_VERIFICATION WALKTHROUGH \
           WALKTHROUGH_WHEN WALKTHROUGH_CHECK PLAN_CHECK DONE_CHECK ESTIMATION ESTIMATION_UNIT SECURITY DOCS MODELS EFFORT LONG_RUN TASK_SIZE FIX_ROUNDS DEVICE DEVICE_SOURCE; do
    grep -q "^\[$f\] = \[" "$TPL" || { echo "missing field: [$f]"; return 1; }
  done
}

catalog_words() {
  grep -icE '\b(swift|swiftui|uikit|appkit|combine|rxswift|swinject|xct[a-z]*|ios|macos|viper|mvvm)\b' "$1"
}

@test "the config template names no platform's stack values" {
  [ "$(catalog_words "$TPL")" = "0" ]
}

@test "the orchestrator names no platform's stack values" {
  [ "$(catalog_words "$ROOT/skills/orchestrator/SKILL.md")" = "0" ]
}

@test "only the setup surface still names the pre-split config" {
  # `setup` migrates a project written by the pre-split toolkit, so it must name
  # the old file. Nothing else may: elsewhere the name is rot, and a consumer
  # reading it looks at a file no current install has.
  hits="$(core_grep -l 'CLAUDE-swift-toolkit')"
  offenders="$(grep -vE '^(skills/setup/|tests/foundation/lib/project-config\.test\.bats)' <<<"$hits" || true)"
  [ -z "$offenders" ] || {
    echo "unexpected reference(s) to the pre-split config name:"; echo "$offenders"; return 1
  }
  # The exception covers four files today; a fifth means it has drifted and must
  # be re-read, not widened.
  n="$(printf '%s\n' "$hits" | grep -c . || true)"
  [ "$n" -eq 4 ] || { echo "the pre-split name appears in $n file(s), expected 4"; return 1; }
}

@test "no file in core names the platform tree by a filesystem path" {
  # `$ROOT/../platform` has no trailing slash, so the prescribed `platform/` grep
  # walks straight past it — which is how two of these survived twelve reviews.
  # `git filter-repo --path core` turns every one of them into a dangling path
  # with no sibling tree left to restore.
  # Both namings are now wrong for core to write: the pre-split directory, and
  # the published repo name that the first pattern's `[^A-Za-z0-9_.-]` class
  # swallows. Core's own repo name is a monorepo-root prefix and equally wrong;
  # the installed-plugin cache paths `setup` and `task-new` document are the one
  # legitimate use, excluded by that prefix rather than by sparing a leading dot
  # or slash — which spared every absolute and dot-relative sibling path too.
  pat='(\.\./(platform|swift-platform|spine-platform-swift|spine-platform-kotlin|spine-toolkit)([^A-Za-z0-9_-]|$)'
  pat="$pat"'|(^|[^A-Za-z0-9_.-])platform/'
  pat="$pat"'|(^|[^A-Za-z0-9_-])(swift-platform|spine-platform-swift|spine-platform-kotlin|spine-toolkit)/)'
  raw="$(core_grep -nE "$pat")"
  hits="$(grep -vE '(^|/)\.claude/plugins/(cache|marketplaces)/' <<<"$raw" || true)"
  offenders="$(grep -vF 'project-config.test.bats' <<<"$hits" || true)"
  [ -z "$offenders" ] || { echo "core reference(s) to the platform tree:"; echo "$offenders"; return 1; }
  # The self-exclusion above is otherwise unbounded — a violation added to this
  # file would be invisible. Pin the count: a change here must be re-read.
  n="$(grep -cF 'project-config.test.bats' <<<"$hits" || true)"
  [ "$n" -eq 3 ] || { echo "self-excluded lines in this file: $n, expected 3"; return 1; }
}

@test "the config template declares the driver field" {
  # A field the template does not carry is a field no project ever has, and every
  # reader of it silently takes the absent branch.
  grep -q '^\[DRIVER\] = \[' "$TPL" || { echo "no [DRIVER] field in the template"; return 1; }
}

@test "the config template ships auto and names no concrete driver plugin" {
  # `auto` is the shipped value, and it has to be: an explicit `—` means none, so a
  # template shipping it would opt every new project out of driving. A real plugin
  # name here would be core knowing an ecosystem.
  grep -qE '^\[DRIVER\] = \[(auto|<[a-z-]+>)\]' "$TPL" \
    || { echo "[DRIVER] must ship 'auto' or a placeholder"; return 1; }
}

@test "the doc lets a task override DRIVER and DRIVE_APP" {
  # Both, not one: a field the doc marks overridable is one an epic's steps can use too, since the
  # step template carries the same pointer; a DRIVER left out here surfaces only as a step that
  # drove the app when its parent said not to.
  config_doc_offers DRIVER || { echo "docs/configuration.md has no overridable [DRIVER]"; return 1; }
  config_doc_offers DRIVE_APP || { echo "docs/configuration.md has no overridable [DRIVE_APP]"; return 1; }
}

@test "the doc lets a task override DEVICE, and not the DEVICE_SOURCE one" {
  config_doc_offers DEVICE || { echo "docs/configuration.md has no overridable [DEVICE]"; return 1; }
  ! config_doc_offers DEVICE_SOURCE || { echo "the doc offers a field no task can set"; return 1; }
}

@test "the config template declares the phase_verification field" {
  grep -q '^\[PHASE_VERIFICATION\] = \[' "$TPL" \
    || { echo "no [PHASE_VERIFICATION] field in the template"; return 1; }
}

@test "the config template ships proportional and names no third value" {
  # The trailing comment is the whole value list a project sees here, so an `off`
  # absent from it is an `off` nobody goes looking for.
  grep -qE '^\[PHASE_VERIFICATION\] = \[proportional\] +# proportional \| full$' "$TPL" \
    || { echo "[PHASE_VERIFICATION] must ship proportional and name proportional | full"; return 1; }
}

@test "the doc lets a task override PHASE_VERIFICATION, with its two values" {
  config_doc_offers PHASE_VERIFICATION || { echo "no overridable [PHASE_VERIFICATION] in the doc"; return 1; }
  config_doc_section PHASE_VERIFICATION | grep -qF '`[PHASE_VERIFICATION] = [proportional|full]`' \
    || { echo "the override spelling is missing from the [PHASE_VERIFICATION] section"; return 1; }
}

@test "the Budgets field sits under Task defaults, so a task may override it" {
  awk '/^## Task defaults$/{f=1;next} f&&/^## /{exit} f' "$TPL" | grep -qE '^\[BUDGETS\] = \[\]' \
    || { echo "[BUDGETS] is not in ## Task defaults"; return 1; }
  ! awk '/^## Project settings$/{f=1;next} f&&/^## /{exit} f' "$TPL" | grep -q '^\[BUDGETS\]' \
    || { echo "[BUDGETS] is still in ## Project settings"; return 1; }
}

@test "the Budgets field ships empty" {
  grep -qE '^\[BUDGETS\] = \[\]' "$TPL" \
    || { echo "the template ships a ceiling a project did not choose"; return 1; }
}

@test "the config template offers the settings_report field" {
  grep -qE '^\[SETTINGS_REPORT\] = \[diff\] +# diff \| full \| off$' "$TPL" \
    || { echo "[SETTINGS_REPORT] must ship diff and name diff | full | off"; return 1; }
}

@test "the SCALE asymmetry holds: the template ships lite, an absent field resolves full" {
  # The one field whose shipped line and its absent-field default differ on purpose, asserted in
  # four places and held equal in none — so a "fix" to either half names the other two,
  # skills/setup/SKILL.md's migration note and docs/configuration.md, instead of passing silently.
  ships="$(sed -n 's/^\[SCALE\] = \[\([a-z]*\)\].*/\1/p' "$TPL")"
  resolves="$(sed -n "s/^ *('scale', 'SCALE', \[[^]]*\], '\([a-z]*\)').*/\1/p" "$ROOT/scripts/resolve-settings.sh")"
  [ "$ships" = lite ] || { echo "the template ships [SCALE] = [$ships], expected lite"; return 1; }
  [ "$resolves" = full ] || { echo "the resolver's scale default is '$resolves', expected full"; return 1; }
}

@test "the config template ships security at auto and names its three values" {
  grep -qxF '[SECURITY] = [auto]                    # auto | on | off' "$TPL" \
    || { echo "[SECURITY] must ship auto and name auto | on | off"; return 1; }
}

@test "the doc lets a task override SECURITY, with its three values" {
  config_doc_offers SECURITY || { echo "no overridable [SECURITY] in the doc"; return 1; }
  config_doc_section SECURITY | grep -qF '`[SECURITY] = [auto|on|off]`' \
    || { echo "the override spelling is missing from the [SECURITY] section"; return 1; }
}

@test "the config template ships long_run at its defaults" {
  grep -qE '^\[LONG_RUN\] = \[stall: 5, max: 30\] +# minutes: stall \| max$' "$TPL" \
    || { echo "[LONG_RUN] must ship stall: 5, max: 30"; return 1; }
}

@test "the doc lets a task override LONG_RUN, one key or both" {
  config_doc_offers LONG_RUN || { echo "no overridable [LONG_RUN] in the doc"; return 1; }
  config_doc_section LONG_RUN | grep -qF '`[LONG_RUN] = [<key>: <minutes>, …]`' \
    || { echo "the override spelling is missing from the [LONG_RUN] section"; return 1; }
}

@test "the fix_rounds field ships at 2 in the config and is an override the doc explains" {
  grep -qE '^\[FIX_ROUNDS\] = \[2\] +# a whole number, 0 turns the auto loop off$' "$TPL" \
    || { echo "[FIX_ROUNDS] must ship 2 with its comment"; return 1; }
  config_doc_offers FIX_ROUNDS || { echo "no overridable [FIX_ROUNDS] in the doc"; return 1; }
  config_doc_section FIX_ROUNDS | grep -qF '`[FIX_ROUNDS] = [<n>]`' \
    || { echo "the override spelling is missing from the [FIX_ROUNDS] section"; return 1; }
  config_doc_section FIX_ROUNDS | tr '\n' ' ' | grep -qF '`0` turns the automatic loop off' \
    || { echo "the [FIX_ROUNDS] section does not say what 0 does"; return 1; }
}

# --- Project config lookup: SPINE.md, or the legacy name where a project has not migrated ---

# A task folder under <root>, with a Task.md from the template; prints the task dir.
mk_task() {
  local t="$1/Tasks/ACTIVE/001-x"
  mkdir -p "$t"
  cp "$ROOT/templates/task-md/task-root.md" "$t/Task.md"
  printf '%s' "$t"
}

@test "SPINE.md alone is the project config" {
  p="$BATS_TEST_TMPDIR/p"; t="$(mk_task "$p")"
  printf '[LANG] = [ru]\n' > "$p/SPINE.md"
  run "$ROOT/scripts/resolve-settings.sh" json "$t"
  [ "$status" -eq 0 ]
  grep -q '"lang": "ru"' <<<"$output"
  grep -q "\"project_config\": \"$p/SPINE.md\"" <<<"$output"
}

@test "the legacy name alone is still read" {
  p="$BATS_TEST_TMPDIR/p"; t="$(mk_task "$p")"
  printf '[LANG] = [ru]\n' > "$p/CLAUDE-spine-toolkit.md"
  run "$ROOT/scripts/resolve-settings.sh" json "$t"
  [ "$status" -eq 0 ]
  grep -q '"lang": "ru"' <<<"$output"
  grep -q "\"project_config\": \"$p/CLAUDE-spine-toolkit.md\"" <<<"$output"
}

@test "both present: SPINE.md wins and stderr names the ignored file" {
  p="$BATS_TEST_TMPDIR/p"; t="$(mk_task "$p")"
  printf '[LANG] = [ru]\n' > "$p/SPINE.md"
  printf '[LANG] = [en]\n' > "$p/CLAUDE-spine-toolkit.md"
  run --separate-stderr "$ROOT/scripts/resolve-settings.sh" json "$t"
  [ "$status" -eq 0 ]
  grep -q '"lang": "ru"' <<<"$output"
  [ "$stderr" = "project config: $p/SPINE.md selected, $p/CLAUDE-spine-toolkit.md ignored" ]
}

@test "a nearer legacy file beats a farther SPINE.md" {
  p="$BATS_TEST_TMPDIR/p"; t="$(mk_task "$p")"
  printf '[LANG] = [ru]\n' > "$p/SPINE.md"
  printf '[LANG] = [en]\n' > "$p/Tasks/CLAUDE-spine-toolkit.md"
  run "$ROOT/scripts/resolve-settings.sh" json "$t"
  [ "$status" -eq 0 ]
  grep -q '"lang": "en"' <<<"$output"
  grep -q "\"project_config\": \"$p/Tasks/CLAUDE-spine-toolkit.md\"" <<<"$output"
}

@test "a task folder with no config above it is a stop, for every command" {
  p="$BATS_TEST_TMPDIR/p"; t="$(mk_task "$p")"
  want="resolve-settings.sh: no project config (SPINE.md) at or above $t"
  run --separate-stderr "$ROOT/scripts/resolve-settings.sh" json "$t"
  [ "$status" -eq 2 ] && [ "$stderr" = "$want" ] || { echo "json: $status $stderr"; return 1; }
  run --separate-stderr "$ROOT/scripts/resolve-settings.sh" show "$t"
  [ "$status" -eq 2 ] && [ "$stderr" = "$want" ] || { echo "show: $status $stderr"; return 1; }
  run --separate-stderr "$ROOT/scripts/resolve-settings.sh" raw "$t" Platform
  [ "$status" -eq 2 ] && [ "$stderr" = "$want" ] || { echo "raw: $status $stderr"; return 1; }
  run --separate-stderr "$ROOT/scripts/resolve-settings.sh" open "$t" --method A --range Plan:Plan
  [ "$status" -eq 2 ] || { echo "open: $status $stderr"; return 1; }
}

@test "a folder without Task.md and no config: project_config is null" {
  d="$BATS_TEST_TMPDIR/plain"; mkdir -p "$d"
  run "$ROOT/scripts/resolve-settings.sh" json "$d"
  [ "$status" -eq 0 ]
  grep -q '"project_config": null' <<<"$output"
}

@test "raw reads the file json selected" {
  p="$BATS_TEST_TMPDIR/p"; t="$(mk_task "$p")"
  printf '## Platform\n\nfixture-platform\n' > "$p/SPINE.md"
  printf '## Platform\n\nother-platform\n' > "$p/CLAUDE-spine-toolkit.md"
  run --separate-stderr "$ROOT/scripts/resolve-settings.sh" raw "$t" Platform
  [ "$status" -eq 0 ]
  [ "$output" = "fixture-platform" ]
}

@test "SPINE.md in the 1.x block format is refused like the legacy name" {
  p="$BATS_TEST_TMPDIR/p"; t="$(mk_task "$p")"
  printf '## Language\n\nen\n' > "$p/SPINE.md"
  run --separate-stderr "$ROOT/scripts/resolve-settings.sh" json "$t"
  [ "$status" -eq 2 ]
  grep -q "SPINE.md: the ## Language format is 2.0-incompatible" <<<"$stderr"
}

@test "the template's first line names SPINE.md and the config templates never name the legacy file" {
  [ "$(head -1 "$TPL")" = "# SPINE.md — Spine Configuration" ]
  ! grep -q 'CLAUDE-spine-toolkit' "$TPL"
  grep -q '^@./SPINE.md$' "$ROOT/templates/claude-md-stub/en.md"
  grep -q '^@./SPINE.md$' "$ROOT/templates/claude-md-stub/ru.md"
  ! grep -rq 'CLAUDE-spine-toolkit' "$ROOT/templates/claude-md-stub"
}

@test "[DRIVE_APP] says off is not driving unless a run asks" {
  sec="$(awk '/^### \[DRIVE_APP\]/{f=1;next} f&&/^### /{exit} f' "$ROOT/docs/configuration.md")"
  [ -n "$sec" ] || { echo "no ### [DRIVE_APP] section"; return 1; }
  grep -qF 'ManualChecks.md' <<<"$sec" || { echo "off does not send the checks to ManualChecks.md"; return 1; }
  grep -qF 'drive_app=auto' <<<"$sec" || { echo "off does not say a run can turn the driver on"; return 1; }
  ! grep -qF 'nothing to drive' <<<"$sec" || { echo "off is still described as nothing to drive"; return 1; }
}

@test "the doc lets a task override TASK_SIZE and says how a held file is committed later" {
  config_doc_offers TASK_SIZE || { echo "no overridable [TASK_SIZE] in the doc"; return 1; }
  text="$(config_doc_section TASK_SIZE | tr '\n' ' ' | tr -s ' ')"
  for t in '`[TASK_SIZE] = [<key>: <MB>, …]`' '`git: 10, disk: 200`' '`0` turns' 'raise the limit' 'git clean -fdX' 'git worktree remove' 'does not shrink the repository'; do
    grep -qF -- "$t" <<<"$text" || { echo "the section does not say: $t"; return 1; }
  done
}
