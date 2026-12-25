#!/usr/bin/env bats
# [QUESTIONS_DIALOG] = buttons | discuss | explain says how the orchestrator asks the owner to decide
# item by item. A window keeps a question and its options short and takes one answer; an owner who
# wants each item explained, its options weighed and a recommendation argued, and the next item only
# once this one is settled, asked for that in chat at every stop. explain gives both: the message of
# the discussion for each item, then the window buttons would show, in the same turn. These hold the
# orchestrator to the discussion and to explain at the stops that list items: the open questions,
# the fix choice, the findings of a Review that is not approved, the estimation gate.

bats_require_minimum_version 1.5.0

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  S="$ROOT/skills/orchestrator/SKILL.md"
  L="$ROOT/skills/orchestrator/locales"
}

# A Russian string as \uXXXX escapes: no Cyrillic outside *.ru.md.
unescape() { python3 -c 'import sys; print(sys.argv[1].encode("ascii").decode("unicode_escape"))' "$1"; }
key() { awk -v h="## $2" '$0==h{f=1;next} f&&/^## /{exit} f' "$L/$1.md"; }
# The paragraph that opens with the bold title $1, up to the next blank line.
para() { awk -v t="$1" 'index($0, t)==1{f=1} f&&/^$/{exit} f' "$S"; }
has() { local text="$1"; shift; for t in "$@"; do grep -qF -- "$t" <<<"$text" || { echo "missing: $t"; return 1; }; done; }

@test "the discussion is one paragraph of Gating with its rules" {
  p="$(para '**The discussion (`questions_dialog = discuss`).**')"
  [ -n "$p" ] || { echo "no discussion paragraph"; return 1; }
  has "$p" 'resolve-settings.sh json' 'one item at a time' 'source order' 'in plain words' 'pros and cons' \
    'why' 'any number of turns' 'asked back' 'outcome of the discussion' 'its own' 'no window' \
    'trimmed and compared case-insensitively'
  has "$p" '`discuss_answer_hint`' '`discuss_defer_word`' '`stage_done_dialog_skip_word`' '`stage_done_dialog_cancel_word`'
  gating="$(awk '/^## Gating$/{f=1;next} f&&/^## /{exit} f' "$S")"
  grep -qF '**The discussion (`questions_dialog = discuss`).**' <<<"$gating" || { echo "not in Gating"; return 1; }
}

@test "how an item is worded: short, meaning first, checked facts, a named correction" {
  p="$(para '**How an item is worded.**')"
  [ -n "$p" ] || { echo "no wording paragraph"; return 1; }
  has "$p" 'one or two sentences' 'one concrete example' 'two to four short points' 'one sentence of reason' \
    'No part is dropped' 'Meaning first' 'in brackets' 'checked against the code or the tests before the message is sent' \
    'could not be checked' 'the check itself is not retold' 'says so plainly' 'what changed' 'stays verbatim' \
    'every answer the orchestrator gives'
  gating="$(awk '/^## Gating$/{f=1;next} f&&/^## /{exit} f' "$S")"
  grep -qF '**How an item is worded.**' <<<"$gating" || { echo "not in Gating"; return 1; }
}

@test "discuss and explain point at the wording rules and do not copy them" {
  for t in '**The discussion (`questions_dialog = discuss`).**' '**Explain (`questions_dialog = explain`).**'; do
    p="$(para "$t")"
    has "$p" '**How an item is worded.**'
    ! grep -qF 'one concrete example' <<<"$p" || { echo "copied into $t"; return 1; }
  done
}

@test "a corrected recommendation replaces the artifact's in the window, in accepting and in the record" {
  p="$(para '**A corrected recommendation.**')"
  [ -n "$p" ] || { echo "no corrected-recommendation paragraph"; return 1; }
  has "$p" '`auq_stage_recovery_recommended_suffix`' '`stage_done_dialog_accept`' '`explain_fix_recommended`' \
    '`discuss_rest_word`' 'is answer 1' 'is answer 3' 'never a bare id' '`explain_leave`' 'over what the paragraph of the stop says'
  # Each place that takes the artifact's recommendation names the exception.
  for t in 'Under `questions_dialog = discuss`, `stage_done_option_resolve`' \
           'Under `questions_dialog = explain`, `stage_done_option_resolve`' \
           '**The fix choice under `discuss`.**' '**The fix choice under `explain`.**'; do
    has "$(para "$t")" '**A corrected recommendation.**' || { echo "in: $t"; return 1; }
  done
}

@test "one stop, one way to answer: under discuss an item is answered by a typed reply" {
  line="$(grep -F '**One stop, one decision, one way to answer.**' "$S")"
  has "$line" '`questions_dialog = discuss`' 'typed reply'
}

@test "the discussion keys are in both locales with their placeholders" {
  for lang in en ru; do
    k="$(key "$lang" discuss_answer_hint)"
    has "$k" '{defer_word}' '{skip_word}' '{cancel_word}' '{extra}'
  done
  [ "$(key en discuss_defer_word | sed '/^$/d')" = defer ]
  [ "$(key ru discuss_defer_word | sed '/^$/d')" = "$(unescape '\u043e\u0442\u043b\u043e\u0436\u0438\u0442\u044c')" ]
}

@test "codex: the messages of the discussion are plain text by design" {
  row="$(grep -F '| `AskUserQuestion` / AUQ' "$ROOT/runtimes/codex-cli.md")"
  sentence="$(grep -oE 'Under `questions_dialog = discuss`[^|]*' <<<"$row")"
  has "$sentence" '**The discussion**' 'plain text by design' 'request_user_input' 'typed reply'
}

@test "explain is one paragraph of Gating with its rules" {
  p="$(para '**Explain (`questions_dialog = explain`).**')"
  [ -n "$p" ] || { echo "no explain paragraph"; return 1; }
  has "$p" '**The discussion' 'same turn' '`explain_answer_hint`' '`discuss_answer_hint`' 'records nothing' \
    'shown again' 'every item left' '`questions_dialog` itself does not change' 'asked back' 'its own'
  gating="$(awk '/^## Gating$/{f=1;next} f&&/^## /{exit} f' "$S")"
  grep -qF '**Explain (`questions_dialog = explain`).**' <<<"$gating" || { echo "not in Gating"; return 1; }
}

@test "one stop, one way to answer: under explain the message asks nothing and the window answers" {
  line="$(grep -F '**One stop, one decision, one way to answer.**' "$S")"
  has "$line" '`questions_dialog = explain`' 'asks nothing' 'window'
}

@test "the explain keys of the general rule are in both locales" {
  en="$(key en explain_answer_hint)"; ru="$(key ru explain_answer_hint)"
  [ -n "$en" ] && [ -n "$ru" ] || { echo "explain_answer_hint missing"; return 1; }
  has "$en" 'Other'
  has "$ru" "$(unescape '\u00ab\u0414\u0440\u0443\u0433\u043e\u0435\u00bb')"
  [ -n "$(key en explain_own_option_desc | sed '/^$/d')" ] || { echo "en explain_own_option_desc missing"; return 1; }
  [ -n "$(key ru explain_own_option_desc | sed '/^$/d')" ] || { echo "ru explain_own_option_desc missing"; return 1; }
}

@test "codex: under explain the message is plain text and the window goes through the menu" {
  row="$(grep -F '| `AskUserQuestion` / AUQ' "$ROOT/runtimes/codex-cli.md")"
  sentence="$(grep -oE 'Under `questions_dialog = explain`[^|]*' <<<"$row")"
  has "$sentence" '**The discussion**' 'plain text' 'request_user_input' 'same turn'
}

