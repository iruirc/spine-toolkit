#!/usr/bin/env bats
# apply is the only part of a cleanup that writes into the owner's repository. Whatever it finds changed since prepare
# stops it with nothing touched, and wherever it is cut off, a second run ends as one that was not.

bats_require_minimum_version 1.5.0
load "$(dirname "$BATS_TEST_FILENAME")/../helpers/task-history"

# Two prepared repositories for the file: base, and solo with one branch and no tag. Each test gets one at the same path,
# since the work folder names that path.
setup_file() {
  command -v git-filter-repo >/dev/null || return 0
  local live="$BATS_FILE_TMPDIR/live"
  for kind in base solo; do
    mkdir "$live"; BATS_TEST_TMPDIR="$live" hist_setup
    export ROOT HIST PROJ WORK HIST_AT HIST_STAMP
    "$kind"; cd "$PROJ"; "$HIST" prepare --linked take --sessions-closed >"$BATS_FILE_TMPDIR/prepared"
    cd "$BATS_FILE_TMPDIR"; mv "$live" "$BATS_FILE_TMPDIR/$kind"
  done
}

setup() { need_filter_repo; fresh; }

fresh() {   # [base|solo]
  rm -rf "$BATS_FILE_TMPDIR/live"; cp -Rp "$BATS_FILE_TMPDIR/${1:-base}" "$BATS_FILE_TMPDIR/live"
  MADE="$(find "$(dirname "$WORK")" -maxdepth 1 -name 'Work-history-*')"; NEW="$MADE/rewritten.git"
}

solo() { task DONE/041-a; blob DONE/041-a/x.png 120000; save one; printf 'two\n' >"$WORK/two"; save two; }
base() {
  # A letter in two code points, as a disk may hold it; git lists it as one.
  task DONE/041-a; blob DONE/041-a/x.png 120000; blob "DONE/041-a/$(printf '\320\270\314\206').png" 110000; blob 'DONE/041-a/a [1] b.png' 110000
  task DONE/050-epic; task DONE/050-epic/1.step; blob DONE/050-epic/1.step/shot.png 110000
  task DONE/044-d; blob DONE/044-d/big.bin 110000; printf '# mine\n*.tmp\n' >"$WORK/tasks/DONE/044-d/.gitignore"
  task ACTIVE/043-c; blob ACTIVE/043-c/open.png 110000; save one
  g update-ref refs/remotes/origin/main HEAD
  g checkout -q -b side; printf 'side\n' >"$WORK/side"; save side; g checkout -q main
  printf 'two\n' >"$WORK/two"; save two; g tag -a v1 -m 'the tag'; g tag light side
  # Two branches that are names for another ref, one of them for a ref that is not moved.
  g symbolic-ref refs/heads/alias refs/heads/main; g symbolic-ref refs/heads/far refs/remotes/origin/main
}

g() { git -C "$WORK" "$@"; }
says() { grep -qE -- "$1" <<<"$output" || { echo "no $1"; echo "$output"; return 1; }; }
fails() { echo "$1: $status $output"; return 1; }
applies() { cd "$BATS_FILE_TMPDIR"; run "$HIST" apply "$MADE"; }   # from outside the project
tips() { git -C "$1" for-each-ref --format='%(refname) %(objectname)' refs/heads refs/tags; }
locks() { find "$WORK/.git" -name 'index?*'; }
sums() { find "$WORK/tasks" -type f ! -name .gitignore -exec shasum {} + | sort; }
in_state() { python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))[sys.argv[2]])' "$MADE/state" "$1"; }

