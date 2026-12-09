#!/usr/bin/env bats
# changed: sweep skills workflows conventions templates commands
# The direction file format has four copies: the script that parses it, the convention that states
# it, the template a project starts from, and the config docs that name the folder. A template that
# does not pass the script is the copy a project actually gets, so it is checked by running the
# script over it rather than by reading.

setup() {
  # Claude Code sets it for its commands; directions.sh would then compare this core with the
  # owner's installed one (scripts/lib/core_compat.py stale_core).
  unset CLAUDECODE
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  DS="$ROOT/scripts/directions.sh"
  CONV="$ROOT/conventions/directions.md"
  TPL="$ROOT/templates/directions/direction.md"
}

@test "the template passes check once generated" {
  proj="$BATS_TEST_TMPDIR/proj"
  mkdir -p "$proj/Tasks" "$proj/directions"
  printf '## Paths\n\n- Directions: /directions\n' >"$proj/SPINE.md"
  cp "$TPL" "$proj/directions/audio.md"
  run "$DS" generate "$proj"
  [ "$status" -eq 0 ] || { echo "generate: $output"; return 1; }
  run "$DS" check "$proj"
  [ "$status" -eq 0 ] || { echo "check: $output"; return 1; }
  [ -z "$output" ] || { echo "check printed: $output"; return 1; }
}

@test "the template has no stage placeholder" {
  ! grep -qF '{{STAGE_NAME}}' "$TPL"
}

@test "the template carries the four required sections and the markers" {
  for h in '## Goal' '## Stages' '## Tasks' '## Journal'; do
    grep -qxF "$h" "$TPL" || { echo "the template has no $h"; return 1; }
  done
  grep -qxF '<!-- spine:direction:begin -->' "$TPL" || { echo "no begin marker"; return 1; }
  grep -qxF '<!-- spine:direction:end -->' "$TPL" || { echo "no end marker"; return 1; }
  grep -qE '^> Status: ' "$TPL" || { echo "no status header"; return 1; }
  grep -qE '^> Last reviewed with Tasks: ' "$TPL" || { echo "no review header"; return 1; }
}

@test "the template offers the optional sections as comments, not as headings" {
  for h in 'Not filed' 'Readiness' 'Notes'; do
    ! grep -qxF "## $h" "$TPL" || { echo "the template carries ## $h as a heading"; return 1; }
    grep -qF "## $h" "$TPL" || { echo "the template does not mention ## $h"; return 1; }
  done
}

@test "the convention names every value the script enforces" {
  for kind in markers section status-mark unknown-task missing-direction no-direction \
              unknown-dependency cycle stage-twice stage-foreign broken-path stale-missing-ok; do
    grep -qF "\`$kind\`" "$CONV" || { echo "the convention does not name $kind"; return 1; }
  done
  for v in UNABLE_FIX SKIPPED spine:direction README.md '[DIRECTION]' '[DEPENDS]' \
           'check --task' 'directions.sh generate'; do
    grep -qF -- "$v" "$CONV" || { echo "the convention does not name $v"; return 1; }
  done
}

@test "the convention's table of kinds is the scripts' thirteen, no more" {
  kinds="$(awk '/^\| Kind \| When \|$/{f=1;next} f&&/^\|---/{next} f&&/^\|/{print; next} f{exit}' "$CONV" \
    | sed -n 's/^| `\([a-z-]*\)`.*/\1/p')"
  [ "$(wc -l <<<"$kinds" | tr -d ' ')" -eq 13 ] || { echo "the table has: $kinds"; return 1; }
  for kind in $kinds; do
    grep -qF "'$kind'" "$ROOT/scripts/lib/directions.py" "$ROOT/scripts/lib/doc_paths.py" || { echo "the script has no kind $kind"; return 1; }
  done
}

