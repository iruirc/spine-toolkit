#!/usr/bin/env bats
# The texts that lay out and read the Work root: /setup asks where the tasks live and stops on a
# missing Work link, task-status warns about the old Tasks layout, and the documents and the config
# template describe the Work root rather than the old `Tasks` default.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  SETUP="$ROOT/skills/setup/SKILL.md"
  STATUS="$ROOT/skills/task-status/SKILL.md"
}

# One numbered step of setup's Algorithm block, up to the next numbered step.
algorithm_step() {
  awk -v n="$1" '$0 ~ ("^" n "[.] ") {f=1; print; next} f && /^[0-9]+[a-z]?[.] / {exit} f' "$SETUP"
}

# The body of a locale key, heading excluded.
key_body() { awk -v k="$1" '$0=="## "k{f=1;next} f&&/^## /{exit} f' "$2"; }

@test "every new setup key is in both locales and named in setup" {
  for key in auq_work_location auq_work_location_options auq_work_path auq_work_link auq_work_link_options \
      auq_create_work_link auq_create_work_link_options tasks_status_work_refused \
      tasks_status_work_link_missing tasks_status_work_link_broken report_work_link_commit report_work_link_ignore \
      report_legacy_tasks_layout report_tasks_commit_in_repo; do
    for l in en ru; do
      grep -qxF "## $key" "$ROOT/skills/setup/locales/$l.md" || { echo "$l.md has no $key"; return 1; }
    done
    grep -qF "\`$key\`" "$SETUP" || { echo "setup does not name $key"; return 1; }
  done
}

@test "the location and link questions offer three and two answers" {
  for l in en ru; do
    f="$ROOT/skills/setup/locales/$l.md"
    [ "$(key_body auq_work_location_options "$f" | grep -v '^$' | awk -F' \\| ' '{print NF}')" = 3 ] \
      || { echo "$l: auq_work_location_options is not three answers"; return 1; }
    [ "$(key_body auq_work_link_options "$f" | grep -v '^$' | awk -F' \\| ' '{print NF}')" = 2 ] \
      || { echo "$l: auq_work_link_options is not two answers"; return 1; }
    key_body auq_work_link_options "$f" | grep -v '^$' | awk -F' \\| ' '{print $1}' | grep -qF '`.gitignore`' \
      || { echo "$l: the first link answer is not the ignored one"; return 1; }
    key_body auq_create_work_link "$f" | grep -qF '{target}' || { echo "$l: auq_create_work_link takes no {target}"; return 1; }
    for key in tasks_status_work_refused tasks_status_work_link_broken; do
      key_body "$key" "$f" | grep -qF '{reason}' || { echo "$l: $key takes no {reason}"; return 1; }
    done
    key_body report_legacy_tasks_layout "$f" | grep -qF 'docs/configuration.md' \
      || { echo "$l: the legacy note does not point at docs/configuration.md"; return 1; }
  done
}

@test "the Input of setup answers the location and the link" {
  input="$(awk '/^## Input$/{f=1;next} f&&/^## /{exit} f' "$SETUP")"
  grep -qE '^work[[:space:]]+= folder \| folder-ignored \| <path> \| skip[[:space:]]' <<<"$input" || { echo "no work field"; return 1; }
  grep -qE '^work_link[[:space:]]+= commit \| ignore[[:space:]]' <<<"$input" || { echo "no work_link field"; return 1; }
}

@test "step 6 lays the root out through the scripts and stops on a missing link" {
  step="$(algorithm_step 6)"
  [ -n "$step" ] || { echo "no step 6"; return 1; }
  for want in 'resolve-settings.sh tasks-layout' 'resolve-settings.sh tasks-root' 'work-root.sh init' \
      'work-root.sh check' 'work-root.sh link' '`missing-link`' '`work = ' '`work = skip`' '`work_link = ' 'skip steps 6 and 6a'; do
    grep -qF -- "$want" <<<"$step" || { echo "step 6 lacks $want"; return 1; }
  done
  ! grep -qF 'Setup writes no `Tasks:` line and asks for none' "$SETUP" || { echo "the old sentence is still there"; return 1; }
  layout_at="$(grep -n 'tasks-layout' <<<"$step" | head -1 | cut -d: -f1)"
  mkdir_at="$(grep -n 'mkdir -p' <<<"$step" | head -1 | cut -d: -f1)"
  [ "$layout_at" -lt "$mkdir_at" ] || { echo "the location question comes after the folders"; return 1; }
}

@test "task-status warns about the old layout in step 0" {
  for l in en ru; do
    grep -qxF '## warn_legacy_tasks_layout' "$ROOT/skills/task-status/locales/$l.md" || { echo "$l.md has no warn_legacy_tasks_layout"; return 1; }
  done
  step0="$(awk '/^0[.] /{f=1} f&&/^1[.] /{exit} f' "$STATUS")"
  grep -qF 'resolve-settings.sh tasks-layout' <<<"$step0" || { echo "step 0 runs no tasks-layout"; return 1; }
  grep -qF '`warn_legacy_tasks_layout`' <<<"$step0" || { echo "step 0 names no warning key"; return 1; }
}

@test "step 0 of the task skills names every refusal of the task root" {
  local skills=("$ROOT/skills/task-new/SKILL.md" "$ROOT/skills/task-move/SKILL.md" "$STATUS" \
      "$ROOT/skills/direction-new/SKILL.md" "$ROOT/skills/direction-assign/SKILL.md")
  for f in "${skills[@]}"; do
    grep -qF 'a `Tasks:` or `Work:` line, or a declared `Work` link that is not in place' "$f" \
      || { echo "$f: step 0 names only the Tasks line"; return 1; }
    ! grep -qF 'the `- Tasks:` line is refused' "$f" || { echo "$f: the old wording is left"; return 1; }
  done
}

@test "the configuration doc describes the Work line and keeps the old layouts apart" {
  doc="$ROOT/docs/configuration.md"
  grep -qF -- '- Work: /Work -> ' "$doc" || { echo "no Work line with an arrow"; return 1; }
  ! grep -qF '`/setup` never writes the line' "$doc" || { echo "the doc still says setup never writes the line"; return 1; }
  grep -qE '^#+ Older layouts$' "$doc" || { echo "no Older layouts section"; return 1; }
  grep -qF 'work-root.sh' "$doc" || { echo "the doc does not name work-root.sh"; return 1; }
}

@test "the directions convention defaults to <Work>/directions" {
  conv="$ROOT/conventions/directions.md"
  grep -qF '`<Work>/directions`' "$conv" || { echo "no <Work>/directions default"; return 1; }
  ! grep -qF 'the default is `/Directions`, or' "$conv" || { echo "the old default is left"; return 1; }
}

@test "the task-settings convention gives the order of the task root" {
  grep -qF '`<Work>/tasks`' "$ROOT/conventions/task-settings.md" || { echo "the definition has no <Work>/tasks"; return 1; }
}

@test "the config template shows a Work line, not a Tasks line, among the examples" {
  tpl="$ROOT/templates/spine-md/en.md"
  grep -qF '"- Work: /Work -> ../x-tasks"' "$tpl" || { echo "no Work example"; return 1; }
  ! grep -qF '"- Tasks: /Tasks"' "$tpl" || { echo "the Tasks example is left"; return 1; }
}
