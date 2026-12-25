#!/usr/bin/env bats
# changed: sweep skills workflows
# A phase ends green so it can be reverted or bisected alone; how much "green" means
# was defined nowhere, and a planner without a criterion re-ran the full regression in
# nine phases of ten. This suite holds the rule's text and every surface pointing at it.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  SKILL="$ROOT/skills/phase-verification/SKILL.md"
  PROFILES="feature bug refactor test"
}

# A section's body, heading excluded, up to the next H2.
section() { # $1 = file, $2 = heading text without "## "
  awk -v h="## $2" '$0==h{f=1;next} f&&/^## /{exit} f' "$1"
}

@test "the skill exists and resolves under its own name" {
  [ -f "$SKILL" ] || { echo "no skills/phase-verification/SKILL.md"; return 1; }
  grep -q '^name: phase-verification$' "$SKILL" || { echo "frontmatter name is not phase-verification"; return 1; }
}

@test "the skill hands the regression to Validation" {
  grep -qF "The task's regression belongs to Validation." "$SKILL" \
    || { echo "nothing says a phase does not repeat Validation's run"; return 1; }
}

@test "the skill defines the three rungs" {
  rungs="$(section "$SKILL" 'The rungs')"
  for r in '| `internal` |' '| `surface` |' '| `behaviour` |'; do
    grep -qF "$r" <<<"$rungs" || { echo "## The rungs has no row $r"; return 1; }
  done
}

@test "the skill picks the rung by ordered questions backed by a usage search" {
  pick="$(section "$SKILL" 'Choosing the rung')"
  [ -n "$pick" ] || { echo "no ## Choosing the rung"; return 1; }
  grep -qF 'usage search' <<<"$pick" || { echo "the rung rests on memory, not on a search"; return 1; }
  grep -qF 'Doubt raises one rung, never to `full`' <<<"$pick" \
    || { echo "doubt has no bounded direction"; return 1; }
}

@test "the skill fixes the line's shape and writes it at full too" {
  line="$(section "$SKILL" 'The line')"
  grep -qF '**Verification:** <internal|surface|behaviour|full> — ' <<<"$line" \
    || { echo "the line's shape moved"; return 1; }
  grep -qF 'written at `full` too' <<<"$line" \
    || { echo "a missing line could mean a project choice or an old plan"; return 1; }
}

@test "a rung is raised by the diff and lowered by nobody" {
  who="$(section "$SKILL" 'Who does what')"
  grep -qF 'nobody lowers a rung' <<<"$who" || { echo "the ratchet has no floor"; return 1; }
}

@test "only dependents building from the perimeter's source count, and none is skipped" {
  grep -qF 'pinned to a published version' "$SKILL" \
    || { echo "a pinned consumer is counted as a dependent"; return 1; }
  agg="$(section "$SKILL" 'Dependents with no aggregate build')"
  grep -qF 'there is no skipping' <<<"$agg" || { echo "no aggregate reads as permission to skip"; return 1; }
  grep -qF 'Never merge consecutive `surface` phases' <<<"$agg" \
    || { echo "merging surface phases is not ruled out"; return 1; }
}

@test "the switch resolves to proportional and offers no off" {
  sw="$(section "$SKILL" 'The switch')"
  grep -qF 'The value arrives in the contract as `phase_verification`' <<<"$sw" \
    || { echo "the switch does not point at the contract field"; return 1; }
  grep -qF 'conventions/task-settings.md' <<<"$sw" \
    || { echo "the switch does not point at the chain"; return 1; }
  grep -qF '`proportional`, the default,' <<<"$sw" || { echo "the switch does not name proportional the default"; return 1; }
  grep -qF 'There is no `off`' <<<"$sw" || { echo "the switch does not rule out off"; return 1; }
}

@test "Review's findings are named and none of them blocks" {
  rev="$(section "$SKILL" 'Review')"
  grep -qF 'None of the first four blocks' <<<"$rev" || { echo "the findings may block"; return 1; }
  grep -qF '`blocking_findings`' <<<"$rev" || { echo "nothing keeps them out of blocking_findings"; return 1; }
}