@test "the convention names the folder index and the shape of a stage line" {
  grep -qF 'README.md' "$CONV"
  grep -qF '`Tasks:`' "$CONV"
  grep -qF '`Exit:`' "$CONV"
  grep -qF '`Why:`' "$CONV"
  grep -qF 'Last reviewed with Tasks' "$CONV"
}

@test "Directions is documented wherever Paths is" {
  grep -qF 'Directions' "$ROOT/docs/configuration.md" || { echo "docs/configuration.md"; return 1; }
  for f in "$ROOT"/templates/spine-md/*.md; do
    grep -qF 'Directions' "$f" || { echo "$f does not mention Directions"; return 1; }
  done
  grep -qF 'conventions/directions.md' "$ROOT/docs/configuration.md"
  grep -qF 'conventions/directions.md' "$ROOT/AGENTS.md"
}

@test "task templates show the fields commented out" {
  grep -qE '^# \[DIRECTION\]' "$ROOT/templates/task-md/task-root.md" || { echo "task-root.md: no [DIRECTION]"; return 1; }
  ! grep -qE '\[DIRECTION\]' "$ROOT/templates/task-md/task-step.md" || { echo "task-step.md mentions [DIRECTION]"; return 1; }
  for t in task-root task-step; do
    grep -qE '^# \[DEPENDS\]' "$ROOT/templates/task-md/$t.md" || { echo "$t.md: no [DEPENDS]"; return 1; }
    ! grep -qE '^\[(DIRECTION|DEPENDS)\]' "$ROOT/templates/task-md/$t.md" || { echo "$t.md writes a field uncommented"; return 1; }
  done
}

@test "the files the convention adds carry no Cyrillic" {
  ! grep -qP '[\x{0400}-\x{04FF}]' "$CONV" "$TPL" || { echo "Cyrillic in the convention or template"; return 1; }
}

@test "task-new asks the direction only when directions are on" {
  f="$ROOT/skills/task-new/SKILL.md"
  root="$(awk '/^## Process — root task/{f=1;next} f&&/^## /{exit} f' "$f")"
  step="$(awk '/^## Process — step task/{f=1;next} f&&/^## /{exit} f' "$f")"
  grep -qF 'directions.sh dir' <<<"$root" || { echo "the root process never runs directions.sh dir"; return 1; }
  grep -qF 'auq_direction_question' <<<"$root" || { echo "the root process has no auq_direction_question"; return 1; }
  grep -qF 'auq_direction_none' <<<"$root" || { echo "the root process has no auq_direction_none"; return 1; }
  grep -qF 'README.md' <<<"$root" || { echo "the question may offer the index"; return 1; }
  grep -qF 'not asked when the user named the direction' <<<"$root" || { echo "no rule for a named direction"; return 1; }
  grep -qF 'not asked for a step' "$f" || { echo "no rule for a step"; return 1; }
  grep -qF '[DEPENDS]' <<<"$root" || { echo "the root process never names [DEPENDS]"; return 1; }
  grep -qF '[DEPENDS]' <<<"$step" || { echo "the step process never names [DEPENDS]"; return 1; }
  ! grep -qF 'auq_direction_question' <<<"$step" || { echo "the step process asks"; return 1; }
}

@test "task-new and task-move regenerate" {
  grep -qF 'directions.sh generate' "$ROOT/skills/task-new/SKILL.md" || { echo "task-new"; return 1; }
  grep -qF 'report_directions_refused' "$ROOT/skills/task-new/SKILL.md" || { echo "task-new does not report a refusal"; return 1; }
  mv="$ROOT/skills/task-move/SKILL.md"
  grep -qF 'directions.sh generate' "$mv" || { echo "task-move"; return 1; }
  grep -qF 'report_directions_refused' "$mv" || { echo "task-move does not report a refusal"; return 1; }
  root="$(awk '/^## Process — root task/{f=1;next} f&&/^## /{exit} f' "$mv")"
  step="$(awk '/^## Process — step/{f=1;next} f&&/^## /{exit} f' "$mv")"
  grep -qF 'directions.sh generate' <<<"$root" || { echo "task-move: not in the root process"; return 1; }
  grep -qF 'directions.sh generate' <<<"$step" || { echo "task-move: not in the step process"; return 1; }
  rn="$(grep -n 'Move\*\*' <<<"$root" | head -1 | cut -d: -f1)"
  rg="$(grep -n 'directions.sh generate' <<<"$root" | head -1 | cut -d: -f1)"
  [ "$rg" -gt "$rn" ] || { echo "generate comes before the move"; return 1; }
  sn="$(grep -n 'Update the .\[STATUS\]. line' <<<"$step" | head -1 | cut -d: -f1)"
  sg="$(grep -n 'directions.sh generate' <<<"$step" | head -1 | cut -d: -f1)"
  [ -n "$sn" ] && [ "$sg" -gt "$sn" ] || { echo "generate comes before the status change"; return 1; }
  rr="$(grep -n 'report_moved_root' <<<"$root" | head -1 | cut -d: -f1)"
  [ "$rg" -gt "$rr" ] || { echo "task-move: generate comes before the move is reported"; return 1; }
  sr="$(grep -n 'report_moved_step' <<<"$step" | head -1 | cut -d: -f1)"
  [ "$sg" -gt "$sr" ] || { echo "task-move: generate comes before the step change is reported"; return 1; }
  grep -qF 'refused' "$mv" && grep -qF 'does not undo' "$mv" || { echo "task-move: a refusal must not undo the move"; return 1; }
}

@test "the new direction keys exist in both locales of the skill that uses them" {
  for k in auq_direction_question auq_direction_none report_directions_regenerated report_directions_refused; do
    for l in en ru; do
      grep -qxF "## $k" "$ROOT/skills/task-new/locales/$l.md" || { echo "task-new $l: no $k"; return 1; }
    done
  done
  for k in report_directions_regenerated report_directions_refused; do
    for l in en ru; do
      grep -qxF "## $k" "$ROOT/skills/task-move/locales/$l.md" || { echo "task-move $l: no $k"; return 1; }
    done
  done
  grep -qF '{directions}' <(awk '/^## auq_direction_question$/{f=1;next} f&&/^## /{exit} f' "$ROOT/skills/task-new/locales/en.md") || { echo "no {directions}"; return 1; }
}

@test "task-new writes [DEPENDS] whether or not directions are on" {
  f="$ROOT/skills/task-new/SKILL.md"
  sect="$(awk '/^8a\. /{f=1} /^9\. /{f=0} f' "$f")"
  first="$(head -1 <<<"$sect")"
  dirline="$(grep -F '   - `[DIRECTION]`' <<<"$sect")"
  [ -n "$dirline" ] || { echo "no [DIRECTION] bullet"; return 1; }
  ! grep -qF '[DEPENDS]' <<<"$dirline" || { echo "the skip clause names [DEPENDS]"; return 1; }
  grep -qF 'directions on or off' <<<"$first" || { echo "8a does not say [DEPENDS] is independent of directions"; return 1; }
  ! grep -qF 'or after `[NEED_REVIEW]` when directions are off' <<<"$sect" || { echo "8a ties [DEPENDS] to directions being off"; return 1; }
  grep -qF 'directions on or off' "$CONV" || { echo "the convention row disagrees"; return 1; }
}

@test "task-new skips the question for a folder with only the index, and orders its lines" {
  f="$ROOT/skills/task-new/SKILL.md"
  grep -qF 'no direction besides `README.md`' "$f" || { echo "no rule for an index-only folder"; return 1; }
  grep -qF '[DIRECTION] = [none]' "$f" || { echo "no none for an index-only folder"; return 1; }
  grep -qF 'and after the `[DIRECTION]` and `[DEPENDS]` lines of step 8a' "$f" || { echo "step 9 does not follow the direction lines"; return 1; }
  grep -qF 'Step 8a is the one exception' "$f" || { echo "the Rules name no carve-out for 8a"; return 1; }
}

@test "Done names generate and check on every surface" {
  for f in "$ROOT"/workflows/profile-*.js; do
    note="$(grep -F 'const DIRECTIONS_NOTE' "$f")"
    [ -n "$note" ] || { echo "$f has no DIRECTIONS_NOTE"; return 1; }
    for w in 'directions.sh generate' 'directions.sh check' '--task'; do
      grep -qF -- "$w" <<<"$note" || { echo "$f: DIRECTIONS_NOTE does not name $w"; return 1; }
    done
    grep -qF "\${DEVICE_NOTE}\${stage === 'Done' ? DIRECTIONS_NOTE : ''}" "$f" || { echo "$f does not interpolate DIRECTIONS_NOTE after DEVICE_NOTE for Done only"; return 1; }
    [ "$(grep -c '\${DIRECTIONS_NOTE}' "$f")" -eq 0 ] || { echo "$f interpolates DIRECTIONS_NOTE bare"; return 1; }
  done
  [ "$(ls "$ROOT"/skills/workflow-*/SKILL.md | wc -l | tr -d ' ')" -eq 8 ]
  for f in "$ROOT"/skills/workflow-*/SKILL.md; do
    sect="$(awk '/^## 2[cd]\. Directions$/{f=1;next} f&&/^## /{exit} f' "$f")"
    [ -n "$sect" ] || { echo "no Directions section in $f"; return 1; }
    for w in 'directions.sh generate' 'check' '--task'; do
      grep -qF -- "$w" <<<"$sect" || { echo "$f: the Directions section does not name $w"; return 1; }
    done
  done
}

