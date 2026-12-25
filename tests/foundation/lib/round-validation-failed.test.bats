#!/usr/bin/env bats
# changed: sweep skills conventions workflows
# A fix round whose Validation fails inside the task gets a stop of its own in manual: redo the round
# with those failures, revert the round and leave its findings, or stop. The round backs up
# Validation.md, so the copy that stood before it is there for the revert to put back. Where the
# owner's consent can cover every cause of the FAILED, that stop and the one after a plain Validation
# open with one more option, which records the consent and repeats Validation. These hold the
# orchestrator to both.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  S="$ROOT/skills/orchestrator/SKILL.md"
  L="$ROOT/skills/orchestrator/locales"
}

# A Russian string as \uXXXX escapes: no Cyrillic outside *.ru.md.
unescape() { python3 -c 'import sys; print(sys.argv[1].encode("ascii").decode("unicode_escape"))' "$1"; }
section() { awk -v h="## $2" '$0==h{f=1;next} f&&/^## /{exit} f' "$1"; }
key() { awk -v h="## $2" '$0==h{f=1;next} f&&/^## /{exit} f' "$L/$1.md"; }
# A bold-titled paragraph of Gating, up to the next line that opens with a bold title.
para() { section "$S" 'Gating' | awk -v h="$1" 'index($0,h)==1{f=1;print;next} f&&/^\*\*/{exit} f'; }

REPEAT='**After Validation: the owner can agree and repeat.**'
KEYS="round_validation_failed_info round_validation_failed_prompt round_validation_failed_redo
round_validation_failed_revert round_validation_failed_stop round_revert_dirty round_revert_conflict info_round_reverted round_revert_rollback_failed"

@test "the nine keys exist in both locales, non-empty, with the same placeholders" {
  for k in $KEYS; do
    en="$(key en "$k")"; ru="$(key ru "$k")"
    [ -n "$(tr -d '[:space:]' <<<"$en")" ] || { echo "en: $k empty or missing"; return 1; }
    [ -n "$(tr -d '[:space:]' <<<"$ru")" ] || { echo "ru: $k empty or missing"; return 1; }
    pe="$(grep -o '{[a-z_]*}' <<<"$en" | sort -u | tr '\n' ' ')"
    pr="$(grep -o '{[a-z_]*}' <<<"$ru" | sort -u | tr '\n' ' ')"
    [ "$pe" = "$pr" ] || { echo "$k: en has '$pe', ru has '$pr'"; return 1; }
  done
  [ "$(key ru round_validation_failed_stop)" = "$(unescape '\u0421\u0442\u043e\u043f')" ] || { echo "ru stop text"; return 1; }
}

@test "a round's FAILED inside the task goes to its own stop" {
  d="$(section "$S" 'Gating' | grep -F -- '- **A fix round runs as one dispatch.**')"
  grep -qF '**After Validation: a fix round did not pass.**' <<<"$d" || { echo "the one-dispatch item does not name the stop"; return 1; }
  p="$(para '**After Validation: a fix round did not pass.**')"
  [ -n "$p" ] || { echo "no paragraph"; return 1; }
  for f in round_validation_failed_info round_validation_failed_prompt round_validation_failed_redo \
           round_validation_failed_revert round_validation_failed_stop 'round-revert.sh" check' \
           'round-revert.sh" apply' 'round-revert.sh" green' redo_after_validation '⏭️ left by owner' 'Questions.md' \
           round_revert_dirty round_revert_conflict round_revert_rollback_failed info_round_reverted stage_done_prompt known_failures_outside \
           'status_cancelled_user_no' 'rollback-failed' 'Exit 2 from any of the three `round-revert.sh` calls' \
           'line 1 of `<task dir>/Review.md`'; do
    grep -qF -- "$f" <<<"$p" || { echo "the stop lost: $f"; return 1; }
  done
  # The three paragraphs after Validation stand in this order.
  order="$(section "$S" 'Gating' | grep -oE '^\*\*After Validation: [^*]*\*\*' | tr '\n' ' ')"
  [ "$order" = "**After Validation: failures outside the task.** $REPEAT **After Validation: a fix round did not pass.** " ] \
    || { echo "the paragraphs after Validation: $order"; return 1; }
}

