#!/usr/bin/env bats
# changed: sweep conventions skills
# A failure outside the task that the owner has accepted lives in one registry per project, so the
# next task does not ask again. The convention holds its form; only the orchestrator writes it, and
# only with the owner's consent.

load "$(dirname "$BATS_TEST_FILENAME")/../helpers/orchestrator-text"

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  CONV="$ROOT/conventions/known-failures.md"
}

@test "the convention holds the registry's columns, kinds and Removed section" {
  [ -f "$CONV" ] || { echo "no conventions/known-failures.md"; return 1; }
  grep -qxF '| ID | Repository | Module | Tests | Kind | Cause | Passes where | Accepted | Remove when |' "$CONV" \
    || { echo "the registry header changed"; return 1; }
  for t in '`permanent`' '`flaky`' '`KF-<N>`' '## Removed' 'never reused' '`known_failures`' '`- Known failures:' '<tasks_root>/KnownFailures.md' 'A missing registry is an empty one'; do
    grep -qF -- "$t" "$CONV" || { echo "the convention lost: $t"; return 1; }
  done
}

@test "only the orchestrator writes the registry, with the owner's consent, in manual" {
  for t in 'Only the orchestrator writes the registry' "owner's consent" '`manual`' 'a commit of its own' '`auto`' '`known_failures_cleared`'; do
    grep -qF -- "$t" "$CONV" || { echo "the convention lost: $t"; return 1; }
  done
  grep -qF 'conventions/known-failures.md' "$ROOT/skills/phase-verification/SKILL.md" \
    || { echo "phase-verification does not point at the convention"; return 1; }
}

# The gate's own paragraph in the orchestrator, from its bold title to the next bold paragraph.
outside_gate() {
  awk '/^\*\*After Validation: failures outside the task\.\*\*/{f=1; print; next} f&&/^\*\*/{exit} f' \
    "$ROOT/skills/orchestrator/SKILL.md"
}

@test "the orchestrator offers the registry only in manual and only on consent" {
  gate="$(outside_gate)"
  [ -n "$gate" ] || { echo "no **After Validation: failures outside the task.** paragraph"; return 1; }
  for key in known_failures_outside known_failures_add_flaky known_failures_add_permanent known_failures_cleared; do
    grep -qF -- "\`$key\`" <<<"$gate" || { echo "the gate does not name $key"; return 1; }
    for l in en ru; do
      grep -qx "## $key" "$ROOT/skills/orchestrator/locales/$l.md" || { echo "$l.md has no $key"; return 1; }
    done
  done
  for l in en ru; do
    awk '/^## known_failures_outside$/{f=1;next} f&&/^## /{exit} f' "$ROOT/skills/orchestrator/locales/$l.md" \
      | grep -qF '{list}' || { echo "$l.md: known_failures_outside has no {list}"; return 1; }
    awk '/^## known_failures_cleared$/{f=1;next} f&&/^## /{exit} f' "$ROOT/skills/orchestrator/locales/$l.md" \
      | grep -qF '{ids}' || { echo "$l.md: known_failures_cleared has no {ids}"; return 1; }
  done
  for t in '`PASSED_WITH_FLAKES`' '`FAILED`' '`outside_failures`' '`known_failures_cleared`' 'conventions/known-failures.md' \
    'consent' 'Questions.md' 'a commit of its own' '## Removed' 'Method B' 'In `auto` the registry does not change'; do
    grep -qF -- "$t" <<<"$gate" || { echo "the gate does not say: $t"; return 1; }
  done
}

@test "an epic with a step that passed with flakes goes to Acceptance" {
  rule="$(orchestrator_text | grep -F '**EPIC after its steps.**')"
  grep -qF 'PASSED_WITH_FLAKES' <<<"$rule" || { echo "State Detection item 4 does not read PASSED_WITH_FLAKES as passed"; return 1; }
  walk="$(grep -F 'with a `validation_status` other than' "$ROOT/skills/workflow-epic/SKILL.md")"
  grep -qF 'PASSED_WITH_FLAKES' <<<"$walk" || { echo "the epic walk stops on a step that passed with flakes"; return 1; }
  grep -qF '[VALIDATION_STATUS] = PASSED_WITH_FLAKES' "$ROOT/skills/workflow-epic/SKILL.md" \
    || { echo "Acceptance does not take a PASSED_WITH_FLAKES Validation.md as already passed"; return 1; }
}

