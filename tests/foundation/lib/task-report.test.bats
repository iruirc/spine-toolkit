#!/usr/bin/env bats
# changed: sweep skills conventions
# The report is one topic document a task leaves in a documentation component's places, holding
# its numbers and conclusions whole; every other artifact links to it. Every stage of every profile
# points at one section of the task-report skill in one sentence, so this suite holds the section
# names those sentences rely on, the tokens the lint reads, and the worked examples.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  SKILL="$ROOT/skills/task-report/SKILL.md"
  EXAMPLES="$ROOT/skills/task-report/examples"
}

ru() { python3 -c 'import sys; sys.stdout.write(sys.argv[1].encode().decode("unicode_escape"))' "$1"; }
skill_section() { awk -v h="$1" '$0==h{f=1;next} f&&/^## /{exit} f' "$SKILL"; }

@test "the skill exists and resolves under its own name" {
  [ -f "$SKILL" ] || { echo "no skills/task-report/SKILL.md"; return 1; }
  grep -q '^name: task-report$' "$SKILL" || { echo "frontmatter name is not task-report"; return 1; }
  grep -q '^description: "Use at Plan to decide whether a task leaves a topic report' "$SKILL" \
    || { echo "the description does not open with the Plan decision"; return 1; }
}

@test "the skill carries every section the stages point at" {
  for h in '## When' '## Where' '## The decision' '## The document' '## Updating' '## Links' '## Review'; do
    grep -qx -- "$h" "$SKILL" || { echo "the skill has no $h"; return 1; }
  done
}

@test "the decision fields are spelled once, with all four values" {
  d="$(skill_section '## The decision')"
  grep -qF '[REPORT_DECISION] = needed | update | not-needed | unplaced' <<<"$d" \
    || { echo "## The decision does not spell the four values"; return 1; }
  grep -qF '[REPORT_PATH] = ' <<<"$d" || { echo "## The decision does not spell [REPORT_PATH]"; return 1; }
  for token in '## For the owner' 'Research.md'; do
    grep -qF -- "$token" <<<"$d" || { echo "## The decision does not name $token"; return 1; }
  done
  [ "$(grep -cF '[REPORT_DECISION] = needed | update | not-needed | unplaced' "$SKILL")" -eq 1 ] \
    || { echo "the four values are spelled more than once"; return 1; }
}

@test "When names the three criteria and that on forbids not-needed" {
  w="$(skill_section '## When')"
  [ -n "$w" ] || { echo "no ## When"; return 1; }
  for token in 'three or more' 'more than one table' 'other steps or tasks' '.step/'; do
    grep -qF -- "$token" <<<"$w" || { echo "## When does not name $token"; return 1; }
  done
  grep -qE '`on`.*`not-needed`' <<<"$w" || { echo "## When does not say on forbids not-needed"; return 1; }
  for type in QUICK BUG REFACTOR REVIEW; do
    grep -qF "$type" <<<"$w" || { echo "## When does not name $type"; return 1; }
  done
}

@test "Where says places, update, and Questions.md" {
  w="$(skill_section '## Where')"
  [ -n "$w" ] || { echo "no ## Where"; return 1; }
  for token in '`places`' '`covers`' 'docs-route.sh route' '`update`' '`unplaced`' 'Questions.md' '[DOCS] = [off]' '`task-documents`'; do
    grep -qF -- "$token" <<<"$w" || { echo "## Where does not name $token"; return 1; }
  done
}

@test "The document forbids task references and says the link runs from the task" {
  d="$(skill_section '## The document')"
  [ -n "$d" ] || { echo "no ## The document"; return 1; }
  for token in 'names no task' '`## Links`' 'Where sources disagree' '`artifact-reader`' \
               'examples/report.en.md' 'examples/report.ru.md' 'names the task'; do
    grep -qF -- "$token" <<<"$d" || { echo "## The document does not name $token"; return 1; }
  done
  ! grep -qF 'full slug' <<<"$d" || { echo "## The document still asks for the full slug"; return 1; }
}

