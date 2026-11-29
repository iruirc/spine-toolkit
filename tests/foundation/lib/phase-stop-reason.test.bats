#!/usr/bin/env bats
# changed: sweep workflows
# A phase of REFACTOR or TEST that stops because finishing it would leave the profile stops with a
# reason code, not as a generic stall: status error and ask_user, so the orchestrator can offer a
# new task. A plain stall stays interrupted.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  AGENTS='{"architect":"a","developer":"d","tester":"t","reviewer":"r","refactorer":"f","validator":"v","security":"—","diagnostics":"g","init":"—"}'
  PLAN='"plan": {"ok": true, "artifact_path": "p", "summary": "s", "phases": [{"id": "1", "title": "t", "kind": "code"}]}'
}

contract() { # $1 start stage
  printf '{"task_id": "001", "task_dir": "/p/Tasks/ACTIVE/001-x", "plugin_root": "/core", "lang": "en", "agents": %s, "start_stage": "%s", "stage_scope": "single", "scale": "lite", "walkthrough": "off", "report": "off", "need_test": true, "review_since": "base"}' "$AGENTS" "$1"
}

# $1 profile, $2 stage, $3 phase reply members
run_phase() {
  l="$(tr 'A-Z' 'a-z' <<<"$2")"
  node "$ROOT/tests/foundation/helpers/run-profile.js" "$ROOT/workflows/profile-$1.js" "$(contract "$2")" \
    "{\"$l:read-plan\": {\"ok\": true, \"artifact_path\": \"p\", \"summary\": \"s\", \"phases\": [{\"id\": \"1\", \"title\": \"t\", \"kind\": \"code\"}]}, \"$l:1\": {\"phase_id\": \"1\", \"summary\": \"s\", $3}, \"validation\": {\"validation_status\": \"PASSED\", \"artifact_path\": \"v\", \"summary\": \"s\", \"driver_status\": \"ok\"}}"
}

pick() { node -e 'const o = JSON.parse(require("fs").readFileSync(0, "utf8")); const v = eval(process.argv[1]); console.log(typeof v === "string" ? v : JSON.stringify(v))' "$1"; }

labels() { pick 'o.calls.map((c) => c.label).join(" ")'; }

STALL='"ok": false, "committed": false'
GOES='"ok": true, "committed": true'

@test "a refactor phase that would change behaviour stops with behavior_change_required" {
  out="$(run_phase refactor Refactor "$STALL, \"stop_reason\": \"behavior_change_required\"")"
  [ "$(pick 'o.result.status' <<<"$out")" = error ] || { pick 'o.result' <<<"$out"; return 1; }
  [ "$(pick 'o.result.reason' <<<"$out")" = behavior_change_required ] || { pick 'o.result' <<<"$out"; return 1; }
  [ "$(pick 'o.result.next_recommended_action' <<<"$out")" = ask_user ] || { pick 'o.result' <<<"$out"; return 1; }
  [ "$(labels <<<"$out")" = 'refactor:read-plan refactor:1' ] || { labels <<<"$out"; return 1; }
}

@test "a refactor phase that stalls is still interrupted" {
  out="$(run_phase refactor Refactor "$STALL")"
  [ "$(pick 'o.result.status' <<<"$out")" = interrupted ] || { pick 'o.result' <<<"$out"; return 1; }
  [ "$(pick 'o.result.reason === undefined' <<<"$out")" = true ] || { pick 'o.result' <<<"$out"; return 1; }
  [ "$(pick 'o.result.next_recommended_action' <<<"$out")" = ask_user ] || { pick 'o.result' <<<"$out"; return 1; }
}

@test "a committed phase with a stop_reason goes on" {
  out="$(run_phase refactor Refactor "$GOES, \"stop_reason\": \"behavior_change_required\"")"
  [ "$(pick 'o.result.reason === undefined' <<<"$out")" = true ] || { pick 'o.result' <<<"$out"; return 1; }
  labels <<<"$out" | grep -qw 'refactor:1' || { labels <<<"$out"; return 1; }
}

@test "a test phase that needs a refactor stops with refactor_required" {
  out="$(run_phase test Write "$STALL, \"stop_reason\": \"refactor_required\"")"
  [ "$(pick 'o.result.status' <<<"$out")" = error ] || { pick 'o.result' <<<"$out"; return 1; }
  [ "$(pick 'o.result.reason' <<<"$out")" = refactor_required ] || { pick 'o.result' <<<"$out"; return 1; }
  [ "$(pick 'o.result.next_recommended_action' <<<"$out")" = ask_user ] || { pick 'o.result' <<<"$out"; return 1; }
  [ "$(labels <<<"$out")" = 'write:read-plan write:1' ] || { labels <<<"$out"; return 1; }
}

@test "a test phase that stalls is still interrupted, and a committed one goes on" {
  out="$(run_phase test Write "$STALL")"
  [ "$(pick 'o.result.status' <<<"$out")" = interrupted ] || { pick 'o.result' <<<"$out"; return 1; }
  out="$(run_phase test Write "$GOES, \"stop_reason\": \"refactor_required\"")"
  [ "$(pick 'o.result.reason === undefined' <<<"$out")" = true ] || { pick 'o.result' <<<"$out"; return 1; }
}

@test "a test phase cannot borrow the refactor reason, nor a refactor phase the test one" {
  out="$(run_phase test Write "$STALL, \"stop_reason\": \"behavior_change_required\"")"
  [ "$(pick 'o.result.status' <<<"$out")" = interrupted ] || { pick 'o.result' <<<"$out"; return 1; }
  out="$(run_phase refactor Refactor "$STALL, \"stop_reason\": \"refactor_required\"")"
  [ "$(pick 'o.result.status' <<<"$out")" = interrupted ] || { pick 'o.result' <<<"$out"; return 1; }
}

@test "the phase schema carries stop_reason and the phase guidance names the reason" {
  out="$(run_phase refactor Refactor "$STALL")"
  [ "$(pick "o.calls.find((c) => c.label === 'refactor:1').schema.properties.stop_reason.enum.join(' ')" <<<"$out")" = 'behavior_change_required refactor_required' ] || return 1
  pick "o.calls.find((c) => c.label === 'refactor:1').prompt" <<<"$out" | grep -qF behavior_change_required || return 1
  out="$(run_phase test Write "$STALL")"
  pick "o.calls.find((c) => c.label === 'write:1').prompt" <<<"$out" | grep -qF refactor_required || return 1
}

@test "the orchestrator answers both reasons" {
  s="$ROOT/skills/orchestrator/SKILL.md"
  grep -qF 'After Refactor or Write: a change outside the profile.' "$s" || return 1
  for k in out_of_profile_stop out_of_profile_prompt out_of_profile_option_new_task out_of_profile_option_stop; do
    grep -qF "$k" "$s" || { echo "SKILL.md lost $k"; return 1; }
    for lang in en ru; do
      grep -qx "## $k" "$ROOT/skills/orchestrator/locales/$lang.md" || { echo "$lang.md lost $k"; return 1; }
    done
  done
  for r in behavior_change_required refactor_required; do grep -qF "$r" "$s" || return 1; done
}

@test "both skills list the reasons as Stops rows" {
  grep -qF '`behavior_change_required` | Refactor | `ask_user`' "$ROOT/skills/workflow-refactor/SKILL.md" || return 1
  grep -qF '`refactor_required` | Write | `ask_user`' "$ROOT/skills/workflow-test/SKILL.md" || return 1
}