# <python>: apply up to the step mentions, after that code: a is the module, die(<name>, <when>) kills the process
# before or after the module's function of that name.
upto_hold() {
  cd "$BATS_FILE_TMPDIR"; run python3 -B -c 'import os, sys
sys.path.insert(0, sys.argv[1])
import history_apply as a, history_prepare as p, history_select as s
del a.STEPS[2:]
def die(name, when="before", at=a):
    real = getattr(at, name)
    def dying(*args, **how):
        if when == "after": real(*args, **how)
        os._exit(9)
    setattr(at, name, dying)
exec(sys.argv[3])
sys.exit(a.apply(sys.argv[2]))' "$ROOT/scripts/lib" "$MADE" "${1:-}"
}
# Killed when git had moved one branch of the transaction.
HALF='real = a.git
def half(*args, **how):
    if "update-ref" not in args or "--stdin" not in args or "-m" not in args: return real(*args, **how)
    new = a.rewritten_refs(sys.argv[2], a.load_state(sys.argv[2]))
    real("-C", args[1], "update-ref", "refs/heads/%s" % MOVED, new["refs/heads/%s" % MOVED]); os._exit(9)
a.git = half'
half() { printf 'MOVED = "%s"\n%s' "$1" "$HALF"; }   # <branch that moves>
# Killed when the state says that the refs may move, and before they do.
ANNOUNCED='real = a.save_state
def announced(work, state): real(work, state); state["moving"] and os._exit(9)
a.save_state = announced'
# Killed when all of it is done and only the state is not written.
UNSAVED='real = a.save_state
def unsaved(work, state):
    if state["done"]: os._exit(9)
    real(work, state)
a.save_state = unsaved'
# As it must be when transfer and hold are done.
result() { snapshot; locks; in_state done; in_state lock; }