# The open-questions dialog, from its bold title to the paragraph after it.
qbyq() { awk '/^\*\*Q-by-Q resolution dialog\.\*\*/{f=1} f&&/^After the dialog finishes/{exit} f' "$S"; }

@test "open questions under discuss: the resolve option runs the discussion, not a window per item" {
  p="$(qbyq | awk 'index($0, "Under `questions_dialog = discuss`")==1{f=1} f&&/^$/{exit} f')"
  [ -n "$p" ] || { echo "no discuss paragraph in the Q-by-Q dialog"; return 1; }
  has "$p" '`stage_done_option_resolve`' '**The discussion' '`discuss_question_header`' '`stage_done_dialog_question`'
  has "$p" 'answer 1' 'answer 3' 'answer 5' 'answer 6' 'answer 7'
  has "$p" '[RESOLVED]' '## Open Questions Log'
  has "$p" '`stage_done_options_note`' '`{option_warnings}`' "orchestrator's own recommendation"
}

@test "the open-questions header key is in both locales with its placeholders" {
  for lang in en ru; do
    has "$(key "$lang" discuss_question_header)" '{n}' '{total}' '{section}' '{id}'
  done
}

@test "fix choice under discuss: every finding discussed in turn, no window and no ways prompt" {
  p="$(para '**The fix choice under `discuss`.**')"
  [ -n "$p" ] || { echo "no fix choice under discuss paragraph"; return 1; }
  has "$p" '**The discussion' 'more than 12' '`blocking_findings`' 'Codex' '`fix_choice_ways_prompt`'
  has "$p" 'exactly those the window would show' '`discuss_fix_skipped`' 'section=For Done' 'left=validation' 'left=done'
  has "$p" '`discuss_finding_header`' '`Review.md`' '`decision`' '`recommended=1`' '**Ways:**' \
    '`fix_choice_own_way`' '`fix_choice_own_way_none`' '`fix_choice_leave_word`' '`fix_choice_not_now`' \
    "never from a stage's summary"
  has "$p" '`discuss_rest_word`' '`discuss_rest_hint`' '`{recommendation}`'
  has "$p" 'go-on word' '`fix_choice_blocking_needs_fix`'
}

@test "fix choice under discuss: the line is built, checked, confirmed, then parsed, in that order" {
  p="$(para '**The fix choice under `discuss`.**')"
  python3 - "$p" <<'PY'
import sys
p = sys.argv[1]
order = ["`{line}`", "check-line", "`discuss_fix_confirm`", "`discuss_confirm_word`", "parse", "step 5"]
at = 0
for t in order:
    at = p.find(t, at)
    assert at >= 0, "not found in order: " + t
    at += len(t)
PY
}

@test "the fix choice discussion keys are in both locales with their placeholders" {
  for lang in en ru; do
    has "$(key "$lang" discuss_finding_header)" '{n}' '{total}' '{id}' '{title}'
    has "$(key "$lang" discuss_fix_skipped)" '{ids}'
    has "$(key "$lang" discuss_fix_confirm)" '{outcomes}' '{line}' '{confirm_word}'
    has "$(key "$lang" discuss_rest_hint)" '{rest_word}'
    has "$(key "$lang" info_discuss_fix_dispatch)" '{outcomes}'
    [ -n "$(key "$lang" discuss_confirm_word | sed '/^$/d')" ]
    [ -n "$(key "$lang" discuss_rest_word | sed '/^$/d')" ]
  done
  [ "$(key ru discuss_confirm_word | sed '/^$/d')" = "$(unescape '\u0434\u0430')" ]
  [ "$(key ru discuss_rest_word | sed '/^$/d')" = "$(unescape '\u043e\u0441\u0442\u0430\u043b\u044c\u043d\u044b\u0435 \u043f\u043e \u0440\u0435\u043a\u043e\u043c\u0435\u043d\u0434\u0430\u0446\u0438\u0438')" ]
}

# The estimation gate paragraph with the bullets under it, up to the next bold paragraph.
egate() { awk '/^\*\*After Plan: the estimation gate\.\*\*/{f=1;print;next} f&&/^\*\*/{exit} f' "$S"; }

@test "the estimation gate asks row by row, right after the run forecast" {
  p="$(egate)"
  [ -n "$p" ] || { echo "no estimation gate paragraph"; return 1; }
  awk '/^\*\*After Plan: the run forecast\.\*\*/{f=1;next} f&&/^\*\*/{print;exit}' "$S" | grep -qF '**After Plan: the estimation gate.**' \
    || { echo "not right after the run forecast"; return 1; }
  has "$p" '`estimation_gate: blocked`' '`pending_user`' 'estimation-conditions.sh list' 'estimation-conditions.sh set' 'in `auto` as well'
  has "$p" '`Draft`' 'the general stop'
  has "$p" '`estimation_row_question`' '`estimation_row_accept`' '`estimation_row_defer`' '`confirm_dispatch_cancel`' '"Other"' '`resolved`'
  has "$p" '**The discussion'
  has "$p" 'owner, <ISO date>:' '## Open Questions Log' '[Plan] C<row>' 'lint-artifact-readability.sh'
  has "$p" 'start_stage=Plan' 'dispatches nothing'
}

@test "the convention: the orchestrator writes the owner's answer, the architect never rewrites it" {
  c="$ROOT/conventions/estimation-gate.md"
  grep -qF "the orchestrator writes the owner's answer into the row" "$c" || return 1
  grep -qF "never rewrites an owner's answer" "$c" || return 1
  ! grep -qF "the architect writes the owner's answer" "$c" || { echo "the old rule is still there"; return 1; }
}

@test "the estimation gate keys are in both locales with their placeholders" {
  for lang in en ru; do
    has "$(key "$lang" estimation_row_question)" '{n}' '{total}' '{condition}' '{owner}' '{evidence}'
    [ -n "$(key "$lang" estimation_row_accept | sed '/^$/d')" ]
    [ -n "$(key "$lang" estimation_row_defer | sed '/^$/d')" ]
  done
}

@test "fix choice under discuss: cancel stops the run, defer is leave, and the intro is printed first" {
  p="$(para '**The fix choice under `discuss`.**')"
  has "$p" 'the cancel word stops the run' '`fix_choice_auq_action_stop`' 'the defer word is leave' \
    '`fix_choice_auq_intro`' 'once, before'
  ! grep -qF 'shows the stop again from the start' <<<"$p" || { echo "cancel still restarts the stop"; return 1; }
}

@test "fix choice under discuss: a stop with no id line keeps the typed line of step 3" {
  p="$(para '**The fix choice under `discuss`.**')"
  has "$p" 'keep the typed line of step 3' '`blocking_findings`' '`id=?`' 'exit 2'
  ! grep -qF 'the `CHANGES_REQUESTED` stop whose findings are `blocking_findings`, and every stop in Codex' <<<"$p" \
    || { echo "blocking_findings is still discussed"; return 1; }
}

@test "the estimation gate: any unreadable row keeps the general stop, and the evidence goes on stdin" {
  p="$(egate)"
  has "$p" 'any line on stderr' 'on its stdin'
  ! grep -qF '"owner, <ISO date>:' <<<"$p" || { echo "the evidence is still a quoted argument"; return 1; }
}

