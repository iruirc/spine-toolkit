#!/usr/bin/env bats
# changed: sweep skills conventions workflows
# A Method A agent hears the owner's last typed message as the only user voice; an answer picked in
# an AUQ is not in it. The agent still fixes the findings the contract's fix_findings names, so the
# owner picks them in one AUQ window, and scripts/fix-choice.sh turns the picks into fix_findings. A
# way of fixing one is a decision, and only typed text carries it. These hold the orchestrator to it.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  S="$ROOT/skills/orchestrator/SKILL.md"
  L="$ROOT/skills/orchestrator/locales"
}

# A Russian string as \uXXXX escapes: no Cyrillic outside *.ru.md.
unescape() { python3 -c 'import sys; print(sys.argv[1].encode("ascii").decode("unicode_escape"))' "$1"; }
section() { awk -v h="## $2" '$0==h{f=1;next} f&&/^## /{exit} f' "$1"; }
key() { awk -v h="## $2" '$0==h{f=1;next} f&&/^## /{exit} f' "$L/$1.md"; }

REMOVED="auq_fix_review_question auq_fix_review_option_all auq_fix_review_option_pick auq_fix_review_option_leave
stage_done_option_fix_minor auq_fix_incomplete auq_fix_incomplete_option_round auq_fix_incomplete_option_accept
auq_fix_incomplete_option_stop auq_fix_rounds_option_more auq_fix_rounds_option_self typed_confirmation_needed
typed_confirmation_bare typed_confirmation_stopped"
ADDED="fix_choice_prompt fix_choice_outcomes_approved fix_choice_outcomes_blocking fix_choice_outcomes_incomplete
fix_choice_outcomes_rounds_spent fix_choice_blocking_needs_fix fix_choice_unknown warn_fix_choice_unreadable
fix_choice_auq_intro fix_choice_auq_findings_header fix_choice_auq_recommended fix_choice_auq_action_question
fix_choice_auq_action_fix fix_choice_auq_action_go_on_approved fix_choice_auq_action_go_on_incomplete
fix_choice_auq_action_go_on_rounds_spent fix_choice_auq_action_stop fix_choice_ways_prompt fix_choice_ways_missing
fix_choice_other_way_hint fix_choice_own_way fix_choice_own_way_none info_fix_choice_echo_dropped
info_fix_choice_left_next_stage fix_choice_reason_validation_closes fix_choice_done_closes_hint
fix_choice_leave_word info_fix_choice_left_by_owner info_fix_choice_reference_dropped fix_choice_not_now
fix_choice_line_for_title fix_choice_line_as_review fix_choice_reason_as_is fix_choice_as_is_hint
info_fix_choice_as_is_only info_fix_choice_as_is_dropped fix_choice_as_is_only"

@test "an AUQ choice reaches the agent only as fix_findings, never as a decision" {
  w="$(section "$S" "The run's own words")"
  for f in '**A choice that must be typed.**' 'Method A' '`fix_findings`' 'fix-choice.sh parse' 'Only typed text carries a decision' \
           '**The fix choice.**' 'goes to `run-file.sh add-decision`, never to a directive' \
           '`add-decision` records each finding `fix-choice.sh parse` names in it with only the words said of it'; do
    grep -qF -- "$f" <<<"$w" || { echo "run's own words lost: $f"; return 1; }
  done
  for f in 'never starts a `fix-review`' '| only AUQ choices of findings |' 'When it is asked:'; do
    ! grep -qF -- "$f" <<<"$w" || { echo "the old rule is still there: $f"; return 1; }
  done
}

@test "the fix choice reads the findings and the reply through fix-choice.sh" {
  g="$(section "$S" 'Gating')"
  for f in '**The fix choice.**' 'fix-choice.sh list' 'fix-choice.sh parse' '--only' 'fix_choice_prompt' \
           'warn_fix_choice_unreadable' 'fix_choice_unknown' 'fix_choice_blocking_needs_fix' \
           'fix_choice_outcomes_approved' 'fix_choice_outcomes_blocking' 'fix_choice_outcomes_incomplete' \
           'fix_choice_outcomes_rounds_spent' 'never from a retelling' 'multiSelect' 'fix_choice_auq_intro' \
           'fix_choice_auq_recommended' 'fix_choice_auq_action_fix' 'fix_choice_ways_prompt' \
           'fix_choice_ways_missing' 'ways='; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
}

@test "the four stops name the fix choice" {
  g="$(section "$S" 'Gating')"
  for h in '**After Review: `CHANGES_REQUESTED`.**' '**After Review: `APPROVED` with findings.**' \
           '**After Review fixes: findings left.**'; do
    awk -v h="$h" 'index($0,h)==1{f=1} f&&/^\*\*/&&index($0,h)!=1{exit} f' <<<"$g" | grep -qF '**The fix choice.**' \
      || { echo "$h does not show the fix choice"; return 1; }
  done
  section "$S" 'State Detection' | grep -F '**A paused fix round.**' | grep -qF '**The fix choice.**' \
    || { echo "State Detection item 6 does not show the fix choice"; return 1; }
}