@test "the refs move, the files stay on the disk, and git neither lists nor takes them" {
  local before; before="$(sums)"
  upto_hold; [ "$status" -eq 0 ] && [ -z "$output" ] || fails apply
  [ "$(tips "$WORK")" = "$(tips "$NEW")" ]; [ "$before" = "$(sums)" ]
  [ "$(g symbolic-ref refs/heads/alias)" = refs/heads/main ]; [ "$(g cat-file -t v1)" = tag ]
  # git holds this .gitignore: the block is a change to commit.
  [ "$(g status --porcelain)" = " M tasks/DONE/044-d/.gitignore" ]
  g add -A; [ "$(g diff --cached --name-only)" = tasks/DONE/044-d/.gitignore ]
  [ "$(g ls-files | grep -cE 'png|bin')" -eq 1 ]
  for name in x.png "$(printf '\320\270\314\206').png" 'a [1] b.png'; do
    [ -f "$WORK/tasks/DONE/041-a/$name" ]; g check-ignore -q -- "tasks/DONE/041-a/$name"
  done
  g check-ignore -q tasks/DONE/050-epic/1.step/shot.png; [ -e "$WORK/tasks/DONE/050-epic/1.step/.gitignore" ]
  [ "$(sed -n 1,3p "$WORK/tasks/DONE/044-d/.gitignore")" = "# mine
*.tmp
# spine task_size: begin" ]; [ "$(tail -n 1 "$WORK/tasks/DONE/044-d/.gitignore")" = '# spine task_size: end' ]
  [ -z "$(locks)" ]; [ "$(in_state done)" = "['transfer', 'hold']" ]; g fsck --connectivity-only
}

@test "apply runs from any folder; discard refuses after it, and a second apply has nothing to do" {
  local side before; side="$(git -C "$NEW" rev-parse side)"
  applies; [ "$status" -eq 0 ] || fails apply
  [ "$(g rev-parse side)" = "$side" ]; before="$(snapshot)"
  applies; [ "$status" -eq 0 ] && [ "$before" = "$(snapshot)" ] || fails again
  run "$HIST" discard "$MADE"; [ "$status" -eq 1 ] && [ -d "$MADE/backup.git" ] || fails discard
}

@test "apply needs one work folder of prepare" {
  for args in '' '--now' "$MADE $MADE"; do run "$HIST" apply $args; [ "$status" -eq 2 ] && says 'Usage: ' || fails "$args"; done
  run "$HIST" apply "$WORK"; [ "$status" -eq 2 ] || fails "$WORK"
}

refused() {   # <pattern>: apply ends with exit 1, names it, and leaves everything but its own refs as it was
  theirs() { snapshot | grep -v 'refs/spine-history/'; }
  local before; before="$(theirs)"
  applies; [ "$status" -eq 1 ] && says "$1" && [ "$before" = "$(theirs)" ] || fails "$1"
  [ -z "$(g for-each-ref refs/spine-history)" ] && [ "$(in_state lock)" = None ] || fails "$1: left"
}

@test "a change since prepare is a refusal: an edit, a new file, a branch, a commit; discard goes on working" {
  cp -p "$WORK/two" "$BATS_FILE_TMPDIR/two"
  printf 'x\n' >>"$WORK/two"; refused '^refuse code=dirty .*two'; cp -p "$BATS_FILE_TMPDIR/two" "$WORK/two"
  printf 'x\n' >"$WORK/new"; refused '^refuse code=dirty .*new'; rm "$WORK/new"
  g branch late; refused 'refs/heads/late'; g branch -D late
  g checkout -q side; refused 'HEAD'; g checkout -q main
  g commit -q --allow-empty -m late; refused 'refs/heads/main'
  [ -z "$(locks)" ]; run "$HIST" discard "$MADE"; [ "$status" -eq 0 ] && [ ! -e "$MADE" ] || fails discard
}

@test "a foreign index.lock is a refusal, and it stays" {
  printf 'x' >"$WORK/.git/index.lock"; refused '^refuse code=locked '; [ "$(cat "$WORK/.git/index.lock")" = x ]
  # It came after the first look.
  rm "$WORK/.git/index.lock"; upto_hold 'real = a.take_lock
def late(repo, *rest):
    open(os.path.join(repo.git_dir, "index.lock"), "w").close()
    real(repo, *rest)
a.take_lock = late
try: a.apply(sys.argv[2])
except p.InTheWay as e: print([code for code, text in e.found]); sys.exit(1)'
  [ "$status" -eq 1 ] && [ "$output" = "['locked']" ] || fails late
  [ -f "$WORK/.git/index.lock" ] && [ ! -s "$WORK/.git/index.lock" ]; [ "$(in_state lock)" = None ]; [ -z "$(g for-each-ref refs/spine-history)" ]
}

@test "a hook that refuses the transaction is a refusal; without it apply goes through" {
  printf '#!/bin/sh\n[ "$1" != prepared ] || { echo "not today" >&2; exit 1; }\n' >"$WORK/.git/hooks/reference-transaction"
  chmod +x "$WORK/.git/hooks/reference-transaction"
  refused 'not today|aborted by'; [ -z "$(locks)" ]
  rm "$WORK/.git/hooks/reference-transaction"
  # So does a lock on a ref, which a git command that was killed leaves.
  : >"$WORK/.git/refs/heads/side.lock"; refused 'side\.lock'; [ -e "$WORK/.git/refs/heads/side.lock" ]; rm "$WORK/.git/refs/heads/side.lock"
  upto_hold; [ "$status" -eq 0 ] || fails apply
}

@test "cut off anywhere, a second apply ends as an unbroken one" {
  local whole; upto_hold; [ "$status" -eq 0 ] || fails apply; whole="$(result)"
  # <what the lock must do to a commit>:<python>
  for case in 'open:die("fetch")' 'open:die("fetch", "after")' 'open:die("build_index", "after")' 'open:die("take_lock")' \
      'open:die("link", at=os)' 'held:die("link", "after", at=os)' 'held:die("check")' 'held:die("move_refs")' "held:$ANNOUNCED" "held:$(half side)" "held:$(half main)" "open:$UNSAVED" \
      'held:die("move_refs", "after")' 'held:die("swap_index")' 'open:die("swap_index", "after")' 'open:die("hold")' \
      'open:die("hold", "after")'; do
    fresh; upto_hold "${case#*:}"; [ "$status" -eq 9 ] || fails "$case"
    if [ "${case%%:*}" = held ]; then
      run g commit -q --allow-empty -m x; [ "$status" -ne 0 ] && says 'index\.lock' || fails "$case: commit"
    else
      [ ! -e "$WORK/.git/index.lock" ] || fails "$case: lock"
    fi
    upto_hold; [ "$status" -eq 0 ] && [ "$whole" = "$(result)" ] || { fails "$case" || true; diff <(echo "$whole") <(result); return 1; }
  done
}

@test "cut off after the refs moved: a lock removed by hand is made again, a foreign one stays and is exit 3" {
  local whole; upto_hold; whole="$(result)"
  fresh; upto_hold 'die("swap_index")'; printf 'x' >"$WORK/.git/index.lock"
  applies; [ "$status" -eq 3 ] && says '^step name=transfer$' && says 'index\.lock' || fails foreign
  [ "$(cat "$WORK/.git/index.lock")" = x ]; rm "$WORK/.git/index.lock"
  run "$HIST" discard "$MADE"; [ "$status" -eq 1 ] || fails discard
  upto_hold; [ "$status" -eq 0 ] && [ "$whole" = "$(result)" ] || fails again
  # The same with one branch moved and that of HEAD waiting.
  fresh; upto_hold "$(half side)"; [ "$status" -eq 9 ]; rm "$WORK/.git/index.lock"
  upto_hold; [ "$status" -eq 0 ] && [ "$whole" = "$(result)" ] || fails half
}

@test "a git command that outlives its apply keeps the next one out until it ends" {
  local gate="$BATS_FILE_TMPDIR/gate" whole; upto_hold; whole="$(result)"; fresh; : >"$gate"
  printf '#!/bin/sh\n[ "$1" = prepared ] || exit 0\n: >"%s.in"; while [ -e "%s" ]; do sleep 0.1; done\n' "$gate" "$gate" >"$WORK/.git/hooks/reference-transaction"
  chmod +x "$WORK/.git/hooks/reference-transaction"
  python3 -B -c 'import sys
sys.path.insert(0, sys.argv[1])
import history_apply as a
a.apply(sys.argv[2])' "$ROOT/scripts/lib" "$MADE" >/dev/null 2>&1 3>&- & local pid=$!
  until [ -e "$gate.in" ]; do sleep 0.1; done; kill -9 "$pid"; wait "$pid" || true
  applies; local code="$status" said="$output"; rm "$gate" "$gate.in"
  [ "$code" -eq 3 ] && [[ "$said" == *"another apply"* ]] || { echo "$code $said"; return 1; }
  rm "$WORK/.git/hooks/reference-transaction"
  for _ in 1 2 3 4 5 6 7 8 9 10; do upto_hold; [ "$status" -ne 0 ] || break; sleep 0.2; done
  [ "$status" -eq 0 ] && [ "$whole" = "$(result)" ] || fails after
}

# <when>: apply ends with exit 0 now, and the old history is in no branch, no tag and not in the index.
ends_well() {
  upto_hold; [ "$status" -eq 0 ] || fails "$1"
  [ -z "$(locks)" ] && [ -z "$(g ls-files | grep x.png)" ] && [ -z "$(g for-each-ref refs/spine-history/moved)" ] || fails "$1: left"
  [ -z "$(old_left)" ] || fails "$1: old history"
}
old_left() { g rev-list --branches --tags | grep -Fxf <(awk '$1 != $2 { print $1 }' "$MADE/commit-map.tsv"); }
kept() { run "$HIST" discard "$MADE"; [ "$status" -eq 1 ] && [ -d "$MADE/backup.git" ] || fails discard; }

@test "a branch renamed or a commit amended after the refs moved does not read as nothing moved" {
  fresh solo; upto_hold 'die("swap_index")'; g branch -m main master; kept; ends_well renamed; [ "$(g symbolic-ref HEAD)" = refs/heads/master ]
  fresh solo; upto_hold "$UNSAVED"; g commit -q --amend -m other; kept; ends_well amended; [ "$(g log -1 --format=%s)" = other ]
  fresh solo; upto_hold 'real = a.save_state
def full(work, state):
    if state["done"]: raise OSError(28, "No space left on device")
    real(work, state)
a.save_state = full'; [ "$status" -eq 3 ] && says 'No space' || fails full
  g branch -m main master; kept; ends_well full
}

late_commit() {   # <branch>: python that puts a commit on it with no index, as another program would
  printf 'def late(top):
    tip = s.asked(top, "commit-tree", "-p", "%s", "-m", "late", "%s^{tree}").decode().strip()
    s.asked(top, "update-ref", "refs/heads/%s", tip)\n' "$1" "$1" "$1"
}
AFTER_CHECK='real = a.check
def checking(repo, state): real(repo, state); late(repo.top)
a.check = checking
try: a.apply(sys.argv[2])
except a.Refused as e: print(e); sys.exit(1)'

@test "a branch that changes after the last look stops the whole transaction" {
  for branch in only main side; do
    if [ "$branch" = only ]; then fresh solo; branch=main; else fresh; fi
    upto_hold "$(late_commit "$branch")
$AFTER_CHECK"
    [ "$status" -eq 1 ] && says "refs/heads/$branch" && [ -z "$(locks)" ] && [ "$(in_state moving)" = None ] || fails "$branch"
    [ "$(g log -1 --format=%s "$branch")" = late ]; [ -z "$(g for-each-ref refs/spine-history)" ]; [ -n "$(g ls-files | grep x.png)" ]
    for other in $(g for-each-ref --format="%(refname:short)" refs/heads/main refs/heads/side); do [ "$(g rev-parse "$other")" = "$(git -C "$MADE/backup.git" rev-parse "$other")" ] || [ "$other" = "$branch" ] || fails "$other"; done
  done
}

onto_new() {   # <branch>: its last commit goes onto the new history, in a working copy of its own
  g worktree add -q --detach "$BATS_FILE_TMPDIR/live/aside" "refs/spine-history/heads/$1"
  git -C "$BATS_FILE_TMPDIR/live/aside" cherry-pick --allow-empty "$1" >/dev/null
  g update-ref "refs/heads/$1" "$(git -C "$BATS_FILE_TMPDIR/live/aside" rev-parse HEAD)"
  g worktree remove "$BATS_FILE_TMPDIR/live/aside"
}

@test "a commit on a branch that still waited is named, exit 3, until it is on the new history" {
  local plumb='late(os.environ["WORK"]); sys.exit(0)'
  # The branch of HEAD waits: the index waits too, and the lock stays.
  upto_hold "$(half side)"; upto_hold "$(late_commit main)
$plumb"
  applies; [ "$status" -eq 3 ] && says 'refs/heads/main' && [ -e "$WORK/.git/index.lock" ] || fails main; kept
  onto_new main; ends_well main; [ "$(g log -1 --format=%s)" = late ]; [ "$(g status --porcelain)" = " M tasks/DONE/044-d/.gitignore" ]
  # Another one waits: git can be used again, and the transfer has still not ended.
  fresh; upto_hold "$(half main)"; upto_hold "$(late_commit side)
$plumb"
  applies; [ "$status" -eq 3 ] && says 'refs/heads/side' && [ -z "$(locks)" ] && [ -z "$(g ls-files | grep x.png)" ] || fails side; kept
  onto_new side; ends_well side; [ "$(g log -1 --format=%s side)" = late ]
  # Committed as usual, once the lock was deleted by hand.
  fresh; upto_hold "$(half side)"; rm "$WORK/.git/index.lock"; printf 'late\n' >"$WORK/late"; g add late; g commit -qm late
  applies; [ "$status" -eq 3 ] && says 'refs/heads/main' || fails usual
  onto_new main; ends_well usual; [ "$(g show HEAD:late)" = late ]; [ "$(g status --porcelain)" = " M tasks/DONE/044-d/.gitignore" ]
}

@test "a new branch on the old history after the transaction was announced is a doubt, so it is exit 3 until it is gone" {
  upto_hold "$ANNOUNCED"
  [ "$status" -eq 9 ]; g branch late; g tag -a old -m old; g tag thing HEAD:two; kept
  applies; [ "$status" -eq 3 ] && says 'old history: refs/heads/late, refs/tags/old\.' || fails late
  g branch -D late; g tag -d old; ends_well late
}

@test "what is staged when the lock was deleted by hand is named, and not dropped" {
  upto_hold 'die("swap_index")'; rm "$WORK/.git/index.lock"; printf 'more\n' >"$WORK/more"; g add more
  applies; [ "$status" -eq 3 ] && says 'staged.*more' && [ -n "$(g ls-files more)" ] && [ -z "$(locks)" ] || fails staged
  lacks_png() { ! grep 'x\.png' <<<"$output"; }; lacks_png
  g restore --staged more; ends_well staged; [ -f "$WORK/more" ]
}

@test "a file that git holds again is named by hold, exit 3, until git lets go of it" {
  upto_hold 'die("hold")'; g add tasks/DONE/041-a/x.png; g commit -qm again
  applies; [ "$status" -eq 3 ] && says '^step name=hold$' && says 'tasks/DONE/041-a/x\.png' || fails again
  g check-ignore -q 'tasks/DONE/041-a/a [1] b.png'
  g rm -q --cached tasks/DONE/041-a/x.png; g commit -qm gone; upto_hold; [ "$status" -eq 0 ] || fails gone
  g check-ignore -q tasks/DONE/041-a/x.png
}

@test "the mark of a cleanup that has not ended stops another one, and says what to do" {
  g update-ref refs/spine-history/moved HEAD
  applies; [ "$status" -eq 1 ] && says 'refs/spine-history/moved' || fails foreign
  [ -n "$(g for-each-ref refs/spine-history/moved)" ]; run "$HIST" discard "$MADE"
  [ "$status" -eq 0 ] && [ -n "$(g for-each-ref refs/spine-history/moved)" ] || fails discard
}

@test "cut off after the swap: what the owner staged or committed since stays" {
  upto_hold 'die("swap_index", "after")'; [ "$status" -eq 9 ]
  printf 'late\n' >"$WORK/late"; g add late; g commit -qm late; printf 'more\n' >"$WORK/more"; g add more
  local head; head="$(g rev-parse HEAD)"
  upto_hold; [ "$status" -eq 0 ] || fails apply
  [ "$(g rev-parse HEAD)" = "$head" ]; [ "$(g diff --cached --name-only)" = more ]; [ -z "$(g ls-files | grep x.png)" ]
}

@test "cut off with the lock and nothing moved: a change made since is a refusal, and discard works again" {
  upto_hold 'die("move_refs")'; g branch late; refused 'refs/heads/late'; [ -z "$(locks)" ]
  run "$HIST" discard "$MADE"; [ "$status" -eq 0 ] && [ ! -e "$MADE" ] || fails discard
}

@test "discard after an apply cut off before its lock takes the refs and files of that apply too" {
  local before; before="$(snapshot)"
  upto_hold 'die("fetch", "after")'; [ -n "$(g for-each-ref refs/spine-history)" ]
  : >"$WORK/.git/refs/spine-history/heads/main.lock"; : >"$MADE/new-index"; : >"$MADE/new-index.lock"
  run "$HIST" discard "$MADE"; [ "$status" -eq 0 ] && [ ! -e "$MADE" ] && [ "$before" = "$(snapshot)" ] || fails discard
}

@test "an error once the refs have moved is exit 3 and names the step, an interruption too" {
  upto_hold 'def broken(repo, work, state): raise KeyboardInterrupt
a.hold = broken'
  [ "$status" -eq 3 ] && says '^step name=hold$' && says 'interrupted' || fails interrupted
  printf 'x' >"$WORK/.git/index.lock"; rm "$PROJ/SPINE.md"
  applies; [ "$status" -eq 3 ] && says '^step name=hold$' || fails config
  run bash -c '"$1" apply "$2" 2>&- | : ; exit "${PIPESTATUS[0]}"' - "$HIST" "$MADE"; [ "$status" -eq 3 ] || fails pipe
}

@test "SIGTERM while the refs move waits for the index" {
  upto_hold 'import signal
real = a.move_refs
def struck(*args, **how): os.kill(os.getpid(), signal.SIGTERM); real(*args, **how)
a.move_refs = struck'
  [ "$status" -eq 3 ] && says 'interrupted' || fails struck
  [ -z "$(locks)" ]; [ "$(tips "$WORK")" = "$(tips "$NEW")" ]; [ -z "$(g ls-files | grep x.png)" ]
  upto_hold; [ "$status" -eq 0 ] || fails again
}

@test "SIGTERM before the refs move undoes everything: exit 2" {
  local before; before="$(snapshot)"
  upto_hold 'import signal
def struck(*args): os.kill(os.getpid(), signal.SIGTERM)
a.check = struck
try: a.apply(sys.argv[2])
except KeyboardInterrupt: sys.exit(2)'
  [ "$status" -eq 2 ] && [ "$before" = "$(snapshot)" ] && [ -z "$(locks)" ] && [ "$(in_state lock)" = None ] || fails struck
}

@test "two at once: neither apply nor discard goes on beside a running apply" {
  python3 -c 'import fcntl, os, sys, time
fd = os.open(sys.argv[1], os.O_RDONLY); fcntl.flock(fd, fcntl.LOCK_EX); print("held", flush=True); time.sleep(60)' \
    "$MADE" >"$BATS_FILE_TMPDIR/held" 3>&- & local holder=$!
  until [ -s "$BATS_FILE_TMPDIR/held" ]; do :; done
  applies; local first="$status"; run "$HIST" discard "$MADE"; local second="$status"
  sed 's/"done": \[\]/"done": ["transfer"]/' "$MADE/state" >"$BATS_FILE_TMPDIR/begun"; cp "$BATS_FILE_TMPDIR/begun" "$MADE/state"
  applies; kill "$holder"; rm "$BATS_FILE_TMPDIR/held"
  [ "$first" -eq 1 ] && [ "$second" -eq 1 ] && [ -d "$MADE/backup.git" ] || fails "$first $second"
  [ "$status" -eq 3 ] && says '^step name=hold$' || fails begun
}

@test "a chosen file that is gone from the disk is named and passed over; what a hold that was cut off left is named and stays" {
  upto_hold 'die("hold")'; rm "$WORK/tasks/DONE/041-a/x.png"; : >"$WORK/tasks/DONE/041-a/.gitignore.77.tmp"
  upto_hold; [ "$status" -eq 0 ] && says 'not on the disk.*tasks/DONE/041-a/x\.png' || fails apply
  says 'tasks/DONE/041-a/\.gitignore\.77\.tmp'; rm "$WORK/tasks/DONE/041-a/.gitignore.77.tmp"
  g check-ignore -q 'tasks/DONE/041-a/a [1] b.png'; [ "$(g status --porcelain)" = " M tasks/DONE/044-d/.gitignore" ]
}

@test "a repository that keeps its refs in a reftable" {
  rm -rf "$MADE" "$WORK/.git"; GIT_DEFAULT_REF_FORMAT=reftable hist_repo "$WORK"
  [ "$(g rev-parse --show-ref-format 2>/dev/null)" = reftable ] || skip "git has no reftable"
  save one; g symbolic-ref refs/heads/alias refs/heads/main; g tag -a v1 -m tag
  cd "$PROJ"; "$HIST" prepare --linked take --sessions-closed >/dev/null
  MADE="$(find "$(dirname "$WORK")" -maxdepth 1 -name 'Work-history-*')"; NEW="$MADE/rewritten.git"
  upto_hold 'die("swap_index")'; [ "$status" -eq 9 ]; upto_hold; [ "$status" -eq 0 ] || fails apply
  [ "$(tips "$WORK")" = "$(tips "$NEW")" ]; [ "$(g status --porcelain)" = " M tasks/DONE/044-d/.gitignore" ]
}

@test "the owner's settings do not get in the way: hidden refs, a split index, pruning, the file monitor" {
  g config transfer.hideRefs refs; g config core.splitIndex true; g config fetch.prune true; g config protocol.allow never
  g config fetch.pruneTags true; g config submodule.recurse true; g update-index --split-index
  upto_hold; [ "$status" -eq 0 ] || fails apply
  [ "$(tips "$WORK")" = "$(tips "$NEW")" ]; [ "$(g status --porcelain)" = " M tasks/DONE/044-d/.gitignore" ]
}
