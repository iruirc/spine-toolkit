#!/usr/bin/env bats
# A task repository keeps every screenshot its closed tasks ever committed. report says which of them could leave git,
# which cannot and why, and what a cleanup would change, without changing anything.

bats_require_minimum_version 1.5.0
load "$(dirname "$BATS_TEST_FILENAME")/../helpers/task-history"

setup() { hist_setup; }

report() { cd "$PROJ" && run "$HIST" report "$@"; }
# Lines of the last run: every pattern matches one whole line, and an unexpected exit shows the output.
ok() { [ "$status" -eq 0 ] || { echo "$status $output"; return 1; }; }
has() { local l; ok || return 1; for l in "$@"; do grep -qxE -- "$l" <<<"$output" || { echo "no line: $l"; echo "$output"; return 1; }; done; }
lacks() { ok && ! grep -E -- "$1" <<<"$output" || { echo "unexpected: $1"; echo "$output"; return 1; }; }
files() { grep -c '^file ' <<<"$output" || true; }
move() { mv "$WORK/tasks/$1" "$WORK/tasks/$2"; }

@test "a task that moved from TODO through ACTIVE to DONE has one unlinked file, under DONE" {
  task TODO/041-a; blob TODO/041-a/shots/x.png 300000; save one
  move TODO/041-a ACTIVE/; save two; move ACTIVE/041-a DONE/; save three
  report
  has 'file group=unlinked bytes=30[0-9]{4} path=tasks/DONE/041-a/shots/x.png' \
    'group name=unlinked versions=1 bytes=30[0-9]{4}' 'group name=gone versions=0 bytes=0' \
    'task name=041-a status=DONE gone=0 linked=0 unlinked=30[0-9]{4}' 'size git=[0-9]{6}'
  [ "$(files)" -eq 1 ] || { echo "$output"; return 1; }
}

@test "bytes an ACTIVE task has too are kept" {
  task DONE/041-a; blob DONE/041-a/x.png 300000; task ACTIVE/042-b
  cp "$WORK/tasks/DONE/041-a/x.png" "$WORK/tasks/ACTIVE/042-b/y.png"; save one
  report
  has 'file group=kept bytes=30[0-9]{4} why=other-task path=tasks/ACTIVE/042-b/y.png' 'group name=unlinked versions=0 bytes=0'
}

@test "a deleted file of an ACTIVE task is gone, under its last path" {
  task TODO/042-b; blob TODO/042-b/x.png 300000; save one; move TODO/042-b ACTIVE/; save two
  rm "$WORK/tasks/ACTIVE/042-b/x.png"; save three
  report
  has 'group name=gone versions=1 bytes=30[0-9]{4}' 'file group=gone bytes=30[0-9]{4} path=tasks/ACTIVE/042-b/x.png' \
    'task name=042-b status=ACTIVE gone=30[0-9]{4} linked=0 unlinked=0'
}

@test "a gone file counts with its task, which moved since, and one of no task on its own" {
  task ACTIVE/041-a; blob ACTIVE/041-a/x.png 300000; blob ../loose.bin 200000; save one
  rm "$WORK/tasks/ACTIVE/041-a/x.png" "$WORK/loose.bin"; save two; move ACTIVE/041-a DONE/; save three
  report
  has 'task name=041-a status=DONE gone=30[0-9]{4} linked=0 unlinked=0' 'task name=\. status=none gone=20[0-9]{4} linked=0 unlinked=0'
}

@test "the old version of a file is gone, the new one goes by its task" {
  task DONE/041-a; blob DONE/041-a/x.png 200000; save one; blob DONE/041-a/x.png 300000; save two
  report
  has 'file group=gone bytes=20[0-9]{4} path=tasks/DONE/041-a/x.png' 'file group=unlinked bytes=30[0-9]{4} path=tasks/DONE/041-a/x.png'
}

