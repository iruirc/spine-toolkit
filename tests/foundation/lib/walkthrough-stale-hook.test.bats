#!/usr/bin/env bats
# hooks/walkthrough-stale: after Done the work on a task goes on in an ordinary session — the owner's
# pass of the manual checks, a recording, a decision — and nothing in a run is there to refresh
# Walkthrough.md. The hook is: after a `git commit` whose HEAD changes a finished task's records, it
# tells the session which walkthrough is older than them. It fires after every Bash call, so a call
# that is not a commit, a commit of anything else, and input it cannot read pass in silence.

bats_require_minimum_version 1.5.0

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  HOOK="$ROOT/hooks/walkthrough-stale"
  REPO="$BATS_TEST_TMPDIR/work"
  A="$REPO/tasks/ACTIVE/001-a"
  B="$REPO/tasks/ACTIVE/002-b"
  mkdir -p "$A" "$B"
  git -C "$REPO" init -q -b main
  local d f
  for d in "$A" "$B"; do
    printf '[TASK_TYPE] = FEATURE\n' >"$d/Task.md"
    for f in Walkthrough.md Done.md ManualChecks.md Questions.md; do echo "$f" >"$d/$f"; done
  done
  git -C "$REPO" add -A
  git -C "$REPO" -c user.name=t -c user.email=t@t commit -qm documents
}

# Changes each named path under $REPO and commits them all in one commit.
ci() {
  local f
  for f in "$@"; do mkdir -p "$(dirname "$REPO/$f")"; echo "$RANDOM" >>"$REPO/$f"; git -C "$REPO" add -- "$f"; done
  git -C "$REPO" -c user.name=t -c user.email=t@t commit -qm change
}

# Runs the hook on a PostToolUse input for a Bash call: $1 the command, $2 the session's cwd.
post() {
  python3 -c 'import json,sys; print(json.dumps({"session_id":"s-1","hook_event_name":"PostToolUse","tool_name":"Bash","tool_input":{"command":sys.argv[1]},"tool_response":{},"cwd":sys.argv[2]}))' \
    "$1" "$2" >"$BATS_TEST_TMPDIR/in"
  run --separate-stderr "$HOOK" <"$BATS_TEST_TMPDIR/in"
}

context() { python3 -c 'import json,sys; o=json.load(sys.stdin)["hookSpecificOutput"]; assert o["hookEventName"]=="PostToolUse"; print(o["additionalContext"])' <<<"$output"; }

sentence() { printf "Walkthrough.md of %s is older than the task's records (%s). Apply spine-toolkit:task-walkthrough → ## After Done to refresh it." "$1" "$2"; }

