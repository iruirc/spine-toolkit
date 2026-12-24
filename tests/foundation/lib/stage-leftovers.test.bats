#!/usr/bin/env bats
# A stage left a test build running for 1h47m and a WebDriverAgent for 45m, changed a committed
# fixture, and sat 15 minutes on a silent MCP call; each was found by a person, not the toolkit.

bats_require_minimum_version 1.5.0

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  SL="$ROOT/scripts/stage-leftovers.sh"
  T="$BATS_TEST_TMPDIR"
  export STAGE_LEFTOVERS_SESSION_PID=100 STAGE_LEFTOVERS_PS="$T/ps" LONG_RUN_REGISTRY="$T/registry"
  export STAGE_LEFTOVERS_NOW="$(date -j -f '%a %b %d %H:%M:%S %Y' 'Fri Sep 25 15:00:00 2026' +%s 2>/dev/null \
    || date -d 'Fri Sep 25 15:00:00 2026' +%s)"
  : >"$LONG_RUN_REGISTRY"
  ME="$(id -u)"
}

# One ps row: pid ppid lstart-time command. The day is fixed; only the clock time varies. The
# process leads its own group and belongs to this user unless PG or U says otherwise.
row() { printf '%s %s %s %s 0.0 Fri Sep 25 %s 2026 %s\n' "$1" "$2" "${PG:-$1}" "${U:-$ME}" "$3" "$4"; }
# A process under PID 1 whose group's leader was another process: orow pid pgid time command.
orow() { PG="$2" row "$1" 1 "$3" "$4"; }

before() {
  { row 100 1 09:00:00 claude
    row 110 100 09:00:01 'node xcodebuildmcp'
    row 120 100 09:00:01 'npm exec claude-in-mobile'
    row 121 120 09:00:02 'node claude-in-mobile'
    row 200 1 09:00:00 claude
    row 210 200 09:00:01 'node xcodebuildmcp'; } >"$T/ps"
}

snap() { "$SL" snap --out "$T/snap" "$@"; }

@test "diff takes the file with the --out it was snapped with" {
  before; snap
  { row 111 110 14:00:00 'xcodebuild test -scheme App'; } >>"$T/ps"
  run "$SL" diff --out "$T/snap"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [[ "$output" == "process pid=111 "* ]] || { echo "$output"; return 1; }
}

@test "a build the stage left under an MCP server is shown, once, at the top of its subtree" {
  before; snap
  { row 111 110 14:00:00 'xcodebuild test -scheme App'
    row 112 111 14:00:05 'xctest App'; } >>"$T/ps"
  run "$SL" diff "$T/snap"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [[ "$output" == "process pid=111 start="*" age=1h00m parent=110 cmd=xcodebuild test -scheme App" ]] \
    || { echo "$output"; return 1; }
}

