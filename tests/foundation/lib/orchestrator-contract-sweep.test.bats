#!/usr/bin/env bats
# changed: sweep skills conventions templates workflows commands
# Split from orchestrator-contract.test.bats: the tests that walk the source trees.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  SKILL="$ROOT/skills/orchestrator/SKILL.md"
}

# A section's body, heading excluded, up to the next H2. $2 carries its own "## ".
section() {
  awk -v h="$2" '$0==h{f=1;next} f&&/^## /{exit} f' "$1"
}

@test "scale reaches the two profiles that have no implementing stage" {
  # Stated rather than omitted: a field that is "sometimes there" is a field
  # every consumer has to test for before reading.
  for p in review research; do
    grep -q 'scale' "$ROOT/skills/workflow-$p/SKILL.md" \
      || { echo "workflow-$p says nothing about scale"; return 1; }
  done
}

@test "the artifact language is measured after each stage and each file goes back once" {
  # An epic's step folders are named in the epic's reference file, in a paragraph of their own.
  para="$(awk '/^\*\*Artifact language\.\*\*/{f=1} f&&/^\*\*Per-phase commits/{exit} f' "$SKILL"
          awk '/^\*\*Artifact language: /{f=1} f&&/^$/{exit} f' "$ROOT/skills/orchestrator/references/epic.md")"
  [ -n "$para" ] || { echo "no Artifact language paragraph in the orchestrator"; return 1; }
  for token in 'lint-artifact-lang.sh`, at the task folder'"'"'s path' 'conventions/artifact-language.md' 'stage_done_prompt' \
               '`auto` Method A range' '`lang_mismatch`' '`lang_mismatch_persists`' '**once**' \
               '`research_agent`' 'names the' 'language goes first' 'before sending either rewrite' \
               '`<task_dir>/<step_id>`' '`completed_steps`' '`failed_steps`' \
               '`[TASK_TYPE]` names' 'is not sent again' '`lang_mismatch_unowned`' '`lang_readers_disagree`' \
               'for `Done.md`, `mechanical` for what REVIEW'"'"'s `auto-move` writes' 'quoted logs and messages' "case title" \
               'Exit 0 reports only what the script printed on'; do
    grep -qF -- "$token" <<<"$para" || { echo "the Artifact language paragraph does not name $token"; return 1; }
  done
  for artifact in Research Reproduce Plan Validation ManualChecks Review ChangesRequested Walkthrough Done Docs; do
    grep -qF "\`$artifact.md\`" <<<"$para" || { echo "no owner for $artifact.md"; return 1; }
  done
}

@test "no progress template key comes back" {
  for k in progress_open_header progress_open_live_hint progress_open_live_ticker_note progress_open_method_b_live \
           progress_open_settings progress_open_settings_rest progress_dispatch progress_stage_report \
           progress_stage_artifact progress_stage_verdict progress_run_elapsed dispatch_method_a dispatch_method_b \
           info_run_setting info_run_directive; do
    hits="$(grep -rlw "$k" "$ROOT/skills" "$ROOT/workflows" "$ROOT/docs" "$ROOT/conventions" \
      "$ROOT/commands" "$ROOT/templates" "$ROOT/README.md" || true)"
    [ -z "$hits" ] || { echo "$k is back in: $hits"; return 1; }
  done
}