@test "Updating keeps the old numbers and labels the new ones by the measurement" {
  u="$(skill_section '## Updating')"
  [ -n "$u" ] || { echo "no ## Updating"; return 1; }
  grep -qF 'Where sources disagree' <<<"$u" || { echo "## Updating does not name Where sources disagree"; return 1; }
  grep -qF 'when and on what' <<<"$u" || { echo "## Updating does not label by the measurement"; return 1; }
  ! grep -qF 'slug' <<<"$u" || { echo "## Updating still labels by slug"; return 1; }
}

@test "Links carries the six Done steps, the ratchet and the lint, for both methods" {
  l="$(skill_section '## Links')"
  [ -n "$l" ] || { echo "no ## Links"; return 1; }
  for n in 1 2 3 4 5 6; do
    grep -qE "^$n\. " <<<"$l" || { echo "## Links has no step $n"; return 1; }
  done
  for token in 'scripts/lint-report-links.sh' 'ratchet' 'Method A' 'Method B' 'conventions/stage-dispatch.md' \
               'Questions.md' 'unplaced'; do
    grep -qF -- "$token" <<<"$l" || { echo "## Links does not name $token"; return 1; }
  done
}

@test "Review routes a diverging number by what closes it" {
  r="$(skill_section '## Review')"
  [ -n "$r" ] || { echo "no ## Review"; return 1; }
  for f in 'conventions/task-ranges.md' 'the report is right and the copy is not' 'goes only in `## For Done`' \
           'never alone makes the verdict `CHANGES_REQUESTED`' 'by `## Links` step 1' \
           'the report itself is wrong, or lacks a result the task measured' 'a profile without a fix round stops at Review' '`docs(...)` commit' \
           '**blocking** finding under `### Findings`' 'not in `## For Done`' \
           'When they do not settle it, the report is right.'; do
    grep -qF -- "$f" <<<"$r" || { echo "## Review lost: $f"; return 1; }
  done
}

@test "the reviewer's report line never puts a finding in both lists" {
  for f in "$ROOT/workflow-src/prelude.js" "$ROOT"/skills/workflow-{feature,bug,refactor,test,quick,research}/SKILL.md; do
    ! grep -qE 'goes into `?blocking_findings`? and under `?## For Done' "$f" || { echo "$f still puts it in both lists"; return 1; }
    case "$f" in
      *.js) l="$(grep -F 'its ## Review section' "$f")"; last='never under ## For Done' ;;
      *)    l="$(grep -F 'judge the numbers by' "$f")"; last='never both' ;;
    esac
    [ -n "$l" ] || { echo "$f: no report line"; return 1; }
    for p in 'only the copy is wrong' 'the report itself is wrong' "$last"; do
      grep -qF -- "$p" <<<"$l" || { echo "$f: report line lost: $p"; return 1; }
    done
  done
  line="$(grep -F 'its ## Review section' "$ROOT/workflow-src/prelude.js")"
  grep -qxF -- "$line" "$ROOT/workflows/profile-feature.js" || { echo "profile-feature.js does not carry the prelude's report line"; return 1; }
  grep -qF 'lacks a result the task measured' <<<"$line" || { echo "prelude: report line still names the implementing stage"; return 1; }
}

@test "the skill names its neighbours" {
  for s in docs-route task-documents artifact-reader task-walkthrough; do
    grep -qF -- "- \`$s\`" "$SKILL" || { echo "the Related skills block does not name $s"; return 1; }
  done
}

@test "the skill ships no locales and is hidden" {
  [ ! -d "$ROOT/skills/task-report/locales" ] || { echo "task-report must not carry locales/"; return 1; }
  f="$ROOT/skills/task-report/agents/openai.yaml"
  [ -f "$f" ] || { echo "no agents/openai.yaml"; return 1; }
  grep -qF 'allow_implicit_invocation: false' "$f" || { echo "task-report is not hidden"; return 1; }
  grep -qF 'display_name: "Task Report"' "$f" || { echo "display_name is not Task Report"; return 1; }
}

