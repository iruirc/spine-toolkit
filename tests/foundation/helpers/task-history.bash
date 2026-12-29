#!/usr/bin/env bash
# Shared bats helpers over scripts/task-history.sh: a project and its task repository, both in $BATS_TEST_TMPDIR.
# Source from a .bats file via:
#   load "$(dirname "$BATS_TEST_FILENAME")/../helpers/task-history"

# $PROJ, a repository with SPINE.md and the link Work; $WORK, the task repository the link leads to, with no commit yet.
hist_setup() {
  ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)"
  HIST="$ROOT/scripts/task-history.sh"
  PROJ="$BATS_TEST_TMPDIR/Proj"
  WORK="$BATS_TEST_TMPDIR/Work"
  mkdir -p "$PROJ" "$WORK/tasks/TODO" "$WORK/tasks/ACTIVE" "$WORK/tasks/DONE"
  printf '# Project\n\n## Paths\n\n- Work: /Work -> ../Work\n' >"$PROJ/SPINE.md"
  ln -s ../Work "$PROJ/Work"
  hist_repo "$PROJ"
  hist_repo "$WORK"
  # Two hours ago, so that nothing here reads as work in progress.
  read -r HIST_AT HIST_STAMP < <(python3 -c 'import time
t = int(time.time()) - 7200
print(t, time.strftime("%Y%m%d%H%M.%S", time.localtime(t)))')
}

hist_repo() {   # <folder>: a repository on main that needs nothing of the user's git config
  git init -q -b main "$1"
  git -C "$1" config user.name tester
  git -C "$1" config user.email tester@example.invalid
  git -C "$1" config commit.gpgsign false
  # A commit may start git maintenance in the background, which packs the objects while a test copies or counts them.
  git -C "$1" config gc.auto 0
  git -C "$1" config maintenance.auto false
}

# <path below $WORK/tasks> <bytes>: random bytes, which do not compress.
blob() { mkdir -p "$(dirname "$WORK/tasks/$1")"; head -c "$2" /dev/urandom >"$WORK/tasks/$1"; }

task() { mkdir -p "$WORK/tasks/$1"; printf '# Task\n' >"$WORK/tasks/$1/Task.md"; }   # <STATUS>/<name>

save() {   # <message>: commits everything, the commit and the files two hours old
  find "$WORK" -name .git -prune -o -type f -exec touch -t "$HIST_STAMP" {} +
  git -C "$WORK" add -A
  GIT_AUTHOR_DATE="@$HIST_AT +0000" GIT_COMMITTER_DATE="@$HIST_AT +0000" git -C "$WORK" commit -q --allow-empty -m "$1"
}

ids() {   # the id of every blob a ref reaches
  git -C "$WORK" rev-list --objects --no-object-names --all \
    | git -C "$WORK" cat-file --batch-check='%(objecttype) %(objectname)' | sed -n 's/^blob //p' | sort
}

snapshot() {   # what a command that only reads leaves as it is
  git -C "$WORK" for-each-ref
  cat "$WORK/.git/HEAD"
  git -C "$WORK" ls-files -s
  git -C "$WORK" --no-optional-locks status --porcelain
  find "$WORK" -name .git -prune -o -type f -exec shasum {} + | sort
}

need_filter_repo() { command -v git-filter-repo >/dev/null || skip "git-filter-repo is not installed"; }

# --- for apply: repositories prepared once for a file, and a copy of one for each test

# <kind>...: calls the function of each name to fill a task repository, and prepares it.
prepare_repos() {
  command -v git-filter-repo >/dev/null || return 0
  local live="$BATS_FILE_TMPDIR/live" kind
  for kind in "$@"; do
    mkdir "$live"; BATS_TEST_TMPDIR="$live" hist_setup
    export ROOT HIST PROJ WORK HIST_AT HIST_STAMP
    "$kind"; cd "$PROJ"; "$HIST" prepare --linked take --sessions-closed >"$BATS_FILE_TMPDIR/prepared"
    cd "$BATS_FILE_TMPDIR"; mv "$live" "$BATS_FILE_TMPDIR/$kind"
  done
}

fresh() {   # [<kind>], base when not given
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
lacks() { if grep -E -- "$1" <<<"$output"; then return 1; fi; }
fails() { echo "$1: $status $output"; return 1; }
applies() { cd "$BATS_FILE_TMPDIR"; run "$HIST" apply "$MADE"; }   # from outside the project
tips() { git -C "$1" for-each-ref --format='%(refname) %(objectname)' refs/heads refs/tags; }
locks() { find "$WORK/.git" -name 'index?*'; }
sums() { find "$WORK/tasks" -type f ! -name .gitignore -exec shasum {} + | sort; }
in_state() { python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))[sys.argv[2]])' "$MADE/state" "$1"; }

