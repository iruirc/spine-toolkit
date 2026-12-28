#!/usr/bin/env bats
# A cleanup replaces the whole history, so what somebody else is at work on, or what a rewritten copy could not carry,
# stops it. prepare names every such thing at once and leaves the task repository as it is.

bats_require_minimum_version 1.5.0
load "$(dirname "$BATS_TEST_FILENAME")/../helpers/task-history"

setup() {
  hist_setup
  # A stand-in, so that a machine without git-filter-repo gives the same refusals.
  mkdir "$BATS_TEST_TMPDIR/bin"; printf '#!/bin/sh\nexit 1\n' >"$BATS_TEST_TMPDIR/bin/git-filter-repo"
  chmod +x "$BATS_TEST_TMPDIR/bin/git-filter-repo"
  PATH="$BATS_TEST_TMPDIR/bin:$PATH"
  task DONE/041-a; blob DONE/041-a/x.png 300000; save one
}

prepare() { cd "$PROJ" && run "$HIST" prepare --linked take "$@"; }
codes() { sed -n 's/^refuse code=\([a-z-]*\) text=..*/\1/p' <<<"$output" | tr '\n' ' '; }
made() { find "$(dirname "$WORK")" -maxdepth 1 -name '*-history-*'; }
# <code>…: prepare refuses for these and nothing else, makes no work folder and changes nothing, the index included;
# report names the same and goes on.
refuses() {
  local before index="$WORK/.git/index"
  [ ! -f "$WORK/.git" ] || index="$(git -C "$WORK" rev-parse --absolute-git-dir)/index"
  state() { snapshot; [ ! -e "$index" ] || shasum "$index"; }
  before="$(state)"
  prepare --sessions-closed
  [ "$status" -eq 1 ] && [ "$(codes)" = "$* " ] || { echo "$status $output"; return 1; }
  report_too "$@" || return 1
  [ "$before" = "$(state)" ] && [ -z "$(made)" ] || { echo "changed: $(state)"; made; return 1; }
}
report_too() {
  cd "$PROJ"; run "$HIST" report
  [ "$status" -eq 0 ] && [ "$(codes)" = "$* " ] && grep -q '^mentions n=' <<<"$output" || { echo "report: $status $output"; return 1; }
}
says() { grep -qE -- "$1" <<<"$output" || { echo "no $1"; echo "$output"; return 1; }; }
lacks() { ! grep -E -- "$1" <<<"$output" || { echo "unexpected: $1"; return 1; }; }

driver() {   # <python>: what refusals gives, with the module as p and the repository as repo
  cd "$PROJ"; run python3 -B -c 'import os, sys
sys.path.insert(0, sys.argv[1])
import history_prepare as p, history_select as s
repo = s.open_repo(os.getcwd())
exec(sys.argv[2])' "$ROOT/scripts/lib" "$1"
}
# <code>…: refusals gives these and nothing else.
gives() {
  driver 'for refusal in p.refusals(repo): print("refuse code=%s text=%s" % refusal)'
  [ "$status" -eq 0 ] && [ "$(codes)" = "${*:+$* }" ] || { echo "$status $output"; return 1; }
}

@test "with nothing in the way prepare passes every check, and makes nothing yet" {
  prepare
  [ "$status" -eq 2 ] && [[ "$output" == *"not available yet"* ]] && [ -z "$(codes)" ] && [ -z "$(made)" ] || { echo "$status $output"; return 1; }
}

@test "prepare needs --linked, take or keep, once" {
  cd "$PROJ"
  for args in '' '--linked' '--linked all' '--linked take --linked keep' '--linked take --list'; do
    run "$HIST" prepare $args
    [ "$status" -eq 2 ] && [[ "$output" == *"Usage: "* ]] || { echo "$args: $status $output"; return 1; }
  done
}

@test "no-git: a task root outside git, or one git ignores" {
  mv "$WORK/.git" "$BATS_TEST_TMPDIR/away"
  for state in outside ignored; do
    [ "$state" = outside ] || { hist_repo "$WORK"; printf '/tasks/\n' >"$WORK/.gitignore"; }
    prepare; [ "$status" -eq 1 ] && [ "$(codes)" = "no-git " ] && [ "${#lines[@]}" -eq 1 ] || { echo "$status $output"; return 1; }
    cd "$PROJ"; run "$HIST" report
    [ "$status" -eq 0 ] && [ "$(codes)" = "no-git " ] && [ "${#lines[@]}" -eq 1 ] || { echo "$status $output"; return 1; }
  done
}

@test "with-code: the project config lies in the task repository" {
  mkdir "$WORK/app"; printf '# Project\n\n## Paths\n\n- Work: /Work -> ../../Work\n' >"$WORK/app/SPINE.md"
  ln -s ../../Work "$WORK/app/Work"; save two; PROJ="$WORK/app"
  refuses with-code
}