@test "the open-questions gate collects through its script and offers a marked recommendation" {
  para="$(awk '/^\*\*Open-questions inline/{f=1} f&&/^\*\*Scope:\*\*/{exit} f' "$SKILL")"
  [ -n "$para" ] || { echo "no Open-questions inline paragraph in the orchestrator"; return 1; }
  for token in '<core root>/scripts/open-questions.sh` on those of them that exist' '`{artifact, section, id, text, recommended, options}`' \
               '`stage_done_dialog_accept`, only when `recommended` is not `null`' 'free-text option' \
               stderr '`stage_done_prompt_unparsed_questions`' '`stage_done_unparsed_note`' '{warnings}' \
               're-run open-questions inspection from scratch' '`<artifact>:<line>: <message>` of each such line' \
               'render the row of the table above for the new result'; do
    grep -qF -- "$token" <<<"$para" || { echo "the gate paragraph does not name $token"; return 1; }
  done
  ! grep -qF 'first 80 chars' <<<"$para" || { echo "the gate still cuts an item to 80 characters"; return 1; }
  ! grep -qF 'until either zero open items remain' <<<"$para" || { echo "the dialog loop still stops on zero open items"; return 1; }
  for f in "$SKILL" "$ROOT"/skills/orchestrator/locales/*.md; do
    ! grep -qF stage_done_dialog_answer "$f" || { echo "$f still names stage_done_dialog_answer"; return 1; }
  done
  for l in en ru; do
    grep -qx '## stage_done_dialog_accept' "$ROOT/skills/orchestrator/locales/$l.md" || { echo "$l.md has no stage_done_dialog_accept"; return 1; }
    for k in stage_done_prompt_unparsed_questions stage_done_unparsed_note; do
      body="$(awk -v k="## $k" '$0==k{f=1;next} f&&/^## /{exit} f' "$ROOT/skills/orchestrator/locales/$l.md")"
      grep -qF '{warnings}' <<<"$body" || { echo "$l.md: $k does not carry {warnings}"; return 1; }
    done
    awk '$0=="## stage_done_prompt_unparsed_questions"{f=1;next} f&&/^## /{exit} f' "$ROOT/skills/orchestrator/locales/$l.md" \
      | grep -qF '{stage}' || { echo "$l.md: stage_done_prompt_unparsed_questions does not carry {stage}"; return 1; }
  done
}

@test "the dialog turns one to three options into buttons, and option warnings get their own note" {
  para="$(awk '/^\*\*Q-by-Q resolution dialog\.\*\*/{f=1} f&&/^After the dialog finishes/{exit} f' "$SKILL")"
  [ -n "$para" ] || { echo "no Q-by-Q resolution dialog paragraph"; return 1; }
  for token in '`k` here is the number of the item'\''s `options`' '1 ≤ k ≤ 3' 'k ≥ 4' 'answers 1–3 above' '`stage_done_dialog_option`' '`auq_stage_recovery_recommended_suffix`' \
               '`stage_done_dialog_skip_word`' '`stage_done_dialog_cancel_word`' '`stage_done_dialog_hidden_hint`' \
               'joined with `; `' '`none offered`' 'dismissed'; do
    grep -qF -- "$token" <<<"$para" || { echo "the dialog does not name $token"; return 1; }
  done
  ! grep -qE '(^|[^{])\bn\b ?[≤≥=]|≤ n\b|`n` here' <<<"$para" || { echo "the dialog still counts options with n, the letter of the question's position"; return 1; }
  gate="$(awk '/^\*\*Open-questions inline/{f=1} f&&/^\*\*Scope:\*\*/{exit} f' "$SKILL")"
  grep -qF '`stage_done_options_note`' <<<"$gate" || { echo "the gate does not name stage_done_options_note"; return 1; }
  for l in en ru; do
    loc="$ROOT/skills/orchestrator/locales/$l.md"
    for k in stage_done_dialog_option stage_done_dialog_skip_word stage_done_dialog_cancel_word stage_done_dialog_hidden_hint stage_done_options_note; do
      grep -qx "## $k" "$loc" || { echo "$l.md has no $k"; return 1; }
    done
    body() { awk -v k="## $1" '$0==k{f=1;next} f&&/^## /{exit} f' "$loc"; }
    grep -qF '{n}' <<<"$(body stage_done_dialog_option)" || { echo "$l.md: stage_done_dialog_option has no {n}"; return 1; }
    for ph in '{skip_word}' '{cancel_word}'; do
      grep -qF "$ph" <<<"$(body stage_done_dialog_hidden_hint)" || { echo "$l.md: stage_done_dialog_hidden_hint has no $ph"; return 1; }
    done
    grep -qF '{option_warnings}' <<<"$(body stage_done_options_note)" || { echo "$l.md: stage_done_options_note has no {option_warnings}"; return 1; }
  done
}

@test "a window without option buttons ends with a hint to answer in words, and options absent is an option warning" {
  para="$(awk '/^\*\*Q-by-Q resolution dialog\.\*\*/{f=1} f&&/^After the dialog finishes/{exit} f' "$SKILL")"
  [ -n "$para" ] || { echo "no Q-by-Q resolution dialog paragraph"; return 1; }
  for token in '`stage_done_dialog_free_text_hint`' '`stage_done_dialog_many_options_hint`'; do
    grep -qF -- "$token" <<<"$para" || { echo "the dialog does not name $token"; return 1; }
  done
  gate="$(awk '/^\*\*Open-questions inline/{f=1} f&&/^\*\*Scope:\*\*/{exit} f' "$SKILL")"
  grep -qF 'options absent' <<<"$gate" || { echo "the gate does not name options absent"; return 1; }
  grep -qF 'options in the question line' <<<"$gate" || { echo "the gate does not name options in the question line"; return 1; }
  for l in en ru; do
    loc="$ROOT/skills/orchestrator/locales/$l.md"
    body() { awk -v k="## $1" '$0==k{f=1;next} f&&/^## /{exit} f' "$loc"; }
    for k in stage_done_dialog_free_text_hint stage_done_dialog_many_options_hint; do
      grep -qx "## $k" "$loc" || { echo "$l.md has no $k"; return 1; }
      ! grep -qF '{' <<<"$(body $k)" || { echo "$l.md: $k carries a placeholder"; return 1; }
      if [ "$k" = stage_done_dialog_free_text_hint ]; then
        # the hint stands beside a question that may carry a proposal in its text: it never says there are no options
        ! grep -qiF 'no options' <<<"$(body $k)" || { echo "$l.md: $k says there are no options"; return 1; }
        ! grep -qF $'\xd0\x92\xd0\xb0\xd1\x80\xd0\xb8\xd0\xb0\xd0\xbd\xd1\x82\xd0\xbe\xd0\xb2 \xd0\xbd\xd0\xb5\xd1\x82' <<<"$(body $k)" || { echo "$l.md: $k says there are no options"; return 1; }
      fi
      if [ "$l" = en ]; then
        grep -qF 'Other' <<<"$(body $k)" || { echo "en.md: $k does not name Other"; return 1; }
      else
        # the ru name of the Other field, in bytes: the i18n lint keeps Cyrillic out of test files
        grep -qF $'\xc2\xab\xd0\x94\xd1\x80\xd1\x83\xd0\xb3\xd0\xbe\xd0\xb5\xc2\xbb' <<<"$(body $k)" || { echo "ru.md: $k does not name the Other field"; return 1; }
      fi
    done
  done
}