@test "the stop offers no numbered options and no line to copy" {
  grep -qF 'no numbers and no line to copy' <<<"$(para '**After Validation: a fix round did not pass.**')" \
    || { echo "the paragraph does not say it"; return 1; }
  for l in en ru; do
    t="$(key "$l" round_validation_failed_info)"
    ! grep -qF '`' <<<"$t" || { echo "$l: a backtick in the info text"; return 1; }
    ! grep -qE '[0-9][.)]' <<<"$t" || { echo "$l: a numbered option in the info text"; return 1; }
  done
}

@test "a stopped round shows the stop again" {
  i="$(section "$S" 'State Detection' | grep -F '**A round whose Validation failed.**')"
  [ -n "$i" ] || { echo "no State Detection item"; return 1; }
  for f in '[VALIDATION_STATUS] = FAILED' 'is ticked or already carries a line that starts with `→` or `⏭️`' '⏸️' \
           '**After Validation: a fix round did not pass.**' 'verification checkboxes' 'does not show it again'; do
    grep -qF -- "$f" <<<"$i" || { echo "State Detection item lost: $f"; return 1; }
  done
  # Item 6 takes only a finding the owner has not decided on: one a go-on marked is not its.
  six="$(section "$S" 'State Detection' | grep -F '**A paused fix round.**')"
  for f in 'unticked finding item' 'no line that starts with `→` or `⏭️`' 'verification checkboxes'; do
    grep -qF -- "$f" <<<"$six" || { echo "item 6 lost: $f"; return 1; }
  done
}

@test "the revert leaves alone the findings an earlier stop already decided" {
  p="$(para '**After Validation: a fix round did not pass.**')"
  for f in 'every finding item the round ticked is unticked' \
           'An item that already carries a line starting with `→` or `⏭️` stays as it is' \
           'apply` repeats the check' 'go the way of step 1' \
           'the ids of the ticked finding items' 'verbatim from `Review.md`, as step 6 of **The fix choice.** requires' \
           'committed as the orchestrator'"'"'s other records are' \
           'the owner asks for the redo or the revert in words'; do
    grep -qF -- "$f" <<<"$p" || { echo "the stop lost: $f"; return 1; }
  done
  grep -qF '`[VALIDATED_COMMIT]` sha, in every repository of the round' <<<"$p" || { echo "step 4 does not say which copy green takes"; return 1; }
  grep -F '**Invariant:** workflow-* never receives empty fields' "$S" | grep -qF 'redo_after_validation' \
    || { echo "the invariant does not let redo_after_validation be empty"; return 1; }
  for l in en ru; do
    grep -qF 'REVIEWED_COMMIT' <<<"$(key "$l" round_revert_dirty)" || { echo "$l: round_revert_dirty does not cover unknown"; return 1; }
  done
}

@test "the round backs up Validation.md" {
  grep -E '^\| `fix-review` \|' "$ROOT/skills/orchestrator/references/restart.md" | grep -qF '`Validation.md`' \
    || { echo "the fix-review row does not archive Validation.md"; return 1; }
  d="$(section "$S" 'Gating' | grep -F 'A `fix-review` carries `fix_findings`')"
  grep -qF 'when they exist, `Validation.md` and `Done.md` into `_archive/`' <<<"$d" \
    || { echo "the step before a fix-review dispatch does not back up Validation.md"; return 1; }
  grep -qF 'put all their paths in `archive_paths`' <<<"$d" || { echo "the backup paths are not all in archive_paths"; return 1; }
}

@test "a typed redo of the round phase carries the failure only while the stop holds" {
  m="$(section "$S" 'Stage Management')"
  r="$(grep -F 'redo phase R2' <<<"$m")"
  [ -n "$r" ] || { echo "no trigger row for redo phase R2"; return 1; }
  for f in '`fix-review`' 'redo_after_validation' 'otherwise as `redo` of a phase' 'otherwise `<stage>:phase=R2`' \
           'otherwise `single` (at the phase level)'; do
    grep -qF -- "$f" <<<"$r" || { echo "trigger row lost: $f"; return 1; }
  done
}

# ── the owner agrees and Validation is repeated ─────────────────────────────

# holds <text> <what it is> <fixed string>…: every string is in the text.
holds() {
  local text="$1" what="$2" f; shift 2
  [ -n "$text" ] || { echo "$what: not found"; return 1; }
  for f in "$@"; do grep -qF -- "$f" <<<"$text" || { echo "$what lost: $f"; return 1; }; done
}