@test "every workflow skill names four Validation statuses" {
  for p in feature bug refactor test quick epic; do
    f="$ROOT/skills/workflow-$p/SKILL.md"
    grep -qF 'PASSED | PASSED_WITH_FLAKES | FAILED | FLAKY' "$f" || { echo "workflow-$p: no four-value status line"; return 1; }
  done
}

@test "a Method B Validation reads the registry and carries runs as Method A does" {
  for p in feature bug refactor test quick; do
    f="$ROOT/skills/workflow-$p/SKILL.md"
    for t in '`known_failures`' '### Failures outside the task' '## Outside the task' '`outside_failures`' \
      '`known_failures_cleared`' '`carried <sha> (phase <N>)`' '`carried <sha> (validation)`' 'evidence.sh keep'; do
      grep -qF -- "$t" "$f" || { echo "workflow-$p does not say: $t"; return 1; }
    done
  done
}

@test "the configuration doc names the fourth status and how an entry comes and goes" {
  doc="$ROOT/docs/configuration.md"
  for t in '`PASSED_WITH_FLAKES`' "owner's word" '`manual`' '## Removed' 'Questions.md'; do
    grep -qF -- "$t" "$doc" || { echo "docs/configuration.md does not say: $t"; return 1; }
  done
}

@test "the registry offers print only what is new, ask a removal on its own and never duplicate an entry" {
  gate="$(outside_gate)"
  for t in "whose outcome is \`flaky\` or \`red\`" "Items whose outcome is \`known\` are not printed" \
    'a question of its own' '`known_failures_remove`' '`known_failures_keep`' 'two answers, never one' \
    'replaces it — the `flaky` entry moves to `## Removed`' 'no two entries match the same repository, module and test' \
    '`Remove when` from `Validation.md` where it names' 'else `—`'; do
    grep -qF -- "$t" <<<"$gate" || { echo "the gate does not say: $t"; return 1; }
  done
  for key in known_failures_remove known_failures_keep; do
    for l in en ru; do
      grep -qx "## $key" "$ROOT/skills/orchestrator/locales/$l.md" || { echo "$l.md has no $key"; return 1; }
    done
  done
  for t in 'replaces it: the `flaky` entry moves to `## Removed`' 'no two' 'else `—`' 'a question of'; do
    grep -qF -- "$t" "$CONV" || { echo "the convention lost: $t"; return 1; }
  done
}

@test "a null rerun runs what no carried run covers, wherever the contract is described" {
  for f in skills/orchestrator/SKILL.md conventions/task-ranges.md conventions/stage-dispatch.md; do
    grep -qF 'no carried run covers' "$ROOT/$f" || { echo "$f does not say a null rerun keeps carried runs"; return 1; }
    ! grep -qE 'null means the whole set|runs the whole set' "$ROOT/$f" || { echo "$f still says the whole set"; return 1; }
  done
}

@test "a Method B Validation prompt names the registry as the Method A brief words it" {
  conv="$ROOT/conventions/stage-dispatch.md"
  for t in '`known_failures`' "The project's known failures registry is <path>; a missing file is an empty registry." \
    'The project keeps no known failures registry.'; do
    grep -qF -- "$t" "$conv" || { echo "stage-dispatch.md does not say: $t"; return 1; }
  done
  pre="$ROOT/workflow-src/prelude.js"
  grep -qF "The project's known failures registry is \${KNOWN_FAILURES}; a missing file is an empty registry." "$pre" \
    || { echo "the Method A brief no longer words the registry this way"; return 1; }
  grep -qF "'The project keeps no known failures registry.'" "$pre" || { echo "the Method A brief lost the empty wording"; return 1; }
}

@test "the registry's example row is a neutral one" {
  grep -qF '| KF-1 | Packages/Core | Core | HostedViewTests | permanent | needs an app host; Message: `the host app has no window` | under the app host, 0 failures |' "$CONV" \
    || { echo "the example row changed"; return 1; }
}

