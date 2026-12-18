#!/usr/bin/env bats
# changed: sweep skills
# The loop lives in the orchestrator: it picks the findings, counts the rounds and decides whether
# auto goes round again. These hold each of those decisions to its words.

load "$(dirname "$BATS_TEST_FILENAME")/../helpers/orchestrator-text"

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  S="$ROOT/skills/orchestrator/SKILL.md"
}

section() { awk -v h="## $2" '$0==h{f=1;next} f&&/^## /{exit} f' "$1"; }

@test "the contract carries fix-review and its three fields" {
  grep -qF '/ `catch-up` / `fix-review` |' "$S" || { echo "input contract enum"; return 1; }
  c="$(section "$S" 'Outbound Contract')"
  grep -qF 'action=run|continue|redo|restart|restart-full|catch-up|fix-review' <<<"$c" || { echo "example action"; return 1; }
  for f in 'fix_findings=[]' 'fix_round=0' 'after_done=false' '`fix_findings`, `fix_round`, `after_done` — filled only when `action=fix-review`'; do
    grep -qF "$f" <<<"$c" || { echo "outbound contract lost: $f"; return 1; }
  done
}

@test "fix-review starts at the code stage, needs CHANGES_REQUESTED and reads only the fixes" {
  r="$(section "$S" 'Resolution Algorithm')"
  for f in 'action=fix-review              → start at the code-changing stage' 'error_fix_review_nothing' \
           'task-ranges.sh" since <task dir> --action <action>'; do
    grep -qF "$f" <<<"$r" || { echo "resolution lost: $f"; return 1; }
  done
}

@test "Gating runs the loop in auto and asks in manual" {
  g="$(section "$S" 'Gating')"
  for f in '**After Review: `CHANGES_REQUESTED`.**' '`blocking_findings`' '### Findings' '**Critical** and **Major**' \
           'fewer than `fix_rounds`' 'info_fix_round' 'auq_fix_rounds_spent' '**The fix choice.**' \
           '`fix_rounds` does not apply' 'DISCUSSION'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
}

@test "Gating counts rounds from the last Done and numbers phases across the task" {
  g="$(section "$S" 'Gating')"
  grep -qF 'whose `<n>` is above the `[REVIEW_FIXES]` line of `Done.md`' <<<"$g" || { echo "round limit not reset by a Done"; return 1; }
  grep -qF 'below the last `Catch-up: commits after Done` row' <<<"$g" || { echo "round limit not reset by a catch-up"; return 1; }
  grep -qF 'every `R<n>` row of `Plan.md` plus one' <<<"$g" || { echo "fix_round is not task-wide"; return 1; }
  grep -qF 'rows of the `Plan.md` progress table whose id is `R<n>`' <<<"$g" || { echo "rounds not counted by id"; return 1; }
  grep -qF 'a row titled `Review fixes <n>` with no such id counts too' <<<"$g" || { echo "an older Plan.md lost its rounds"; return 1; }
}

@test "fix-review has its triggers, its rows and every key in both locales" {
  m="$(section "$S" 'Stage Management'; section "$ROOT/skills/orchestrator/references/restart.md" 'Stage Management')"
  grep -qF '| "fix review 026" | `fix-review` |' <<<"$m" || { echo "no trigger row"; return 1; }
  grep -qF '| `fix-review` |' <<<"$m" || { echo "no archival row"; return 1; }
  grep -qF 'goes on with `fix-review`' <<<"$m" || { echo "a stopped catch-up still resumes by catch-up"; return 1; }
  ru="$(python3 -c 'print("\"%s N\"" % "".join(map(chr, (0x438, 0x441, 0x43f, 0x440, 0x430, 0x432, 0x44c, 0x20, 0x43d, 0x430, 0x445, 0x43e, 0x434, 0x43a, 0x438))))')"
  sed -n '/^description:/,/^---$/p' "$S" | grep -qF "$ru" || { echo "no Russian trigger in the description"; return 1; }
  sed -n '/^description:/,/^---$/p' "$S" | grep -qF '"fix review N"' || { echo "no English trigger in the description"; return 1; }
  for l in en ru; do
    for k in error_fix_review_nothing info_fix_round auq_fix_rounds_spent info_round_no_code; do
      grep -qx "## $k" "$ROOT/skills/orchestrator/locales/$l.md" || { echo "$l: no $k"; return 1; }
    done
  done
}