@test "fix choice under discuss: nothing to fix where Review is not approved asks the close question again" {
  p="$(para '**The fix choice under `discuss`.**')"
  has "$p" 'except at a stop whose go-on is the close option, which has none: there no line is offered, `fix_choice_blocking_needs_fix` is printed, and the question of **The close option.** is asked again' \
    '`fix_choice_auq_action_name_findings` there clears every outcome and starts the discussion from the first finding'
  # A restart by itself leaves the close, which the printed key names, off the screen.
  ! grep -qF 'the discussion starts again from the first finding' <<<"$p" || { echo "the discussion still restarts by itself"; return 1; }
  has "$(para '**The close option.**')" 'a typed reply, or a discussion under `discuss` or under `explain`, that sends no finding to a round'
}

@test "fix choice under explain: nothing to fix asks the close question again, and only the review button restarts" {
  p="$(para '**The fix choice under `explain`.**')"
  has "$p" 'At a stop whose go-on is the close option a `{line}` with no finding to fix prints `fix_choice_blocking_needs_fix` and asks the question of **The close option.** again, as under `discuss`' \
    '`explain_fix_confirm_review` clears every outcome and starts the discussion again from the first finding'
  [ "$(grep -oF 'starts the discussion again from the first finding' <<<"$p" | wc -l)" -eq 1 ] \
    || { echo "something beside the review button restarts the discussion"; return 1; }
}

@test "fix choice under discuss: a waiting finding left goes into the line, so the record sees it" {
  p="$(para '**The fix choice under `discuss`.**')"
  has "$p" 'waits for the owner' '`<id>: ` and `fix_choice_leave_word`' '`info_fix_choice_left_by_owner`' '`add-decision`'
}

@test "fix choice under discuss: the confirmed line is the line it offered, parsed without the prompt file" {
  p="$(para '**The fix choice under `discuss`.**')"
  has "$p" 'without `--prompt`' 'with `--prompt`' 'everything printed at this stop' '**The line it offered.**'
  grep -qF '`discuss_confirm_word` and `discuss_rest_word` are words of this stop' <<<"$p" || return 1
}

@test "fix choice under discuss: a line of bare ids no finding of which waits is not confirmed, as checked ids are not" {
  p="$(para '**The fix choice under `discuss`.**')"
  has "$p" 'The confirmation is skipped when it would check nothing' 'only bare ids joined by `; `' \
    'none of the findings it names waits for the owner' '`fix_choice_reason_needs_way`' \
    '`check-line` gave exit 0 on the line as first built, with no rebuild' \
    '`info_discuss_fix_dispatch`' 'without `--prompt` and without `add-decision`' \
    '**The line it offered.** does not name it'
  has "$p" 'Every other line is confirmed' 'a way other than the recommended one' \
    '`fix_choice_leave_word` for a finding that waits' 'a bare id of a finding that waits' \
    'the go-on word' 'a line rebuilt after `check-line`'
}

@test "open questions under discuss: accepting the recommendation and an option of the orchestrator's own have their answers" {
  p="$(qbyq | awk 'index($0, "Under `questions_dialog = discuss`")==1{f=1} f&&/^$/{exit} f')"
  has "$p" 'answer 2' 'k = 0 or k ≥ 4' "an option of the orchestrator's own" '`none offered`'
}

@test "the discussion: a non-empty extra follows the hint after a space, and the hint has no leading space" {
  has "$(para '**The discussion (`questions_dialog = discuss`).**')" 'after one space'
  for lang in en ru; do
    v="$(key "$lang" discuss_rest_hint | sed '/^$/d')"
    [ "${v# }" = "$v" ] || { echo "$lang discuss_rest_hint starts with a space"; return 1; }
  done
}

@test "the English discussion keys quote with straight quotes, as en.md does" {
  for k in discuss_answer_hint discuss_fix_confirm discuss_rest_hint info_discuss_fix_dispatch; do
    ! key en "$k" | grep -qF '«' || { echo "en $k uses guillemets"; return 1; }
  done
}

@test "the estimation gate creates Questions.md when it is absent" {
  has "$(egate)" '`Questions.md` (created if absent)'
}

@test "under buttons, free text that settles no outcome goes to the discussion at two stops" {
  p="$(para '**The discussion (`questions_dialog = discuss`).**')"
  has "$p" 'Under `buttons`, the default' '**Q-by-Q resolution dialog.**' '**After Plan: the estimation gate.**' \
    'settles no outcome' 'is not recorded' 'every item left' 'shows no more windows' 'scope is unclear' \
    'comes in a window again' 'is asked back, and nothing is recorded until it is' '`questions_dialog` itself does not change'
  exc="$(sed -n 's/.*\(with one exception.*itself does not change\).*/\1/p' <<<"$p")"
  [ -n "$exc" ] || { echo "no exception sentence"; return 1; }
  has "$exc" '**Q-by-Q resolution dialog.**' '**After Plan: the estimation gate.**' 'settles no outcome' 'when in doubt, is asked back'
  ! grep -qF 'fix choice' <<<"$exc" || { echo "the exception names the fix choice"; return 1; }
}

@test "open questions under buttons: one item per window, the next only once this one is read" {
  has "$(qbyq | head -1)" 'exactly one item, never several' 'once the answer to this one is read'
}

@test "open questions under buttons: free text that settles no outcome records nothing" {
  a3="$(qbyq | grep -F '3. The user'"'"'s own words')"
  has "$a3" 'free-text option' '`stage_done_dialog_skip_word`' '`stage_done_dialog_defer`' 'settles no outcome' \
    'nothing is recorded' '[RESOLVED]' 'as **The discussion (`questions_dialog = discuss`).** says for `buttons`'
  skip=$(grep -bo 'stage_done_dialog_skip_word' <<<"$a3" | head -1 | cut -d: -f1)
  none=$(grep -bo 'settles no outcome' <<<"$a3" | head -1 | cut -d: -f1)
  [ "$skip" -lt "$none" ] || { echo "the skip and cancel words are not read first"; return 1; }
  defer=$(grep -bo 'asks to defer' <<<"$a3" | head -1 | cut -d: -f1)
  [ -n "$defer" ] && [ "$defer" -lt "$none" ] || { echo "a typed defer is not read before the outcome"; return 1; }
}

@test "the estimation gate under buttons: text that settles nothing writes nothing and goes to the discussion" {
  b="$(egate | grep -F -- '- `buttons`:')"
  has "$b" 'text that settles the condition is `resolved`' 'settles nothing writes nothing' 'no `set`' \
    'no log entry' 'as **The discussion (`questions_dialog = discuss`).** says for `buttons`'
  ! grep -qF 'Text in "Other" is `resolved`' <<<"$b" || { echo "any Other text is still resolved"; return 1; }
}

@test "open questions under buttons: free text naming an option is that option's answer, not rejected with the rest" {
  a3="$(qbyq | grep -F '3. The user'"'"'s own words')"
  has "$a3" 'answer 1' 'answer 2' "a decision of the owner's own is the answer"
  ! grep -qF "one of the options, a decision of the owner's own — is the answer" <<<"$a3" || { echo "an option typed in Other is still answer 3"; return 1; }
}

@test "one stop, one way to answer: under buttons an item whose Other text settles no outcome goes to the discussion" {
  line="$(grep -F '**One stop, one decision, one way to answer.**' "$S")"
  has "$line" 'under `buttons`' 'settles no outcome' 'in a window again'
}

@test "the estimation gate under buttons: text that asks to accept or defer the row is that button" {
  b="$(egate | grep -F -- '- `buttons`:')"
  has "$b" 'asks to accept or defer the row is `estimation_row_accept` or `estimation_row_defer`'
  acc=$(grep -bo 'asks to accept or defer' <<<"$b" | head -1 | cut -d: -f1)
  none=$(grep -bo 'settles nothing' <<<"$b" | head -1 | cut -d: -f1)
  [ "$acc" -lt "$none" ] || { echo "a typed accept or defer is not read before the outcome"; return 1; }
}