@test "a file of an ACTIVE task goes only when the owner names the task" {
  task ACTIVE/042-b; blob ACTIVE/042-b/x.png 300000; save one
  report
  has 'file group=kept bytes=30[0-9]{4} why=other-task path=tasks/ACTIVE/042-b/x.png'
  lacks '^file group=(gone|linked|unlinked)'
  report --task 042
  has 'file group=unlinked bytes=30[0-9]{4} path=tasks/ACTIVE/042-b/x.png'
  report --task 077
  [ "$status" -eq 2 ] && [[ "$output" == *"--task 077"* ]] || { echo "$status $output"; return 1; }
}

@test "a small file, a document and kept.txt are in no group" {
  task DONE/041-a; blob DONE/041-a/s.png 90000; blob DONE/041-a/Research.md 300000; blob DONE/041-a/kept.txt 300000; save one
  report; lacks '^file '
}

@test "a file that was a document under one of its names is in no group" {
  task DONE/041-a; blob DONE/041-a/log.txt 300000; save one
  mv "$WORK/tasks/DONE/041-a/log.txt" "$WORK/tasks/DONE/041-a/log.md"; save two; printf 'x\n' >"$WORK/tasks/DONE/041-a/log.md"; save three
  report; lacks '^file '
}

@test "a file outside every task folder is kept, one in DONE too" {
  blob DONE/x.png 300000; blob ../notes/y.png 200000; mkdir "$WORK/notes/Old"; printf 'x\n' >"$WORK/notes/Old/Task.md"
  blob ../notes/Old/z.png 150000; save one
  report
  has 'file group=kept bytes=30[0-9]{4} why=outside-tasks path=tasks/DONE/x.png' \
    'file group=kept bytes=20[0-9]{4} why=outside-tasks path=notes/y.png' \
    'file group=kept bytes=15[0-9]{4} why=outside-tasks path=notes/Old/z.png'
}

@test "a file its own report names is linked, by its name or percent-encoded" {
  task DONE/041-a; blob DONE/041-a/x.png 300000; blob "DONE/041-a/a b.png" 200000
  printf '![](x.png)\n![](a%%20b.png)\n' >"$WORK/tasks/DONE/041-a/Done.md"; save one
  report
  has 'file group=linked bytes=30[0-9]{4} path=tasks/DONE/041-a/x.png' 'doc of=tasks/DONE/041-a/x.png path=tasks/DONE/041-a/Done.md' \
    'file group=linked bytes=20[0-9]{4} path=tasks/DONE/041-a/a b.png' 'doc of=tasks/DONE/041-a/a b.png path=tasks/DONE/041-a/Done.md'
  [ "$(grep -A1 'group=linked bytes=3' <<<"$output" | tail -1)" = 'doc of=tasks/DONE/041-a/x.png path=tasks/DONE/041-a/Done.md' ]
}

@test "a file another document names by its task folder is linked, one named without the folder is not" {
  task DONE/041-a; task ACTIVE/042-b; mkdir "$WORK/docs"
  for f in x y z v w; do blob "DONE/041-a/shots/$f.png" 300000; done
  printf '![](../041-a/shots/x.png)\n![](y.png)\n(../041-a/) z.png\n' >"$WORK/tasks/ACTIVE/042-b/Done.md"
  printf '[v](../tasks/ACTIVE/042-b/../../DONE/041-a%%2Fshots/V.png) `042-b/../041-a/shots/w.png`\n' >"$WORK/docs/all.md"; save one
  report
  has 'doc of=tasks/DONE/041-a/shots/x.png path=tasks/ACTIVE/042-b/Done.md' 'doc of=tasks/DONE/041-a/shots/v.png path=docs/all.md' \
    'doc of=tasks/DONE/041-a/shots/w.png path=docs/all.md' 'group name=linked versions=3 bytes=[0-9]+' \
    'file group=unlinked bytes=30[0-9]{4} path=tasks/DONE/041-a/shots/y.png' \
    'file group=unlinked bytes=30[0-9]{4} path=tasks/DONE/041-a/shots/z.png'
}