@test "a command without git commit says nothing" {
  ci tasks/ACTIVE/001-a/ManualChecks.md
  for c in 'ls' 'git status' 'git log --oneline'; do
    post "$c" "$REPO"
    [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$c: $status $output"; return 1; }
  done
}

@test "a records commit of a stale task names the folder and the file" {
  ci tasks/ACTIVE/001-a/ManualChecks.md
  post 'git add -A && git commit -m "record the pass"' "$REPO"
  [ "$status" -eq 0 ] || { echo "$status $stderr"; return 1; }
  [ "$(context)" = "$(sentence "$A" ManualChecks.md)" ] || { echo "$output"; return 1; }
}

@test "git -C <dir> commit is read from <dir>" {
  ci tasks/ACTIVE/001-a/Done.md
  post "git -C '$REPO' commit -m x" "$BATS_TEST_TMPDIR"
  [ "$(context)" = "$(sentence "$A" Done.md)" ] || { echo "$status $output"; return 1; }
  post "cd /tmp; git -C \"$REPO\" -c user.name=t commit -qm x" "$BATS_TEST_TMPDIR"
  [ "$(context)" = "$(sentence "$A" Done.md)" ] || { echo "$status $output"; return 1; }
}

@test "git commit inside an argument says nothing" {
  ci tasks/ACTIVE/001-a/ManualChecks.md
  for c in 'echo "git commit"' "grep 'git commit' notes.txt" 'printf %s git commit'; do
    post "$c" "$REPO"
    [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$c: $status $output"; return 1; }
  done
}

@test "a code commit, a task without Walkthrough.md and a fresh task say nothing" {
  ci src/code.txt
  post 'git commit -m code' "$REPO"
  [ -z "$output" ] || { echo "code: $output"; return 1; }
  git -C "$REPO" rm -q tasks/ACTIVE/002-b/Walkthrough.md
  ci tasks/ACTIVE/002-b/Done.md
  post 'git commit -m b' "$REPO"
  [ -z "$output" ] || { echo "no walkthrough: $output"; return 1; }
  ci tasks/ACTIVE/001-a/Done.md tasks/ACTIVE/001-a/Walkthrough.md
  post 'git commit -m a' "$REPO"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "fresh: $status $output"; return 1; }
}

@test "two stale tasks in one commit: one sentence each" {
  ci tasks/ACTIVE/001-a/Questions.md tasks/ACTIVE/001-a/Done.md tasks/ACTIVE/002-b/ManualChecks.md
  post 'git commit -m both' "$REPO"
  [ "$(context)" = "$(sentence "$A" 'Done.md, Questions.md') $(sentence "$B" ManualChecks.md)" ] || { echo "$output"; return 1; }
}

@test "unreadable input and a cwd outside git say nothing" {
  printf 'not json' >"$BATS_TEST_TMPDIR/in"
  run --separate-stderr "$HOOK" <"$BATS_TEST_TMPDIR/in"
  [ "$status" -eq 0 ] && [ -z "$output" ] && [ -z "$stderr" ] || { echo "$status $output $stderr"; return 1; }
  mkdir -p "$BATS_TEST_TMPDIR/plain"
  GIT_CEILING_DIRECTORIES="$BATS_TEST_TMPDIR" post 'git commit -m x' "$BATS_TEST_TMPDIR/plain"
  [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }
}

@test "hooks.json runs walkthrough-stale after Bash" {
  run python3 - "$ROOT" <<'PY'
import json, os, sys
root = sys.argv[1]
spec = json.load(open(os.path.join(root, 'hooks', 'hooks.json')))
post = [os.path.basename(h['command'].strip('"')) for e in spec['hooks'].get('PostToolUse', [])
        if e.get('matcher') == 'Bash' for h in e['hooks']]
if post != ['walkthrough-stale']:
    sys.exit('PostToolUse Bash hooks: %r' % post)
PY
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ -x "$HOOK" ] || { echo "not executable"; return 1; }
}

@test "cd <dir> before git commit is read from <dir>" {
  ci tasks/ACTIVE/001-a/ManualChecks.md
  post "cd '$REPO' && git commit -m x" "$BATS_TEST_TMPDIR"
  [ "$(context)" = "$(sentence "$A" ManualChecks.md)" ] || { echo "$status $output"; return 1; }
  post "cd tasks/ACTIVE && git add -A; git commit -m x" "$REPO"
  [ "$(context)" = "$(sentence "$REPO/tasks/ACTIVE/001-a" ManualChecks.md)" ] || { echo "relative: $status $output"; return 1; }
}

@test "a task root linked to a subfolder of a repository is read through the link" {
  local notes="$BATS_TEST_TMPDIR/notes" proj="$BATS_TEST_TMPDIR/proj"
  mkdir -p "$notes/tasks/ACTIVE" "$proj"
  mv "$A" "$notes/tasks/ACTIVE/"
  git -C "$notes" init -q -b main
  git -C "$notes" add -A
  git -C "$notes" -c user.name=t -c user.email=t@t commit -qm documents
  ln -s ../notes/tasks "$proj/Work"
  echo x >>"$notes/tasks/ACTIVE/001-a/Done.md"
  git -C "$notes" -c user.name=t -c user.email=t@t commit -qam done
  post 'git -C Work commit -m x' "$proj"
  [ "$(context)" = "$(sentence "$proj/Work/ACTIVE/001-a" Done.md)" ] || { echo "$status $output"; return 1; }
}

@test "a task folder with a non-ASCII name is found" {
  # A Cyrillic folder name, spelled in UTF-8 bytes: the source tree holds no Cyrillic outside locales.
  local u="$REPO/tasks/ACTIVE/003-$(printf '\320\267\320\260\320\274\320\265\321\202\320\272\320\270')"
  mkdir -p "$u"
  printf '[TASK_TYPE] = FEATURE\n' >"$u/Task.md"
  for f in Walkthrough.md Done.md ManualChecks.md Questions.md; do echo "$f" >"$u/$f"; done
  git -C "$REPO" add -A
  git -C "$REPO" -c user.name=t -c user.email=t@t commit -qm documents
  ci "${u#"$REPO/"}/ManualChecks.md"
  post 'git commit -m x' "$REPO"
  [ "$(context)" = "$(sentence "$u" ManualChecks.md)" ] || { echo "$status $output"; return 1; }
}
