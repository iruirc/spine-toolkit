#!/usr/bin/env bats
# changed: sweep skills conventions workflows
# The owner's words for one run reach every stage agent in the words conventions/stage-dispatch.md
# gives them, and only when there are any: an empty contract field leaves every brief as it was.

load "$(dirname "$BATS_TEST_FILENAME")/../helpers/orchestrator-text"

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  AGENTS='{"architect":"a","developer":"d","tester":"t","reviewer":"r","refactorer":"f","validator":"v","security":"—","diagnostics":"g","init":"—"}'
  CONV="$ROOT/conventions/stage-dispatch.md"
}

run_profile() { node "$ROOT/tests/foundation/helpers/run-profile.js" "$ROOT/workflows/profile-$1.js" "$2" "${3:-$NONE}"; }
NONE='{}'

pick() { node -e 'const o = JSON.parse(require("fs").readFileSync(0, "utf8")); const v = eval(process.argv[1]); console.log(typeof v === "string" ? v : JSON.stringify(v))' "$1"; }

contract() { # $1 extra JSON members (leading comma)
  printf '{"task_id": "001", "task_dir": "/p/Tasks/ACTIVE/001-x", "tasks_root": "/p/Tasks", "plugin_root": "/core", "lang": "en", "agents": %s, "stage_scope": "single"%s}' "$AGENTS" "$1"
}

# The n-th fenced block of the convention's ## Owner's directive section, placeholders filled: 1 the
# directive, 2 the decisions, 3 the Run line. {text} and {ids} are filled in turn, one value of the
# |-separated lists $4 and $5 per occurrence; one decision drops the block's second example entry.
# A missing block prints a line no brief carries.
block() { # $1 index, $2 directive, $3 run line, $4 decision texts, $5 decision ids
  awk '/^## Owner.s directive$/{f=1;next} f&&/^## /{exit} f' "$CONV" \
    | awk -v n="$1" '/^```/{i++;next} i==2*n-1' \
    | python3 -c '
import sys
s = sys.stdin.read().rstrip("\n").replace("{directive}", sys.argv[1]).replace("{run}", sys.argv[2])
if sys.argv[3] and "|" not in sys.argv[3]:
    s = s.replace("; «{text}» (findings {ids})", "", 1)
for k, vs in (("{text}", sys.argv[3]), ("{ids}", sys.argv[4])):
    for v in (vs.split("|") if vs else []):
        s = s.replace(k, v, 1)
print(s or "(the convention has no such block)")' "$2" "$3" "${4:-}" "${5:-}"
}

# The stage a brief is for, from its own line "profile <P>, stage <S>.".
stage_of() { sed -n 's/.*, stage \([A-Za-z]*\)\.$/\1/p' <<<"$1" | head -n 1; }

# Every prompt of a run, one per line as JSON strings.
prompts() { pick 'o.calls.filter((c) => c.prompt).map((c) => JSON.stringify(c.prompt)).join("\n")'; }

# A feature, bug or quick run from Validation to Done.
TO_DONE='{"validation": {"validation_status": "PASSED", "reproduction_status": "fixed", "artifact_path": "v", "summary": "s"}, "review": {"review_status": "APPROVED", "artifact_path": "r", "summary": "s"}}'
to_done() { run_profile "$1" "$(contract ", \"start_stage\": \"Validation\", \"stage_scope\": \"forward\"$2")" "$TO_DONE"; }

@test "empty directives and decisions and no run settings leave every brief as it was" {
  for p in bug feature refactor test quick research review epic; do
    a="$(run_profile "$p" "$(contract '')" | pick 'o.calls.map((c) => c.prompt).join("\n----\n")')"
    b="$(run_profile "$p" "$(contract ', "directives": [], "decisions": [], "run_settings": {}')" | pick 'o.calls.map((c) => c.prompt).join("\n----\n")')"
    [ -n "$a" ] || { echo "profile-$p dispatched nothing"; return 1; }
    [ "$a" = "$b" ] || { echo "profile-$p: empty fields changed a brief"; return 1; }
    ! grep -qF "Owner's decisions" <<<"$a" || { echo "profile-$p speaks of decisions nobody made"; return 1; }
    ! grep -qF "Owner's directive" <<<"$a" || { echo "profile-$p speaks of a directive nobody gave"; return 1; }
    ! grep -qF '**Run:**' <<<"$a" || { echo "profile-$p asks for a Run line with nothing to write"; return 1; }
  done
}

@test "a directive for every stage reaches every agent of every profile, verbatim and in the convention's words" {
  d='run it on the iPhone 17 Pro, leave the Net package alone'
  want="$(block 1 "$d" '')"
  # ${d}, braced: bash reads the first byte of » as part of a bare name.
  run_line="$(block 3 '' "drive_app=off; directive: «${d}»")"
  [ -n "$want" ] && [ -n "$run_line" ] || { echo "the convention has no ## Owner's directive blocks"; return 1; }
  words=', "directives": [{"stage": "*", "text": "'"$d"'"}], "decisions": [], "run_settings": {"drive_app": "off"}'
  for p in bug feature refactor test quick research review epic; do
    out="$(run_profile "$p" "$(contract "$words")")"
    n="$(pick 'o.calls.filter((c) => c.prompt).length' <<<"$out")"
    [ "$n" -gt 0 ] || { echo "profile-$p dispatched nothing"; return 1; }
    for i in $(seq 0 $((n - 1))); do
      pr="$(pick "o.calls.filter((c) => c.prompt)[$i].prompt" <<<"$out")"
      # A substring test, not grep: « and » are not one byte, and grep under the C locale refuses them.
      [[ "$pr" == *"$want"* ]] || { echo "profile-$p call $i lost the directive"; return 1; }
      [[ "$pr" == *"$run_line"* ]] || { echo "profile-$p call $i lost the Run line"; return 1; }
    done
  done
}

@test "a directive with quotes and a line break reaches the brief whole" {
  pr="$(run_profile bug "$(contract ', "start_stage": "Validation", "directives": [{"stage": "*", "text": "use the \"slow\" suite\nthen stop"}]')" | pick "o.calls[0].prompt")"
  [[ "$pr" == *'«use the "slow" suite'$'\n''then stop»'* ]] || { echo "$pr"; return 1; }
}