@test "the Directions section sits right after Documentation, or after Experiment in research, and says the same in every skill" {
  ref=""
  for f in "$ROOT"/skills/workflow-*/SKILL.md; do
    case "$f" in
      */workflow-research/*) before='## 2c. Experiment'; here='## 2d. Directions' ;;
      *) before='## 2b. Documentation'; here='## 2c. Directions' ;;
    esac
    next="$(awk -v b="$before" '$0==b{f=1;next} f&&/^## /{print; exit}' "$f")"
    [ "$next" = "$here" ] || { echo "$f: '$before' is followed by '$next'"; return 1; }
    body="$(awk -v h="$here" '$0==h{f=1;next} f&&/^## /{exit} f' "$f")"
    [ -z "$ref" ] && ref="$body"
    [ "$body" = "$ref" ] || { echo "$f drifted from the shared text"; return 1; }
  done
}

@test "every reference to the experiment section of workflow-research still names section 2c" {
  grep -qxF '## 2c. Experiment' "$ROOT/skills/workflow-research/SKILL.md" || { echo "Experiment is not 2c"; return 1; }
  ! grep -rnE '§ ?2d' "$ROOT/skills" "$ROOT/workflows" "$ROOT/conventions" "$ROOT/docs" || { echo "a reference points at 2d"; return 1; }
}

@test "findings never stop the stage and the script decides whether directions are on" {
  for f in "$ROOT"/workflows/profile-*.js; do
    note="$(grep -F 'const DIRECTIONS_NOTE' "$f")"
    grep -qF 'never stop' <<<"$note" || { echo "$f: findings may stop the stage"; return 1; }
    grep -qF 'Directions:' <<<"$note" || { echo "$f: the note does not say the script is silent without Directions:"; return 1; }
    ! grep -qE 'DIRECTIONS_NOTE = *(A\.|[a-z]+ *\?)' <<<"$note" || { echo "$f gates DIRECTIONS_NOTE on a field"; return 1; }
  done
}

@test "the documentation line is untouched" {
  for f in "$ROOT"/workflows/profile-*.js; do
    [ "$(grep -c '^\${DOCS_NOTE}\${body}$' "$f")" -eq 1 ] || { echo "$f: the documentation line changed"; return 1; }
  done
}

@test "the orchestrator commits direction files from the task's repository" {
  para="$(awk '/^\*\*The task.s documents\.\*\*/{f=1} f&&/^## /{exit} f' "$ROOT/skills/orchestrator/SKILL.md")"
  [ -n "$para" ] || { echo "no paragraph"; return 1; }
  grep -qF 'directions.sh dir' <<<"$para" || { echo "no directions.sh dir"; return 1; }
  grep -qF 'rev-parse --show-toplevel' <<<"$para" || { echo "no toplevel comparison"; return 1; }
  grep -qF 'status --porcelain' <<<"$para" || { echo "no status --porcelain"; return 1; }
  grep -qF 'info_directions_uncommitted' <<<"$para" || { echo "no info_directions_uncommitted"; return 1; }
  grep -qF 'two-letter status code' <<<"$para" || { echo "does not say how to read the porcelain line"; return 1; }
  grep -qF 'new name' <<<"$para" || { echo "does not say which name a rename gives"; return 1; }
  grep -qF 'is not empty' <<<"$para" || { echo "announces on an empty list"; return 1; }
  grep -qF 'no git repository' <<<"$para" || { echo "no word for a folder outside git"; return 1; }
  for l in en ru; do
    grep -qxF '## info_directions_uncommitted' "$ROOT/skills/orchestrator/locales/$l.md" || { echo "$l: no key"; return 1; }
  done
  grep -qF '{paths}' <(awk '/^## info_directions_uncommitted$/{f=1;next} f&&/^## /{exit} f' "$ROOT/skills/orchestrator/locales/en.md") || { echo "no {paths}"; return 1; }
  grep -qF '{paths}' <(awk '/^## info_directions_uncommitted$/{f=1;next} f&&/^## /{exit} f' "$ROOT/skills/orchestrator/locales/ru.md") || { echo "ru: no {paths}"; return 1; }
}