@test "every Method B skill names fix-review and what it reads" {
  for p in bug feature refactor test; do
    f="$ROOT/skills/workflow-$p/SKILL.md"
    for s in '`fix-review`' '"Review fixes <n>"' '`fix_findings`' '`after_done`' 'row id `R<n>`'; do
      grep -qF "$s" "$f" || { echo "workflow-$p lost: $s"; return 1; }
    done
    grep -E '^- \*\*(Fix|Execute|Refactor|Write)\*\* — ' "$f" | grep -qF '`fix-review`' \
      || { echo "workflow-$p: the code-stage bullet does not name fix-review"; return 1; }
  done
}

@test "auto never runs more rounds than fix_rounds, whatever Plan.md shows" {
  g="$(section "$S" 'Gating')"
  for f in 'the `fix-review` rounds this session has dispatched for the task' 'whatever `Plan.md` shows' \
           'the fix phase went unrecorded' 'announce `warn_fix_round_unrecorded`' 'stop the loop with `auq_fix_rounds_spent`' \
           '`{n}` — the rounds spent plus one, not `fix_round`' '`{max}` — `fix_rounds`'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
  for l in en ru; do
    grep -qx '## warn_fix_round_unrecorded' "$ROOT/skills/orchestrator/locales/$l.md" || { echo "$l: no warn_fix_round_unrecorded"; return 1; }
  done
  awk '/^## warn_fix_round_unrecorded$/{f=1;next} f&&/^## /{exit} f' "$ROOT/skills/orchestrator/locales/en.md" | grep -qF '`R{n}`' || { echo "warn_fix_round_unrecorded does not name the R row"; return 1; }
}

@test "the fix-review precondition holds on its first dispatch, and every dispatch counts its ranges afresh" {
  r="$(section "$S" 'Resolution Algorithm')"
  for f in "checked on the round's dispatch, before its code stage" 'does not re-check it' \
           'It runs at every dispatch, so a' 'Review dispatched on its own (manual) gets a review_since picked afresh' 'exit 2 from any call above is a stop'; do
    grep -qF -- "$f" <<<"$r" || { echo "resolution lost: $f"; return 1; }
  done
  for f in 'is counted after the commits the earlier stages made' 'exit 2 from either call'; do
    if grep -qF -- "$f" <<<"$r"; then echo "resolution still says: $f"; return 1; fi
  done
  grep -qF '`reviewed` for `fix-review`' "$ROOT/conventions/task-ranges.md" || { echo "task-ranges.md: no fix-review since"; return 1; }
}

@test "a fix round that left findings is neither closed nor passed to Validation" {
  g="$(section "$S" 'Gating')"
  for f in '**After Review fixes: findings left.**' '`unfixed_findings`' 'info_fix_incomplete' '**The fix choice.**' \
           'fix_choice_outcomes_incomplete' \
           '`→ R<n+1>`' '`⏭️ left by owner, <date>`' 'at every `progress` value'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
  d="$(section "$S" 'State Detection')"
  grep -qF 'a last `R<n>` row at `⏸️`' <<<"$d" || { echo "State Detection: no paused fix round"; return 1; }
  grep -qF 'checked before item 1' <<<"$d" || { echo "State Detection: a finished task skips the paused round"; return 1; }
  for l in en ru; do
    for k in info_fix_incomplete fix_choice_outcomes_incomplete; do
      grep -qx "## $k" "$ROOT/skills/orchestrator/locales/$l.md" || { echo "$l: no $k"; return 1; }
    done
  done
}

@test "State Detection and task-status read Plan.md icons by the convention, with no old set" {
  d="$(section "$S" 'State Detection')"
  grep -qF 'conventions/status-icons.md' <<<"$d" || { echo "State Detection does not name the icons convention"; return 1; }
  grep -qF 'conventions/status-icons.md' "$ROOT/skills/task-status/SKILL.md" || { echo "task-status does not name the icons convention"; return 1; }
  readers=("$S" "$ROOT/skills/task-status/SKILL.md" "$ROOT/conventions/status-icons.md" "$ROOT/scripts/task-ranges.sh")
  for f in "${readers[@]}"; do
    ! grep -qF 'Reading old Plan.md files' "$f" || { echo "$f: the old-icon reading rule is still there"; return 1; }
    ! grep -qE '⬜|🔄|🚫|⊘' "$f" || { echo "$f: an old icon is still read"; return 1; }
  done
}

