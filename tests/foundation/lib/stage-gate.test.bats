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
  [ "$c" -lt "$k" ] && [ "$k" -lt "$s" ] || { echo "options out of order: continue=$c flaky=$k stop=$s"; return 1; }
}

@test "Manual holds the four rules" {
  block="$(manual_block)"
  for s in '**The question comes last.**' '**One stop, one decision, one way to answer.**' \
           '**What the orchestrator noticed.**' '**Text in "Other".**' \
           'Nothing follows the window' 'no line to copy' 'nothing is written to `user_directive`'; do
    grep -qF -- "$s" <<<"$block" || { echo "Manual lost: $s"; return 1; }
  done
}