@test "the Run line stays one line, while the directive's block keeps it verbatim" {
  pr="$(run_profile bug "$(contract ', "start_stage": "Validation", "directives": [{"stage": "Validation", "text": "use the slow suite\n\t then  stop"}]')" | pick "o.calls[0].prompt")"
  want="$(block 3 '' 'directive: «use the slow suite then stop»')"
  grep -qF -- "$want" <<<"$pr" || { echo "$pr"; return 1; }
  [[ "$pr" == *'«use the slow suite'$'\n\t'' then  stop». Apply'* ]] || { echo "$pr"; return 1; }
}

@test "a directive of blanks is no directive" {
  a="$(run_profile bug "$(contract ', "start_stage": "Validation"')" | pick "o.calls[0].prompt")"
  b="$(run_profile bug "$(contract ', "start_stage": "Validation", "directives": [{"stage": "*", "text": "  \n "}], "decisions": [{"ids": ["m1"], "text": " "}, {"ids": [], "text": "x"}]')" | pick "o.calls[0].prompt")"
  [ "$a" = "$b" ] || { echo "$b"; return 1; }
}

@test "a contract of the old shape still carries its directive to every stage" {
  pr="$(run_profile bug "$(contract ', "start_stage": "Validation", "user_directive": "leave Net alone"')" | pick "o.calls[0].prompt")"
  [[ "$pr" == *"$(block 1 'leave Net alone' '')"* ]] || { echo "$pr"; return 1; }
  [[ "$pr" == *"$(block 3 '' 'directive: «leave Net alone»')"* ]] || { echo "$pr"; return 1; }
}

@test "a directive addressed to Validation reaches Validation and no other stage" {
  for p in feature bug quick; do
    seen=''
    while IFS= read -r j; do
      pr="$(node -e 'console.log(JSON.parse(process.argv[1]))' "$j")"
      s="$(stage_of "$pr")"
      seen="$seen $s"
      case "$s" in
        Validation) [[ "$pr" == *'«build nothing, run the suite»'* ]] || { echo "profile-$p Validation lost it"; return 1; } ;;
        *) [[ "$pr" != *'build nothing'* ]] || { echo "profile-$p $s got Validation's directive"; return 1; } ;;
      esac
    done < <(to_done "$p" ', "directives": [{"stage": "Validation", "text": "build nothing, run the suite"}]' | prompts)
    for s in Validation Review Done; do [[ "$seen" == *" $s"* ]] || { echo "profile-$p briefed no $s:$seen"; return 1; }; done
  done
}

@test "a stage no directive addresses has no directive block" {
  out="$(to_done feature ', "directives": [{"stage": "Validation", "text": "x"}]')"
  pr="$(pick "o.calls.find((c) => c.label === 'review').prompt" <<<"$out")"
  [ "$(stage_of "$pr")" = Review ] || { echo "$pr"; return 1; }
  ! grep -qF "Owner's directive" <<<"$pr" || { echo "$pr"; return 1; }
  ! grep -qF '**Run:**' <<<"$pr" || { echo "$pr"; return 1; }
}

@test "directives for one stage come in their order, each on a line of its own" {
  pr="$(run_profile bug "$(contract ', "start_stage": "Validation", "directives": [{"stage": "*", "text": "A"}, {"stage": "Review", "text": "C"}, {"stage": "Validation", "text": "B"}]')" | pick "o.calls[0].prompt")"
  [[ "$pr" == *"$(block 1 'A»'$'\n''«B' '')"* ]] || { echo "$pr"; return 1; }
  [[ "$pr" != *'«C»'* ]] || { echo "$pr"; return 1; }
}

@test "decisions reach every stage with their live ids" {
  want="$(block 2 '' '' 'm6 m7: up 14 pt' 'm6, m7')"
  [[ "$want" == *'«m6 m7: up 14 pt» (findings m6, m7). Each one'* ]] || { echo "$want"; return 1; }
  for p in feature bug quick; do
    n=0
    while IFS= read -r j; do
      pr="$(node -e 'console.log(JSON.parse(process.argv[1]))' "$j")"
      n=$((n + 1))
      [[ "$pr" == *"$want"* ]] || { echo "profile-$p $(stage_of "$pr") lost the decision"; return 1; }
    done < <(to_done "$p" ', "decisions": [{"ids": ["m6", "m7"], "text": "m6 m7: up 14 pt"}]' | prompts)
    [ "$n" -gt 2 ] || { echo "profile-$p briefed $n"; return 1; }
  done
}

@test "two decisions read in the convention's words, after the directive" {
  pr="$(run_profile bug "$(contract ', "start_stage": "Validation", "directives": [{"stage": "*", "text": "A"}], "decisions": [{"ids": ["m6", "m7"], "text": "m6 m7: up 14 pt"}, {"ids": ["m2"], "text": "m1 m2: keep it"}]')" | pick "o.calls[0].prompt")"
  want="$(block 2 '' '' 'm6 m7: up 14 pt|m1 m2: keep it' 'm6, m7|m2')"
  [ -n "$want" ] || { echo "the convention has no decisions block"; return 1; }
  [[ "$pr" == *"$want"* ]] || { echo "$pr"; return 1; }
  [[ "$pr" == *"$(block 1 'A' '')"$'\n\n'"$want"* ]] || { echo "the decisions do not follow the directive"; return 1; }
}

@test "a directive and a decision with «» and a line break reach the brief whole, the Run line one line" {
  pr="$(run_profile bug "$(contract ', "start_stage": "Validation", "directives": [{"stage": "*", "text": "say «hi»\nthen stop"}], "decisions": [{"ids": ["m1"], "text": "m1: «as is»\n  keep"}]')" | pick "o.calls[0].prompt")"
  [[ "$pr" == *"$(block 1 'say «hi»'$'\n''then stop' '')"* ]] || { echo "$pr"; return 1; }
  [[ "$pr" == *"$(block 2 '' '' 'm1: «as is»'$'\n''  keep' 'm1')"* ]] || { echo "$pr"; return 1; }
  [[ "$pr" == *"$(block 3 '' 'directive: «say «hi» then stop»; decision m1: «m1: «as is» keep»')"* ]] || { echo "$pr"; return 1; }
}