@test "known_failures defaults under the configured root" {
  P="$BATS_TEST_TMPDIR/p"
  mkdir -p "$P/Work/tasks/ACTIVE/001-a-a"
  : >"$P/Work/tasks/ACTIVE/001-a-a/Task.md"
  printf '## Paths\n\n- Tasks: /Work/tasks\n' >"$P/SPINE.md"
  run env SPINE_PLUGIN_REGISTRY="$BATS_TEST_TMPDIR/none.json" "$ROOT/scripts/resolve-settings.sh" json "$P/Work/tasks/ACTIVE/001-a-a"
  [ "$status" -eq 0 ]
  [ "$(python3 -c 'import json,sys; print(json.load(sys.stdin)["known_failures"])' <<<"$output")" = "$P/Work/tasks/KnownFailures.md" ]
}

@test "the phase brief names the registry, and a Method B code stage's prompt does too" {
  pre="$ROOT/workflow-src/prelude.js"
  grep -qF 'const KNOWN_FAILURES_NOTE' "$pre" || { echo "no shared registry note"; return 1; }
  grep -qF '${KNOWN_FAILURES_NOTE} Never write the registry.' "$pre" || { echo "the phase brief does not name the registry"; return 1; }
  grep -qF "A code stage's prompt also names the task's \`known_failures\` registry" "$ROOT/conventions/stage-dispatch.md" \
    || { echo "stage-dispatch.md: a code stage's prompt does not name the registry"; return 1; }
}

# ### Known failures inside the task of phase-verification, up to the next heading.
inside_rule() {
  awk '/^### Known failures inside the task$/{f=1;next} f&&/^##/{exit} f' "$ROOT/skills/phase-verification/SKILL.md"
}

says() { # $1 = text, the rest = strings it must hold
  local text="$1" t; shift
  [ -n "$text" ] || { echo "the text is empty"; return 1; }
  for t in "$@"; do grep -qF -- "$t" <<<"$text" || { echo "the text does not say: $t"; return 1; }; done
}

@test "a registry failure inside the task is judged by proof or by the owner" {
  rule="$(inside_rule)"
  grep -E '^\| `permanent`' <<<"$rule" | grep -qF '| `known` |' || { echo "no permanent row giving known"; return 1; }
  grep -E '^\| `flaky`, no consent, the retry green' <<<"$rule" | grep -qF '| `FAILED` | `ask` |' || { echo "no flaky row giving ask"; return 1; }
  grep -E "^\\| \`flaky\`, the owner's consent" <<<"$rule" | grep -qF '| `accepted` |' || { echo "no row giving accepted"; return 1; }
  grep -qE '^\| everything else.*\| `FAILED` \| — \|$' <<<"$rule" || { echo "no row for everything else"; return 1; }
  [ "$(grep -c '^|' <<<"$rule")" -eq 6 ] || { echo "the table is not a header, a rule and four rows"; return 1; }
  # It stands right after the outside rule.
  next="$(awk '/^### Failures outside the task$/{f=1;next} f&&/^##/{print;exit}' "$ROOT/skills/phase-verification/SKILL.md")"
  [ "$next" = '### Known failures inside the task' ] || { echo "after the outside rule stands: $next"; return 1; }
  ! grep -qF 'even when the test is in the registry' "$ROOT/skills/phase-verification/SKILL.md" || { echo "the old cell is still there"; return 1; }
}

@test "an entry applies inside the task only by its message, and its proof is one run on the same commit" {
  says "$(inside_rule)" '`Message:`' 'An entry with no quoted message does not apply inside the task' \
    'every one of them when the test failed with several' 'whitespace in either compares as one space' 'the same commit' 'the failed classes only' '`Passes where`' \
    'the place is not named' 'no command for it was found' 'the run did not happen or skipped a failed test' 'any test in it is red' \
    'the run that failed was already in that place' 'The reason is written'
}

@test "a consent covers only its own message, and a way to run covers the whole module" {
  says "$(inside_rule)" '`validation_accepted`' 'only when repository, module, test and message all match' \
    'with another message is an ordinary failure' 'runs only that way, whole' '`## Scope`' \
    '`rerun_with`' 'the whole module' 'a way that skips tests is never offered' \
    'nor is the way that has just failed' 'a way that could not be run leaves `FAILED`'
}

@test "repeatable needs a consent for every cause of FAILED" {
  line="$(inside_rule | grep -F '`repeatable`')"
  says "$line" 'covers every cause of `FAILED`' 'failed build' 'a replay that did not pass' \
    'a `red` failure outside the task' 'an ordinary failure inside in any other module' 'each make it `false`'
}