@test "the four repeat keys are in both locales with the same placeholders" {
  while read -r k want; do
    for l in en ru; do
      got="$(key "$l" "$k" | grep -o '{[a-z_]*}' | sort -u | tr '\n' ' ')"
      [ "$got" = "$want " ] || { echo "$l: $k has '$got', not '$want'"; return 1; }
    done
  done <<'KEYS'
validation_repeat_info {failures} {reason}
validation_repeat_accept {entries}
validation_repeat_rerun {how}
validation_repeat_both {entries} {how}
KEYS
}

@test "the round's question does not say that the round broke the tests" {
  ! key en round_validation_failed_prompt | grep -qiF 'broke' || { echo "en: the question still blames the round"; return 1; }
  ! key ru round_validation_failed_prompt | grep -qF "$(unescape '\u0441\u043b\u043e\u043c\u0430\u043b')" \
    || { echo "ru: the question still blames the round"; return 1; }
  for l in en ru; do
    holds "$(key "$l" round_validation_failed_prompt)" "$l: the question" 'R{n}' 'Validation' || return 1
  done
}

@test "the old name of the round's stop is nowhere, nor is the claim it made" {
  hits="$(cd "$ROOT" && grep -rnF -e 'a fix round broke' -e 'broke what the task' skills conventions workflows workflow-src || true)"
  [ -z "$hits" ] || { echo "$hits" | cut -c1-200; return 1; }
  p="$(para '**After Validation: a fix round did not pass.**')"
  holds "$p" "the revert's message" 'that Validation did not pass after it' || return 1
  ! grep -qF 'it broke the tests' <<<"$p" || { echo "the revert's message still says the change broke the tests"; return 1; }
}

@test "the repeat is offered only in manual and only when a consent covers the whole FAILED" {
  p="$(para "$REPEAT")"
  holds "$p" 'the paragraph' '`manual`' '`validation_status` is `FAILED`' '`repeatable`' '`known_inside`' '`rerun_with`' \
    '`validation_repeat_info`' '`validation_repeat_accept`' '`validation_repeat_rerun`' '`validation_repeat_both`' \
    '`auq_stage_recovery_recommended_suffix`' '`[FAILED_COMMIT]`' '**Rerun with:**' '## Known inside the task' \
    'Method B' '`auto`: unchanged' 'never beside `known_failures_add_permanent`' 'announce `warn_run_file_tracked`' || return 1
  holds "$(section "$S" 'Gating' | grep -F -- '- **What the orchestrator noticed.**')" 'What the orchestrator noticed' "$REPEAT"
}

@test "the repeat comes first: four options after a round, before continue in the stage gate" {
  p="$(para '**After Validation: a fix round did not pass.**')"
  holds "$p" "the round's window" "$REPEAT" 'four options' || return 1
  p="$(para "$REPEAT")"
  holds "$p" 'the paragraph' 'the repeat, `round_validation_failed_redo`, `round_validation_failed_revert`, `round_validation_failed_stop`' || return 1
  m="$(section "$S" 'Gating' | grep -F -- '**Manual** (default)')"
  before="${m%%'`stage_done_option_continue`'*}"
  holds "$before" 'the options of the stage gate before continue' "$REPEAT"
}

@test "the consent is written into a Run.json that outlives a failed repeat" {
  p="$(para "$REPEAT")"
  holds "$p" 'the paragraph' 'run-file.sh init' 'run-file.sh set-range' 'accept-validation' '--failures' '--rerun' \
    'without `outcome`' 'never a `known` one' "the run's own range" || return 1
  i="$(awk '{x=index($0,"run-file.sh init"); if(x){print NR*100000+x; exit}}' <<<"$p")"
  a="$(awk '{x=index($0,"accept-validation <task dir>"); if(x){print NR*100000+x; exit}}' <<<"$p")"
  [ -n "$a" ] && [ "$i" -lt "$a" ] || { echo "the file is not made before the consent: init=$i accept=$a"; return 1; }
  d="$(section "$S" "The run's own words" | awk '/^- \*\*Deleted\*\*/{f=1;print;next} f&&/^- /{exit} f' | tr '\n' ' ' | tr -s ' ')"
  holds "$d" 'Deleted' "$REPEAT" 'until its window is answered'
}