@test "dirty: an edit and new files, counted, ten of them named" {
  printf 'x\n' >>"$WORK/tasks/DONE/041-a/Task.md"; git -C "$WORK" config status.showUntrackedFiles no
  refuses dirty; says 'code=dirty text=1 .*tasks/DONE/041-a/Task.md'
  for n in 10 11 12 13 14 15 16 17 18 19 20; do printf 'x\n' >"$WORK/new $n"; done
  gives dirty; says 'code=dirty text=12 .*new 10, .*new 18 and 2 more$'; lacks 'new 19'
}

@test "dirty: a file flagged assume-unchanged, whose edits git does not show" {
  git -C "$WORK" update-index --assume-unchanged tasks/DONE/041-a/Task.md; printf 'x\n' >>"$WORK/tasks/DONE/041-a/Task.md"
  refuses dirty; says 'code=dirty text=1 .*assume-unchanged.*tasks/DONE/041-a/Task.md'
}

@test "dirty: a file flagged skip-worktree, named beside a new one" {
  git -C "$WORK" update-index --skip-worktree tasks/DONE/041-a/Task.md; gives dirty
  says 'code=dirty text=1 .*skip-worktree.*tasks/DONE/041-a/Task.md'
  printf 'x\n' >"$WORK/new"; gives dirty; says 'code=dirty text=1 not committed: new; 1 .*/Task.md'
}

@test "the owner's file monitor is not started" {
  printf '#!/bin/sh\n: >"%s/monitor"\n' "$BATS_TEST_TMPDIR" >"$BATS_TEST_TMPDIR/bin/watch"; chmod +x "$BATS_TEST_TMPDIR/bin/watch"
  git -C "$WORK" config core.fsmonitor "$BATS_TEST_TMPDIR/bin/watch"
  git -C "$WORK" --no-optional-locks status >/dev/null 2>&1; [ -e "$BATS_TEST_TMPDIR/monitor" ]; rm "$BATS_TEST_TMPDIR/monitor"
  prepare; [ "$status" -eq 2 ] && [ ! -e "$BATS_TEST_TMPDIR/monitor" ] || { echo "$status $output"; return 1; }
}

@test "worktree: another working copy, and the task repository being one" {
  git -C "$WORK" worktree add -q "$BATS_TEST_TMPDIR/second" -b other
  refuses worktree; says 'text=.*/second'
  git -C "$WORK" worktree remove "$BATS_TEST_TMPDIR/second"
  mv "$WORK/.git" "$BATS_TEST_TMPDIR/away"; printf 'gitdir: %s\n' "$BATS_TEST_TMPDIR/away" >"$WORK/.git"
  cd "$PROJ"; prepare; [ "$status" -eq 1 ] && [ "$(codes)" = "worktree " ] || { echo "$status $output"; return 1; }
}

@test "operation: a merge, a rebase, a bisect, a cherry-pick and a revert" {
  g() { git -C "$WORK" "$@" >/dev/null 2>&1; }
  g checkout -b side; printf 'a\n' >"$WORK/f"; save side; g checkout main; printf 'b\n' >"$WORK/f"; save main
  g merge --no-commit -s ours side; refuses operation; says 'code=operation text=.*merge'; g merge --abort
  run g rebase side; gives dirty operation detached; says 'code=operation text=.*rebase'; g rebase --abort
  g bisect start; gives operation; says 'code=operation text=.*bisect'; g bisect reset; gives
  picked_or_reverted
}

picked_or_reverted() {   # a pick of what is there already stops with nothing to commit; revert -n waits for a commit
  run git -C "$WORK" cherry-pick HEAD; gives operation; says 'code=operation text=not finished: cherry-pick$'
  git -C "$WORK" cherry-pick --quit; gives
  git -C "$WORK" revert -n HEAD; gives dirty operation; says 'code=operation text=not finished: revert$'
}

@test "operation: a cherry-pick and a revert where git keeps refs in a reftable" {
  rm -rf "$WORK/.git"; GIT_DEFAULT_REF_FORMAT=reftable hist_repo "$WORK"
  [ "$(git -C "$WORK" rev-parse --show-ref-format 2>/dev/null)" = reftable ] || skip "git has no reftable"
  save one; printf 'a\n' >"$WORK/f"; save two; gives
  picked_or_reverted
}

@test "detached: HEAD on a commit, and on a branch that has none" {
  git -C "$WORK" checkout -q --detach; refuses detached
  git -C "$WORK" symbolic-ref HEAD refs/heads/unborn; git -C "$WORK" read-tree --empty; rm -rf "$WORK/tasks/DONE/041-a"
  refuses detached nothing; says 'unborn'
}

@test "locked: an index.lock, which stays" {
  : >"$WORK/.git/index.lock"; refuses locked; [ -e "$WORK/.git/index.lock" ]
}

