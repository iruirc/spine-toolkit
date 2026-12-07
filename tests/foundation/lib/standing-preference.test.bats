#!/usr/bin/env bats
# changed: sweep skills conventions
# A standing preference the orchestrator knew from outside the typed message — its memory, an
# earlier conversation — came out as a line for the owner to retype at every gate. Resolution step
# 3.5 offers to write it once into a settings file instead. The step, its window and the Gating rule
# are prose the model follows, so they are held here.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  SKILL="$ROOT/skills/orchestrator/SKILL.md"
  EPIC="$ROOT/skills/orchestrator/references/epic.md"
}

key_body() {   # <file> <key>
  awk -v k="## $2" '$0==k{f=1;next} f&&/^## /{exit} f' "$1"
}

step_block() {
  awk '/^3\.5\./{f=1} /^4\. Resolve stack/{exit} f' "$SKILL"
}

manual_block() {
  awk '/^\*\*Manual\*\* \(default\)/{f=1} /^\*\*Auto\*\*/{exit} f' "$SKILL"
}

pos() {   # <text> <needle> — byte offset of the first match, or nothing
  grep -bo -F -- "$2" <<<"$1" | head -1 | cut -d: -f1
}

@test "step 3.5 sits between the settings and the stack" {
  block="$(step_block)"
  [ -n "$block" ] || { echo "no step 3.5 before '4. Resolve stack'"; return 1; }
}

@test "step 3.5 names its three conditions" {
  block="$(step_block)"
  for w in 'conventions/task-settings.md' 'sources' '`run`' 'standing' 'memory'; do
    grep -qF -- "$w" <<<"$block" || { echo "step 3.5 lacks: $w"; return 1; }
  done
}

@test "the window's options come in order project, task, skip" {
  block="$(step_block)"
  grep -qF '`auq_standing_preference_question`' <<<"$block" || { echo "no question key"; return 1; }
  p="$(pos "$block" '`auq_standing_preference_project`')"
  t="$(pos "$block" '`auq_standing_preference_task`')"
  s="$(pos "$block" '`auq_standing_preference_skip`')"
  [ -n "$p" ] && [ -n "$t" ] && [ -n "$s" ] || { echo "an option key is missing: $p $t $s"; return 1; }
  [ "$p" -lt "$t" ] && [ "$t" -lt "$s" ] || { echo "order is not project, task, skip: $p $t $s"; return 1; }
}

@test "a pick writes through the script, commits and resolves again" {
  block="$(step_block)"
  grep -qE 'resolve-settings\.sh"? write' <<<"$block" || { echo "no resolve-settings.sh write"; return 1; }
  for w in '--to project' '--to task' 'conventions/commit-messages.md'; do
    grep -qF -- "$w" <<<"$block" || { echo "step 3.5 lacks: $w"; return 1; }
  done
  grep -qE 'resolve-settings\.sh"? json' <<<"$block" || { echo "no second json call"; return 1; }
}

@test "auto prints a line and writes nothing" {
  block="$(step_block)"
  grep -qF '`info_standing_preference_auto`' <<<"$block" || { echo "no auto line"; return 1; }
  grep -qE '`auto` → no window, nothing written' <<<"$block" || { echo "auto does not say nothing is written"; return 1; }
  grep -qF 'nothing is written to `Run.json`' <<<"$block" || { echo "step 3.5 does not keep Run.json out"; return 1; }
}

@test "the write takes the json key and the preference, never the resolved value" {
  block="$(step_block)"
  grep -qF -- '--set <key>=<preference>' <<<"$block" || { echo "write template is not --set <key>=<preference>"; return 1; }
  ! grep -qF -- '--set <field>' <<<"$block" || { echo "write template still uses <field>"; return 1; }
  grep -qF 'the value written is `{preference}`, never `{value}`' <<<"$block" || { echo "no rule on the value written"; return 1; }
}

@test "a write is offered only into the field's source or a file above it" {
  block="$(step_block)"
  grep -qF "a write is offered only into a file that is the field's source or ranks above it" <<<"$block" \
    || { echo "no ranking rule"; return 1; }
  grep -qF 'run → `Task.md` → the epic'"'"'s `Task.md` → the project config → default' <<<"$block" \
    || { echo "the chain is not named"; return 1; }
  grep -qF '`auq_standing_preference_project` — when the source is `project` or `default`' <<<"$block" \
    || { echo "project option's condition missing"; return 1; }
  grep -qF 'any source but `task`' <<<"$block" || { echo "the .step condition is missing"; return 1; }
  grep -qF 'neither write option left' <<<"$block" || { echo "no rule for no write option"; return 1; }
}

@test "the keys exist in both locales with their placeholders" {
  for l in en ru; do
    f="$ROOT/skills/orchestrator/locales/$l.md"
    q="$(key_body "$f" auq_standing_preference_question)"
    for p in '{field}' '{value}' '{source}' '{preference}' '{origin}'; do
      grep -qF "$p" <<<"$q" || { echo "$l.md: question lacks $p"; return 1; }
    done
    a="$(key_body "$f" info_standing_preference_auto)"
    for p in '{field}' '{value}' '{source}' '{preference}'; do
      grep -qF "$p" <<<"$a" || { echo "$l.md: auto line lacks $p"; return 1; }
    done
    for k in auq_standing_preference_project auq_standing_preference_task auq_standing_preference_skip; do
      grep -qx "## $k" "$f" || { echo "$l.md: no $k"; return 1; }
    done
  done
}

@test "Gating offers no line to retype a setting" {
  block="$(manual_block)"
  grep -qF '3.5' <<<"$block" || { echo "Manual does not point at step 3.5"; return 1; }
  grep -qF 'retype' <<<"$block" || { echo "Manual does not forbid a line to retype"; return 1; }
}

@test "an epic's window writes the epic's Task.md" {
  para="$(awk '/^\*\*The standing preference\.\*\*/{f=1} f&&/^$/{exit} f' "$EPIC")"
  grep -qF 'auq_standing_preference_task' <<<"$para" || { echo "no task option in the epic paragraph"; return 1; }
  grep -qF 'once per run of an epic' <<<"$para" || { echo "not once per epic run"; return 1; }
  grep -qF 'source `task` — keeps its value' <<<"$para" || { echo "a step with source task is not kept"; return 1; }
}

@test "the contract's drive_app paragraph has no \"nothing to drive\"" {
  line="$(grep -m1 -F '`drive_app` — ' "$SKILL")"
  [ -n "$line" ] || { echo "no drive_app paragraph in the contract"; return 1; }
  ! grep -qF 'nothing to drive' <<<"$line" || { echo "off is still described as nothing to drive"; return 1; }
  grep -qF 'ManualChecks.md' <<<"$line" || { echo "off does not send the checks to ManualChecks.md"; return 1; }
}
