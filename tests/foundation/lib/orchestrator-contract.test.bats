#!/usr/bin/env bats
# changed: sweep conventions
# The role vocabulary is declared in three places that must agree: the lint that
# validates a platform's manifest, the `agents=` map the orchestrator hands to
# every executor, and the contract doc a third party writes a platform from.
# Drift between them resolves a stage to nothing at dispatch time, which is far
# from where the typo lives.

unescape() { python3 -c 'import sys; print(sys.argv[1].encode("ascii").decode("unicode_escape"))' "$1"; }

load "$(dirname "$BATS_TEST_FILENAME")/../helpers/orchestrator-text"

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  SKILL="$ROOT/skills/orchestrator/SKILL.md"
  LINT="$ROOT/scripts/lint-manifest.sh"
  CONTRACT="$ROOT/conventions/platform-contract.md"
  VOCABULARY="$(sed -n 's/^ROLES="\(.*\)"$/\1/p' "$LINT")"
  AGENT_KEYS="$(grep -m1 '^agents={' "$SKILL" \
    | sed 's/^agents={//; s/}$//' | tr ',' '\n' | sed 's/:.*//' | tr -d ' ' | tr '\n' ' ')"
  AGENT_KEYS="${AGENT_KEYS% }"
}

# A section's body, heading excluded, up to the next H2. $2 carries its own "## ".
section() {
  awk -v h="$2" '$0==h{f=1;next} f&&/^## /{exit} f' "$1"
}

@test "the outbound contract's agents map covers exactly the core role vocabulary" {
  [ -n "$VOCABULARY" ]
  [ "$(tr ' ' '\n' <<<"$AGENT_KEYS" | sort | tr '\n' ' ')" \
    = "$(tr ' ' '\n' <<<"$VOCABULARY" | sort | tr '\n' ' ')" ]
}

@test "the outbound contract's agents map lists roles in vocabulary order" {
  [ "$AGENT_KEYS" = "$VOCABULARY" ]
}

@test "the platform contract names every core role" {
  for role in $VOCABULARY; do
    grep -qw "$role" "$CONTRACT" || {
      echo "role missing from conventions/platform-contract.md: $role"
      return 1
    }
  done
}

@test "the outbound contract carries known_failures, a path to the project's registry" {
  grep -qxF 'known_failures=/Users/<user>/App/Work/tasks/KnownFailures.md' "$SKILL" \
    || { echo "no filled known_failures= line in the contract block"; return 1; }
  para="$(awk '/^`known_failures` —/{f=1} f{print} f&&/^$/{exit}' "$SKILL")"
  [ -n "$para" ] || { echo "no \`known_failures\` paragraph in the Outbound Contract"; return 1; }
  for token in 'conventions/known-failures.md' 'resolve-settings.sh json' 'does not exist is an empty registry'; do
    grep -qF -- "$token" <<<"$para" || { echo "the known_failures paragraph does not say $token"; return 1; }
  done
}

@test "tasks_root is a documented contract field" {
  grep -qxF 'tasks_root=/Users/<user>/App/Work/tasks' "$SKILL" \
    || { echo "no filled tasks_root= line in the contract block"; return 1; }
  para="$(awk '/^`tasks_root` —/{f=1} f{print} f&&/^$/{exit}' "$SKILL")"
  [ -n "$para" ] || { echo "no \`tasks_root\` paragraph in the Outbound Contract"; return 1; }
  for token in 'resolve-settings.sh json' 'Method A passes it as a JSON string' 'Method B' 'Required' '- Tasks:'; do
    grep -qF -- "$token" <<<"$para" || { echo "the tasks_root paragraph does not say $token"; return 1; }
  done
  # it follows known_failures, in the field list and in the example block
  [ "$(grep -n '^`known_failures` —' "$SKILL" | cut -d: -f1)" -lt "$(grep -n '^`tasks_root` —' "$SKILL" | cut -d: -f1)" ]
  [ "$(grep -n '^known_failures=' "$SKILL" | cut -d: -f1)" -lt "$(grep -n '^tasks_root=' "$SKILL" | cut -d: -f1)" ]
}

@test "the contract's task_dir example sits under the task root it names" {
  grep -qxF 'task_dir=/Users/<user>/App/Work/tasks/ACTIVE/001-feature-search' "$SKILL" \
    || { echo "task_dir example does not sit under tasks_root"; return 1; }
}

@test "the outbound contract carries scale, and its example line is filled" {
  grep -qxF 'scale=lite|full' "$SKILL" || {
    echo "no filled scale= line in the Outbound Contract block"; return 1
  }
}

@test "the scale field documents the whole resolution chain" {
  para="$(awk '/^`scale` —/{f=1} f{print} f&&/^$/{exit}' "$SKILL")"
  [ -n "$para" ] || { echo "no \`scale\` paragraph in the Outbound Contract"; return 1; }
  for token in '[SCALE]' 'the project config'"'"'s `[SCALE]` → `full`' '`full`'; do
    case "$para" in
      *"$token"*) ;;
      *) echo "the scale chain does not name $token"; return 1 ;;
    esac
  done
}

@test "the ratchet writes back, refuses to lower, and honours an author's full" {
  grep -q 'scale_escalation' "$SKILL" || { echo "no scale_escalation return field"; return 1; }
  grep -qF '`[SCALE] = [full]`' "$SKILL" || { echo "no write-back into Task.md"; return 1; }
  grep -qi 'never lowered' "$SKILL" || { echo "the one-way rule is not stated"; return 1; }
}

@test "the orchestrator documents the driver pre-flight and both its keys" {
  SK="$ROOT/skills/orchestrator/SKILL.md"
  grep -q 'warn_driver_plugin_missing' "$SK" || { echo "key not referenced from the body"; return 1; }
  grep -q 'warn_driver_server_missing' "$SK" || { echo "key not referenced from the body"; return 1; }
  # The check must be conditional, or every run pays for a manifest it will not use.
  # Scoped to the Routing window on purpose: SKILL.md already names drive_app around
  # line 366, explaining why walkthrough travels in the contract and it does not. An
  # unscoped grep is therefore green before this task's edit and tests nothing.
  routing="$(awk '/^## Routing$/{r=1;next} /^## State Detection$/{r=0} r' "$SK")"
  grep -q 'drive_app' <<<"$routing" \
    || { echo "the pre-flight does not name its gate inside ## Routing"; return 1; }
}

@test "the driver does not travel in the Outbound Contract" {
  # D-10 of the spec, as a guard: core holds the driver's name to warn about it and
  # for nothing else. The moment it rides the contract, a workflow script starts
  # gating on it, and core owns a decision that belongs to whoever drives. drive_app
  # is absent for the same reason and stays the reference for this shape.
  SK="$ROOT/skills/orchestrator/SKILL.md"
  contract="$(awk '/^## Outbound Contract$/{c=1;next} /^## Dispatch$/{c=0} c' "$SK")"
  ! grep -qE '\bdriver\b' <<<"$contract" \
    || { echo "the Outbound Contract names the driver; it must not"; return 1; }
}

@test "the pre-flight takes the driver from the resolver, not by parsing the config itself" {
  # The other half of the guard above: the contract must not name the driver, and the
  # pre-flight must not walk Task.md / the project config on its own to find it —
  # both would duplicate what Resolution step 3's resolve-settings.sh call already read.
  SK="$ROOT/skills/orchestrator/SKILL.md"
  preflight="$(awk '/Driver pre-flight\./{r=1} /^## State Detection$/{r=0} r' "$SK")"
  grep -qF 'resolve-settings.sh' <<<"$preflight" \
    || { echo "the pre-flight does not say it reads the resolver's driver field"; return 1; }
  ! grep -qF 'Task.md [DRIVER]' <<<"$preflight" \
    || { echo "the pre-flight still walks Task.md [DRIVER] itself"; return 1; }
  ! grep -qE "(CLAUDE-spine-toolkit\.md|SPINE\.md|project config'?s?) \\[DRIVER\\]" <<<"$preflight" \
    || { echo "the pre-flight still reads the project config itself"; return 1; }
}

@test "both driver warning keys exist in both locales with parity" {
  for lang in en ru; do
    L="$ROOT/skills/orchestrator/locales/$lang.md"
    for key in warn_driver_plugin_missing warn_driver_server_missing; do
      grep -q "^## $key\$" "$L" || { echo "$key missing from $lang.md"; return 1; }
    done
  done
}

@test "the pre-flight tries every declared namespace" {
  SK="$ROOT/skills/orchestrator/SKILL.md"
  # Scoped to the Driver pre-flight bullet, not the whole ## Routing section: "every"
  # and "first" both occur elsewhere in Routing already, which would make this pass
  # vacuously even if the pre-flight sentence itself never mentioned trying more than
  # one name. Word-bounded too — "reaches" contains "each".
  preflight="$(awk '/Driver pre-flight\./{r=1} /^## State Detection$/{r=0} r' "$SK")"
  grep -qiE '\beach\b|\bevery\b|first .* present' <<<"$preflight" \
    || { echo "the pre-flight does not say it tries more than one name"; return 1; }
}

@test "the server-missing string names the prefixes tried, plural" {
  for lang in en ru; do
    L="$ROOT/skills/orchestrator/locales/$lang.md"
    body="$(awk '/^## warn_driver_server_missing$/{p=1;next} /^## /{p=0} p' "$L")"
    grep -q '{namespaces}' <<<"$body" \
      || { echo "$lang.md still substitutes a single {namespace}"; return 1; }
  done
}

@test "the outbound contract carries the three-value walkthrough, filled" {
  grep -qxF 'walkthrough=brief|deep|off' "$SKILL" || {
    echo "no filled three-value walkthrough= line in the Outbound Contract block"; return 1
  }
}

@test "the walkthrough field documents the whole resolution chain" {
  para="$(awk '/^`walkthrough` —/{f=1} f{print} f&&/^$/{exit}' "$SKILL")"
  [ -n "$para" ] || { echo "no \`walkthrough\` paragraph in the Outbound Contract"; return 1; }
  for token in '[WALKTHROUGH]' 'the project config' '`deep`' '`brief`' '`off`'; do
    grep -qF "$token" <<<"$para" \
      || { echo "the walkthrough paragraph never mentions $token"; return 1; }
  done
  # Tokens alone leave the chain unpinned: `deep` occurs four times in this
  # paragraph, so each link is asserted in place rather than by presence.
  grep -qF '`off` when `scale` is `lite`' <<<"$para" \
    || { echo "the paragraph's own chain omits the lite step"; return 1; }
  grep -qF "the project config's \`[WALKTHROUGH]\` → \`deep\`" <<<"$para" \
    || { echo "the paragraph's chain does not end at the deep default"; return 1; }
  grep -qF 'Always filled' <<<"$para" \
    || { echo "the paragraph never says the field can be read unconditionally"; return 1; }
  grep -qF 'pre-depth value' <<<"$para" \
    || { echo "the paragraph does not say how a legacy on resolves"; return 1; }
  # The chain continues past a value it cannot use (conventions/task-settings.md), so a paragraph
  # promising `deep` is false for the one case it exists to describe: a project whose config says
  # `brief` under a task file with a typo.
  grep -qF 'Any other value is reported and skipped, and the chain carries on past it' <<<"$para" \
    || { echo "nothing says an unrecognised value falls through to the next source"; return 1; }
  grep -qF 'only a chain that names no usable value anywhere lands on `deep`' <<<"$para" \
    || { echo "the paragraph does not say when deep is actually what lands"; return 1; }
  ! grep -qF 'Any other value resolves to `deep`' <<<"$para" \
    || { echo "the old promise survives beside the new one"; return 1; }
}