upto_hold() { steps 2 "${1:-}"; }   # [<python>]
# <n> [<python>]: the first n steps of apply, after that code: a is the module, die(<name>, <when>) kills the process
# before or after the module's function of that name.
steps() {
  cd "$BATS_FILE_TMPDIR"; run python3 -B -c 'import os, sys
sys.path.insert(0, sys.argv[1])
import history_apply as a, history_prepare as p, history_select as s
del a.STEPS[int(sys.argv[4]):]
def die(name, when="before", at=a):
    real = getattr(at, name)
    def dying(*args, **how):
        if when == "after": real(*args, **how)
        os._exit(9)
    setattr(at, name, dying)
exec(sys.argv[3])
sys.exit(a.apply(sys.argv[2]))' "$ROOT/scripts/lib" "$MADE" "${2:-}" "$1"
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
# As it must be when the steps are done.
result() { snapshot; locks; in_state done; in_state lock; }
refused() {   # <pattern>: apply ends with exit 1, names it, and leaves everything but its own refs as it was
  theirs() { snapshot | grep -v 'refs/spine-history/'; }
  local before; before="$(theirs)"
  applies; [ "$status" -eq 1 ] && says "$1" && [ "$before" = "$(theirs)" ] || fails "$1"
  [ -z "$(g for-each-ref refs/spine-history)" ] && [ "$(in_state lock)" = None ] || fails "$1: left"
}
# <when>: apply ends with exit 0 now, and the old history is in no branch, no tag and not in the index.
ends_well() {
  upto_hold; [ "$status" -eq 0 ] || fails "$1"
  [ -z "$(locks)" ] && [ -z "$(g ls-files | grep x.png)" ] && [ -z "$(g for-each-ref refs/spine-history/moved)" ] || fails "$1: left"
  [ -z "$(old_left)" ] || fails "$1: old history"
}
old_left() { g rev-list --branches --tags | grep -Fxf <(awk '$1 != $2 { print $1 }' "$MADE/commit-map.tsv"); }
kept() { run "$HIST" discard "$MADE"; [ "$status" -eq 1 ] && [ -d "$MADE/backup.git" ] || fails discard; }

# --- for the steps after the history has moved

fresh_linked() {
  fresh linked
  # So that two runs make the same commit.
  export GIT_AUTHOR_DATE="@$HIST_AT +0000" GIT_COMMITTER_DATE="@$HIST_AT +0000"
  SERVER="$BATS_FILE_TMPDIR/live/server.git"; NOTES="$WORK/tasks/DONE/041-a/Notes.md"
}

DOC="docs: point task documents at the rewritten history"
FOREIGN=0123456789abcdef0123456789abcdef01234567

# Documents that name commits, and a server that holds all but the last commit, and a branch that is only there.
linked() {
  printf 'zero\n' >"$WORK/zero"; save zero
  task DONE/041-a; blob DONE/041-a/x.png 120000; save one
  local zero one; zero="$(g rev-parse HEAD~1)"; one="$(g rev-parse HEAD)"
  printf 'full %s,\r\nshort (%s)\r\nglued z%s %s_\r\nforeign %s 1234567\r\nstays %s \377\r\nlast %s' \
    "$one" "${one:0:8}" "${one:0:8}" "${one:0:8}" "$FOREIGN" "$zero" "${one:0:12}" >"$WORK/tasks/DONE/041-a/Notes.md"
  chmod 755 "$WORK/tasks/DONE/041-a/Notes.md"
  task DONE/044-d; blob DONE/044-d/big.bin 110000; printf '# mine\n' >"$WORK/tasks/DONE/044-d/.gitignore"
  task ACTIVE/043-c; printf 'See %s.\n' "${one:0:7}" >"$WORK/tasks/ACTIVE/043-c/a [1] $(printf '\320\270').md"; save two
  git init -q --bare -b main "$(dirname "$WORK")/server.git"; g remote add origin "$(dirname "$WORK")/server.git"
  g checkout -q -b feat/x; printf 'x\n' >"$WORK/feat"; save x; g tag gone; g checkout -q main
  g push -q origin main feat/x feat/x:only-there; g remote set-head origin main
  g tag -a v1 -m 'the tag'; g tag zero "$zero"; printf 'three\n' >"$WORK/three"; save three
}

now_is() { awk -v old="$1" '$1 == old { print $2 }' "$MADE/commit-map.tsv"; }   # <old id>
old_of() { git -C "$MADE/backup.git" rev-parse "$1"; }
count() { g rev-list --count HEAD; }
objects() { g cat-file --batch-all-objects --batch-check='%(objectname)'; }
chosen_left() { objects | grep -Fxf <(cut -f1 "$MADE/removed.tsv"); }
final() { snapshot; locks; in_state done; ls "$MADE"; objects | wc -l; }
passes() { [ "$status" -eq 0 ] || fails "$1"; }
# <step> <pattern>: apply ended with exit 3 in that step, and named it.
stopped() { [ "$status" -eq 3 ] && says "^step name=$1\$" && says "$2" || fails "$1"; }
# Killed when git has committed and nothing has looked at it yet.
KILLED_AFTER_COMMIT='real = a.git
def killed(*args, **how):
    done = real(*args, **how)
    if "commit" in args: os._exit(9)
    return done
a.git = killed'