@test "open questions under explain: the message, then the item's window" {
  p="$(qbyq | awk 'index($0, "Under `questions_dialog = explain`")==1{f=1} f&&/^$/{exit} f')"
  [ -n "$p" ] || { echo "no explain paragraph in the Q-by-Q dialog"; return 1; }
  has "$p" '**Explain' '`discuss_question_header`' '`stage_done_dialog_question`' '`explain_own_option_desc`' \
    'answer 3' 'none offered' '[RESOLVED]' '## Open Questions Log' '`{option_warnings}`'
}

@test "open questions under explain: Other text that settles nothing is answered and the window comes again" {
  p="$(qbyq | awk 'index($0, "Under `questions_dialog = explain`")==1{f=1} f&&/^$/{exit} f')"
  has "$p" 'does not go to the discussion' 'last sentence of answer 3' 'shown again' \
    'only text that asks for every item left to be discussed in chat'
  carve=$(grep -bo 'does not go to the discussion' <<<"$p" | head -1 | cut -d: -f1)
  rest=$(grep -bo 'Answers 1–7 are otherwise as above' <<<"$p" | head -1 | cut -d: -f1)
  [ "$carve" -lt "$rest" ] || { echo "answer 3's discussion rule is inherited before it is carved out"; return 1; }
  line="$(grep -F 'Under `questions_dialog = discuss`, **The discussion' "$S" | grep -F 'review_not_approved_prompt')"
  has "$line" 'under `explain`' 'settles no outcome is answered and the window shown again'
}

@test "open questions under explain: the artifact's recommendation is the first button at k = 0, answer 2" {
  p="$(qbyq | awk 'index($0, "Under `questions_dialog = explain`")==1{f=1} f&&/^$/{exit} f')"
  has "$p" 'the first button is `stage_done_dialog_accept`' 'no `explain_own_option_desc`' \
    'up to two, with no suffix' 'carries `recommended` is answer 2' \
    'more than two beside `recommended`, more than three without it' '`stage_done_dialog_many_options_hint`' \
    'At k ≥ 4 with `recommended` `null`' "carries the orchestrator's own recommendation, is answer 3"
  ! grep -qF "One thing differs from \`buttons\`, at k = 0" <<<"$p" || { echo "k = 0 still has no place for the artifact's recommendation"; return 1; }
}

@test "a not-approved Review's findings under explain: a message and the window per finding" {
  line="$(grep -F 'Under `questions_dialog = discuss`, **The discussion' "$S" | grep -F 'review_not_approved_prompt')"
  [ -n "$line" ] || { echo "no step 2 of review_not_approved_resolve"; return 1; }
  has "$line" '`questions_dialog = explain`' '**Explain'
}

@test "the estimation gate under explain: the discuss message, then the buttons window" {
  e="$(egate | grep -F -- '- `explain`:')"
  [ -n "$e" ] || { echo "no explain item in the estimation gate"; return 1; }
  has "$e" '`estimation_row_question`' '`estimation_row_accept`' '`estimation_row_defer`' '`confirm_dispatch_cancel`' \
    '`auq_stage_recovery_recommended_suffix`' 'shown again' '`resolved`'
}

@test "fix choice under explain: what the discuss paragraph says holds, the two typed-line stops stay typed" {
  p="$(para '**The fix choice under `explain`.**')"
  [ -n "$p" ] || { echo "no fix choice under explain paragraph"; return 1; }
  has "$p" '**The fix choice under `discuss`.**' '`blocking_findings`' 'id=?' '`fix_choice_auq_action_question`' \
    '`fix_choice_auq_intro`' '`discuss_fix_skipped`'
  # The skip rule it inherits names its exception where it is listed, not only further down.
  has "$p" '`info_discuss_fix_dispatch` (save the exception below for a stop with a finding the Done stage closes)'
}

@test "fix choice under explain: one window per finding, its options by the number of ways" {
  p="$(para '**The fix choice under `explain`.**')"
  has "$p" '`explain_finding_question`' 'k = 0' '`explain_fix_bare`' 'k ≥ 4' '`explain_fix_recommended`' \
    '`explain_leave`' '`stage_done_dialog_skip`' '`confirm_dispatch_cancel`' '`auq_stage_recovery_recommended_suffix`' \
    '`fix_choice_own_way`' '`stage_done_dialog_hidden_hint`' '`discuss_rest_hint`'
}

@test "fix choice under explain: Other gives an own way, the rest word, or a question answered and the window again" {
  p="$(para '**The fix choice under `explain`.**')"
  has "$p" '`discuss_rest_word`' 'shown again' '`fix_choice_auq_action_stop`' \
    'a question, an objection or a request' 'every finding left to be discussed in chat' 'as **Explain'
  ! grep -qF 'any text that settles no outcome' <<<"$p" || { echo "a catch-all swallows the request to discuss in chat"; return 1; }
}

@test "fix choice under explain: the line is confirmed in a window" {
  p="$(para '**The fix choice under `explain`.**')"
  has "$p" '`explain_fix_confirm`' '`explain_fix_confirm_question`' '`explain_fix_confirm_send`' '`discuss_confirm_word`' \
    'without `--prompt`' '**The line it offered.**' '`explain_fix_confirm_review`' 'first finding' 'with `--prompt`' \
    '`info_discuss_fix_dispatch`' '`fix_choice_blocking_needs_fix`'
}

@test "fix choice under explain: the intro sends no one to a message, and a typed message is Other of the window" {
  p="$(para '**The fix choice under `explain`.**')"
  has "$p" '`fix_choice_auq_intro` takes `{recommendation}` without `fix_choice_other_way_hint` and `fix_choice_done_closes_hint`, and without `fix_choice_as_is_hint`' \
    'A typed message sent instead of answering a finding'"'"'s window or the confirmation window is read as text in "Other" of that window' \
    '`fix_choice_reason_done_closes`' 'not one `list` printed with `left=done`' \
    'in "Other" of the confirmation window' 'the confirmation is never skipped'
}

@test "fix choice under explain: Other in the confirmation window changes the outcomes it names" {
  p="$(para '**The fix choice under `explain`.**')"
  has "$p" 'changes those outcomes alone' 'rebuilds `{line}` by the rules of the result' '`check-line` again' \
    'opens the confirmation window again' 'Only text that reads as a whole line for the round goes to `parse`' \
    'nothing is sent until it is'
  # A finding the Done stage closes that the owner gave a piece is checked, so its Not now makes no exit 4.
  has "$p" 'its `--checked` naming' 'each finding the Done stage closes that the owner gave a piece here' 'makes no exit 4'
  ! grep -qF 'A line of the owner'"'"'s own in "Other" goes to `parse` as it is' <<<"$p" || { echo "any Other text is still a whole line"; return 1; }
}

@test "fix choice under explain: the many-options hint, leave in Other, the own-way notice, the prompt file" {
  p="$(para '**The fix choice under `explain`.**')"
  has "$p" 'with `stage_done_dialog_many_options_hint` at k ≥ 4, and always last with `discuss_rest_hint`' \
    'or a request in the owner'"'"'s own words to leave the finding as it is is `explain_leave`' \
    '`fix_choice_own_way`, or `fix_choice_own_way_none` when the sources name no way' \
    'each finding'"'"'s message and its window'"'"'s question, option labels and descriptions' \
    'the confirmation window'"'"'s question, option labels and descriptions'
  k4="$(grep -F -- '- **k ≥ 4.** `explain_fix_recommended`' "$S")"
  has "$k4" '`stage_done_dialog_many_options_hint`'
}