@test "scale still moves the walkthrough default, and to deep" {
  grep -qF "\`off\` when \`scale\` is \`lite\` → the project config's \`[WALKTHROUGH]\` → \`deep\`" "$SKILL" \
    || { echo "the scale-to-walkthrough chain still ends at the old default"; return 1; }
}

@test "the unrecognised-value announcement names a key both locales carry" {
  para="$(awk '/^`walkthrough` —/{f=1} f{print} f&&/^$/{exit}' "$SKILL")"
  grep -qF 'warn_walkthrough_unrecognised' <<<"$para" \
    || { echo "the paragraph asks for an announcement but names no locale key"; return 1; }
  for lang in en ru; do
    L="$ROOT/skills/orchestrator/locales/$lang.md"
    body="$(awk '/^## warn_walkthrough_unrecognised$/{p=1;next} /^## /{p=0} p' "$L")"
    grep -q '{value}' <<<"$body" \
      || { echo "$lang.md has no warn_walkthrough_unrecognised string substituting {value}"; return 1; }
    # Named twice: once as the source that decides after the skipped value, once as where to fix
    # it. A string that names it only as the place to fix is one still claiming a depth of its own.
    # Counted rather than grepped, both locales being one paragraph on one line.
    n="$(grep -oF -- '[WALKTHROUGH]' <<<"$body" | wc -l | tr -d ' ')"
    [ "$n" -ge 2 ] \
      || { echo "$lang.md: the announcement never names what decides after the value is skipped"; return 1; }
  done
  ! grep -qF 'so this run writes the `deep` one' "$ROOT/skills/orchestrator/locales/en.md" \
    || { echo "en.md still promises a depth the chain may not land on"; return 1; }
}

@test "the pre-depth substitution is announced from the one place that sees it" {
  # The writing agent is handed a depth, never the raw value; the orchestrator is
  # the only component that can say a substitution happened at all.
  para="$(awk '/^`walkthrough` —/{f=1} f{print} f&&/^$/{exit}' "$SKILL")"
  grep -qF 'warn_walkthrough_pre_depth' <<<"$para" \
    || { echo "nothing announces the pre-depth substitution, so it happens silently"; return 1; }
  for lang in en ru; do
    L="$ROOT/skills/orchestrator/locales/$lang.md"
    body="$(awk '/^## warn_walkthrough_pre_depth$/{p=1;next} /^## /{p=0} p' "$L")"
    [ -n "${body//[[:space:]]/}" ] \
      || { echo "$lang.md carries no warn_walkthrough_pre_depth string"; return 1; }
    for token in '`on`' '`deep`' '`brief`'; do
      grep -qF "$token" <<<"$body" \
        || { echo "$lang.md: the announcement does not name $token"; return 1; }
    done
  done
}

@test "the outbound contract carries words_per_sentence as an integer" {
  grep -qxF 'words_per_sentence=30' "$SKILL" || { echo "no words_per_sentence=30 line in the Outbound Contract block"; return 1; }
  ! grep -q '^budgets=' "$SKILL" || { echo "the contract block still carries a budgets map"; return 1; }
  grep -qF 'The three map-valued fields (`agents`, `models`, `effort`)' "$SKILL" \
    || { echo "the encoding rule does not name the three map-valued fields"; return 1; }
}

@test "the words_per_sentence field comes from the resolver call of step 3" {
  para="$(awk '/^`words_per_sentence` —/{f=1} f{print} f&&/^$/{exit}' "$SKILL")"
  [ -n "$para" ] || { echo "no \`words_per_sentence\` paragraph in the Outbound Contract"; return 1; }
  for token in 'resolve-settings.sh json' '[BUDGETS]' 'warn_budget_unrecognised' 'warn_budget_retired' 'Always filled' '--set budgets.words-per-sentence'; do
    grep -qF -- "$token" <<<"$para" || { echo "the words_per_sentence paragraph does not name $token"; return 1; }
  done
  ! grep -qF 'lint-artifact-budget' <<<"$para" || { echo "the paragraph still names the old script"; return 1; }
}

@test "the step anchors run after an epic's Plan, at any scale" {
  para="$(awk '/^\*\*Step anchors\.\*\*/{f=1} f&&/^\*\*Artifact language/{exit} f' "$SKILL"
          awk '/^\*\*Step anchors: /{f=1} f&&/^\*\*Artifact language/{exit} f' "$ROOT/skills/orchestrator/references/epic.md")"
  [ -n "$para" ] || { echo "no Step anchors paragraph"; return 1; }
  for token in 'lint-step-anchors.sh' 'at any scale' '`task_doc_anchor_missing`' '**once**'; do
    grep -qF -- "$token" <<<"$para" || { echo "the Step anchors paragraphs do not name $token"; return 1; }
  done
  ! grep -qE 'budget_over_limit|ceiling|--task-docs' <<<"$para" || { echo "the Step anchors paragraphs still name a ceiling"; return 1; }
  ! grep -qE '^\*\*Artifact budget|budget_over_limit|lint-artifact-budget' "$SKILL" "$ROOT/skills/orchestrator/references/epic.md" \
    || { echo "the artifact budget is still in the orchestrator"; return 1; }
}

@test "the artifact language check names its own boundary and the path after a REVIEW move" {
  lang="$(awk '/^\*\*Artifact language\.\*\*/{f=1} f&&/^On exit 1/{exit} f' "$SKILL")"
  for token in '`stage_done_prompt`' '`auto` Method A range' '`moved-to-done`' '<tasks_root>/DONE/<folder>'; do
    grep -qF -- "$token" <<<"$lang" || { echo "the Artifact language paragraph does not name $token"; return 1; }
  done
  ! grep -qF 'budget' <<<"$lang" || { echo "the language check still leans on the budget"; return 1; }
  ! grep -qF "artifact budget's boundaries" "$SKILL" "$ROOT/conventions/artifact-language.md" || { echo "a text still names the budget's boundaries"; return 1; }
}

@test "an epic's auto Method A range stops at Plan so its step anchors are checked before they run" {
  para="$(awk '/^\*\*Step anchors: an EPIC range in `auto`\.\*\*/{f=1} f&&/^$/{exit} f' "$ROOT/skills/orchestrator/references/epic.md")"
  grep -qF 'end_stage=Plan' <<<"$para" || { echo "an epic's range runs Execute before its steps are checked"; return 1; }
  grep -qF 'stage_scope=forward' <<<"$para" || { echo "the second call's scope is not pinned to forward"; return 1; }
  grep -qF 'lint-step-anchors.sh' <<<"$para" || { echo "the split does not name the anchor check"; return 1; }
}

@test "the budget warnings exist in both locales, and the over-limit key is gone" {
  for l in en ru; do
    f="$ROOT/skills/orchestrator/locales/$l.md"
    for key in task_doc_anchor_missing warn_budget_unrecognised warn_budget_retired; do
      grep -qx "## $key" "$f" || { echo "$l.md has no $key"; return 1; }
    done
    ! grep -qx '## budget_over_limit' "$f" || { echo "$l.md keeps budget_over_limit"; return 1; }
    body="$(awk '/^## warn_budget_unrecognised$/{f=1;next} f&&/^## /{exit} f' "$f")"
    grep -qF '`words-per-sentence`' <<<"$body" || { echo "$l.md: warn_budget_unrecognised does not name words-per-sentence"; return 1; }
    ! grep -qF '`Plan.md`' <<<"$body" || { echo "$l.md: warn_budget_unrecognised still lists a ceiling as a key"; return 1; }
    grep -qF '{line}' <<<"$(awk '/^## warn_budget_retired$/{f=1;next} f&&/^## /{exit} f' "$f")" || { echo "$l.md: warn_budget_retired has no {line}"; return 1; }
  done
  grep -qF '| `is a line ceiling, no longer read; delete the entry` | `[BUDGETS]`' "$SKILL" || { echo "the warning table has no retired row"; return 1; }
}

@test "every language key exists in both locales" {
  for key in lang_mismatch lang_mismatch_persists lang_mismatch_unowned lang_readers_disagree; do
    for l in en ru; do
      grep -qx "## $key" "$ROOT/skills/orchestrator/locales/$l.md" || { echo "$l.md has no $key"; return 1; }
    done
  done
}

@test "the walkthrough is measured at the same boundaries and the file goes back once" {
  para="$(awk '/^\*\*Walkthrough integrity\.\*\*/{f=1;print;next} f&&/^\*\*/{exit} f' "$SKILL")"
  [ -n "$para" ] || { echo "no Walkthrough integrity paragraph in the orchestrator"; return 1; }
  for token in '<core root>/scripts/lint-walkthrough.sh' '`walkthrough_lint_finding` (`{line}`)' '`walkthrough_lint_persists` (`{line}`)' \
               '**once**' 'kind `walkthrough`' '`task-walkthrough` → `## Refreshing`' 'to the lines named' 'Exit 2 is reported' \
               'every folder the language check measures' 'is not sent again' 'the walkthrough goes first'; do
    grep -qF -- "$token" <<<"$para" || { echo "the Walkthrough integrity paragraph does not name $token"; return 1; }
  done
  lang_at="$(grep -n '^\*\*Artifact language\.\*\*' "$SKILL" | cut -d: -f1)"
  here_at="$(grep -n '^\*\*Walkthrough integrity\.\*\*' "$SKILL" | cut -d: -f1)"
  [ "$here_at" -gt "$lang_at" ] || { echo "the paragraph does not follow Artifact language"; return 1; }
  for l in en ru; do
    for key in walkthrough_lint_finding walkthrough_lint_persists; do
      grep -qx "## $key" "$ROOT/skills/orchestrator/locales/$l.md" || { echo "$l.md has no $key"; return 1; }
    done
    if grep -q '^## walkthrough_unreachable_' "$ROOT/skills/orchestrator/locales/$l.md"; then echo "$l.md keeps a key nothing sends"; return 1; fi
  done
}

@test "the integrity pass takes the word limit from the contract's words_per_sentence, not from the folder" {
  para="$(awk '/^\*\*Walkthrough integrity\.\*\*/{f=1;print;next} f&&/^\*\*/{exit} f' "$SKILL")"
  [ -n "$para" ] || { echo "no Walkthrough integrity paragraph in the orchestrator"; return 1; }
  for token in 'with `--words-per-sentence` taken from the contract'"'"'s `words_per_sentence`' 'a `--set budgets.words-per-sentence` included'; do
    grep -qF -- "$token" <<<"$para" || { echo "the Walkthrough integrity paragraph does not say $token"; return 1; }
  done
}