@test "the script header and the convention name every subcommand" {
  for c in dir generate check enable new tasks assign; do
    grep -qF "directions.sh $c" "$DS" || { echo "the script header does not name directions.sh $c"; return 1; }
    grep -qF "directions.sh $c" "$CONV" || { echo "the convention does not name directions.sh $c"; return 1; }
  done
}

@test "the convention states the layout rule of enable" {
  grep -qF '`Tasks` is a symlink' "$CONV" || { echo "the convention does not state the symlinked Tasks layout"; return 1; }
  grep -qF 'inside the task root' "$CONV" || { echo "the convention does not state the refusal inside the task root"; return 1; }
  grep -qF 'directions-location' "$CONV" || { echo "the convention does not name the directions-location finding"; return 1; }
}

@test "the default folder is /Work/directions in every doc" {
  for f in "$ROOT/templates/spine-md/en.md" "$ROOT/docs/configuration.md"; do
    grep -qF -- '- Directions: /Work/directions' "$f" || { echo "$f does not show - Directions: /Work/directions"; return 1; }
    ! grep -qF -- '- Directions: /directions' "$f" || { echo "$f shows the lowercase default"; return 1; }
  done
}

@test "both skills call the script through the core root" {
  for s in direction-new direction-assign; do
    f="$ROOT/skills/$s/SKILL.md"
    grep -qF '<core root>/scripts/directions.sh' "$f" || { echo "$s: no <core root>/scripts/directions.sh"; return 1; }
    ! grep -qF 'plugins/cache' "$f" || { echo "$s names a plugin-cache path"; return 1; }
  done
}