@test "the examples are a pair of equal length and pass the report checks" {
  en="$EXAMPLES/report.en.md" ruf="$EXAMPLES/report.ru.md"
  [ -f "$en" ] && [ -f "$ruf" ] || { echo "the examples are missing"; return 1; }
  n_en="$(wc -l <"$en" | tr -d ' ')" n_ru="$(wc -l <"$ruf" | tr -d ' ')"
  [ "$n_en" -eq "$n_ru" ] || { echo "report.en.md has $n_en lines, report.ru.md $n_ru"; return 1; }
  [ "$n_en" -le 150 ] || { echo "the examples run to $n_en lines, over 150"; return 1; }
  grep -qE '^#{1,6} .*Where sources disagree' "$en" || { echo "report.en.md: no divergence heading"; return 1; }
  grep -qE "^#{1,6} .*$(ru '\u0413\u0434\u0435 \u0438\u0441\u0442\u043e\u0447\u043d\u0438\u043a\u0438 \u0440\u0430\u0441\u0445\u043e\u0434\u044f\u0442\u0441\u044f')" "$ruf" \
    || { echo "report.ru.md: no divergence heading"; return 1; }
  ! LC_ALL=C grep -q "$(printf '\xd0')\|$(printf '\xd1')" "$en" || { echo "report.en.md carries Cyrillic"; return 1; }
  for f in "$en" "$ruf"; do
    ! grep -qE 'Tasks/(ACTIVE|DONE|BACKLOG)' "$f" || { echo "$f: names a task by its path"; return 1; }
    ! grep -qE '(^|[^0-9])[0-9]{2,3}-[a-z]|sub-epic|Source task' "$f" || { echo "$f: refers to a task"; return 1; }
  done
  ! grep -qiE 'step `[0-9]' "$en" || { echo "report.en.md: refers to a step by number"; return 1; }
  # Russian: sub-epic, source task, and the word step in any ending before a backticked number.
  ! grep -qE "$(ru '\u043f\u043e\u0434-\u044d\u043f\u0438\u043a')|$(ru '\u0417\u0430\u0434\u0430\u0447\u0430-\u0438\u0441\u0442\u043e\u0447\u043d\u0438\u043a')|($(ru '\u0448\u0430\u0433')|$(ru '\u0428\u0430\u0433'))[^ ]* \`[0-9]" "$ruf" \
    || { echo "report.ru.md: refers to a task"; return 1; }
  # The lint's own checks: a step inside an epic that links to the example from Done.md and Plan.md
  # passes, so the example names neither the step nor the epics above it.
  slug=58-notes-list-rework/2.list-performance.step/02-notes-perf-app-baseline.step
  for f in "$en" "$ruf"; do
    proj="$BATS_TEST_TMPDIR/$(basename "$f")"
    mkdir -p "$proj/Documents" "$proj/Tasks/ACTIVE/$slug"
    cp "$f" "$proj/Documents/PerfBaseline.md"
    printf '# Plan\n\n[PerfBaseline](../../../../../Documents/PerfBaseline.md)\n\n## For the owner\n\n[REPORT_DECISION] = needed\n[REPORT_PATH] = Documents/PerfBaseline.md\n' \
      >"$proj/Tasks/ACTIVE/$slug/Plan.md"
    printf '# Done\n\n[PerfBaseline](../../../../../Documents/PerfBaseline.md)\n' >"$proj/Tasks/ACTIVE/$slug/Done.md"
    run "$ROOT/scripts/lint-report-links.sh" "$proj/Tasks/ACTIVE/$slug" --root "$proj"
    [ "$status" -eq 0 ] || { echo "$f: $output"; return 1; }
  done
}

