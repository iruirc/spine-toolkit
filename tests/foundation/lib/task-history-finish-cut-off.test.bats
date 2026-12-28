#!/usr/bin/env bats
# Killed anywhere once the history has moved, apply goes on when it is run again and ends as one that was not.

bats_require_minimum_version 1.5.0
load "$(dirname "$BATS_TEST_FILENAME")/../helpers/task-history"

setup_file() { prepare_repos linked; }
setup() { need_filter_repo; fresh_linked; }

@test "cut off anywhere after the transfer, a second apply ends as an unbroken one" {
  local whole; applies; passes whole; whole="$(final)"
  fresh linked; steps 1; cp -Rp "$BATS_FILE_TMPDIR/live" "$BATS_FILE_TMPDIR/begun"
  for case in 'die("hold")' 'die("mentions")' 'die("replace")' 'die("replace", "after")' 'die("mentions", "after")' \
      'die("commit")' 'die("commit", "after")' 'die("free")' 'die("expire_reflogs")' 'die("expire_reflogs", "after")' \
      'die("free", "after")' 'die("finish")' 'die("remove", "after")' 'die("finish", "after")' "$KILLED_AFTER_COMMIT"; do
    fresh begun; steps 6 "$case"; [ "$status" -eq 9 ] || fails "$case"
    applies; passes "$case"; [ "$whole" = "$(final)" ] || { echo "$case"; diff <(echo "$whole") <(final); return 1; }
  done
}