@test "the integrity pass reports a style line and sends the file back only for the other classes" {
  # Style findings reach the writer once, through its own lint run; the rest goes into the report.
  para="$(awk '/^\*\*Walkthrough integrity\.\*\*/{f=1;print;next} f&&/^\*\*/{exit} f' "$SKILL")"
  [ -n "$para" ] || { echo "no Walkthrough integrity paragraph in the orchestrator"; return 1; }
  for token in '`walkthrough_lint_style` (`{line}`)' 'A `style` line never sends the file back' \
               'when a line of any other class is among them' 'name only the lines of the other classes' \
               '`walkthrough_lint_finding` (`{line}`)' '**once**' '`walkthrough_lint_persists` (`{line}`)'; do
    grep -qF -- "$token" <<<"$para" || { echo "the Walkthrough integrity paragraph does not say $token"; return 1; }
  done
  for l in en ru; do
    body="$(awk '/^## walkthrough_lint_style$/{f=1;next} f&&/^## /{exit} f' "$ROOT/skills/orchestrator/locales/$l.md")"
    [ -n "$body" ] || { echo "$l.md has no walkthrough_lint_style"; return 1; }
    grep -qF '{line}' <<<"$body" || { echo "$l.md walkthrough_lint_style does not carry {line}"; return 1; }
  done
  grep -qF 'not sent back' <<<"$(awk '/^## walkthrough_lint_style$/{f=1;next} f&&/^## /{exit} f' "$ROOT/skills/orchestrator/locales/en.md")" \
    || { echo "the en walkthrough_lint_style line does not say the file is not sent back"; return 1; }
}

@test "a subagent is told the language in words, first and last" {
  grep -qF 'at the start of the prompt and again as its last' "$SKILL" \
    || { echo "Subagent Context still hands the language over as a bare code"; return 1; }
}

@test "the outbound contract carries models and effort as filled brace maps" {
  grep -qxF 'models={light: sonnet, walkthrough: session, done: session, architect: session, developer: session, tester: session, reviewer: session, refactorer: session, validator: sonnet, security: session, diagnostics: session}' "$SKILL" \
    || { echo "no filled models= line in the Outbound Contract block"; return 1; }
  grep -qxF 'effort={walkthrough: session, done: session, architect: session, developer: session, tester: session, reviewer: session, refactorer: session, validator: session, security: session, diagnostics: session}' "$SKILL" \
    || { echo "no filled effort= line in the Outbound Contract block"; return 1; }
}

@test "models and effort are resolved by the script, not by reading the config" {
  para="$(awk '/^`models` —/{f=1} f{print} f&&/^$/{exit}' "$SKILL")"
  [ -n "$para" ] || { echo "no \`models\` paragraph in the Outbound Contract"; return 1; }
  for token in 'resolve-settings.sh' "→ the project config's \`[MODELS]\` →" '[MODELS]' '.step/' 'warn_tuning_unrecognised' 'Always filled' 'real JSON' 'Model and effort' \
              '`fast` for `light` and `validator`, `session` for every other role' '[MODEL_TIERS]'; do
    grep -qF "$token" <<<"$para" || { echo "the models paragraph does not name $token"; return 1; }
  done
  para="$(awk '/^`effort` —/{f=1} f{print} f&&/^$/{exit}' "$SKILL")"
  [ -n "$para" ] || { echo "no \`effort\` paragraph in the Outbound Contract"; return 1; }
  for token in 'resolve-settings.sh' "the project config's \`[EFFORT]\` → \`session\`" '[EFFORT]' 'Always filled' '**Dispatch**'; do
    grep -qF "$token" <<<"$para" || { echo "the effort paragraph does not name $token"; return 1; }
  done
}

@test "a Method B run announces once that effort does not travel" {
  para="$(awk '/^Under Method B, when the contract.s `effort`/{f=1} f{print} f&&/^$/{exit}' "$SKILL")"
  [ -n "$para" ] || { echo "Dispatch never says what a Method B run does with effort"; return 1; }
  grep -qF '`warn_effort_method_b`' <<<"$para" || { echo "the paragraph names no key"; return 1; }
  grep -qF '{roles}' <<<"$para" || { echo "the paragraph names no placeholder"; return 1; }
}

@test "both locales carry the two tuning keys with their placeholders" {
  for l in en ru; do
    L="$ROOT/skills/orchestrator/locales/$l.md"
    body="$(awk '/^## warn_tuning_unrecognised$/{p=1;next} /^## /{p=0} p' "$L")"
    grep -qF '{source}' <<<"$body" || { echo "$l: warn_tuning_unrecognised lacks {source}"; return 1; }
    grep -qF '{entry}' <<<"$body" || { echo "$l: warn_tuning_unrecognised lacks {entry}"; return 1; }
    grep -qF '`walkthrough`' <<<"$body" || { echo "$l: warn_tuning_unrecognised does not list the walkthrough key"; return 1; }
    grep -qF '`session`; ' <<<"$body" || { echo "$l: warn_tuning_unrecognised does not list session among model values"; return 1; }
    ! grep -qF '`platform`' <<<"$body" || { echo "$l: warn_tuning_unrecognised still lists platform"; return 1; }
    body="$(awk '/^## warn_effort_method_b$/{p=1;next} /^## /{p=0} p' "$L")"
    grep -qF '{roles}' <<<"$body" || { echo "$l: warn_effort_method_b lacks {roles}"; return 1; }
  done
}

@test "the stage metrics line is read from the stage's fold, with its tuning" {
  para="$(awk '/^and render `progress_stage_metrics`/{f=1} f{print} f&&/^$/{exit}' "$SKILL")"
  [ -n "$para" ] || { echo "no progress_stage_metrics paragraph"; return 1; }
  grep -qF '`phases[]`' <<<"$para" || { echo "the line is not read from phases[]"; return 1; }
  grep -qF '`tuningText`' <<<"$para" || { echo "the line does not fill {tuning}"; return 1; }
  grep -qF '`cacheWriteText`, `cacheReadText`' <<<"$para" || { echo "the line does not fill the cache columns"; return 1; }
  ! grep -qF 'the record in `agents[]`' <<<"$para" || { echo "the line still quotes one agent"; return 1; }
  for l in en ru; do
    grep -qxF '{tuning} · {out} out · {ctx} ctx · {cacheWrite} cache-w · {cacheRead} cache-r · {tools} tools · {elapsed}' "$ROOT/skills/orchestrator/locales/$l.md" \
      || { echo "$l: progress_stage_metrics does not carry {tuning}"; return 1; }
  done
}

# The host labels a run by meta.name alone, so a manual task's rows are identical.
@test "every Method A dispatch says which stages its /workflows row runs" {
  para="$(awk '/^\*\*The dispatch line\*\*/{f=1} f{print} f&&/^$/{exit}' "$SKILL")"
  [ -n "$para" ] || { echo "Progress reporting never ties a /workflows row to its stage"; return 1; }
  for f in '`manual`' '`<start> → <end>`' 'the new top row in `/workflows`' 'a hand-back or a retry'; do
    grep -qF -- "$f" <<<"$para" || { echo "the dispatch line lost: $f"; return 1; }
  done
}

@test "the contract carries the three validation fields" {
  block="$(section "$SKILL" '## Outbound Contract')"
  for line in 'drive_app=auto|off' 'manual_checks=auto|always' 'phase_verification=proportional|full'; do
    grep -qxF "$line" <<<"$block" || { echo "the contract does not carry '$line'"; return 1; }
  done
}

@test "a report names facts, not a template" {
  block="$(section "$SKILL" '## Progress reporting')"
  grep -qF 'a fact left out is the failure,' <<<"$block" \
    || { echo "the section does not say facts are the contract"; return 1; }
}

@test "the opening block is the hook's, and the reply neither prints nor retells it" {
  para="$(awk '/^\*\*The opening block\*\*/{f=1} /^\*\*The experiment line\*\*/{exit} f' "$SKILL")"
  [ -n "$para" ] || { echo "no opening block paragraph"; return 1; }
  for f in '`PreToolUse` hook' '`hooks/opening-block`' 'resolve-settings.sh open --contract' "the script's header" \
           'Do not print it and do not retell it' 'fill `progress` and `method_reason`' 'there is no block' \
           'At `quiet` the hook prints nothing' '`from → to`' 'each line `run-file.sh show` gives'; do
    grep -qF -- "$f" <<<"$para" || { echo "the opening block lost: $f"; return 1; }
  done
  for f in 'open <task dir> --method' '--run-file' 'in a code block' '`meta.phases[].agent`'; do
    ! grep -qF -- "$f" <<<"$para" || { echo "the reply is still told to write the block: $f"; return 1; }
  done
}

@test "both invoke paragraphs leave the opening block to the hook" {
  for m in 'Method A' 'Method B'; do
    para="$(awk -v h="**$m — invoke.**" 'index($0,h)==1{f=1} f{print} f&&/^$/{exit}' "$SKILL")"
    [ -n "$para" ] || { echo "no $m invoke paragraph"; return 1; }
    grep -qF 'shows the opening block' <<<"$para" || { echo "$m: the call does not show the block"; return 1; }
    ! grep -qF 'goes out before this call' <<<"$para" || { echo "$m: the reply still sends the block"; return 1; }
  done
}

@test "the outbound contract carries what the opening block reads" {
  c="$(section "$SKILL" '## Outbound Contract')"
  for f in 'progress=quiet|normal|live' 'method_reason=""' '`progress`, `method_reason` —' '`progress_override` included' \
           "Method A's \`method_reason\` aside"; do
    grep -qF -- "$f" <<<"$c" || { echo "outbound contract lost: $f"; return 1; }
  done
}

@test "the stage report names each of its facts" {
  para="$(awk '/^\*\*The stage report\*\*/{f=1} f{print} f&&/^$/{exit}' "$SKILL")"
  for f in 'the stage and its agent' "the artifact's path" 'one-or-two-sentence summary' 'the verdict'; do
    grep -qF -- "$f" <<<"$para" || { echo "the stage report lost: $f"; return 1; }
  done
}

@test "an auto run names its time once, at the close, and quiet moves the method to the final report" {
  para="$(awk '/^\*\*Timing\.\*\*/{f=1} f{print} f&&/^$/{exit}' "$SKILL")"
  grep -qF 'name it once, at the end' <<<"$para" || { echo "the close lost the run's time"; return 1; }
  d="$(section "$SKILL" '## Dispatch')"
  grep -qF 'state it in the final report instead' <<<"$d" || { echo "quiet no longer names the method"; return 1; }
}

@test "the outbound contract carries walkthrough_check, on, once, gist or off and never auto" {
  grep -qxF 'walkthrough_check=on|once|gist|off' "$SKILL" || { echo "no walkthrough_check= line in the contract block"; return 1; }
  para="$(awk '/^`walkthrough_check` —/{f=1} f{print} f&&/^$/{exit}' "$SKILL")"
  [ -n "$para" ] || { echo "no \`walkthrough_check\` paragraph in the Outbound Contract"; return 1; }
  for token in 'resolve-settings.sh json' 'Always filled' '`auto` never reaches the contract' \
               '`task-walkthrough` → `## Check`' 'wherever `walkthrough` is `off`'; do
    grep -qF "$token" <<<"$para" || { echo "the walkthrough_check paragraph does not say $token"; return 1; }
  done
}

@test "the outbound contract carries walkthrough_when, stage or done, and done is the default" {
  grep -qxF 'walkthrough_when=stage|done' "$SKILL" || { echo "no walkthrough_when= line in the contract block"; return 1; }
  [ "$(grep -n '^walkthrough_when=' "$SKILL" | cut -d: -f1)" -eq $(($(grep -n '^walkthrough=' "$SKILL" | cut -d: -f1) + 1)) ] \
    || { echo "the walkthrough_when line does not follow walkthrough="; return 1; }
  para="$(awk '/^`walkthrough_when` —/{f=1} f{print} f&&/^$/{exit}' "$SKILL")"
  [ -n "$para" ] || { echo "no \`walkthrough_when\` paragraph in the Outbound Contract"; return 1; }
  for token in 'resolve-settings.sh json' 'Always filled' '`done`, the default' '`stage`'; do
    grep -qF "$token" <<<"$para" || { echo "the walkthrough_when paragraph does not say $token"; return 1; }
  done
}