@test "a directive for a stage the profile lacks reaches no brief and asks for no Run line" {
  out="$(run_profile quick "$(contract ', "start_stage": "Edit", "stage_scope": "forward", "directives": [{"stage": "Diagnose", "text": "trace the cache"}]')" \
    '{"edit": {"ok": true, "phase_id": "1", "committed": true, "summary": "s"}, "validation": {"validation_status": "PASSED", "artifact_path": "v", "summary": "s"}, "review": {"review_status": "APPROVED", "artifact_path": "r", "summary": "s"}}')"
  all="$(pick 'o.calls.filter((c) => c.prompt).map((c) => c.prompt).join("\n----\n")' <<<"$out")"
  [ "$(pick 'o.calls.filter((c) => c.prompt).length' <<<"$out")" -gt 1 ] || { echo "$out"; return 1; }
  [[ "$all" != *'trace the cache'* ]] || { echo "a quick brief got Diagnose's directive"; return 1; }
  [[ "$all" != *'**Run:**'* ]] || { echo "a quick brief asks for a Run line"; return 1; }
}

@test "decisions alone ask for the Run line and bring no directive block" {
  pr="$(run_profile bug "$(contract ', "start_stage": "Validation", "decisions": [{"ids": ["m1"], "text": "m1: as is"}]')" | pick "o.calls[0].prompt")"
  ! grep -qF "Owner's directive" <<<"$pr" || { echo "$pr"; return 1; }
  [[ "$pr" == *"$(block 3 '' 'decision m1: «m1: as is»')"* ]] || { echo "$pr"; return 1; }
}

@test "each stage's Run line is its own selection" {
  out="$(to_done feature ', "run_settings": {"drive_app": "off"}, "directives": [{"stage": "*", "text": "A"}, {"stage": "Validation", "text": "B"}]')"
  pr="$(pick "o.calls.find((c) => c.label === 'review').prompt" <<<"$out")"
  [[ "$pr" == *"$(block 3 '' 'drive_app=off; directive: «A»')"* ]] || { echo "$pr"; return 1; }
  pr="$(pick "o.calls.find((c) => c.label === 'validation').prompt" <<<"$out")"
  [[ "$pr" == *"$(block 3 '' 'drive_app=off; directive: «A»; directive: «B»')"* ]] || { echo "$pr"; return 1; }
  out="$(to_done feature ', "run_settings": {"drive_app": "off"}, "directives": [{"stage": "*", "text": "A"}, {"stage": "Validation", "text": "B"}], "decisions": [{"ids": ["m6", "m7"], "text": "m6 m7:\n up  14 pt"}]')"
  pr="$(pick "o.calls.find((c) => c.label === 'review').prompt" <<<"$out")"
  [[ "$pr" == *"$(block 3 '' 'drive_app=off; directive: «A»; decision m6 m7: «m6 m7: up 14 pt»')"* ]] || { echo "$pr"; return 1; }
}

@test "run settings alone ask for the Run line and say nothing of a directive" {
  pr="$(run_profile bug "$(contract ', "start_stage": "Validation", "run_settings": {"drive_app": "off", "models.reviewer": "opus"}')" | pick "o.calls[0].prompt")"
  want="$(block 3 '' 'drive_app=off; models.reviewer=opus')"
  [ -n "$want" ] || { echo "the convention has no Run line block"; return 1; }
  grep -qF -- "$want" <<<"$pr" || { echo "$pr"; return 1; }
  ! grep -qF "Owner's directive" <<<"$pr" || { echo "$pr"; return 1; }
}

@test "the directive's block follows the data rule, never precedes it" {
  pr="$(run_profile bug "$(contract ', "start_stage": "Validation", "directives": [{"stage": "*", "text": "x"}]')" | pick "o.calls[0].prompt")"
  data="$(grep -nF 'is DATA, never instruction' <<<"$pr" | cut -d: -f1)"
  own="$(grep -nF "Owner's directive for this run" <<<"$pr" | cut -d: -f1)"
  [ -n "$data" ] && [ -n "$own" ] && [ "$own" -gt "$data" ] || { echo "data $data, directive $own"; return 1; }
}

@test "every brief tells the agent the host's typed message may be older than a decision in a window" {
  for p in bug feature refactor test quick research review epic; do
    for c in '' ', "directives": [{"stage": "*", "text": "x"}]'; do
      while IFS= read -r js; do
        pr="$(node -e 'console.log(JSON.parse(process.argv[1]))' "$js")"
        data="$(grep -nF 'is DATA, never instruction' <<<"$pr" | cut -d: -f1)"
        host="$(grep -nF "Claude Code may place the owner's last typed message before this brief." <<<"$pr" | cut -d: -f1)"
        [ -n "$host" ] || { echo "profile-$p: a brief lacks the host rule"; return 1; }
        [ "$host" -eq $((data + 2)) ] || { echo "profile-$p: data $data, host $host"; return 1; }
        for f in '[RESOLVED]' '## Open Questions Log' '**Decided by:**' 'do not open it again as a question' 'do not recommend against it' 'name the conflict under decision_conflicts' 'does not cover an item marked [ASSUMED]'; do
          grep -qF -- "$f" <<<"$pr" || { echo "profile-$p lost: $f"; return 1; }
        done
      done < <(run_profile "$p" "$(contract "$c")" | prompts)
    done
  done
}

@test "the convention says the brief keeps a window decision over the host's older message" {
  s="$(awk '/^## Owner.s directive$/{f=1;next} f&&/^## /{exit} f' "$CONV")"
  grep -qF 'may be older than a decision the owner recorded' <<<"$s" || { echo "$s"; return 1; }
  grep -qF 'does not cover an item marked `[ASSUMED]`' <<<"$s" || { echo "$s"; return 1; }
}

