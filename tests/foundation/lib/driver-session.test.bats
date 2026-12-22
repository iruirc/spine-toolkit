#!/usr/bin/env bats
# changed: sweep skills conventions workflows
# The name a run's agents open their driver session under reaches every stage agent in the words
# conventions/stage-dispatch.md → Driver session gives, so the orchestrator can close what they left.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  AGENTS='{"architect":"a","developer":"d","tester":"t","reviewer":"r","refactorer":"f","validator":"v","security":"—","diagnostics":"g","init":"—"}'
  CONV="$ROOT/conventions/stage-dispatch.md"
  NAME='spine-001-abc123'
}

NONE='{}'
run_profile() { node "$ROOT/tests/foundation/helpers/run-profile.js" "$ROOT/workflows/profile-$1.js" "$2" "${3:-$NONE}"; }

pick() { node -e 'const o = JSON.parse(require("fs").readFileSync(0, "utf8")); const v = eval(process.argv[1]); console.log(typeof v === "string" ? v : JSON.stringify(v))' "$1"; }

contract() { # $1 extra JSON members (leading comma)
  printf '{"task_id": "001", "task_dir": "/p/Tasks/ACTIVE/001-x", "tasks_root": "/p/Tasks", "plugin_root": "/core", "lang": "en", "agents": %s, "stage_scope": "single"%s}' "$AGENTS" "$1"
}

# The fenced block of the convention's ## Driver session section, the name filled in.
block() { # $1 name
  awk '/^## Driver session$/{f=1;next} f&&/^## /{exit} f' "$CONV" | awk '/^```/{i++;next} i==1' \
    | python3 -c 'import sys; print(sys.stdin.read().rstrip("\n").replace("{driver_session}", sys.argv[1]))' "$1"
}

prompts() { pick 'o.calls.filter((c) => c.prompt).map((c) => c.prompt).join("\n----\n")'; }

@test "no session name, or a blank one, leaves every brief as it was" {
  for p in bug feature refactor test quick research review epic; do
    a="$(run_profile "$p" "$(contract '')" | prompts)"
    b="$(run_profile "$p" "$(contract ', "driver_session": "  "')" | prompts)"
    [ -n "$a" ] || { echo "profile-$p dispatched nothing"; return 1; }
    [[ "$a" != *'Driver session:'* ]] || { echo "profile-$p names a session nobody gave"; return 1; }
    [ "$a" = "$b" ] || { echo "profile-$p: a blank name changed a brief"; return 1; }
  done
}

@test "the session name reaches every agent of every profile in the convention's words" {
  want="$(block "$NAME")"
  for f in "open yours as $NAME and" "takes $NAME-2, then -3" 'Close every session you opened before you return'; do
    [[ "$want" == *"$f"* ]] || { echo "the convention's block lost: $f"; return 1; }
  done
  for p in bug feature refactor test quick research review epic; do
    out="$(run_profile "$p" "$(contract ", \"driver_session\": \"$NAME\"")")"
    n="$(pick 'o.calls.filter((c) => c.prompt).length' <<<"$out")"
    [ "$n" -gt 0 ] || { echo "profile-$p dispatched nothing"; return 1; }
    for i in $(seq 0 $((n - 1))); do
      pr="$(pick "o.calls.filter((c) => c.prompt)[$i].prompt" <<<"$out")"
      [[ "$pr" == *"$want"* ]] || { echo "profile-$p call $i lost the session name"; return 1; }
    done
  done
}

@test "the session line comes right after the device's" {
  pr="$(run_profile bug "$(contract ", \"start_stage\": \"Validation\", \"device\": \"Phone B\", \"driver_session\": \"$NAME\"")" | pick "o.calls[0].prompt")"
  next="$(awk '/^Device: «Phone B»/{f=1;next} f&&NF{print;exit}' <<<"$pr")"
  [ "$next" = "$(block "$NAME")" ] || { echo "after the device: $next"; return 1; }
}

# One rule in every place that states it: a step dispatched through the orchestrator is its own run.
@test "only a step Method A runs nested takes the epic's name" {
  for f in skills/orchestrator/SKILL.md skills/workflow-epic/SKILL.md conventions/stage-dispatch.md; do
    text="$(tr '\n' ' ' <"$ROOT/$f")"
    for w in "Only the steps Method A runs nested inside the epic's run" 'is a run of its own, with its own name'; do
      grep -qF -- "$w" <<<"$text" || { echo "$f does not say: $w"; return 1; }
    done
  done
}

@test "every step Method A nests in an epic opens its sessions under the epic's name" {
  args="$(run_profile epic "$(contract ", \"start_stage\": \"Execute\", \"mode\": \"auto\", \"scale\": \"lite\", \"models\": {\"reviewer\": \"session\"}, \"driver_session\": \"$NAME\"")" \
    '{"execute:read-steps": {"branch": "decomposition", "steps": [{"step_id": "1-a.step", "task_id": "001.1", "task_type": "FEATURE", "status": "PENDING"}, {"step_id": "2-b.step", "task_id": "001.2", "task_type": "FEATURE", "status": "PENDING"}]}, "workflow:spine-toolkit:profile-feature": {"status": "ok", "last_completed_stage": "Done", "stages": []}}' \
    | pick "o.calls.filter((c) => c.label === 'workflow:spine-toolkit:profile-feature').map((c) => c.args)")"
  [ "$(pick 'o.length' <<<"$args")" = 2 ] || { echo "$args"; return 1; }
  [ "$(pick 'o.map((a) => a.driver_session).join(" ")' <<<"$args")" = "$NAME $NAME" ] || { echo "$args"; return 1; }
}

@test "every Method B skill carries the session name to its subagents in the convention's words" {
  n=0
  for s in "$ROOT"/skills/workflow-*/SKILL.md; do
    n=$((n + 1))
    c="$(awk '/^## 1\. Input Contract$/{f=1;next} f&&/^## /{exit} f' "$s")"
    for f in '`driver_session`' '`conventions/stage-dispatch.md` → Driver session'; do
      grep -qF -- "$f" <<<"$c" || { echo "${s#$ROOT/}: Input Contract lost $f"; return 1; }
    done
  done
  [ "$n" -eq 8 ] || { echo "scanned $n skill(s), expected 8"; return 1; }
}