@test "fix choice under discuss: a leave-as-is finding is discussed and leave is its recommended outcome" {
  p="$(para '**The fix choice under `discuss`.**')"
  has "$p" 'and the leave-as-is findings, which have no checkbox' 'its recommended outcome is leave' \
    'a fix with no way named records nothing: the orchestrator asks what to do' 'leave keeps it out of the line' \
    'quoted verbatim after `fix_choice_reason_as_is`' 'without `fix_choice_as_is_hint`'
  has "$p" 'a leave-as-is finding the owner chose to fix goes as `<id>: ` and the way the owner chose' \
    'whose outcome is a fix, a leave-as-is finding among them' 'the way of a leave-as-is finding'
}

@test "fix choice under discuss: a stop of leave-as-is findings is discussed only after the close question" {
  p="$(para '**The fix choice under `discuss`.**')"
  has "$p" 'every finding one a later stage closes or a leave-as-is finding' \
    'with one exception: at a stop whose go-on is the close option they ask the question of **The close option.**' \
    'the typed line that stands in at the rounds-spent stop included' \
    '`fix_choice_auq_action_name_findings` there opens the discussion of the leave-as-is findings'
  # Review is not APPROVED at the done-only stop and at the rounds-spent stop either, and neither asks it.
  ! grep -qF 'at a stop where Review is not `APPROVED` they ask' <<<"$p" || { echo "the exception takes in stops with another go-on"; return 1; }
  # A repeated id makes list exit 2, and that stop keeps the typed line, so the discussion has no rule for it.
  ! grep -qF 'another finding with the same id' <<<"$p" || { echo "a rule for an id the discussion never meets"; return 1; }
  has "$(para '**The close option.**')" 'when the stop has any and `list` gave neither exit 2 nor a line with `id=?`, which keep the typed line'
}

@test "fix choice under explain: a leave-as-is finding has no bare fix and no skip" {
  p="$(para '**The fix choice under `explain`.**')"
  b="$(grep -F -- '- **A leave-as-is finding.**' <<<"$p")"
  [ -n "$b" ] || { echo "no leave-as-is item in the k list"; return 1; }
  has "$b" 'Whatever `k` is' '`explain_leave`' '`auq_stage_recovery_recommended_suffix`' '`confirm_dispatch_cancel`' \
    'no `explain_fix_bare`' 'no `stage_done_dialog_skip`' '`fix_choice_own_way_none`' \
    "a fix with no way named is asked back, and the finding's window is shown again" \
    'in "Other" of the confirmation window it is asked back too, and the confirmation window is shown again'
  [ "$(grep -F -- '- **' <<<"$p" | head -1)" = "$b" ] || { echo "the item is not first in the k list"; return 1; }
}

@test "the fix choice explain keys are in both locales with their placeholders" {
  for lang in en ru; do
    has "$(key "$lang" explain_finding_question)" '{n}' '{total}' '{id}' '{title}'
    c="$(key "$lang" explain_fix_confirm)"
    has "$c" '{outcomes}' '{line}'
    ! grep -qF '{confirm_word}' <<<"$c" || { echo "$lang explain_fix_confirm names {confirm_word}"; return 1; }
    for k in explain_fix_bare explain_fix_recommended explain_leave explain_fix_confirm_question \
      explain_fix_confirm_send explain_fix_confirm_review; do
      [ -n "$(key "$lang" "$k" | sed '/^$/d')" ] || { echo "$lang $k missing"; return 1; }
    done
  done
}

@test "after Plan: the open questions are asked, a logged one is not, an answer against the plan repeats it" {
  p="$(para '**After Plan: its open questions.**')"
  [ -n "$p" ] || { echo "no paragraph"; return 1; }
  has "$p" '`manual`' 'FEATURE, BUG, REFACTOR, TEST and EPIC' 'open-questions.sh --log' '`logged`' \
    'no new log entry' 'asked as usual' '`recommended`' 'corrected' '`**Plan again:** <decision>`' \
    '`info_plan_again`' '`start_stage=Plan` with `stage_scope=single`' 'one dispatch' 'never the code stage' 'In `auto`'
  # The check before a code stage refers to these rules by name.
  has "$p" '- **Same question.**' '- **Matching answer.**' '- **Any other answer.**' '- **Edited by hand.**' \
    '- **Plan is due.**' '- **The repeat.**' '- **A window while Plan is due.**'
  has "$p" 'never a list item' 'whichever value of `questions_dialog`'
  has "$(after_plan 'The repeat.')" 'It is not a `redo`' 'nothing is archived and no confirmation is asked' \
    'a held `redo` or `restart` keeps its action for the dispatch that follows'
  # Plan goes by whether Plan.md exists, so neither repeat needs an action of its own.
  for r in "$(after_plan 'The repeat.')" "$(egate | grep -F 'With no `pending_user` row left')"; do
    has "$r" "the run's own \`action\`"
    ! grep -qF 'action=continue' <<<"$r" || { echo "a repeat still goes with action=continue"; return 1; }
  done
  s="$(para '**Scope:**')"
  ! grep -qF 'NOT run after Plan' <<<"$s" || { echo "Scope still forbids Plan"; return 1; }
  has "$s" 'does NOT run after Execute / Validation / Review / Done' '**After Plan: its open questions.**'
  has "$(egate | grep -F 'With no `pending_user` row left')" '**After Plan: its open questions.**' \
    'one dispatch of Plan alone' 'in `auto` the dispatch has `start_stage=Plan`, in the run'\''s mode and up to the run'\''s end stage'
  has "$(para 'After the dialog finishes')" '**After Plan: its open questions.**'
  for lang in en ru; do has "$(key "$lang" info_plan_again)" '{ids}'; has "$(key "$lang" info_plan_due)" '{ids}'; done
  grep -qF 'asked after Plan' "$ROOT/conventions/task-scale.md"
}

# One item of the paragraph, by its bold name.
after_plan() { para '**After Plan: its open questions.**' | grep -F -- "- **$1**"; }

@test "after Plan: a logged answer the plan was not written for marks the item and dispatches nothing itself" {
  has "$(after_plan 'Same question.')" 'is not the item'\''s `recommended`, or that is in doubt, or `recommended` is `null`' \
    'the line of **Any other answer.**, with `logged.decision`' 'That alone dispatches nothing' 'its continue runs Plan'
}

@test "after Plan: while Plan is due every window says so, and its continue runs Plan" {
  has "$(after_plan 'Plan is due.')" 'open-questions.sh waits' '`replan`' \
    'when that is the line under the conditions table, otherwise `Plan.md:<line>`'
  has "$(after_plan 'A window while Plan is due.')" 'the general stop included' '`info_plan_due`' \
    '`stage_done_option_continue`' 'never the code stage'
}

@test "after Plan: an item edited by hand is the owner's decision" {
  has "$(after_plan 'Edited by hand.')" '`stage_done_option_edit`' 'did not carry `[RESOLVED]` before the edit and carries it now' \
    'a `[RESOLVED]` item with a number and no log entry for that number' 'logged like any answer of the dialog' "from the item's own text" \
    '**Any other answer.**' 'no answer text, the mark comes off and the item is asked' \
    '`[RESOLVED]` or `[DEFERRED]` the owner removed' 'does not close it in that stop'
}

@test "after Plan: the conditions come first, and only an asked one left pending holds the questions back" {
  has "$(after_plan 'With `estimation_gate: blocked`.')" 'With every one of them answered' \
    'When a condition that was asked is left pending' 'A blocked gate that asked no condition'
}