@test "the removed keys are gone from the body and both locales" {
  for k in $REMOVED; do
    for f in "$S" "$ROOT"/skills/orchestrator/references/*.md "$L/en.md" "$L/ru.md" "$ROOT/conventions/stage-dispatch.md"; do
      ! grep -qw -- "$k" "$f" || { echo "$k still in $f"; return 1; }
    done
  done
}

@test "the fix choice keys are in both locales" {
  for l in en ru; do
    for k in $ADDED; do
      grep -qx "## $k" "$L/$l.md" || { echo "$l: no $k"; return 1; }
    done
  done
  key ru fix_choice_outcomes_approved | grep -qF "$(unescape '\u0434\u0430\u043b\u044c\u0448\u0435')" || { echo "ru: no go-on word"; return 1; }
  key en fix_choice_outcomes_approved | grep -qF '"go on"' || { echo "en: no go-on word"; return 1; }
  key ru fix_choice_auq_action_go_on_approved | grep -qF "$(unescape '\u0414\u0430\u043b\u044c\u0448\u0435')" || { echo "ru: no go-on option"; return 1; }
  key en fix_choice_auq_action_go_on_approved | grep -qF 'Go on' || { echo "en: no go-on option"; return 1; }
}

@test "the fix choice falls back to the typed line" {
  g="$(section "$S" 'Gating')"
  for f in 'more than 12 findings' 'exit 2' '"Other"' 'fix_choice_prompt' 'a typed message instead of an answer'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost the fallback: $f"; return 1; }
  done
}

@test "a checked finding with ways goes to the round with its recommended way" {
  g="$(section "$S" 'Gating')"
  ! grep -qF -- '`ways=` of 2 or more' <<<"$g" || { echo "Gating still sends a finding with ways to the typed prompt"; return 1; }
  # The old rule in any wording: a clause that makes a finding with several ways wait for the owner
  # or for a typed way, unless it denies it. Clauses end at a full stop, semicolon, colon or comma.
  old="$(tr '\n' ' ' <<<"$g" | sed -E 's/([.;:,]) /\1\n/g' \
    | grep -iE '((several|multiple|more than one|two or more|[2-9] or more) ways|`ways=` of)|((finding|recommendation) (with|offers|lists|has) [a-z ]*ways.*(wait|typed))|((wait|typed).*finding (with|whose recommendation (offers|lists|has)) [a-z ]*ways)' \
    | grep -ivE "(not|never|no longer) wait" || true)"
  [ -z "$old" ] || { echo "Gating still makes a finding with ways wait for a typed way: $old"; return 1; }
  for f in 'its `(recommended)` way' 'fix_choice_other_way_hint' 'fix_choice_ways_prompt' 'fix_choice_ways_missing' \
           'the reply is recorded with `run-file.sh add-decision`'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost the ways step: $f"; return 1; }
  done
}

@test "the round brief takes the recommended way unless a decision names another" {
  r='is fixed the way marked (recommended), unless an owner'"'"'s decision of this round names another'
  grep -qF -- "$r" "$ROOT/workflow-src/prelude.js" || { echo "prelude: no recommended-way rule"; return 1; }
  for f in "$ROOT"/workflows/profile-*.js; do
    grep -q 'const fixGuidance' "$f" || { echo "$(basename "$f"): no fixGuidance declaration"; return 1; }
    grep -qF -- "$r" "$f" || { echo "$(basename "$f"): no recommended-way rule"; return 1; }
  done
}

# Method B gives the code stage no prelude: its skill says what the prelude says for the fix phase.
@test "the Method B code stage fixes a finding with ways its recommended way" {
  r='is fixed the way marked `(recommended)`, unless an owner'"'"'s decision of this round names another'
  for p in bug feature refactor quick test; do
    c="$(grep -F 'phase built from `fix_findings` instead' "$ROOT/skills/workflow-$p/SKILL.md")"
    [ -n "$c" ] || { echo "workflow-$p: no fix-review phase line"; return 1; }
    grep -qF -- "$r" <<<"$c" || { echo "workflow-$p: the fix-review phase has no recommended-way rule"; return 1; }
  done
}

@test "the round brief makes the change a checked deferred finding names" {
  r='is in this list because the owner chose to change it now: make the change its **Not now:** line names, unless an owner'"'"'s decision of this round names another'
  grep -qF -- "$r" "$ROOT/workflow-src/prelude.js" || { echo "prelude: no Not now rule"; return 1; }
  for f in "$ROOT"/workflows/profile-*.js; do
    grep -qF -- "$r" "$f" || { echo "$(basename "$f"): no Not now rule"; return 1; }
  done
}

@test "the Method B code stage makes the change a checked deferred finding names" {
  r='is in this list because the owner chose to change it now: make the change its `**Not now:**` line names'
  for p in bug feature refactor quick test; do
    c="$(grep -F 'phase built from `fix_findings` instead' "$ROOT/skills/workflow-$p/SKILL.md")"
    grep -qF -- "$r" <<<"$c" || { echo "workflow-$p: no Not now rule"; return 1; }
  done
}

@test "the round brief fixes a leave-as-is finding only by the owner's words" {
  r='A finding whose entry in Review.md carries **Leave as is:** and no **Not now:** names no change: fix it only the way an owner'"'"'s decision of this round names, and without one leave it as a decision the owner has not given.'
  grep -qF -- "$r" "$ROOT/workflow-src/prelude.js" || { echo "prelude: no Leave as is rule"; return 1; }
  for f in "$ROOT"/workflows/profile-*.js; do
    grep -qF -- "$r" "$f" || { echo "$(basename "$f"): no Leave as is rule"; return 1; }
  done
}

@test "the Method B code stage fixes a leave-as-is finding only by the owner's words" {
  r='A finding whose entry in `Review.md` carries `**Leave as is:**` and no `**Not now:**` names no change: fix it only the way an owner'"'"'s decision of this round names, and without one leave it as a decision the owner has not given.'
  for p in bug feature refactor quick test; do
    c="$(grep -F 'phase built from `fix_findings` instead' "$ROOT/skills/workflow-$p/SKILL.md")"
    grep -qF -- "$r" <<<"$c" || { echo "workflow-$p: no Leave as is rule"; return 1; }
  done
}

@test "the round brief fixes a fix-or-leave finding the owner checked" {
  r='A finding with none of **Ways:**, **Not now:** and **Leave as is:** whose recommendation chooses between one change and leaving it as it is, is in this list because the owner chose to change it: make that change, unless an owner'"'"'s decision of this round names another.'
  grep -qF -- "$r" "$ROOT/workflow-src/prelude.js" || { echo "prelude: no fix-or-leave rule"; return 1; }
  for f in "$ROOT"/workflows/profile-*.js; do
    grep -qF -- "$r" "$f" || { echo "$(basename "$f"): no fix-or-leave rule"; return 1; }
  done
}

@test "the Method B code stage fixes a fix-or-leave finding the owner checked" {
  r='A finding with none of `**Ways:**`, `**Not now:**` and `**Leave as is:**` whose recommendation chooses between one change and leaving it as it is, is in this list because the owner chose to change it: make that change, unless an owner'"'"'s decision of this round names another.'
  for p in bug feature refactor quick test; do
    c="$(grep -F 'phase built from `fix_findings` instead' "$ROOT/skills/workflow-$p/SKILL.md")"
    grep -qF -- "$r" <<<"$c" || { echo "workflow-$p: no fix-or-leave rule"; return 1; }
  done
}

@test "a fix-or-leave choice is no needs_way" {
  step="$(grep -F '2. The window. Print `fix_choice_auq_intro`' "$S")"
  [ -n "$step" ] || { echo "orchestrator: no step 2 of the fix choice"; return 1; }
  grep -qF 'chooses between one change and leaving it as it is' <<<"$step" || { echo "step 2: no fix-or-leave exception"; return 1; }
  grep -qF 'does not take `fix_choice_reason_needs_way` for that choice' <<<"$step" || { echo "step 2: the exception does not name needs_way"; return 1; }
  grep -qF 'A finding a round left is not such a finding' <<<"$step" || { echo "step 2: the exception does not exclude a finding a round left"; return 1; }
  grep -qF 'is not read as deferred' <<<"$step" || { echo "step 2: the exception does not rank the fix-or-leave reading before the deferral"; return 1; }
  grep -qF 'that change in the finding'"'"'s words; when any finding the window shows has ways' <<<"$step" || { echo "step 2: {recommendation} does not name the change of a fix-or-leave finding"; return 1; }
  # The list of reasons stays one list: the cosmetic reason follows the needs_way one after a semicolon.
  grep -qF 'check the finding; `fix_choice_reason_cosmetic`' <<<"$step" || { echo "step 2: the reason list is split"; return 1; }
}

@test "task-documents says a checked deferred finding is changed now" {
  t="$ROOT/skills/task-documents/SKILL.md"
  grep -qF 'when the owner checks one, the round makes the change its `**Not now:**` line names' "$t" \
    || { echo "task-documents: no checked deferred rule"; return 1; }
}

@test "the Method B Done line names the recommended way when no decision chose one" {
  for p in bug feature refactor quick test; do
    d="$(awk '/^- \*\*Done\*\*/{f=1;print;next} f&&(/^- \*\*/||/^## /){exit} f' "$ROOT/skills/workflow-$p/SKILL.md")"
    grep -qF '`the recommended way`' <<<"$d" || { echo "workflow-$p: the Done bullet does not name the recommended way"; return 1; }
  done
}

@test "task-documents: a round fixes a finding with ways the recommended way" {
  t="$(grep -F '**Ways:**' "$ROOT/skills/task-documents/SKILL.md" | grep -F 'scripts/fix-choice.sh` reads the ways')"
  [ -n "$t" ] || { echo "task-documents: no ways paragraph"; return 1; }
  ! grep -qF 'the orchestrator asks the way typed' <<<"$t" || { echo "task-documents still asks the way typed"; return 1; }
  grep -qF 'fixes it the recommended way' <<<"$t" || { echo "task-documents: no recommended-way rule"; return 1; }
}

@test "a checkbox choice writes nothing to Run.json" {
  g="$(section "$S" 'Gating')"
  grep -qF 'The window writes nothing to `Run.json`' <<<"$g" || { echo "Gating: the window may write the run's words"; return 1; }
}

@test "every typed reply that opens a round is recorded by run-file.sh add-decision" {
  g="$(section "$S" 'Gating')"
  for f in 'exit 0 naming any of them — the reply is recorded with `run-file.sh add-decision` without `--only`' \
           'and the reply is recorded with `run-file.sh add-decision` only when a round is dispatched, without `--only`' \
           'A typed reply that starts a round is recorded with `run-file.sh add-decision`' \
           'it goes to `run-file.sh add-decision`, and the round starts at once' \
           'after `init` or `set-range` gives the file the round'"'"'s range' \
           '`parse` decides first, as the steps above say; once a round is certain, the same reply goes in one `add-decision` call'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating: a path that opens a round lost add-decision: $f"; return 1; }
  done
  grep -qF -- 'with the same `--review` and `--only` as that `parse`' <<<"$g" || { echo "Gating: add-decision does not take parse's arguments"; return 1; }
  ! grep -qF -- 'user_directive' <<<"$g" || { echo "Gating still names user_directive"; return 1; }
}

@test "a fix-review records its round, then reads the contract" {
  g="$(section "$S" 'Gating')"
  p="$(grep -F 'A `fix-review` carries `fix_findings`' <<<"$g")"
  [ -n "$p" ] || { echo "no fix-review paragraph"; return 1; }
  at() { grep -bo -- "$1" <<<"$p" | head -n 1 | cut -d: -f1; }
  i="$(at 'run-file.sh init --request <the typed reply> --range <the fix-review range>')"
  s="$(at 'run-file.sh set-range --range <the fix-review range>')"
  d="$(at 'run-file.sh add-decision')"
  r="$(at 'run-file.sh round')"
  c="$(at 'run-file.sh contract')"
  [ -n "$i" ] && [ -n "$s" ] && [ -n "$d" ] && [ -n "$r" ] && [ -n "$c" ] \
    && [ "$i" -lt "$d" ] && [ "$s" -lt "$d" ] && [ "$d" -lt "$r" ] && [ "$r" -lt "$c" ] \
    || { echo "init $i, set-range $s, add-decision $d, round $r, contract $c"; return 1; }
  for f in 'when `<task dir>/Run.json` does not exist' 'so the deletion rule ends the file with the range'; do
    grep -qF -- "$f" <<<"$p" || { echo "fix-review paragraph lost: $f"; return 1; }
  done
  for f in 'run-file.sh round --review <task dir>/Review.md --n <fix_round> --findings <id>…' \
           '`<the fix-review range>` is `{"action": "fix-review", "start_stage": <the profile'"'"'s code stage>, "end_stage": null, "stage_scope": "forward"}`' \
           'a re-review that gives an id to another finding' \
           'For a pending step of an epic, `<task dir>` is the step'"'"'s folder' \
           '`run-file.sh contract <step dir> --directives-from <epic dir>`' \
           '--n <fix_round>' '--findings' 'id=?' '`blocking_findings`' 'when `<task dir>/Run.json` exists' \
           'after any `add-decision` of the stop' 'no empty `Run.json` is left behind'; do
    grep -qF -- "$f" <<<"$p" || { echo "fix-review paragraph lost: $f"; return 1; }
  done
}

@test "SKILL.md names user_directive only for the file of the old shape" {
  hits="$(grep -F 'user_directive' "$S")"
  [ "$(grep -c . <<<"$hits")" -eq 1 ] && grep -qF 'old shape' <<<"$hits" || { echo "$hits"; return 1; }
}

@test "the stage-dispatch convention sends a fix choice as fix_findings and a way as typed text" {
  d="$ROOT/conventions/stage-dispatch.md"
  grep -qF 'An AUQ answer never reaches the agent as the owner'"'"'s words, whatever its order against that message' "$d" || { echo "stage-dispatch: no host paragraph"; return 1; }
  grep -qF 'reach it as `fix_findings`' "$d" || { echo "stage-dispatch: no fix_findings route"; return 1; }
  grep -qF '**The fix choice.**' "$d" || { echo "stage-dispatch: no fix choice"; return 1; }
  grep -qF 'the one marked `(recommended)`' "$d" || { echo "stage-dispatch: a recommended way still reads as a decision"; return 1; }
}

@test "fix_findings hold the review's findings verbatim, never a decision" {
  g="$(section "$S" 'Gating')"
  grep -qF '`fix_findings` hold the findings verbatim: no decision, note or gloss is written into them' <<<"$g" || { echo "Gating: no verbatim rule"; return 1; }
}

# The line a Method B Done writes under a finding with more than one way lives only in the five
# Method B skills; the literal it writes when a decision chose the way is what these hold.
@test "a review-fix round names the literal for a way the owner's decision chose" {
  for p in bug feature refactor quick test; do
    d="$(awk '/^- \*\*Done\*\*/{f=1;print;next} f&&(/^- \*\*/||/^## /){exit} f' "$ROOT/skills/workflow-$p/SKILL.md")"
    grep -qF "\`by the owner's decision\`" <<<"$d" || { echo "workflow-$p: the Done bullet does not name the way-taken literal"; return 1; }
    ! grep -qF "owner's directive" <<<"$d" || { echo "workflow-$p: the Done bullet mixes directive and decision"; return 1; }
  done
}

@test "the fix choice never loses a finding it cannot read" {
  g="$(section "$S" 'Gating')"
  for f in 'a line with `id=?` included' \
           'At a `CHANGES_REQUESTED` stop with no line from `list`, `{findings}` are the run'"'"'s `blocking_findings`' \
           'At the `manual` `CHANGES_REQUESTED` stop, "go on"'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
  ! grep -qF 'at `CHANGES_REQUESTED` print `fix_choice_blocking_needs_fix`' <<<"$g" || { echo "go on is still refused at every stop after CHANGES_REQUESTED"; return 1; }
}

@test "a round on some of the findings left marks the others in manual and in auto" {
  g="$(section "$S" 'Gating')"
  [ "$(grep -cF 'each one it leaves gets the line its `left=` mark gives it' <<<"$g")" -ge 2 ] || { echo "auto leaves unnamed findings unticked"; return 1; }
}

@test "the findings-left bullets defer the line of each item to its left mark" {
  g="$(section "$S" 'Gating')"
  b="$(awk 'index($0,"**After Review fixes: findings left.**")==1{f=1} f&&/^These `Plan.md` edits/{exit} f' <<<"$g")"
  [ -n "$b" ] || { echo "no section After Review fixes: findings left"; return 1; }
  for f in 'each unticked item gets `⏭️' 'each one it leaves gets `⏭️' '"go on" marks each of them `⏭️'; do
    ! grep -qF -- "$f" <<<"$b" || { echo "findings left still gives every item: $f"; return 1; }
  done
  grep -qF '"go on" — the row `R<n>` goes to ✅ and each unticked item gets the line its `left=` mark gives it in the paragraph after this list' <<<"$b" \
    || { echo "manual go on does not defer to the mark"; return 1; }
  grep -qF '"go on" gives each of them the line its `left=` mark gives it' <<<"$b" || { echo "auto go on does not defer to the mark"; return 1; }
  grep -qF 'The line an unticked item gets above is the one its `left=` mark gives it.' <<<"$b" || { echo "the mark paragraph lost its opening"; return 1; }
}

@test "list takes --plan and --round only after a round, never at the rounds-spent stop after Review" {
  g="$(section "$S" 'Gating')"
  for f in 'and with `--plan <task dir>/Plan.md --round <n>` only after a round, where the row `R<n>` stands at `⏸️`' \
           'The rounds-spent stop reached after Review `CHANGES_REQUESTED` has no `R<n>` at `⏸️`' \
           'so it runs `list` without `--plan` and `--round`, as every stop after Review does'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
}

@test "a typed reply that drops findings of both kinds announces each with its own key" {
  g="$(section "$S" 'Gating')"
  for f in 'The two rules that follow are about the findings of `Review.md` the Done stage closes that drop out, never those dropped by their `left=` mark' \
           'A mixed reply announces each group with its own key: `info_fix_choice_left_next_stage` for the findings dropped by their `left=` mark, `info_fix_choice_done_dropped` for the findings of `Review.md` the Done stage closes' \
           'When every named finding drops out, the reply left none and both groups are among them, the round dispatches nothing: announce both keys' \
           'then ask `stage_done_prompt` as for the `left=` case above, and `fix_choice_done_only` is not printed'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
}

@test "stage_done_prompt after a done-only or a no-window stop names the stage just finished" {
  g="$(section "$S" 'Gating')"
  for f in 'then ask `stage_done_prompt`, `{stage}` being the stage just finished, Review, whose continue option goes on to Done' \
           '`{stage}` being the stage just finished, the round'"'"'s code stage with its phase `Review fixes <n>`'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
}

@test "the findings of CHANGES_REQUESTED are the blocking ones only in auto" {
  g="$(section "$S" 'Gating')"
  ! grep -qF "The findings are the run's returned \`blocking_findings\`" <<<"$g" || { echo "stale sentence"; return 1; }
  grep -qF "In \`auto\` the findings are the run's returned \`blocking_findings\`" <<<"$g" || { echo "auto findings unnamed"; return 1; }
}

# AUQ takes two to four options per question and a header of twelve characters at most.
@test "the window never asks a findings question with one option" {
  g="$(section "$S" 'Gating')"
  for f in 'no findings question' 'as evenly as they go' '{n} is the question'"'"'s number and {total} the number of findings questions'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
}

@test "the ways step parses its reply against the whole review" {
  g="$(section "$S" 'Gating')"
  grep -qF 'run `parse` on it without `--only`' <<<"$g" || { echo "Gating: the ways step still narrows parse"; return 1; }
}

@test "text in Other is never taken as the typed reply" {
  g="$(section "$S" 'Gating')"
  grep -qF 'Text in "Other" is not the typed reply' <<<"$g" || { echo "Gating: Other text has no fate"; return 1; }
}

# The host's question tool asks for a recommended option first; the action question's order and
# labels are the skill's own, so going on never reads as the default.
@test "the action question keeps its order and labels and carries no recommended mark" {
  g="$(section "$S" 'Gating')"
  for f in 'They come in that order, each labelled with its key'"'"'s text verbatim' \
           'none of them carries a recommended mark or moves up' \
           'the advice lives only in `{recommendation}` and in the `fix_choice_auq_recommended` marks'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
}

@test "advice not to fix a finding names one of seven reasons" {
  g="$(section "$S" 'Gating')"
  for k in fix_choice_reason_out_of_task fix_choice_reason_needs_way fix_choice_reason_cosmetic fix_choice_reason_done_closes fix_choice_reason_validation_closes fix_choice_reason_not_now fix_choice_reason_as_is; do
    grep -qF -- "\`$k\`" <<<"$g" || { echo "Gating: no $k"; return 1; }
    for l in en ru; do grep -qx "## $k" "$L/$l.md" || { echo "$l: no $k"; return 1; }; done
  done
  grep -qF 'A finding none of the seven fits is advised, whatever its severity' <<<"$g" || { echo "Gating: no default to advise"; return 1; }
  grep -qF 'names one of seven reasons' <<<"$g" || { echo "Gating: the reasons are not counted seven"; return 1; }
  ! grep -qF 'one of six reasons' <<<"$g" || { echo "Gating: still six reasons"; return 1; }
  ! grep -qF 'none of the six fits' <<<"$g" || { echo "Gating: still none of the six"; return 1; }
}

@test "a checked finding that waits for the owner's decision asks it typed" {
  g="$(section "$S" 'Gating')"
  for f in "waits for the owner's decision" \
           'an unticked item of the paused `R<n>` row' 'named with `fix_choice_reason_needs_way`' \
           "When none of the named findings waits for the owner's decision" \
           'the id and, for each, the way step 3 says' 'the step refuses in no other way' \
           'and from its title only when neither names one'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost the decision step: $f"; return 1; }
  done
}

@test "a finding a round left is advised or needs a way, never out of task or cosmetic" {
  g="$(section "$S" 'Gating')"
  grep -qF 'never `fix_choice_reason_out_of_task` or `fix_choice_reason_cosmetic`' <<<"$g" \
    || { echo "Gating: a finding a round left may be called out of task"; return 1; }
  grep -qF 'takes `fix_choice_reason_needs_way`, `fix_choice_reason_done_closes` or `fix_choice_reason_validation_closes`' <<<"$g" \
    || { echo "Gating: a finding a round left cannot be left to Done or Validation"; return 1; }
}

@test "the ways prompt and its missing reply speak of a decision in both locales" {
  for k in fix_choice_ways_prompt fix_choice_ways_missing; do
    key en "$k" | grep -qF 'decision' || { echo "en: $k names no decision"; return 1; }
    key ru "$k" | grep -qF "$(unescape '\u0440\u0435\u0448\u0435\u043d\u0438')" || { echo "ru: $k names no decision"; return 1; }
  done
}

@test "a finding a round left still waits when checked, and its decision parses at the typed stop" {
  g="$(section "$S" 'Gating')"
  for f in "the stop's \`Plan.md\` edits follow this step, right before the dispatch" \
           'written without the id of any other finding' \
           "A finding that waits for the owner's decision and that it names with no way or decision is not asked again"; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
}

@test "a finding the Done stage closes is never advised and gets no checkbox" {
  g="$(section "$S" 'Gating')"
  for f in 'a finding the Done stage closes' '`section=For Done`' \
           'asks a code or report change as well' \
           'named with `fix_choice_reason_done_closes`' \
           'leaves out a finding the Done stage closes' \
           'A finding the Done stage closes waits for nothing: it gets no checkbox' \
           'A finding the Done stage closes, a finding the next stage closes, and one `list` printed with `left=done`, gets no checkbox' \
           'as a finding the Done stage closes gets none at every stop'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost the Done-closes rule: $f"; return 1; }
  done
  # A checked finding the Done stage closes no longer exists, so nothing may treat one.
  for f in 'is not missing from the reply' 'When every checked finding is one the Done stage closes' \
           'but a finding the Done stage closes that the reply does not name' 'or the Done stage closes it —' \
           'whose way beyond what Done does only the owner can name' 'always comes to this prompt or to `fix_choice_done_only`'; do
    ! grep -qF -- "$f" <<<"$g" || { echo "Gating still treats a checked Done-closed finding: $f"; return 1; }
  done
}

@test "the window tells the owner how to ask more of a finding the Done stage closes" {
  g="$(section "$S" 'Gating')"
  grep -qF 'when any finding the window shows is one the Done stage closes and not one `list` printed with `left=done`, `{recommendation}` ends with `fix_choice_done_closes_hint`, after `fix_choice_other_way_hint` when both apply' <<<"$g" \
    || { echo "Gating: no hint for a finding the Done stage closes, or a hint for one a round left"; return 1; }
  grep -qF 'without `fix_choice_other_way_hint` and `fix_choice_done_closes_hint`' <<<"$g" \
    || { echo "Gating: the typed line carries the window's hint"; return 1; }
  grep -qF 'one `list` printed with `left=validation` or `left=done` stays out whatever its `bare=`' <<<"$g" \
    || { echo "Gating: the ways reply sends a finding left=done to a round"; return 1; }
  grep -qF 'that the reply names with words of its own — `bare=0` — goes to the round' <<<"$g" \
    || { echo "Gating: the ways reply cannot send a Done-closed finding with words"; return 1; }
  for l in en ru; do
    grep -qx '## fix_choice_done_closes_hint' "$L/$l.md" || { echo "$l: no fix_choice_done_closes_hint"; return 1; }
    key "$l" fix_choice_done_closes_hint | grep -qF 'Done' || { echo "$l: the hint names no Done"; return 1; }
    key "$l" fix_choice_done_closes_hint | grep -qF '<id>:' || { echo "$l: the hint names no id form"; return 1; }
  done
}

@test "the Done-closes reason names Done and the ways prompt does not, in both locales" {
  key en fix_choice_reason_done_closes | grep -qF 'the Done stage closes it' || { echo "en: reason text"; return 1; }
  key ru fix_choice_reason_done_closes | grep -qF "$(unescape '\u0437\u0430\u043a\u0440\u043e\u0435\u0442 \u0441\u0442\u0430\u0434\u0438\u044f Done')" || { echo "ru: reason text"; return 1; }
  for l in en ru; do ! key "$l" fix_choice_ways_prompt | grep -qF 'Done' || { echo "$l: ways prompt still names Done"; return 1; }; done
}

@test "a typed reply naming only Done-closed findings gets its own prompt, never an empty line" {
  g="$(section "$S" 'Gating')"
  for f in '`fix_choice_done_only`' \
           'The reply to `fix_choice_done_only` goes to `parse` without `--only`' \
           'a round left with no finding dispatches nothing' \
           'recorded with `run-file.sh add-decision` only when a round is dispatched'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
  for l in en ru; do
    grep -qx '## fix_choice_done_only' "$L/$l.md" || { echo "$l: no fix_choice_done_only"; return 1; }
    key "$l" fix_choice_done_only | grep -qF '{ids}' || { echo "$l: fix_choice_done_only has no {ids}"; return 1; }
  done
}

@test "a Findings item is Done-closed only when an item under For Done covers it" {
  g="$(section "$S" 'Gating')"
  grep -qF 'and an item under `## For Done` covers it' <<<"$g" \
    || { echo "Gating: a Findings item with no For Done item may drop unseen"; return 1; }
}

@test "a typed reply sends a finding the Done stage closes to a round only when parse reads words for it" {
  g="$(section "$S" 'Gating')"
  for f in 'a named finding the Done stage closes goes with them only when its line says `bare=0`; with `bare=1` it drops out of the round.' \
           'when some of them drop out and others go, print `info_fix_choice_done_dropped` with `{ids}`, the ones dropped, comma-separated, before the dispatch' \
           'a reply whose every named finding is one of them prints `fix_choice_done_only` with `{ids}` and waits for a typed reply, read as the paragraph after this list says' \
           'is a `fix-review` with every finding the stop shows except those the Done stage closes and the leave-as-is findings; when it leaves some of them out and others go, print `info_fix_choice_done_dropped` with the `{ids}` of the first and `info_fix_choice_as_is_dropped` with the `{ids}` of the second, each when it has any, before the dispatch' \
           'when those are all it shows, print `fix_choice_done_only` with the `{ids}` of the first, then `fix_choice_as_is_only` with the `{ids}` of the second, each when it has any, and wait for a typed reply, read as the paragraph after this list says' \
           'the bare id is the owner'"'"'s word — a finding the Done stage closes and a leave-as-is finding, with `bare=1`, aside —' \
           'for "all", those `list` printed less the findings the Done stage closes' \
           'never by the exit rules of this step: a bare id there sends the finding to a round when the Done stage closes it'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
  ! grep -qF 'says what to do with it' <<<"$g" || { echo "Gating still reads the reply by eye"; return 1; }
  ! grep -qF 'not part of this round' <<<"$g" || { echo "a decision carries words that are not the owner's"; return 1; }
}

@test "a dropped Done-closed finding is announced in both locales" {
  for l in en ru; do
    t="$(awk '$0=="## info_fix_choice_done_dropped"{getline; print}' "$L/$l.md")"
    [ -n "$t" ] && grep -qF '{ids}' <<<"$t" || { echo "$l: info_fix_choice_done_dropped"; return 1; }
  done
  [ "$(awk '$0=="## info_fix_choice_done_dropped"{getline; print}' "$L/en.md")" = 'The Done stage closes {ids}; they do not go to the fix round.' ]
}

@test "a blocking stop that only Done can close is shown as the approved stop" {
  g="$(section "$S" 'Gating')"
  for f in 'A `CHANGES_REQUESTED` stop whose every **Critical** and **Major** is a finding the Done stage closes is shown as the `manual` `APPROVED` stop' \
           '- `manual`: **The fix choice.** with `fix_choice_outcomes_blocking`, or as the `APPROVED` stop when only the Done stage can close what blocks it.'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
}

@test "typed all keeps what it cannot judge, and the definition names a report change" {
  g="$(section "$S" 'Gating')"
  for f in 'a finding `list` cannot read, and a `blocking_findings` line that stands in for `list`, is never left out' \
           'a code or report change as well — a test included — is not one: a round closes that part'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
  for k in fix_choice_outcomes_approved fix_choice_outcomes_blocking fix_choice_outcomes_incomplete fix_choice_outcomes_rounds_spent; do
    for l in en ru; do
      t="$(awk -v h="## $k" '$0==h{getline; print}' "$ROOT/skills/orchestrator/locales/$l.md")"
      case $l in en) w='Done closes' ;; ru) w="$(unescape '\u0437\u0430\u043a\u0440\u043e\u0435\u0442') Done" ;; esac
      grep -qF -- "$w" <<<"$t" || { echo "$l $k does not say that \"all\" leaves out what Done closes"; return 1; }
    done
  done
}

