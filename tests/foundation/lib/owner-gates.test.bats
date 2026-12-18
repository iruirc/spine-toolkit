#!/usr/bin/env bats
# changed: sweep workflows skills
# A gate of the run reaches every stage agent in the words conventions/stage-dispatch.md gives it:
# one sentence per gate, the Run line for the allowed ones, and nothing at all with no gates.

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

# The n-th fenced block of the convention's ## Owner's directive section, placeholders filled: 3 the
# Run line ({run}), 4 and 5 the gate sentences ({gate}). A missing block prints a line no brief carries.
block() { # $1 index, $2 gate, $3 run line
  awk '/^## Owner.s directive$/{f=1;next} f&&/^## /{exit} f' "$CONV" \
    | awk -v n="$1" '/^```/{i++;next} i==2*n-1' \
    | python3 -c '
import sys
s = sys.stdin.read().rstrip("\n").replace("{gate}", sys.argv[1]).replace("{run}", sys.argv[2])
print(s or "(the convention has no such block)")' "$2" "${3:-}"
}

# Every prompt of a run, one per line as JSON strings.
prompts() { pick 'o.calls.filter((c) => c.prompt).map((c) => JSON.stringify(c.prompt)).join("\n")'; }

# An epic at Execute, auto, pushing its one step to the feature workflow.
epic_run() { # $1 extra contract members
  run_profile epic "$(contract ", \"start_stage\": \"Execute\", \"mode\": \"auto\", \"scale\": \"lite\", \"models\": {\"reviewer\": \"session\"}$1")" \
    '{"execute:read-steps": {"branch": "decomposition", "steps": [{"step_id": "1-a.step", "task_id": "001.1", "task_type": "FEATURE", "status": "PENDING"}]}, "workflow:spine-toolkit:profile-feature": {"status": "ok", "last_completed_stage": "Done", "stages": []}}'
}

@test "an allowed gate reaches every agent of every profile in the convention's words" {
  g='ask me before using the phone'
  want="$(block 4 "$g")"; run_line="$(block 3 '' "gate: «${g}»")"
  [[ "$want" != "(the convention"* ]] || { echo "$want"; return 1; }
  for p in bug feature refactor test quick research review epic; do
    n=0
    while IFS= read -r js; do
      n=$((n + 1))
      pr="$(node -e 'console.log(JSON.parse(process.argv[1]))' "$js")"
      [[ "$pr" == *"$want"* ]] || { echo "profile-$p lost the allowed gate"; return 1; }
      [[ "$pr" == *"$run_line"* ]] || { echo "profile-$p lost the Run line"; return 1; }
    done < <(run_profile "$p" "$(contract ', "gates": [{"text": "'"$g"'", "allowed": true}]')" | prompts)
    [ "$n" -gt 0 ] || { echo "profile-$p dispatched nothing"; return 1; }
  done
}

@test "an allowed and an unasked gate each get their sentence, only the allowed one the Run line" {
  pr="$(run_profile bug "$(contract ', "start_stage": "Validation", "gates": [{"text": "a", "allowed": true}, {"text": "b", "allowed": false}]')" | pick 'o.calls[0].prompt')"
  [[ "$pr" == *"$(block 4 a)"* ]] && [[ "$pr" == *"$(block 5 b)"* ]] || { echo "$pr"; return 1; }
  [[ "$pr" == *'**Run:** gate: «a»"'* ]] || { echo "$pr"; return 1; }
}

@test "an unasked gate alone asks for no Run line" {
  pr="$(run_profile bug "$(contract ', "start_stage": "Validation", "gates": [{"text": "b", "allowed": false}]')" | pick 'o.calls[0].prompt')"
  [[ "$pr" == *"$(block 5 b)"* ]] || { echo "$pr"; return 1; }
  [[ "$pr" != *'**Run:**'* ]] || { echo "$pr"; return 1; }
}