@test "fix-review is legal after APPROVED with the findings the owner chose" {
  r="$(section "$S" 'Resolution Algorithm')"
  grep -qF 'its first line is neither `CHANGES_REQUESTED` nor `APPROVED`, or it is `APPROVED` and `Review.md` lists no finding' <<<"$r" || { echo "precondition still needs CHANGES_REQUESTED"; return 1; }
  g="$(section "$S" 'Gating')"
  for f in '**After Review: `APPROVED` with findings.**' 'fix_choice_outcomes_approved' 'any severity' 'In `auto` nothing changes'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
  orchestrator_text | grep -qF 'after `CHANGES_REQUESTED`, or after `APPROVED` with the findings the owner chose' || { echo "action row"; return 1; }
  for l in en ru; do
    grep -qx '## fix_choice_outcomes_approved' "$ROOT/skills/orchestrator/locales/$l.md" || { echo "$l: no fix_choice_outcomes_approved"; return 1; }
  done
}

@test "auto after a fix round that left findings goes on with those findings only" {
  g="$(section "$S" 'Gating')"
  for f in '`{findings}` being the findings left' '"all", or a reply naming findings, dispatches only those' \
           '"go on" gives each of them the line its `left=` mark gives it'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
}

@test "error_fix_review_nothing fits an approving review with nothing listed" {
  for l in en ru; do
    awk '/^## error_fix_review_nothing$/{f=1;next} f&&/^## /{exit} f' "$ROOT/skills/orchestrator/locales/$l.md" | grep -qF 'DISCUSSION' || { echo "$l: the message still assumes CHANGES_REQUESTED"; return 1; }
  done
}

@test "every workflow writes why a fix round left a finding, under its item" {
  for w in feature bug refactor test quick; do
    grep -qF 'a finding left unfixed stays unticked, with a line under it saying why and which decision of the owner would let a round fix it' \
      "$ROOT/skills/workflow-$w/SKILL.md" || { echo "workflow-$w: no reason line"; return 1; }
  done
}

@test "the Method B round writes the Left mark" {
  for w in feature bug refactor test quick; do
    sentence="$(grep -o 'a finding left unfixed stays unticked.*the row goes to' "$ROOT/skills/workflow-$w/SKILL.md" | head -1)"
    for f in '`**Left:** validation`' '`**Left:** done`' '`**Left:** owner`' 'lowercase and with no backticks' \
             'an optional line `**Decisions:**`' '`(recommended)` when there are two or more' \
             'none of those decisions is "do not fix", "a separate task" or "go on"' \
             'stay in English whatever the prose language'; do
      grep -qF -- "$f" <<<"$sentence" || { echo "workflow-$w: the unfixed-finding sentence lost: $f"; return 1; }
    done
  done
  d="$(section "$ROOT/skills/task-documents/SKILL.md" 'Plan.md')"
  for f in '`**Left:** validation`' '`**Left:** done`' '`**Left:** owner`' 'lowercase and with no backticks' \
           'an optional line `**Decisions:**`' '`(recommended)` when there are two or more' '"a separate task"' \
           'stay in English whatever the prose language'; do
    grep -qF -- "$f" <<<"$d" || { echo "task-documents Plan.md lost: $f"; return 1; }
  done
}