# A window over findings with no checkbox asks a question whose answer changes nothing, and its
# first option starts an empty round. The approved stop with only such findings goes to the gate.
@test "an approved stop with nothing to check shows no window" {
  g="$(section "$S" 'Gating')"
  for f in 'At the `manual` `APPROVED` stop, and at a `CHANGES_REQUESTED` stop shown as it, whose every finding `list` prints is one the Done stage closes or a leave-as-is finding, the window is not shown' \
           'announce `info_fix_choice_done_only_approved` with `{ids}`, the findings the Done stage closes, when there are any, then `info_fix_choice_as_is_only` with `{findings}`, one line `<id> — <title>: <advice>` per leave-as-is finding, when there are any' \
           'unless every one of them is one the Done stage closes or a leave-as-is finding: then `stage_done_prompt` follows `info_fix_choice_done_only_approved` and `info_fix_choice_as_is_only`' \
           'then ask `stage_done_prompt`, `{stage}` being the stage just finished, Review, whose continue option goes on to Done' \
           'A line with `id=?`, or exit 2 from `list`, keeps the window' \
           'a stop where only some of them are such findings shows the window'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
  for l in en ru; do
    t="$(key "$l" info_fix_choice_done_only_approved)"
    grep -qF '{ids}' <<<"$t" || { echo "$l: info_fix_choice_done_only_approved"; return 1; }
  done
}