@test "no gates leave every brief as it was" {
  a="$(run_profile bug "$(contract ', "start_stage": "Validation"')" | prompts)"
  b="$(run_profile bug "$(contract ', "start_stage": "Validation", "gates": []')" | prompts)"
  [ -n "$a" ] && [ "$a" = "$b" ]
  ! grep -qF 'Owner gate' <<<"$a"
}

@test "a pushed epic step gets the run's gates" {
  out="$(epic_run ', "gates": [{"text": "a", "allowed": true}]')"
  args="$(pick "o.calls.find((c) => c.label === 'workflow:spine-toolkit:profile-feature').args" <<<"$out")"
  [ "$(pick 'JSON.stringify(o.gates)' <<<"$args")" = '[{"text":"a","allowed":true}]' ] || { echo "$args"; return 1; }
}

@test "every stage schema lets an agent return gate_needed" {
  out="$(run_profile bug "$(contract ', "start_stage": "Plan", "stage_scope": "forward"')" \
    '{"plan": {"ok": true, "artifact_path": "p", "summary": "s", "phases": [{"id": "1", "title": "t", "kind": "code"}]}, "fix:1": {"ok": true, "phase_id": "1", "committed": true, "summary": "s"}, "validation": {"validation_status": "PASSED", "reproduction_status": "fixed", "artifact_path": "v", "summary": "s"}, "review": {"review_status": "APPROVED", "artifact_path": "r", "summary": "s"}}')"
  for l in plan fix:1 validation review done; do
    [ "$(pick "(o.calls.find((c) => c.label === '$l').schema.properties.gate_needed || {}).type" <<<"$out")" = string ] \
      || { echo "$l cannot return gate_needed"; return 1; }
  done
}

@test "gate_needed in a phase stops the phases and every later stage" {
  out="$(run_profile bug "$(contract ', "start_stage": "Fix", "stage_scope": "forward"')" \
    '{"fix:read-plan": {"ok": true, "artifact_path": "p", "summary": "s", "phases": [{"id": "1", "title": "t", "kind": "code"}, {"id": "2", "title": "u", "kind": "code"}, {"id": "3", "title": "v", "kind": "code"}]}, "fix:1": {"ok": true, "phase_id": "1", "committed": true, "summary": "s"}, "fix:2": {"ok": false, "phase_id": "2", "committed": false, "summary": "s", "gate_needed": "ask me before the phone"}}')"
  [ "$(pick "o.calls.some((c) => c.label === 'fix:3' || c.label === 'validation')" <<<"$out")" = false ] || { echo "$out"; return 1; }
  [ "$(pick 'o.result.gate_needed' <<<"$out")" = '{"stage":"Fix","gate":"ask me before the phone"}' ] || { echo "$out"; return 1; }
  [ "$(pick 'String(o.result.last_completed_stage)' <<<"$out")" != Fix ] || { echo "$out"; return 1; }
}

@test "gate_needed from a stage without phases skips the rest of the range" {
  out="$(run_profile bug "$(contract ', "start_stage": "Validation", "stage_scope": "forward"')" \
    '{"validation": {"validation_status": "FAILED", "reproduction_status": "deferred-manual", "artifact_path": "v", "summary": "s", "gate_needed": "ask me before the phone"}}')"
  [ "$(pick "o.calls.some((c) => c.label === 'review')" <<<"$out")" = false ] || { echo "$out"; return 1; }
  [ "$(pick 'o.result.gate_needed.stage' <<<"$out")" = Validation ] || { echo "$out"; return 1; }
}

@test "a run with no gate_needed returns it null" {
  out="$(run_profile bug "$(contract ', "start_stage": "Validation"')" '{"validation": {"validation_status": "PASSED", "reproduction_status": "fixed", "artifact_path": "v", "summary": "s"}}')"
  [ "$(pick 'JSON.stringify(o.result.gate_needed)' <<<"$out")" = null ]
}