@test "a file another document names through a folder with a space or a bracket is linked" {
  task DONE/041-a; mkdir -p "$WORK/docs/a"
  blob "DONE/041-a/my shots/x y.png" 300000; blob "DONE/041-a/my shots/z.png" 300000; blob "DONE/041-a/shots (1)/w.png" 300000
  blob "DONE/041-a/my shots/n.png" 300000
  printf '%s\n' '![](../../DONE/041-a/my%20shots/x%20y.png)' '![](<../../DONE/041-a/my shots/z.png>)' \
    '![](<../../DONE/041-a/shots (1)/w.png>)' >"$WORK/docs/a/all.md"; save one
  report
  has 'doc of=tasks/DONE/041-a/my shots/x y.png path=docs/a/all.md' 'doc of=tasks/DONE/041-a/my shots/z.png path=docs/a/all.md' \
    'doc of=tasks/DONE/041-a/shots \(1\)/w.png path=docs/a/all.md' 'file group=unlinked bytes=30[0-9]{4} path=tasks/DONE/041-a/my shots/n.png'
}

@test "a file of an epic's step is linked by a document of the epic" {
  task DONE/052-e; task DONE/052-e/1.step; blob DONE/052-e/1.step/x.png 300000
  printf 'see 1.step/x.png\n' >"$WORK/tasks/DONE/052-e/Done.md"; save one
  report
  has 'doc of=tasks/DONE/052-e/1.step/x.png path=tasks/DONE/052-e/Done.md' 'task name=052-e status=DONE gone=0 linked=30[0-9]{4} unlinked=0'
}

@test "--skip keeps a task or a folder, a gone file too, and a value that names nothing is an error" {
  task TODO/041-a; blob TODO/041-a/shots/x.png 300000; blob TODO/041-a/old.png 200000; save one
  move TODO/041-a DONE/; rm "$WORK/tasks/DONE/041-a/old.png"; save two
  report --skip 041
  has 'file group=kept bytes=30[0-9]{4} why=skipped path=tasks/DONE/041-a/shots/x.png' 'file group=kept bytes=20[0-9]{4} why=skipped path=tasks/TODO/041-a/old.png'
  for value in tasks/DONE/041-a/shots tasks/TODO/041-a/shots/; do
    report --skip "$value"
    has 'file group=kept bytes=30[0-9]{4} why=skipped path=tasks/DONE/041-a/shots/x.png' 'group name=gone versions=1 bytes=20[0-9]{4}'
  done
  for value in nope 04 tasks/DONE/041 ''; do
    report --skip "$value"
    [ "$status" -eq 2 ] && ! grep -q '^file ' <<<"$output" || { echo "$value: $status $output"; return 1; }
  done
}

@test "--skip with the path of a task keeps what the task had under another status, and no other task" {
  task ACTIVE/041-a; blob ACTIVE/041-a/old.png 200000; task ACTIVE/042-b; blob ACTIVE/042-b/old.png 300000; save one
  rm "$WORK/tasks/ACTIVE/041-a/old.png" "$WORK/tasks/ACTIVE/042-b/old.png"; save two; move ACTIVE/041-a DONE/; save three
  for value in tasks/DONE/041-a tasks/DONE/041-a/old.png; do
    report --skip "$value"
    has 'file group=kept bytes=20[0-9]{4} why=skipped path=tasks/ACTIVE/041-a/old.png' \
      'file group=gone bytes=30[0-9]{4} path=tasks/ACTIVE/042-b/old.png'
  done
}

@test "a file only another branch has is kept, and so are both versions of a file HEAD has changed" {
  task DONE/041-a; blob DONE/041-a/y.png 200000; save one; git -C "$WORK" checkout -qb side
  blob DONE/041-a/x.png 300000; save two; git -C "$WORK" checkout -q main; blob DONE/041-a/y.png 150000; save three
  report
  has 'file group=kept bytes=30[0-9]{4} why=other-branch path=tasks/DONE/041-a/x.png' \
    'file group=kept bytes=20[0-9]{4} why=other-branch path=tasks/DONE/041-a/y.png' \
    'file group=kept bytes=15[0-9]{4} why=other-branch path=tasks/DONE/041-a/y.png' 'group name=gone versions=0 bytes=0'
}