# The host's question tool asks a description for every option; one the model writes itself
# names what the skill never said, so each action option's description is a locale key.
@test "the action options carry their descriptions from the locale, verbatim" {
  g="$(section "$S" 'Gating')"
  for f in 'description is the text of the same key with `_desc` appended, verbatim' \
           'A stop with one finding gives `fix_choice_auq_action_fix` the description `<id> — <title>`, the finding'"'"'s line from `list` verbatim'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
  for l in en ru; do
    for k in fix_choice_auq_action_fix fix_choice_auq_action_go_on_approved fix_choice_auq_action_go_on_incomplete \
             fix_choice_auq_action_go_on_rounds_spent fix_choice_auq_action_stop; do
      [ -n "$(key "$l" "${k}_desc" | grep -v '^$')" ] || { echo "$l: no ${k}_desc"; return 1; }
    done
  done
}

# The line the owner may send as it is speaks for the reviewer, so it carries the reviewer's words or
# the round's note, never a retelling; a way of the orchestrator's own is said to be its own.
@test "the offered line quotes the reviewer or the round, never a summary" {
  g="$(section "$S" 'Gating')"
  for f in 'verbatim from the finding'"'"'s text in `Review.md`' \
           'A stage'"'"'s summary, a retelling in the conversation and the orchestrator'"'"'s own view are not sources'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
}

# The note under a left item says why the round left it; the decision a round needs is the round's
# own **Decisions:** list, which list --plan prints as decision lines. The prose is not a source.
@test "the offered line for a finding a round left takes its recommended decision" {
  g="$(section "$S" 'Gating')"
  for f in 'the `decision` with `recommended=1`' 'the one `decision` when `list` prints one' \
           'the prose of the note under its item in `Plan.md` is not a source' \
           'its other `decision` lines are named in `{findings}`' \
           'when that names none either, a way of the orchestrator'"'"'s own, announced with `fix_choice_own_way_none`'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
  for f in 'the decision the line under its item in `Plan.md` names' 'describes a decision without making one' \
           'when the note names no concrete decision' 'when that line names no concrete decision'; do
    ! grep -qF -- "$f" <<<"$g" || { echo "Gating still has: $f"; return 1; }
  done
}

# A round marks each finding it leaves; the stops after it read the mark through list --plan.
@test "the stops after a round read the round's mark through list --plan" {
  g="$(section "$S" 'Gating')"
  for f in '--plan <task dir>/Plan.md --round <n>' 'as every stop after Review does' \
           '`<n>` being its number' 'left=<validation|done|owner|->'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
}

@test "a finding the next stage closes gets no checkbox and is never advised" {
  g="$(section "$S" 'Gating')"
  for f in 'A finding the next stage closes is one `list` prints with `left=validation`' \
           'or one `list` prints with `left=done`, which needs no item under `## For Done`' \
           'gets no checkbox' '`fix_choice_reason_validation_closes`' \
           'is never advised and does not count toward the questions or the rule of a stop with one finding'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
  for l in en ru; do
    [ -n "$(key "$l" fix_choice_reason_validation_closes | grep -v '^$')" ] || { echo "$l: no fix_choice_reason_validation_closes"; return 1; }
  done
  key en fix_choice_reason_validation_closes | grep -qF 'Validation' || { echo "en: the reason names no Validation"; return 1; }
  key ru fix_choice_reason_validation_closes | grep -qF 'Validation' || { echo "ru: the reason names no Validation"; return 1; }
}