@test "answered conditions leave a Plan again line that the scripts read, and Run.json waits for the repeat" {
  has "$(egate | grep -F -- '- After each answer:')" 'In `manual`' 'under the conditions table' \
    '`**Plan again:** C1, C3`' 'at once' 'never a second line'
  has "$(awk '/^- \*\*Deleted\*\*/{f=1;print;next} f&&/^- /{exit} f' "$S")" 'never while Plan is due' \
    '**After Plan: its open questions.**'
  f="$BATS_TEST_TMPDIR/Plan.md"
  printf '%s\n' '## Open Questions' '' '- [RESOLVED] Q1. Which size?' '' '## Estimation' '' '### Estimation conditions' '' \
    '| Condition | Owner | Status | Evidence / next action |' '|---|---|---|---|' \
    '| Contract frozen | Backend | pending_user | Ask |' '| Design ready | Designer | pending_user | Ask |' '' \
    '**Plan again:** C1' '' '## Notes' >"$f"
  printf 'owner, 2026-12-24: yes' | "$ROOT/scripts/estimation-conditions.sh" set "$f" 2 accepted
  run --separate-stderr "$ROOT/scripts/estimation-conditions.sh" list "$f"
  [ "$status" -eq 0 ] && [ -z "$stderr" ] || { echo "$status $stderr"; return 1; }
  [ "$(python3 -c 'import json,sys; print([r["status"] for r in json.loads(sys.argv[1])])' "$output")" = "['pending_user', 'accepted']" ] \
    || { echo "$output"; return 1; }
  grep -qxF '**Plan again:** C1' "$f"
  run "$ROOT/scripts/open-questions.sh" waits "$f"
  [ "$(python3 -c 'import json,sys; print([(r["id"], r["state"], r["line"]) for r in json.loads(sys.argv[1])])' "$output")" = "[(None, 'replan', 14)]" ] \
    || { echo "$output"; return 1; }
}

@test "before a code stage: a phase that waits for an answer holds it" {
  p="$(para '**Before a code stage: the answers it waits for.**')"
  [ -n "$p" ] || { echo "no paragraph"; return 1; }
  has "$p" '`manual`' 'open-questions.sh waits' '`continue`' '`start_phase`' '`fix-review`' '`catch-up`' \
    '`open`' '`deferred`' '`unknown`' '`replan`' '`answer_wait_intro`' '`answer_wait_unknown`' '`answer_wait_needs_decision`' \
    'no `stage_done_dialog_defer` and no `stage_done_dialog_skip`' '`[DEFERRED]` becomes `[RESOLVED]`' \
    '**After Plan: its open questions.**' '`status_cancelled_user_no`' 'before `run-file.sh grant`'
  for lang in en ru; do
    has "$(key "$lang" answer_wait_intro)" '{stage}' '{waits}'
    has "$(key "$lang" answer_wait_unknown)" '{stage}' '{lines}'
    has "$(key "$lang" answer_wait_needs_decision)" '{phase}'
  done
  d="$(awk '/^### \[QUESTIONS_DIALOG\]/{f=1;next} f&&/^### /{exit} f' "$ROOT/docs/configuration.md")"
  has "$d" 'open questions after Plan' 'before a code stage' 'At `lite`'
}

# One item of that paragraph, by its bold name.
before_code() { para '**Before a code stage: the answers it waits for.**' | grep -F -- "- **$1"; }

@test "before a code stage: the order of the states, and what each one leads to" {
  has "$(before_code '`unknown`, and no `replan`.')" 'nothing is dispatched' 'Beside a `replan`'
  has "$(before_code '`open` and `deferred`')" '**Same question.**' 'each question once' '`item: null`' '`**Rejected:**`'
  has "$(before_code 'How they are asked.')" 'no `stage_done_dialog_hidden_hint`' '`answer_wait_discuss_hint`' 'ask the same question again'
  has "$(before_code 'When everything is answered.')" '**The repeat.**' '`info_plan_again`' 'with no window' '`start_phase`'
  has "$(before_code 'Cancel.')" 'neither the code stage nor Plan' 'stay recorded'
  for lang in en ru; do has "$(key "$lang" answer_wait_discuss_hint)" '{cancel_word}'; done
  # The two places a dispatch is read from send to the check.
  has "$(para '**An owner gate before a dispatch.**')" '**Before a code stage: the answers it waits for.**'
  has "$(para '**Method A — manual mode.**')" '**Before a code stage: the answers it waits for.**'
}

@test "before a code stage: an answer to a question the plan does not hold leaves a mark waits reads" {
  has "$(before_code 'Recording.')" '`**Plan again:** <id>: <decision>`' 'under the first `**Waits for answer:**` line'
  f="$BATS_TEST_TMPDIR/Plan.md"; q="$BATS_TEST_TMPDIR/Questions.md"
  printf '%s\n' '## Phase 1' '' '**Waits for answer:** Q3' '' '**Plan again:** Q3: keep both' '' '- [ ] Do it' >"$f"
  printf '%s\n' '## Open Questions Log' '' '- [Plan] Q3 — **Question:** Which one?' '  **Decision:** keep both' >"$q"
  run "$ROOT/scripts/open-questions.sh" waits "$f" --log "$q"
  [ "$(python3 -c 'import json,sys; print([(r["state"], r["line"]) for r in json.loads(sys.argv[1])])' "$output")" = "[('replan', 5)]" ] \
    || { echo "$output"; return 1; }
}

@test "before a code stage: the first dispatch of a run reaches the check, before Base.md is recorded" {
  r="$(awk '/^## Resolution Algorithm$/{f=1;next} f&&/^## /{exit} f' "$S")"
  step="$(awk '/^6\.5\. /{f=1} f&&/^```$/{exit} f' <<<"$r")"
  has "$step" 'if (action is not fix-review and not catch-up) and (start_stage is Execute' \
    'first one of a pending step):' '`waiting_questions`'
  if grep -qE 'mode == manual|in manual mode' <<<"$step"; then echo "step 6.5 is still for manual alone"; return 1; fi
  has "$step" 'at every dispatch' 'Execute / Fix / Refactor / Write' 'first one of a pending step' \
    '**Before a code stage: the answers it waits for.**' 'Only when it lets the dispatch go: Base.md'
  has "$(awk '/^5\.6\. /{f=1} /^5\.7\. /{exit} f' <<<"$r")" 'records only once 6.5 lets it go'
  has "$(para '**Before a code stage: the answers it waits for.**')" 'before step 5.6 records `Base.md`' \
    'Under Method B a `manual` run is one `Skill` call' 'though no new call is made'
}

@test "before a code stage: what is still open is asked, and what cannot be asked stops with a reason" {
  has "$(before_code 'When everything is answered.')" 'An `open` or `deferred` record it still prints' 'asked by the items above' 'With none left, any `replan`'
  u="$(before_code '`unknown`, and no `replan`.')"
  has "$u" '`status: error` with the reason `answer_wait_unknown`' 'counts as `unknown` too when its question has no text' \
    'neither stop the run nor are asked'
}

@test "before a code stage: the check runs in auto too, the inspection after Plan does not" {
  p="$(para '**Before a code stage: the answers it waits for.**')"
  has "$p" 'in `manual` and in `auto`' 'fresh `waits` call' '`waiting_questions`'
  if grep -qF 'in `auto` it does not run' <<<"$p"; then echo "the check still skips auto"; return 1; fi
  has "$(para '**After Plan: its open questions.**')" 'In `auto` it does not run.'
  has "$(para '**Scope:**')" 'in both modes' '`waiting_questions`'
  has "$(para '**Auto**')" '`waiting_questions`' '**Before a code stage: the answers it waits for.**'
  has "$(before_code '`unknown`, and no `replan`.')" 'In `manual` this item is read first' 'in `auto` it is read last'
}