@test "Method B Validation and Done read the Left mark" {
  for w in feature bug refactor test quick; do
    f="$ROOT/skills/workflow-$w/SKILL.md"
    v="$(grep '^- \*\*Validation\*\*' "$f")"
    grep -qF 'every unticked finding of any `Review fixes <n>` section of `Plan.md` that carries `**Left:** validation`' <<<"$v" || { echo "workflow-$w: Validation does not read every round"; return 1; }
    if grep -qF 'of the last `Review fixes' "$f"; then echo "workflow-$w: a copy still says last"; return 1; fi
    for x in 'closes the findings the round left to it' '`**Left:** validation`' 'with `→ Validation` under it' \
             'what closed it, the `Validation.md` section and the evidence path' 'is named in the stage summary like any red check'; do
      grep -qF -- "$x" <<<"$v" || { echo "workflow-$w: the Validation bullet lost: $x"; return 1; }
    done
    d="$(awk '/^- \*\*Done\*\*/{f=1} f&&/^- \*\*[A-Z]/&&!/^- \*\*Done\*\*/{exit} f' "$f")"
    for x in 'also closes every unticked finding of any `Review fixes <n>` section that carries `**Left:** done`' \
             'lists it under `## Review findings closed`' 'one it left open stops the workflow at `done-findings-open`'; do
      grep -qF -- "$x" <<<"$d" || { echo "workflow-$w: the Done bullet lost: $x"; return 1; }
    done
  done
}

@test "a lesson for later tasks goes under For Done" {
  for w in feature bug refactor test quick; do
    r="$(grep '^- \*\*Review\*\*' "$ROOT/skills/workflow-$w/SKILL.md")"
    for x in 'only future tasks' 'goes under `## For Done`' 'its lesson is a separate `## For Done` item'; do
      grep -qF -- "$x" <<<"$r" || { echo "workflow-$w: the Review bullet lost: $x"; return 1; }
    done
  done
  d="$(section "$ROOT/skills/task-documents/SKILL.md" 'Review.md')"
  for x in 'only future tasks' 'goes under `## For Done`' 'its lesson is a separate `## For Done` item' 'eight rules hold'; do
    grep -qF -- "$x" <<<"$d" || { echo "task-documents Review.md lost: $x"; return 1; }
  done
}

@test "auto leaves out a finding the Done stage closes and runs no round when none is left" {
  g="$(section "$S" 'Gating')"
  for f in 'a finding the Done stage closes, as **The fix choice.** defines it, never goes to a round' \
           'the findings read from `Review.md` alike' \
           'no round runs and none is spent' '`info_fix_done_only` with `{ids}`' \
           'whose continue option dispatches Done with `review_done_only` := true' 'with every finding left' \
           'Otherwise, when some were left out, announce `info_fix_choice_done_dropped` with `{ids}`, the ones left out, comma-separated; then count the rows'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
  for l in en ru; do
    t="$(awk '$0=="## info_fix_done_only"{getline; print}' "$ROOT/skills/orchestrator/locales/$l.md")"
    [ -n "$t" ] && grep -qF '{ids}' <<<"$t" || { echo "$l: info_fix_done_only"; return 1; }
  done
}

@test "the auto filter keeps a report change and a finding it cannot read, and the docs say so" {
  g="$(section "$S" 'Gating')"
  for f in 'one that asks a code or report change too still goes' \
           'a finding `list` cannot read, or a `blocking_findings` line that matches no item of `Review.md`, stays in the round'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
  d="$(awk '/^### \[FIX_ROUNDS\]/{f=1;next} f&&/^### /{exit} f' "$ROOT/docs/configuration.md")"
  grep -qF 'A finding the Done stage closes never takes a round and never spends one.' <<<"$d" \
    || { echo "docs/configuration.md [FIX_ROUNDS] is silent on Done-closed findings"; return 1; }
}

@test "every Method B skill runs untouched after a fix round and names round_code" {
  for p in bug feature refactor test quick; do
    f="$ROOT/skills/workflow-$p/SKILL.md"
    for s in 'task-ranges.sh untouched' '`round_code`' '## After review fixes' '`prior_review_status`' \
             '`manual_checks_changed`' "changed only the task's own files, so the ranges hold no commit" \
             'its first line, trimmed, is exactly `none`' 'any `Review fixes <n>` section of `Plan.md`' \
             '`validation_pending`' 'the phase committed'; do
      grep -qF -- "$s" "$f" || { echo "workflow-$p lost: $s"; return 1; }
    done
  done
}

@test "a finding left to Validation keeps Validation running in every Method B skill" {
  for p in bug feature refactor test quick; do
    grep -F -- '`**Left:** validation`' "$ROOT/skills/workflow-$p/SKILL.md" | grep -qF 'never skipped' \
      || { echo "workflow-$p: Validation can be skipped with a finding left to it"; return 1; }
  done
}