@test "a stop whose every finding left goes to the next stage shows no window" {
  g="$(section "$S" 'Gating')"
  for f in 'whose every finding has no checkbox, the window is not shown' \
           'announce `info_fix_choice_left_next_stage` with `{ids}`, each finding with the stage that closes it, then ask `stage_done_prompt`, `{stage}` being the stage just finished' \
           'as the APPROVED rule above names the stage just finished, whose continue option is the stop'"'"'s go-on outcome' \
           'the row `R<n>` stays at `⏸️`' \
           'A line with `id=?`, or exit 2 from `list`, keeps the window here too'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
  for l in en ru; do
    key "$l" info_fix_choice_left_next_stage | grep -qF '{ids}' || { echo "$l: info_fix_choice_left_next_stage has no {ids}"; return 1; }
  done
}

@test "the offered line names exactly the advised findings" {
  g="$(section "$S" 'Gating')"
  for f in '`{line}` names exactly the findings `{recommendation}` advises' \
           'when `{recommendation}` advises none, `{line}` is the stop'"'"'s go-on word in the project'"'"'s language' \
           'at the `CHANGES_REQUESTED` stop, which has no go-on word, `{line}` is built as above'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
}

@test "a typed reply drops a finding the next stage closes" {
  g="$(section "$S" 'Gating')"
  for f in 'a named finding `list` printed with `left=validation` or `left=done` drops out of the round whatever its `bare=`' \
           'and is announced with `info_fix_choice_left_next_stage`, `{ids}` being the ones dropped, each with the stage that closes it' \
           'never with `info_fix_choice_done_dropped`, which names only Done' \
           'a reply whose every named finding is one of those, and that left none, announces the same and asks `stage_done_prompt`'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
  ! grep -qF 'and is announced with `info_fix_choice_done_dropped`; a reply whose every named finding' <<<"$g" \
    || { echo "Gating: a finding the next stage closes is still announced as closed by Done"; return 1; }
}

@test "auto goes on from Validation when every finding a round left goes to the next stage" {
  g="$(section "$S" 'Gating')"
  b="$(awk 'index($0,"**After Review fixes: findings left.**")==1{f=1} f&&/^These `Plan.md` edits/{exit} f' <<<"$g")"
  a="$(grep -F -- '- `auto`:' <<<"$b")"
  [ -n "$a" ] || { echo "no auto branch of findings left"; return 1; }
  for f in 'When every finding the round left is one it prints with `left=validation` or `left=done`, the round'"'"'s mark leaves the owner nothing to decide, and there is no stop' \
           'announce `info_fix_choice_left_next_stage` with `{ids}`, each finding with the stage that closes it; and the range goes on from Validation' \
           'Otherwise — some finding left to the owner — stop the loop with `auq_fix_rounds_spent`'; do
    grep -qF -- "$f" <<<"$a" || { echo "auto branch lost: $f"; return 1; }
  done
  grep -qF 'In `auto` that stop is never reached' <<<"$g" || { echo "Gating: the no-window stop still claims auto"; return 1; }
}

@test "the Plan.md edits mark the next stage instead of the owner" {
  g="$(section "$S" 'Gating')"
  b="$(awk 'index($0,"**After Review fixes: findings left.**")==1{f=1} f&&/^These `Plan.md` edits/{exit} f' <<<"$g")"
  [ -n "$b" ] || { echo "no section After Review fixes: findings left"; return 1; }
  for f in 'gets a line `→ Validation`' 'gets a line `→ Done`' 'both stay unticked' \
           '`⏭️ left by owner, <date>` goes only to a finding `list` printed with `left=owner`'; do
    grep -qF -- "$f" <<<"$b" || { echo "findings left lost: $f"; return 1; }
  done
}

@test "an offered way of the orchestrator's own says so" {
  g="$(section "$S" 'Gating')"
  for f in '`fix_choice_own_way`' '`fix_choice_own_way_none`'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
  for l in en ru; do
    for p in '{id}' '{reviewer}' '{mine}' '{why}'; do
      key "$l" fix_choice_own_way | grep -qF -- "$p" || { echo "$l fix_choice_own_way: no $p"; return 1; }
    done
    for p in '{id}' '{mine}' '{why}'; do
      key "$l" fix_choice_own_way_none | grep -qF -- "$p" || { echo "$l fix_choice_own_way_none: no $p"; return 1; }
    done
  done
}

@test "a line the orchestrator offered is never called the owner's wording" {
  b="$(grep -F -- '- **The line it offered.**' "$S")"
  [ -n "$b" ] || { echo "SKILL.md: no bullet of the line it offered"; return 1; }
  for f in 'the line it offered and the owner sent' "never as the owner's wording"; do
    grep -qF -- "$f" <<<"$b" || { echo "The line it offered lost: $f"; return 1; }
  done
}

# fix_choice_auq_action_go_on_incomplete_desc rightly says the findings stay unfixed: it is not checked.
@test "no prompt says a bare id leaves a finding unfixed" {
  g="$(section "$S" 'Gating')"
  grep -qF 'says or implies that a bare id leaves the finding unfixed' <<<"$g" \
    || { echo "Gating: no rule against calling a bare id unfixed"; return 1; }
  ru="$(unescape '\u043d\u0435\u0438\u0441\u043f\u0440\u0430\u0432\u043b\u0435\u043d')"
  for k in fix_choice_prompt fix_choice_ways_prompt fix_choice_done_only fix_choice_reason_needs_way; do
    ! key en "$k" | grep -qiF 'unfixed' || { echo "en $k says unfixed"; return 1; }
    ! key ru "$k" | grep -qiF -- "$ru" || { echo "ru $k says unfixed"; return 1; }
  done
}

@test "every typed reply of the fix choice goes to parse and add-decision with the prompt it answers" {
  g="$(section "$S" 'Gating')"
  for f in '--prompt <file>' '`info_fix_choice_echo_dropped`' 'without the offered line' \
           'the same arguments for both' 'The AUQ ids that go to `parse` get no `--prompt`'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
}

# The file holds all the owner saw at the stop: a pasted own-way notice names its finding, and a typed
# message sent instead of a window answer may paste the window. A re-ask keeps the first prompt.
@test "the prompt file holds everything printed at the stop until the stop ends" {
  g="$(section "$S" 'Gating')"
  for f in "everything the orchestrator printed at this stop since the owner's last typed message" \
           'the `fix_choice_own_way` and `fix_choice_own_way_none` notices printed before it' \
           '`fix_choice_auq_intro` and the window'"'"'s text' 'so that reply gets `--prompt` too' \
           'neither names it nor enters `decisions`' \
           'adds what it printed to the file rather than deleting it' \
           'The file is deleted when the stop ends'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
  ! grep -qF 'write the prompt as printed' <<<"$g" || { echo "Gating: the file still holds only the prompt"; return 1; }
  ! grep -qF 'Delete the file once `add-decision` ran' <<<"$g" || { echo "Gating: a re-ask still loses the file"; return 1; }
  for l in en ru; do
    key "$l" info_fix_choice_echo_dropped | grep -qF '{lines}' || { echo "$l: info_fix_choice_echo_dropped"; return 1; }
  done
}

# What the window says of a finding that needs a way is a decision of the owner, named itself: the
# history of a round is not one, and a decision carries no word of the orchestrator's.
@test "the needs-way example names the missing decision, and both fallbacks take the same way" {
  g="$(section "$S" 'Gating')"
  ! grep -qF 'for want of one' <<<"$g" || { echo "Gating: the example names the round's history"; return 1; }
  grep -qF 'name that value or choice itself' <<<"$g" || { echo "Gating: the example does not name the decision"; return 1; }
  w="the way verbatim from the finding's text in \`Review.md\` — its \`recommended=1\` way, else its recommendation's words, which the orchestrator reads in \`Review.md\` itself"
  two="$(grep -E '^2\. The window\.' <<<"$g")"
  three="$(grep -E '^3\. The typed line' <<<"$g")"
  [ -n "$two" ] && [ -n "$three" ] || { echo "Gating: step 2 or step 3 not found"; return 1; }
  grep -qF -- "$w" <<<"$two" || { echo "Gating: step 2 words the fallback differently"; return 1; }
  grep -qF -- "$w" <<<"$three" || { echo "Gating: step 3 words the fallback differently"; return 1; }
  grep -qF -- "$w; and from its title only when neither names one" <<<"$two" || { echo "Gating: step 2 does not take the title last"; return 1; }
  grep -qF "step 2 follows step 3's order up to the orchestrator's own way, which it never invents, and names the finding's title in its place" <<<"$two" \
    || { echo "Gating: step 2 reads as contradicting step 3"; return 1; }
}

@test "the prompt file of a typed reply keeps the window's text after the window is answered" {
  g="$(section "$S" 'Gating')"
  grep -qF "since the owner's last typed message — an answer picked in the window is not one" <<<"$g" \
    || { echo "Gating: the file loses the window's text once it is answered"; return 1; }
  [ "$(grep -oF 'with `--prompt` as step 5 says' <<<"$g" | wc -l)" -ge 2 ] || { echo "Gating: step 4's typed replies name no --prompt"; return 1; }
}

@test "the other-way hint names every finding to fix and the way for the one that departs" {
  key en fix_choice_other_way_hint | grep -qF 'name every finding to fix, separated by `;`, and write the way right after the id of the one that departs from its recommended way, as `<id>; <id>: the way`.' \
    || { echo "en: fix_choice_other_way_hint"; return 1; }
  key ru fix_choice_other_way_hint | grep -qF "$(unescape '\u0447\u0435\u0440\u0435\u0437 `;`, \u0438 \u043d\u0430\u043f\u0438\u0448\u0438 \u0441\u043f\u043e\u0441\u043e\u0431 \u0441\u0440\u0430\u0437\u0443 \u043f\u043e\u0441\u043b\u0435 id \u0442\u043e\u0439, \u0447\u0442\u043e \u043e\u0442\u0445\u043e\u0434\u0438\u0442 \u043e\u0442 \u0440\u0435\u043a\u043e\u043c\u0435\u043d\u0434\u043e\u0432\u0430\u043d\u043d\u043e\u0433\u043e, \u0432 \u0432\u0438\u0434\u0435 `<id>; <id>: \u0441\u043f\u043e\u0441\u043e\u0431`.')" \
    || { echo "ru: fix_choice_other_way_hint"; return 1; }
}

