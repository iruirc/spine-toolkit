#!/usr/bin/env bats
# A cleanup replaces the whole history, so what somebody else is at work on, or what a rewritten copy could not carry,
# stops it. prepare names every such thing at once. With nothing in the way it builds a backup and a rewritten copy, and
# gives them only when they pass its check. Either way the task repository stays as it is.

bats_require_minimum_version 1.5.0
load "$(dirname "$BATS_TEST_FILENAME")/../helpers/task-history"

setup() {
  hist_setup
  # A stand-in, so that a machine without git-filter-repo gives the same refusals; past them prepare ends with exit 2.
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

# --- the work folder

real() { PATH="${PATH#"$BATS_TEST_TMPDIR/bin:"}"; need_filter_repo; }   # git-filter-repo itself, not the stand-in
g() { git -C "$WORK" "$@"; }
id_of() { g rev-parse "$1:tasks/$2"; }   # <commit> <path below tasks>
builds() {   # <argument>…: prepare succeeds and changes nothing; NEW and OLD are then its two copies
  local before; before="$(snapshot)"
  prepare "$@"
  [ "$status" -eq 0 ] && [ "$before" = "$(snapshot)" ] || { echo "$status $output"; return 1; }
  MADE="$(sed -n 's/^work path=//p' <<<"$output")"; NEW="$MADE/rewritten.git"; OLD="$MADE/backup.git"
  made | grep -q "/$(basename "$MADE")\$" && [ -d "$NEW" ] || { made; return 1; }
}
fails() {   # <exit code> <pattern>: prepare ends so, leaves no work folder and changes nothing
  local before; before="$(snapshot)"
  prepare --sessions-closed; [ "$status" -eq "$1" ] && [ -z "$(made)" ] && [ "$before" = "$(snapshot)" ] || { echo "$status $output"; made; return 1; }
  says "$2"
}
gone_from_new() { ! git -C "$NEW" cat-file -e "$1" 2>/dev/null || { echo "still there: $1"; return 1; }; }
new_of() { awk -v c="$(g rev-parse "$1")" '$1 == c { print $2 }' "$MADE/commit-map.tsv"; }
numbers() { sed -n "s/^$1 //p" <<<"$output"; }

@test "prepare: a moved task, a merge, an annotated tag and a commit of a big file alone" {
  real
  local first gone alone; first="$(id_of HEAD DONE/041-a/x.png)"
  g mv tasks/DONE/041-a tasks/ACTIVE/; save moved; g mv tasks/ACTIVE/041-a tasks/DONE/; save back
  g checkout -q -b side; blob DONE/041-a/side.png 200000; save side; gone="$(id_of HEAD DONE/041-a/side.png)"; g rm -q tasks/DONE/041-a/side.png; save cleared
  g checkout -q main; blob DONE/041-a/only.png 150000; save 'only a file'; alone="$(id_of HEAD DONE/041-a/only.png)"
  g -c user.email=m@example.invalid merge -q --no-ff -m merged side; g tag -a v1 -m 'the tag'; g tag light side
  builds --sessions-closed
  for id in "$first" "$gone" "$alone"; do gone_from_new "$id"; done
  [ "$(git -C "$NEW" rev-list --all --count)" -eq "$(g rev-list --all --count)" ]
  [ "$(git -C "$NEW" for-each-ref --format='%(objecttype) %(refname)')" = "$(g for-each-ref --format='%(objecttype) %(refname)')" ]
  [ "$(git -C "$NEW" log --all --format='%s %an %ae %at %ct' | sort)" = "$(g log --all --format='%s %an %ae %at %ct' | sort)" ]
  [ "$(git -C "$NEW" rev-parse 'v1^{commit}')" = "$(new_of main)" ]; [ "$(git -C "$NEW" ls-tree -r --name-only main)" = tasks/DONE/041-a/Task.md ]
  # The numbers, and what report had estimated.
  [ "$(numbers 'removed')" = "versions=3 bytes=$(awk -F'\t' '!seen[$1]++ { n += $2 } END { print n }' "$MADE/removed.tsv")" ]
  local changed; changed="$(numbers commits)"; [ "$(numbers after | cut -d= -f2)" -lt 60000 ]; [ "$(numbers before | cut -d= -f2)" -gt 600000 ]
  cd "$PROJ"; run "$HIST" report; says "^commits linked=take $changed\$"
}

@test "prepare: a file that was small once leaves the commits where it is big, and no older content takes its place" {
  real
  printf 'small\n' >"$WORK/tasks/DONE/041-a/log.txt"; save small; blob DONE/041-a/log.txt 200000; save big; printf 'y\n' >"$WORK/tasks/DONE/041-a/y"; save after
  printf 'small\n' >"$WORK/tasks/DONE/041-a/log.txt"; save again
  builds
  at() { git -C "$NEW" ls-tree --name-only "$(new_of "$1")" tasks/DONE/041-a/log.txt; }
  [ -n "$(at HEAD~3)" ]; [ -z "$(at HEAD~2)" ]; [ -z "$(at HEAD~1)" ]; [ -n "$(at HEAD)" ]
}

@test "prepare: an id in a message names the new commit, as long as it was" {
  real
  local old; old="$(g rev-parse HEAD)"
  save "after ${old:0:9}, $old and ${old:0:8}x, 1234567"; builds
  local new; new="$(new_of HEAD~1)"; [ "$new" != "$old" ]
  [ "$(git -C "$NEW" log -1 --format=%s main)" = "after ${new:0:9}, $new and ${old:0:8}x, 1234567" ]
  # Two branches that name each other's commits: one of the ids is written before the commit it names, and stays.
  save here; old="$(g rev-parse HEAD)"; g checkout -q -b side HEAD~1; save "picked from $old"; old="$(g rev-parse HEAD)"
  g checkout -q main; save "see $old"; builds --sessions-closed
}

@test "prepare: linked files stay with keep and go with take; the work folders do not meet; removed.tsv and state" {
  real
  local linked; linked="$(id_of HEAD DONE/041-a/x.png)"
  printf 'x.png\n' >"$WORK/tasks/DONE/041-a/Done.md"; blob DONE/041-a/other.bin 120000; blob "DONE/041-a/a$(printf '\t')b" 110000; save two
  rm "$WORK/tasks/DONE/041-a/a$(printf '\t')b"; save three
  cd "$PROJ"; run "$HIST" prepare --linked keep; [ "$status" -eq 0 ]
  local kept; kept="$(sed -n 's/^work path=//p' <<<"$output")"
  git -C "$kept/rewritten.git" cat-file -e "$linked"
  builds; gone_from_new "$linked"; [ "$MADE" != "$kept" ]; [ -d "$kept" ]
  [[ "$MADE" == */Work-history-[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[0-9][0-9][0-9][0-9]* ]] || return 1
  cut -f1,3,4 "$MADE/removed.tsv" >"$BATS_TEST_TMPDIR/removed"
  grep -q '	gone	"tasks/DONE/041-a/a\\tb"$' "$BATS_TEST_TMPDIR/removed"
  grep -qx "$linked	linked	tasks/DONE/041-a/x.png" "$BATS_TEST_TMPDIR/removed"; grep -q '	unlinked	tasks/DONE/041-a/other.bin$' "$BATS_TEST_TMPDIR/removed"
  python3 - "$MADE/state" "$(cd "$WORK" && pwd -P)" "$(g rev-parse HEAD)" <<'PY'
import json, os, sys
s = json.load(open(sys.argv[1]))
assert os.path.realpath(s.pop("top")) == sys.argv[2] and os.path.basename(s.pop("project")) == "Proj"
assert len(bytes.fromhex(s.pop("id"))) == 16
assert s == {"version": 1, "head": "refs/heads/main", "refs": {"refs/heads/main": sys.argv[3]}, "lock": None, "moving": None, "written": {},
             "commit_base": None, "committing": [], "commit": None, "done": [],
             "hold": ["tasks/DONE/041-a/other.bin", "tasks/DONE/041-a/x.png"]}, s
PY
}

@test "prepare: a submodule in a closed task keeps its entry in every commit" {
  real
  g update-index --add --cacheinfo "160000,$(g rev-parse HEAD),tasks/DONE/041-a/lib"; mkdir "$WORK/tasks/DONE/041-a/lib"
  GIT_AUTHOR_DATE="@$HIST_AT +0000" GIT_COMMITTER_DATE="@$HIST_AT +0000" g commit -qm sub; printf 'y\n' >"$WORK/tasks/DONE/041-a/y"; g add tasks/DONE/041-a/y
  GIT_AUTHOR_DATE="@$HIST_AT +0000" GIT_COMMITTER_DATE="@$HIST_AT +0000" g commit -qm more
  builds --sessions-closed
  for commit in HEAD HEAD~1; do
    [ "$(git -C "$NEW" ls-tree "$(new_of "$commit")" tasks/DONE/041-a/lib)" = "$(g ls-tree "$commit" tasks/DONE/041-a/lib)" ]
  done
  [[ "$(git -C "$NEW" ls-tree main tasks/DONE/041-a/lib)" == 160000* ]] || return 1
}

@test "prepare: names with a space, brackets, a leading -- and Cyrillic letters" {
  real
  local n=0; for name in 'a b.png' 'a[1]*.png' '--force.png' "$(printf '\320\271.png')"; do blob "DONE/041-a/$name" $((110000 + n)); n=$((n + 1)); done
  save names; builds
  [ "$(git -C "$NEW" ls-tree -r --name-only main)" = tasks/DONE/041-a/Task.md ]; [ "$(numbers removed | cut -d' ' -f1)" = versions=5 ]
}

@test "prepare: backup.git is the repository as it was, hooks and settings too, and none of them counts" {
  real
  g checkout -q -b side; save side; g checkout -q main; g tag -a v1 -m tag; g update-ref refs/remotes/origin/theirs side; g branch -q -D side; g branch keeps v1; g update-ref refs/heads/also refs/remotes/origin/theirs
  g symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/theirs; g config remote.origin.url /nowhere
  mkdir "$BATS_TEST_TMPDIR/hooks"
  for hook in reference-transaction post-checkout pre-auto-gc post-rewrite; do
    printf '#!/bin/sh\n: >"%s/hooked"\nexit 1\n' "$BATS_TEST_TMPDIR" >"$BATS_TEST_TMPDIR/hooks/$hook"; chmod +x "$BATS_TEST_TMPDIR/hooks/$hook"
  done
  cp "$BATS_TEST_TMPDIR/hooks/"* "$WORK/.git/hooks/"; g config transfer.hideRefs refs/heads/also; g config core.worktree "$WORK"
  mkfifo "$WORK/.git/monitor.ipc"
  printf '[core]\n\thooksPath = %s/hooks\n[safe]\n\tbareRepository = explicit\n[transfer]\n\tfsckObjects = true\n' "$BATS_TEST_TMPDIR" >"$BATS_TEST_TMPDIR/global"
  export GIT_CONFIG_GLOBAL="$BATS_TEST_TMPDIR/global"; builds --sessions-closed; unset GIT_CONFIG_GLOBAL
  [ ! -e "$BATS_TEST_TMPDIR/hooked" ]; g fsck --connectivity-only
  [ "$(git -C "$OLD" for-each-ref)" = "$(g for-each-ref)" ]; git -C "$OLD" fsck --connectivity-only
  [ "$(git -C "$OLD" config core.bare)" = true ]; [ -x "$OLD/hooks/post-checkout" ]; [ "$(g config core.worktree)" = "$WORK" ]
  run git -C "$OLD" config core.worktree; [ "$status" -eq 1 ]
  # A remote's branch with no local one of its name does not become one.
  [ "$(git -C "$NEW" for-each-ref --format='%(refname)' | tr '\n' ' ')" = "refs/heads/also refs/heads/keeps refs/heads/main refs/tags/v1 " ]
}

@test "prepare: how many of the changed commits the server has" {
  real
  g update-ref refs/remotes/origin/main HEAD; save two; builds; [ "$(numbers commits)" = "changed=2 pushed=1" ]
}

@test "prepare: signatures go, of a commit, a tag and a merged tag, and the check lets them" {
  real
  local signed
  signed="$(g cat-file commit HEAD | awk '/^committer/ { print; print "gpgsig -----BEGIN PGP SIGNATURE-----\n \n abc\n -----END PGP SIGNATURE-----\nmergetag object 1\n type commit\n tag v0"; next } { print }' | g hash-object -t commit -w --stdin)"
  g update-ref refs/heads/main "$signed"
  { printf 'object %s\ntype commit\ntag v1\ntagger t <t@example.invalid> %s +0000\n\nthe tag\n' "$signed" "$HIST_AT"
    printf -- '-----BEGIN PGP SIGNATURE-----\n\nabc\n-----END PGP SIGNATURE-----\n'; } | g mktag >"$BATS_TEST_TMPDIR/tag"
  g update-ref refs/tags/v1 "$(cat "$BATS_TEST_TMPDIR/tag")"
  builds; [ "$(git -C "$NEW" cat-file tag v1 | tail -1)" = 'the tag' ]
  output="$(git -C "$NEW" cat-file commit main)"; lacks 'gpgsig|mergetag'; says '^committer '
  cd "$PROJ"; run "$HIST" report; says '^signed commits=1 tags=1$'
}

# <python>: runs it with old, new, the map m and the chosen ids, and verify as v(); says "failed" when that fails.
checking() {
  python3 -B - "$ROOT/scripts/lib" "$MADE" "$1" <<'PY'
import os, subprocess, sys
sys.path.insert(0, sys.argv[1])
import history_prepare as p
work = sys.argv[2]
old, new = work + "/backup.git", work + "/rewritten.git"
m = dict(line.split() for line in open(work + "/commit-map.tsv"))
ids = {line.split("\t")[0] for line in open(work + "/removed.tsv")}
def git(*args, stdin=None):
    return subprocess.run(["git", "-C", new, *args], input=stdin, stdout=subprocess.PIPE, check=True).stdout
def put(raw):
    """Makes raw the commit main is at, in the copy and in the map."""
    tip = git("rev-parse", "main").decode().strip()
    now = git("hash-object", "-t", "commit", "-w", "--stdin", stdin=raw).decode().strip()
    m[next(o for o, n in m.items() if n == tip)] = now
    git("update-ref", "refs/heads/main", now)
raw = git("cat-file", "commit", "main")
def v():
    try:
        p.verify(old, new, m, ids)
        print("passed")
    except p.Failed as e:
        print("failed:", e)
exec(sys.argv[3])
PY
}

@test "verify: fails for each thing that differs" {
  real
  printf 'y\n' >"$WORK/tasks/DONE/041-a/y"; save two; g tag -a v1 -m 'the tag' HEAD~1; builds --sessions-closed
  cp -R "$NEW" "$BATS_TEST_TMPDIR/good"
  bad() {   # <pattern> <python that changes the copy or the map>
    run checking "$2
v()"
    says "^failed: .*$1" || return 1; rm -rf "$NEW"; cp -R "$BATS_TEST_TMPDIR/good" "$NEW"
  }
  run checking 'put(raw); v()'; [ "$output" = passed ] || { echo "$output"; return 1; }
  bad 'at tasks' 'put(raw.replace(raw[5:45], git("mktree", stdin=b"").strip()))'
  bad 'at extra' 'b = git("hash-object", "-w", "--stdin", stdin=b"x").strip()
put(raw.replace(raw[5:45], git("mktree", stdin=git("ls-tree", "main") + b"100644 blob %s\textra\n" % b).strip()))'
  bad 'at tasks/DONE/041-a/y' 'subprocess.run("""export GIT_INDEX_FILE=changed; git read-tree main
git update-index --add --cacheinfo 100755,$(git rev-parse main:tasks/DONE/041-a/y),tasks/DONE/041-a/y""", shell=True, cwd=new, check=True)
os.environ["GIT_INDEX_FILE"] = "changed"; put(raw.replace(raw[5:45], git("write-tree").strip()))'
  bad 'author' 'put(raw.replace(b"author tester", b"author another"))'
  bad 'committer' 'at = raw.index(b"committer"); put(raw[:at] + raw[at:].replace(b"+0000", b"+0100", 1))'
  bad 'another message' 'put(raw.replace(b"two", b"six"))'
  bad 'other parents' 'put(b"\n".join(l for l in raw.split(b"\n") if not l.startswith(b"parent")))'
  bad 'list of rewritten commits' 'm.popitem()'
  bad 'branches or tags: refs/heads/more' 'git("branch", "more", "main")'
  bad 'refs/tags/v1 is at another object' 'git("update-ref", "refs/tags/v1", "main")'
  bad 'refs/tags/v1 has another tagger or message' 'git("update-ref", "refs/tags/v1", git("mktag", stdin=git("cat-file", "tag", "v1").replace(b"the tag", b"a tag")).decode().strip())'
  bad 'still holds a version' 'git("hash-object", "-w", "--stdin", stdin=subprocess.run(["git", "-C", old, "cat-file", "blob", list(ids)[0]], stdout=subprocess.PIPE).stdout)'
}

@test "prepare: two commits that only a big file told apart would become one, so it is an error" {
  real
  g checkout -q -b side; blob DONE/041-a/one.png 110000; save same; g checkout -q main; g tag one side; g branch -q -D side; blob DONE/041-a/two.png 110000; save same
  fails 2 'two commits became one'
}

@test "prepare: a git-filter-repo that fails, at once or half way, or writes nothing" {
  fails 2 'git-filter-repo failed: exit 1'
  printf '#!/bin/sh\ngit update-ref -d refs/heads/main\nmkdir filter-repo; echo half >filter-repo/commit-map\necho "No space left on device" >&2\nexit 1\n' >"$BATS_TEST_TMPDIR/bin/git-filter-repo"
  fails 2 'git-filter-repo failed: No space left on device'
  printf '#!/bin/sh\nexit 0\n' >"$BATS_TEST_TMPDIR/bin/git-filter-repo"; fails 2 'left no list'
}

@test "prepare: SIGINT and SIGTERM remove the work folder and stop git-filter-repo" {
  printf '#!/bin/sh\nsleep 30 &\necho $! >"%s/child"\necho $$ >"%s/started"\nwait\n' "$BATS_TEST_TMPDIR" "$BATS_TEST_TMPDIR" >"$BATS_TEST_TMPDIR/bin/git-filter-repo"
  local before; before="$(snapshot)"
  cd "$PROJ"
  for name in SIGINT SIGTERM; do
    rm -f "$BATS_TEST_TMPDIR/started"
    run python3 - "$HIST" "$BATS_TEST_TMPDIR/started" "$name" <<'PY'
import os, signal, subprocess, sys, time
# A job in the background would hand on an ignored SIGINT.
run = subprocess.Popen([sys.argv[1], "prepare", "--linked", "take"], stderr=subprocess.PIPE,
                       preexec_fn=lambda: signal.signal(signal.SIGINT, signal.default_int_handler))
until = time.time() + 20
while not os.path.exists(sys.argv[2]) and time.time() < until and run.poll() is None:
    time.sleep(0.05)
run.send_signal(getattr(signal, sys.argv[3]))
said = run.communicate(timeout=20)[1].decode()
print(run.returncode, said)
PY
    [[ "$output" == "2 "*"interrupted"* ]] && [ -z "$(made)" ] || { echo "$name: $output"; made; return 1; }
    for _try in 1 2 3 4 5 6 7 8 9 10; do kill -0 "$(cat "$BATS_TEST_TMPDIR/child")" 2>/dev/null || break; sleep 0.2; done
    ! kill -0 "$(cat "$BATS_TEST_TMPDIR/child")" 2>/dev/null || { echo "$name: git-filter-repo goes on"; return 1; }
  done
  [ "$before" = "$(snapshot)" ]
}

@test "prepare: a change while the backup is made is a refusal" {
  meanwhile() {   # <python>: builds with it done right after the copy
    driver "import shutil, subprocess
def g(*a): subprocess.run(['git', '-C', repo.top, *a], check=True, stdout=subprocess.DEVNULL)
before = p.snapshot(repo.top); groups = s.group(repo, s.read_versions(repo), [], []); real = shutil.copytree
# Once: copytree calls itself for every folder below, and would find this in its place there too.
def copying(*a, **k): shutil.copytree = real; real(*a, **k); $1
shutil.copytree = copying
try:
    with p.new_work_folder(repo) as work: p.build(repo, work, before, groups, 'take')
except p.InTheWay as e: print([code for code, text in e.found])
except p.Refused as e: print('refused:', e)"
    [ "$status" -eq 0 ] && [ -z "$(made)" ] || { echo "$status $output"; made; return 1; }
  }
  meanwhile 'open(repo.top + "/new", "w").close()'; [ "$output" = "['dirty']" ] || { echo "$output"; return 1; }
  rm "$WORK/new"; meanwhile 'g("commit", "-q", "--allow-empty", "-m", "x")'; [[ "$output" == "refused: "*changed* ]] || { echo "$output"; return 1; }
}

@test "prepare: an object that is damaged where nothing reaches it stops it too, and is named" {
  real
  loose() { echo "$WORK/.git/objects/${1:0:2}/${1:2}"; }
  local one two; one="$(echo one | g hash-object -w --stdin)"; two="$(echo two | g hash-object -w --stdin)"
  cp "$(loose "$two")" "$BATS_TEST_TMPDIR/object"; cp -f "$(loose "$one")" "$(loose "$two")"
  fails 2 "$(basename "$WORK") itself is damaged.*${two:2}"
  rm -f "$(loose "$two")"; : >"$(loose "$two")"; fails 2 "itself is damaged.*${two:2}"
  # One that is whole and only badly formed does not.
  cp -f "$BATS_TEST_TMPDIR/object" "$(loose "$two")"; printf '120000 blob %s\t.gitmodules\n' "$two" | g mktree >/dev/null
  run g fsck; [ "$status" -ne 0 ]; builds
}

@test "prepare: a .git folder that is no whole copy: an object is missing, or its storage is a link" {
  local blob; blob="$(id_of HEAD DONE/041-a/Task.md)"
  mv "$WORK/.git/objects/${blob:0:2}/${blob:2}" "$BATS_TEST_TMPDIR/object"; fails 2 'itself is damaged.*missing'
  mv "$BATS_TEST_TMPDIR/object" "$WORK/.git/objects/${blob:0:2}/${blob:2}"
  mv "$WORK/.git/objects" "$BATS_TEST_TMPDIR/objects"; ln -s "$BATS_TEST_TMPDIR/objects" "$WORK/.git/objects"; fails 2 'objects in the .git folder is a link'
}

drop() { run "$HIST" discard "$1"; [ "$status" -eq "$2" ] || { echo "$status $output"; return 1; }; }

@test "discard: a work folder goes; one that apply has begun with, and one that is none, stay" {
  real
  builds; local state="$MADE/state"
  for begun in '"done": ["transfer"]'; do
    python3 -c 'import json, sys
s = json.load(open(sys.argv[1])); s.update(json.loads("{%s}" % sys.argv[2])); json.dump(s, open(sys.argv[1] + "2", "w"))' "$state" "$begun"
    cp "$state" "$state.kept"; mv "${state}2" "$state"; drop "$MADE" 1; [ -d "$OLD" ]; mv "$state.kept" "$state"
  done
  # A lock on the disk that is not the one the state names is somebody else's, and stays.
  sed 's/"lock": null/"lock": "abc"/' "$state" >"$state.tmp"; mv "$state.tmp" "$state"; grep -q '"abc"' "$state"
  printf 'x' >"$WORK/.git/index.lock"; cp -R "$MADE" "$BATS_TEST_TMPDIR/again"; drop "$MADE" 0; [ "$(cat "$WORK/.git/index.lock")" = x ]
  rm "$WORK/.git/index.lock"; mv "$BATS_TEST_TMPDIR/again" "$MADE"
  mv "$state" "$BATS_TEST_TMPDIR/state"; drop "$MADE" 2; [ -d "$OLD" ]
  sed 's/"version": 1/"version": 2/' "$BATS_TEST_TMPDIR/state" >"$state"; drop "$MADE" 2; [ -d "$OLD" ]
  mv "$BATS_TEST_TMPDIR/state" "$state"; drop "$MADE/" 0; [ -z "$(made)" ]
  run "$HIST" discard; [ "$status" -eq 2 ]; drop "$WORK" 2; [ -d "$WORK/.git" ]
}

@test "discard: only a folder whose state is whole, beside the task repository, under the name prepare gives" {
  real
  builds; local kept="$BATS_TEST_TMPDIR/kept" there; cp "$MADE/state" "$kept"; there="$(find "$MADE" | sort)"
  stays() {   # <python on s, the state>: with it discard is an error, and nothing goes
    python3 -c 'import json, sys
s = json.load(open(sys.argv[1])); exec(sys.argv[3]); json.dump(s, open(sys.argv[2], "w"))' "$kept" "$MADE/state" "$1"
    drop "$MADE" 2 && [ "$there" = "$(find "$MADE" | sort)" ] || { echo "$1"; return 1; }
  }
  stays 's = {"version": 1, "serial": 4}'; stays 's["version"] = True'; stays 's["version"] = 1.0'
  for key in id top project head refs hold lock moving written commit_base committing commit done; do stays "del s['$key']"; done
  stays 's["done"] = "transfer"'; stays 's["lock"] = 0'; stays 's["moving"] = True'; stays 's["hold"] = [1]'; stays 's["refs"] = {"refs/heads/main": 1}'; stays 's["top"] += "2"'
  cp "$kept" "$MADE/state"
  mkdir "$BATS_TEST_TMPDIR/else"; cp -R "$MADE" "$BATS_TEST_TMPDIR/else/"; drop "$BATS_TEST_TMPDIR/else/$(basename "$MADE")" 2
  cp -R "$MADE" "$WORK-history-mine"; drop "$WORK-history-mine" 2; [ -d "$WORK-history-mine/backup.git" ]; [ -d "$BATS_TEST_TMPDIR/else/$(basename "$MADE")/backup.git" ]
  drop "$MADE" 0; [ ! -e "$MADE" ]
}

@test "discard: what prepare did not make stops it before anything goes; .DS_Store does not" {
  real
  builds; printf 'mine\n' >"$MADE/notes.txt"; : >"$MADE/.DS_Store"; local there; there="$(find "$MADE" | sort)"
  drop "$MADE" 2; says 'notes\.txt'; [ "$there" = "$(find "$MADE" | sort)" ]
  rm "$MADE/notes.txt"
  # A folder under a name prepare gives to a file is not of prepare.
  for name in commit-map.tsv removed.tsv state.tmp .DS_Store; do
    [ ! -e "$MADE/$name" ] || mv "$MADE/$name" "$BATS_TEST_TMPDIR/aside"
    mkdir "$MADE/$name"; printf 'mine\n' >"$MADE/$name/note"; there="$(find "$MADE" | sort)"
    drop "$MADE" 2; says "$name"; [ "$there" = "$(find "$MADE" | sort)" ]
    rm -r "$MADE/$name"; [ ! -e "$BATS_TEST_TMPDIR/aside" ] || mv "$BATS_TEST_TMPDIR/aside" "$MADE/$name"
  done
  : >"$MADE/state.tmp"; drop "$MADE" 0; [ ! -e "$MADE" ]
}

@test "discard: the folder above may be spelled otherwise in the state, as long as it is the same one" {
  real
  mkdir "$BATS_TEST_TMPDIR/Above"; [ -d "$BATS_TEST_TMPDIR/above" ] || skip "this disk tells upper and lower case apart"
  mv "$PROJ" "$WORK" "$BATS_TEST_TMPDIR/Above/"; PROJ="$BATS_TEST_TMPDIR/Above/Proj"; WORK="$BATS_TEST_TMPDIR/Above/Work"
  builds; sed 's:/Above/Work":/above/Work":' "$MADE/state" >"$BATS_TEST_TMPDIR/state"; cp "$BATS_TEST_TMPDIR/state" "$MADE/state"
  grep -q '/above/Work"' "$MADE/state"; drop "$MADE" 0; [ ! -e "$MADE" ]
}

@test "prepare: an annotated tag with no tagger is named before the backup is made, one behind another tag too" {
  local tag; tag="$(printf 'object %s\ntype commit\ntag old\n\nthe tag\n' "$(g rev-parse HEAD)" | g hash-object -t tag -w --stdin --literally)"
  g update-ref refs/tags/old "$tag"; fails 2 'refs/tags/old .*no tagger'
  g tag -a outer -m outer old; g update-ref -d refs/tags/old
  driver 'p.back_up = lambda *a: print("a backup")
before = p.snapshot(repo.top); groups = s.group(repo, s.read_versions(repo), [], [])
try:
    with p.new_work_folder(repo) as work: p.build(repo, work, before, groups, "take")
except s.Failed as e: print("failed:", e)'
  says '^failed: refs/tags/outer .*no tagger'; lacks 'a backup'
}

@test "prepare: a mode git no longer writes is what the message names" {
  real
  local blob file; blob="$(id_of HEAD DONE/041-a/Task.md)"
  file="$(python3 -c 'import sys; sys.stdout.buffer.write(b"100664 f\0" + bytes.fromhex(sys.argv[1]))' "$blob" >"$BATS_TEST_TMPDIR/tree"; g hash-object -t tree -w --literally "$BATS_TEST_TMPDIR/tree")"
  g update-ref refs/heads/old "$(g commit-tree -m old "$file")"
  prepare --sessions-closed; [ "$status" -eq 2 ]; says 'at f: .*mode 100664.*100644'
}

@test "prepare: an error of the clone is one line" {
  local blob; blob="$(id_of HEAD DONE/041-a/Task.md)"
  cp -R "$WORK/.git" "$BATS_TEST_TMPDIR/backup.git"; rm -f "$BATS_TEST_TMPDIR/backup.git/objects/${blob:0:2}/${blob:2}"
  driver 'try: p.rewrite("'"$BATS_TEST_TMPDIR"'/backup.git", "'"$BATS_TEST_TMPDIR"'/rewritten.git")
except s.Failed as e: print("failed:", e)'
  says '^failed: git clone failed: .*; '; [ "${#lines[@]}" -eq 1 ]
}