@test "the repeat is a redo of Validation, up to Review after a round and alone otherwise" {
  p="$(para "$REPEAT")"
  holds "$p" 'the paragraph' '_archive/' 'Questions.md' '`action = redo`' '`stage_target = Validation`' \
    '`stage_scope = forward`, `end_stage: Review`' '`stage_scope = single`' 'the same `n`' 'the registry is not written' || return 1
  holds "$(para '**After Validation: a fix round did not pass.**')" "the round's stop" 'or the repeat' || return 1
  holds "$(section "$S" 'Gating' | grep -F -- '- **A fix round runs as one dispatch.**')" 'the one-dispatch item' "$REPEAT"
}

@test "a known or accepted failure inside the task is no cause of a FAILED" {
  t='`known` and `accepted` rows of `## Known inside the task`'
  holds "$(para '**After Validation: a fix round did not pass.**')" "the round's stop" "$t" || return 1
  holds "$(para '**After Validation: failures outside the task.**' | grep -F 'gets the option `known_failures_add_permanent`')" \
    'the permanent offer' "$t" 'every failure that made it so' || return 1
  holds "$(section "$S" 'Gating' | grep -F -- '- **A fix round runs as one dispatch.**')" 'the one-dispatch item' "$t" || return 1
  holds "$(tr '\n' ' ' <"$ROOT/conventions/known-failures.md" | tr -s ' ')" 'the convention' 'every failure that made it so' \
    'a `known` or `accepted` failure inside'
}

@test "a new session shows the window again while no code changed" {
  # The item with its conditions, up to the next bold paragraph.
  i="$(section "$S" 'State Detection' | awk 'index($0,"**A failed Validation the owner can repeat.**"){f=1;print;next} f&&/^\*\*/{exit} f')"
  holds "$i" 'the State Detection item' '`manual`' '`continue`' '[VALIDATION_STATUS] = FAILED' '`[FAILED_COMMIT]`' \
    '--since failed' 'checked before item 1' 'before item 8' 'item 6' 'R<n>' '`stage_done_prompt`' "$REPEAT" \
    '**After Validation: a fix round did not pass.**' '**Went past:**' || return 1
  n="${i%%.*}"
  holds "$(section "$S" 'State Detection' | grep -F '**A round whose Validation failed.**')" 'item 8' "item $n goes first"
}

@test "the contract documents the consent and may leave it out" {
  o="$(section "$S" 'Outbound Contract')"
  holds "$(grep -E '^`validation_accepted`' <<<"$o")" 'the field' 'run-file.sh contract' 'as `gates` is' 'left out' 'Method B' || return 1
  holds "$(grep -F '**Invariant:** workflow-* never receives empty fields' <<<"$o")" 'the invariant' '`validation_accepted`' || return 1
  holds "$(section "$S" "The run's own words" | awk '/^\*\*Every dispatch\.\*\*/{f=1} f&&/^$/{exit} f')" 'Every dispatch' '`validation_accepted`'
}

@test "what follows the repeat's Review is the round's own, so Done closes an interrupted catch-up" {
  holds "$(para "$REPEAT")" 'the paragraph' "what follows is the round's again" 'never `redo`' \
    'the continue to Done carries `action = fix-review`, `start_stage = Done`' \
    '`after_done` by whether `Done.md` exists' '`fix_round` is the `n` of the last `R<n>` row' \
    'read verbatim from `Review.md` before the repeat is dispatched' 'runs no `run-file.sh round`' \
    "as \`archive_paths\` the paths of the round's first dispatch"
}

@test "an earlier consent is not promised to outlive a range of Validation alone" {
  holds "$(para "$REPEAT")" 'the paragraph' 'unless that file went with its range' 'a `FAILED` that has no `repeatable`'
}