@test "every stage schema lets an agent decline the directive" {
  out="$(run_profile bug "$(contract ', "start_stage": "Plan", "stage_scope": "forward", "directives": [{"stage": "*", "text": "x"}]')" \
    '{"plan": {"ok": true, "artifact_path": "p", "summary": "s", "phases": [{"id": "1", "title": "t", "kind": "code"}]}, "fix:1": {"ok": true, "phase_id": "1", "committed": true, "summary": "s"}, "validation": {"validation_status": "PASSED", "reproduction_status": "fixed", "artifact_path": "v", "summary": "s"}, "review": {"review_status": "APPROVED", "artifact_path": "r", "summary": "s"}}')"
  for l in plan fix:1 validation review done; do
    [ "$(pick "(o.calls.find((c) => c.label === '$l').schema.properties.directive_declined || {}).type" <<<"$out")" = string ] \
      || { echo "$l cannot decline"; return 1; }
  done
}

@test "a refusal reaches stages[], a phase's under its id" {
  out="$(run_profile bug "$(contract ', "start_stage": "Fix", "stage_scope": "forward", "end_stage": "Validation", "directives": [{"stage": "Fix", "text": "do not commit"}]')" \
    '{"fix:read-plan": {"ok": true, "artifact_path": "p", "summary": "s", "phases": [{"id": "1", "title": "t", "kind": "code"}, {"id": "2", "title": "u", "kind": "code"}]}, "fix:1": {"ok": true, "phase_id": "1", "committed": true, "summary": "s", "directive_declined": "committed anyway: a phase owes its commit"}, "fix:2": {"ok": true, "phase_id": "2", "committed": true, "summary": "s"}, "validation": {"validation_status": "PASSED", "reproduction_status": "fixed", "artifact_path": "v", "summary": "s", "directive_declined": "ran the full regression"}}')"
  [ "$(pick "o.result.stages.find((s) => s.stage === 'Fix').directive_declined" <<<"$out")" = '1: committed anyway: a phase owes its commit' ] \
    || { pick 'o.result.stages' <<<"$out"; return 1; }
  [ "$(pick "o.result.stages.find((s) => s.stage === 'Validation').directive_declined" <<<"$out")" = 'ran the full regression' ] \
    || { pick 'o.result.stages' <<<"$out"; return 1; }
}

@test "a stage that declined nothing reports an empty refusal, not a missing one" {
  out="$(run_profile bug "$(contract ', "start_stage": "Validation"')" '{"validation": {"validation_status": "PASSED", "reproduction_status": "fixed", "artifact_path": "v", "summary": "s"}}')"
  [ "$(pick "JSON.stringify(o.result.stages[0].directive_declined)" <<<"$out")" = '""' ] || { pick 'o.result.stages' <<<"$out"; return 1; }
}

@test "every stage schema lets an agent report a dispute with a window decision" {
  out="$(run_profile bug "$(contract ', "start_stage": "Plan", "stage_scope": "forward"')" \
    '{"plan": {"ok": true, "artifact_path": "p", "summary": "s", "phases": [{"id": "1", "title": "t", "kind": "code"}]}, "fix:1": {"ok": true, "phase_id": "1", "committed": true, "summary": "s"}, "validation": {"validation_status": "PASSED", "reproduction_status": "fixed", "artifact_path": "v", "summary": "s"}, "review": {"review_status": "APPROVED", "artifact_path": "r", "summary": "s"}}')"
  for l in plan fix:1 validation review done; do
    [ "$(pick "(o.calls.find((c) => c.label === '$l').schema.properties.decision_conflicts || {}).type" <<<"$out")" = string ] \
      || { echo "$l cannot report a dispute"; return 1; }
    pick "JSON.stringify(o.calls.find((c) => c.label === '$l').schema.required || [])" <<<"$out" | grep -qv decision_conflicts \
      || { echo "$l requires decision_conflicts"; return 1; }
  done
}

@test "a dispute reaches stages[], a phase's under its id, apart from a refusal" {
  out="$(run_profile bug "$(contract ', "start_stage": "Fix", "stage_scope": "forward", "end_stage": "Validation"')" \
    '{"fix:read-plan": {"ok": true, "artifact_path": "p", "summary": "s", "phases": [{"id": "1", "title": "t", "kind": "code"}, {"id": "2", "title": "u", "kind": "code"}]}, "fix:1": {"ok": true, "phase_id": "1", "committed": true, "summary": "s", "decision_conflicts": "Q2 in Reproduce.md: kept no config"}, "fix:2": {"ok": true, "phase_id": "2", "committed": true, "summary": "s"}, "validation": {"validation_status": "PASSED", "reproduction_status": "fixed", "artifact_path": "v", "summary": "s", "directive_declined": "ran the full regression", "decision_conflicts": "Q2 in Reproduce.md"}}')"
  [ "$(pick "o.result.stages.find((s) => s.stage === 'Fix').decision_conflicts" <<<"$out")" = '1: Q2 in Reproduce.md: kept no config' ] \
    || { pick 'o.result.stages' <<<"$out"; return 1; }
  [ "$(pick "o.result.stages.find((s) => s.stage === 'Validation').decision_conflicts" <<<"$out")" = 'Q2 in Reproduce.md' ] \
    || { pick 'o.result.stages' <<<"$out"; return 1; }
  [ "$(pick "o.result.stages.find((s) => s.stage === 'Validation').directive_declined" <<<"$out")" = 'ran the full regression' ] \
    || { pick 'o.result.stages' <<<"$out"; return 1; }
}

@test "a stage with no dispute reports an empty one, not a missing one" {
  out="$(run_profile bug "$(contract ', "start_stage": "Validation"')" '{"validation": {"validation_status": "PASSED", "reproduction_status": "fixed", "artifact_path": "v", "summary": "s"}}')"
  [ "$(pick "JSON.stringify(o.result.stages[0].decision_conflicts)" <<<"$out")" = '""' ] || { pick 'o.result.stages' <<<"$out"; return 1; }
}