@test "the skill stays within its budget and ships no locales" {
  n="$(wc -l < "$SKILL" | tr -d ' ')"
  # 130 until ## Module parts (2026-12): the section is the rule for a declared module, not prose.
  # 160 after the shared-state rule of ## Module parts (2026-12).
  # 165 after the failure outside the phase and the readers of a shared file (2026-12).
  # 190 after ### Known failures inside the task (2026-12).
  [ "$n" -le 190 ] || { echo "SKILL.md is $n lines, budget 190"; return 1; }
  [ ! -d "$ROOT/skills/phase-verification/locales" ] || { echo "phase-verification must not carry locales/"; return 1; }
}

@test "task-new says when a task should run the full regression in every phase" {
  N="$ROOT/skills/task-new/SKILL.md"
  grep -qF '`[PHASE_VERIFICATION] = [<proportional|full>]`' "$N" \
    || { echo "task-new does not offer the override"; return 1; }
  grep -qF 'a wrong rung would cost more than the builds' "$N" \
    || { echo "task-new does not say when full is the right call"; return 1; }
}

@test "the scale convention says the axis does not move the rung" {
  gov="$(section "$ROOT/conventions/task-scale.md" 'What the axis does not govern')"
  grep -qF 'phase_verification' <<<"$gov" \
    || { echo "a lite task could read as licence for a lower rung"; return 1; }
}

@test "TEST still calls a phase whose checks never ran unknown, not green" {
  grep -qF 'A phase whose checks were never run is not green, it is unknown.' "$ROOT/workflows/profile-test.js" \
    || { echo "profile-test.js lost the invariant along with the old wording"; return 1; }
}

@test "the platform how-to leaves the rung's command to the platform" {
  grep -qF 'your agent turns it into the narrowest command that covers it' "$ROOT/docs/building-a-platform.md" \
    || { echo "a platform author is never told the rung's command is theirs"; return 1; }
}

@test "the Method B loops cover every phased profile" {
  # The script-side count guards cannot see PROFILES; shortening it would drop
  # Method B coverage for the removed profiles without a single red test.
  for p in feature bug refactor test; do
    [[ " $PROFILES " == *" $p "* ]] || { echo "PROFILES lost $p"; return 1; }
  done
}

@test "a declared module is checked by parts, and only by the declaration" {
  mp="$(section "$SKILL" 'Module parts')"
  [ -n "$mp" ] || { echo "no ## Module parts"; return 1; }
  grep -qF '`test_scopes`' <<<"$mp" || { echo "the section does not read the contract field"; return 1; }
  grep -qF '`## TestScopes`' <<<"$mp" || { echo "the section does not name the block"; return 1; }
  grep -qF 'the first folder below' <<<"$mp" || { echo "a part is not defined by the path"; return 1; }
  grep -qF 'the whole module' <<<"$mp" || { echo "a file outside every part does not send the phase to the whole module"; return 1; }
  grep -qF 'by class' <<<"$mp" || { echo "behaviour does not add the consuming parts by class"; return 1; }
  grep -qF 'no `ran:` line' <<<"$mp" || { echo "a parts run could be carried by Validation"; return 1; }
  grep -qF 'has no tests' <<<"$mp" || { echo "an empty part reaches the filter"; return 1; }
}

@test "a platform with no parts section keeps the module whole, and no finding follows" {
  mp="$(section "$SKILL" 'Module parts')"
  grep -qF '`## Module parts`' <<<"$mp" || { echo "the platform section is not named"; return 1; }
  grep -qF 'does not apply' <<<"$mp" || { echo "a platform without the section is not covered"; return 1; }
  grep -qF '`<part>`: no tests' <<<"$mp" || { echo "the line for a part without tests has no fixed form"; return 1; }
  grep -qF '`## TestScopes` does not apply: the platform has no module parts' <<<"$mp" || { echo "the line for a platform without parts has no fixed form"; return 1; }
  f3="$(section "$SKILL" 'Review' | grep '^3\. ')"
  grep -qF 'at `proportional`, a phase that ran a declared module whole' <<<"$f3" || { echo "finding 3: the module-whole clause is not bound to proportional"; return 1; }
  grep -qF 'unless the platform has no `## Module parts`' <<<"$f3" || { echo "finding 3: the platform exception is only in ## Module parts"; return 1; }
}