# The labels of every dispatch of a run, one per line.
labels() { pick 'o.calls.map((c) => c.label).join("\n")'; }

@test "a Plan stopped at a gate gets no artifact check" {
  r='"plan": {"ok": true, "artifact_path": "p", "summary": "s", "phases": [{"id": "1", "title": "t", "kind": "code"}]%s}'
  c="$(contract ', "start_stage": "Plan", "stage_scope": "forward", "plan_check": "on"')"
  labels <<<"$(run_profile bug "$c" "{$(printf "$r" '')}")" | grep -qx 'artifact:check' || { echo "the check does not run without a gate"; return 1; }
  out="$(run_profile bug "$c" "{$(printf "$r" ', "gate_needed": "ask me before the phone"')}")"
  [ "$(pick 'o.result.gate_needed.stage' <<<"$out")" = Plan ] || { echo "$out"; return 1; }
  ! labels <<<"$out" | grep -E '^(artifact:|fix)' || { labels <<<"$out"; return 1; }
}

@test "a Done stopped at a gate gets no artifact check, report or walkthrough" {
  r='"done": {"ok": true, "artifact_path": "d", "summary": "s", "committed_outside_tasks": true%s}'
  c="$(contract ', "start_stage": "Done", "done_review_status": "APPROVED", "stage_scope": "forward", "done_check": "on", "walkthrough": "deep", "report": "on"')"
  labels <<<"$(run_profile bug "$c" "{$(printf "$r" '')}")" | grep -E '^(artifact:check|walkthrough)' >/dev/null || { echo "nothing follows Done without a gate"; return 1; }
  out="$(run_profile bug "$c" "{$(printf "$r" ', "gate_needed": "ask me before the phone"')}")"
  [ "$(pick 'o.result.gate_needed.stage' <<<"$out")" = Done ] || { echo "$out"; return 1; }
  ! labels <<<"$out" | grep -E '^(artifact:|walkthrough)' || { labels <<<"$out"; return 1; }
  [ "$(pick 'o.calls.filter((c) => c.label === "report").length' <<<"$out")" = 1 ] || { labels <<<"$out"; return 1; }
}

@test "a Done stopped at a gate does not say its walkthrough writer was idle" {
  r='"done": {"ok": true, "artifact_path": "d", "summary": "s", "committed_outside_tasks": false%s}'
  for p in bug feature refactor test quick; do
    c="$(contract ', "start_stage": "Done", "done_review_status": "APPROVED", "stage_scope": "forward", "walkthrough": "deep", "walkthrough_current": true')"
    pick 'String(o.result.notes)' <<<"$(run_profile "$p" "$c" "{$(printf "$r" '')}")" | grep -qF 'already names the task' \
      || { echo "profile-$p: no idle note without a gate"; return 1; }
    out="$(run_profile "$p" "$c" "{$(printf "$r" ', "gate_needed": "ask me before the phone"')}")"
    [ "$(pick 'o.result.gate_needed.stage' <<<"$out")" = Done ] || { echo "$out"; return 1; }
    ! pick 'String(o.result.notes)' <<<"$out" | grep -F 'already names the task' || { echo "profile-$p: a gated Done got the idle note"; return 1; }
  done
}

@test "a Review stopped at a gate gets no auto-move" {
  r='"review": {"review_status": "APPROVED", "artifact_path": "r", "summary": "s"%s}'
  c="$(contract ', "start_stage": "Review"')"
  labels <<<"$(run_profile review "$c" "{$(printf "$r" '')}")" | grep -qx 'auto-move' || { echo "auto-move does not run without a gate"; return 1; }
  out="$(run_profile review "$c" "{$(printf "$r" ', "gate_needed": "ask me before the phone"')}")"
  [ "$(pick 'o.result.gate_needed.stage' <<<"$out")" = Review ] || { echo "$out"; return 1; }
  ! labels <<<"$out" | grep -x 'auto-move' || { labels <<<"$out"; return 1; }
}

