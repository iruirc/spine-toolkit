#!/usr/bin/env bats
# changed: sweep workflows
# Every agent brief names the evidence folder of its stage, in the words conventions/stage-dispatch.md
# gives, so an agent never invents a folder name for the logs and screenshots its documents cite.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  AGENTS='{"architect":"a","developer":"d","tester":"t","reviewer":"r","refactorer":"f","validator":"v","security":"—","diagnostics":"g","init":"—"}'
}

run_profile() { node "$ROOT/tests/foundation/helpers/run-profile.js" "$ROOT/workflows/profile-$1.js" "$2" "${3:-$NONE}"; }
NONE='{}'

pick() { node -e 'const o = JSON.parse(require("fs").readFileSync(0, "utf8")); const v = eval(process.argv[1]); console.log(typeof v === "string" ? v : JSON.stringify(v))' "$1"; }

contract() { # $1 extra JSON members (leading comma)
  printf '{"task_id": "001", "task_dir": "/p/Tasks/ACTIVE/001-x", "tasks_root": "/p/Tasks", "plugin_root": "/core", "lang": "en", "agents": %s, "stage_scope": "single"%s}' "$AGENTS" "$1"
}

# The stages of a profile, in its ORDER.
stages_of() { sed -n 's/^const ORDER = \[\(.*\)\]$/\1/p' "$ROOT/workflows/profile-$1.js" | tr -d "',"; }

# What a stage needs, beyond the contract, to dispatch an agent under the harness. A stage that dispatches
# nothing is listed here with the reason; none does at present.
extras() { # $1 profile, $2 stage
  case "$2" in
    Done) printf ', "done_review_status": "APPROVED"' ;;           # Done refuses to start after a Review that is not approved
    Acceptance) printf ', "manual_checks_pass": "end"' ;;           # Acceptance runs only under manual_checks_pass=end
  esac
}

# The reply that gives a stage that implements phases one phase to implement: without it the plan reader
# returns no phase and no agent that implements one is ever dispatched.
replies() { # $1 profile, $2 stage
  case "$2" in
    Fix|Execute|Refactor|Write)
      [ "$1" = epic ] || printf '{"%s:read-plan": {"ok": true, "artifact_path": "p", "summary": "s", "phases": [{"id": "1", "title": "t", "kind": "code"}]}}' \
        "$(tr '[:upper:]' '[:lower:]' <<<"$2")" ;;
    *) printf '{}' ;;
  esac
}

@test "every agent of every stage of every profile is told its stage's evidence folder" {
  for p in bug feature refactor test quick research review epic; do
    [ -n "$(stages_of "$p")" ] || { echo "profile-$p has no ORDER the test can read"; return 1; }
    for st in $(stages_of "$p"); do
      out="$(run_profile "$p" "$(contract ", \"start_stage\": \"$st\"$(extras "$p" "$st")")" "$(replies "$p" "$st")")"
      n="$(pick 'o.calls.filter((c) => c.prompt).length' <<<"$out")"
      [ "$n" -gt 0 ] || { echo "profile-$p, stage $st dispatched nothing"; return 1; }
      named=0
      for i in $(seq 0 $((n - 1))); do
        pr="$(pick "o.calls.filter((c) => c.prompt)[$i].prompt" <<<"$out")"
        s="$(sed -n 's/.*, stage \([A-Za-z]*\)\.$/\1/p' <<<"$pr" | head -n 1)"
        [ -n "$s" ] || continue
        [ "$s" != "$st" ] || named=$((named + 1))
        case "$s" in
          Fix|Execute|Refactor|Write|Edit) d='phase-evidence/phase-<id>/' ;;
          Validation) d='validation-evidence/<timestamp>/' ;;
          *) d="$(tr '[:upper:]' '[:lower:]' <<<"$s")-evidence/" ;;
        esac
        [ "$(grep -cF "Evidence folder of this stage: /p/Tasks/ACTIVE/001-x/$d — " <<<"$pr")" -eq 1 ] \
          || { echo "profile-$p, started at $st, brief $i, stage $s"; return 1; }
        # The line stands right under the Long-running commands line, where an agent reads the log rules.
        [[ "$(grep -A1 '^Long-running commands:' <<<"$pr" | sed -n 2p)" == "Evidence folder of this stage: "* ]] \
          || { echo "profile-$p, started at $st, brief $i: the evidence line does not follow the Long-running commands line"; return 1; }
      done
      [ "$named" -gt 0 ] || { echo "profile-$p, started at $st: no brief names stage $st"; return 1; }
    done
  done
}

@test "the Auto-move brief of REVIEW names no evidence folder" {
  out="$(run_profile review "$(contract ', "start_stage": "Review"')")"
  pr="$(pick 'o.calls.filter((c) => c.label === "auto-move")[0].prompt' <<<"$out")"
  [ -n "$pr" ] || { echo "REVIEW dispatched no Auto-move agent"; return 1; }
  ! grep -qF 'Evidence folder of this stage' <<<"$pr" || { echo "the Auto-move brief names an evidence folder"; return 1; }
}

@test "the convention holds the brief's evidence line" {
  grep -qF 'Evidence folder of this stage: {task_dir}/{folder} — every log excerpt and screenshot your documents cite goes there, and into no other folder of the task; agents of one stage that work in parallel use different file names.' "$ROOT/conventions/stage-dispatch.md"
}
