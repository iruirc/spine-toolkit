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

@test "every agent of every profile is told its stage's evidence folder" {
  for p in bug feature refactor test quick research review epic; do
    out="$(run_profile "$p" "$(contract '')")"
    n="$(pick 'o.calls.filter((c) => c.prompt).length' <<<"$out")"
    [ "$n" -gt 0 ] || { echo "profile-$p dispatched nothing"; return 1; }
    for i in $(seq 0 $((n - 1))); do
      pr="$(pick "o.calls.filter((c) => c.prompt)[$i].prompt" <<<"$out")"
      s="$(sed -n 's/.*, stage \([A-Za-z]*\)\.$/\1/p' <<<"$pr" | head -n 1)"
      [ -n "$s" ] || continue
      case "$s" in
        Fix|Execute|Refactor|Write|Edit) d='phase-evidence/phase-<id>/' ;;
        Validation) d='validation-evidence/<timestamp>/' ;;
        *) d="$(tr '[:upper:]' '[:lower:]' <<<"$s")-evidence/" ;;
      esac
      [ "$(grep -cF "Evidence folder of this stage: /p/Tasks/ACTIVE/001-x/$d — " <<<"$pr")" -eq 1 ] \
        || { echo "profile-$p, stage $s"; return 1; }
    done
  done
}

@test "the convention holds the brief's evidence line" {
  grep -qF 'Evidence folder of this stage: {task_dir}/{folder} — every log excerpt and screenshot your documents cite goes there, and into no other folder of the task; agents of one stage that work in parallel use different file names.' "$ROOT/conventions/stage-dispatch.md"
}