@test "a Validation stopped at a gate gets no manual-checks check" {
  r='"validation": {"validation_status": "PASSED", "reproduction_status": "fixed", "artifact_path": "v", "summary": "s", "manual_checks": ["c"], "manual_checks_path": "m", "manual_checks_changed": true%s}'
  c="$(contract ', "start_stage": "Validation", "stage_scope": "forward"')"
  labels <<<"$(run_profile bug "$c" "{$(printf "$r" '')}")" | grep -qx 'manual-checks:check' || { echo "the check does not run without a gate"; return 1; }
  out="$(run_profile bug "$c" "{$(printf "$r" ', "gate_needed": "ask me before the phone"')}")"
  ! labels <<<"$out" | grep -E '^(manual-checks|review|done)' || { labels <<<"$out"; return 1; }
}

@test "an epic step stopped at a gate ends the epic's walk without a tick" {
  out="$(run_profile epic "$(contract ', "start_stage": "Execute", "mode": "auto", "scale": "lite", "models": {"reviewer": "session"}')" \
    '{"execute:read-steps": {"branch": "decomposition", "steps": [{"step_id": "1-a.step", "task_id": "001.1", "task_type": "FEATURE", "status": "PENDING"}, {"step_id": "2-b.step", "task_id": "001.2", "task_type": "FEATURE", "status": "PENDING"}]}, "workflow:spine-toolkit:profile-feature": {"status": "ok", "last_completed_stage": "Plan", "next_recommended_action": "continue", "stages": [], "gate_needed": {"stage": "Validation", "gate": "ask me before the phone"}}}')"
  [ "$(pick "o.calls.filter((c) => c.label.startsWith('workflow:')).length" <<<"$out")" = 1 ] || { echo "$out"; return 1; }
  ! labels <<<"$out" | grep -q '^execute:tick' || { labels <<<"$out"; return 1; }
  [ "$(pick 'o.result.gate_needed' <<<"$out")" = '{"stage":"Execute","gate":"ask me before the phone","step":"1-a.step"}' ] || { echo "$out"; return 1; }
  [ "$(pick 'o.result.pending_steps.map((s) => s.step_id).join(" ")' <<<"$out")" = '1-a.step 2-b.step' ] || { echo "$out"; return 1; }
  [ "$(pick 'o.result.completed_steps.length + o.result.failed_steps.length' <<<"$out")" = 0 ] || { echo "$out"; return 1; }
}

# The orchestrator's side, held to its words: where a gate is kept, when it is asked, what a no and
# a gate_needed do, and what the contract carries.
# A section of the orchestrator's whole text: in SKILL.md, then the part a reference file holds.
S_OF() { orchestrator_text | awk -v h="## $1" '$0==h{f=1;next} /^##? /{f=0} f'; }

@test "every gate key exists in both locales with the same placeholders" {
  for k in open_gate info_gate_recorded info_gate_dropped gate_prompt gate_allow gate_stop \
           stage_done_option_continue_gated stage_done_gate_reason info_gate_refused; do
    en="$(awk -v h="## $k" '$0==h{f=1;next} /^## /{f=0} f' "$ROOT/skills/orchestrator/locales/en.md" | grep -o '{[a-z_]*}' | sort | tr -d '\n')"
    ru="$(awk -v h="## $k" '$0==h{f=1;next} /^## /{f=0} f' "$ROOT/skills/orchestrator/locales/ru.md" | grep -o '{[a-z_]*}' | sort | tr -d '\n')"
    grep -qx "## $k" "$ROOT/skills/orchestrator/locales/en.md" || { echo "en lacks $k"; return 1; }
    [ "$en" = "$ru" ] || { echo "$k: en $en, ru $ru"; return 1; }
  done
}