@test "the regression still runs a declared module whole" {
  reg="$(section "$SKILL" "Validation's regression")"
  grep -qF 'tests inside a module are not picked' <<<"$reg" || { echo "the regression lost its unit"; return 1; }
  grep -qF '`## Module parts`' <<<"$reg" || { echo "the regression does not say parts are a phase's alone"; return 1; }
}

@test "Review sees a declared module run whole and a part's consumer missed" {
  rev="$(section "$SKILL" 'Review')"
  grep -qF 'declared module' <<<"$rev" || { echo "finding 3 does not cover a declared module run whole"; return 1; }
  grep -qF 'another part' <<<"$rev" || { echo "finding 2 does not ask the questions of the parts"; return 1; }
}

@test "the platform how-to asks for a parts section in test-frameworks" {
  grep -qF '`## Module parts`' "$ROOT/docs/building-a-platform.md" || { echo "a platform author is never told about module parts"; return 1; }
}

@test "every phased brief hands test_scopes on, and Validation's does not need it" {
  grep -qF 'const TEST_SCOPES = Array.isArray(A.test_scopes) ? A.test_scopes : []' "$ROOT/workflow-src/prelude.js" || { echo "the prelude does not read test_scopes"; return 1; }
  for p in feature bug refactor test quick; do
    n="$(grep -cF '${TEST_SCOPES_NOTE}' "$ROOT/workflows/profile-$p.js")"
    [ "$n" -ge 3 ] || { echo "profile-$p.js: TEST_SCOPES_NOTE in $n briefs, want Plan, the implementing stage and Review"; return 1; }
  done
  grep -qF 'test_scopes: TEST_SCOPES,' "$ROOT/workflows/profile-epic.js" || { echo "profile-epic.js does not forward test_scopes"; return 1; }
}

@test "Method B names test_scopes where it names the Verification line, and the contract documents it" {
  for p in feature bug refactor test quick; do
    grep -qF '`test_scopes`' "$ROOT/skills/workflow-$p/SKILL.md" || { echo "workflow-$p: no test_scopes"; return 1; }
  done
  grep -qF '`test_scopes` —' "$ROOT/skills/orchestrator/SKILL.md" || { echo "orchestrator: no field description"; return 1; }
  grep -qE '^test_scopes=' "$ROOT/skills/orchestrator/SKILL.md" || { echo "orchestrator: no Method B example line"; return 1; }
}

@test "the forecast says a declared module runs whole only at Validation" {
  grep -qF '`test_scopes`' "$ROOT/skills/run-forecast/SKILL.md" || { echo "run-forecast does not mention test_scopes"; return 1; }
}

@test "a shared process state across parts runs the module whole" {
  mp="$(section "$SKILL" 'Module parts')"
  grep -qF 'state of the whole process' <<<"$mp" || { echo "the section does not name a state of the whole process"; return 1; }
  grep -qF 'another part' <<<"$mp" || { echo "the section does not name the other part that sets it"; return 1; }
  grep -qF 'the module whole' <<<"$mp" || { echo "the section does not send such a phase to the module whole"; return 1; }
  grep -F '`cli`' <<<"$mp" | grep -qF '`i18n`' || { echo "no example row names the parts cli and i18n"; return 1; }
  grep -qF 'never `full`' <<<"$mp" || { echo "the rung label for such a phase is not fixed"; return 1; }
  f3="$(section "$SKILL" 'Review' | grep '^3\. ')"
  grep -qF 'or the line names a shared process state' <<<"$f3" || { echo "finding 3 flags a phase that follows the shared-state rule"; return 1; }
}