# The way out of the ways prompt: a finding the owner leaves is one the owner did not check.
@test "a finding the owner leaves drops out of the round as an unchecked one" {
  g="$(section "$S" 'Gating')"
  for f in 'Exit 0 with every one of them named or left' \
           'Some of them neither named nor left' \
           'A finding of a `leave` line drops out of the round as if it had not been checked' \
           "print \`info_fix_choice_left_by_owner\` with \`{ids}\`, the findings left, and take the stop's go-on outcome with its \`Plan.md\` edits, with no second question" \
           'at the `manual` `CHANGES_REQUESTED` stop, which has no go-on, print `fix_choice_blocking_needs_fix` and show the stop again'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
  for f in 'Exit 0 with every one of them named,' 'Some of them not named:'; do
    ! grep -qF -- "$f" <<<"$g" || { echo "Gating still has: $f"; return 1; }
  done
}

@test "a typed reply that leaves a finding does as the ways reply does" {
  g="$(section "$S" 'Gating')"
  for f in 'a finding of a `leave` line drops out of the round, as one the reply does not name' \
           '`fix_choice_done_only` is not printed when the reply left a finding'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
}

@test "a finding the owner leaves gets left by owner in Plan.md" {
  p="$(grep -F 'The line an unticked item gets above' "$S")"
  grep -qF 'that the owner did not take, a finding of a `leave` line included' <<<"$p" \
    || { echo "Plan.md paragraph: a left finding gets no left-by-owner"; return 1; }
}

@test "the leave word is one parse leaves" {
  printf '## Findings\n\n### Minor\n\n**m1 — Title**\n' >"$BATS_TEST_TMPDIR/Review.md"
  for l in en ru; do
    w="$(key "$l" fix_choice_leave_word | sed '/^$/d')"
    [ -n "$w" ] || { echo "$l: no fix_choice_leave_word"; return 1; }
    out="$(printf 'm1: %s' "$w" | "$ROOT/scripts/fix-choice.sh" parse "$BATS_TEST_TMPDIR/Review.md")"
    [ "$out" = 'leave id=m1' ] || { echo "$l: $w -> $out"; return 1; }
  done
}

@test "the left-by-owner notice names its ids in both locales" {
  for l in en ru; do
    key "$l" info_fix_choice_left_by_owner | grep -qF '{ids}' || { echo "$l: no {ids}"; return 1; }
  done
}

@test "the ways prompt opens with its ids, says a checkbox is not enough and names the way out" {
  for l in en ru; do
    first="$(key "$l" fix_choice_ways_prompt | sed -n 1p)"
    word="$(key "$l" fix_choice_leave_word | sed '/^$/d')"
    grep -qF '{ids}' <<<"$first" || { echo "$l: no {ids}"; return 1; }
    ! grep -qF ' — ' <<<"$first" || { echo "$l: an aside in dashes"; return 1; }
    case $l in en) w='a checkbox is not enough' ;; ru) w="$(unescape '\u0433\u0430\u043b\u043e\u0447\u043a\u0438 \u0435\u043c\u0443 \u043d\u0435\u0434\u043e\u0441\u0442\u0430\u0442\u043e\u0447\u043d\u043e')" ;; esac
    grep -qF -- "$w" <<<"$first" || { echo "$l: the prompt does not say a checkbox is not enough"; return 1; }
    grep -qF "«<id>: $word" <<<"$first" || { echo "$l: no way out «<id>: $word»"; return 1; }
  done
}

@test "the ways prompt is printed verbatim with nothing after the line" {
  g="$(section "$S" 'Gating')"
  for f in '`fix_choice_ways_prompt` is printed as its key says, verbatim' \
           "after \`{line}\` nothing is printed until the owner's reply" \
           "A doubt about a way of its own is a reason to offer the sources' way instead" \
           '`{ids}` — the findings that wait, comma-separated' \
           'no text of this step advises a reply that leaves out a finding that waits'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
}

@test "an own-way notice carries the way alone" {
  g="$(section "$S" 'Gating')"
  grep -qF '`{mine}` is the way alone — no id, no quotes of the line, never the whole line — and `{why}` one sentence' <<<"$g" \
    || { echo "Gating: {mine} and {why} unbounded"; return 1; }
}

@test "the Russian locale says reviewer one way" {
  ! grep -q "$(unescape '\u0440\u0435\u0446\u0435\u043d\u0437\u0435\u043d\u0442')" "$L/ru.md" || { echo "ru: still the other word"; return 1; }
  key ru fix_choice_own_way | grep -qF "$(unescape '\u0440\u0435\u0432\u044c\u044e\u0435\u0440')" || { echo "ru: own way has no reviewer"; return 1; }
}

@test "a deferred finding is defined once, by the mark and by the prose as a fallback" {
  g="$(section "$S" 'Gating')"
  for f in 'A deferred finding is one `list` prints with `deferred=1`' \
           'its advice is its `not_now` line' \
           'Without the mark' \
           '`check-line` does not cover it' \
           '`fix_choice_own_way_none` is only for a recommendation that names no change, now or later'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
}

@test "a deferred finding no round left waits for nothing: the first line leaves it out, the second takes it checked" {
  g="$(section "$S" 'Gating')"
  for f in 'At `fix_choice_prompt` the line leaves out a deferred finding no round left' \
           'At `fix_choice_ways_prompt` such a finding, once checked, waits for nothing and stands in the line as any other checked finding' \
           'and, before `fix_choice_ways_prompt`, `--checked` with the ids checked in the window'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
}

@test "check-line runs before both prompts that carry a line" {
  g="$(section "$S" 'Gating')"
  for f in 'fix-choice.sh check-line' \
           'Before printing `fix_choice_prompt` or `fix_choice_ways_prompt`' \
           'Exit 4' 'a rejected line is never printed' 'Exit 3' 'Exit 2'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
}

@test "the ways of a deferred finding are gone" {
  ! grep -rn 'fix_choice_not_now_ways' "$ROOT/skills" "$ROOT/runtimes" || { echo "fix_choice_not_now_ways is still named"; return 1; }
  g="$(section "$S" 'Gating')"
  for f in 'or the bare id for a deferred finding no round left' 'whose way is never announced' \
           'For a deferred finding no round left, why it waits is'; do
    ! grep -qF -- "$f" <<<"$g" || { echo "Gating still asks a way of a deferred finding: $f"; return 1; }
  done
}

@test "a decision that is a choice is given by its sides" {
  g="$(section "$S" 'Gating')"
  for f in 'A decision that is a choice is given in `{findings}` by its sides, one per line, with no letter or number' \
           'each side a whole way, never a bare yes or no' \
           'a side that accepts a risk names it' \
           '`{line}` carries the recommended side verbatim' \
           'name that value or choice itself, a choice by its sides as step 4 gives them'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
}

@test "a checked deferred finding goes to the round, and the window says so" {
  g="$(section "$S" 'Gating')"
  grep -qF 'A deferred finding whose advice names a change waits for nothing: the window names it with `fix_choice_reason_not_now`, and a check sends it to the round, whose brief makes that change now.' <<<"$g" \
    || { echo "Gating: the opening paragraph does not send a checked deferred finding to the round"; return 1; }
}

@test "a deferred finding whose advice names a change takes the not-now reason and the orchestrator's view is its own" {
  g="$(section "$S" 'Gating')"
  for f in 'A deferred finding whose advice names a change — an edit of code or a document, with a condition or without — is not advised and takes `fix_choice_reason_not_now`, followed by its advice verbatim' \
           'when the orchestrator holds a view of its own on it, `fix_choice_not_now_view` follows at once' \
           "that is the only place the window gives the orchestrator's view of a deferred finding"; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
  ! grep -qF 'a deferred finding takes `fix_choice_reason_needs_way`:' <<<"$g" || { echo "Gating: every deferred finding still needs a way"; return 1; }
}

@test "the ways prompt gives its findings as a list and no Done hint" {
  g="$(section "$S" 'Gating')"
  for f in '`{findings}` is a list: for each finding a line `- <id> — <title>`, and under it, each as an item of its own, why it waits and then its ways' \
           '`fix_choice_done_closes_hint` is never printed with `fix_choice_ways_prompt`'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
}

@test "under discuss a deferred finding chosen to fix goes by its id" {
  d="$(grep -F '**The fix choice under `discuss`.**' "$S")"
  for f in 'a deferred finding the owner chose to fix goes by its id' \
           'and one the owner left as `<id>: ` and `fix_choice_leave_word`' \
           '`--checked` with the findings whose outcome is a fix'; do
    grep -qF -- "$f" <<<"$d" || { echo "discuss lost: $f"; return 1; }
  done
  ! grep -qF 'goes as at `fix_choice_ways_prompt`' <<<"$d" || { echo "discuss: a deferred finding still goes as at the ways prompt"; return 1; }
  ! grep -qF 'at a stop where `fix_choice_ways_prompt` would carry a deferred finding' <<<"$d" || { echo "discuss: still the old rule"; return 1; }
}

@test "a deferred finding a round left follows the rules for a finding a round left" {
  g="$(section "$S" 'Gating')"
  for f in 'deferred finding a round left is named as any finding a round left, and its line and `{findings}` follow the rules for a finding a round left' \
           'The line carries a deferred finding a round left by the rules for a finding a round left, as step 2 says, at both prompts.'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
}

@test "under discuss a deferred finding chosen to fix keeps the way the owner chose" {
  d="$(grep -F '**The fix choice under `discuss`.**' "$S")"
  grep -qF 'goes by its id, with the way the owner chose, if any' <<<"$d" \
    || { echo "discuss: the ways-prompt rule may override the owner's way"; return 1; }
}

@test "the orchestrator's view of a deferred finding is bounded" {
  g="$(section "$S" 'Gating')"
  grep -qF '`{view}` one sentence without its final period' <<<"$g" || { echo "Gating: {view} unbounded"; return 1; }
}

@test "in auto a deferred blocking finding goes to the round with the rest" {
  a="$(grep -F -- '- `auto`: a finding the Done stage closes, as **The fix choice.** defines it' "$S")"
  grep -qF 'A deferred blocking finding goes to the round with the rest: the brief makes the change its `**Not now:**` line names.' <<<"$a" \
    || { echo "auto bullet: no rule for a deferred blocking finding"; return 1; }
  grep -qF 'A blocking leave-as-is finding goes as it is: the round takes it as it is, and its brief, finding no change named, leaves it for the owner.' <<<"$a" \
    || { echo "auto bullet: no rule for a blocking leave-as-is finding"; return 1; }
}

