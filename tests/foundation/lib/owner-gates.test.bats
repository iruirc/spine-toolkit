#!/usr/bin/env bats
# changed: sweep workflows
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