@test "the run's own words hold an owner gate apart from the directives" {
  w="$(S_OF "The run's own words")"
  for f in '**An owner gate.**' '`run-file.sh add-gate`' '`run-file.sh drop-gate`' '`info_gate_recorded`' \
           '`info_gate_dropped`' 'never reaches `directives`' '`run-file.sh grant`' 'before every dispatch' \
           'an empty set' '"gates"' '"grant"'; do
    grep -qF -- "$f" <<<"$w" || { echo "the run's own words lost: $f"; return 1; }
  done
}

@test "a choice that must be typed says an allowed gate is a fact, as fix_findings are" {
  w="$(S_OF "The run's own words")"
  grep -qF 'An allowed owner gate is not a decision' <<<"$w" || { echo "$w"; return 1; }
}

@test "gating asks before a dispatch a gate concerns, cuts the range on no, and answers gate_needed" {
  g="$(S_OF 'Gating')"
  for f in '**An owner gate before a dispatch.**' '`Plan.md`' '`drive_app`' '`device`' 'in doubt' \
           '`stage_done_option_continue_gated`' '`stage_done_gate_reason`' '`gate_prompt`' '`gate_allow`' \
           '`gate_stop`' '`run-file.sh set-range`' '`info_gate_refused`' \
           '**After a stage: `gate_needed`.**' '`start_stage`' '**Under Method B.**' \
           'puts that output'"'"'s `gates` in the stage'"'"'s prompt' 'every gate already' \
           'in neither that grant nor the answer just given'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
}

@test "the outbound contract carries gates from run-file.sh contract, always" {
  c="$(S_OF 'Outbound Contract')"
  grep -qF '`gates`' <<<"$c" && grep -qF '{"text", "allowed"}' <<<"$c" || { echo "$c"; return 1; }
}

@test "a no at a gate cuts only the dispatch, so Run.json keeps the owner's range and its gates" {
  g="$(S_OF 'Gating' | tr '\n' ' ' | tr -s ' ')"
  for f in 'The cut goes only into that dispatch'"'"'s `end_stage`' 'does not call `run-file.sh set-range`' \
           '`Run.json` keeps the owner'"'"'s range'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
  ! grep -qF '`run-file.sh set-range` writes the range with `end_stage` the stage' <<<"$g" || { echo "the no still rewrites the range"; return 1; }
  w="$(S_OF "The run's own words" | tr '\n' ' ' | tr -s ' ')"
  for f in 'A return whose `gate_needed` is not null never deletes it' 'The range compared is the one `Run.json` holds, the owner'"'"'s'; do
    grep -qF -- "$f" <<<"$w" || { echo "Deleted lost: $f"; return 1; }
  done
}

@test "a found Run.json shows its gates in the resume question and takes the new request's gates" {
  w="$(S_OF "The run's own words" | tr '\n' ' ' | tr -s ' ')"
  for f in 'one line `open_gate` (`{gate}`, its text verbatim) per owner gate in its `gates`' \
           'The new request'"'"'s owner gates are added the same way, by `add-gate`' 'one with the same text is not added again'; do
    grep -qF -- "$f" <<<"$w" || { echo "Found by a request lost: $f"; return 1; }
  done
}

@test "the run's own words name an owner gate as a third part of the request" {
  s="$ROOT/skills/orchestrator/SKILL.md"
  grep -F '| `directives` |' "$s" | grep -qF '**An owner gate.**' || { echo "the directives row does not set gates aside"; return 1; }
  w="$(S_OF "The run's own words" | tr '\n' ' ' | tr -s ' ')"
  for f in 'an owner gate is a third part apart from both' '**owner gates**' 'A request with neither and with no owner gate'; do
    grep -qF -- "$f" <<<"$w" || { echo "the run's own words lost: $f"; return 1; }
  done
}