@test "the not-now keys and the ways prompt hold their placeholders in both locales" {
  for l in en ru; do
    grep -qx '## fix_choice_reason_not_now' "$L/$l.md" || { echo "$l: no fix_choice_reason_not_now"; return 1; }
    [ -n "$(key "$l" fix_choice_reason_not_now | sed '/^$/d')" ] || { echo "$l: fix_choice_reason_not_now is empty"; return 1; }
    key "$l" fix_choice_not_now_view | grep -qF '{view}' || { echo "$l fix_choice_not_now_view: no {view}"; return 1; }
    p="$(key "$l" fix_choice_ways_prompt | sed '/^$/d')"
    for x in '{ids}' '{findings}' '{line}'; do grep -qF -- "$x" <<<"$p" || { echo "$l ways prompt: no $x"; return 1; }; done
    before="$(key "$l" fix_choice_ways_prompt | awk '$0=="{line}"{print prev; exit} {prev=$0}')"
    [ -n "$before" ] && [ "$before" != '{findings}' ] || { echo "$l ways prompt: no line of its own before {line}"; return 1; }
  done
}

@test "a reply that left a finding never asks stage_done_prompt when nothing goes" {
  g="$(section "$S" 'Gating')"
  for f in 'a reply whose every named finding is one of those, and that left none, announces the same and asks `stage_done_prompt`' \
           'When every named finding drops out, the reply left none and both groups are among them'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
}

@test "the English ways prompt reads for one id as for several" {
  first="$(key en fix_choice_ways_prompt | sed -n 1p)"
  ! grep -qF '{ids} need' <<<"$first" || { echo "en: {ids} need"; return 1; }
  grep -qF 'Your decision is needed for {ids}:' <<<"$first" || { echo "en: $first"; return 1; }
}

@test "the ways prompt rules say what the notices and the other ids are" {
  g="$(section "$S" 'Gating')"
  for f in 'the `fix_choice_own_way` and `fix_choice_own_way_none` notices step 3 prints before it are not an opening of its own' \
           'the other checked findings are named only in `{line}`' \
           'goes to `run-file.sh add-decision` all the same, which takes the findings left off older decisions and records nothing new'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
}

@test "the deferred finding's definition is a paragraph of its own" {
  grep -q '^A deferred finding is one `list` prints with `deferred=1`' "$S" \
    || { echo "the definition is buried inside another paragraph"; return 1; }
}

@test "step 1 gives the list line with deferred and the not_now line" {
  g="$(section "$S" 'Gating')"
  for f in 'ways=<N> deferred=<0|1> as_is=<0|1> title=<title>' '`left=<validation|done|owner|->` before `deferred=`' 'the `not_now text=<text>` line right after a finding with `deferred=1`' \
           'the `as_is text=<text>` line right after a finding with `as_is=1`'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating step 1 lost: $f"; return 1; }
  done
}

@test "a rebuilt line takes the recommendation with it and an emptied line is the go-on word" {
  g="$(section "$S" 'Gating')"
  for f in 'drop it from `{recommendation}` too' 'name it with `fix_choice_reason_needs_way`' 'a line left with no id is the stop'"'"'s go-on word'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
}

@test "the orchestrator backs Review.md up before a round and restores what a re-review lost" {
  for f in '**After Review: For Done carried.**' 'carry-check' '--restore' '`info_for_done_restored`' \
           'Right before the dispatch, in this order. First, copy `Review.md` and, when they exist, `Validation.md` and `Done.md` into `_archive/`' \
           'a `catch-up` takes the backup of `Review.md` and `Done.md` alone before its dispatch'; do
    grep -qF -- "$f" "$S" || { echo "SKILL.md lacks: $f"; return 1; }
  done
  awk '/^\*\*After Review: For Done carried\.\*\*/ { a = NR } /^\*\*The fix choice\.\*\*/ { b = NR } END { exit !(a && b && a < b) }' "$S" \
    || { echo "the carry check does not come before the fix choice"; return 1; }
  for l in en ru; do
    awk '/^## info_for_done_restored$/ { getline; print; exit }' "$L/$l.md" | grep -qF '{ids}' || { echo "$l.md: info_for_done_restored without {ids}"; return 1; }
    awk '/^## info_for_done_restored$/ { getline; print; exit }' "$L/$l.md" | grep -qF '{changed}' || { echo "$l.md: info_for_done_restored without {changed}"; return 1; }
  done
}

@test "a carry check after Done in the same dispatch warns instead of promising Done" {
  for f in '`warn_for_done_restored_after_done`' 'with `--done <task dir>/Done.md` when it holds no archived one'; do
    grep -qF -- "$f" "$S" || { echo "SKILL.md lacks: $f"; return 1; }
  done
  for l in en ru; do
    awk '/^## warn_for_done_restored_after_done$/ { getline; print; exit }' "$L/$l.md" | grep -qF '{ids}' || { echo "$l.md: no warn_for_done_restored_after_done"; return 1; }
  done
}

@test "Method B carries For Done in a re-review and restores it at Done" {
  for s in bug feature refactor test quick research review; do
    grep -qF 'A re-review first copies the earlier `Review.md` into `_archive/Review-<timestamp>.md`, unless the orchestrator already did' "$ROOT/skills/workflow-$s/SKILL.md" \
      || { echo "workflow-$s: no carry in a re-review"; return 1; }
  done
  for s in bug feature refactor test quick research epic; do
    grep -qF 'carry-check <the newest copy> Review.md --restore' "$ROOT/skills/workflow-$s/SKILL.md" \
      || { echo "workflow-$s: Done restores nothing"; return 1; }
  done
}

@test "a rewording with nothing restored is still announced" {
  grep -qF '`warn_for_done_reworded`' "$S" || { echo "SKILL.md lacks warn_for_done_reworded"; return 1; }
  for l in en ru; do
    awk '/^## warn_for_done_reworded$/ { getline; print; exit }' "$L/$l.md" | grep -qF '{changed}' || { echo "$l.md: no warn_for_done_reworded"; return 1; }
  done
}

@test "the offered line joins its findings with a semicolon" {
  g="$(section "$S" 'Gating')"
  for f in 'each finding a piece of its own, the pieces joined by `; `' \
           'the other checked findings, each a piece of its own, joined as step 3 joins them' \
           'the ids of the checked options, space-separated'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
  d="$(grep -F '**The fix choice under `discuss`.**' "$S")"
  grep -qF 'the pieces joined by `; `' <<<"$d" || { echo "discuss: no separator"; return 1; }
}

@test "a typed reply that opens a round is recorded finding by finding with only its own words" {
  g="$(section "$S" "The run's own words")"
  grep -qF -- '`add-decision` records each finding `fix-choice.sh parse` names in it with only the words said of it' <<<"$g" \
    || { echo "the run's own words: the recorded text is not per finding"; return 1; }
  ! grep -qF -- 'each finding `fix-choice.sh parse` names in it recorded with only' <<<"$g" || { echo "the run's own words keep the old sentence"; return 1; }
  ! grep -qF -- 'verbatim, with the ids' <<<"$g" || { echo "the run's own words still record the reply whole"; return 1; }
}

@test "a deferred finding a round left passes the check of the first line as checked" {
  g="$(section "$S" 'Gating')"
  f='before `fix_choice_prompt` at a stop that shows the findings a round left, `--checked` with the ids of the deferred findings a round left and of those it left that `list` prints with `as_is=1`'
  grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
}

@test "a deferred finding named only as a reference drops out of the round" {
  g="$(section "$S" 'Gating')"
  for f in 'a finding that `parse` prints with `ref=1`, and that is one `list` prints with `deferred=1` or a leave-as-is finding, drops out of the round' \
           'print `info_fix_choice_reference_dropped` with `{ids}`'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
  for l in en ru; do
    key "$l" info_fix_choice_reference_dropped | grep -qF '{ids}' || { echo "$l: no {ids}"; return 1; }
  done
  grep -qF -- 'In every typed reply of the fix choice that `parse` reads' <<<"$g" || { echo "the rule opening lost"; return 1; }
  ! grep -qF -- 'In every typed reply `parse` reads at this step' <<<"$g" || { echo "the rule opening is the old one"; return 1; }
}

@test "the reply to fix_choice_done_only drops a reference-only deferred finding too" {
  g="$(section "$S" 'Gating')"
  grep -qF -- 'a bare id included — except a finding the rule on `ref=1` above drops, announced with `info_fix_choice_reference_dropped` —' <<<"$g" \
    || { echo "done_only paragraph: no exception"; return 1; }
  ! grep -qF -- 'a finding of the rule above on `ref=1` aside' <<<"$g" || { echo "exit-1 bullet keeps the hedge"; return 1; }
}

@test "a repeated id stands for every finding that has it" {
  g="$(section "$S" 'Gating')"
  line() { grep -F -- "$1" <<<"$g" | head -1; }
  grep -qF 'prints both, each on its own line' <<<"$(line '1. Run `<core root>/scripts/fix-choice.sh list')" || { echo "step 1 is silent on a repeat"; return 1; }
  grep -qF 'stands once in {line}' <<<"$(line '3. The typed line stands in for the window')" || { echo "step 3 is silent on a repeat"; return 1; }
  grep -qF 'every finding with that id' <<<"$(line '5. A typed reply')" || { echo "step 5 is silent on a repeat"; return 1; }
  grep -qF 'a repeat included' <<<"$(line '   - exit 1 — the reply names and leaves no finding')" || { echo "all does not take a repeat"; return 1; }
  grep -qF 'every finding of a repeated id' <<<"$(line '6. `fix_findings` are')" || { echo "step 6 is silent on a repeat"; return 1; }
  grep -qF 'each id once' <<<"$(line '**The close option.**')" || { echo "the close option is silent on a repeat"; return 1; }
  grep -qF 'go to the round together' <<<"$(key en warn_fix_choice_unreadable)" || { echo "en warning is silent on a repeat"; return 1; }
  grep -qF "$(unescape '\u0438\u0434\u0443\u0442 \u0432 \u0440\u0430\u0443\u043d\u0434 \u0432\u043c\u0435\u0441\u0442\u0435')" <<<"$(key ru warn_fix_choice_unreadable)" || { echo "ru warning is silent on a repeat"; return 1; }
}