@test "run-json: a run that has not ended, hidden from git or not" {
  printf 'Run.json\n' >"$WORK/.gitignore"; save two; printf '{}\n' >"$WORK/tasks/DONE/041-a/Run.json"; touch -t "$HIST_STAMP" "$WORK/tasks/DONE/041-a/Run.json"
  refuses run-json; says 'text=.*tasks/DONE/041-a/Run.json'
}

@test "refs: a note, and not refs/spine-history" {
  git -C "$WORK" update-ref refs/spine-history/heads/main HEAD; gives
  git -C "$WORK" notes add -m x HEAD; refuses refs; says 'text=.*refs/notes/commits'
}

@test "incomplete: shallow, partial, sparse, and one that borrows objects" {
  git -C "$WORK" rev-parse HEAD >"$WORK/.git/shallow"; refuses incomplete; says 'text=.*shallow'; rm "$WORK/.git/shallow"
  git -C "$WORK" config remote.origin.promisor true; gives incomplete; says 'text=.*partial'
  git -C "$WORK" config remote.origin.promisor false; gives
  git -C "$WORK" config core.sparseCheckout true; gives incomplete; says 'text=.*sparse'; git -C "$WORK" config --unset core.sparseCheckout
  git clone -q --bare "$WORK" "$BATS_TEST_TMPDIR/lender.git"
  : >"$WORK/.git/objects/info/alternates"; gives
  printf '%s/objects\n' "$BATS_TEST_TMPDIR/lender.git" >"$WORK/.git/objects/info/alternates"; gives incomplete; says 'text=.*alternates'
}

@test "remote-ahead: a commit only the server's branch has" {
  local side; git -C "$WORK" update-ref refs/remotes/origin/main HEAD
  git -C "$WORK" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main; gives
  side="$(git -C "$WORK" commit-tree -p HEAD -m theirs 'HEAD^{tree}')"; git -C "$WORK" update-ref refs/remotes/origin/new "$side"
  refuses remote-ahead; says 'text=.*refs/remotes/origin/new'; lacks 'refs/remotes/origin/main'
}

@test "remote-ahead: a branch whose name holds a line break of Unicode" {
  local name; name="refs/remotes/origin/a$(printf '\302\205')b"
  git -C "$WORK" update-ref "$name" "$(git -C "$WORK" commit-tree -p HEAD -m theirs 'HEAD^{tree}')"
  gives remote-ahead; says "code=remote-ahead text=1 commits .*: $name\$"
}

@test "no-filter-repo: not in PATH, with how to install it" {
  mkdir "$BATS_TEST_TMPDIR/few"
  for tool in git python3 bash sh env dirname basename cat sed grep awk tr head tail sort uniq cut wc find mktemp rm readlink shasum; do
    ln -s "$(command -v "$tool")" "$BATS_TEST_TMPDIR/few/$tool"
  done
  PATH="$BATS_TEST_TMPDIR/few" refuses no-filter-repo; says 'text=.*install'
}