@test "task-documents and manual-checks know the round without code" {
  d="$(section "$ROOT/skills/task-documents/SKILL.md" 'Validation.md')"
  for f in '## After review fixes' 'task-ranges.sh untouched' 'lint-validation-scope.sh'; do
    grep -qF -- "$f" <<<"$d" || { echo "task-documents Validation.md lost: $f"; return 1; }
  done
  c="$(section "$ROOT/skills/manual-checks/SKILL.md" 'Check')"
  for f in 'Review fixes' '`manual_checks_changed`'; do
    grep -qF -- "$f" <<<"$c" || { echo "manual-checks Check lost: $f"; return 1; }
  done
}

@test "stage-dispatch names round_code in the code stage's reply" {
  grep -qF '`round_code`' "$ROOT/conventions/stage-dispatch.md" || { echo "stage-dispatch is silent on round_code"; return 1; }
}

@test "the contract carries prior_review_status" {
  c="$(section "$S" 'Outbound Contract')"
  grep -qx 'prior_review_status=""' <<<"$c" || { echo "example block: no prior_review_status"; return 1; }
  p="$(grep -F '`prior_review_status` — ' <<<"$c")"
  for f in '`[REVIEW_STATUS]`' '`action=fix-review`' 'line 1 of `<task dir>/Review.md`'; do
    grep -qF -- "$f" <<<"$p" || { echo "field paragraph lost: $f"; return 1; }
  done
  grep -qF 'prior_review_status :=' <<<"$(section "$S" 'Resolution Algorithm')" \
    || { echo "Resolution step 5.6 does not compute prior_review_status"; return 1; }
}

no_code_block() {
  section "$S" 'Gating' | awk 'index($0,"**After Review fixes: no code.**")==1{f=1;print;next} f&&/^\*\*/{exit} f'
}

@test "Gating announces a round with no code and asks nothing" {
  b="$(no_code_block)"
  [ -n "$b" ] || { echo "no **After Review fixes: no code.** paragraph"; return 1; }
  for f in '`round_code`' '`none`' 'stage_done_prompt' '`**Left:** validation`' 'info_round_no_code' '`auto`' \
           '`prior_review_status`' "\`stages[].skipped\`" '`redo`'; do
    grep -qF -- "$f" <<<"$b" || { echo "no-code paragraph lost: $f"; return 1; }
  done
  if grep -rqE 'round_no_code_prompt|round_no_code_option_' "$ROOT/skills"; then echo "a round_no_code question key is still in skills/"; return 1; fi
  true
}

@test "findings left goes on past Validation when the round touched no code" {
  b="$(section "$S" 'Gating' | awk 'index($0,"**After Review fixes: findings left.**")==1{f=1} f&&index($0,"**After Review fixes: no code.**")==1{exit} f')"
  grep -E '^  - "go on"' <<<"$b" | grep -qF '**After Review fixes: no code.**' \
    || { echo "the manual go-on bullet ignores a round with no code"; return 1; }
  grep -E '^- `auto`:' <<<"$b" | grep -qF '**After Review fixes: no code.**' \
    || { echo "the auto bullet ignores a round with no code"; return 1; }
  a="$(section "$S" 'Gating' | grep -F 'At the two stops that show the findings a round left')"
  for f in '**After Review fixes: no code.**' 'info_round_no_code' 'no second question'; do
    grep -qF -- "$f" <<<"$a" || { echo "the stop with no checkbox lost: $f"; return 1; }
  done
  grep -qF 'goes on from Validation without it' <<<"$a" && { echo "the auto sentence still goes on from Validation only"; return 1; }
  true
}

@test "State Detection shows the question again after a stop" {
  i="$(section "$S" 'State Detection' | grep -E '^7\. ')"
  for f in '## After review fixes' 'task-ranges.sh" untouched <task dir>' '[REVIEW_FIXES]' 'APPROVED' 'stage_done_prompt' \
           'checked before item 1' 'carries a line `→ Validation`'; do
    grep -qF -- "$f" <<<"$i" || { echo "State Detection item 7 lost: $f"; return 1; }
  done
  grep -qF 'announces `info_round_no_code` with `{n}` and `{skipped}`, Validation and Review, then shows `stage_done_prompt` again' <<<"$i" \
    || { echo "State Detection item 7 does not say the next stage is Done"; return 1; }
}