@test "a failure outside the phase retries its classes and leaves the module alone" {
  line="$(section "$SKILL" 'The line')"
  for t in "### A failure in a phase's check" '`### Failures outside the task`' "the phase's diff" \
           'the failed classes only' 'no second run of the module or of the parts' '`permanent`' \
           'gets no `ran:` line' 'never writes it' '`test-frameworks`'; do
    grep -qF -- "$t" <<<"$line" || { echo "## The line does not say: $t"; return 1; }
  done
}

@test "a file outside every part goes to its readers' parts when the search finds them all" {
  mp="$(section "$SKILL" 'Module parts')"
  for t in 'whose readers a usage search finds, all of them' 'opens the file by path' 'code that loads it' \
           'every use of a key the phase adds, changes or removes' 'the old text' \
           'A reader in an `always` set adds nothing' 'a checkbox of its own' \
           'names the file, its readers and how they were found' \
           'a reader outside every part' "the module's build script" 'the whole module' \
           'says nothing on finding readers' 'never the regression'; do
    grep -qF -- "$t" <<<"$mp" || { echo "## Module parts does not say: $t"; return 1; }
  done
}

@test "finding 3 and the docs know a file goes to its readers' parts" {
  f3="$(section "$SKILL" 'Review' | grep '^3\. ')"
  grep -qF 'by its folder or by its readers' <<<"$f3" || { echo "finding 3 ignores readers"; return 1; }
  ts="$(section "$ROOT/docs/configuration.md" 'TestScopes')"
  grep -qF 'the parts of its readers' <<<"$ts" || { echo "configuration.md: ## TestScopes says nothing of readers"; return 1; }
  grep -qF 'every reader of a file outside the parts' "$ROOT/docs/building-a-platform.md" \
    || { echo "building-a-platform.md: no reader search"; return 1; }
  grep -qF 're-runs a test task without rebuilding' "$ROOT/docs/building-a-platform.md" \
    || { echo "building-a-platform.md: no re-run command"; return 1; }
}

@test "a reader that is code goes by its own part, and only a build task runs as a check of its own" {
  mp="$(section "$SKILL" 'Module parts')"
  for t in 'code that loads it belongs to the part it lies in' 'a reader that is neither code nor a test' \
           'a file that configures the build'; do
    grep -qF -- "$t" <<<"$mp" || { echo "## Module parts does not say: $t"; return 1; }
  done
  ! grep -qF 'a file the build itself reads' <<<"$mp" || { echo "every resource is read by the build"; return 1; }
}

@test "a failure outside the phase has a retry without a platform command, and Validation records only what it sees" {
  line="$(section "$SKILL" 'The line')"
  for t in 'where it names none, the narrowest re-run of those classes' 'any failure it sees there by its own rules' \
           'counts as passed and is ticked'; do
    grep -qF -- "$t" <<<"$line" || { echo "## The line does not say: $t"; return 1; }
  done
}

@test "a test outside the phase can still be inside the task" {
  line="$(section "$SKILL" 'The line')"
  grep -qF 'what an earlier phase of the task changed is outside this phase but inside the task' <<<"$line" \
    || { echo "## The line does not say an earlier phase's symbols stay inside the task"; return 1; }
}

@test "a known failure inside the phase needs proof, and an unstable one leaves the phase not green" {
  line="$(section "$SKILL" 'The line')"
  for t in "An edit of the test's file by this phase makes its failure inside" \
           '`### Known failures inside the task`' 'the run where it passed' \
           'A `flaky` entry does not help inside the phase: the phase is not green' \
           'Validation judges it as inside, whatever the phase decided'; do
    grep -qF -- "$t" <<<"$line" || { echo "## The line does not say: $t"; return 1; }
  done
  ! grep -qF 'fails it even when the registry lists the test' <<<"$line" \
    || { echo "the old rule for a failure inside the phase is still there"; return 1; }
}