@test "under walkthrough_when done a stage boundary before Done measures only the history" {
  para="$(awk '/^\*\*Walkthrough integrity\.\*\*/{f=1;print;next} f&&/^\*\*/{exit} f' "$SKILL")"
  [ -n "$para" ] || { echo "no Walkthrough integrity paragraph in the orchestrator"; return 1; }
  for token in '`--history-only`' '`walkthrough_when` is `done`' 'before Done'; do
    grep -qF -- "$token" <<<"$para" || { echo "the Walkthrough integrity paragraph does not say $token"; return 1; }
  done
}

@test "the outbound contract carries plan_check and done_check, on or off and never auto, and no artifact_check" {
  own="$(awk '/^`walkthrough_check` —/{f=1} f{print} f&&/^$/{exit}' "$SKILL" | wc -c)"
  for f in plan_check done_check; do
    grep -qxF "$f=on|off" "$SKILL" || { echo "no $f= line in the contract block"; return 1; }
    para="$(awk -v h="^\`$f\` —" '$0 ~ h {f=1} f{print} f&&/^$/{exit}' "$SKILL")"
    [ -n "$para" ] || { echo "no \`$f\` paragraph in the Outbound Contract"; return 1; }
    for token in 'resolve-settings.sh json' 'Always filled' '`auto` never reaches the contract' \
                 '`artifact-reader` → `## Check`'; do
      grep -qF "$token" <<<"$para" || { echo "the $f paragraph does not say $token"; return 1; }
    done
    [ "$(printf '%s' "$para" | wc -c)" -le "$own" ] || { echo "the $f paragraph outgrew the walkthrough_check one"; return 1; }
  done
  ! grep -q '^artifact_check=' "$SKILL" || { echo "the contract block still carries artifact_check"; return 1; }
  ! grep -q '^`artifact_check` —' "$SKILL" || { echo "the contract still describes artifact_check"; return 1; }
}

@test "the outbound contract carries estimation, estimation_unit and estimation_from, and never auto" {
  grep -qxF 'estimation=on|off' "$SKILL" || { echo "no estimation= line in the contract block"; return 1; }
  grep -qxF 'estimation_unit=agent-run|days|both' "$SKILL" || { echo "no estimation_unit= line in the contract block"; return 1; }
  grep -qxF 'estimation_from=run|task|epic|project|default|scale' "$SKILL" || { echo "no estimation_from= line in the contract block"; return 1; }
  for f in estimation estimation_unit estimation_from; do
    para="$(awk -v h="^\`$f\` —" '$0 ~ h {f=1} f{print} f&&/^$/{exit}' "$SKILL")"
    [ -n "$para" ] || { echo "no \`$f\` paragraph in the Outbound Contract"; return 1; }
    for token in 'resolve-settings.sh json' 'Always filled'; do
      grep -qF "$token" <<<"$para" || { echo "the $f paragraph does not say $token"; return 1; }
    done
  done
  para="$(awk '/^`estimation` —/{f=1} f{print} f&&/^$/{exit}' "$SKILL")"
  for token in '`auto` never reaches the contract' '`on` at `scale = full`' '`off` at `lite`'; do
    grep -qF "$token" <<<"$para" || { echo "the estimation paragraph does not say $token"; return 1; }
  done
  para="$(awk '/^`estimation_from` —/{f=1} f{print} f&&/^$/{exit}' "$SKILL")"
  for token in 'sources.estimation' '`scale`' '`run`, `task`, `epic`, `project`, `default`'; do
    grep -qF "$token" <<<"$para" || { echo "the estimation_from paragraph does not say $token"; return 1; }
  done
}

@test "the pre-split spelling of the checks is announced with its own key" {
  grep -qF "| \`is the pre-split spelling, read as [PLAN_CHECK] and [DONE_CHECK]\` | \`[ARTIFACT_CHECK]\` | \`warn_artifact_check_pre_split\` |" "$SKILL" \
    || { echo "the warnings table has no row for the pre-split spelling"; return 1; }
  for lang in en ru; do
    L="$ROOT/skills/orchestrator/locales/$lang.md"
    body="$(awk '/^## warn_artifact_check_pre_split$/{p=1;next} /^## /{p=0} p' "$L")"
    [ -n "${body//[[:space:]]/}" ] || { echo "$lang.md carries no warn_artifact_check_pre_split string"; return 1; }
    for token in '[ARTIFACT_CHECK]' '[PLAN_CHECK]' '[DONE_CHECK]'; do
      grep -qF "$token" <<<"$body" || { echo "$lang.md: the announcement does not name $token"; return 1; }
    done
  done
}

@test "the pre-split announcement says to replace the line by hand, not to run /setup" {
  # /setup reaches an existing config only through Overwrite, which resets most fields: it is no way
  # to migrate one line.
  en="$(awk '/^## warn_artifact_check_pre_split$/{p=1;next} /^## /{p=0} p' "$ROOT/skills/orchestrator/locales/en.md")"
  ru="$(awk '/^## warn_artifact_check_pre_split$/{p=1;next} /^## /{p=0} p' "$ROOT/skills/orchestrator/locales/ru.md")"
  grep -qF 'replace the `[ARTIFACT_CHECK] = [X]` line by hand' <<<"$en" || { echo "en.md: $en"; return 1; }
  grep -qF "$(unescape '\u0437\u0430\u043c\u0435\u043d\u0438 \u0432\u0440\u0443\u0447\u043d\u0443\u044e \u0441\u0442\u0440\u043e\u043a\u0443 `[ARTIFACT_CHECK] = [X]`')" <<<"$ru" || { echo "ru.md: $ru"; return 1; }
  for body in "$en" "$ru"; do
    grep -qF '`[PLAN_CHECK] = [X]`' <<<"$body" && grep -qF '`[DONE_CHECK] = [X]`' <<<"$body" \
      || { echo "the announcement does not name the two lines: $body"; return 1; }
    ! grep -qF '/setup' <<<"$body" || { echo "the announcement still points to /setup: $body"; return 1; }
  done
  ! grep -qF '`/setup` rewrites the line as the two' "$ROOT/docs/configuration.md" \
    || { echo "docs/configuration.md still points to /setup"; return 1; }
  tr '\n' ' ' <"$ROOT/docs/configuration.md" | tr -s ' ' | grep -qF 'replace the `[ARTIFACT_CHECK] = [X]` line by hand' \
    || { echo "docs/configuration.md does not say to replace the line by hand"; return 1; }
}

@test "the outbound contract carries manual_checks_check, on or off" {
  grep -qxF 'manual_checks_check=on|off' "$SKILL" || { echo "no manual_checks_check= line in the contract block"; return 1; }
  para="$(awk '/^`manual_checks_check` —/{f=1} f{print} f&&/^$/{exit}' "$SKILL")"
  [ -n "$para" ] || { echo "no \`manual_checks_check\` paragraph in the Outbound Contract"; return 1; }
  for token in 'resolve-settings.sh json' 'Always filled' '`manual-checks` → `## Check`'; do
    grep -qF "$token" <<<"$para" || { echo "the manual_checks_check paragraph does not say $token"; return 1; }
  done
  own="$(awk '/^`walkthrough_check` —/{f=1} f{print} f&&/^$/{exit}' "$SKILL" | wc -c)"
  [ "$(printf '%s' "$para" | wc -c)" -le "$own" ] || { echo "the paragraph outgrew the walkthrough_check one"; return 1; }
}

@test "the outbound contract carries manual_checks_style, brief or full" {
  grep -qxF 'manual_checks_style=brief|full' "$SKILL" || { echo "no manual_checks_style= line in the contract block"; return 1; }
  para="$(awk '/^`manual_checks_style` —/{f=1} f{print} f&&/^$/{exit}' "$SKILL")"
  [ -n "$para" ] || { echo "no \`manual_checks_style\` paragraph in the Outbound Contract"; return 1; }
  for token in 'resolve-settings.sh json' 'Always filled' '`brief` or `full`'; do
    grep -qF "$token" <<<"$para" || { echo "the manual_checks_style paragraph does not say $token"; return 1; }
  done
  own="$(awk '/^`walkthrough_check` —/{f=1} f{print} f&&/^$/{exit}' "$SKILL" | wc -c)"
  [ "$(printf '%s' "$para" | wc -c)" -le "$own" ] || { echo "the paragraph outgrew the walkthrough_check one"; return 1; }
}

@test "the outbound contract carries manual_checks_pass, per-step or end" {
  grep -qxF 'manual_checks_pass=per-step|end' "$SKILL" || { echo "no manual_checks_pass= line in the contract block"; return 1; }
  para="$(awk '/^`manual_checks_pass` —/{f=1} f{print} f&&/^$/{exit}' "$SKILL")"
  [ -n "$para" ] || { echo "no \`manual_checks_pass\` paragraph in the Outbound Contract"; return 1; }
  for token in 'resolve-settings.sh json' 'Always filled' '`per-step`' '`end`' '`Acceptance`'; do
    grep -qF "$token" <<<"$para" || { echo "the manual_checks_pass paragraph does not say $token"; return 1; }
  done
  own="$(awk '/^`walkthrough_check` —/{f=1} f{print} f&&/^$/{exit}' "$SKILL" | wc -c)"
  [ "$(printf '%s' "$para" | wc -c)" -le "$own" ] || { echo "the paragraph outgrew the walkthrough_check one"; return 1; }
}

@test "the outbound contract carries report, auto on or off" {
  grep -qxF 'report=auto|on|off' "$SKILL" || { echo "no report= line in the contract block"; return 1; }
  para="$(awk '/^`report` —/{f=1} f{print} f&&/^$/{exit}' "$SKILL")"
  [ -n "$para" ] || { echo "no \`report\` paragraph in the Outbound Contract"; return 1; }
  for token in 'resolve-settings.sh json' 'Always filled' '`auto`' '`task-report`' 'Plan'; do
    grep -qF "$token" <<<"$para" || { echo "the report paragraph does not say $token"; return 1; }
  done
  own="$(awk '/^`walkthrough_check` —/{f=1} f{print} f&&/^$/{exit}' "$SKILL" | wc -c)"
  [ "$(printf '%s' "$para" | wc -c)" -le "$own" ] || { echo "the paragraph outgrew the walkthrough_check one"; return 1; }
}

@test "the outbound contract carries walkthrough_current, measured by the lint's --current" {
  grep -qxF 'walkthrough_current=true|false' "$SKILL" || { echo "no walkthrough_current= line in the contract block"; return 1; }
  para="$(awk '/^`walkthrough_current` —/{f=1} f{print} f&&/^$/{exit}' "$SKILL")"
  [ -n "$para" ] || { echo "no \`walkthrough_current\` paragraph in the Outbound Contract"; return 1; }
  for token in 'lint-walkthrough.sh --current <task dir>' 'exit 0 is `true`' 'Always filled' \
               'wherever `walkthrough` is `off`' 'JSON boolean' 'a Method B run asks the same script after Done' \
               'a `style` finding does not count there'; do
    grep -qF "$token" <<<"$para" || { echo "the walkthrough_current paragraph does not say $token"; return 1; }
  done
  integrity="$(awk '/^\*\*Walkthrough integrity\.\*\*/{f=1} f{print} f&&/^$/{exit}' "$SKILL")"
  for token in 'as class `style`' '`--current`, which measures `walkthrough_current`, does not count'; do
    grep -qF "$token" <<<"$integrity" || { echo "the integrity paragraph does not say $token"; return 1; }
  done
}

