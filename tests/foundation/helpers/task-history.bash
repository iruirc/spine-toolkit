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