@test "a way that could not be run is withdrawn and announced before the window" {
  p="$(para "$REPEAT")"
  holds "$p" 'the paragraph' '`run-file.sh drop-rerun <task dir> --repository <repository> --module <module>`' \
    '`**Could not run:** <repository> <module> — <how> — <why>`' '`info_validation_way_dropped`' 'before any window' \
    'when it prints `dropped`' 'Resolution step 1.7' 'in `auto` too' 'no window is shown yet' \
    'with no question' 'unless all that made it so is a way that could not be run' || return 1
  holds "$(section "$S" 'Resolution Algorithm' | awk '/^1\.7\. /{f=1;print;next} f&&/^[0-9.]+\. /{exit} f')" 'step 1.7' \
    '**Could not run:**' 'before any backup' '**A way that could not be run.**' || return 1
  holds "$(section "$S" "The run's own words")" "the run's own words" '`run-file.sh drop-rerun`' || return 1
  for l in en ru; do
    got="$(key "$l" info_validation_way_dropped | grep -o '{[a-z_]*}' | sort -u | tr '\n' ' ')"
    [ "$got" = '{how} {module} ' ] || { echo "$l: info_validation_way_dropped has '$got'"; return 1; }
  done
}

@test "with nothing to agree to there is no repeat, in this session or a new one" {
  holds "$(para "$REPEAT" | grep -F -- '- **When it is offered.**')" 'when it is offered' \
    'neither an `ask` item nor a `rerun_with`' || return 1
  i="$(section "$S" 'State Detection' | awk 'index($0,"**A failed Validation the owner can repeat.**"){f=1;print;next} f&&/^\*\*/{exit} f')"
  holds "$i" 'the State Detection item' 'an `ask` row' 'a `**Rerun with:**` line'
}

@test "the consent is recorded while the red Validation.md is still in the task folder" {
  p="$(para "$REPEAT")"
  holds "$p" 'the paragraph' 'the commits of its `[FAILED_COMMIT]` lines' 'before step 3 and before the dispatch' \
    'committed code while the window was open' || return 1
}

@test "a Validation the owner went past does not bring its window back, and a typed repeat does" {
  holds "$(para "$REPEAT" | grep -F -- '- **Going past it.**')" 'going past it' '`**Went past:** owner, <date>`' \
    'starts at Review or Done' 'The next Validation rewrites the file' || return 1
  i="$(section "$S" 'State Detection' | awk 'index($0,"**A failed Validation the owner can repeat.**"){f=1;print;next} f&&/^\*\*/{exit} f')"
  holds "$i" 'the State Detection item' 'no line that starts with `**Went past:**`' || return 1
  [[ "$i" != *'--since done'* ]] || { echo "a finished task still hides the window"; return 1; }
  grep -qF '`**Went past:** owner, <date>`' "$ROOT/skills/task-documents/SKILL.md"
}

@test "after a round the same failures are not listed twice" {
  holds "$(para "$REPEAT" | grep -F -- '- **What is printed before it.**')" 'what is printed' \
    '`validation_repeat_info_round` with `{reason}` alone' || return 1
  for l in en ru; do
    got="$(key "$l" validation_repeat_info_round | grep -o '{[a-z_]*}' | sort -u | tr '\n' ' ')"
    [ "$got" = '{reason} ' ] || { echo "$l: '$got'"; return 1; }
  done
}

@test "going past the window also ends the stop of a round, and is written only for a dispatch that goes out" {
  holds "$(section "$S" 'State Detection' | grep -F '**A round whose Validation failed.**')" 'item 8' \
    'no line that starts with `**Went past:**`' || return 1
  holds "$(para "$REPEAT" | grep -F -- '- **Going past it.**')" 'going past it' 'In either mode' \
    'after every question that can still end the run' 'items 11 and 8'
}

@test "a round Done has closed does not get the window of a round" {
  i="$(section "$S" 'State Detection' | awk 'index($0,"**A failed Validation the owner can repeat.**"){f=1;print;next} f&&/^\*\*/{exit} f')"
  holds "$i" 'the State Detection item' 'its `[REVIEW_FIXES]` is below `n`, the window is the one of' \
    'a round Done has already closed included'
}

@test "the repeat without a question needs every way withdrawn, and keeps the rest of the consent" {
  holds "$(para "$REPEAT" | grep -F -- '- **A way that could not be run.**')" 'a way that could not be run' \
    'takes both names from its `validation_accepted`' 'printed `dropped` for every one of them' 'A line with no `dropped` ends this' 'an owner gate still asks' || return 1
  d="$(section "$S" "The run's own words" | awk '/^- \*\*Deleted\*\*/{f=1;print;next} f&&/^- /{exit} f' | tr '\n' ' ' | tr -s ' ')"
  holds "$d" 'Deleted' '`**Could not run:**` lines' 'before that repeat returns'
}