@test "before a code stage in auto: what is asked, then one dispatch from Plan" {
  a="$(before_code 'In `auto`.')"
  has "$a" '`open` record whose `item.recommended` is `null`' 'every `deferred`' '`info_auto_plan_first`' '`start_stage=Plan`' \
    "the run's end stage" 'anything was asked' 'a `replan`' '`answer_wait_unknown`' '`[]`'
  # The order it is read in.
  rest="$a"
  for t in 'item.recommended` is `null`' 'anything was asked' '`answer_wait_unknown`' '`[]`'; do
    [[ "$rest" == *"$t"* ]] || { echo "missing or out of order: $t"; return 1; }
    rest="${rest#*"$t"}"
  done
  has "$(before_code 'How they are asked.')" 'no `stage_done_dialog_defer` and no `stage_done_dialog_skip`'
  has "$(before_code 'Cancel.')" '`status_cancelled_user_no`' 'stay recorded' '`**Plan again:**` lines too'
  for lang in en ru; do has "$(key "$lang" info_auto_plan_first)" '{stage}' '{ids}'; done
}

@test "a run in auto that comes back with waiting questions neither loops nor asks twice" {
  r="$(before_code 'A return with `waiting_questions`.')"
  has "$r" 'not from the field' 'one the owner has already answered is not asked again' '**Same question.**' \
    'whatever its `recommended`'
  has "$(before_code 'In `auto`.')" 'has not been reset' '`end_stage=Plan`' 'references/restart.md'
  has "$(egate | grep -F 'With no `pending_user` row left')" '`waiting_questions`' 'one dispatch from Plan carries both'
  has "$(egate | grep -F -- '- After each answer:')" 'in `auto` when the return carries `waiting_questions`'
  has "$(awk '/^- \*\*Deleted\*\*/{f=1;print;next} f&&/^- /{exit} f' "$S" | tr -s '\n ' ' ')" 'in `auto` when the return carries `waiting_questions`'
  has "$(tr -s '\n ' ' ' <"$ROOT/skills/orchestrator/references/restart.md")" '1. In `manual` and in `auto`, before Execute, Fix, Refactor or Write'
}

@test "after Plan: a question an agent decided is marked as assumed and is not asked" {
  has "$(after_plan 'Same question.')" '`logged.decided_by`' '`[ASSUMED]`' 'even when the decision is not the `recommended`' 'no `**Plan again:**` line'
}

@test "the owner changes an agent's decision, or confirms it" {
  p="$(para "**An agent's decision changed.**")"
  [ -n "$p" ] || { echo "no paragraph"; return 1; }
  has "$p" '`[ASSUMED]`' 'in their own words' 'at any stop' 'a new run' 'open-questions.sh assumed' '`**Decided by:** owner, <ISO date>`' \
    '`[RESOLVED]`' '`**Plan again:** <decision>`' 'whatever stage would have come next' 'code already written included' \
    'the entry and the mark only' 'no Plan'
  has "$(para '- **Text in "Other".**')" "**An agent's decision changed.**"
}

@test "a decision changed outside the plan's items leaves a mark waits reads" {
  has "$(para "**An agent's decision changed.**")" '`**Plan again:** <id>: <decision>`' "before the plan's first \`##\` heading"
  f="$BATS_TEST_TMPDIR/Plan.md"
  printf '%s\n' '# Plan' '' '**Plan again:** Q3: keep both' '' '## Open Questions' '' '- [ASSUMED] Q1. Which size?' >"$f"
  run "$ROOT/scripts/open-questions.sh" waits "$f"
  [ "$(python3 -c 'import json,sys; print([(r["id"], r["state"], r["line"]) for r in json.loads(sys.argv[1])])' "$output")" = "[(None, 'replan', 3)]" ] \
    || { echo "$output"; return 1; }
}

@test "an epic in auto: the check stands between its two calls, and a held step keeps its note" {
  E="$(tr -s '\n ' ' ' <"$ROOT/skills/orchestrator/references/epic.md")"
  has "$E" 'step 6.5' 'between the two calls' 'stays in `failed_steps` with its note' 'asked when the step is continued'
  grep -F "an EPIC's push dispatch" "$ROOT/runtimes/codex-cli.md" | grep -qF 'in both modes'
}

@test "in auto Plan never repeats on its own: an answer it has already met stops the run" {
  r="$(before_code 'Plan never repeats on its own.')"
  has "$r" 'In `auto`' 'already recorded' 'not sent to it again' '**Same question.**' '`answer_wait_plan_kept`' '`status: error`' 'nothing is dispatched' \
    'has completed' 'a new `continue` sends it once more'
  for lang in en ru; do has "$(key "$lang" answer_wait_plan_kept)" '{stage}' '{lines}'; done
}

@test "a replan holds every stage after Plan, in both modes, and an open question a code stage only" {
  r="$(before_code 'A `replan` holds every later stage.')"
  has "$r" 'in both modes' 'whose `start_stage` comes after Plan' '`fix-review` and a `catch-up`' 'only a `replan` counts' \
    'an ordinary `continue`' 'no fix-round fields' '`DONE/`' 'mid-run ones included' 'references/restart.md, **A paused round before a new Review.**' \
    'marks them as left' 'judges the code anew' 'which needs neither, or does them itself' 'as the `fix-review` paragraph' '`archive_paths`' '`info_replan_dropped`'
  if grep -qF 'nothing is archived' <<<"$r"; then echo "the range still overwrites its documents with no copy"; return 1; fi
  for lang in en ru; do has "$(key "$lang" info_replan_dropped)" '{action}' '{task_id}' '`continue`'; done
  step="$(awk '/^6\.5\. /{f=1} f&&/^```$/{exit} f' "$S" | tr -s '\n ' ' ')"
  # It stands before a restart archives anything.
  rest="$step"
  for t in '**A `replan` holds every later stage.**' '**The Plan of a restart.**'; do
    [[ "$rest" == *"$t"* ]] || { echo "missing or out of order: $t"; return 1; }
    rest="${rest#*"$t"}"
  done
  ten="$(grep '^10\. \*\*' "$S")"
  has "$ten" 'checked before every other item' 'item 1' '`replan`' 'code stage' 'step 6.5' '`continue`' 'With no `Plan.md` this item does not fire and the script is not run.'
}

@test "a changed decision goes on as an ordinary continue, and never into Run.json" {
  d="$(para "**An agent's decision changed.**")"
  has "$d" 'as an ordinary `continue`' '**A `replan` holds every later stage.**' 'waits for its reset'
  has "$(awk '/^Typed text at a stop that opens no round/{f=1} f&&/^$/{exit} f' "$S" | tr -s '\n ' ' ')" "**An agent's decision changed.**" 'to neither'
}

@test "the dispatch from Plan in auto: its scope, its end, and where Plan goes alone" {
  a="$(before_code 'In `auto`.')"
  has "$a" '`stage_scope=forward`' "\`end_stage\` the run's end stage" 'the `start_stage` of a `single` run' 'held at a code stage'
  has "$(egate | grep -F 'With no `pending_user` row left')" 'or Plan alone in the two cases'
}

@test "a gate allowed in a window stays allowed for the stages of that window alone" {
  r="$(before_code 'A return with `waiting_questions`.')"
  has "$r" '**Plan never repeats on its own.**' 'the stages that window covered' 'a gate refused' 'asked about as usual' 'keeps' '`grant` of the held dispatch' 'a new session asks again'
}