@test "a repeated id gives each of its findings its own words" {
  g="$(section "$S" 'Gating')"
  line() { grep -F -- "$1" <<<"$g" | head -1; }
  s3="$(line '3. The typed line stands in for the window')"
  for f in fix_choice_line_for_title fix_choice_line_as_review 'when the words its findings take differ' 'not when its id is among the `--checked` ids'; do
    grep -qF -- "$f" <<<"$s3" || { echo "step 3 lost: $f"; return 1; }
  done
  grep -qF 'its id also names the deferred finding' <<<"$(line '2. The window.')" || { echo "step 2 is silent on a shared deferred id"; return 1; }
  grep -qF 'a repeated id as step 3 gives it' <<<"$(line '   - otherwise the ids of the checked options')" || { echo "step 4 is silent on a repeated id"; return 1; }
  [ "$(key en fix_choice_line_for_title)" = 'for «{title}» — {way}' ] || { echo "en for_title: $(key en fix_choice_line_for_title)"; return 1; }
  [ "$(key en fix_choice_line_as_review)" = 'as the review recommends' ] || { echo "en as_review"; return 1; }
  [ "$(key ru fix_choice_line_for_title)" = "$(unescape '\u0434\u043b\u044f \u00ab{title}\u00bb \u2014 {way}')" ] || { echo "ru for_title: $(key ru fix_choice_line_for_title)"; return 1; }
  [ "$(key ru fix_choice_line_as_review)" = "$(unescape '\u043a\u0430\u043a \u0440\u0435\u043a\u043e\u043c\u0435\u043d\u0434\u0443\u0435\u0442 \u0440\u0435\u0432\u044c\u044e')" ] || { echo "ru as_review"; return 1; }
}

# A finding whose advice names no change has nothing for a round to do until the owner says what, so it
# gets no checkbox and never holds up the findings that have one.
@test "a leave-as-is finding is defined in a paragraph of its own" {
  d="$(grep '^A leave-as-is finding is one whose advice names no change' "$S")"
  [ -n "$d" ] || { echo "no definition of its own"; return 1; }
  for f in '`list` prints it with `as_is=1`' 'its advice is its `as_is` line' 'a `Review.md` written before the mark' \
           'one `list` prints with `deferred=1` and `as_is=1` is a deferred finding' \
           'A finding a round left, one the Done stage closes and one the next stage closes is never one, whatever mark it carries'; do
    grep -qF -- "$f" <<<"$d" || { echo "the definition lost: $f"; return 1; }
  done
}

@test "a leave-as-is finding gets no checkbox and takes the seventh reason" {
  g="$(section "$S" 'Gating')"
  for f in 'names one of seven reasons' 'A finding none of the seven fits is advised' \
           'a leave-as-is finding takes `fix_choice_reason_as_is`, followed by its advice verbatim, the seventh reason' \
           'A leave-as-is finding gets no checkbox, is never advised and does not count toward the questions or the rule of a stop with one finding' \
           '`{recommendation}` ends with `fix_choice_as_is_hint`, after the other two hints' \
           'and without `fix_choice_as_is_hint`'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
  for f in 'one of six reasons' 'a deferred finding whose advice names no change'; do
    ! grep -qF -- "$f" <<<"$g" || { echo "Gating still has: $f"; return 1; }
  done
}

@test "a not-approved stop with no checkbox asks the close question" {
  g="$(section "$S" 'Gating')"
  for f in 'At a stop whose go-on is the close option, when no finding has a checkbox, print `fix_choice_auq_intro` and ask the single-choice question of **The close option.** in place of the window' \
           'At the rounds-spent stop with no checkbox the typed line of step 3 stands in for the window' \
           'at a stop where no finding has a checkbox and the paragraphs above send it here' \
           'where no finding has a checkbox and so nothing can stand in it, is the word `{outcomes}` gives "stop"' \
           'or, under `discuss` and under `explain`, to the discussion of the leave-as-is findings, when the stop has any'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
}

@test "a bare id of a leave-as-is finding never starts a round" {
  g="$(section "$S" 'Gating')"
  for f in 'a named leave-as-is finding goes only when its line says `bare=0`; with `bare=1` it drops out, announced with `info_fix_choice_as_is_dropped`' \
           'when nothing is left to go, print `fix_choice_as_is_only` with `{ids}`' \
           'when findings the Done stage closes dropped out too, `fix_choice_done_only` is printed before it' \
           'and so does the reply to `fix_choice_as_is_only`' \
           'When the reply names some of them and no finding it names goes, a bare id of a leave-as-is finding prints `fix_choice_as_is_only` again' \
           'a bare id of a finding the Done stage closes sends it to a round'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
  grep -F -- '   - otherwise the ids of the checked options' <<<"$g" | grep -qF 'A leave-as-is finding the reply names goes by the same `bare=` rule' \
    || { echo "step 4: the ways reply has no rule for it"; return 1; }
  section "$S" "The run's own words" | grep -qF '`fix_choice_as_is_only`' || { echo "the run's own words do not name the prompt"; return 1; }
  grep -F 'Every typed reply of the fix choice is read against' <<<"$g" | grep -qF '`fix_choice_done_only` or `fix_choice_as_is_only`;' \
    || { echo "the prompt file does not hold the prompt"; return 1; }
}

@test "\"all\" leaves the leave-as-is findings out" {
  g="$(section "$S" 'Gating')"
  for f in 'every finding the stop shows except those the Done stage closes and the leave-as-is findings' \
           'less the findings the Done stage closes, the leave-as-is findings and those the next stage closes'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
}

@test "a leave-as-is finding named only as a reference drops out" {
  g="$(section "$S" 'Gating')"
  grep -F '`ref=1`' <<<"$g" | grep -qF 'with `deferred=1` or a leave-as-is finding' || { echo "the ref=1 rule does not name it"; return 1; }
}

@test "an id a leave-as-is finding shares keeps the other finding's checkbox" {
  g="$(section "$S" 'Gating')"
  for f in 'A finding whose id another finding shares that carries `**Not now:**` or `**Leave as is:**` is not advised' \
           'a leave-as-is finding that shares its id with one that is not goes wherever that one goes' \
           'a leave-as-is finding that shares its id with one that goes, goes too and is not announced as dropped' \
           'every finding of a repeated id goes, each verbatim, for "all" a leave-as-is finding that shares its id with one that goes included'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
}

@test "a round that left a leave-as-is finding shows it by the round's rules" {
  g="$(section "$S" 'Gating')"
  for f in 'A deferred finding a round left is named as any finding a round left' \
           'A finding a round left, one the Done stage closes and one the next stage closes is never one'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
}

@test "check-line's as_is lines drop a finding from the line" {
  g="$(section "$S" 'Gating')"
  for f in 'each finding of a `deferred` or `as_is` line' '`fix_choice_reason_not_now` or `fix_choice_reason_as_is`, as step 2 says' \
           'and at both prompts a leave-as-is finding'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
}

@test "the leave-as-is keys are in both locales" {
  ru="$(unescape '\u043e\u0441\u0442\u0430\u0432\u0438\u0442\u044c \u043a\u0430\u043a \u0435\u0441\u0442\u044c')"
  for l in en ru; do
    [ -n "$(key "$l" fix_choice_reason_as_is | sed '/^$/d')" ] || { echo "$l: no fix_choice_reason_as_is"; return 1; }
    key "$l" fix_choice_as_is_hint | grep -qF '<id>:' || { echo "$l: the hint names no id form"; return 1; }
    key "$l" info_fix_choice_as_is_only | grep -qx '{findings}' || { echo "$l: info_fix_choice_as_is_only has no line of findings"; return 1; }
    for k in info_fix_choice_as_is_dropped fix_choice_as_is_only; do
      key "$l" "$k" | grep -qF '{ids}' || { echo "$l $k: no {ids}"; return 1; }
    done
    key "$l" fix_choice_as_is_only | grep -qF '`<id>:' || { echo "$l: fix_choice_as_is_only names no id form"; return 1; }
    case $l in en) w='as is' ;; ru) w="$ru" ;; esac
    for k in approved blocking rounds_spent; do
      key "$l" "fix_choice_outcomes_$k" | grep -qF -- "$w" || { echo "$l fix_choice_outcomes_$k: \"all\" does not leave them out"; return 1; }
    done
    # A round left every finding this stop shows, so none of them is a leave-as-is finding.
    ! key "$l" fix_choice_outcomes_incomplete | grep -qF -- "$w" || { echo "$l fix_choice_outcomes_incomplete names findings the stop never shows"; return 1; }
  done
}

# An id list with no breaker shares its text, so a hint without `;` would give one finding's fix to all.
@test "the hints that ask for a message say how to separate the findings" {
  for l in en ru; do
    for k in fix_choice_as_is_hint fix_choice_done_closes_hint fix_choice_other_way_hint; do
      for f in '`;`' '`<id>; <id>: '; do
        key "$l" "$k" | grep -qF -- "$f" || { echo "$l $k lost: $f"; return 1; }
      done
    done
    key "$l" info_fix_choice_as_is_only | grep -qF '`<id>: ' || { echo "$l: info_fix_choice_as_is_only names no way to have one fixed"; return 1; }
  done
}

@test "a typed request that names a leave-as-is finding by its bare id starts no empty round" {
  g="$(section "$S" 'Gating')"
  r="$(grep -F -- '- A typed request — "fix review 001 m1 m2"' <<<"$g")"
  n="$(grep '^At the `manual` `APPROVED` stop, and at a `CHANGES_REQUESTED` stop shown as it' <<<"$g")"
  for f in 'is read as a typed reply of step 5' 'a leave-as-is finding it names with `bare=1` drops out'; do
    grep -qF -- "$f" <<<"$r" || { echo "the typed request lost: $f"; return 1; }
    grep -qF -- "$f" <<<"$n" || { echo "the no-window paragraph lost: $f"; return 1; }
  done
  grep -qF 'with no finding left to go no round starts. Otherwise it goes to `run-file.sh add-decision`' <<<"$r" \
    || { echo "the round still starts whatever drops out"; return 1; }
}
