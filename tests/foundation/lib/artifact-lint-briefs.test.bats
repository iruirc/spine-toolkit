#!/usr/bin/env bats
# changed: sweep skills workflows
# A writer of Done, Plan, Review or Research is told twice what the reader needs: to write it by the
# task-documents skill and the style of artifact-reader, and to run the readability lint once on the
# file and name what is left. Each brief says it in two sentences, with its own file and section.

load "$(dirname "$BATS_TEST_FILENAME")/../helpers/run-profile-read"

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  LINT_CMD="Run \"\${core('scripts/lint-artifact-readability.sh')}\" --words-per-sentence \${WPS} \${DIR}/"
  LINT_TAIL=' once. Fix each finding once; do not run it again; name what is left in your summary.'
  STYLE_TAIL="; its Style and spine-toolkit:artifact-reader's override any brevity instruction in your agent body."
  WRITE_HEAD='Write it by applying the spine-toolkit:task-documents skill, its '
}

# A stage's briefs in a profile script, from its banner to the next banner.
stage_brief() { # $1 = profile, $2 = stage
  awk -v s="// ── $2 " 'index($0,s)==1{p=1;next} p&&/^\/\/ ── /{exit} p' "$ROOT/workflows/profile-$1.js"
}
# doneBrief, as the shared prelude defines it.
done_brief() { # $1 = profile
  awk '/^const doneBrief = /{p=1} p{print} p&&/^\)$/{exit}' "$ROOT/workflows/profile-$1.js"
}
count() { grep -oF -- "$1" | wc -l | tr -d ' '; }

# script:stage:file:section sentence. The file's section opens the sentence; Research in a RESEARCH
# task is the deliverable, so it takes the short answer and the rules every document follows.
RESEARCH_BRIEFS='feature:Research bug:Diagnose refactor:Analyze test:Analyze epic:Research'
PLAN_BRIEFS='feature:Plan bug:Plan refactor:Plan test:Plan epic:Plan'
REVIEW_BRIEFS='feature:Review bug:Review refactor:Review test:Review quick:Review research:Review review:Review'
DONE_PROFILES='feature bug refactor test quick epic research review'

sentence_1() { # $1 = Research | Plan | Review | Done
  case "$1" in
    Review) printf '%s%s' "${WRITE_HEAD}Review.md section, whose Impact rule gives every finding an **Impact:** line" "$STYLE_TAIL" ;;
    Plan) printf '%s%s' "${WRITE_HEAD}Plan.md section, which puts the progress table under ## For the owner and the details behind it under ## For the implementer" "$STYLE_TAIL" ;;
    *) printf '%s%s' "${WRITE_HEAD}$1.md section" "$STYLE_TAIL" ;;
  esac
}
sentence_2() { printf '%s%s%s' "$LINT_CMD" "$1.md" "$LINT_TAIL"; }