@test "a file is kept when another branch has something else where it lies, small or not, whatever the spelling" {
  task DONE/041-a; task DONE/044-d; save one; g branch side
  for f in x y case-a same; do blob "DONE/041-a/$f.png" 300000; done; blob DONE/041-a/shots/z.png 300000; blob DONE/041-a/folder.png 300000
  blob DONE/041-a/mod/m.png 300000; blob DONE/044-d/free.png 300000; save two
  # `same` is there with the content it has here: it leaves that branch too. A file, a folder and a submodule can lie in the way.
  local same; same="$(g rev-parse main:tasks/DONE/041-a/same.png)"; g checkout -q side
  g update-index --add --cacheinfo "100644,$same,tasks/DONE/041-a/same.png" --cacheinfo "160000,$(g rev-parse HEAD),tasks/DONE/041-a/mod"
  blob DONE/041-a/x.png 200000; printf 'small\n' >"$WORK/tasks/DONE/041-a/y.png"; printf 'c\n' >"$WORK/tasks/DONE/041-a/CASE-A.png"
  printf 'f\n' >"$WORK/tasks/DONE/041-a/Shots"; mkdir "$WORK/tasks/DONE/041-a/folder.png"; printf 'n\n' >"$WORK/tasks/DONE/041-a/folder.png/n"
  g add tasks/DONE/041-a/{x.png,y.png,CASE-A.png,Shots,folder.png}; g commit -qm side; g checkout -qf main
  report
  for f in x.png y.png case-a.png shots/z.png folder.png mod/m.png; do has "file group=kept bytes=30[0-9]{4} why=other-branch path=tasks/DONE/041-a/$f"; done
  has 'file group=unlinked bytes=30[0-9]{4} path=tasks/DONE/041-a/same.png' 'file group=unlinked bytes=30[0-9]{4} path=tasks/DONE/044-d/free.png' 'group name=unlinked versions=2 bytes=[0-9]+'
}

@test "a name no .gitignore line could hide is kept, and printed in quotes" {
  task DONE/041-a; blob "DONE/041-a/$(printf 'a\tb').png" 300000; save one
  report; has 'file group=kept bytes=30[0-9]{4} why=name path="tasks/DONE/041-a/a\\tb.png"'
}

@test "commits counts those from the file on, and the pushed ones among them" {
  task DONE/041-a; save one; blob DONE/041-a/x.png 300000; printf 'x.png\n' >"$WORK/tasks/DONE/041-a/Done.md"; save two
  git init -q --bare "$BATS_TEST_TMPDIR/server.git"; git -C "$WORK" remote add origin "$BATS_TEST_TMPDIR/server.git"
  git -C "$WORK" push -q origin main; save three; save four
  report
  has 'commits linked=take changed=3 pushed=1' 'commits linked=keep changed=0 pushed=0' 'signed commits=0 tags=0' 'fetched at=never'
  git -C "$WORK" fetch -q origin
  report; has 'fetched at=[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}[+-][0-9:]{5}'
}

@test "a signed commit gets another id too, and signatures are counted" {
  task DONE/041-a; save one
  id="$({ git -C "$WORK" cat-file commit HEAD | sed '/^$/,$d'; printf 'gpgsig -----BEGIN SSH SIGNATURE-----\n x\n -----END SSH SIGNATURE-----\n\nsigned\n'; } \
    | git -C "$WORK" hash-object -t commit -w --stdin)"
  git -C "$WORK" update-ref refs/heads/main "$id"
  tag="$(printf 'object %s\ntype commit\ntag v1\ntagger t <t@example.invalid> 1 +0000\n\nv1\n-----BEGIN SSH SIGNATURE-----\nx\n-----END SSH SIGNATURE-----\n' "$id" \
    | git -C "$WORK" hash-object -t tag -w --stdin)"
  git -C "$WORK" update-ref refs/tags/v1 "$tag"; git -C "$WORK" tag plain
  save two; blob DONE/041-a/x.png 300000; save three
  report; has 'commits linked=take changed=3 pushed=0' 'signed commits=1 tags=1'
}