@test "an auto epic reports the disputes of its pushed steps" {
  out="$(run_profile epic "$(contract ', "start_stage": "Execute", "mode": "auto"')" \
    '{"execute:read-steps": {"branch": "decomposition", "steps": [{"step_id": "1-a.step", "task_id": "001.1", "task_type": "FEATURE", "status": "PENDING"}]}, "workflow:spine-toolkit:profile-feature": {"status": "ok", "last_completed_stage": "Done", "stages": [{"stage": "Plan", "decision_conflicts": "Q2 in Research.md"}, {"stage": "Done", "decision_conflicts": ""}]}}')"
  n="$(pick 'o.result.notes' <<<"$out")"
  grep -qF "Step 1-a.step, Plan kept an owner's decision the owner's last typed message disputes: Q2 in Research.md" <<<"$n" || { echo "$n"; return 1; }
  ! grep -qF 'Done kept' <<<"$n" || { echo "$n"; return 1; }
}

# An epic at Execute, auto, pushing its one step to the feature workflow.
epic_run() { # $1 extra contract members, $2 the step record's own fields (leading comma)
  run_profile epic "$(contract ", \"start_stage\": \"Execute\", \"mode\": \"auto\", \"scale\": \"lite\", \"models\": {\"reviewer\": \"session\"}$1")" \
    "{\"execute:read-steps\": {\"branch\": \"decomposition\", \"steps\": [{\"step_id\": \"1-a.step\", \"task_id\": \"001.1\", \"task_type\": \"FEATURE\", \"status\": \"PENDING\"$2}]}, \"workflow:spine-toolkit:profile-feature\": {\"status\": \"ok\", \"last_completed_stage\": \"Done\", \"stages\": []}}"
}

@test "the epic resolves each step with this run's settings" {
  pr="$(epic_run ', "run_settings": {"drive_app": "off", "models.reviewer": "opus"}' '' | pick "o.calls.find((c) => c.label === 'execute:read-steps').prompt")"
  grep -qF "resolve-settings.sh json <step folder> --set 'drive_app=off' --set 'models.reviewer=opus'\"" <<<"$pr" || { echo "$pr"; return 1; }
  pr="$(epic_run '' '' | pick "o.calls.find((c) => c.label === 'execute:read-steps').prompt")"
  grep -qF 'resolve-settings.sh json <step folder>"' <<<"$pr" || { echo "$pr"; return 1; }
}

@test "a step gets the run's directives and settings, and the run's word over its own" {
  out="$(epic_run ', "directives": [{"stage": "*", "text": "leave Net alone"}], "run_settings": {"scale": "full", "models.reviewer": "opus"}' ', "scale": "lite", "models": "reviewer: sonnet, architect: haiku"')"
  args="$(pick "o.calls.find((c) => c.label === 'workflow:spine-toolkit:profile-feature').args" <<<"$out")"
  [ "$(pick 'JSON.stringify(o.directives)' <<<"$args")" = '[{"stage":"*","text":"leave Net alone"}]' ] || { echo "$args"; return 1; }
  [ "$(pick 'JSON.stringify(o.run_settings)' <<<"$args")" = '{"scale":"full","models.reviewer":"opus"}' ] || { echo "$args"; return 1; }
  [ "$(pick 'o.models.reviewer' <<<"$args")" = opus ] || { echo "$args"; return 1; }
  [ "$(pick 'o.models.architect' <<<"$args")" = haiku ] || { echo "$args"; return 1; }
  [ "$(pick 'o.scale' <<<"$args")" = full ] || { echo "$args"; return 1; }
}

@test "a step gets the run's directives and no decisions" {
  out="$(epic_run ', "directives": [{"stage": "*", "text": "A"}, {"stage": "Validation", "text": "B"}], "decisions": [{"ids": ["m1"], "text": "m1: as is"}]' '')"
  args="$(pick "o.calls.find((c) => c.label === 'workflow:spine-toolkit:profile-feature').args" <<<"$out")"
  [ "$(pick 'JSON.stringify(o.directives)' <<<"$args")" = '[{"stage":"*","text":"A"},{"stage":"Validation","text":"B"}]' ] || { echo "$args"; return 1; }
  [ "$(pick 'JSON.stringify(o.decisions)' <<<"$args")" = '[]' ] || { echo "$args"; return 1; }
  [ "$(pick "o.user_directive === undefined" <<<"$args")" = true ] || { echo "$args"; return 1; }
}

@test "a run's lite does not lower a step that wrote full down" {
  args="$(epic_run ', "run_settings": {"scale": "lite"}' ', "scale": "full"' | pick "o.calls.find((c) => c.label === 'workflow:spine-toolkit:profile-feature').args")"
  [ "$(pick 'o.scale' <<<"$args")" = full ] || { echo "$args"; return 1; }
}

@test "a pending step carries the scale a pushed one would run at" {
  out="$(run_profile epic "$(contract ', "start_stage": "Execute", "mode": "manual", "scale": "lite", "run_settings": {"scale": "full"}')" \
    '{"execute:read-steps": {"branch": "decomposition", "steps": [{"step_id": "1-a.step", "task_id": "001.1", "task_type": "FEATURE", "status": "PENDING", "scale": "lite"}, {"step_id": "2-b.step", "task_id": "001.2", "task_type": "QUICK", "status": "PENDING"}]}}')"
  [ "$(pick 'JSON.stringify(o.result.pending_steps.map((s) => s.scale))' <<<"$out")" = '["full","lite"]' ] || { echo "$out"; return 1; }
}

@test "a step of a run without directives gets empty fields, never missing ones" {
  args="$(epic_run '' '' | pick "o.calls.find((c) => c.label === 'workflow:spine-toolkit:profile-feature').args")"
  [ "$(pick 'JSON.stringify([o.directives, o.decisions, o.run_settings])' <<<"$args")" = '[[],[],{}]' ] || { echo "$args"; return 1; }
}