@test "direction-new names each subcommand it runs and hands off to direction-assign" {
  f="$ROOT/skills/direction-new/SKILL.md"
  for w in 'directions.sh dir' 'directions.sh enable' 'directions.sh new' 'spine-toolkit:direction-assign' 'from_new'; do
    grep -qF -- "$w" "$f" || { echo "direction-new does not name $w"; return 1; }
  done
}

@test "direction-assign follows the spec's dialogue" {
  f="$ROOT/skills/direction-assign/SKILL.md"
  for w in 'directions.sh tasks' 'directions.sh assign' 'auq_rest' 'auq_move_from_others' 'auq_confirm' \
           'stage-foreign' '[DEPENDS]' 'never commits'; do
    grep -qF -- "$w" "$f" || { echo "direction-assign does not name $w"; return 1; }
  done
}

@test "every key the skills use exists in both locales" {
  for s in direction-new direction-assign; do
    keys="$(grep -oE '`((auq|report|error|ask|list)_[a-z_]+|summary)`' "$ROOT/skills/$s/SKILL.md" | tr -d '`' | sort -u)"
    [ -n "$keys" ] || { echo "$s uses no key"; return 1; }
    for k in $keys; do
      for l in en ru; do
        grep -qxF "## $k" "$ROOT/skills/$s/locales/$l.md" || { echo "$s $l: no $k"; return 1; }
      done
    done
  done
}