@test "mentions counts the words of documents that begin the id of one commit" {
  task DONE/041-a; save one; id="$(git -C "$WORK" rev-parse HEAD)"
  printf 'full %s, short `%s`, foreign %s, number 1234567, glued x%s\n' "$id" "${id:0:7}" "$(printf 'dead%.0s' 1 2 3 4 5 6 7 8 9 10)" "$id" \
    >"$WORK/tasks/DONE/041-a/Done.md"; save two
  report; has 'mentions n=2'
}

@test "ten files a group are printed, and all with --list" {
  task DONE/041-a; for n in 1 2 3 4 5 6 7 8 9 10 11 12; do blob "DONE/041-a/$n.png" $((100000 + n * 1000)); done; save one
  report; ok; [ "$(files)" -eq 10 ] && [[ "$(grep -m1 '^file ' <<<"$output")" == *"/12.png" ]] || { echo "$output"; return 1; }
  report --list; ok; [ "$(files)" -eq 12 ] || { echo "$output"; return 1; }
}

@test "tasks inside the project's own repository are reported" {
  rm "$PROJ/Work"; mv "$WORK/tasks" "$PROJ/Tasks"; WORK="$PROJ"
  printf '# Project\n' >"$PROJ/SPINE.md"; mkdir -p "$PROJ/Tasks/DONE/041-a"; printf '# Task\n' >"$PROJ/Tasks/DONE/041-a/Task.md"
  head -c 300000 /dev/urandom >"$PROJ/Tasks/DONE/041-a/x.png"; save one
  report; has 'file group=unlinked bytes=30[0-9]{4} path=Tasks/DONE/041-a/x.png' 'group name=unlinked versions=1 bytes=30[0-9]{4}'
}

@test "a task root that is the top of its repository is reported, and one without a commit" {
  rm -rf "$WORK/.git"; hist_repo "$WORK/tasks"
  report; has 'group name=kept versions=0 bytes=0' 'commits linked=take changed=0 pushed=0' 'mentions n=0'
  WORK="$WORK/tasks"; mkdir -p "$WORK/DONE/041-a"; printf '# Task\n' >"$WORK/DONE/041-a/Task.md"
  head -c 300000 /dev/urandom >"$WORK/DONE/041-a/x.png"; save one
  report; has 'file group=unlinked bytes=30[0-9]{4} path=DONE/041-a/x.png' 'task name=041-a status=DONE gone=0 linked=0 unlinked=30[0-9]{4}'
}

@test "report changes nothing" {
  task DONE/041-a; blob DONE/041-a/x.png 300000; save one; blob DONE/041-a/new.png 200000; printf 'x\n' >>"$WORK/tasks/DONE/041-a/Task.md"
  before="$(snapshot; shasum "$WORK/.git/index")"
  report --list --task 041; ok
  [ "$before" = "$(snapshot; shasum "$WORK/.git/index")" ]
}

@test "a wrong call prints the usage" {
  for args in '' nope 'report --wat' 'report --task' 'report 041'; do
    cd "$PROJ"; run "$HIST" $args
    [ "$status" -eq 2 ] && [[ "$output" == *"Usage: scripts/task-history.sh report"* ]] || { echo "$args: $status $output"; return 1; }
  done
}

@test "a module that cannot be loaded is named" {
  mkdir -p "$BATS_TEST_TMPDIR/s/lib"; cp "$HIST" "$BATS_TEST_TMPDIR/s/"
  run "$BATS_TEST_TMPDIR/s/task-history.sh" report
  [ "$status" -eq 2 ] && [[ "$output" == *"scripts/lib cannot be loaded"*"history_apply"* ]] || { echo "$status $output"; return 1; }
}