# A stage's own bullet in a Method B skill, as in artifact-pointers.test.bats.
bullet() { # $1 = profile, $2 = stage
  awk -v s="- **$2**" 'index($0,s)==1{p=1;print;next} p&&(/^- \*\*/||/^## /){exit} p' "$ROOT/skills/workflow-$1/SKILL.md"
}

@test "every Method B skill names the report at each of its stages" {
  # profile:Plan-stage:implementing-stage:Review-stage:Done-stage; "-" where the profile has none.
  # An epic has no implementing stage and no Review; research has no implementing stage, and its Done
  # bullet does steps 1-2 itself.
  for row in feature:Plan:Execute:Review:Done bug:Plan:Fix:Review:Done refactor:Plan:Refactor:Review:Done \
             test:Plan:Write:Review:Done quick:Edit:Edit:Review:Done epic:Plan:-:-:Done research:Research:-:Review:Done; do
    IFS=: read -r p plan impl rev done_ <<<"$row"
    for stage in "$plan" "$impl" "$rev" "$done_"; do
      [ "$stage" = - ] && continue
      b="$(bullet "$p" "$stage")"
      [ -n "$b" ] || { echo "workflow-$p has no $stage bullet"; return 1; }
      grep -qF 'task-report' <<<"$b" || { echo "workflow-$p: the $stage bullet does not name task-report"; return 1; }
    done
    for h in '## When' '## The decision' ; do
      grep -qF "$h" <<<"$(bullet "$p" "$plan")" || { echo "workflow-$p: the $plan bullet does not name $h"; return 1; }
    done
    grep -qF '## Links' <<<"$(bullet "$p" "$done_")" || { echo "workflow-$p: the Done bullet does not name ## Links"; return 1; }
    grep -qF 'scripts/lint-report-links.sh' <<<"$(bullet "$p" "$done_")" || { echo "workflow-$p: the Done bullet does not run the lint"; return 1; }
    [ "$impl" = - ] || grep -qF '## The document' <<<"$(bullet "$p" "$impl")" || { echo "workflow-$p: $impl does not name ## The document"; return 1; }
    [ "$rev" = - ] || grep -qF '## Review' <<<"$(bullet "$p" "$rev")" || { echo "workflow-$p: Review does not name ## Review"; return 1; }
  done
}

@test "the epic Done bullet names the report sections, Docs.md and the docs commit" {
  d="$(bullet epic Done)"
  for token in '## The document' '## Updating' 'Docs.md' 'docs(<scope>)' '## Links'; do
    grep -qF -- "$token" <<<"$d" || { echo "workflow-epic Done does not say: $token"; return 1; }
  done
}

@test "the research Done bullet names Docs.md and its Applicable mark" {
  d="$(bullet research Done)"
  for token in 'Docs.md' 'Applicable'; do
    grep -qF -- "$token" <<<"$d" || { echo "workflow-research Done does not name: $token"; return 1; }
  done
}

@test "Done's report writer closes the For Done items that ask a number added to the report" {
  l="$(skill_section '## Links')"
  grep -qF 'and every item under `## For Done` in `Review.md` that asks a number added to the report' <<<"$l" \
    || { echo "## Links step 1 does not name the For Done items"; return 1; }
  grep -qF 'and every item under ## For Done in ${DIR}/Review.md that asks a number added to the report' "$ROOT/workflow-src/prelude.js" \
    || { echo "the Done report brief does not name the For Done items"; return 1; }
}

@test "Done records the For Done number items the report writer closed" {
  l="$(skill_section '## Links')"
  grep -qF 'Done then checks the report holds each such number and lists the item under `## Review findings closed`' <<<"$l" \
    || { echo "## Links step 1 does not hand the item to Done"; return 1; }
  grep -qF 'an item that asks a number added to the report is closed by the task-report skill' "$ROOT/workflow-src/prelude.js" \
    || { echo "the Done brief does not count the report writer's items"; return 1; }
}
