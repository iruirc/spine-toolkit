#!/usr/bin/env bats
# changed: sweep skills runtimes
# The stage gate used to come as a line of text ending in [Yes / Edit / No], and next to it other
# questions asked in other ways. The window, its option keys and the one-question rule are prose the
# model follows, so they are held here.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  SKILL="$ROOT/skills/orchestrator/SKILL.md"
}

manual_block() {
  awk '/^\*\*Manual\*\* \(default\)/{f=1} /^\*\*Auto\*\*/{exit} f' "$SKILL"
}

key_body() {   # <file> <key>
  awk -v k="## $2" '$0==k{f=1;next} f&&/^## /{exit} f' "$1"
}

@test "the gate's question carries no options and the stop option exists" {
  for l in en ru; do
    f="$ROOT/skills/orchestrator/locales/$l.md"
    body="$(key_body "$f" stage_done_prompt)"
    grep -qF '{stage}' <<<"$body" || { echo "$l.md: stage_done_prompt lost {stage}"; return 1; }
    ! grep -qF '[' <<<"$body" || { echo "$l.md: stage_done_prompt still carries options: $body"; return 1; }
    grep -qx '## stage_done_option_stop' "$f" || { echo "$l.md: no stage_done_option_stop"; return 1; }
  done
}

@test "Manual asks one window with continue, the Validation option, then stop" {
  block="$(manual_block)"
  [ -n "$block" ] || { echo "no Manual paragraph"; return 1; }
  for s in '`stage_done_option_continue`' '`known_failures_add_flaky`' '`known_failures_add_permanent`' \
           '`stage_done_option_stop`' 'status_cancelled_user_no'; do
    grep -qF -- "$s" <<<"$block" || { echo "Manual lost: $s"; return 1; }
  done
  at() { awk -v s="$1" '{i=index($0,s); if(i){print NR*100000+i; exit}}' <<<"$block"; }
  c="$(at '`stage_done_option_continue`')"; k="$(at '`known_failures_add_flaky`')"; s="$(at '`stage_done_option_stop`')"
  r="$(at '**After Validation: the owner can agree and repeat.**')"
  [ -n "$r" ] || { echo "Manual does not name the repeat of Validation"; return 1; }
  [ "$r" -lt "$c" ] && [ "$c" -lt "$k" ] && [ "$k" -lt "$s" ] \
    || { echo "options out of order: repeat=$r continue=$c flaky=$k stop=$s"; return 1; }
}

@test "Manual holds the four rules" {
  block="$(manual_block)"
  for s in '**The question comes last.**' '**One stop, one decision, one way to answer.**' \
           '**What the orchestrator noticed.**' '**Text in "Other".**' \
           'Nothing follows the window' 'no line to copy' 'nothing is written to `Run.json`'; do
    grep -qF -- "$s" <<<"$block" || { echo "Manual lost: $s"; return 1; }
  done
}

@test "only the orchestrator's locales hold the gate" {
  hits="$(cd "$ROOT" && grep -lx '## stage_done_prompt' skills/*/locales/*.md | sort)"
  [ "$hits" = "$(printf '%s\n' skills/orchestrator/locales/en.md skills/orchestrator/locales/ru.md)" ] || { echo "the gate's key is also in: $hits"; return 1; }
}

@test "a workflow points at the orchestrator's gate and names its stop option" {
  for w in bug epic feature quick refactor research test; do
    f="$ROOT/skills/workflow-$w/SKILL.md"
    ! grep -qF '`stage_done_prompt` key from `locales/<lang>.md`' "$f" || { echo "workflow-$w reads the gate from its own locales"; return 1; }
    grep -qF 'Gating → **Manual**' "$f" || { echo "workflow-$w does not point at the orchestrator's gate"; return 1; }
    ! grep -qF 'forwarded a `No`' "$f" || { echo "workflow-$w still names No"; return 1; }
    for l in en ru; do
      ! key_body "$ROOT/skills/workflow-$w/locales/$l.md" status_cancelled_user_no | grep -qF '`No`' \
        || { echo "workflow-$w/$l.md: status_cancelled_user_no still names No"; return 1; }
    done
  done
}