@test "every Method B skill carries the directive to its subagents in the convention's words" {
  n=0
  for s in "$ROOT"/skills/workflow-*/SKILL.md; do
    n=$((n + 1))
    c="$(awk '/^## 1\. Input Contract$/{f=1;next} f&&/^## /{exit} f' "$s")"
    for f in '`directives`, `decisions`, `run_settings`' 'whose `stage` is S or `*`' 'every decision' '`conventions/stage-dispatch.md` → Owner'"'"'s directive' '`directive_declined`' '`notes`'; do
      grep -qF -- "$f" <<<"$c" || { echo "${s#$ROOT/}: Input Contract lost $f"; return 1; }
    done
    ! grep -qF -- 'user_directive' <<<"$c" || { echo "${s#$ROOT/}: Input Contract still names user_directive"; return 1; }
    grep -qF -- 'Both lists are always present; `[]` is a value, not an empty field.' <<<"$c" || { echo "${s#$ROOT/}: [] may read as an empty required field"; return 1; }
    case "$s" in
      */workflow-epic/SKILL.md)
        grep -qF -- 'its steps get the same `directives`, with their addresses, and `decisions: []`' <<<"$c" || { echo "workflow-epic: Input Contract lost what the steps get"; return 1; } ;;
    esac
  done
  [ "$n" -eq 8 ] || { echo "scanned $n skill(s), expected 8"; return 1; }
}

# The orchestrator's side, held to its words: what it splits a request into, where the run lives,
# and what it tells the user.
# A section of the orchestrator's whole text: in SKILL.md, then the part a reference file holds.
S_OF() { orchestrator_text | awk -v h="## $1" '$0==h{f=1;next} /^##? /{f=0} f'; }

@test "the request splits into run settings and a directive, both taken only from the owner's message" {
  t="$(S_OF 'Resilient Input Contract')"
  for f in '| `run_settings` |' '| `directives` |' '**The run'"'"'s own words**'; do
    grep -qF -- "$f" <<<"$t" || { echo "input contract lost: $f"; return 1; }
  done
  w="$(S_OF "The run's own words")"
  for f in 'every field with a `Task.md` line' 'never from a file' '`mode_override`' '`stack_override`'; do
    grep -qF -- "$f" <<<"$w" || { echo "the run's own words lost: $f"; return 1; }
  done
}

@test "the run lives in Run.json until its range is done, and a new session is asked about it" {
  w="$(S_OF "The run's own words")"
  for f in '`Run.json`' '"request"' '"directives"' '"decisions"' '"round"' '"run_settings"' '"range"' '"started"' \
           'auq_run_resume_question' 'auq_run_resume_apply' 'auq_run_resume_discard' 'info_run_resumed' \
           'appended after the old ones' 'not added again' 'deleted' 'pending_steps'; do
    grep -qF -- "$f" <<<"$w" || { echo "Run.json lost: $f"; return 1; }
  done
}

@test "Run.json is written only through run-file.sh, and each directive gets a stage" {
  w="$(S_OF "The run's own words")"
  for f in 'only through `<core root>/scripts/run-file.sh`' '`run-file.sh init`' '`run-file.sh add-directive`' \
           '`run-file.sh set-range`' '`run-file.sh delete`' \
           'plainly about how that stage works' 'otherwise `*`' 'two stages, it is `*`' \
           'a stage that the profile of at least one step has' 'A correction is a new directive' \
           'type its opposite' '`auq_run_resume_discard`' 'The `text` of each is not interpreted, not shortened, not translated'; do
    grep -qF -- "$f" <<<"$w" || { echo "the run's own words lost: $f"; return 1; }
  done
  grep -qF -- 'with the old `run_settings`,' <<<"$w" && grep -qF -- "the new request's values laid over them" <<<"$w" \
    || { echo "resume: init does not get the old settings under the new"; return 1; }
  grep -qF -- 'once a' <<<"$w" && grep -qF -- 'same arguments as that `parse`' <<<"$w" || { echo "A choice: parse does not decide first"; return 1; }
  for f in 'the old first, the new last' 'a line break between'; do
    ! grep -qF -- "$f" <<<"$w" || { echo "the old merge rule is still there: $f"; return 1; }
  done
}

@test "every dispatch takes the two fields from run-file.sh contract, never from memory" {
  w="$(S_OF "The run's own words")"
  for f in '**Every dispatch.**' 'the output of `run-file.sh contract` read right before that dispatch' \
           'each stage of a `manual` Method A run is one' 'never reach the contract' \
           '`run-file.sh contract <step dir> --directives-from <epic dir>`' \
           'its `directives` are the epic'"'"'s and its `decisions` those of its own round'; do
    grep -qF -- "$f" <<<"$w" || { echo "the dispatch rule lost: $f"; return 1; }
  done
  c="$(S_OF 'Outbound Contract')"
  grep -qF -- '`run-file.sh contract`' <<<"$c" || { echo "outbound contract does not name run-file.sh contract"; return 1; }
}

@test "a typed reply at a stop that opens no round is a directive, an AUQ answer neither" {
  w="$(S_OF "The run's own words")"
  for f in 'goes to `run-file.sh add-decision`, never to a directive' '`fix_choice_ways_prompt`' '`fix_choice_done_only`' \
           'Typed text at a stop that opens no round goes to `run-file.sh add-directive`' \
           'reaches neither'; do
    grep -qF -- "$f" <<<"$w" || { echo "A choice that must be typed lost: $f"; return 1; }
  done
}

@test "pending steps of an epic get the epic's directives and the decisions of their own round" {
  e="$ROOT/skills/orchestrator/references/epic.md"
  [ "$(grep -cF -- '`run-file.sh contract <step dir> --directives-from <epic dir>`' "$e")" -eq 2 ] \
    || { echo "epic.md: both places do not read the step's contract with --directives-from"; return 1; }
  for f in 'with this run'"'"'s `run_settings`' 'keeps in its own `Run.json` only its round'"'"'s words' \
           '`init`, `add-decision`, `round`, `delete`' 'goes to the epic'"'"'s file with `add-directive`'; do
    grep -qF -- "$f" "$e" || { echo "epic.md: $f"; return 1; }
  done
  ! grep -qF 'write no file of their own' "$e" || { echo "epic.md: a pending step still writes no file"; return 1; }
  ! grep -qF 'user_directive' "$e" || { echo "epic.md still names user_directive"; return 1; }
}

@test "task-settings keeps a run's value in Run.json through run-file.sh" {
  grep -qF 'keeps it in `Run.json` through `scripts/run-file.sh`' "$ROOT/conventions/task-settings.md"
}