@test "the outbound contract carries research_experiment, for research only" {
  contract="$(awk '/^## Outbound Contract$/{c=1;next} /^## Dispatch$/{c=0} c' "$SKILL")"
  para="$(grep -F '**RESEARCH-only field — `research_experiment`.**' <<<"$contract")"
  [ -n "$para" ] || { echo "no research_experiment paragraph in the Outbound Contract"; return 1; }
  for token in 'research_experiment=on|off' '[RESEARCH_EXPERIMENT]' 'an absent line is `off`' \
               '`resolve-settings.sh` does not read it' 'Never infer it' 'workflow-research rejects it'; do
    grep -qF "$token" <<<"$para" || { echo "the paragraph does not say $token"; return 1; }
  done
}

@test "the driver pre-flight runs for an experiment too" {
  routing="$(awk '/^## Routing$/{r=1;next} /^## State Detection$/{r=0} r' "$SKILL")"
  grep -qF 'research_experiment=on' <<<"$routing" \
    || { echo "the pre-flight does not name the experiment"; return 1; }
}

@test "the experiment line is announced at every progress value" {
  grep -qF '`research_experiment_announce`' "$SKILL" || { echo "key not referenced from the body"; return 1; }
  grep -qF '`quiet` included' "$SKILL" || { echo "the line is not said to survive quiet"; return 1; }
  for l in en ru; do
    grep -A1 -x '## research_experiment_announce' "$ROOT/skills/orchestrator/locales/$l.md" \
      | grep -qF '{branch}' || { echo "locale $l: research_experiment_announce lacks {branch}"; return 1; }
  done
}

@test "the orchestrator reads the experiment a research run returns" {
  dispatch="$(awk '/^## Dispatch$/{d=1;next} /^## Progress reporting$/{d=0} d' "$SKILL")"
  grep -qF '`restored: false`' <<<"$dispatch" || { echo "restored is not read"; return 1; }
  grep -qF '`experiment`' <<<"$dispatch" || { echo "experiment is not read"; return 1; }
}

@test "the outbound contract carries security as resolved, auto included" {
  grep -qxF 'security=auto|on|off' "$SKILL" || { echo "no security= line in the contract block"; return 1; }
  para="$(awk '/^`security` —/{f=1} f{print} f&&/^$/{exit}' "$SKILL")"
  [ -n "$para" ] || { echo "no \`security\` paragraph in the Outbound Contract"; return 1; }
  for token in 'resolve-settings.sh json' 'Always filled' '`auto` reaches the contract' \
               '`security-lens`' '`scale` does not move it'; do
    grep -qF "$token" <<<"$para" || { echo "the security paragraph does not say $token"; return 1; }
  done
}

@test "what a stage leaves behind is measured on both sides of it and acted on only by the user" {
  para="$(awk '/^\*\*Stage leftovers\.\*\*/{f=1} f&&/^\*\*Per-phase commits/{exit} f' "$SKILL")"
  [ -n "$para" ] || { echo "no Stage leftovers paragraph in the orchestrator"; return 1; }
  for token in 'stage-leftovers.sh snap' 'stage-leftovers.sh diff' 'stage-leftovers.sh kill' 'stage-leftovers.sh watch' \
               '`roots`' '`status: interrupted`' '`TaskStop`' 'stage_error_prompt' \
               '`run_in_background`' '`mcp__*`' 'long_run.stall' '`added` file in a root is shown, never removed' \
               "--task-dir '<tasks_root>/*/<task folder>'" "--exclude '<tasks_root>/_calibration'" '--project <project root>' '`## EnvironmentWrites`' 'leftovers_option_remove_added' 'whose `root` is the task folder' 'A path in double quotes' 'A path that ends in `/`' \
               'Act on nothing before the user answers' 'Method B has no watch' 'stage_watch_failed' \
               "status directory is replaced by \`*\`" "'<tasks_root>/*/<task folder>'" '--since <now>' \
               'stage-leftovers.sh restore' 'stage-leftovers.sh leave' 'stage-leftovers.sh held' 'again=1' \
               'leftover_tree_again' 'leftovers_option_restore_again' 'leftovers_held' \
               'the `root` of its line' 'When `restore` exits non-zero' \
               'whatever the answer' 'every line of a project root that was not restored'; do
    grep -qF -- "$token" <<<"$para" || { echo "the Stage leftovers paragraph does not name $token"; return 1; }
  done
  grep -qF 'stop it with `TaskStop` on its background task' <<<"$para" \
    || { echo "the Stage leftovers paragraph does not say how the orchestrator stops its watch"; return 1; }
  grep -qF 'never through `pkill` or `pgrep`' <<<"$para" \
    || { echo "the Stage leftovers paragraph does not forbid finding a watch by pattern"; return 1; }
  grep -qF "is **Stage leftovers**'s, before \`stage_error_prompt\`" "$SKILL" \
    || { echo "Error mid-range does not hand the failed stage's leftovers to Stage leftovers"; return 1; }
}

# A restore the build undoes after every stage is a loop, and the general rule of a recommended first
# option put restore first: no leftovers option is recommended, unless a file came back the same.
@test "no leftovers option is recommended unless a file came back the same" {
  para="$(awk '/^\*\*Stage leftovers\.\*\*/{f=1} f&&/^\*\*Per-phase commits/{exit} f' "$SKILL")"
  for token in 'carries no suffix `auq_stage_recovery_recommended_suffix`' '`leftovers_option_leave` goes first'; do
    grep -qF -- "$token" <<<"$para" || { echo "the Stage leftovers paragraph does not say $token"; return 1; }
  done
  ! grep -qF 'git -C <root> restore' <<<"$para" || { echo "the orchestrator restores outside stage-leftovers.sh"; return 1; }
}

# Stopping a process, restoring a project file and removing a file the stage added act on different
# leftovers: a window that offers two of them lets the owner pick both, and only leave excludes them.
@test "a leftovers window with two actions or more takes several answers" {
  para="$(awk '/^\*\*Stage leftovers\.\*\*/{f=1} f&&/^\*\*Per-phase commits/{exit} f' "$SKILL")"
  for token in '`multiSelect`' '`leftovers_prompt_several`' 'two actions or more' 'one action, single choice' \
               'in this order whatever order they were checked in: `leftovers_option_kill`, `leftovers_option_restore`, `leftovers_option_remove_added`' \
               '`leftovers_option_leave` checked together with an action counts for nothing' \
               'an answer with nothing checked is `leftovers_option_leave`'; do
    grep -qF -- "$token" <<<"$para" || { echo "the Stage leftovers paragraph does not say $token"; return 1; }
  done
  codex="$ROOT/runtimes/codex-cli.md"
  for token in '`leftovers_prompt_several`' '`multiSelect`' 'several numbers'; do
    grep -qF -- "$token" "$codex" || { echo "codex-cli.md does not say $token"; return 1; }
  done
}

# A driver's server outlives the call that started it. The run ends what is its own, without a question:
# sessions under its own name, or processes this chat started during the stage, and nothing else.
@test "after each stage the run closes its own driver sessions or stops its own driver process" {
  para="$(awk '/^\*\*Stage leftovers\.\*\*/{f=1} f&&/^\*\*Per-phase commits/{exit} f' "$SKILL")"
  for token in '`## Daemons`' '--daemon' 'stage-leftovers.sh daemons' "the value this run's own contract carries" \
               '`ends = session`' '`ends = kill`' '`new=1 own=1`' 'never a session of another name' \
               'driver_end_failed' 'driver_session_open'; do
    grep -qF -- "$token" <<<"$para" || { echo "the Stage leftovers paragraph does not name $token"; return 1; }
  done
  ! grep -qF 'session-name' <<<"$para" || { echo "the paragraph works the name out again instead of taking the contract's"; return 1; }
  # In the order it happens: the manifest before snap, daemons after diff and before anything is asked.
  at() { grep -bo -- "$1" <<<"$para" | head -1 | cut -d: -f1; }
  [ "$(at '`## Daemons`')" -lt "$(at 'stage-leftovers.sh snap')" ] || { echo "the manifest is read after snap"; return 1; }
  [ "$(at 'stage-leftovers.sh diff')" -lt "$(at 'stage-leftovers.sh daemons')" ] || { echo "daemons comes before diff"; return 1; }
  [ "$(at 'stage-leftovers.sh daemons')" -lt "$(at 'leftovers_prompt')" ] || { echo "daemons waits for an answer"; return 1; }
}

# `kill` prints `killed` even where the system refused the signal, and an own session that could not be
# closed is not somebody else's: neither may pass for a clean end.
@test "a driver the run could not end is reported as its own, never as another's" {
  para="$(awk '/^\*\*Stage leftovers\.\*\*/{f=1} f&&/^\*\*Per-phase commits/{exit} f' "$SKILL")"
  for token in 'After `kill`, run `daemons "<snap>"` once more' 'a line with the same pid' \
               'is this run'"'"'s own: report it with `driver_end_failed`, never with `driver_session_open`' \
               "that the driver's server is not connected" 'never close a session by a command' \
               'is not reported a second time'; do
    grep -qF -- "$token" <<<"$para" || { echo "the Stage leftovers paragraph does not say $token"; return 1; }
  done
  # A process that was killed is the same process by its pid: the start is not asked for again.
  ! tr '\n' ' ' <<<"$para" | tr -s ' ' | grep -qF 'same pid and start' || { echo "after kill, the start is asked for too"; return 1; }
}

# A server's list of sessions does not say whose they are, so the run compares two lists of its own: what
# was open before its first stage, kept in a file since the context may be compacted, and what is open after the last.
@test "a session opened during the run without a task's name is reported once, from two lists" {
  para="$(awk '/^\*\*Stage leftovers\.\*\*/{f=1} f&&/^\*\*Per-phase commits/{exit} f' "$SKILL" | tr '\n' ' ' | tr -s ' ')"
  for token in '"${TMPDIR:-/tmp}/spine-stage-leftovers/<driver_session>.sessions"' 'one line per session, its name and its device' \
               'an empty list is an empty file' 'whether or not `daemons` printed a process' \
               'whose name does not start with `spine-`' 'Without the file, or when the sessions cannot be listed, say nothing' \
               'Then delete the file' '`driver_session_open` (`{session}`, `{device}`)'; do
    grep -qF -- "$token" <<<"$para" || { echo "the Stage leftovers paragraph does not say $token"; return 1; }
  done
  for token in '`status` row' '`status` command' '{project}' 'project folder'; do
    ! grep -qF -- "$token" <<<"$para" || { echo "the Stage leftovers paragraph still says $token"; return 1; }
  done
  at() { grep -bo -- "$1" <<<"$para" | head -1 | cut -d: -f1; }
  [ "$(at '<driver_session>.sessions')" -lt "$(at 'stage-leftovers.sh snap')" ] || { echo "the first list comes after snap"; return 1; }
  for l in en ru; do
    text="$(section "$ROOT/skills/orchestrator/locales/$l.md" '## driver_session_open')"
    [[ "$text" == *'{session}'* && "$text" == *'{device}'* && "$text" != *'{project}'* ]] || { echo "$l: $text"; return 1; }
  done
}