@test "the contract carries round_code into a later run, empty on run anyway" {
  c="$(section "$S" 'Outbound Contract')"
  grep -qx 'round_code=""' <<<"$c" || { echo "example block: no round_code"; return 1; }
  p="$(grep -F '`round_code` — ' <<<"$c")"
  for f in '`redo`' '`""`' 'verbatim' '"go on"' 'State Detection item 7'; do
    grep -qF -- "$f" <<<"$p" || { echo "round_code paragraph lost: $f"; return 1; }
  done
  grep -qF '`""` on every other dispatch, a `redo` of Validation' <<<"$p" || { echo "round_code paragraph: run anyway is not \"\""; return 1; }
  b="$(no_code_block)"
  grep -qF 'carries `round_code` `""`, a `redo` of Validation included' <<<"$b" || { echo "Gating: run anyway is not \"\""; return 1; }
  grep -qF 'with the round'"'"'s `round_code`' <<<"$b" || { echo "Gating: the continue to Done does not carry round_code"; return 1; }
  grep -qF 'round_code :=' <<<"$(section "$S" 'Resolution Algorithm')" || { echo "Resolution step 5.6 does not set round_code"; return 1; }
}

@test "the contract carries validation_pending from fix-choice.sh pending" {
  c="$(section "$S" 'Outbound Contract')"
  grep -qx 'validation_pending=false' <<<"$c" || { echo "example block: no validation_pending"; return 1; }
  grep -qF '`validation_pending` — ' <<<"$c" || { echo "no validation_pending paragraph"; return 1; }
  grep -qF 'validation_pending := bash "<core root>/scripts/fix-choice.sh" pending <task dir>/Plan.md' <<<"$(section "$S" 'Resolution Algorithm')" \
    || { echo "Resolution step 5.6 does not compute validation_pending"; return 1; }
}

@test "the contract carries redo_after_validation" {
  c="$(section "$S" 'Outbound Contract')"
  grep -qx 'redo_after_validation=""' <<<"$c" || { echo "example block: no redo_after_validation"; return 1; }
  grep -qE '^`redo_after_validation` — ' <<<"$c" || { echo "no redo_after_validation paragraph"; return 1; }
  grep -qF 'redo_after_validation := ""' <<<"$(section "$S" 'Resolution Algorithm')" \
    || { echo "Resolution step 5.6 does not set redo_after_validation"; return 1; }
}

@test "every place that may skip Validation reads a check left to it in any Review fixes section" {
  d='no unticked item in any `Review fixes <n>` section of `Plan.md` carries a line `→ Validation`'
  grep -qF -- "$d" <<<"$(no_code_block)" || { echo "the no-code paragraph"; return 1; }
  grep -qF -- "$d" <<<"$(section "$S" 'State Detection' | grep -E '^7\. ')" || { echo "State Detection item 7"; return 1; }
  g="$(section "$S" 'Gating')"
  grep -F 'At the two stops that show the findings a round left' <<<"$g" | grep -qF -- "$d" || { echo "the stop with no checkbox"; return 1; }
  grep -E '^  - "go on"' <<<"$g" | grep -qF -- "$d" || { echo "the manual go-on"; return 1; }
  grep -E '^- `auto`: run `list`' <<<"$g" | grep -qF -- "$d" || { echo "the auto go-on"; return 1; }
  if grep -qF 'no finding is marked `left=validation`' <<<"$g"; then echo "a go-on still reads only the current round"; return 1; fi
  true
}

@test "the go-on paths take skipped from prior_review_status" {
  grep -qF 'On the go-on paths of **After Review fixes: findings left.** the orchestrator does the skipping' <<<"$(no_code_block)" \
    || { echo "the no-code paragraph says nothing of {skipped} on the go-on paths"; return 1; }
}