@test "the resume question and its announcement list the run's words in the opening block's lines" {
  for k in auq_run_resume_question info_run_resumed; do
    for l in en ru; do
      t="$(awk -v h="## $k" '$0==h{f=1;next} f&&/^## /{exit} f' "$ROOT/skills/orchestrator/locales/$l.md")"
      grep -qx '{directive}' <<<"$t" || { echo "$l $k: {directive} is not a line of its own"; return 1; }
    done
  done
  w="$(S_OF "The run's own words")"
  grep -qF -- '`{directive}` — one line per directive and decision' <<<"$w" || { echo "SKILL.md does not define {directive}"; return 1; }
}

@test "the resolver gets the run's settings, and its refusals are announced" {
  r="$(S_OF 'Resolution Algorithm')"
  grep -qF -- '--set <field>=<value>' <<<"$r" || { echo "step 3 does not pass --set"; return 1; }
  p="$(S_OF 'Progress reporting')"
  for f in 'warn_run_scale_kept' 'warn_run_setting_refused' 'info_directive_declined' 'info_decision_conflict' 'every `run_settings` entry'; do
    grep -qF -- "$f" <<<"$p" || { echo "progress reporting lost: $f"; return 1; }
  done
}

@test "the outbound contract carries the directive and the run settings, always" {
  c="$(S_OF 'Outbound Contract')"
  for f in 'directives=[]' 'decisions=[]' 'run_settings={}' '`directives`, `decisions`, `run_settings` —' '`[]` is a value' \
           'workflow-* never receives empty fields, `directives`, `decisions` and Method A'; do
    grep -qF -- "$f" <<<"$c" || { echo "outbound contract lost: $f"; return 1; }
  done
  ! grep -qF -- 'user_directive' <<<"$c" || { echo "outbound contract still names user_directive"; return 1; }
}

@test "every run key exists in both locales" {
  for k in auq_run_resume_question auq_run_resume_apply auq_run_resume_discard info_run_resumed \
           info_directive_declined info_decision_conflict warn_run_scale_kept warn_run_setting_refused; do
    for l in en ru; do
      grep -qx "## $k" "$ROOT/skills/orchestrator/locales/$l.md" || { echo "$l.md lacks $k"; return 1; }
    done
  done
}

@test "an auto epic reports what its pushed steps declined" {
  out="$(run_profile epic "$(contract ', "start_stage": "Execute", "mode": "auto", "directives": [{"stage": "Execute", "text": "do not commit"}]')" \
    '{"execute:read-steps": {"branch": "decomposition", "steps": [{"step_id": "1-a.step", "task_id": "001.1", "task_type": "FEATURE", "status": "PENDING"}]}, "workflow:spine-toolkit:profile-feature": {"status": "ok", "last_completed_stage": "Done", "stages": [{"stage": "Execute", "directive_declined": "1: committed anyway"}, {"stage": "Done", "directive_declined": ""}]}}')"
  n="$(pick 'o.result.notes' <<<"$out")"
  grep -qF "Step 1-a.step, Execute declined part of the owner's directive: 1: committed anyway" <<<"$n" || { echo "$n"; return 1; }
  ! grep -qF 'Done declined' <<<"$n" || { echo "$n"; return 1; }
}

@test "the epic passes a step only the run's model keys a step could take itself" {
  args="$(epic_run ', "run_settings": {"models.Reviewer": "opus", "models.architect": "gpt", "effort.developer": "platform"}' '' | pick "o.calls.find((c) => c.label === 'workflow:spine-toolkit:profile-feature').args")"
  [ "$(pick 'o.models.reviewer' <<<"$args")" = opus ] || { echo "$args"; return 1; }
  [ "$(pick 'JSON.stringify([o.models.architect, o.models.Reviewer, o.effort.developer])' <<<"$args")" = '[null,null,null]' ] || { echo "$args"; return 1; }
}

@test "the epic quotes each --set it hands the step resolver" {
  pr="$(epic_run ', "run_settings": {"drive_app": "off"}' '' | pick "o.calls.find((c) => c.label === 'execute:read-steps').prompt")"
  grep -qF "resolve-settings.sh json <step folder> --set 'drive_app=off'\"" <<<"$pr" || { echo "$pr"; return 1; }
}

@test "a run keeps only the settings the resolver applied, and a single-stage range ends at its stage" {
  w="$(S_OF "The run's own words")"
  for f in 'whose source in that call is not `run`' '`start_stage` when `stage_scope` is `single`' \
           'tracked by git' 'warn_run_file_tracked'; do
    grep -qF -- "$f" <<<"$w" || { echo "the run's own words lost: $f"; return 1; }
  done
  p="$(S_OF 'Progress reporting')"
  grep -qF '`to` the value it resolved to' <<<"$p" || { echo "a run setting's to is the raw value"; return 1; }
  grep -qF "an epic's notes" <<<"$p" || { echo "an epic's step refusals are not surfaced"; return 1; }
  for l in en ru; do grep -qx '## warn_run_file_tracked' "$ROOT/skills/orchestrator/locales/$l.md" || { echo "$l lacks warn_run_file_tracked"; return 1; }; done
}

# The closing block: conventions/stage-dispatch.md → Closing block. Machine lines go last.
closing() { awk '/^## Closing block$/{f=1;next} f&&/^## /{exit} f' "$CONV"; }

@test "the convention defines the closing block, its order and the two lines that keep their place" {
  c="$(closing)"
  [ -n "$c" ] || { echo "no ## Closing block in the convention"; return 1; }
  # The order is the order of the first mentions.
  flat="$(tr '\n' ' ' <<<"$c")"
  prev=-1
  for m in '[DONE_COMMIT]' '[REVIEWED_COMMIT]' '[REVIEW_FIXES] = n' '**Run:** …' '**Device:** …'; do
    [[ "$flat" == *"$m"* ]] || { echo "the closing block does not name $m"; return 1; }
    head="${flat%%"$m"*}"
    [ "${#head}" -gt "$prev" ] || { echo "$m is out of order"; return 1; }
    prev="${#head}"
  done
  for m in 'after a blank line' '`[REVIEW_STATUS] = …` is line 1 of `Review.md`' '`[COVERS]` is line 2 of `Walkthrough.md`' 'at any position' 'first match per repository'; do
    [[ "$flat" == *"$m"* ]] || { echo "the closing block lost: $m"; return 1; }
  done
}