# Two projects run a task of one number at once, and the temporary folder is one for both: a file named by
# the number is overwritten by the other chat.
@test "the run's files beside the snapshot are named by the driver session, known before the first snap" {
  ! grep -nE '<task_id>\.(snap|memo|sessions)' "$SKILL" "$ROOT"/runtimes/*.md || return 1
  para="$(awk '/^\*\*Stage leftovers\.\*\*/{f=1} f&&/^\*\*Per-phase commits/{exit} f' "$SKILL" | tr '\n' ' ' | tr -s ' ')"
  for token in '/<driver_session>.snap"' '`<driver_session>.memo`' 'never by the task'"'"'s number' \
               'must be known before the first `snap`'; do
    grep -qF -- "$token" <<<"$para" || { echo "the Stage leftovers paragraph does not say $token"; return 1; }
  done
  at() { grep -bo -- "$1" <<<"$para" | head -1 | cut -d: -f1; }
  [ "$(at 'must be known before the first')" -lt "$(at 'stage-leftovers.sh snap')" ] || { echo "the name is said after snap"; return 1; }
}

@test "the first list of sessions survives a continue, and a lost server or a step's report is told once" {
  para="$(awk '/^\*\*Stage leftovers\.\*\*/{f=1} f&&/^\*\*Per-phase commits/{exit} f' "$SKILL" | tr '\n' ' ' | tr -s ' ')"
  for token in 'A `continue` of an unfinished task keeps the file that is there' 'any other start of a run writes a new one' \
               'and the `.sessions` file exists' 'one line for the whole run with `driver_end_failed`' \
               'is not reported again at the Done of its epic in the same chat'; do
    grep -qF -- "$token" <<<"$para" || { echo "the Stage leftovers paragraph does not say $token"; return 1; }
  done
}

@test "codex closes its own session at the end when daemons could not run" {
  text="$(tr '\n' ' ' <"$ROOT/runtimes/codex-cli.md" | tr -s ' ')"
  for token in 'close it first, by that name' 'report it with `driver_end_failed` only when that failed'; do
    grep -qF -- "$token" <<<"$text" || { echo "codex-cli.md does not say $token"; return 1; }
  done
}

@test "the contract names the driver session, always" {
  block="$(section "$SKILL" '## Outbound Contract')"
  grep -qE '^driver_session=spine-001-[0-9a-f]{6}$' <<<"$block" || { echo "no driver_session in the example"; return 1; }
  para="$(awk '/^`driver_session` —/{f=1} f{print} f&&/^$/{exit}' "$SKILL")"
  for token in 'stage-leftovers.sh session-name' 'Always filled' '`conventions/stage-dispatch.md` → Driver session' \
               "for the run's own task folder" 'before the first `snap`'; do
    grep -qF -- "$token" <<<"$para" || { echo "the driver_session paragraph does not say $token"; return 1; }
  done
}

@test "every leftovers key exists in both locales" {
  for key in leftover_process leftover_tree leftovers_prompt leftovers_option_kill leftovers_option_restore \
             leftovers_option_leave leftovers_option_remove_added stage_call_hung stage_call_hung_option_kill stage_call_hung_option_wait \
             stage_call_hung_option_stop stage_watch_failed leftover_tree_again leftovers_option_restore_again \
             leftovers_held leftovers_prompt_several driver_session_open driver_end_failed; do
    for l in en ru; do
      grep -qx "## $key" "$ROOT/skills/orchestrator/locales/$l.md" || { echo "$l.md has no $key"; return 1; }
    done
  done
}

@test "the task's documents are checked for foreign files before add -A" {
  para="$(awk '/^\*\*The task.s documents\.\*\*/{f=1} f&&/^## /{exit} f' "$SKILL")"
  [ -n "$para" ] || { echo "no task's documents paragraph in the orchestrator"; return 1; }
  for token in 'stage-leftovers.sh foreign' task_docs_foreign_file task_docs_foreign_prompt \
               task_docs_foreign_option_exclude task_docs_foreign_option_remove task_docs_foreign_option_commit_all \
               'A path in double quotes' 'A path that ends in `/`'; do
    grep -qF -- "$token" <<<"$para" || { echo "the task's documents paragraph does not name $token"; return 1; }
  done
  check="$(grep -bo 'stage-leftovers.sh foreign' <<<"$para" | head -1 | cut -d: -f1)"
  add="$(grep -bo 'add -A X' <<<"$para" | head -1 | cut -d: -f1)"
  [ "$check" -lt "$add" ] || { echo "the foreign check comes after add -A"; return 1; }
  cal="$(grep -bo '<tasks_root>/_calibration' <<<"$para" | head -1 | cut -d: -f1)"
  [ -n "$cal" ] && [ "$cal" -lt "$add" ] \
    || { echo "the calibration logs Done writes are not added to the task's documents commit"; return 1; }
  for token in 'rev-parse --show-toplevel' 'check-ignore -q <tasks_root>/_calibration'; do
    grep -qF -- "$token" <<<"$para" || { echo "the task's documents paragraph does not name $token"; return 1; }
  done
  gate="$(grep -bo 'rev-parse` fails' <<<"$para" | head -1 | cut -d: -f1)"
  [ -n "$gate" ] && [ "$gate" -lt "$check" ] \
    || { echo "the foreign check comes before the checks that decide the folder is committed at all"; return 1; }
}

@test "the evidence drafts paragraph runs evidence.sh clean after the commit and reports it" {
  para="$(awk '/^\*\*The task.s documents\.\*\*/{f=1} f&&/^## /{exit} f' "$SKILL" | tr '\n' ' ')"
  [ -n "$para" ] || { echo "no task's documents paragraph in the orchestrator"; return 1; }
  for token in 'evidence.sh clean' '`evidence_cleanup`' '`evidence_cleaned`' '`evidence_clean_failed`' 'after the commit'; do
    grep -qF -- "$token" <<<"$para" || { echo "the task's documents paragraph does not name $token"; return 1; }
  done
  for key in evidence_cleaned evidence_clean_failed; do
    for l in en ru; do
      grep -qx "## $key" "$ROOT/skills/orchestrator/locales/$l.md" || { echo "$l.md has no $key"; return 1; }
    done
  done
}

@test "the evidence drafts paragraph pins when clean does not run" {
  para="$(awk '/^\*\*The task.s evidence drafts\.\*\*/{f=1} f&&/^## /{exit} f' "$SKILL" | tr '\n' ' ' | tr -s ' ')"
  [ -n "$para" ] || { echo "no evidence drafts paragraph in the orchestrator"; return 1; }
  for phrase in 'At `keep`, stop' 'the commit failed: stop' \
                'when `foreign` stopped the commit with exit 2' 'outside git or ignored' \
                'the task'"'"'s folder lies in `DONE/` after the run' \
                'git -C <task dir> diff --cached --quiet X' '`cleaned files=0 bytes=<n>` is no report'; do
    grep -qF -- "$phrase" <<<"$para" || { echo "the evidence drafts paragraph does not say: $phrase"; return 1; }
  done
  ! grep -qF 'AutoMove' <<<"$para" || { echo "REVIEW's stage value is named in the evidence drafts paragraph"; return 1; }
}

@test "the evidence drafts paragraph fails on git add and cleans a REVIEW only when approved" {
  para="$(awk '/^\*\*The task.s evidence drafts\.\*\*/{f=1} f&&/^## /{exit} f' "$SKILL" | tr '\n' ' ' | tr -s ' ')"
  for phrase in 'A `git add` that failed' 'a `git commit` that exits with any code other than 0 and 1, are a failed commit' \
                'is `APPROVED`' 'already lay in `DONE/` and got `CHANGES_REQUESTED` again'; do
    grep -qF -- "$phrase" <<<"$para" || { echo "the evidence drafts paragraph does not say: $phrase"; return 1; }
  done
}