@test "a gated fix round resumes as the same round and continues its R<n> row" {
  g="$(S_OF 'Gating' | tr '\n' ' ' | tr -s ' ')"
  for f in '**A fix round stopped at a gate.**' '`action = fix-review` with the same `fix_findings`, `fix_round` and `prior_review_status`' \
           '`start_stage` the gated stage and `end_stage: Review`' 'continues its existing `R<n>` row' '`resume_after_gate`' \
           'takes no new backup into `_archive/` and runs no `run-file.sh round`' \
           '`archive_paths` the paths of the round'"'"'s first dispatch, the copies from before the round'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
  c="$(S_OF 'Outbound Contract')"
  grep -qx 'resume_after_gate=""' <<<"$c" || { echo "example block: no resume_after_gate"; return 1; }
  grep -qE '^`resume_after_gate` — ' <<<"$c" || { echo "no resume_after_gate paragraph"; return 1; }
  grep -F '**Invariant:** workflow-* never receives empty fields' <<<"$c" | grep -qF 'resume_after_gate' || { echo "the invariant does not let it be empty"; return 1; }
  grep -qF 'resume_after_gate := ""' <<<"$(S_OF 'Resolution Algorithm')" || { echo "Resolution step 5.6 does not set it"; return 1; }
}

@test "a pending step's grant and show name the epic's folder, and its gates are dropped there" {
  g="$(S_OF 'Gating' | tr '\n' ' ' | tr -s ' ')"
  for f in '`run-file.sh grant <step dir> --gates-from <epic dir>` and `run-file.sh show <step dir> --directives-from <epic dir>`'; do
    grep -qF -- "$f" <<<"$g" || { echo "Gating lost: $f"; return 1; }
  done
  e="$(tr '\n' ' ' <"$ROOT/skills/orchestrator/references/epic.md" | tr -s ' ')"
  for f in '`run-file.sh drop-gate <epic dir> --gate <n>`' 'leave a step'"'"'s `Run.json` holding only `grant`' \
           'never on a return whose `gate_needed` is not null' 'When the epic'"'"'s own file is deleted, a step'"'"'s file still left goes with it'; do
    grep -qF -- "$f" <<<"$e" || { echo "references/epic.md lost: $f"; return 1; }
  done
}

@test "every Method B skill carries the gates and ends the range on gate_needed" {
  n=0; first=""
  for s in "$ROOT"/skills/workflow-*/SKILL.md; do
    n=$((n + 1))
    c="$(awk '/^## 1\. Input Contract$/{f=1;next} f&&/^## /{exit} f' "$s")"
    o="$(awk '/^## 5\. Output Contract/{f=1;next} f&&/^## [0-9]/{exit} f' "$s")"
    needles=('`gates`' '[{"text", "allowed"}]' '`conventions/stage-dispatch.md` → Owner'"'"'s directive' '**After a stage: `gate_needed`.**'
             'Under Method B the `gates` of each stage are read again before it' 'Gating → **Under Method B.**'
             'asks the owner nothing itself; the orchestrator asks')
    for f in "${needles[@]}"; do
      grep -qF -- "$f" <<<"$c" || { echo "${s#$ROOT/}: Input Contract lost $f"; return 1; }
    done
    b="$(grep -F -- '- `gates` — ' <<<"$c")"
    [ -n "$first" ] || first="$b"
    [ "$b" = "$first" ] || { echo "${s#$ROOT/}: the gates bullet differs from the other skills'"; return 1; }
    ! grep -qF 'asks the owner as' <<<"$b" || { echo "${s#$ROOT/}: the skill still asks the owner itself"; return 1; }
    grep -qF '`gate_needed`' <<<"$o" || { echo "${s#$ROOT/}: Output Contract lacks gate_needed"; return 1; }
    case "$s" in */workflow-epic/SKILL.md)
      for f in 'gate_needed: {stage, gate, step?} | null' '`stage` is `Execute` and `step` is that step'"'"'s `step_id`'; do
        grep -qF -- "$f" <<<"$o" || { echo "workflow-epic: Output Contract lost $f"; return 1; }
      done ;;
    esac
  done
  [ "$n" -eq 8 ]
}