@test "space: less free than three times .git" {
  local before; before="$(snapshot)"
  driver 'import types
need = 3 * s.folder_bytes(repo.git_dir)
for free in need, need - 1:
    p.shutil.disk_usage = lambda path: types.SimpleNamespace(free=free)
    print([code for code, text in p.refusals(repo)])'
  [ "$output" = "[]
['space']" ] && [ "$before" = "$(snapshot)" ] || { echo "$output"; return 1; }
}

@test "work-folder: the folder above lies in another repository, or cannot be written" {
  git init -q "$BATS_TEST_TMPDIR"; refuses work-folder; rm -rf "$BATS_TEST_TMPDIR/.git"
  [ "$(id -u)" -ne 0 ] || return 0
  chmod a-w "$BATS_TEST_TMPDIR"; prepare; chmod u+w "$BATS_TEST_TMPDIR"
  [ "$status" -eq 1 ] && [ "$(codes)" = "work-folder " ] || { echo "$status $output"; return 1; }
}

@test "nothing: no version to take, or none with --linked keep" {
  printf 'x.png\n' >"$WORK/tasks/DONE/041-a/Done.md"; save two
  cd "$PROJ"; run "$HIST" prepare --linked keep; [ "$status" -eq 1 ] && [ "$(codes)" = "nothing " ] || { echo "$status $output"; return 1; }
  prepare; [ -z "$(codes)" ]
  run "$HIST" report; [ "$status" -eq 0 ] && [ -z "$(codes)" ]
  prepare --skip 041; [ "$status" -eq 1 ] && [ "$(codes)" = "nothing " ] || { echo "$status $output"; return 1; }
  mv "$WORK/tasks/DONE/041-a" "$WORK/tasks/ACTIVE/"; save three; refuses nothing
}

@test "a repository with no commit is refused, and reported" {
  rm -rf "$WORK/.git" "$WORK/tasks/DONE/041-a"; hist_repo "$WORK"; refuses detached nothing
}

@test "two things in the way are both named, and a check git gives no answer to refuses and hides no other" {
  : >"$WORK/.git/index.lock"; printf 'x\n' >"$WORK/new"; refuses dirty locked
  rm "$WORK/new"; printf '%040d refs/remotes/origin/main\n' 7 >"$WORK/.git/packed-refs"
  driver 'print([code for code, text in p.refusals(repo)])'
  [[ "$output" == *"'locked'"*"'remote-ahead'"* ]] || { echo "$output"; return 1; }
}

@test "a check that breaks refuses, and hides no other" {
  : >"$WORK/.git/index.lock"
  driver 'def broken(repo): raise ValueError("odd\nanswer")
p.CHECKS["dirty"] = broken
print(p.refusals(repo)[0], [code for code, text in p.refusals(repo)])'
  [ "$output" = "('dirty', 'not known: ValueError: odd answer') ['dirty', 'locked']" ] || { echo "$output"; return 1; }
}

@test "refusals leaves out what its caller holds itself, and works under its own index.lock" {
  : >"$WORK/.git/index.lock"
  driver 'print(p.refusals(repo, leave_out=("locked", "space", "no-filter-repo", "nothing")))'
  [ "$output" = "[]" ] || { echo "$output"; return 1; }
}

@test "recent: a file changed now names its task, until the sessions are closed" {
  touch "$WORK/tasks/DONE/041-a/x.png"
  prepare; [ "$status" -eq 1 ] && [ "$output" = "recent task=041-a" ] || { echo "$status $output"; return 1; }
  cd "$PROJ"; run "$HIST" report; [ "$status" -eq 0 ]; says '^recent task=041-a$'
  prepare --sessions-closed; [ "$status" -eq 2 ]; lacks '^recent '
  printf 'x\n' >"$WORK/new"; prepare; [ "$status" -eq 1 ]; says '^refuse code=dirty '; says '^recent task=041-a$'
}

@test "recent: a commit on any branch names the tasks it touched, a deletion and a move too; .DS_Store does not count" {
  : >"$WORK/tasks/.DS_Store"; printf '.DS_Store\n' >"$WORK/.gitignore"; task ACTIVE/042-b; task ACTIVE/043-c; save two
  touch "$WORK/tasks/.DS_Store"; prepare; [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
  git -C "$WORK" checkout -q -b side; git -C "$WORK" rm -q -r tasks/ACTIVE/042-b; git -C "$WORK" commit -qm gone
  git -C "$WORK" commit -q --allow-empty -m empty; git -C "$WORK" checkout -q main
  find "$WORK/tasks" -type f -exec touch -t "$HIST_STAMP" {} +
  prepare; [ "$status" -eq 1 ] && [ "$output" = "recent task=.
recent task=042-b" ] || { echo "$status $output"; return 1; }
}

@test "recent: a new commit below one with an old date is seen" {
  printf 'x\n' >"$WORK/tasks/DONE/041-a/new"; git -C "$WORK" add -A; git -C "$WORK" commit -qm now; save old
  prepare; [ "$status" -eq 1 ] && [ "$output" = "recent task=041-a" ] || { echo "$status $output"; return 1; }
}

@test "recent: printed before the history is read, as report does" {
  touch "$WORK/tasks/DONE/041-a/x.png"
  prepare --skip 041; [ "$status" -eq 1 ] && [ "${lines[0]}" = "recent task=041-a" ] && [[ "${lines[1]}" == "refuse code=nothing "* ]] || { echo "$status $output"; return 1; }
  prepare --skip nope; [ "$status" -eq 2 ]; says '^recent task=041-a$'
}

@test "recent: a folder that cannot be listed, or went away, is a change of nobody knows what" {
  driver 'import time
os.rename(os.path.join(repo.top, "tasks"), os.path.join(repo.top, "away")); print(p.recent(repo, time.time()))'
  mv "$WORK/away" "$WORK/tasks"; [ "$output" = "['.']" ] || { echo "$output"; return 1; }
  [ "$(id -u)" -ne 0 ] || return 0
  task ACTIVE/042-b; save two; mkdir "$WORK/tasks/ACTIVE/042-b/shut"; touch "$WORK/tasks/DONE/041-a/x.png"; chmod 0 "$WORK/tasks/ACTIVE/042-b/shut"
  prepare; local code="$status" said="$output"; cd "$PROJ"; run "$HIST" report; chmod 755 "$WORK/tasks/ACTIVE/042-b/shut"
  [ "$status" -eq 0 ]; says '^recent task=\.$'; says '^recent task=041-a$'; says '^mentions n='
  output="$said"; [ "$code" -eq 1 ]; says '^recent task=\.$'; says '^recent task=041-a$'
}