# clean deletes for good: its conditions stand as steps in the order they are checked, the command after them.
@test "the evidence drafts paragraph is a numbered list, every check before the command" {
  para="$(awk '/^\*\*The task.s evidence drafts\.\*\*/{f=1} f&&/^## /{exit} f' "$SKILL")"
  heads="$(grep -oE '^[0-9]+\. \*\*[^*]+\*\*' <<<"$para")"
  [ "$heads" = '1. **The setting.**
2. **The last stage.**
3. **A folder no commit takes.**
4. **The commit.**
5. **The command.**
6. **The report.**' ] || { echo "$heads"; return 1; }
  cmd="$(grep -n 'evidence.sh clean <task dir>' <<<"$para" | cut -d: -f1)"
  [ "$(wc -l <<<"$cmd")" -eq 1 ] && [ "$cmd" -gt "$(grep -n '^4\. ' <<<"$para" | cut -d: -f1)" ] \
    && [ "$cmd" -lt "$(grep -n '^6\. ' <<<"$para" | cut -d: -f1)" ] || { echo "clean is named at: $cmd"; return 1; }
}

@test "the evidence drafts paragraph gives REVIEW and RESEARCH no commit rule of their own" {
  para="$(awk '/^\*\*The task.s evidence drafts\.\*\*/{f=1} f&&/^## /{exit} f' "$SKILL" | tr '\n' ' ' | tr -s ' ')"
  [ -n "$para" ] || { echo "no evidence drafts paragraph in the orchestrator"; return 1; }
  for phrase in 'RESEARCH' 'status --porcelain'; do
    ! grep -qF -- "$phrase" <<<"$para" || { echo "the evidence drafts paragraph still says: $phrase"; return 1; }
  done
}

# git add fails on a plain exclude when git ignores the file or its folder, so a script writes every one.
@test "the foreign files are left out by the lines of task-size.sh exclude, in manual and in auto" {
  docs="$(awk '/^\*\*The task.s documents\.\*\*/{f=1} /^\*\*The task.s evidence drafts\.\*\*/{exit} f' "$SKILL" | tr '\n' ' ' | tr -s ' ')"
  ! grep -qF 'exclude,literal' <<<"$docs" || { echo "the orchestrator still writes a plain exclude"; return 1; }
  check="${docs#*stage-leftovers.sh foreign}"; check="${check%%Then check the size*}"
  for t in "run \`<core root>/scripts/task-size.sh exclude <task dir> '<path>'…\` with every path" 'one that ends in `/` with that `/`' \
           'append each line it prints to `X` as one argument in single quotes' "an apostrophe is written as \`'\\''\`" \
           'Exit 2 of `exclude` stops the commit'; do
    grep -qF -- "$t" <<<"$check" || { echo "the foreign check does not say: $t"; return 1; }
  done
  manual="${check#*In \`manual\`, report}"; auto="${manual#*In \`auto\` there is no question}"; manual="${manual%%In \`auto\` there is no question*}"
  for part in "$manual" "$auto"; do
    grep -qF 'leave every path out of the commit' <<<"$part" || { echo "one mode does not leave the paths out: $part"; return 1; }
  done
}

@test "what clean says on stderr is reported even when it exits 0" {
  para="$(awk '/^\*\*The task.s evidence drafts\.\*\*/{f=1} f&&/^## /{exit} f' "$SKILL" | tr '\n' ' ' | tr -s ' ')"
  for phrase in 'exits 0 and printed something on stderr' 'report that text with `evidence_clean_failed` too'; do
    grep -qF -- "$phrase" <<<"$para" || { echo "the evidence drafts paragraph does not say: $phrase"; return 1; }
  done
}

@test "the documents commit hides first, does not ask in auto, and reports what stayed on disk" {
  docs="$(awk '/^\*\*The task.s documents\.\*\*/{f=1} /^\*\*The task.s evidence drafts\.\*\*/{exit} f' "$SKILL" | tr '\n' ' ' | tr -s ' ')"
  hide="$(grep -bo 'evidence.sh hide <task dir>' <<<"$docs" | head -1 | cut -d: -f1)"
  foreign="$(grep -bo 'stage-leftovers.sh foreign' <<<"$docs" | head -1 | cut -d: -f1)"
  [ -n "$hide" ] && [ "$hide" -lt "$foreign" ] || { echo "hide does not come before foreign"; return 1; }
  for t in 'In `auto` there is no question' '`task_docs_auto_blocked`' 'Exit 2 of `hide` stops the commit'; do
    grep -qF -- "$t" <<<"$docs" || { echo "the documents paragraph does not say: $t"; return 1; }
  done
  loc="$(awk '/^\*\*What stayed on disk only\.\*\*/{f=1} f&&/^## /{exit} f' "$SKILL" | tr '\n' ' ' | tr -s ' ')"
  for t in 'evidence.sh local <task dir>' 'after `clean`' 'at `keep` too' '`evidence_local_setting`' '`evidence_local_rule`' \
           '`task_local_path`' '`task_local_uncommitted`' 'stops nothing'; do
    grep -qF -- "$t" <<<"$loc" || { echo "the disk-only paragraph does not say: $t"; return 1; }
  done
  for key in evidence_local_setting evidence_local_rule task_local_path task_local_uncommitted task_docs_auto_blocked \
             local_reason_unmarked local_reason_secret local_reason_unlisted local_reason_changed local_reason_other; do
    for l in en ru; do grep -qx "## $key" "$ROOT/skills/orchestrator/locales/$l.md" || { echo "$l.md has no $key"; return 1; }; done
  done
}

# The settings that stop clean do not stop the report, and one odd name stops the whole commit in auto.
@test "a quoted path in auto stops the commit, and the disk-only report does not depend on the cleanup" {
  docs="$(awk '/^\*\*The task.s documents\.\*\*/{f=1} /^\*\*The task.s evidence drafts\.\*\*/{exit} f' "$SKILL" | tr '\n' ' ' | tr -s ' ')"
  for t in 'at least one path is in double quotes, make no commit' 'exclude nothing and remove nothing'; do
    grep -qF -- "$t" <<<"$docs" || { echo "the documents paragraph does not say: $t"; return 1; }
  done
  drafts="$(awk '/^\*\*The task.s evidence drafts\.\*\*/{f=1} /^\*\*What stayed on disk only\.\*\*/{exit} f' "$SKILL" | tr '\n' ' ' | tr -s ' ')"
  for t in 'Stop when `hide` exited 2' 'or a path in double quotes'; do
    grep -qF -- "$t" <<<"$drafts" || { echo "the drafts paragraph does not say: $t"; return 1; }
  done
  ! grep -qF 'the files git did not take' <<<"$drafts" || { echo "clean is still said to remove every file git did not take"; return 1; }
  loc="$(awk '/^\*\*What stayed on disk only\.\*\*/{f=1} f&&/^## /{exit} f' "$SKILL" | tr '\n' ' ' | tr -s ' ')"
  for t in 'a REVIEW that is still open' 'outside git or ignored' '`local_reason_<reason>`' 'in one call'; do
    grep -qF -- "$t" <<<"$loc" || { echo "the disk-only paragraph does not say: $t"; return 1; }
  done
}

@test "the disk-only report needs the documents commit, and the blocked commit is finished by hand" {
  loc="$(awk '/^\*\*What stayed on disk only\.\*\*/{f=1} f&&/^## /{exit} f' "$SKILL" | tr '\n' ' ' | tr -s ' ')"
  grep -qF 'when this run never came to the documents commit' <<<"$loc" || { echo "the disk-only paragraph runs without the commit"; return 1; }
  drafts="$(awk '/^\*\*The task.s evidence drafts\.\*\*/{f=1} /^\*\*What stayed on disk only\.\*\*/{exit} f' "$SKILL" | tr '\n' ' ' | tr -s ' ')"
  grep -qF 'an ignored `.gitignore`, which goes once nothing is left beside or below it' <<<"$drafts" || { echo "the .gitignore exception is not said"; return 1; }
  # continue on a finished task does not make the commit again.
  L="$ROOT/skills/orchestrator/locales"
  grep -A1 -x '## task_docs_auto_blocked' "$L/en.md" | grep -qF 'Rename the file, then commit the task folder by hand.' || { echo "en"; return 1; }
  # Both Russian lines end in the same words, "by hand".
  tail_of() { grep -A1 -x "## $1" "$L/ru.md" | tail -1 | awk '{print $NF}'; }
  [ -n "$(tail_of task_docs_auto_blocked)" ] && [ "$(tail_of task_docs_auto_blocked)" = "$(tail_of task_local_uncommitted)" ] || { echo "ru"; return 1; }
}

@test "the documents commit clears the index, gives hide the run's value and looks again after a deletion" {
  docs="$(awk '/^\*\*The task.s documents\.\*\*/{f=1} /^\*\*The task.s evidence drafts\.\*\*/{exit} f' "$SKILL" | tr '\n' ' ' | tr -s ' ')"
  at() { grep -bo -F -- "$1" <<<"$docs" | head -1 | cut -d: -f1; }
  ignored="$(at 'check-ignore -q .')"
  reset="$(at 'git -C <task dir> reset -q -- .')"; hide="$(at 'evidence.sh hide <task dir>')"
  [ -n "$ignored" ] && [ -n "$reset" ] && [ -n "$hide" ] && [ "$ignored" -lt "$reset" ] && [ "$reset" -lt "$hide" ] \
    || { echo "checks, reset, hide stand at: $ignored, $reset, $hide"; return 1; }
  ! grep -qF 'diff --cached --quiet -- .' <<<"$docs" || { echo "the reset still waits for a check git add -N passes"; return 1; }
  for t in 'every time, whatever is staged' 'When the reset fails, make no commit' \
           '`sources.evidence_commit` in the `resolve-settings.sh json` output of Resolution is `run`' '`--set evidence_commit=<value>`' \
           'an `[EVIDENCE_COMMIT]` line of a `Task.md` that gave no value' 'runs `rm -f` on them, then `hide` and `foreign` again' \
           'ask again'; do
    grep -qF -- "$t" <<<"$docs" || { echo "the documents paragraph does not say: $t"; return 1; }
  done
  ! grep -qF 'reads that setting itself' <<<"$docs" || { echo "hide is still said to read the setting itself"; return 1; }
  drafts="$(awk '/^\*\*The task.s evidence drafts\.\*\*/{f=1} /^\*\*What stayed on disk only\.\*\*/{exit} f' "$SKILL" | tr '\n' ' ' | tr -s ' ')"
  grep -qF 'when the `reset` before it failed' <<<"$drafts" || { echo "a failed reset does not stop clean"; return 1; }
}

@test "a file git holds in another spelling stops the documents commit" {
  docs="$(awk '/^\*\*The task.s documents\.\*\*/{f=1} /^\*\*What stayed on disk only\.\*\*/{exit} f' "$SKILL" | tr '\n' ' ' | tr -s ' ')"
  for t in '`foreign blocked reason=<reason> path=<path>`' 'With a `foreign blocked` line or a path in double quotes in the list' \
           'there is a `foreign blocked` line or at least one path is in double quotes, make no commit' \
           'made no commit over a `foreign blocked` line or a path in double quotes'; do
    grep -qF -- "$t" <<<"$docs" || { echo "the skill does not say: $t"; return 1; }
  done
  for l in en ru; do
    grep -A1 -x '## task_docs_blocked_spelling' "$ROOT/skills/orchestrator/locales/$l.md" | grep -F '{path}' | grep -qF '{reason}' || { echo "$l"; return 1; }
  done
}

@test "a rule that hides many files of a task is reported by count" {
  loc="$(awk '/^\*\*What stayed on disk only\.\*\*/{f=1} f&&/^## /{exit} f' "$SKILL")"
  grep -qxF '| `local files=<n> by=<rule>` | `task_local_rule` (`{files}`, `{rule}`) |' <<<"$loc" || { echo "$loc"; return 1; }
  for l in en ru; do
    # {files} counts entries: an ignored folder is one.
    ! grep -A1 -x '## task_local_rule' "$ROOT/skills/orchestrator/locales/$l.md" | grep -qF '{files} files' || { echo "$l says files"; return 1; }
    text="$(grep -A1 -x '## task_local_rule' "$ROOT/skills/orchestrator/locales/$l.md" | tail -1)"
    [[ "$text" == *'{files}'* && "$text" == *'`{rule}`'* ]] || { echo "$l: $text"; return 1; }
  done
}

@test "the end-of-task driver check names both spellings of REVIEW's auto-move stage" {
  grep -qF '`AutoMove` or `Auto-move`' "$SKILL"
}

@test "a changed committed file is told apart, never deleted, and reported as an older version in git" {
  docs="$(awk '/^\*\*The task.s documents\.\*\*/{f=1} /^\*\*The task.s evidence drafts\.\*\*/{exit} f' "$SKILL" | tr '\n' ' ' | tr -s ' ')"
  for t in '`foreign tracked reason=<reason> path=<path>`' '`task_docs_changed_file` (`{path}`, `{reason}`)' \
           'only the files of the `foreign path=` lines' 'is not offered when no line names a file it may delete' \
           'a path in double quotes in the list, `task_docs_foreign_option_exclude` makes no commit'; do
    grep -qF -- "$t" <<<"$docs" || { echo "the documents paragraph does not say: $t"; return 1; }
  done
  loc="$(awk '/^\*\*What stayed on disk only\.\*\*/{f=1} f&&/^## /{exit} f' "$SKILL")"
  grep -qxF '| `local path=<path> by=changed reason=<reason>` | `task_local_changed` (`{path}`, `{reason}`) |' <<<"$loc" || { echo "$loc"; return 1; }
  for key in task_docs_changed_file task_local_changed; do
    for l in en ru; do
      text="$(grep -A1 -x "## $key" "$ROOT/skills/orchestrator/locales/$l.md" | tail -1)"
      [[ "$text" == *'`{path}`'* && "$text" == *'{reason}'* ]] || { echo "$l $key: $text"; return 1; }
    done
  done
}

@test "the size check stands between the foreign check and the documents commit" {
  docs="$(awk '/^\*\*The task.s documents\.\*\*/{f=1} /^\*\*The task.s evidence drafts\.\*\*/{exit} f' "$SKILL" | tr '\n' ' ' | tr -s ' ')"
  last=0
  for t in 'evidence.sh hide <task dir>' 'stage-leftovers.sh foreign <task dir>' 'task-size.sh plan <task dir>' 'git -C <task dir> add -A X'; do
    at="$(grep -bo -F -- "$t" <<<"$docs" | head -1 | cut -d: -f1)"
    [ -n "$at" ] && [ "$at" -gt "$last" ] || { echo "out of order or missing: $t at '$at' after $last"; return 1; }
    last="$at"
  done
  # An answer to the foreign check leads to the size check, never past it.
  ! grep -qF 'go on to the commit;' <<<"$docs" || { echo "the foreign check still goes straight to the commit"; return 1; }
  for t in 'left the run without a commit, `plan` is not run' '`--exclude '"'<path>'"'` for each path already excluded in `X`' \
           '`sources["task_size.git"]`' '`--set task_size.git=<value>`' 'Exit 2 of `plan` does not stop the commit'; do
    grep -qF -- "$t" <<<"$docs" || { echo "the documents paragraph does not say: $t"; return 1; }
  done
}

@test "the size check keeps big files on disk in auto and asks once in manual" {
  docs="$(awk '/^\*\*The task.s documents\.\*\*/{f=1} /^\*\*The task.s evidence drafts\.\*\*/{exit} f' "$SKILL" | tr '\n' ' ' | tr -s ' ')"
  for t in "\`<core root>/scripts/task-size.sh hold <task dir> '<path>'…\` with the \`tracked=no\` ones" \
           "run \`<core root>/scripts/task-size.sh exclude <task dir> '<path>'…\` with every kept file, \`tracked=yes\` or \`tracked=no\`" \
           'append each line it prints to `X` as one argument in single quotes' 'Exit 2 of `exclude` stops the commit' \
           'keep the plain paths in a list beside `X`' "an apostrophe in it written as \`'\\''\`" '`task_size_hold_failed`' \
           'In `auto` nothing is asked and none of the messages below is shown: keep every picked file' \
           'does the deletion first' \
           'In `manual` nothing is committed before the answer' 'one question for the whole task, an epic and its steps together' \
           '`task_size_option_hold`, first and with the suffix `auq_stage_recovery_recommended_suffix`' \
           'left out when every picked file is `tracked=yes`' 'then run only `plan` again' \
           'begin again from `hide`' 'A file it does not name is kept' 'say which files will be deleted' \
           'a `tracked=yes` file is never deleted' 'Write that choice down nowhere' 'Exit 2 of `hold` does not stop the commit'; do
    grep -qF -- "$t" <<<"$docs" || { echo "the documents paragraph does not say: $t"; return 1; }
  done
  # A literal exclude of a file below an ignored folder makes git add fail.
  check="${docs#*Then check the size}"; check="${check%%Then the commit itself*}"
  ! grep -qE "exclude,literal|check-ignore" <<<"$check" || { echo "the size check excludes a path literally"; return 1; }
  ! grep -qwE '[Hh]e|[Hh]is|[Hh]im' <<<"$check" || { echo "the size check calls the owner he"; return 1; }
}

@test "a file kept for its size is named in the disk-only report" {
  loc="$(awk '/^\*\*What stayed on disk only\.\*\*/{f=1} /^\*\*The task.s size\.\*\*/{exit} f&&/^## /{exit} f' "$SKILL")"
  size="$(grep -nxF '| `local path=<path> by=size` | `task_size_held` (`{path}`) |' <<<"$loc" | cut -d: -f1)"
  rule="$(grep -nF '| `local path=<path> by=<rule>` |' <<<"$loc" | cut -d: -f1)"
  [ -n "$size" ] && [ "$size" -lt "$rule" ] || { echo "$loc"; return 1; }
  grep -qF '`task_size_held_changed` (`{path}`)' <<<"$loc" || { echo "a changed file left out for its size is not reported"; return 1; }
  tr '\n' ' ' <<<"$loc" | grep -qF 'when the commit was stopped or failed no such line is given' || { echo "a failed commit is not said"; return 1; }
}

@test "the size report runs after clean, whatever became of the commit" {
  tail="$(awk '/^\*\*The task.s evidence drafts\.\*\*/{f=1} f&&/^## /{exit} f' "$SKILL" | tr '\n' ' ' | tr -s ' ')"
  clean="$(grep -bo -F 'evidence.sh clean <task dir>' <<<"$tail" | head -1 | cut -d: -f1)"
  report="$(grep -bo -F 'task-size.sh report <task dir>' <<<"$tail" | head -1 | cut -d: -f1)"
  [ -n "$clean" ] && [ -n "$report" ] && [ "$clean" -lt "$report" ] || { echo "clean at $clean, report at $report"; return 1; }
  size="$(awk '/^\*\*The task.s size\.\*\*/{f=1} f&&/^## /{exit} f' "$SKILL" | tr '\n' ' ' | tr -s ' ')"
  for t in 'every run that came to the documents commit' 'at `keep`' 'outside git or ignored' 'when the commit was stopped or failed' \
           '`--set task_size.<key>=<value>`' 'Exit 2 stops nothing' '`task_size_failed`'; do
    grep -qF -- "$t" <<<"$size" || { echo "the size paragraph does not say: $t"; return 1; }
  done
}

@test "every size key is in both locales with its placeholders and is named in the skill" {
  while read -r key holes; do
    grep -qF "\`$key\`" "$SKILL" || { echo "the skill does not name $key"; return 1; }
    for l in en ru; do
      text="$(grep -A1 -x "## $key" "$ROOT/skills/orchestrator/locales/$l.md" | tail -n +2)"
      [ -n "$text" ] || { echo "$l.md has no $key"; return 1; }
      got="$(grep -oE '\{[a-z]+\}' <<<"$text" | sort -u | tr '\n' ' ')"
      want="$(tr ' ' '\n' <<<"$holes" | grep . | sort -u | tr '\n' ' ')"
      [ "$got" = "$want" ] || { echo "$l $key: placeholders '$got', not '$want'"; return 1; }
    done
  done <<'KEYS'
task_size_over {root} {git} {add} {limit}
task_size_pick {path} {size} {linked}
task_size_pick_linked
task_size_prompt
task_size_option_hold
task_size_option_remove {files} {linked}
task_size_option_commit
task_size_held {path}
task_size_held_changed {path}
task_size_line {disk} {git}
task_size_line_no_git {disk}
task_size_git_over {root} {git} {limit}
task_size_disk_over {root} {disk} {limit}
task_size_big {path} {size}
task_size_free {files} {size} {paths}
task_size_failed {reason}
task_size_hold_failed {reason}
KEYS
}

# task-size.sh reads the documents of the task folder alone, and a deleted file cannot be restored.
@test "the list of files that may go says which documents were checked" {
  python3 - "$ROOT/skills/orchestrator/locales" <<'PY' || return 1
import re, sys
said = {"en": "Other documents were not checked", "ru": "\u0414\u0440\u0443\u0433\u0438\u0435 \u0434\u043e\u043a\u0443\u043c\u0435\u043d\u0442\u044b \u043d\u0435 \u043f\u0440\u043e\u0432\u0435\u0440\u044f\u043b\u0438\u0441\u044c"}
for lang, phrase in said.items():
    text = open("%s/%s.md" % (sys.argv[1], lang), encoding="utf-8").read()
    if phrase not in re.search(r"^## task_size_free\n(.*)", text, re.M).group(1):
        sys.exit(lang + ".md does not say that other documents were not checked")
PY
}

@test "every task-docs foreign key exists in both locales" {
  for key in task_docs_foreign_file task_docs_foreign_prompt task_docs_foreign_option_exclude \
             task_docs_foreign_option_remove task_docs_foreign_option_commit_all; do
    for l in en ru; do
      grep -qx "## $key" "$ROOT/skills/orchestrator/locales/$l.md" || { echo "$l.md has no $key"; return 1; }
    done
  done
}

@test "the plugin registers the opening-block hook on the orchestrator's dispatch tools" {
  python3 - "$ROOT/hooks/hooks.json" <<'PY' || return 1
import json, sys
entries = json.load(open(sys.argv[1]))['hooks'].get('PreToolUse', [])
hit = [e for e in entries if e.get('matcher') == 'Workflow|Skill'
       and any(h.get('command', '').endswith('/hooks/opening-block"') for h in e.get('hooks', []))]
sys.exit(0 if hit else 'no PreToolUse hook on Workflow|Skill runs hooks/opening-block')
PY
  [ -x "$ROOT/hooks/opening-block" ] || { echo "hooks/opening-block is not executable"; return 1; }
}

@test "nothing waits for the opening block, which comes out at the dispatch itself" {
  para="$(awk '/^\*\*The experiment line\.\*\*/{f=1} f{print} f&&/^$/{exit}' "$SKILL")"
  [ -n "$para" ] || { echo "no experiment line paragraph"; return 1; }
  grep -qF 'before the first dispatch, at every `progress` value' <<<"$para" || { echo "$para"; return 1; }
  ! grep -qF 'follows the opening block' <<<"$para" || { echo "the experiment line waits for the block"; return 1; }
  ! grep -qF 'no second opening block' "$SKILL" || { echo "a dispatch in a turn of its own is said to have no block"; return 1; }
}

@test "Resolution step 1 finds the task folder with task-dir.sh and maps every refusal to a key" {
  step="$(awk '/^1\. Validate & find task folder/{f=1} f&&/^2\. /{exit} f' "$SKILL")"
  [ -n "$step" ] || { echo "no step 1"; return 1; }
  grep -qF 'scripts/task-dir.sh' <<<"$step" || { echo "step 1 does not call task-dir.sh"; return 1; }
  grep -qF -- '--from' <<<"$step" || { echo "step 1 does not pass --from"; return 1; }
  # An epic's step: step ids repeat across epics (every epic has a 2.step), so the folder the epic hands over decides.
  grep -qF 'pending_steps' <<<"$step" || { echo "step 1 does not take the task_dir an epic hands over"; return 1; }
  for k in error_task_not_found error_task_ambiguous error_task_outside_tasks; do
    grep -qF "$k" <<<"$step" || { echo "step 1 lacks $k"; return 1; }
    for l in en ru; do
      grep -qx "## $k" "$ROOT/skills/orchestrator/locales/$l.md" || { echo "$l lacks $k"; return 1; }
    done
  done
}

@test "a task id with no task stops: Routing never creates the task step 1 refuses" {
  routing="$(awk '/^## Routing$/{r=1;next} /^## State Detection$/{r=0} r' "$SKILL")"
  check4="$(awk '/^4\. \*\*Otherwise\*\*/{f=1;print;next} f&&/^[0-9]+\. /{exit} f' <<<"$routing")"
  [ -n "$check4" ] || { echo "no check 4 in Routing"; return 1; }
  # Step 1 answers a missing task with error_task_not_found and dispatches nothing;
  # check 4 must not answer the same request by creating a task nobody asked for.
  ! grep -qF 'task-new' <<<"$check4" || { echo "check 4 still runs task-new"; return 1; }
  # Creating a task stays with the explicit request of check 2.
  grep -E '^2\. \*\*Task management\*\*' <<<"$routing" | grep -qF '`task-new`' \
    || { echo "check 2 no longer routes to task-new"; return 1; }
  # The stop says how to create the task, in every locale.
  for l in en ru; do
    grep -A1 -x '## error_task_not_found' "$ROOT/skills/orchestrator/locales/$l.md" \
      | grep -qF '/task-new' || { echo "locale $l: error_task_not_found does not say how to create the task"; return 1; }
  done
}

@test "the known_failures paragraph says how each method carries it" {
  para="$(awk '/^`known_failures` —/{f=1} f{print} f&&/^$/{exit}' "$SKILL")"
  for token in 'Method A' 'Method B' 'Validation'; do
    grep -qF -- "$token" <<<"$para" || { echo "the known_failures paragraph does not say $token"; return 1; }
  done
}

@test "Method A's result names the fields of failures outside the task" {
  para="$(grep -F '**Method A — reading the result.**' "$SKILL")"
  for token in '`outside_failures`' '`known_failures_cleared`'; do
    grep -qF -- "$token" <<<"$para" || { echo "Method A — reading the result does not name $token"; return 1; }
  done
}