@test "the owner sees the decisions taken without them: one source, two keys" {
  p="$(para '**The decisions taken without the owner.**')"
  [ -n "$p" ] || { echo "no paragraph"; return 1; }
  has "$p" 'FEATURE, BUG, REFACTOR, TEST and EPIC' 'open-questions.sh assumed <task dir>' 'the only source' '`<name>.step`' "the step's id" \
    '`<id> <question> → <decision>`' '`Questions.md`' '`<id> <question>`' 'An empty list prints nothing' \
    'at every `progress` value, `quiet` included' 'stopped midway' 'before the first question' '`assumed_decisions` alone' \
    'leaves out the questions the stop is about to ask' 'with none remaining it is not shown' 'the ones put off included' 'a closing mark'
  for lang in en ru; do
    for k in assumed_decisions questions_left_open; do has "$(key "$lang" "$k")" '{lines}'; done
    has "$(key "$lang" assumed_decisions)" '`Questions.md`'
  done
  has "$(key en assumed_decisions)" 'Decided without you, by the recommendation or with a reason in `Questions.md`. To change one, say so in your own words.'
  has "$(key ru questions_left_open)" "$(unescape '\u041e\u0441\u0442\u0430\u043b\u0438\u0441\u044c \u0431\u0435\u0437 \u043e\u0442\u0432\u0435\u0442\u0430:')"
}

@test "a manual stop and an auto stop print the decisions before their question" {
  has "$(para '- **The question comes last.**' | head -n 1)" '`assumed_decisions`' '**The decisions taken without the owner.**'
  has "$(para '**Auto** — no pauses')" '**The decisions taken without the owner.**'
}

@test "the configuration page says what auto does with a question" {
  C="$ROOT/docs/configuration.md"
  field() { awk -v h="### [$1]" '$0==h{f=1;next} f&&/^##+ /{exit} f' "$C" | tr -s '\n ' ' '; }
  has "$(field WORKFLOW_MODE)" '`(recommended)`' '`[ASSUMED]`' '`Questions.md`' 'before any code is written' '`Done.md`' 'in your own words' \
    'An agent, usually the one that writes the plan, takes that option' 'No agent decides it' 'takes another option, the reason stands beside it'
  for t in 'code stage' 'phase'; do if grep -qF "$t" <<<"$(field WORKFLOW_MODE | grep -oE 'Open questions in .auto.*')"; then echo "unexplained: $t"; return 1; fi; done
  q="$(field QUESTIONS_DIALOG)"
  has "$q" 'open questions after Plan, in `manual`' 'the questions a phase waits for, before a code stage;'
  if grep -qF 'before a code stage, in `manual`' <<<"$q"; then echo "still manual only"; return 1; fi
}

@test "a finished task sent back to Plan is marked as reopened, so a continue finds the new phase" {
  r="$(before_code 'A `replan` holds every later stage.')"
  has "$r" 'It copies `Review.md`, `Validation.md` and `Done.md`, those that exist' 'restart-task.sh" reopen <task dir>' \
    '`Done.md` stays in the folder' 'after the window of **An owner gate before a dispatch.**' 'exit 2' 'lies in `ACTIVE/`' \
    'restart-task.sh" close <task dir>' 'a Done after a fix round of that range included'
  has "$(grep '^1\. Task folder is in' "$S")" 'restart-task.sh" reopened <task dir>' '`true`'
  has "$(awk '/^\*\*The task.s documents\.\*\*/{f=1} f&&/^$/{exit} f' "$S" | tr -s '\n ' ' ')" 'restart-task.sh" close <task dir>'
  has "$(grep -F '7. **A stop after a round with no code.**' "$S")" 'holds no other phase than a `✅` or `⏭️` one'
  # The round of item 8 is settled by the dispatch, or its old failure would hide the new phase.
  has "$r" 'as State Detection item 8 reads it, goes to `✅`'
  has "$(awk '/^\*\*The task.s documents\.\*\*/{f=1} f&&/^$/{exit} f' "$S" | tr -s '\n ' ' ')" '`info_reopened_phases_left`' 'stays in `ACTIVE/`'
  for lang in en ru; do has "$(key "$lang" info_reopened_phases_left)" '{task_id}' '{phases}'; done
  has "$(cat "$ROOT/skills/task-status/SKILL.md")" 'restart-task.sh" reopened <task dir>' 'the folder lies in `<tasks_root>/DONE/` or'
  has "$(cat "$ROOT/skills/task-documents/SKILL.md")" 'A `[REOPENED]` line is the orchestrator'
  has "$(cat "$ROOT/conventions/task-ranges.md")" '`[REOPENED]`'
}

@test "a step inside a finished epic is judged by its own Done.md, and its folder never leaves the epic" {
  i="$(grep '^1\. Task folder is in' "$S")"
  has "$i" "**An epic's step** is judged by its own \`Done.md\`" 'does not count as `DONE/`' 'an interrupted restart' 'A REVIEW step'
  has "$(grep -F 'every repository at 0 commits → finished' "$S")" "an epic's step stays in the epic" 'restart-task.sh" reopen <task dir>'
  has "$(before_code 'A `replan` holds every later stage.')" "An epic's step does not move"
  has "$(grep '^A `fix-review` carries' "$S")" "An epic's step does not move"
  has "$(awk '/^\*\*The task.s documents\.\*\*/{f=1} f&&/^$/{exit} f' "$S" | tr -s '\n ' ' ')" "an epic's step stays in the epic's folder"
  c="$(grep '^\*\*Catch-up from `DONE/`\.\*\*' "$ROOT/skills/orchestrator/references/restart.md")"
  has "$c" 'whose own folder lies in `<tasks_root>/DONE/`' "An epic's step does not move"
  has "$(cat "$ROOT/skills/task-status/SKILL.md")" "An epic's step is judged by its own"
}

@test "an answer is compared with the option the plan is written for, not always with the recommended one" {
  m="$(after_plan 'Matching answer.')"
  has "$m" '`logged.decision`' 'not a deferral' 'whoever took it' 'With no such entry it is the `recommended`' \
    'stood in the item when it was opened again' 'no answer matches' 'In doubt the answer does not match' \
    'When that last entry is a deferral, the entry before it that holds a decision counts'
  has "$(after_plan 'Any other answer.')" 'does not match by **Matching answer.**'
  e="$(after_plan 'Edited by hand.')"
  has "$e" 'does not match by **Matching answer.**' 'the entry that stood in the log before this one' '`[ASSUMED]` turned into `[RESOLVED]`'
  if grep -qF 'when it is not the `recommended`' <<<"$e"; then echo "a hand mark is still compared with recommended"; return 1; fi
}

@test "one reply that picks findings and changes a decision marks no round that never runs" {
  l="$(para '**One reply with findings and a decision.**')"
  [ -n "$l" ] || { echo "no paragraph"; return 1; }
  has "$l" 'in `manual` and in `auto`' 'recorded first' 'open-questions.sh waits' '`replan`' 'no line `→ R<n+1>`' \
    'nothing about the findings goes to `Run.json`' 'the row `R<n>` stays at `⏸️`, where a round was paused' '**A paused round before a new Review.**' '`info_replan_dropped`' \
    '`info_replan_findings_dropped`'
  for lang in en ru; do has "$(key "$lang" info_replan_findings_dropped)" '{ids}'; done
  has "$(para "**An agent's decision changed.**" | grep -F -- '- **Disputed.**')" '**One reply with findings and a decision.**'
}
