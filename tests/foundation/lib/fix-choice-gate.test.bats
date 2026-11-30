#!/usr/bin/env bats
# changed: sweep skills conventions
# A Method A agent hears the owner's last typed message as the only user voice; an answer picked in
# an AUQ never reaches it. So the owner chooses the findings of a fix round in one typed reply, at
# the fix choice, and the findings come from scripts/fix-choice.sh. These hold the orchestrator to it.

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
fix_choice_outcomes_rounds_spent fix_choice_blocking_needs_fix fix_choice_unknown warn_fix_choice_unreadable"

@test "a choice made in an AUQ never starts a fix round" {
  w="$(section "$S" "The run's own words")"
  for f in '**A choice that must be typed.**' 'Method A' 'never starts a `fix-review`' '**The fix choice.**' \
           'appended to `user_directive` verbatim'; do
    grep -qF -- "$f" <<<"$w" || { echo "run's own words lost: $f"; return 1; }
  done
  for f in '| only AUQ choices of findings |' 'When it is asked:'; do
    ! grep -qF -- "$f" <<<"$w" || { echo "the old confirmation is still there: $f"; return 1; }
  done
}

@test "the fix choice reads the findings and the reply through fix-choice.sh" {
  g="$(section "$S" 'Gating')"
  for f in '**The fix choice.**' 'fix-choice.sh list' 'fix-choice.sh parse' '--only' 'fix_choice_prompt' \
           'warn_fix_choice_unreadable' 'fix_choice_unknown' 'fix_choice_blocking_needs_fix' \
           'fix_choice_outcomes_approved' 'fix_choice_outcomes_blocking' 'fix_choice_outcomes_incomplete' \
           'fix_choice_outcomes_rounds_spent' 'never from a retelling' 'never an AUQ'; do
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
}

@test "the stage-dispatch convention sends the fix choice through typed text" {
  d="$ROOT/conventions/stage-dispatch.md"
  grep -qF 'An AUQ answer never reaches the agent, whatever its order against that message' "$d" || { echo "stage-dispatch: no host paragraph"; return 1; }
  grep -qF '**The fix choice.**' "$d" || { echo "stage-dispatch: no fix choice"; return 1; }
}

@test "fix_findings hold the review's findings verbatim, never a decision" {
  g="$(section "$S" 'Gating')"
  grep -qF '`fix_findings` hold the findings verbatim: no decision, note or gloss is written into them' <<<"$g" || { echo "Gating: no verbatim rule"; return 1; }
}

# The line a Method B Done writes under a finding with more than one way lives only in the five
# Method B skills; the literal it writes when the directive chose the way is what these hold.
@test "a review-fix round names the literal for a way the owner's directive chose" {
  for p in bug feature refactor quick test; do
    d="$(awk '/^- \*\*Done\*\*/{f=1;print;next} f&&(/^- \*\*/||/^## /){exit} f' "$ROOT/skills/workflow-$p/SKILL.md")"
    grep -qF "\`by the owner's directive\`" <<<"$d" || { echo "workflow-$p: the Done bullet does not name the way-taken literal"; return 1; }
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
  [ "$(grep -cF 'each one it leaves gets `⊘ left by owner, <date>`' <<<"$g")" -ge 2 ] || { echo "auto leaves unnamed findings unticked"; return 1; }
}

@test "the findings of CHANGES_REQUESTED are the blocking ones only in auto" {
  g="$(section "$S" 'Gating')"
  ! grep -qF "The findings are the run's returned \`blocking_findings\`" <<<"$g" || { echo "stale sentence"; return 1; }
  grep -qF "In \`auto\` the findings are the run's returned \`blocking_findings\`" <<<"$g" || { echo "auto findings unnamed"; return 1; }
}