@test "every key of the two skills is used by the skill and has a value" {
  for s in direction-new direction-assign; do
    for l in en ru; do
      for k in $(grep -E '^## ' "$ROOT/skills/$s/locales/$l.md" | sed 's/^## //'); do
        grep -qF "\`$k\`" "$ROOT/skills/$s/SKILL.md" || { echo "$s $l: $k is never used"; return 1; }
      done
    done
  done
}

@test "direction-assign and direction-new have a command and a visible Codex entry" {
  for s in direction-new direction-assign; do
    grep -qF "spine-toolkit:$s" "$ROOT/commands/$s.md" || { echo "commands/$s.md does not activate the skill"; return 1; }
    grep -qE '^description: ".* / .*"$' "$ROOT/commands/$s.md" || { echo "commands/$s.md has no bilingual description"; return 1; }
    [ -f "$ROOT/skills/$s/agents/openai.yaml" ] || { echo "no openai.yaml for $s"; return 1; }
  done
}

@test "auq_enable_directions reads the same in setup and direction-new" {
  for l in en ru; do
    for k in auq_enable_directions auq_enable_directions_options; do
      a="$(awk -v k="$k" '$0=="## "k{f=1;next} f&&/^## /{exit} f' "$ROOT/skills/setup/locales/$l.md")"
      b="$(awk -v k="$k" '$0=="## "k{f=1;next} f&&/^## /{exit} f' "$ROOT/skills/direction-new/locales/$l.md")"
      [ -n "$a" ] && [ -n "$b" ] || { echo "$l: $k is missing"; return 1; }
      [ "$a" = "$b" ] || { echo "$l: setup and direction-new differ on $k"; return 1; }
    done
  done
}

@test "the skills take option labels from the question's options key and name options by position" {
  for s in direction-new direction-assign; do
    f="$ROOT/skills/$s/SKILL.md"
    grep -qF '**Options.**' "$f" || { echo "$s: no statement of where the labels come from"; return 1; }
    grep -qF '`<key>_options`' "$f" || { echo "$s: does not name the options key"; return 1; }
    ! grep -qE 'options (are|is) `(Yes|No|Later|Write|none)' "$f" || { echo "$s: hard-codes option labels"; return 1; }
    for l in en ru; do
      for k in $(grep -E '^## auq_' "$ROOT/skills/$s/locales/$l.md" | sed 's/^## //' | grep -v '_options$'); do
        [ "$k" = auq_direction_pick ] && continue
        o="$(awk -v k="${k}_options" '$0=="## "k{f=1;next} f&&/^## /{exit} f&&NF' "$ROOT/skills/$s/locales/$l.md")"
        grep -qE '^.+ \| .+$' <<<"$o" || { echo "$s $l: $k has no options key"; return 1; }
      done
    done
  done
}