@test "an entry no longer fails only by an ordinary run" {
  for f in skills/phase-verification/SKILL.md conventions/known-failures.md skills/task-documents/SKILL.md; do
    tr '\n' ' ' <"$ROOT/$f" | grep -E 'ordinary run.{0,250}no longer fails|no longer fails.{0,200}ordinary run' >/dev/null \
      || { echo "$f: no longer fails is not tied to an ordinary run"; return 1; }
  done
}

@test "a green row allows an accepted failure, and a module with an ask runs again" {
  sec="$(awk "/^## Validation's regression\$/{f=1;next} f&&/^##/{exit} f" "$ROOT/skills/phase-verification/SKILL.md")"
  says "$sec" '`known` or `accepted`' 'a module with a `red`, an `ask` or any other inside failure is red'
}

@test "the convention asks for the message and says what the proof reads" {
  says "$(tr '\n' ' ' <"$CONV")" 'always writes' '`Message:`' 'no address, path or time' 'no `|` or backtick' \
    '`### Known failures inside the task`' 'does not apply inside the task'
}

@test "task-documents holds the form of a known failure inside the task and of another way to run" {
  doc="$(awk '/^## Validation\.md$/{f=1;next} f&&/^## /{exit} f' "$ROOT/skills/task-documents/SKILL.md")"
  says "$doc" '`## Known inside the task`' '`| Repository | Module | Test | Outcome | Entry | Message | Where it passed |`' \
    '`**Rerun with:** <repository> <module> — <how> — <why>`' '`## Verdict`' '`known`, `ask` or `accepted`' '`[FAILED_COMMIT]`'
}

@test "an agreed way that could not be run is written down, and no repeat is offered over it" {
  t='`**Could not run:** <repository> <module> — <how> — <why>`'
  says "$(awk '/^### Known failures inside the task$/{f=1;next} f&&/^#/{exit} f' "$ROOT/skills/phase-verification/SKILL.md")" \
    "$t" '`## Verdict`' 'An agreed way that could not be run, a failed build' 'nor is the way that has just failed or could not be run'
  says "$(awk '/^## Validation\.md$/{f=1;next} f&&/^## /{exit} f' "$ROOT/skills/task-documents/SKILL.md")" "$t"
}

# A stage's bullet of a workflow skill with its continuation lines, up to the next bullet or heading.
stage_bullet() { # $1 = stage, $2 = file
  awk -v h="- **$1**" 'index($0, h)==1{f=1;print;next} /^(- \*\*|#)/{f=0} f' "$2"
}

@test "a Method B run carries the consent, the three fields and Review's check" {
  for p in feature bug refactor test quick; do
    f="$ROOT/skills/workflow-$p/SKILL.md"
    says "$(awk '/^## 1\. Input Contract$/{f=1;next} f&&/^## /{exit} f' "$f")" '- `validation_accepted` — ' \
      '`conventions/stage-dispatch.md` → Validation the owner agreed to' 'and no other stage' || { echo "workflow-$p: Input Contract"; return 1; }
    says "$(stage_bullet Validation "$f")" '### Known failures inside the task' '## Known inside the task' '`known_inside`' \
      '`rerun_with`' '`repeatable`' '`tips --kind failed`' 'any other FAILED' || { echo "workflow-$p: Validation"; return 1; }
    says "$(stage_bullet Review "$f")" 'Each row of `## Known inside the task`' 'the cause of the instability' \
      'is there and green' 'a module ran in a way the owner agreed to' 'one it explains is a Major finding' \
      || { echo "workflow-$p: Review"; return 1; }
    says "$(awk '/^## 5\. Output Contract/{f=1;next} f&&/^## [0-9]/{exit} f' "$f")" \
      'known_inside: [{repository, module, test, entry, outcome: known | ask | accepted, message}] | absent,' \
      'rerun_with: {repository, module, how, why} | null,' 'repeatable: true | false,' || { echo "workflow-$p: Output Contract"; return 1; }
  done
}

@test "the closing block of the convention names the failed marker" {
  awk '/^## Closing block$/{f=1;next} f&&/^## /{exit} f' "$ROOT/conventions/stage-dispatch.md" | grep -qF '`[FAILED_COMMIT]`' \
    || { echo "stage-dispatch.md: no [FAILED_COMMIT] in the closing block"; return 1; }
}