@test "manual runs a fix round as one dispatch up to Review" {
  d="$(section "$S" 'Dispatch' | grep -F '**Method A — manual mode.**')"
  for f in '`fix-review`' '`end_stage: Review`' '**A fix round runs as one dispatch.**'; do
    grep -qF -- "$f" <<<"$d" || { echo "Method A manual mode lost: $f"; return 1; }
  done
  i="$(section "$S" 'Gating' | grep -F -- '- **A fix round runs as one dispatch.**')"
  [ -n "$i" ] || { echo "Gating has no item A fix round runs as one dispatch"; return 1; }
  for f in '**The fix choice.**' '"fix review N' '"go on"' '`unfixed_findings`' '`FAILED`' '`status: error`' \
           '`handback`' '`stage_done_prompt`' '`end_stage: Review`'; do
    grep -qF -- "$f" <<<"$i" || { echo "fix-round item lost: $f"; return 1; }
  done
  b="$(section "$S" 'Gating' | awk 'index($0,"**After Review fixes: findings left.**")==1{f=1} f&&index($0,"**After Review fixes: no code.**")==1{exit} f')"
  grep -E '^  - "go on"' <<<"$b" | grep -qF '`end_stage: Review`' || { echo "the manual go-on does not run to Review"; return 1; }
  if grep -qF 'a later per-stage dispatch of the same round (manual)' "$S"; then echo "Resolution still dispatches a round stage by stage"; return 1; fi
  for f in 'each stage of a `manual` Method A run is one — rather' 'each stage of a `manual` Method A run is one, and so is each `fix-review`'; do
    if grep -qF -- "$f" "$S"; then echo "a stage of a manual round is still its own dispatch: $f"; return 1; fi
  done
  true
}

@test "a manual fix round offers its flakes in a question of its own before the Review stop" {
  k="$(section "$S" 'Gating' | grep -F -- '- After `PASSED_WITH_FLAKES`')"
  for f in 'known_failures_flaky_prompt' 'known_failures_add_flaky' 'known_failures_skip' '**A fix round runs as one dispatch.**'; do
    grep -qF -- "$f" <<<"$k" || { echo "flaky bullet lost: $f"; return 1; }
  done
  for f in 'before the first stop after the round'"'"'s Validation, whichever it is' '**Error mid-range.**' '`handback`' \
           'that `stage_done_prompt` does not add the option `known_failures_add_flaky`'; do
    grep -qF -- "$f" <<<"$k" || { echo "flaky bullet does not place the question: $f"; return 1; }
  done
  if grep -qF 'before the stop that follows Review' <<<"$k"; then echo "the question still waits for the stop after Review"; return 1; fi
  for l in en ru; do
    for k in known_failures_flaky_prompt known_failures_skip; do grep -qx "## $k" "$ROOT/skills/orchestrator/locales/$l.md" || { echo "$l: no $k"; return 1; }; done
  done
}

@test "every Method B skill runs a manual fix round to Review without a stop between stages" {
  for p in bug feature refactor test quick; do
    m="$(section "$ROOT/skills/workflow-$p/SKILL.md" '3. Manual mode')"
    [ -n "$m" ] || { echo "workflow-$p: no 3. Manual mode section"; return 1; }
    for s in '**A fix round runs as one dispatch.**' '`fix-review`' 'Review'; do
      grep -qF -- "$s" <<<"$m" || { echo "workflow-$p Manual mode lost: $s"; return 1; }
    done
  done
}

@test "the go-on at a stop with no checkbox runs to Review in one dispatch" {
  a="$(section "$S" 'Gating' | grep -F 'At the two stops that show the findings a round left')"
  grep -qF 'in one dispatch up to Review (`end_stage: Review`, **A fix round runs as one dispatch.**)' <<<"$a" \
    || { echo "the stop with no checkbox still goes on stage by stage"; return 1; }
  d="$(section "$S" 'Dispatch' | grep -F '**Method A — manual mode.**')"
  grep -qF 'a go-on of **After Review fixes: findings left.**' <<<"$d" || { echo "Method A exception leaves out the go-on from Validation"; return 1; }
}

@test "progress reporting reads a manual fix round as a range" {
  p="$(section "$S" 'Progress reporting')"
  for f in 'the one per stage in `manual`, the one per fix round' 'a fix round in `manual` reads `stages[]` as `auto` does' \
           'a fix round in `manual` is a range, timed as `auto`'"'"'s is'; do
    grep -qF -- "$f" <<<"$p" || { echo "Progress reporting lost: $f"; return 1; }
  done
}