@test "no locale carries options in brackets" {
  hits="$(grep -nE '\[[^]]*[^ ] ?[/|] ?[^ ][^]]*\]' "$ROOT"/skills/*/locales/*.md | grep -vE '\]\(' || true)"
  [ -z "$hits" ] || { echo "options in a question's text:"; echo "$hits"; return 1; }
}

@test "the bracket guard catches unspaced and piped lists" {
  for t in '[Yes / No]' '[Yes/No]' '[A | B]' '[A|B]'; do
    grep -qE '\[[^]]*[^ ] ?[/|] ?[^ ][^]]*\]' <<<"Go on? $t" || { echo "the guard misses $t"; return 1; }
  done
}

@test "no question key carries its options on its own last line" {
  for f in "$ROOT"/skills/*/locales/*.md; do
    for k in $(grep -E '^## auq_' "$f" | sed 's/^## //' | grep -v '_options$'); do
      last="$(awk -v k="$k" '$0=="## "k{f=1;next} f&&/^## /{exit} f&&NF{l=$0} END{print l}' "$f")"
      ! grep -qE '^[^ :|]+: .+ \| .+$' <<<"$last" || { echo "${f#$ROOT/}: $k carries its options: $last"; return 1; }
    done
  done
}

@test "Manual reads a typed reply without a window as it reads Other" {
  block="$(manual_block)"
  grep -qF 'neither the number nor the label of an option' <<<"$block" || { echo "Manual does not say how a typed reply is read"; return 1; }
}

@test "setup asks its two yes-or-no questions with option keys" {
  for l in en ru; do
    for k in auq_create_tasks_structure_options auq_create_docs_map_options; do
      grep -qx "## $k" "$ROOT/skills/setup/locales/$l.md" || { echo "$l.md: no $k"; return 1; }
    done
  done
  for k in auq_create_tasks_structure_options auq_create_docs_map_options; do
    grep -qF "\`$k\`" "$ROOT/skills/setup/SKILL.md" || { echo "setup does not name $k"; return 1; }
  done
  for k in auq_create_tasks_structure_options auq_create_docs_map_options; do
    [ "$(key_body "$ROOT/skills/setup/locales/en.md" $k | sed '/^$/d')" = 'Yes | No' ] || { echo "en.md: $k is not Yes | No"; return 1; }
    ru="$(key_body "$ROOT/skills/setup/locales/ru.md" $k | sed '/^$/d')"
    grep -qE '^[^|]+ \| [^|]+$' <<<"$ru" && [ "$ru" != 'Yes | No' ] || { echo "ru.md: $k is not two Russian labels: $ru"; return 1; }
  done
}

@test "What the orchestrator noticed marks the option its advice leads to" {
  block="$(manual_block)"
  item="$(grep -F -- '- **What the orchestrator noticed.**' <<<"$block")"
  [ -n "$item" ] || { echo "no What the orchestrator noticed item"; return 1; }
  for s in '`auq_stage_recovery_recommended_suffix`' 'never by looking for' 'keep their order' 'no mark' \
           '`stage_done_option_continue_gated`' '`round_validation_failed_prompt`' \
           '`leftovers_prompt`' '`fix_choice_auq_action_question`' '`fix_choice_auq_recommended`' \
           'the fixed text of a key is not advice' 'The window that follows marks the option the advice leads to' \
           'the other options carry no description' '**A setting is not retyped.**' 'among them' \
           '`stage_done_prompt_with_questions`' '`stage_done_prompt_unparsed_questions`'; do
    grep -qF -- "$s" <<<"$item" || { echo "the item lost: $s"; return 1; }
  done
  manual="$(grep -F -- '**Manual** (default)' <<<"$block")"
  grep -qF '**What the orchestrator noticed.**' <<<"$manual" || { echo "Manual does not point at the item"; return 1; }
  grep -qF 'none of them carries a recommended mark' "$SKILL" || { echo "fix_choice lost its ban on marked actions"; return 1; }
}