@test "every Research brief carries both sentences with Research.md, once" {
  n=0
  for t in $RESEARCH_BRIEFS; do
    b="$(stage_brief "${t%%:*}" "${t##*:}")"
    [ "$(count "$(sentence_1 Research)" <<<"$b")" -eq 1 ] || { echo "profile-${t%%:*}.js ${t##*:}: the Research.md writing sentence is not there exactly once"; return 1; }
    [ "$(count "$(sentence_2 Research)" <<<"$b")" -eq 1 ] || { echo "profile-${t%%:*}.js ${t##*:}: the Research.md lint sentence is not there exactly once"; return 1; }
    [ "$(count 'lint-artifact-readability.sh' <<<"$b")" -eq 1 ] || { echo "profile-${t%%:*}.js ${t##*:}: the lint is named more than once"; return 1; }
    n=$((n + 1))
  done
  [ "$n" -eq 5 ] || { echo "checked $n brief(s), expected 5"; return 1; }
}

@test "RESEARCH's Research brief takes the short answer and the rules every document follows, then lints once" {
  b="$(stage_brief research Research)"
  grep -qF "${WRITE_HEAD}Research.md section for the short answer and its rules for every document (the document is the deliverable, so the skill's layers and its other per-document sections do not apply)${STYLE_TAIL}" <<<"$b" \
    || { echo "profile-research.js Research: the writing sentence is not the one for a deliverable"; return 1; }
  [ "$(count "$(sentence_2 Research)" <<<"$b")" -eq 1 ] || { echo "profile-research.js Research: no lint sentence, or more than one"; return 1; }
  [ "$(count 'lint-artifact-readability.sh' <<<"$b")" -eq 1 ] || { echo "profile-research.js Research: the lint is named more than once"; return 1; }
}

@test "every Plan brief carries both sentences with Plan.md, once (the epic's twice, one per branch)" {
  n=0
  for t in $PLAN_BRIEFS; do
    b="$(stage_brief "${t%%:*}" "${t##*:}")"
    want=1
    [ "${t%%:*}" = epic ] && want=2
    [ "$(count "$(sentence_1 Plan)" <<<"$b")" -eq 1 ] || { echo "profile-${t%%:*}.js ${t##*:}: the Plan.md writing sentence is not there exactly once"; return 1; }
    [ "$(count "$(sentence_2 Plan)" <<<"$b")" -eq "$want" ] || { echo "profile-${t%%:*}.js ${t##*:}: the Plan.md lint sentence is not there $want time(s)"; return 1; }
    [ "$(count 'lint-artifact-readability.sh' <<<"$b")" -eq "$want" ] || { echo "profile-${t%%:*}.js ${t##*:}: the lint is named other than $want time(s)"; return 1; }
    n=$((n + 1))
  done
  [ "$n" -eq 5 ] || { echo "checked $n brief(s), expected 5"; return 1; }
}

@test "every Plan brief carries the question format and the plan's question rules once" {
  for t in $PLAN_BRIEFS; do
    b="$(stage_brief "${t%%:*}" "${t##*:}")"
    for v in '${QUESTION_FORMAT}' '${PLAN_QUESTIONS}${AUTO_QUESTIONS}' '${PLAN_EXISTING}'; do
      [ "$(count "$v" <<<"$b")" -eq 1 ] || { echo "profile-${t%%:*}.js Plan: $v is not there exactly once"; return 1; }
    done
  done
}

@test "the plan's question rules are in the prelude, in task-documents and named by every workflow skill" {
  f="$(grep -F 'const PLAN_QUESTIONS = ' "$ROOT/workflow-src/prelude.js")"
  s="$(awk '/^## Plan\.md/{p=1;next} p&&/^## /{exit} p' "$ROOT/skills/task-documents/SKILL.md")"
  for t in '**Waits for answer:**' '**Plan again:**' 'the next free number' 'the recommended option' \
           'newly raised question' 'only one that waits for an answer' 'before the number and without bold' '- [RESOLVED] Q1. …' \
           'a line left with no number is removed' 'under the estimation conditions table' 'the last one counts' 'deferral is no answer'; do
    grep -qF -- "$t" <<<"$f" || { echo "PLAN_QUESTIONS does not carry: $t"; return 1; }
    grep -qF -- "$t" <<<"$s" || { echo "task-documents Plan.md does not carry: $t"; return 1; }
  done
  for p in feature bug refactor test epic; do
    plan="$(grep -F -A14 -e '- **Plan** —' "$ROOT/skills/workflow-$p/SKILL.md")"
    grep -qF '`**Waits for answer:**`' <<<"$plan" || { echo "workflow-$p"; return 1; }
    grep -qF 'a newly raised question under `Open Questions` is only one that waits' <<<"$plan" || { echo "workflow-$p: newly raised"; return 1; }
    # Method B has no brief of the script's: the skill says that the file decides, not the action.
    for t in 'revised in place' 'no `Plan.md`' 'written new'; do
      grep -qF -- "$t" <<<"$plan" || { echo "workflow-$p does not carry: $t"; return 1; }
    done
  done
  for t in 'revise it in place' 'keeps its row, id, mark and ticked items' 'becomes a new phase' \
           'no `Plan.md`' 'written new, every phase ⚪' 'whatever the action' '_archive/'; do
    grep -qF -- "$t" <<<"$s" || { echo "task-documents Plan.md does not carry: $t"; return 1; }
  done
}

# auto_contract <mode member, trailing comma, or nothing> <start stage>: a run of one stage.
auto_contract() {
  printf '{"task_id": "001", "task_dir": "/p/Tasks/ACTIVE/001-x", "tasks_root": "/p/Tasks", "plugin_root": "/core", "lang": "en", %s "agents": {"architect":"a","developer":"d","tester":"t","reviewer":"r","refactorer":"f","validator":"v","security":"s","diagnostics":"g","init":"—"}, "security": "on", "scale": "full", "stage_scope": "single", "start_stage": "%s"}' "$1" "$2"
}

@test "in auto the Plan brief has the stage decide the open questions and record them, and in no other mode" {
  for p in feature bug refactor test epic; do
    rp "$p" "$(auto_contract '"mode": "auto",' Plan)" '{}' "o.calls.find((c) => c.label === 'plan').prompt"
    for t in '"/core/scripts/open-questions.sh" assume --log /p/Tasks/ACTIVE/001-x/Questions.md --stage Plan' '--pick <id>:<n>' \
             '"/core/scripts/open-questions.sh" waits /p/Tasks/ACTIVE/001-x/Plan.md --log /p/Tasks/ACTIVE/001-x/Questions.md' \
             'waiting_questions' 'replan' 'exactly one option marked (recommended)' 'is never decided, not with --pick either' 'Never add "(recommended)" to a question in order to decide it' 'owner <id>' 'conflict <id>' 'deferred <id>' 'left <id>' 'never guess' 'exception to rule 6' \
             "whoever the question's line names" 'never write the [ASSUMED] mark or the log entry by hand' \
             'the logged decision stands' 'the script cannot read' 'different options' 'never gets a new number' \
             'Settle every conflict it prints before step 2' 'repeat the command that printed it' 'read <id> and <n> again from the item as it now stands' 'the option the plan is written for' \
             'Only --pick with a reason changes an earlier decision of an agent' \
             'with anything else there the question stays open' 'mark the question [RESOLVED] in every document that holds it'; do
      grep -qF -- "$t" <<<"${V[0]}" || { echo "profile-$p auto: the Plan brief does not carry: $t"; return 1; }
    done
    for m in '"mode": "manual",' ''; do
      rp "$p" "$(auto_contract "$m" Plan)" '{}' "o.calls.find((c) => c.label === 'plan').prompt"
      for t in 'open-questions.sh" assume' '--pick' 'waiting_questions'; do
        if grep -qF -- "$t" <<<"${V[0]}"; then echo "profile-$p [$m]: the Plan brief carries $t"; return 1; fi
      done
    done
  done
}

@test "a decision an agent took earlier stands in either mode, and the rule is said once" {
  for p in feature bug refactor test epic; do
    for m in '"mode": "auto",' '"mode": "manual",' ''; do
      rp "$p" "$(auto_contract "$m" Plan)" '{}' "o.calls.find((c) => c.label === 'plan').prompt"
      [ "$(count 'or only Questions.md holds it: write the plan for the logged option' <<<"${V[0]}")" -eq 1 ] || { echo "profile-$p [$m]: the rule is not there exactly once"; return 1; }
    done
  done
  s="$(awk '/^## Plan\.md/{p=1;next} p&&/^## /{exit} p' "$ROOT/skills/task-documents/SKILL.md")"
  rule='or only `Questions.md` holds it: the plan is written for the logged option'
  [ "$(count "$rule" <<<"$s")" -eq 1 ] || { echo "task-documents: the rule is not there exactly once"; return 1; }
  if grep -F '`auto` Plan decides' <<<"$s" | grep -qF "$rule"; then echo "task-documents: the rule is for auto only"; return 1; fi
}

@test "the auto section of the workflow skills names the stop after Plan, in one wording" {
  want='One exception: a plan that still waits for an answer stops the run after Plan, at gate `questions-waiting`, as the Plan stage above says.'
  for p in feature bug refactor test epic; do
    awk '/^## 4\. Auto mode/{f=1;next} f&&/^## /{exit} f' "$ROOT/skills/workflow-$p/SKILL.md" | grep -qF -- "$want" || { echo "workflow-$p"; return 1; }
  done
}

@test "in auto the Diagnose synthesis decides the questions the cause rests on, and no lens does" {
  for m in '"mode": "auto",' '"mode": "manual",' ''; do
    rp bug "$(auto_contract "$m" Diagnose)" '{}' "o.calls.find((c) => c.label === 'diagnose:synthesis').prompt" \
      "o.calls.filter((c) => c.label !== 'diagnose:synthesis').map((c) => c.prompt).join('\n')" "o.calls.length"
    [ "${V[2]}" -ge 3 ] || { echo "[$m]: ${V[2]} call(s), the lenses did not run"; return 1; }
    if grep -qF -- 'open-questions.sh" assume' <<<"${V[1]}"; then echo "[$m]: a lens is told to decide"; return 1; fi
    if [ "$m" = '"mode": "auto",' ]; then
      for t in "or \"conflict <id>\" where the log holds the owner's answer to the same question" '--stage Diagnose --only <id>,<id> /p/Tasks/ACTIVE/001-x/Reproduce.md' '--stage Diagnose --pick <id>:<n>' 'left to Plan' 'never guess' \
        'exactly one option marked (recommended)' 'is never decided, not with --pick either' 'Never add "(recommended)" to a question in order to decide it'; do
        grep -qF -- "$t" <<<"${V[0]}" || { echo "the synthesis brief does not carry: $t"; return 1; }
      done
    elif grep -qF -- 'open-questions.sh" assume' <<<"${V[0]}"; then
      echo "[$m]: the synthesis is told to decide"; return 1
    fi
  done
}

@test "the skills carry the auto rules a host without workflow scripts follows by hand" {
  s="$(awk '/^## Plan\.md/{p=1;next} p&&/^## /{exit} p' "$ROOT/skills/task-documents/SKILL.md")"
  for t in '`auto`' 'open-questions.sh assume' '--stage Plan' '--pick <id>:<n>' '`owner <id>`' '`conflict <id>`' '`deferred <id>`' '`left <id>`' \
           'exactly one option marked `(recommended)`' 'is never decided, not with `--pick` either' '`(recommended)` is never added to a question in order to decide it' \
           'never guess' 'open-questions.sh waits' '`replan`' '`waiting_questions`' '`[ASSUMED]`' 'the logged decision stands' \
           'the script cannot read' 'different options' 'never gets a new number' \
           'Every conflict it prints is settled before step 2' 'repeat the command that printed it' 'read `<id>` and `<n>` again from the item as it now stands' 'the option the plan is written for' \
           'Only `--pick` with a reason changes an earlier decision of an agent' \
           'with anything else there the question stays open' 'marked `[RESOLVED]` in every document that holds it'; do
    grep -qF -- "$t" <<<"$s" || { echo "task-documents Plan.md does not carry: $t"; return 1; }
  done
  for p in feature bug refactor test epic; do
    plan="$(grep -F -A14 -e '- **Plan** —' "$ROOT/skills/workflow-$p/SKILL.md")"
    for t in 'open-questions.sh assume' '`[ASSUMED]`' '`waiting_questions`'; do
      grep -qF -- "$t" <<<"$plan" || { echo "workflow-$p Plan does not carry: $t"; return 1; }
    done
  done
  diagnose="$(awk '/^- \*\*Diagnose\*\* —/{p=1;print;next} p&&/^- \*\*/{exit} p' "$ROOT/skills/workflow-bug/SKILL.md")"
  grep -qF -- 'open-questions.sh assume --log <task dir>/Questions.md --stage Diagnose --only <id>,<id>' <<<"$diagnose" || { echo "workflow-bug Diagnose does not decide"; return 1; }
  for t in 'exactly one option marked `(recommended)`' 'is never decided, not with `--pick` either' '`(recommended)` is never added to a question in order to decide it'; do
    grep -qF -- "$t" <<<"$diagnose" || { echo "workflow-bug Diagnose does not carry: $t"; return 1; }
  done
  grep -qF -- "or \`conflict <id>\` where the log holds the owner's answer to the same question" <<<"$diagnose" || { echo "workflow-bug Diagnose drops an owner's reworded answer"; return 1; }
}

@test "a repeated epic Plan keeps the step folders, returns every step and skips the unneeded one" {
  b="$(stage_brief epic Plan)"
  s="$(grep -F 'this is a repeated Plan' "$ROOT/skills/workflow-epic/SKILL.md")"
  for t in 'is not created again' 'existing ones included' 'except an existing step the user typed QUICK' 'when the user typed it QUICK' 'is not deleted' 'SKIPPED'; do
    grep -qF -- "$t" <<<"$b" || { echo "the epic Plan brief does not carry: $t"; return 1; }
    grep -qF -- "$t" <<<"$s" || { echo "workflow-epic does not carry: $t"; return 1; }
  done
}

@test "a repeated epic Plan that skips a step takes it out of the other steps' [DEPENDS]" {
  b="$(stage_brief epic Plan)"
  s="$(grep -F 'this is a repeated Plan' "$ROOT/skills/workflow-epic/SKILL.md")"
  for t in '[DEPENDS]' 'every other PENDING step' 'the step that now does its work' 'delete the line'; do
    grep -qF -- "$t" <<<"$b" || { echo "the epic Plan brief does not carry: $t"; return 1; }
    grep -qF -- "$t" <<<"$s" || { echo "workflow-epic does not carry: $t"; return 1; }
  done
}

@test "QUICK writes its one-phase Plan.md by the skill, and runs no lint on it" {
  b="$(stage_brief quick Edit)"
  [ "$(count "$(sentence_1 Plan)" <<<"$b")" -eq 1 ] || { echo "profile-quick.js Edit: the Plan.md writing sentence is not there exactly once"; return 1; }
  ! grep -qF 'lint-artifact-readability.sh' <<<"$b" || { echo "profile-quick.js Edit: lints a plan it ticks off a minute later"; return 1; }
}

@test "every reviewer brief carries both sentences with Review.md, once, and not through the ranges record" {
  n=0
  for t in $REVIEW_BRIEFS; do
    b="$(stage_brief "${t%%:*}" "${t##*:}")"
    [ "$(count "$(sentence_1 Review)" <<<"$b")" -eq 1 ] || { echo "profile-${t%%:*}.js ${t##*:}: the Review.md writing sentence is not there exactly once"; return 1; }
    [ "$(count "$(sentence_2 Review)" <<<"$b")" -eq 1 ] || { echo "profile-${t%%:*}.js ${t##*:}: the Review.md lint sentence is not there exactly once"; return 1; }
    [ "$(count 'lint-artifact-readability.sh' <<<"$b")" -eq 1 ] || { echo "profile-${t%%:*}.js ${t##*:}: the lint is named more than once"; return 1; }
    n=$((n + 1))
  done
  [ "$n" -eq 7 ] || { echo "checked $n brief(s), expected 7"; return 1; }
  # REVIEW_RECORD is empty when the profile is not ranged, so a sentence inside it would vanish there.
  for f in "$ROOT"/workflows/profile-*.js; do
    rec="$(awk '/^const REVIEW_RECORD = /{p=1} p{print} p&&/^  : '"''"'$/{exit}' "$f")"
    [ -n "$rec" ] || { echo "$(basename "$f"): no REVIEW_RECORD found"; return 1; }
    ! grep -qF 'lint-artifact-readability' <<<"$rec" || { echo "$(basename "$f"): the lint sentence sits in REVIEW_RECORD"; return 1; }
  done
}

@test "the Done brief carries both sentences with Done.md, the lint last" {
  for p in $DONE_PROFILES; do
    b="$(done_brief "$p")"
    [ -n "$b" ] || { echo "profile-$p.js: no doneBrief"; return 1; }
    [ "$(count "$(sentence_1 Done)" <<<"$b")" -eq 1 ] || { echo "profile-$p.js: the Done.md writing sentence is not there exactly once"; return 1; }
    [ "$(count "$(sentence_2 Done)" <<<"$b")" -eq 1 ] || { echo "profile-$p.js: the Done.md lint sentence is not there exactly once"; return 1; }
    [ "$(count 'lint-artifact-readability.sh' <<<"$b")" -eq 1 ] || { echo "profile-$p.js: the lint is named more than once"; return 1; }
    last="$(grep -n '' <<<"$b" | grep -F 'lint-artifact-readability.sh' | cut -d: -f1)"
    total="$(wc -l <<<"$b" | tr -d ' ')"
    [ "$last" -ge $((total - 2)) ] || { echo "profile-$p.js: the lint sentence is not the last thing in doneBrief"; return 1; }
  done
}

@test "doneBrief is byte-equal in the eight scripts" {
  want="$(done_brief feature)"
  [ -n "$want" ] || { echo "no doneBrief in profile-feature.js"; return 1; }
  for p in $DONE_PROFILES; do
    [ "$(done_brief "$p")" = "$want" ] || { echo "profile-$p.js: doneBrief differs from profile-feature.js"; return 1; }
  done
}

@test "no script runs the lint more often than it has writers" {
  # feature, refactor, test: Research, Plan, Review, Done; bug: Reproduce too. epic: Research, Plan on each
  # branch, Done. quick: Review, Done. research: Research, Review, Done. review: Review, the
  # DISCUSSION log, Done.
  for t in feature:4 bug:5 refactor:4 test:4 epic:4 quick:2 research:3 review:3; do
    n="$(grep -c 'lint-artifact-readability.sh' "$ROOT/workflows/profile-${t%%:*}.js")"
    [ "$n" -eq "${t##*:}" ] || { echo "profile-${t%%:*}.js names the lint on $n line(s), expected ${t##*:}"; return 1; }
  done
}

@test "the older Research.md and Plan.md clauses are replaced, not doubled" {
  for f in "$ROOT"/workflows/profile-*.js; do
    ! grep -qF 'by applying the task-documents skill, its Research.md section' "$f" || { echo "$(basename "$f"): the old Research.md clause is still there"; return 1; }
    ! grep -qF 'by applying the task-documents skill, its Plan.md section' "$f" || { echo "$(basename "$f"): the old Plan.md clause is still there"; return 1; }
  done
}

@test "every Research brief opens Research.md with the short answer, once" {
  for t in feature:Research bug:Diagnose refactor:Analyze test:Analyze epic:Research research:Research; do
    b="$(stage_brief "${t%%:*}" "${t##*:}")"
    [ "$(count '## Short answer' <<<"$b")" -eq 1 ] || { echo "profile-${t%%:*}.js ${t##*:}: ## Short answer is not named exactly once"; return 1; }
    grep -qE '(^## Short answer —|Research\.md opens with ## Short answer)' <<<"$b" \
      || { echo "profile-${t%%:*}.js ${t##*:}: the short answer is not said to come first"; return 1; }
  done
  b="$(stage_brief feature Research)"
  [ "$(grep -n '## Short answer' <<<"$b" | cut -d: -f1)" -lt "$(grep -n '^## Requirements' <<<"$b" | cut -d: -f1)" ] \
    || { echo "profile-feature.js Research: the short answer is listed after Requirements"; return 1; }
  b="$(stage_brief research Research)"
  [ "$(grep -n '## Short answer' <<<"$b" | cut -d: -f1)" -lt "$(grep -n '^## Goal' <<<"$b" | cut -d: -f1)" ] \
    || { echo "profile-research.js Research: the short answer is listed after Goal"; return 1; }
}

@test "the Research.md headings are named once in each of the three skills that name two" {
  for t in feature:Research:'## Requirements':'## Landscape' epic:Research:'## Requirements':'## Landscape' refactor:Analyze:'## Landscape (current)':'## Landscape (target)'; do
    IFS=: read -r p s h1 h2 <<<"$t"
    b="$(awk -v s="- **$s**" 'index($0,s)==1{p=1;print;next} p&&(/^- \*\*/||/^## /){exit} p' "$ROOT/skills/workflow-$p/SKILL.md")"
    for h in "$h1" "$h2"; do
      [ "$(count "\`$h\`" <<<"$b")" -eq 1 ] || { echo "workflow-$p/SKILL.md $s: $h is not named exactly once"; return 1; }
    done
    [ "$(count '`## Short answer`' <<<"$b")" -eq 1 ] || { echo "workflow-$p/SKILL.md $s: ## Short answer is not named exactly once"; return 1; }
  done
}

@test "the epic's Plan lints the decomposition plan before the pure-research branch, and the roadmap too" {
  b="$(stage_brief epic Plan)"
  first="$(grep -nF "$(sentence_2 Plan)" <<<"$b" | head -n 1 | cut -d: -f1)"
  pure="$(grep -nF 'If the verdict is PURE_RESEARCH' <<<"$b" | cut -d: -f1)"
  last="$(grep -nF "$(sentence_2 Plan)" <<<"$b" | tail -n 1 | cut -d: -f1)"
  [ -n "$first" ] && [ -n "$pure" ] && [ "$first" -lt "$pure" ] || { echo "the decomposition lint does not precede the pure-research branch"; return 1; }
  [ "$last" -gt "$pure" ] || { echo "the roadmap Plan.md is not linted"; return 1; }
  grep -qF 'If you wrote Plan.md: ' <<<"$(sed -n "${last}p" <<<"$b")" || { echo "the roadmap lint is not conditional on the file"; return 1; }
}

# A profile run with stubbed agents, one stage; $3 extra contract members.
run_one() { # $1 = profile, $2 = stage, $3 = extra contract members
  local agents='{"architect":"a","developer":"d","tester":"t","reviewer":"r","refactorer":"f","validator":"v","security":"-","diagnostics":"g","init":"-"}'
  node "$ROOT/tests/foundation/helpers/run-profile.js" "$ROOT/workflows/profile-$1.js" \
    "{\"task_id\": \"001\", \"task_dir\": \"/p/t\", \"tasks_root\": \"/p/Tasks\", \"plugin_root\": \"/core\", \"lang\": \"en\", \"agents\": $agents, \"start_stage\": \"$2\", \"end_stage\": \"$2\", \"stage_scope\": \"forward\", \"walkthrough\": \"off\", \"done_review_status\": \"APPROVED\"$3}" '{}'
}
prompt_of() { node -e 'const o = JSON.parse(require("fs").readFileSync(0, "utf8")); const c = o.calls.find((c) => c.label === process.argv[1]); console.log(c ? c.prompt : "")' "$1"; }

@test "a Plan revises the plan that is there and writes a new one when there is none, whatever the action" {
  for p in feature bug refactor test epic; do
    first=''
    for a in run continue redo restart restart-full; do
      b="$(run_one "$p" Plan ", \"action\": \"$a\"" | prompt_of plan)"
      for t in 'When Plan.md already exists, revise it in place' 'keeps its row, id, mark and ticked items' \
               'When there is no Plan.md, write it new' '/p/t/_archive/'; do
        grep -qF -- "$t" <<<"$b" || { echo "$p, $a: the brief does not say: $t"; return 1; }
      done
      [ -n "$first" ] || first="$b"
      [ "$b" = "$first" ] || { echo "$p: the brief under $a differs from the one under run"; return 1; }
    done
    # A step is a task of its own, so an epic's new plan keeps its state.
    [ "$p" != epic ] || grep -qF 'A step whose folder exists keeps its row' <<<"$b" || { echo "epic: a new plan loses the steps' state"; return 1; }
  done
}

@test "the lint sentences carry the run's words-per-sentence, 30 without one" {
  d="$(run_one feature Done ', "words_per_sentence": 22' | prompt_of done)"
  grep -qF 'lint-artifact-readability.sh" --words-per-sentence 22 /p/t/Done.md once.' <<<"$d" || { echo "$d" | tail -n 3; return 1; }
  d="$(run_one feature Done '' | prompt_of done)"
  grep -qF 'lint-artifact-readability.sh" --words-per-sentence 30 /p/t/Done.md once.' <<<"$d" || { echo "$d" | tail -n 3; return 1; }
  # Two in the writer's brief, one in the patch's, one in the gist revision's.
  for p in feature bug refactor test quick epic research review; do
    [ "$(grep -cF "\"\${core('scripts/lint-walkthrough.sh')}\" --words-per-sentence \${WPS} \${DIR}" "$ROOT/workflows/profile-$p.js")" -eq 4 ] \
      || { echo "profile-$p.js: the walkthrough writer or its patch runs its lint without the run's words-per-sentence"; return 1; }
  done
}

@test "an old contract with budgets and no words_per_sentence runs with 30" {
  d="$(run_one feature Done ', "budgets": {"words-per-sentence": 22}' | prompt_of done)"
  grep -qF 'lint-artifact-readability.sh" --words-per-sentence 30 /p/t/Done.md once.' <<<"$d" || { echo "$d" | tail -n 3; return 1; }
}

@test "the DISCUSSION log and the orchestrator's open-questions log lint Questions.md once" {
  grep -qF "Run \"\${core('scripts/lint-artifact-readability.sh')}\" --words-per-sentence \${WPS} \${DIR}/Questions.md once. Fix each finding once; do not run it again; name what is left in your summary." "$ROOT/workflows/profile-review.js" \
    || { echo "profile-review.js: DISCUSSION does not lint Questions.md"; return 1; }
  ML='run scripts/lint-artifact-readability.sh on `Questions.md` once, with `--words-per-sentence` taken from the contract'"'"'s `words_per_sentence`; fix each finding once and name what is left in the stage summary.'
  grep -F -- '- `DISCUSSION` →' "$ROOT/skills/workflow-review/SKILL.md" | grep -F 'scripts/lint-artifact-readability.sh' | grep -qF '`Questions.md`' \
    || { echo "workflow-review: DISCUSSION does not lint Questions.md"; return 1; }
  grep -F 'an `## Open Questions Log` section is appended to `Questions.md`' "$ROOT/skills/orchestrator/SKILL.md" | grep -qF "${ML/run scripts/run <core root>/scripts}" \
    || { echo "orchestrator: the open-questions log is not linted"; return 1; }
}

@test "the walkthrough writer's skill runs its lint with the contract's words-per-sentence" {
  grep -qF 'Each run of the lint here takes `--words-per-sentence` from the contract'"'"'s `words_per_sentence`' "$ROOT/skills/task-walkthrough/SKILL.md" \
    || { echo "task-walkthrough: the refresh lint does not take the run's words-per-sentence"; return 1; }
}

@test "every research-style writer brief carries the question format once" {
  n=0
  for t in $RESEARCH_BRIEFS research:Research bug:Reproduce; do
    b="$(stage_brief "${t%%:*}" "${t##*:}")"
    [ "$(count '${QUESTION_FORMAT}' <<<"$b")" -eq 1 ] || { echo "profile-${t%%:*}.js ${t##*:}: the question format is not there exactly once"; return 1; }
    n=$((n + 1))
  done
  [ "$n" -eq 7 ] || { echo "checked $n brief(s), expected 7"; return 1; }
}

@test "the question format names rule 5, the options and the defect" {
  f="$(grep -F 'const QUESTION_FORMAT = ' "$ROOT/workflow-src/prelude.js")"
  [ -n "$f" ] || { echo "prelude.js: no QUESTION_FORMAT constant"; return 1; }
  [ "$(grep -c 'const QUESTION_FORMAT = ' "$ROOT/workflow-src/prelude.js")" -eq 1 ] || { echo "prelude.js: QUESTION_FORMAT declared more than once"; return 1; }
  grep -qF 'Open questions follow rule 5 of the spine-toolkit:task-documents skill:' <<<"$f" || { echo "QUESTION_FORMAT does not open with rule 5"; return 1; }
  for t in '(recommended)' 'Known unknowns' 'Open Questions' 'options absent' 'Questions to the designer or the backend' 'options in the question line' 'in English at any [LANG]' 'expired promo code'; do
    grep -qF -- "$t" <<<"$f" || { echo "QUESTION_FORMAT does not carry: $t"; return 1; }
  done
}

@test "every reviewer brief carries the finding format once" {
  n=0
  for t in $REVIEW_BRIEFS; do
    b="$(stage_brief "${t%%:*}" "${t##*:}")"
    [ "$(count '${FINDING_FORMAT}' <<<"$b")" -eq 1 ] || { echo "profile-${t%%:*}.js ${t##*:}: the finding format is not there exactly once"; return 1; }
    n=$((n + 1))
  done
  [ "$n" -eq 7 ] || { echo "checked $n brief(s), expected 7"; return 1; }
  f="$(grep -F 'const FINDING_FORMAT = ' "$ROOT/workflow-src/prelude.js")"
  [ -n "$f" ] || { echo "prelude.js: no FINDING_FORMAT constant"; return 1; }
  [ "$(grep -c 'const FINDING_FORMAT = ' "$ROOT/workflow-src/prelude.js")" -eq 1 ] || { echo "prelude.js: FINDING_FORMAT declared more than once"; return 1; }
  for t in '**Ways:**' '**Not now:**' '**Leave as is:**' 'only under Minor' '(recommended)' 'DISCOUNTS' 'CAMPAIGNS'; do
    grep -qF -- "$t" <<<"$f" || { echo "FINDING_FORMAT does not carry: $t"; return 1; }
  done
}

@test "the Reproduce brief lints Reproduce.md once and carries the question format" {
  b="$(stage_brief bug Reproduce)"
  [ "$(count "$(sentence_2 Reproduce)" <<<"$b")" -eq 1 ] || { echo "profile-bug.js Reproduce: the Reproduce.md lint sentence is not there exactly once"; return 1; }
  [ "$(count '${QUESTION_FORMAT}' <<<"$b")" -eq 1 ] || { echo "profile-bug.js Reproduce: the question format is not named once"; return 1; }
  item="$(grep -F -- '- **Reproduce** —' "$ROOT/skills/workflow-bug/SKILL.md")"
  for t in 'lint-artifact-readability.sh' 'Reproduce.md' 'rule 5'; do
    grep -qF -- "$t" <<<"$item" || { echo "workflow-bug Reproduce does not name $t"; return 1; }
  done
}

@test "the Review brief of the six profiles runs list until it exits other than 2" {
  RULE_PARTS=(
    'the next free one of its letter'
    "carried word for word from the previous review's ## For Done"
    'the one no other text of Review.md refers to'
    'A carried item is never renumbered but in that second case.'
    'Review is not finished while it exits 2.'
  )
  for p in feature bug refactor test quick research; do
    b="$(stage_brief "$p" Review)"
    [ "$(count "$(sentence_2 Review)\${FINDING_IDS_CHECK}" <<<"$b")" = 1 ] || { echo "$p: the Review brief lacks the id check after the lint"; return 1; }
    s="$ROOT/skills/workflow-$p/SKILL.md"
    grep -qF 'fix-choice.sh list' "$s" && grep -qF 'while it exits 2' "$s" || { echo "$p: SKILL.md lacks the id check"; return 1; }
    for t in "${RULE_PARTS[@]}"; do
      grep -qF -- "$t" "$s" || { echo "$p: SKILL.md lacks: $t"; return 1; }
    done
    line="$(grep -F -- '- **Review** — `[reviewer]`' "$s")"
    [ "$(wc -l <<<"$line")" -eq 1 ] || { echo "$p: not one Review bullet"; return 1; }
    at_list="$(grep -bo -F 'fix-choice.sh list' <<<"$line" | head -n 1 | cut -d: -f1)"
    at_ranges="$(grep -bo -F 'task-ranges.sh ranges' <<<"$line" | head -n 1 | cut -d: -f1)"
    at_lint="$(grep -bo -F 'Last, run scripts/lint-artifact-readability.sh' <<<"$line" | head -n 1 | cut -d: -f1)"
    [ -n "$at_list" ] && [ -n "$at_lint" ] || { echo "$p: Review bullet lacks list or the lint sentence"; return 1; }
    [ "$at_list" -gt "$at_lint" ] || { echo "$p: the id check is not after the lint sentence"; return 1; }
    # research has no ranges: its Review reads Research.md, not a diff
    if [ "$p" != research ]; then
      [ -n "$at_ranges" ] && [ "$at_list" -gt "$at_ranges" ] || { echo "$p: the id check is not after the ranges"; return 1; }
    fi
  done
  for p in review epic; do
    if grep -qF '${FINDING_IDS_CHECK}' "$ROOT/workflows/profile-$p.js"; then echo "$p uses the id check"; return 1; fi
  done
  for t in "${RULE_PARTS[@]}"; do
    grep -qF -- "$t" "$ROOT/workflow-src/prelude.js" || { echo "the prelude lacks: $t"; return 1; }
  done
}