@test "a process that was there before the stage is not shown" {
  before; row 111 110 08:00:00 'xcodebuild test' >>"$T/ps"; snap
  run "$SL" diff "$T/snap"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "a direct child of claude is not shown: Claude Code starts those itself" {
  before; snap
  row 130 100 14:00:00 'node new-mcp-server' >>"$T/ps"
  run "$SL" diff "$T/snap"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "a build in another session's subtree is not shown" {
  before; snap
  row 211 210 14:00:00 'xcodebuild test' >>"$T/ps"
  run "$SL" diff "$T/snap"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "a pid reused by a new process is shown" {
  before; row 111 110 08:00:00 'xcodebuild old' >>"$T/ps"; snap
  sed -i.bak "s/^111 110 111 $ME 0.0 Fri Sep 25 08:00:00 2026 xcodebuild old\$/111 110 111 $ME 0.0 Fri Sep 25 14:30:00 2026 xcodebuild new/" "$T/ps"
  run "$SL" diff "$T/snap"
  [ "$status" -eq 1 ] && [[ "$output" == *"pid=111 "*"cmd=xcodebuild new"* ]] || { echo "$output"; return 1; }
}

@test "a long-run job started after the snapshot and still running is shown" {
  before; snap
  row 300 1 15:00:00 'bash -c xcodebuild test' >>"$T/ps"
  echo "300 $STAGE_LEFTOVERS_NOW 100 $T/run.log" >>"$LONG_RUN_REGISTRY"
  run "$SL" diff "$T/snap"
  [ "$status" -eq 1 ] && [[ "$output" == "process pid=300 "*"parent=1 "* ]] || { echo "$output"; return 1; }
}

@test "a long-run job started in the snapshot's own second is shown" {
  export STAGE_LEFTOVERS_NOW="$STAGE_LEFTOVERS_NOW.7"
  before; snap
  row 300 1 15:00:00 'bash -c xcodebuild test' >>"$T/ps"
  echo "300 ${STAGE_LEFTOVERS_NOW%.*} 100 $T/run.log" >>"$LONG_RUN_REGISTRY"
  run "$SL" diff "$T/snap"
  [ "$status" -eq 1 ] || { echo "a job registered in the same whole second was missed: $output"; return 1; }
}

@test "a long-run job that finished, or started before the snapshot, is not shown" {
  before; snap
  { row 300 1 15:00:00 'bash -c done'; row 301 1 08:00:00 'bash -c old'; } >>"$T/ps"
  touch "$T/done.log.exit"
  { echo "300 $STAGE_LEFTOVERS_NOW 100 $T/done.log"; echo "301 1 100 $T/old.log"; } >>"$LONG_RUN_REGISTRY"
  run "$SL" diff "$T/snap"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

repo() {
  git init -q "$T/repo" && cd "$T/repo"
  printf 'a\n' >kept; printf 'b\n' >fixture.sqlite; printf 'c\n' >gone
  git add . && git -c user.email=t@t -c user.name=t commit -qm init
  printf 'local\n' >kept   # dirty before the stage: local dependency mode rewrote it
}

@test "a file the stage changed is shown; one dirty before and untouched is not" {
  before; repo; snap --root "$T/repo"
  printf 'shm\n' >fixture.sqlite; rm gone; printf 'n\n' >new
  run "$SL" diff "$T/snap"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [ "$output" = "tree root=$T/repo path=fixture.sqlite change=modified
tree root=$T/repo path=gone change=deleted
tree root=$T/repo path=new change=added" ] || { echo "$output"; return 1; }
}

@test "a file dirty before the stage and changed again during it is shown" {
  before; repo; snap --root "$T/repo"
  printf 'again\n' >kept
  run "$SL" diff "$T/snap"
  [ "$output" = "tree root=$T/repo path=kept change=modified" ] || { echo "$output"; return 1; }
}

# A build can rewrite a tracked file on every run, a lockfile under local dependencies: restoring it
# only starts the same question again after the next stage, so a file that comes back the same is marked.
@test "a file restored and rewritten with the same content comes back marked again" {
  before; repo; snap --root "$T/repo"
  printf 'rewritten\n' >fixture.sqlite
  run "$SL" restore "$T/snap" "$T/repo" fixture.sqlite
  [ "$status" -eq 0 ] && [ "$(cat fixture.sqlite)" = b ] || { echo "$output"; return 1; }
  snap --root "$T/repo"; printf 'rewritten\n' >fixture.sqlite
  run "$SL" diff "$T/snap"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [ "$output" = "tree root=$T/repo path=fixture.sqlite change=modified again=1" ] || { echo "$output"; return 1; }
}

@test "a restored file rewritten with other content is an ordinary line" {
  before; repo; snap --root "$T/repo"
  printf 'rewritten\n' >fixture.sqlite
  "$SL" restore "$T/snap" "$T/repo" fixture.sqlite
  snap --root "$T/repo"; printf 'other\n' >fixture.sqlite
  run "$SL" diff "$T/snap"
  [ "$output" = "tree root=$T/repo path=fixture.sqlite change=modified" ] || { echo "$output"; return 1; }
}

@test "restore of a path git does not know leaves the memo alone and passes git's exit" {
  before; repo; snap --root "$T/repo"
  run "$SL" restore "$T/snap" "$T/repo" nosuch
  [ "$status" -ne 0 ] && [ "$status" -ne 2 ] || { echo "$status $output"; return 1; }
  [ ! -e "$T/snap.memo" ] || { cat "$T/snap.memo"; return 1; }
}

@test "a broken memo reads as no memo, and restore writes it anew" {
  before; repo; snap --root "$T/repo"
  printf 'not json' >"$T/snap.memo"
  printf 'rewritten\n' >fixture.sqlite
  run "$SL" diff "$T/snap"
  [ "$output" = "tree root=$T/repo path=fixture.sqlite change=modified" ] || { echo "$output"; return 1; }
  run "$SL" restore "$T/snap" "$T/repo" fixture.sqlite
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$T/snap.memo"
}

@test "restore refuses a quoted path and a nested repository" {
  before; repo; snap --root "$T/repo"
  run "$SL" restore "$T/snap" "$T/repo" '"a\nb"'
  [ "$status" -eq 2 ] && [[ "$output" == *'"a\nb"'* ]] || { echo "$output"; return 1; }
  run "$SL" restore "$T/snap" "$T/repo" clone/
  [ "$status" -eq 2 ] && [[ "$output" == *clone/* ]] || { echo "$output"; return 1; }
}

@test "a path left is held until it matches HEAD" {
  before; repo; snap --root "$T/repo"
  printf 'x\n' >fixture.sqlite
  run "$SL" leave "$T/snap" "$T/repo" fixture.sqlite
  [ "$status" -eq 0 ] && [ "$(cat fixture.sqlite)" = x ] || { echo "$output"; return 1; }
  run "$SL" held "$T/snap"
  [ "$status" -eq 1 ] && [ "$output" = "held root=$T/repo path=fixture.sqlite" ] || { echo "$output"; return 1; }
  git checkout -q -- fixture.sqlite
  run "$SL" held "$T/snap"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "a path left and then restored is not held" {
  before; repo; snap --root "$T/repo"
  printf 'x\n' >fixture.sqlite
  "$SL" leave "$T/snap" "$T/repo" fixture.sqlite
  printf 'y\n' >fixture.sqlite
  "$SL" restore "$T/snap" "$T/repo" fixture.sqlite
  printf 'z\n' >fixture.sqlite
  run "$SL" held "$T/snap"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "held without a memo says nothing" {
  before; repo; snap --root "$T/repo"
  run "$SL" held "$T/snap"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "leave refuses a quoted path and a nested repository" {
  before; repo; snap --root "$T/repo"
  run "$SL" leave "$T/snap" "$T/repo" '"a\nb"'
  [ "$status" -eq 2 ] && [[ "$output" == *'"a\nb"'* ]] || { echo "$output"; return 1; }
  run "$SL" leave "$T/snap" "$T/repo" clone/
  [ "$status" -eq 2 ] && [[ "$output" == *clone/* ]] || { echo "$output"; return 1; }
}

@test "a path git cannot restore does not stop the others in its root" {
  before; repo; printf 'n\n' >notes.txt; snap --root "$T/repo"
  printf 'rewritten\n' >fixture.sqlite; printf 'more\n' >>notes.txt
  run "$SL" restore "$T/snap" "$T/repo" fixture.sqlite notes.txt
  [ "$status" -ne 0 ] && [ "$status" -ne 2 ] || { echo "$status $output"; return 1; }
  [ "$(cat fixture.sqlite)" = b ] || { echo "fixture.sqlite was not restored"; return 1; }
  snap --root "$T/repo"; printf 'rewritten\n' >fixture.sqlite
  run "$SL" diff "$T/snap"
  [ "$output" = "tree root=$T/repo path=fixture.sqlite change=modified again=1" ] || { echo "$output"; return 1; }
}

@test "restore takes a path with glob characters as itself" {
  before; repo
  printf 'x\n' >'a[1].txt'; printf 'y\n' >a1.txt
  git add . && git -c user.email=t@t -c user.name=t commit -qm globs
  snap --root "$T/repo"
  printf 'stage\n' >'a[1].txt'; printf 'user\n' >a1.txt
  run "$SL" restore "$T/snap" "$T/repo" 'a[1].txt'
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ "$(cat 'a[1].txt')" = x ] && [ "$(cat a1.txt)" = user ] || { echo "restored a sibling"; return 1; }
}

@test "restore and leave with no path do nothing" {
  before; repo; snap --root "$T/repo"
  run "$SL" leave "$T/snap" "$T/repo"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  run "$SL" restore "$T/snap" "$T/repo"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "a memo of the wrong shape reads as no memo" {
  before; repo; snap --root "$T/repo"
  printf '{"%s": {"fixture.sqlite": "x"}, "other": []}' "$T/repo" >"$T/snap.memo"
  printf 'rewritten\n' >fixture.sqlite
  run "$SL" diff "$T/snap"
  [ "$status" -eq 1 ] && [ "$output" = "tree root=$T/repo path=fixture.sqlite change=modified" ] \
    || { echo "$output"; return 1; }
  run "$SL" held "$T/snap"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$output"; return 1; }
  printf '{"%s": []}' "$T/repo" >"$T/snap.memo"
  run "$SL" restore "$T/snap" "$T/repo" fixture.sqlite
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  snap --root "$T/repo"; printf 'rewritten\n' >fixture.sqlite
  run "$SL" diff "$T/snap"
  [ "$output" = "tree root=$T/repo path=fixture.sqlite change=modified again=1" ] || { echo "$output"; return 1; }
}

@test "an added file left in a project root is held until it is gone" {
  before; repo; snap --root "$T/repo"
  printf 'n\n' >new
  "$SL" leave "$T/snap" "$T/repo" new
  run "$SL" held "$T/snap"
  [ "$status" -eq 1 ] && [ "$output" = "held root=$T/repo path=new" ] || { echo "$output"; return 1; }
  rm new
  run "$SL" held "$T/snap"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$output"; return 1; }
}

# A lockfile a local dependency mode rewrites on every build was asked about once per task, every
# task: the project names it once, and its change is left without a question and named at Done.
lockrepo() {
  repo
  mkdir -p App.xcworkspace/swiftpm pkg && printf 'pins\n' >App.xcworkspace/swiftpm/Package.resolved
  printf 'pins\n' >pkg/Package.resolved
  git add . && git -c user.email=t@t -c user.name=t commit -qm lock
  { printf '# Project\n\n## EnvironmentWrites\n\n'; printf '%s\n' "$@"; } >SPINE.md
}

@test "a file the project's EnvironmentWrites names is left without a question and held at Done" {
  before; lockrepo '- `*.xcworkspace/swiftpm/Package.resolved`'
  snap --root "$T/repo" --project "$T/repo"
  printf 'local\n' >App.xcworkspace/swiftpm/Package.resolved; printf 'shm\n' >fixture.sqlite
  run "$SL" diff "$T/snap"
  [ "$status" -eq 1 ] && [ "$output" = "tree root=$T/repo path=fixture.sqlite change=modified" ] \
    || { echo "$output"; return 1; }
  run "$SL" held "$T/snap"
  [ "$status" -eq 1 ] && [ "$output" = "held root=$T/repo path=App.xcworkspace/swiftpm/Package.resolved" ] \
    || { echo "$output"; return 1; }
}

@test "an EnvironmentWrites change alone makes diff say nothing" {
  before; lockrepo '- `/App.xcworkspace/swiftpm/Package.resolved`'
  snap --root "$T/repo" --project "$T/repo"
  rm App.xcworkspace/swiftpm/Package.resolved
  run "$SL" diff "$T/snap"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "an EnvironmentWrites star stays inside one path component" {
  before; lockrepo '- `*/Package.resolved`'
  snap --root "$T/repo" --project "$T/repo"
  printf 'local\n' >App.xcworkspace/swiftpm/Package.resolved; printf 'local\n' >pkg/Package.resolved
  run "$SL" diff "$T/snap"
  [ "$output" = "tree root=$T/repo path=App.xcworkspace/swiftpm/Package.resolved change=modified" ] \
    || { echo "$output"; return 1; }
}

@test "an EnvironmentWrites entry reaches a root beside the project" {
  before; lockrepo '- `../repo/pkg/Package.resolved`'
  mkdir -p "$T/proj" && mv SPINE.md "$T/proj/"
  snap --root "$T/repo" --project "$T/proj"
  printf 'local\n' >pkg/Package.resolved
  run "$SL" diff "$T/snap"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "an EnvironmentWrites line that does not parse is reported, and the file is asked about" {
  before; lockrepo 'App.xcworkspace/swiftpm/Package.resolved' '- `*`'
  run --separate-stderr "$SL" snap --out "$T/snap" --root "$T/repo" --project "$T/repo"
  [ "$status" -eq 0 ] || { echo "$stderr"; return 1; }
  [[ "$stderr" == *"EnvironmentWrites: App.xcworkspace/swiftpm/Package.resolved is not"* ]] \
    && [[ "$stderr" == *'EnvironmentWrites: - `*` is not'* ]] || { echo "$stderr"; return 1; }
  printf 'local\n' >App.xcworkspace/swiftpm/Package.resolved
  run "$SL" diff "$T/snap"
  [ "$output" = "tree root=$T/repo path=App.xcworkspace/swiftpm/Package.resolved change=modified" ] \
    || { echo "$output"; return 1; }
}

@test "a project with no config or no EnvironmentWrites block asks as before" {
  before; repo; snap --root "$T/repo" --project "$T/repo"
  printf 'shm\n' >fixture.sqlite
  run "$SL" diff "$T/snap"
  [ "$output" = "tree root=$T/repo path=fixture.sqlite change=modified" ] || { echo "$output"; return 1; }
}

@test "the task folder is excluded" {
  before; repo; mkdir -p Tasks/ACTIVE/042; snap --root "$T/repo" --exclude "$T/repo/Tasks/ACTIVE/042"
  printf 'x\n' >Tasks/ACTIVE/042/Validation.md
  run "$SL" diff "$T/snap"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "kill leaves alone a pid now held by another process" {
  before
  run "$SL" kill "121:1"
  [ "$status" -eq 0 ] && [ "$output" = "gone pid=121" ] || { echo "$output"; return 1; }
}

# A transcript whose last call is <tool>, made <ago> seconds before now, answered or not.
transcript() {
  local t; t="$(date -u -r $(( STAGE_LEFTOVERS_NOW - $3 )) +%Y-%m-%dT%H:%M:%S.000Z 2>/dev/null \
    || date -u -d "@$(( STAGE_LEFTOVERS_NOW - $3 ))" +%Y-%m-%dT%H:%M:%S.000Z)"
  mkdir -p "$T/wf"
  printf '{"type":"assistant","timestamp":"%s","message":{"content":[{"type":"tool_use","id":"t1","name":"%s"}]}}\n' "$t" "$2" >"$T/wf/agent-$1.jsonl"
  [ "$4" = answered ] && printf '{"type":"user","timestamp":"%s","message":{"content":[{"type":"tool_result","tool_use_id":"t1"}]}}\n' "$t" >>"$T/wf/agent-$1.jsonl"
  return 0
}

@test "an MCP call unanswered past --stall wakes the orchestrator with exit 4" {
  before; row 111 110 14:00:00 'xcodebuild test' >>"$T/ps"
  transcript a1 mcp__XcodeBuildMCP__test_sim 900 pending
  run "$SL" watch --dir "$T/wf" --stall 300 --idle 99999
  [ "$status" -eq 4 ] || { echo "$output"; return 1; }
  [ "${lines[0]}" = "hung agent=a1 tool=mcp__XcodeBuildMCP__test_sim age=15m" ] || { echo "$output"; return 1; }
  [[ "$output" == *"proc pid=111 "*"cmd=xcodebuild test"* ]] || { echo "the process under the call is missing: $output"; return 1; }
}

@test "an answered call, a young call or a Bash call does not wake it" {
  before
  export STAGE_LEFTOVERS_POLL=0
  for c in "mcp__x__y 900 answered" "mcp__x__y 60 pending" "Bash 900 pending"; do
    set -- $c
    transcript a1 "$1" "$2" "$3"
    touch -t 200001010000 "$T/wf/agent-a1.jsonl" "$T/wf"
    run "$SL" watch --dir "$T/wf" --stall 300 --idle 1
    [ "$status" -eq 5 ] || { echo "$c: $output"; return 1; }
  done
}

# Final review of the first cut: each test below reproduces one finding.

@test "a build left under a Bash-tool shell the stage started is shown" {
  before; snap
  { row 140 100 14:00:00 '/bin/zsh -c source snapshot && eval xcodebuild'
    row 141 140 14:00:01 'xcodebuild test'; } >>"$T/ps"
  run "$SL" diff "$T/snap"
  [ "$status" -eq 1 ] && [[ "$output" == "process pid=141 "*"cmd=xcodebuild test" ]] || { echo "$output"; return 1; }
}

@test "an MCP server relaunched through npm exec is not offered as a leftover" {
  before; snap
  { row 150 100 14:00:00 'npm exec claude-in-mobile@latest'; row 151 150 14:00:01 'node claude-in-mobile'; } >>"$T/ps"
  run "$SL" diff "$T/snap"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "the watch and whatever shares the caller's shell are not leftovers" {
  before; snap
  { row 160 100 14:00:00 '/bin/zsh -c eval stage-leftovers.sh watch'
    row 161 160 14:00:00 '/usr/bin/python3 - watch --dir /x --stall 300 --idle 1800'
    row 170 100 14:59:59 '/bin/zsh -c eval stage-leftovers.sh diff | cat'
    row 171 170 14:59:59 '/usr/bin/python3 - diff /s'
    row 172 170 14:59:59 'cat'; } >>"$T/ps"
  STAGE_LEFTOVERS_SELF=171 run "$SL" diff "$T/snap"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "another session's long-run job, an old-format line and a recycled pid are not shown" {
  before; snap
  { row 300 1 15:00:00 'bash -c other'; row 301 1 15:00:00 'bash -c old'; row 302 1 14:00:00 'bash -c reused'; } >>"$T/ps"
  { echo "300 $STAGE_LEFTOVERS_NOW 200 $T/a.log"; echo "301 $STAGE_LEFTOVERS_NOW $T/b.log"
    echo "302 $STAGE_LEFTOVERS_NOW 100 $T/c.log"; } >>"$LONG_RUN_REGISTRY"
  run "$SL" diff "$T/snap"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "a root below its repository's top reports paths from the root and nothing outside it" {
  before; git init -q "$T/mono" && cd "$T/mono" && mkdir -p ios/Tasks/ACTIVE/1 web
  printf 'a\n' >ios/a; printf 'w\n' >web/w
  git add . && git -c user.email=t@t -c user.name=t commit -qm init
  snap --root "$T/mono/ios" --exclude "$T/mono/ios/Tasks/*/1"
  printf 'b\n' >ios/a; printf 'x\n' >web/w; printf 'v\n' >ios/Tasks/ACTIVE/1/Validation.md
  run "$SL" diff "$T/snap"
  [ "$output" = "tree root=$T/mono/ios path=a change=modified" ] || { echo "$output"; return 1; }
}

@test "the task folder is excluded after it moves to another status directory" {
  before; repo; mkdir -p Tasks/ACTIVE/042; snap --root "$T/repo" --exclude "$T/repo/Tasks/*/042"
  mkdir -p Tasks/DONE/042; printf 'x\n' >Tasks/DONE/042/Done.md
  run "$SL" diff "$T/snap"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

# Milestone 7: every Kotlin build left .kotlin/sessions/*.salive, in a project whose .gitignore
# predates Kotlin 2, and the check asked about it after every stage.
@test "a platform's build traces are left out at the root and at any depth below it" {
  before; repo
  snap --root "$T/repo" --exclude "$T/repo/.kotlin" --exclude "$T/repo/*/.kotlin"
  mkdir -p .kotlin/sessions app/.kotlin/sessions lib/core/.kotlin/errors
  : >.kotlin/sessions/a.salive; : >app/.kotlin/sessions/b.salive; : >lib/core/.kotlin/errors/c.log
  run "$SL" diff "$T/snap"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  : >notkotlin.txt
  run "$SL" diff "$T/snap"
  [ "$status" -eq 1 ] && [[ "$output" == *notkotlin.txt* ]] || { echo "$output"; return 1; }
}

@test "the orchestrator passes the platform's build traces to snap, and the contract defines them" {
  grep -qF "\`dirs\` row of the platform manifest's \`## Build traces\`" "$ROOT/skills/orchestrator/SKILL.md"
  grep -qF -- "--exclude '<root>/*/<dir>'" "$ROOT/skills/orchestrator/SKILL.md"
  grep -qx '## `## Build traces`' "$ROOT/conventions/platform-contract.md"
}

@test "ps is read the same under a non-English LC_TIME" {
  loc="$(locale -a 2>/dev/null | grep -m1 -i '^ru_RU' || true)"
  [ -n "$loc" ] || skip "no ru_RU locale on this machine"
  unset STAGE_LEFTOVERS_PS
  LC_ALL="$loc" STAGE_LEFTOVERS_SESSION_PID=1 run "$SL" snap --out "$T/live"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  n="$(python3 -c 'import json,sys; print(len(json.load(open(sys.argv[1]))["procs"]))' "$T/live")"
  [ "$n" -gt 0 ] || { echo "no process read under $loc"; return 1; }
}

@test "waiting on a hung call fires again only after another --stall" {
  before
  export STAGE_LEFTOVERS_POLL=0
  transcript a1 mcp__x__y 900 pending
  touch -t 200001010000 "$T/wf/agent-a1.jsonl" "$T/wf"
  run "$SL" watch --dir "$T/wf" --stall 300 --idle 1 --since $((STAGE_LEFTOVERS_NOW - 60))
  [ "$status" -eq 5 ] || { echo "fired again at once: $output"; return 1; }
  run "$SL" watch --dir "$T/wf" --stall 300 --idle 99999 --since $((STAGE_LEFTOVERS_NOW - 400))
  [ "$status" -eq 4 ] || { echo "$output"; return 1; }
}

@test "a copy of the API request in the transcript neither stops the watch nor reopens a call" {
  before
  export STAGE_LEFTOVERS_POLL=0
  transcript a1 mcp__x__y 900 pending
  blob='{"type":"api-request-blob","sessionId":"s","agentId":"a1","hash":"h","message":{"content":[{"type":"tool_use","id":"t1","name":"mcp__x__y"}]}}'
  t="$(sed -n 's/.*"timestamp":"\([^"]*\)".*/\1/p' "$T/wf/agent-a1.jsonl")"
  { echo "$blob"
    printf '{"type":"user","timestamp":"%s","message":{"content":[{"type":"tool_result","tool_use_id":"t1"}]}}\n' "$t"
    echo "$blob"; } >>"$T/wf/agent-a1.jsonl"
  touch -t 200001010000 "$T/wf/agent-a1.jsonl" "$T/wf"
  run "$SL" watch --dir "$T/wf" --stall 300 --idle 1
  [ "$status" -eq 5 ] || { echo "$output"; return 1; }
}

# A watch outlived the Claude Code session that started it: the session closed mid-stage, the
# watch went to PID 1 and stayed until --idle, and the next session's diff called it a leftover.
@test "the watch exits 6 once the session that started it is gone" {
  { row 200 1 09:00:00 claude; } >"$T/ps"
  export STAGE_LEFTOVERS_POLL=0
  transcript a1 mcp__x__y 60 pending
  touch -t 200001010000 "$T/wf/agent-a1.jsonl" "$T/wf"
  run "$SL" watch --dir "$T/wf" --stall 300 --idle 1
  [ "$status" -eq 6 ] && [ "$output" = "session gone pid=100" ] || { echo "$output"; return 1; }
}

# A stage's load generator, `( busy loop ) &` in a Bash-tool command, went to PID 1 when the shell
# exited, and diff said nothing while 84 such processes held the machine for half an hour.
# The snapshot is taken at 14:00, the diff runs at 15:00; the caller's shell is 170.
orphans() {
  before
  STAGE_LEFTOVERS_NOW=$((STAGE_LEFTOVERS_NOW - 3600)) snap
  { row 170 100 14:59:59 '/bin/zsh -c source /u/.claude/shell-snapshots/snapshot-zsh-1-mine.sh && eval diff'
    row 171 170 14:59:59 '/usr/bin/python3 - diff /s'; } >>"$T/ps"
}

@test "a process the stage orphaned to PID 1 is shown, once, at the top of what it started" {
  orphans
  { orow 141 140 14:30:00 'sleep 301'
    orow 142 140 14:30:00 '/bin/zsh -c source /u/.claude/shell-snapshots/snapshot-zsh-1-mine.sh && eval loop'
    PG=140 row 143 142 14:30:01 'perl -e busy'; } >>"$T/ps"
  echo "141 $((STAGE_LEFTOVERS_NOW - 1800)) 100 $T/a.log" >>"$LONG_RUN_REGISTRY"
  STAGE_LEFTOVERS_SELF=171 run "$SL" diff "$T/snap"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [ "${#lines[@]}" -eq 2 ] || { echo "$output"; return 1; }
  [[ "${lines[0]}" == "process pid=141 "*"parent=1 cmd=sleep 301" ]] || { echo "$output"; return 1; }
  [[ "${lines[1]}" == "process pid=142 "*"eval loop" ]] || { echo "$output"; return 1; }
}

@test "another session's orphan, an old one, a group leader and another user's process are not shown" {
  orphans
  { orow 151 150 14:30:00 'sleep 1'
    orow 152 150 14:30:00 '/bin/zsh -c source /u/.claude/shell-snapshots/snapshot-zsh-2-other.sh && eval x'
    orow 161 160 13:00:00 'sleep 2'
    row 175 1 14:30:00 'launched by launchd'
    row 180 100 14:30:00 '/bin/zsh -c eval y'; orow 181 180 14:30:00 'sleep 3'
    U=0 orow 191 190 14:30:00 'sleep 4'; } >>"$T/ps"
  STAGE_LEFTOVERS_SELF=171 run "$SL" diff "$T/snap"
  [[ "$output" != *"pid=15"* && "$output" != *"pid=16"* && "$output" != *"pid=17"* \
     && "$output" != *"pid=181"* && "$output" != *"pid=19"* ]] || { echo "$output"; return 1; }
}

@test "a watch orphaned to PID 1 is not a leftover; the stage's own orphan beside it is" {
  orphans
  { orow 165 160 14:30:00 '/usr/bin/python3 - watch --dir /x --stall 300 --idle 1800'
    orow 141 140 14:30:00 'sleep 301'; } >>"$T/ps"
  STAGE_LEFTOVERS_SELF=171 run "$SL" diff "$T/snap"
  [ "$status" -eq 1 ] && [ "${#lines[@]}" -eq 1 ] && [[ "${lines[0]}" == "process pid=141 "* ]] \
    || { echo "$output"; return 1; }
}

# An app on the same machine restarted during a stage: its crashpad handler, double-forked, sat
# under PID 1 with its group's leader gone, and the orchestrator offered to kill it.
@test "an orphan another app is responsible for is not shown; the stage's own beside it is" {
  orphans
  { orow 141 140 14:30:00 'sleep 301'
    orow 145 144 14:30:00 '/Applications/Other.app/Contents/Frameworks/Helpers/chrome_crashpad_handler'; } >>"$T/ps"
  printf '100 1603\n141 1603\n145 7831\n' >"$T/origin"
  STAGE_LEFTOVERS_ORIGIN="$T/origin" STAGE_LEFTOVERS_SELF=171 run "$SL" diff "$T/snap"
  [ "$status" -eq 1 ] && [ "${#lines[@]}" -eq 1 ] && [[ "${lines[0]}" == "process pid=141 "* ]] \
    || { echo "$output"; return 1; }
}

@test "an orphan whose origin cannot be read is shown, and so is every orphan when the session's cannot" {
  orphans
  { orow 141 140 14:30:00 'sleep 301'
    orow 145 144 14:30:00 'helper'; } >>"$T/ps"
  printf '100 1603\n145 7831\n' >"$T/origin"
  STAGE_LEFTOVERS_ORIGIN="$T/origin" STAGE_LEFTOVERS_SELF=171 run "$SL" diff "$T/snap"
  [ "$status" -eq 1 ] && [ "${#lines[@]}" -eq 1 ] && [[ "${lines[0]}" == "process pid=141 "* ]] \
    || { echo "$output"; return 1; }
  printf '141 1603\n145 7831\n' >"$T/origin"
  STAGE_LEFTOVERS_ORIGIN="$T/origin" STAGE_LEFTOVERS_SELF=171 run "$SL" diff "$T/snap"
  [ "$status" -eq 1 ] && [ "${#lines[@]}" -eq 2 ] || { echo "$output"; return 1; }
}

@test "on macOS a process this shell sent to the background has the session's origin" {
  [ "$(uname)" = Darwin ] || skip "the responsible process is a macOS notion"
  ( exec sleep 30 & echo $! >"$T/pid" )
  run "$SL" origin "$(cat "$T/pid")" "$$"
  kill "$(cat "$T/pid")" 2>/dev/null
  [ "$status" -eq 0 ] && [ "${lines[0]}" = "${lines[1]}" ] && [ -n "${lines[0]}" ] \
    || { echo "$output"; return 1; }
}

# --- The session above the script: Claude Code or Codex CLI (runtimes/codex-cli.md → Scripts) ---

@test "the session is found above the script under codex" {
  unset STAGE_LEFTOVERS_SESSION_PID
  { row 300 1 09:00:00 'codex'; row 400 300 09:00:01 '/bin/zsh -lc x'; row 500 400 09:00:02 bash; } >"$T/ps"
  STAGE_LEFTOVERS_SELF=500 run "$SL" snap --out "$T/snap"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
}

@test "the session is still found under claude" {
  unset STAGE_LEFTOVERS_SESSION_PID
  { row 300 1 09:00:00 'claude'; row 400 300 09:00:01 '/bin/zsh -c x'; row 500 400 09:00:02 bash; } >"$T/ps"
  STAGE_LEFTOVERS_SELF=500 run "$SL" snap --out "$T/snap"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
}

@test "a process merely named like codex is not the session" {
  unset STAGE_LEFTOVERS_SESSION_PID
  { row 400 1 09:00:01 'codex-helper'; row 500 400 09:00:02 bash; } >"$T/ps"
  STAGE_LEFTOVERS_SELF=500 run "$SL" snap --out "$T/snap"
  [ "$status" -eq 2 ]
  grep -qF 'no claude or codex process above this one' <<<"$output"
}

@test "a sandbox that refuses ps is named, not mistaken for a missing session" {
  unset STAGE_LEFTOVERS_SESSION_PID STAGE_LEFTOVERS_PS
  mkdir -p "$T/bin"
  printf '#!/bin/sh\necho "ps: Operation not permitted" >&2\nexit 1\n' >"$T/bin/ps"; chmod +x "$T/bin/ps"
  PATH="$T/bin:$PATH" run "$SL" snap --out "$T/snap"
  [ "$status" -eq 2 ]
  grep -qF 'ps is not permitted here' <<<"$output"
}

@test "a build left under a codex shell is shown: Codex runs commands as zsh -lc" {
  row 300 1 09:00:00 codex >"$T/ps"
  STAGE_LEFTOVERS_SESSION_PID=300 snap
  { row 310 300 14:00:00 '/bin/zsh -lc ./build.sh'
    row 311 310 14:00:01 'xcodebuild test -scheme App'; } >>"$T/ps"
  STAGE_LEFTOVERS_SESSION_PID=300 run "$SL" diff "$T/snap"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [[ "$output" == "process pid=311 "* ]] || { echo "$output"; return 1; }
}

# A stage left 25 xcodebuild logs and long-run sidecars in its step folder; the task folder is
# excluded from the tree check, so diff said nothing and the task's commit would have taken them.
task() { repo; mkdir -p Tasks/ACTIVE/042; : >Tasks/ACTIVE/042/Task.md; }
tsnap() { snap --root "$T/repo" --exclude "$T/repo/Tasks/*/042" --task-dir "$T/repo/Tasks/*/042"; }

@test "a long-run sidecar the stage left in the task folder is shown as added" {
  before; task; tsnap
  : >Tasks/ACTIVE/042/x.log.pid
  run "$SL" diff "$T/snap"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [ "$output" = "tree root=$T/repo/Tasks/ACTIVE/042 path=x.log.pid change=added" ] || { echo "$output"; return 1; }
}

@test "the task's documents, a step's documents and evidence logs are not leftovers" {
  before; task; tsnap
  cd Tasks/ACTIVE/042
  mkdir -p 1.step validation-evidence/t phase-evidence/phase-1 experiment _archive/old
  : >Done.md; : >Run.json; : >1.step/Plan.md; : >validation-evidence/t/a.log
  : >phase-evidence/phase-1/m.log; : >experiment/s.png; : >_archive/old/x.bin
  run "$SL" diff "$T/snap"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "a sidecar inside an evidence folder and a log at the step's top are shown" {
  before; task; tsnap
  mkdir -p Tasks/ACTIVE/042/validation-evidence/t Tasks/ACTIVE/042/1.step
  : >Tasks/ACTIVE/042/validation-evidence/t/a.log.exit; : >Tasks/ACTIVE/042/1.step/run.log
  run "$SL" diff "$T/snap"
  [ "$output" = "tree root=$T/repo/Tasks/ACTIVE/042 path=1.step/run.log change=added
tree root=$T/repo/Tasks/ACTIVE/042 path=validation-evidence/t/a.log.exit change=added" ] || { echo "$output"; return 1; }
}

@test "a foreign file that was there before the snapshot is not shown" {
  before; task; : >Tasks/ACTIVE/042/mock.png; tsnap
  run "$SL" diff "$T/snap"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "a foreign file is found under the status directory the folder moved to" {
  before; task; tsnap
  mv Tasks/ACTIVE Tasks/DONE; : >Tasks/DONE/042/x.log
  run "$SL" diff "$T/snap"
  [ "$output" = "tree root=$T/repo/Tasks/DONE/042 path=x.log change=added" ] || { echo "$output"; return 1; }
}

@test "a task folder that is gone at diff time adds no lines" {
  before; task; tsnap
  rm -rf Tasks/ACTIVE/042
  run "$SL" diff "$T/snap"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "foreign lists untracked foreign files and leaves tracked and ignored ones alone" {
  task; cd Tasks/ACTIVE/042
  : >mock.png; printf 'ignored.bin\n' >.gitignore
  git add . && git -c user.email=t@t -c user.name=t commit -qm docs
  : >ignored.bin; : >x.log; : >'my notes.txt'; : >Plan.md
  run "$SL" foreign "$T/repo/Tasks/ACTIVE/042"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [ "$output" = "foreign path=my notes.txt
foreign path=x.log" ] || { echo "$output"; return 1; }
}

@test "foreign walks a task folder outside git" {
  mkdir -p "$T/plain"; : >"$T/plain/Task.md"; : >"$T/plain/Done.md"
  run "$SL" foreign "$T/plain"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$output"; return 1; }
  : >"$T/plain/x.log"
  run "$SL" foreign "$T/plain"
  [ "$status" -eq 1 ] && [ "$output" = "foreign path=x.log" ] || { echo "$output"; return 1; }
}

# The evidence folders are held as scripts/evidence.sh allows: an excerpt and a kept screenshot, never a
# raw log copied there by hand or a screenshot nobody approved.
evtask() {
  task; cp "$ROOT/tests/foundation/fixtures/evidence/SPINE.md" "$T/repo/SPINE.md"
  EVT="$T/repo/Tasks/ACTIVE/042"; EV="$ROOT/scripts/evidence.sh"
}

@test "foreign reports a raw copy in an evidence folder and passes an excerpt" {
  evtask
  mkdir -p "$EVT/validation-evidence/t"
  printf 'no header\n' >"$EVT/validation-evidence/t/full.log"
  run "$EV" keep "$ROOT/tests/foundation/fixtures/evidence/secrets.log" "$EVT/validation-evidence/t" --name app
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  run "$SL" foreign "$EVT"
  [ "$status" -eq 1 ] && [ "$output" = "foreign path=validation-evidence/t/full.log" ] || { echo "$status $output"; return 1; }
}

@test "foreign reports a raw copy in a step folder's phase evidence" {
  evtask
  mkdir -p "$EVT/01.step/phase-evidence/phase-1"; printf 'x\n' >"$EVT/01.step/phase-evidence/phase-1/a.log"
  run "$SL" foreign "$EVT"
  [ "$status" -eq 1 ] && [ "$output" = "foreign path=01.step/phase-evidence/phase-1/a.log" ] || { echo "$status $output"; return 1; }
}

@test "foreign passes a kept screenshot and reports one that is not kept" {
  evtask
  local d="$EVT/validation-evidence/t"; mkdir -p "$d/raw"
  printf 'png1' >"$d/raw/home screen.png"
  run "$EV" keep-image "$d/raw/home screen.png" "$d"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  run "$SL" foreign "$EVT"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
  printf 'png2' >"$d/other shot.png"
  run "$SL" foreign "$EVT"
  [ "$status" -eq 1 ] && [ "$output" = "foreign path=validation-evidence/t/other shot.png" ] || { echo "$status $output"; return 1; }
}

@test "a stage's own evidence folder and the owner's attachments are not leftovers" {
  before; task; tsnap
  cd Tasks/ACTIVE/042; mkdir -p reproduce-evidence Attachments 1.step/research-evidence 1.step/Attachments
  : >reproduce-evidence/a.log; : >Attachments/shot.png; : >1.step/research-evidence/b.log; : >1.step/Attachments/c.mov
  run "$SL" diff "$T/snap"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "a folder outside the list is still a leftover" {
  before; task; tsnap
  for d in evidence screenshots fix-evidence attachments-old; do mkdir "Tasks/ACTIVE/042/$d"; : >"Tasks/ACTIVE/042/$d/a.png"; done
  run "$SL" diff "$T/snap"
  [ "$status" -eq 1 ] && [ "$(wc -l <<<"$output" | tr -d ' ')" -eq 4 ] || { echo "$output"; return 1; }
}

@test "foreign passes attachments and names only the one that holds a secret" {
  evtask; mkdir "$EVT/Attachments"; printf 'png' >"$EVT/Attachments/shot.png"; printf 'fine\n' >"$EVT/Attachments/ok.log"
  run "$SL" foreign "$EVT"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
  printf 'password=FAKE0001\n' >"$EVT/Attachments/app.log"
  run "$SL" foreign "$EVT"
  [ "$status" -eq 1 ] && [ "$output" = "foreign path=Attachments/app.log" ] || { echo "$status $output"; return 1; }
}

@test "foreign holds a reproduce folder to the evidence rules" {
  evtask; mkdir "$EVT/reproduce-evidence"; printf 'x\n' >"$EVT/reproduce-evidence/a.log"
  run "$SL" foreign "$EVT"
  [ "$status" -eq 1 ] && [ "$output" = "foreign path=reproduce-evidence/a.log" ] || { echo "$status $output"; return 1; }
}

# A screenshot saved into raw/ before any keep made raw/.gitignore is no ignored file: inside git, the
# Done commit's add -A would take it, so foreign names it.
@test "foreign in git reports a screenshot in raw/ that has no gitignore" {
  evtask
  mkdir -p "$EVT/validation-evidence/t/raw"; printf 'png' >"$EVT/validation-evidence/t/raw/shot.png"
  run "$SL" foreign "$EVT"
  [ "$status" -eq 1 ] && [ "$output" = "foreign path=validation-evidence/t/raw/shot.png" ] || { echo "$status $output"; return 1; }
}

@test "foreign in git lists nothing under raw/ that its gitignore covers" {
  evtask
  run "$EV" raw "$EVT/01.step/validation-evidence/t"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  printf 'png' >"$EVT/01.step/validation-evidence/t/raw/shot.png"
  run "$SL" foreign "$EVT"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
}

@test "foreign outside git does not list raw" {
  mkdir -p "$T/plain/validation-evidence/t/raw"; : >"$T/plain/Task.md"
  : >"$T/plain/validation-evidence/t/raw/app.log"; printf '*\n' >"$T/plain/validation-evidence/t/raw/.gitignore"
  run "$SL" foreign "$T/plain"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
}

@test "foreign asks check only where an evidence folder holds a file, and passes its failure on" {
  mkdir -p "$T/plain/validation-evidence/t"; : >"$T/plain/Task.md"; : >"$T/plain/validation-evidence/t/a.log"
  run --separate-stderr "$SL" foreign "$T/plain"
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
  [[ "$stderr" == *"no project config"* ]] || { echo "$stderr"; return 1; }
}

# git lists a path precomposed (NFC) while check prints it as the disk holds it, decomposed (NFD) where
# it was written so: compared as they came, an unlisted screenshot check named passed foreign.
@test "foreign reports an unlisted screenshot whose name is decomposed on disk" {
  evtask
  local d="$EVT/validation-evidence/t" nfd
  mkdir -p "$d"
  nfd="$(python3 -c 'import unicodedata; print(unicodedata.normalize("NFD", "\u00e9cran \u00e9.png"))')"
  printf 'png' >"$d/$nfd"
  run "$SL" foreign "$EVT"
  [ "$status" -eq 1 ] || { echo "$status $output"; return 1; }
  [[ "$output" == "foreign path=validation-evidence/t/"* ]] || { echo "$output"; return 1; }
  [ "$(printf '%s\n' "$output" | wc -l)" -eq 1 ] || { echo "$output"; return 1; }
}

# A check that names nothing it could be read for, or an evidence.sh that cannot run, gives foreign no
# answer: the files it would have named must not pass for that.
@test "foreign stops when check exits 1 naming nothing, or evidence.sh cannot run" {
  local s="$T/scripts"
  mkdir -p "$s" "$T/plain/validation-evidence/t"; : >"$T/plain/Task.md"; : >"$T/plain/validation-evidence/t/a.log"
  cp "$SL" "$s/stage-leftovers.sh"
  printf '#!/usr/bin/env bash\necho "evidence: something else" >&2\nexit 1\n' >"$s/evidence.sh"
  chmod +x "$s/evidence.sh"
  run --separate-stderr "$s/stage-leftovers.sh" foreign "$T/plain"
  [ "$status" -eq 2 ] || { echo "$status $output $stderr"; return 1; }
  [[ "$stderr" == *"stage-leftovers: evidence.sh check exited 1"* ]] || { echo "$stderr"; return 1; }
  chmod -x "$s/evidence.sh"
  run --separate-stderr "$s/stage-leftovers.sh" foreign "$T/plain"
  [ "$status" -eq 2 ] || { echo "$status $output $stderr"; return 1; }
  [[ "$stderr" == "stage-leftovers: cannot run evidence.sh check"* ]] || { echo "$stderr"; return 1; }
  rm "$s/evidence.sh"
  run --separate-stderr "$s/stage-leftovers.sh" foreign "$T/plain"
  [ "$status" -eq 2 ] || { echo "$status $output $stderr"; return 1; }
  [[ "$stderr" == "stage-leftovers: cannot run evidence.sh check"* ]] || { echo "$stderr"; return 1; }
}

@test "experiment stays lawful whole" {
  mkdir -p "$T/plain/experiment"; : >"$T/plain/Task.md"; : >"$T/plain/experiment/data.csv"
  run "$SL" foreign "$T/plain"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
}

@test "a long-run sidecar in an evidence folder is still foreign" {
  evtask
  mkdir -p "$EVT/validation-evidence/t"; : >"$EVT/validation-evidence/t/run.log.pid"
  run "$SL" foreign "$EVT"
  [ "$status" -eq 1 ] && [ "$output" = "foreign path=validation-evidence/t/run.log.pid" ] || { echo "$status $output"; return 1; }
}

# A file git already holds: the commit takes its new version, so foreign names it when evidence.sh check does.
G() { git -C "$T/repo" -c user.email=t@t -c user.name=t "$@"; }
tracked_task() {
  evtask; D="$EVT/validation-evidence/t"; mkdir -p "$D/raw" "$EVT/Attachments"
  "$EV" keep "$ROOT/tests/foundation/fixtures/evidence/secrets.log" "$D" --name 'écran app' >/dev/null
  "$EV" keep "$ROOT/tests/foundation/fixtures/evidence/secrets.log" "$D" --name over >/dev/null
  printf 'png' >"$D/raw/shot.png"; "$EV" keep-image "$D/raw/shot.png" "$D" >/dev/null
  printf 'png' >"$D/loose.png"; : >"$D/run.sh"; printf 'fine\n' >"$EVT/Attachments/a b.txt"
  G add -A; G commit -qm docs
}

@test "foreign names a committed file whose change must not be committed, with the reason" {
  tracked_task
  printf 'password=FAKE123\n' >>"$D/écran app.log"; printf 'token=FAKE9\n' >>"$EVT/Attachments/a b.txt"
  printf 'password=FAKE1\n' >"$D/over.log"; printf 'x' >>"$D/shot.png"; printf 'x' >>"$D/loose.png"; : >"$EVT/x.log"
  run "$SL" foreign "$EVT"
  [ "$status" -eq 1 ] && [ "$output" = "foreign path=x.log
foreign tracked reason=secret path=Attachments/a b.txt
foreign tracked reason=unlisted path=validation-evidence/t/loose.png
foreign tracked reason=unmarked path=validation-evidence/t/over.log
foreign tracked reason=changed path=validation-evidence/t/shot.png
foreign tracked reason=secret path=validation-evidence/t/écran app.log" ] || { echo "$status $output"; return 1; }
}

@test "foreign passes a committed file that did not change, a clean change, a script and a deletion" {
  tracked_task; printf 'password=FAKE1\n' >"$EVT/Attachments/old.txt"; G add -A; G commit -qm old
  run "$SL" foreign "$EVT"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
  printf 'one more line\n' >>"$D/over.log"; printf 'fine too\n' >>"$EVT/Attachments/a b.txt"; printf 'ls\n' >>"$D/run.sh"
  rm "$D/écran app.log"
  run "$SL" foreign "$EVT"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
}

@test "foreign names a committed file whose change is staged, and quotes a control character" {
  tracked_task; printf 'fine\n' >"$EVT/Attachments/a"$'\n'"b.txt"; G add -A; G commit -qm odd
  printf 'password=FAKE1\n' >"$EVT/Attachments/a"$'\n'"b.txt"; G add -A
  run "$SL" foreign "$EVT"
  [ "$status" -eq 1 ] && [ "$output" = 'foreign tracked reason=secret path="Attachments/a\nb.txt"' ] || { echo "$status $output"; return 1; }
}

# git diff prints the spelling of the index, check the one on the disk.
@test "foreign and local name a committed file the disk spells in another case, as git spells it" {
  tracked_task; mv "$EVT/Attachments/a b.txt" "$EVT/Attachments/tmp"; mv "$EVT/Attachments/tmp" "$EVT/Attachments/A B.txt"
  [ -e "$EVT/Attachments/a b.txt" ] || skip "the disk tells case apart"
  printf 'token=FAKE9\n' >>"$EVT/Attachments/A B.txt"
  run "$SL" foreign "$EVT"
  [ "$status" -eq 1 ] && [ "$output" = "foreign tracked reason=secret path=Attachments/a b.txt" ] || { echo "$status $output"; return 1; }
  run "$EV" local "$EVT"
  [ "$status" -eq 0 ] && [ "$output" = "local path=Attachments/a b.txt by=changed reason=secret" ] || { echo "$status $output"; return 1; }
  mv "$EVT/Attachments" "$EVT/tmp"; mv "$EVT/tmp" "$EVT/attachments"; mv "$EVT/attachments/A B.txt" "$EVT/attachments/a b.txt"
  G add -A; G commit -qm all; G mv Tasks/ACTIVE/042/Attachments Tasks/ACTIVE/042/t2; G mv Tasks/ACTIVE/042/t2 Tasks/ACTIVE/042/attachments
  G commit -qm lower; mv "$EVT/attachments" "$EVT/tmp"; mv "$EVT/tmp" "$EVT/Attachments"; printf 'token=FAKE8\n' >>"$EVT/Attachments/a b.txt"
  run "$SL" foreign "$EVT"
  [ "$status" -eq 1 ] && [ "$output" = "foreign tracked reason=secret path=attachments/a b.txt" ] || { echo "$status $output"; return 1; }
}

@test "foreign and local pass a committed secret whose content did not change, a new mode or date included" {
  tracked_task; printf 'password=FAKE1\n' >"$EVT/Attachments/old.txt"; G add -A; G commit -qm old
  G config diff.autoRefreshIndex false; touch -t 203001010101 "$EVT/Attachments/old.txt"; chmod +x "$EVT/Attachments/old.txt"
  run "$SL" foreign "$EVT"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
  run "$EV" local "$EVT"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
}

# git keeps following the files it holds when a later .gitignore line names their folder.
@test "foreign and local name a changed committed file of a task folder ignored later" {
  tracked_task; printf 'Tasks/\n' >"$T/repo/.gitignore"; printf 'token=FAKE9\n' >>"$EVT/Attachments/a b.txt"
  run "$SL" foreign "$EVT"
  [ "$status" -eq 1 ] && [ "$output" = "foreign tracked reason=secret path=Attachments/a b.txt" ] || { echo "$status $output"; return 1; }
  run "$EV" local "$EVT"
  [ "$status" -eq 0 ] && [ "$output" = "local path=Attachments/a b.txt by=changed reason=secret" ] || { echo "$status $output"; return 1; }
}

@test "foreign names a committed screenshot replaced by a link to nothing" {
  tracked_task; rm "$D/loose.png"; ln -s /nonexistent/x "$D/loose.png"
  run "$SL" foreign "$EVT"
  [ "$status" -eq 1 ] && [ "$output" = "foreign tracked reason=unlisted path=validation-evidence/t/loose.png" ] || { echo "$status $output"; return 1; }
}

@test "foreign names a changed committed file whatever the diff settings of git say" {
  tracked_task; printf 'token=FAKE9\n' >>"$EVT/Attachments/a b.txt"
  G config diff.orderFile /nonexistent/order; G config diff.external false; G config diff.noprefix true
  run "$SL" foreign "$EVT"
  [ "$status" -eq 1 ] && [ "$output" = "foreign tracked reason=secret path=Attachments/a b.txt" ] || { echo "$status $output"; return 1; }
}

# One file git knows by two spellings of its name: the index holds the one it was committed with, and after
# core.precomposeunicode changed git reads the other from the disk. twice <before> <now> commits, then changes it.
twice() {
  cd "$T"; rm -rf "$T/repo"; tracked_task
  NFC="$(printf 'caf\303\251.txt')"; NFD="$(printf 'cafe\314\201.txt')"
  printf 'password=FAKE1\n' >"$EVT/Attachments/$NFD"
  [ -e "$EVT/Attachments/$NFC" ] || skip "the disk tells the two spellings apart"
  G config core.precomposeunicode "$1"; G add -A; G commit -qm two; G config core.precomposeunicode "$2"
  G ls-files --others | grep -q . || skip "this git does not compose names"
}

@test "foreign blocks the commit over a changed file git holds in another spelling, both ways" {
  twice false true; printf 'password=FAKE2\n' >"$EVT/Attachments/$NFD"
  run "$SL" foreign "$EVT"
  [ "$status" -eq 1 ] && [ "$output" = "foreign blocked reason=secret path=Attachments/$NFD" ] || { echo "$status $output"; return 1; }
  # A line of .gitignore that hides the second name does not make the first one excludable.
  printf '%s\n' "$NFC" >"$T/repo/.git/info/exclude"
  run "$SL" foreign "$EVT"
  [ "$status" -eq 1 ] && [ "$output" = "foreign blocked reason=secret path=Attachments/$NFD" ] || { echo "$status $output"; return 1; }
  twice true false; printf 'password=FAKE2\n' >"$EVT/Attachments/$NFD"
  run "$SL" foreign "$EVT"
  [ "$status" -eq 1 ] && [ "$output" = "foreign blocked reason=secret path=Attachments/$NFC" ] || { echo "$status $output"; return 1; }
}

# The answer that deletes takes the `foreign path=` lines: this file is the committed one.
@test "foreign never calls new an unchanged file git holds in another spelling" {
  twice false true
  run "$SL" foreign "$EVT"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
  twice true false
  run "$SL" foreign "$EVT"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
}

@test "foreign works in a repository without a commit" {
  mkdir -p "$T/fresh/Attachments"; git init -q "$T/fresh"; : >"$T/fresh/Task.md"
  cp "$ROOT/tests/foundation/fixtures/evidence/SPINE.md" "$T/fresh/SPINE.md"; printf 'password=FAKE1\n' >"$T/fresh/Attachments/a.txt"
  run --separate-stderr "$SL" foreign "$T/fresh"
  [ "$status" -eq 1 ] && [ "$output" = "foreign path=Attachments/a.txt" ] && [ -z "$stderr" ] || { echo "$status $output $stderr"; return 1; }
}

@test "foreign without a directory is a usage error" {
  run "$SL" foreign
  [ "$status" -eq 2 ] || { echo "$output"; return 1; }
  run "$SL" foreign "$T/nonexistent"
  [ "$status" -eq 2 ] || { echo "$output"; return 1; }
}

# A project whose .gitignore lists Tasks/ keeps its tasks out of git, and the stage's logs with them;
# ls-files sees nothing there, and the logs still clutter the folder the documents cite them from.
@test "a task folder its project ignores is walked, after a stage and by foreign" {
  before; task; printf 'Tasks/\n' >.gitignore
  git add .gitignore && git -c user.email=t@t -c user.name=t commit -qm ignore
  tsnap
  : >Tasks/ACTIVE/042/x.log; : >Tasks/ACTIVE/042/Plan.md; : >Tasks/ACTIVE/042/.DS_Store
  run "$SL" diff "$T/snap"
  [ "$output" = "tree root=$T/repo/Tasks/ACTIVE/042 path=x.log change=added" ] || { echo "$output"; return 1; }
  run "$SL" foreign "$T/repo/Tasks/ACTIVE/042"
  [ "$status" -eq 1 ] && [ "$output" = "foreign path=x.log" ] || { echo "$output"; return 1; }
}

# A path is matched literally except where a component is `*`: a folder named with [x] in it is
# not a character class that silently matches nothing.
@test "a task folder whose name holds glob characters is still excluded and still checked" {
  before; repo; mkdir -p 'Tasks/ACTIVE/044 [x]'; : >'Tasks/ACTIVE/044 [x]/Task.md'
  git add . && git -c user.email=t@t -c user.name=t commit -qm task
  snap --root "$T/repo" --exclude "$T/repo/Tasks/*/044 [x]" --task-dir "$T/repo/Tasks/*/044 [x]"
  : >'Tasks/ACTIVE/044 [x]/Done.md'
  run "$SL" diff "$T/snap"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  : >'Tasks/ACTIVE/044 [x]/z.log'
  run "$SL" diff "$T/snap"
  [ "$output" = "tree root=$T/repo/Tasks/ACTIVE/044 [x] path=z.log change=added" ] || { echo "$output"; return 1; }
}

# One finding is one line: a name that holds a newline is quoted the way git quotes it.
@test "a file name with a newline is quoted on one line" {
  task; : >Tasks/ACTIVE/042/$'a\nb.log'
  run "$SL" foreign "$T/repo/Tasks/ACTIVE/042"
  [ "$status" -eq 1 ] && [ "$output" = 'foreign path="a\nb.log"' ] || { echo "$output"; return 1; }
}

# A failed move can leave the folder under two status directories: both are checked.
@test "every folder the glob matches is checked" {
  before; task; mkdir -p Tasks/DONE/042; : >Tasks/DONE/042/Task.md; : >Tasks/ACTIVE/042/mock.png
  : >Tasks/DONE/042/mock.png; tsnap
  : >Tasks/DONE/042/x.log
  run "$SL" diff "$T/snap"
  [ "$output" = "tree root=$T/repo/Tasks/DONE/042 path=x.log change=added" ] || { echo "$output"; return 1; }
}

# A repository a stage cloned into the task folder is one finding, a folder, in git and outside it:
# the orchestrator shows it and never removes it, for it may hold work pushed nowhere.
@test "a nested repository is one folder finding, in git and outside it" {
  task; git init -q Tasks/ACTIVE/042/clone; : >Tasks/ACTIVE/042/clone/a.txt
  run "$SL" foreign "$T/repo/Tasks/ACTIVE/042"
  [ "$status" -eq 1 ] && [ "$output" = "foreign path=clone/" ] || { echo "$output"; return 1; }
  mkdir -p "$T/plain"; : >"$T/plain/Task.md"; git init -q "$T/plain/clone"; : >"$T/plain/clone/a.txt"
  run "$SL" foreign "$T/plain"
  [ "$status" -eq 1 ] && [ "$output" = "foreign path=clone/" ] || { echo "$output"; return 1; }
}

DAEMON='neutral-devices/dist/daemon.js'

@test "a driver's daemon and what it started are not leftovers; a build beside them is" {
  before; snap --daemon "$DAEMON"
  { row 300 121 14:00:00 "node /x/$DAEMON"; row 301 300 14:00:01 'runner test-without-building'
    row 111 110 14:00:00 'xcodebuild test'; } >>"$T/ps"
  run "$SL" diff "$T/snap"
  [ "$status" -eq 1 ] && [ "$(wc -l <<<"$output" | tr -d ' ')" -eq 1 ] && [[ "$output" == "process pid=111 "* ]] || { echo "$output"; return 1; }
}

@test "a new child of a daemon older than the stage is not a leftover" {
  before; row 300 121 08:00:00 "node /x/$DAEMON" >>"$T/ps"; snap --daemon "$DAEMON"
  row 301 300 14:00:01 'runner test-without-building' >>"$T/ps"
  run "$SL" diff "$T/snap"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "without --daemon a daemon is shown as before" {
  before; snap; row 300 121 14:00:00 "node /x/$DAEMON" >>"$T/ps"
  run "$SL" diff "$T/snap"
  [ "$status" -eq 1 ] && [[ "$output" == "process pid=300 "* ]] || { echo "$output"; return 1; }
}

@test "a --daemon text is taken literally" {
  before; snap --daemon 'neutral-devices.dist.daemon'; row 300 121 14:00:00 "node /x/$DAEMON" >>"$T/ps"
  run "$SL" diff "$T/snap"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
}

@test "a --daemon text that begins with a hyphen and holds a space is the flag's value" {
  before; snap --daemon '-scheme NeutralRunner'
  [ "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["daemons"])' "$T/snap")" = "['-scheme NeutralRunner']" ]
  { row 300 121 14:00:00 'xcodebuild test -scheme NeutralRunner'; row 111 110 14:00:00 'xcodebuild test -scheme App'; } >>"$T/ps"
  run "$SL" diff "$T/snap"
  [ "$status" -eq 1 ] && [[ "$output" == "process pid=111 "* ]] && [ "$(wc -l <<<"$output" | tr -d ' ')" -eq 1 ] || { echo "$output"; return 1; }
}

@test "a --daemon text shorter than 12 characters is skipped with a line, not an error" {
  before
  run --separate-stderr "$SL" snap --out "$T/snap" --daemon '' --daemon 'node' --daemon "$DAEMON"
  [ "$status" -eq 0 ] && [[ "$stderr" == *'--daemon ""'* && "$stderr" == *'--daemon "node"'* ]] || { echo "$stderr"; return 1; }
  [ "$(wc -l <<<"$stderr" | tr -d ' ')" -eq 2 ] || { echo "$stderr"; return 1; }
  [ "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["daemons"])' "$T/snap")" = "['$DAEMON']" ]
  { row 111 110 14:00:00 'node build'; } >>"$T/ps"
  run "$SL" diff "$T/snap"
  [ "$status" -eq 1 ] && [[ "$output" == "process pid=111 "* ]] || { echo "$output"; return 1; }
}

@test "daemons tells this chat's from another's and a new one from an old one" {
  before; row 300 121 08:00:00 "node /x/$DAEMON" >>"$T/ps"; STAGE_LEFTOVERS_NOW=$((STAGE_LEFTOVERS_NOW - 7200)) snap --daemon "$DAEMON"
  { row 302 121 14:00:00 "node /y/$DAEMON"; row 303 302 14:00:01 "sh $DAEMON child"
    row 304 210 14:00:00 "node /z/$DAEMON"; } >>"$T/ps"
  run "$SL" daemons "$T/snap"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [ "$(sed -E 's/ start=[0-9]+//; s/ cmd=.*//' <<<"$output")" = "daemon pid=300 new=0 own=1
daemon pid=302 new=1 own=1
daemon pid=304 new=1 own=0" ] || { echo "$output"; return 1; }
}

@test "daemons does not name a shell that only holds the pattern in its command text" {
  before; snap --daemon "$DAEMON"
  { row 130 100 14:00:00 "zsh -c snap --daemon '$DAEMON'"; row 300 121 14:00:00 "node /x/$DAEMON"; } >>"$T/ps"
  run "$SL" daemons "$T/snap"
  [ "$status" -eq 1 ] && [ "$(wc -l <<<"$output" | tr -d ' ')" -eq 1 ] && [[ "$output" == "daemon pid=300 "* ]] || { echo "$output"; return 1; }
}

@test "daemons says nothing for a snapshot taken without --daemon" {
  before; snap; row 300 121 14:00:00 "node /x/$DAEMON" >>"$T/ps"
  run "$SL" daemons "$T/snap"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "daemons reads a snapshot of an older version, which has no daemons key, as an empty list" {
  before; snap; row 300 121 14:00:00 "node /x/$DAEMON" >>"$T/ps"
  python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); d.pop("daemons"); json.dump(d, open(sys.argv[1], "w"))' "$T/snap"
  run "$SL" daemons "$T/snap"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$output"; return 1; }
  run "$SL" diff "$T/snap"
  [ "$status" -eq 1 ] && [[ "$output" == "process pid=300 "* ]] || { echo "$output"; return 1; }
}

@test "a session name follows the task, not its status, and differs between tasks" {
  mk() { mkdir -p "$1"; : >"$1/Task.md"; }
  mk "$T/a/tasks/ACTIVE/723-x"; mk "$T/b/tasks/ACTIVE/723-x"; mk "$T/a/tasks/ACTIVE/052-e/1.step"; mk "$T/a/tasks/ACTIVE/052-e/2.step"
  one="$("$SL" session-name "$T/a/tasks/ACTIVE/723-x")"
  [[ "$one" =~ ^spine-723-[0-9a-f]{6}$ ]] || { echo "$one"; return 1; }
  [ "$one" != "$("$SL" session-name "$T/b/tasks/ACTIVE/723-x")" ]
  mkdir "$T/a/tasks/DONE"; mv "$T/a/tasks/ACTIVE/723-x" "$T/a/tasks/DONE/"
  [ "$one" = "$("$SL" session-name "$T/a/tasks/DONE/723-x")" ]
  ln -s "$T/a/tasks" "$T/link"; [ "$one" = "$("$SL" session-name "$T/link/DONE/723-x")" ]
  s1="$("$SL" session-name "$T/a/tasks/ACTIVE/052-e/1.step")"; s2="$("$SL" session-name "$T/a/tasks/ACTIVE/052-e/2.step")"
  [[ "$s1" =~ ^spine-052-[0-9a-f]{6}$ ]] && [ "$s1" != "$s2" ] || { echo "$s1 $s2"; return 1; }
}

@test "session-name of a folder that does not exist is a usage error" {
  run -2 "$SL" session-name "$T/none"
}

RUNNER='-scheme NeutralRunner'
# A snapshot taken two hours before the rows a test adds, which are all after it.
early() { STAGE_LEFTOVERS_NOW=$((STAGE_LEFTOVERS_NOW - 7200)) "$@"; }

@test "a nested chat's runner and what only mentions the text below a Bash-tool shell are not own" {
  before; early snap --daemon "$RUNNER"
  { row 130 100 14:00:00 'zsh -c claude -p x'; row 131 130 14:00:00 'claude -p x'; row 132 131 14:00:00 'node srv'
    row 300 132 14:00:01 'xcodebuild -scheme NeutralRunner'
    row 133 130 14:00:02 'claude -p why does -scheme NeutralRunner hang'
    row 134 130 14:00:02 "python3 -c print('-scheme NeutralRunner')"
    row 140 100 14:00:03 'node mcp'; row 301 140 14:00:04 'xcodebuild -scheme NeutralRunner'; } >>"$T/ps"
  run "$SL" daemons "$T/snap"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
  [ "$(sed -E 's/ start=[0-9]+//; s/ cmd=.*//' <<<"$output")" = "daemon pid=300 new=1 own=0
daemon pid=301 new=1 own=1" ] || { echo "$output"; return 1; }
}

@test "diff shows what a Bash-tool shell started even when its command text holds the pattern" {
  before; snap --daemon "$RUNNER"
  { row 130 100 14:00:00 "zsh -c python3 -c print('-scheme NeutralRunner')"; row 131 130 14:00:01 "python3 -c print('-scheme NeutralRunner')"; } >>"$T/ps"
  run "$SL" diff "$T/snap"
  [ "$status" -eq 1 ] && [[ "$output" == "process pid=131 "* ]] || { echo "$output"; return 1; }
}

@test "a wrapper shell a server started counts as a daemon" {
  before; early snap --daemon "$RUNNER"
  { row 300 121 14:00:00 "sh -c xcodebuild test -scheme NeutralRunner"; row 301 300 14:00:01 'xctest'; } >>"$T/ps"
  run "$SL" daemons "$T/snap"
  [ "$status" -eq 1 ] && [[ "$output" == "daemon pid=300 start="*" new=1 own=1 "* ]] || { echo "$output"; return 1; }
  run "$SL" diff "$T/snap"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "a session whose own command holds the text does not make what is below it a daemon" {
  { row 100 1 09:00:00 'claude fix the -scheme NeutralRunner build'
    row 110 100 09:00:01 'node xcodebuildmcp'; row 200 1 09:00:00 claude; } >"$T/ps"
  early snap --daemon "$RUNNER"
  { row 111 110 14:00:00 'xcodebuild test -scheme App'
    row 300 110 14:00:01 'xcodebuild -scheme NeutralRunner'; } >>"$T/ps"
  run "$SL" diff "$T/snap"
  [ "$status" -eq 1 ] && [ "$(wc -l <<<"$output" | tr -d ' ')" -eq 1 ] && [[ "$output" == "process pid=111 "* ]] || { echo "$output"; return 1; }
  run "$SL" daemons "$T/snap"
  [ "$(sed -E 's/ start=[0-9]+//; s/ cmd=.*//' <<<"$output")" = "daemon pid=300 new=1 own=1" ] || { echo "$output"; return 1; }
}

@test "no daemon is own when the session pid is gone, was recycled after the snapshot, or hosts several threads" {
  before; snap --daemon "$DAEMON"
  row 300 121 14:00:00 "node /x/$DAEMON" >>"$T/ps"
  sed -i.bak "s/^100 1 100 $ME 0.0 Fri Sep 25 09:00:00 2026 claude\$/100 1 100 $ME 0.0 Fri Sep 25 15:30:00 2026 claude/" "$T/ps"
  run "$SL" daemons "$T/snap"
  [[ "$output" == "daemon pid=300 "*" own=0 "* ]] || { echo "recycled: $output"; return 1; }
  before; row 300 121 14:00:00 "node /x/$DAEMON" >>"$T/ps"
  sed -i.bak "s/^100 1 100 \(.*\) claude\$/100 1 100 \1 codex app-server --listen/" "$T/ps"
  run "$SL" daemons "$T/snap"
  [[ "$output" == "daemon pid=300 "*" own=0 "* ]] || { echo "app-server: $output"; return 1; }
  before; row 300 121 14:00:00 "node /x/$DAEMON" >>"$T/ps"
  run "$SL" daemons "$T/snap"
  [[ "$output" == "daemon pid=300 "*" own=1 "* ]] || { echo "plain: $output"; return 1; }
  grep -v '^100 ' "$T/ps" >"$T/ps2"; mv "$T/ps2" "$T/ps"
  run "$SL" daemons "$T/snap"
  [[ "$output" == "daemon pid=300 "*" own=0 "* ]] || { echo "gone: $output"; return 1; }
}

# Two chats run a task of one name at once and their snapshots are one file: chat B's snap overwrites chat
# A's, and what chat A then reads as its own is chat B's process.
@test "no daemon is own when another chat asks than the one that took the snapshot" {
  before; STAGE_LEFTOVERS_SESSION_PID=200 early snap --daemon "$DAEMON"
  { row 300 210 14:00:00 "node /b/$DAEMON"; row 301 121 14:00:00 "node /a/$DAEMON"; } >>"$T/ps"
  bare() { sed -E 's/ start=[0-9]+//; s/ cmd=.*//' <<<"$output"; }
  STAGE_LEFTOVERS_SESSION_PID=100 run "$SL" daemons "$T/snap"
  [ "$status" -eq 1 ] && [ "$(bare)" = "daemon pid=300 new=1 own=0
daemon pid=301 new=1 own=0" ] || { echo "asked by A: $status $output"; return 1; }
  STAGE_LEFTOVERS_SESSION_PID=200 run "$SL" daemons "$T/snap"
  [ "$status" -eq 1 ] && [ "$(bare)" = "daemon pid=300 new=1 own=1
daemon pid=301 new=1 own=0" ] || { echo "asked by B: $status $output"; return 1; }
}

@test "daemons finds the asking chat above itself and still prints the other chat's process, not own" {
  { row 50 1 08:00:00 'terminal'; row 100 50 09:00:00 claude; row 120 100 09:00:01 'node srv'
    row 200 50 09:00:00 claude; row 210 200 09:00:01 'node srv'; } >"$T/ps"
  STAGE_LEFTOVERS_SESSION_PID=200 early snap --daemon "$DAEMON"
  { row 300 210 14:00:00 "node /b/$DAEMON"; row 140 100 14:00:00 'zsh -c daemons'; row 141 140 14:00:00 'python3 -'; } >>"$T/ps"
  STAGE_LEFTOVERS_SESSION_PID='' STAGE_LEFTOVERS_SELF=141 run --separate-stderr "$SL" daemons "$T/snap"
  [ "$status" -eq 1 ] && [[ "$output" == "daemon pid=300 "*" new=1 own=0 "* && -z "$stderr" ]] || { echo "$status $output $stderr"; return 1; }
}

@test "daemons with no chat above it prints own=0, not an error" {
  before; snap --daemon "$DAEMON"
  { row 300 121 14:00:00 "node /x/$DAEMON"; row 400 1 14:00:00 'cron'; row 401 400 14:00:00 'python3 -'; } >>"$T/ps"
  STAGE_LEFTOVERS_SESSION_PID='' STAGE_LEFTOVERS_SELF=401 run --separate-stderr "$SL" daemons "$T/snap"
  [ "$status" -eq 1 ] && [[ "$output" == "daemon pid=300 "*" own=0 "* && -z "$stderr" ]] || { echo "$status $output $stderr"; return 1; }
}

@test "daemons leaves out the chain that ran it, even one a wrapper that is no shell holds" {
  before; snap --daemon "$DAEMON"
  { row 140 100 14:00:00 'env X=1'; row 141 140 14:00:00 "python3 stage-leftovers.sh daemons --daemon $DAEMON"; row 142 141 14:00:00 'ps'
    row 300 121 14:00:00 "node /x/$DAEMON"; } >>"$T/ps"
  STAGE_LEFTOVERS_SELF=142 run "$SL" daemons "$T/snap"
  [ "$status" -eq 1 ] && [ "$(wc -l <<<"$output" | tr -d ' ')" -eq 1 ] && [[ "$output" == "daemon pid=300 "* ]] || { echo "$output"; return 1; }
}

@test "a process that is a direct child of the session is no daemon, what runs under it is not hidden" {
  before; row 150 100 08:00:00 'xcodebuild test -scheme NeutralRunner' >>"$T/ps"
  early snap --daemon "$RUNNER"
  { row 151 100 14:00:00 "python3 -c print('-scheme NeutralRunner')"; row 152 100 14:00:00 'xcodebuild test -scheme NeutralRunner'
    row 153 150 14:00:01 'xctest App'
    row 140 100 14:00:02 'node mcp'; row 301 140 14:00:03 'xcodebuild -scheme NeutralRunner'; } >>"$T/ps"
  run "$SL" daemons "$T/snap"
  [ "$status" -eq 1 ] && [ "$(wc -l <<<"$output" | tr -d ' ')" -eq 1 ] && [[ "$output" == "daemon pid=301 "*" new=1 own=1 "* ]] || { echo "$output"; return 1; }
  run "$SL" diff "$T/snap"
  [ "$status" -eq 1 ] && [[ "$output" == "process pid=153 "* ]] || { echo "$output"; return 1; }
}