@test "direction-assign skips an assign call whose slug list is empty" {
  f="$ROOT/skills/direction-assign/SKILL.md"
  grep -qF 'skipped when its slug list is empty' "$f" || { echo "no rule for an empty slug list"; return 1; }
  grep -qF 'the `<name>` call as well as the `none` call' "$f" || { echo "the rule does not cover both calls"; return 1; }
}

@test "the SPINE.md template lists the direction commands" {
  for c in '/direction-new' '/direction-assign'; do
    [ "$(grep -c -- "$c" "$ROOT/templates/spine-md/en.md")" -ge 1 ] || { echo "template does not list $c"; return 1; }
  done
}

@test "the convention says /direction-assign takes one direction and asks which tasks go in" {
  row="$(grep -F '| `/direction-assign` |' "$CONV")"
  case "$row" in *'proposes a direction for each'*) echo "$row"; return 1 ;; esac
  grep -qF 'asks which of them go into it' <<<"$row" || { echo "$row"; return 1; }
}

@test "the off-state claim names the four silent subcommands, in the docs and the script" {
  grep -qF '`check` and `tasks` do nothing and exit 0' "$ROOT/docs/configuration.md"
  ! grep -qF 'does nothing and exits 0' "$ROOT/docs/configuration.md"
  grep -qF '`check` and `tasks` do nothing and exit 0' "$DS"
}

@test "the convention and the config docs say Tasks linked to a repository root keeps the plain folder" {
  grep -qF 'root of a git repository' "$CONV"
  grep -qF 'root of a git repository' "$ROOT/docs/configuration.md"
}

@test "direction-assign reports the first call's writes when the none call refuses" {
  f="$ROOT/skills/direction-assign/SKILL.md"
  grep -qF 'report_refused_after_write' "$f"
  for l in en ru; do
    grep -qx '## report_refused_after_write' "$ROOT/skills/direction-assign/locales/$l.md" || { echo "no key in $l"; return 1; }
  done
}

# ── finding the core root, and exit 2 of directions.sh for every caller ──────────────────────

@test "agent-tooling finds the core root through the registry and never by listing the cache" {
  sect="$(awk '/^## Plugin Roots And Templates/{f=1;next} f&&/^## /{exit} f' "$ROOT/conventions/agent-tooling.md")"
  for s in installed_plugins.json installPath projectPath 'scope: user' 'plugins/cache/' 'plugins/marketplaces/' Never; do
    grep -qF -- "$s" <<<"$sect" || { echo "missing: $s"; return 1; }
  done
}

@test "no skill looks for a template under a cached version" {
  ! grep -rnE 'plugins/cache/.*templates/' "$ROOT/skills" || return 1
  ! grep -rn 'plugins/marketplaces/' "$ROOT/skills" || return 1
}

@test "every caller of generate says what exit 2 means" {
  for f in "$ROOT/skills/task-new/SKILL.md" "$ROOT/skills/task-move/SKILL.md" "$ROOT"/skills/workflow-*/SKILL.md; do
    grep -qF 'directions.sh generate' "$f" || continue
    # the paragraph (blank-line separated) that first names directions.sh generate
    para="$(awk 'BEGIN{RS=""} /directions\.sh generate/{print; exit}' "$f")"
    grep -qi 'exit 2' <<<"$para" || { echo "no exit 2 in $f"; return 1; }
  done
}

@test "setup reads exit 2 of enable as a refusal too" {
  line="$(grep -F '`enable` refuses (`refused: <reason>`' "$ROOT/skills/setup/SKILL.md")"
  grep -qF 'exit 2' <<<"$line" || { echo "$line"; return 1; }
}

@test "the Done paragraph says exit 2 of check can be a message on stderr" {
  for f in "$ROOT"/skills/workflow-*/SKILL.md; do
    para="$(awk 'BEGIN{RS=""} /directions\.sh generate/{print; exit}' "$f")"
    [ -z "$para" ] && continue
    grep -qF 'on stderr' <<<"$para" || { echo "no stderr case in $f"; return 1; }
  done
}