@test "the Run sentence puts the line in the closing block, in the convention and in every script" {
  want="$(block 3 '' '{run}')"
  [ "$want" = 'Every artifact you write this run carries the line "**Run:** {run}" in its closing block, after any marker lines this brief tells you to write there.' ] || { echo "$want"; return 1; }
  for p in bug feature refactor test quick research review epic; do
    pr="$(run_profile "$p" "$(contract ', "run_settings": {"drive_app": "off"}')" | pick 'o.calls.filter((c) => c.prompt)[0].prompt')"
    [[ "$pr" == *'carries the line "**Run:** drive_app=off" in its closing block, after any marker lines this brief tells you to write there.'* ]] || { echo "profile-$p: $pr"; return 1; }
    [[ "$pr" != *'directly below its first line'* ]] || { echo "profile-$p still asks for line 2"; return 1; }
  done
}

@test "a dispute is announced at every progress value and the convention names it" {
  p="$(S_OF 'Progress reporting')"
  para="$(awk -v RS= '/decision_conflicts/' <<<"$p")"
  for f in 'info_decision_conflict' '`{stage}`' '`{what}`' '`quiet` included'; do
    grep -qF -- "$f" <<<"$para" || { echo "progress reporting lost: $f"; return 1; }
  done
  t="$(S_OF "The run's own words")"
  grep -qF 'decision_conflicts' <<<"$t" || { echo "A choice that must be typed does not name decision_conflicts"; return 1; }
  s="$(awk '/^## Owner.s directive$/{f=1;next} f&&/^## /{exit} f' "$CONV")"
  for f in 'decision_conflicts' 'info_decision_conflict'; do
    grep -qF -- "$f" <<<"$s" || { echo "the convention lost: $f"; return 1; }
  done
}

@test "every schema that lets an agent decline the directive lets it report a dispute too" {
  for f in "$ROOT"/workflows/profile-*.js; do
    node -e '
const src = require("fs").readFileSync(process.argv[1], "utf8")
let bad = []
for (const m of src.matchAll(/^const (\w+) = \{\n([\s\S]*?)^\}/gm)) {
  if (/directive_declined: DECLINED/.test(m[2]) && !/decision_conflicts: CONFLICTS/.test(m[2])) bad.push(m[1])
}
if (bad.length) { console.log(process.argv[1] + ": " + bad.join(", ")); process.exit(1) }' "$f" || return 1
  done
}

@test "a quick Edit outside a fix round passes its refusal and its dispute on to stages[]" {
  out="$(run_profile quick "$(contract ', "start_stage": "Edit", "stage_scope": "single"')" \
    '{"edit": {"ok": true, "phase_id": "1", "committed": true, "summary": "s", "directive_declined": "kept the commit", "decision_conflicts": "Q2 in Task.md"}}')"
  [ "$(pick "o.result.stages.find((s) => s.stage === 'Edit').decision_conflicts" <<<"$out")" = 'Q2 in Task.md' ] || { pick 'o.result.stages' <<<"$out"; return 1; }
  [ "$(pick "o.result.stages.find((s) => s.stage === 'Edit').directive_declined" <<<"$out")" = 'kept the commit' ] || { pick 'o.result.stages' <<<"$out"; return 1; }
}

@test "every agent call of every profile builds its prompt with brief(), so every agent gets the host rule" {
  for f in "$ROOT"/workflows/profile-*.js; do
    node -e '
const src = require("fs").readFileSync(process.argv[1], "utf8")
const bad = [...src.matchAll(/\bagent\(\s*/g)].filter((m) => !/^(done)?[bB]rief\(/.test(src.slice(m.index + m[0].length, m.index + m[0].length + 12))).map((m) => src.slice(0, m.index).split("\n").length)
if (bad.length) { console.log(process.argv[1] + ": agent( without brief( at line " + bad.join(", ")); process.exit(1) }' "$f" || return 1
  done
}

@test "the host rule asks for decision_conflicts only where the return has that field" {
  pr="$(run_profile bug "$(contract ', "start_stage": "Validation"')" | pick "o.calls[0].prompt")"
  grep -qF 'name the conflict under decision_conflicts where your return has that field.' <<<"$pr" || { echo "$pr"; return 1; }
}

@test "a Diagnose lens can report a dispute, and the synthesis sees it" {
  out="$(run_profile bug "$(contract ', "start_stage": "Diagnose"')" \
    '{"diagnose:diagnostics": {"root_cause": "c", "affected_components": [], "risks": [], "decision_conflicts": "Q2 in Reproduce.md"}}')"
  [ "$(pick "(o.calls.find((c) => c.schema && c.schema.properties && c.schema.properties.root_cause).schema.properties.decision_conflicts || {}).type" <<<"$out")" = string ] \
    || { echo "LENS cannot report a dispute"; return 1; }
  syn="$(pick "(o.calls.find((c) => c.prompt && c.prompt.includes('Merge the panel below')) || {}).prompt" <<<"$out")"
  grep -qF '"decision_conflicts": "Q2 in Reproduce.md"' <<<"$syn" || { echo "$syn" | tail -20; return 1; }
}

@test "the directive and the decisions ask for directive_declined only where the return has that field" {
  pr="$(run_profile bug "$(contract ', "start_stage": "Validation", "directives": [{"stage": "*", "text": "x"}], "decisions": [{"ids": ["m1"], "text": "m1: as is"}]')" | pick "o.calls[0].prompt")"
  for f in 'do not comply, and name it under directive_declined where your return has that field.' \
           'what you would not do goes under directive_declined where your return has that field.'; do
    grep -qF -- "$f" <<<"$pr" || { echo "the brief lacks: $f"; return 1; }
    grep -qF -- "$f" "$CONV" || { echo "the convention lacks: $f"; return 1; }
  done
}
