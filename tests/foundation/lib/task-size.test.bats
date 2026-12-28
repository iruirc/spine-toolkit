#!/usr/bin/env bats
# A task folder collects screenshots, videos and logs, and a file once committed stays in the history for
# good. plan says what a commit would add over the task's limit, and which big files to leave out of it.

bats_require_minimum_version 1.5.0

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  SIZE="$ROOT/scripts/task-size.sh"
  PROJ="$BATS_TEST_TMPDIR/Proj"
  TASK="$PROJ/Tasks/ACTIVE/042-a"
  mkdir -p "$TASK"
  printf '# Project\n' >"$PROJ/SPINE.md"
  printf '# Task\n' >"$TASK/Task.md"
  git -C "$PROJ" init -q -b main
  git -C "$PROJ" config user.name tester
  git -C "$PROJ" config user.email tester@example.invalid
}

blob() { mkdir -p "$(dirname "$TASK/$1")"; head -c "$2" /dev/urandom >"$TASK/$1"; }   # random: does not compress
limit() { printf '# Task\n[TASK_SIZE] = [git: %s]\n' "$1" >"${2:-$TASK}/Task.md"; }
commit_all() { git -C "$PROJ" add -A && git -C "$PROJ" commit -qm c; }
picked() { sed -n 's/^pick .* path=//p' <<<"$output"; }
silent() { [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$status $output"; return 1; }; }
linked_of() { sed -n "s/^pick .* linked=\([a-z]*\) .* path=$1\$/\1/p" <<<"$output"; }

@test "plan is silent within the limit" {
  limit 1; blob Attachments/a.png 300000; run "$SIZE" plan "$TASK"
  silent
}

@test "plan picks the biggest files, in any folder, until the rest fits" {
  limit 1; blob Attachments/a.png 900000; blob validation-evidence/t/b.png 500000; blob c.mov 300000
  before="$(find "$TASK" | sort)"
  run --separate-stderr "$SIZE" plan "$TASK"
  [ "$status" -eq 1 ] && [ "$(picked)" = Attachments/a.png ] || { echo "$status $output"; return 1; }
  [[ "$output" =~ ^over\ root=\.\ history=0\ add=[0-9]+\ limit=1000000\ left=8[0-9]{5} ]] || { echo "$output"; return 1; }
  [ -z "$stderr" ] || { echo "$stderr"; return 1; }
  [ "$before" = "$(find "$TASK" | sort)" ]
}

@test "plan goes on to the next biggest file while the rest is over the limit" {
  limit 1; blob a.png 900000; blob b.png 800000; blob c.png 700000
  run "$SIZE" plan "$TASK"
  [ "$status" -eq 1 ] && [ "$(picked)" = "a.png
b.png" ] || { echo "$status $output"; return 1; }
}

@test "plan never picks a document or a file under the floor, and an excluded file weighs nothing" {
  limit 1; blob Research.md 1200000; blob s.png 90000
  run "$SIZE" plan "$TASK"
  [ "$status" -eq 0 ] && [[ "$output" == over\ * ]] && [ -z "$(picked)" ] || { echo "$status $output"; return 1; }
  rm "$TASK/Research.md"; blob big.mov 1200000
  run "$SIZE" plan "$TASK" --exclude big.mov
  silent
}

@test "an excluded folder takes its files with it, and an excluded name may be decomposed" {
  # The letter U+0439, composed and decomposed.
  local composed decomposed
  composed="$(printf '\320\271.mov')"; decomposed="$(printf '\320\270\314\206.mov')"
  limit 1; blob shots/a.mov 1200000; blob "$decomposed" 1200000
  run "$SIZE" plan "$TASK" --exclude shots/ --exclude "$decomposed"; silent
  run "$SIZE" plan "$TASK" --exclude ./shots --exclude "$composed"; silent
}

@test "a file that compresses weighs what it compresses to, and Run.json weighs nothing" {
  limit 1; head -c 5000000 /dev/zero >"$TASK/zeros.bin"; blob Run.json 1500000
  run "$SIZE" plan "$TASK"
  silent
}

@test "history counts every version once, across status folders, and no other task" {
  limit 1; blob a.png 600000; mkdir -p "$PROJ/Tasks/ACTIVE/042-ab"; head -c 900000 /dev/urandom >"$PROJ/Tasks/ACTIVE/042-ab/x.png"
  commit_all; mkdir -p "$PROJ/Tasks/DONE"; mv "$TASK" "$PROJ/Tasks/DONE/"; TASK="$PROJ/Tasks/DONE/042-a"; commit_all
  rm "$TASK/a.png"; commit_all; blob b.png 600000
  run "$SIZE" plan "$TASK"
  [[ "$output" =~ history=6[0-9]{5}\ add=6[0-9]{5} ]] && [ "$(picked)" = b.png ] || { echo "$output"; return 1; }
}

@test "history holds a file a merged branch added and removed, whatever the log settings say" {
  limit 1; blob root.png 300000; commit_all; git -C "$PROJ" checkout -qb side
  blob a.png 600000; commit_all; rm "$TASK/a.png"; commit_all
  git -C "$PROJ" checkout -q main; printf 'x\n' >"$PROJ/x"; commit_all
  git -C "$PROJ" merge -q --no-edit side; git -C "$PROJ" branch -qD side
  git -C "$PROJ" config log.diffMerges off; git -C "$PROJ" config log.showRoot false
  blob b.png 600000; run "$SIZE" plan "$TASK"
  [[ "$output" =~ history=9[0-9]{5}\  ]] || { echo "$output"; return 1; }
}

@test "a changed committed file is picked as tracked" {
  limit 1; blob a.png 600000; commit_all; blob a.png 700000; run "$SIZE" plan "$TASK"
  grep -qE '^pick bytes=7[0-9]{5} linked=no tracked=yes path=a.png$' <<<"$output" || { echo "$output"; return 1; }
}

@test "content the history already has weighs nothing, content only staged once does" {
  limit 1; blob a.png 900000; commit_all; cp "$TASK/a.png" "$TASK/copy.png"
  run "$SIZE" plan "$TASK"; silent
  blob b.png 700000; git -C "$PROJ" add -A; git -C "$PROJ" reset -q
  run "$SIZE" plan "$TASK"
  [ "$status" -eq 1 ] && [ "$(picked)" = b.png ] || { echo "$status $output"; return 1; }
}

@test "a staged file is seen, before the first commit too" {
  limit 1; blob a.png 1500000; git -C "$PROJ" add -A
  run "$SIZE" plan "$TASK"
  [ "$status" -eq 1 ] && [[ "$output" == *"tracked=yes path=a.png" ]] || { echo "$status $output"; return 1; }
  git -C "$PROJ" commit -qm c; blob b.png 700000; git -C "$PROJ" add -A
  run "$SIZE" plan "$TASK"
  [ "$status" -eq 1 ] && [ "$(picked)" = b.png ] || { echo "$status $output"; return 1; }
}

@test "a sha256 repository is measured the same" {
  rm -rf "$PROJ/.git"; git -C "$PROJ" init -q -b main --object-format=sha256
  git -C "$PROJ" config user.name tester; git -C "$PROJ" config user.email tester@example.invalid
  limit 1; blob a.png 600000; commit_all; blob b.png 700000
  run "$SIZE" plan "$TASK"
  [[ "$output" =~ history=6[0-9]{5}\ add=7[0-9]{5} ]] && [ "$(picked)" = b.png ] || { echo "$output"; return 1; }
}

@test "a run's own limit beats the task's, and 0 turns the check off" {
  limit 1; blob a.png 1500000
  run "$SIZE" plan "$TASK" --set task_size.git=5; silent
  limit 0; run "$SIZE" plan "$TASK"; silent
}

@test "a step and its epic are measured apart" {
  limit 1; mkdir -p "$TASK/1-a.step"; printf '# Task\n' >"$TASK/1-a.step/Task.md"
  blob a.png 700000; blob 1-a.step/b.png 700000
  run "$SIZE" plan "$TASK"; silent
  blob 1-a.step/b.png 1200000; run "$SIZE" plan "$TASK"
  [ "$status" -eq 1 ] && [ "$(picked)" = 1-a.step/b.png ] || { echo "$status $output"; return 1; }
  [ "$(grep -c '^over ' <<<"$output")" -eq 1 ] && [[ "$output" == "over root=1-a.step history=0 "* ]] || { echo "$output"; return 1; }
  # Committed, each history is its own too, and a step asked for by itself is found by its epic's name.
  commit_all; run "$SIZE" plan "$TASK"
  [ "$status" -eq 0 ] && [[ "$output" =~ ^over\ root=1-a\.step\ history=12[0-9]{5}\ add=0\  ]] || { echo "$status $output"; return 1; }
  mkdir -p "$PROJ/Tasks/ACTIVE/050/1-a.step"; printf '# Task\n' | tee "$PROJ/Tasks/ACTIVE/050/Task.md" >"$PROJ/Tasks/ACTIVE/050/1-a.step/Task.md"
  run "$SIZE" plan "$PROJ/Tasks/ACTIVE/050/1-a.step" --set task_size.git=1; silent
}

@test "a step takes its own limit, one without Task.md the limit above it, an ignored one none" {
  limit 1; mkdir -p "$TASK/1-a.step" "$TASK/2-b.step/3-c.step" "$TASK/4-d.step"; limit 5 "$TASK/1-a.step"
  blob 1-a.step/a.png 1500000; blob 2-b.step/3-c.step/c.png 1500000; blob 4-d.step/d.png 1500000
  printf '4-d.step/\n' >"$PROJ/.gitignore"
  run "$SIZE" plan "$TASK"
  [ "$status" -eq 1 ] && [ "$(picked)" = 2-b.step/3-c.step/c.png ] || { echo "$status $output"; return 1; }
}

@test "an ignored step is measured when the commit takes a tracked file from it" {
  mkdir -p "$TASK/1-s.step/2-t.step" "$TASK/3-u.step"; limit 1; limit 1 "$TASK/1-s.step"
  blob 1-s.step/a.png 1000; blob 1-s.step/2-t.step/b.png 1000; commit_all
  printf '*.step/\n' >"$PROJ/.gitignore"; blob 3-u.step/c.png 2000000; blob 1-s.step/new.png 2000000
  run "$SIZE" plan "$TASK"; silent
  blob 1-s.step/a.png 2000000; run "$SIZE" plan "$TASK"
  [ "$status" -eq 1 ] && [ "$(picked)" = 1-s.step/a.png ] && [[ "$output" == *" tracked=yes "* ]] || { echo "$status $output"; return 1; }
  run "$SIZE" plan "$TASK" --exclude 1-s.step/a.png; silent
  blob 1-s.step/2-t.step/b.png 2000000; run "$SIZE" plan "$TASK" --exclude 1-s.step/a.png
  [ "$status" -eq 1 ] && [ "$(picked)" = 1-s.step/2-t.step/b.png ] || { echo "$status $output"; return 1; }
}

@test "linked says whether a document of the task, its epic or its steps names the file" {
  # The letter U+0439, composed and decomposed.
  local composed decomposed
  composed="$(printf '\320\271.mov')"; decomposed="$(printf '\320\270\314\206.mov')"
  mkdir -p "$TASK/1-a.step"; printf '# Task\n' >"$TASK/1-a.step/Task.md"
  printf '# Task\n[TASK_SIZE] = [git: 1]\nnamed.mov [x](my%%20clip.mov) [y](shots/)\n%s\n' "$composed" >"$TASK/Task.md"
  printf 'see from-epic.mov\n' >"$TASK/Plan.md"
  for f in named.mov "my clip.mov" shots/in.mov other/nobody.mov "$decomposed" 1-a.step/from-epic.mov 1-a.step/lone.mov; do
    blob "$f" 1100000
  done
  run "$SIZE" plan "$TASK"
  [ "$(linked_of named.mov)" = yes ] || { echo "$output"; return 1; }
  [ "$(linked_of 'my clip.mov')" = yes ] || { echo "$output"; return 1; }
  [ "$(linked_of shots\\/in.mov)" = yes ] || { echo "$output"; return 1; }
  [ "$(linked_of other\\/nobody.mov)" = no ] || { echo "$output"; return 1; }
  [ "$(grep -c "linked=yes .*path=\($composed\|$decomposed\)$" <<<"$output")" -eq 1 ] || { echo "$output"; return 1; }
  # The epic's own files need the picks above; the step is over its limit by both of its files.
  run "$SIZE" plan "$TASK/1-a.step" --set task_size.git=1
  [ "$(linked_of from-epic.mov)" = yes ] && [ "$(linked_of lone.mov)" = no ] || { echo "$output"; return 1; }
}

@test "glob characters in a task's name match only themselves" {
  limit 1; blob a.png 900000; commit_all
  TASK="$PROJ/Tasks/ACTIVE/042-[a]*"; mkdir -p "$TASK"; limit 1; blob b.png 1100000
  run "$SIZE" plan "$TASK"
  [ "$status" -eq 1 ] && [[ "$output" == "over root=. history=0 "* ]] && [ "$(picked)" = b.png ] || { echo "$status $output"; return 1; }
  commit_all; blob c.png 200000; run "$SIZE" plan "$TASK"
  [[ "$output" =~ history=11[0-9]{5}\  ]] && [ "$(picked)" = c.png ] || { echo "$output"; return 1; }
}

@test "a file under Git LFS weighs nothing, and its filter is not run" {
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  limit 1; printf '*.mov filter=lfs\n' >"$PROJ/.gitattributes"
  git -C "$PROJ" config filter.lfs.clean "touch '$BATS_TEST_TMPDIR/ran'; cat"
  blob a.mov 2000000; run "$SIZE" plan "$TASK"
  silent; [ ! -e "$BATS_TEST_TMPDIR/ran" ]
}

@test "without an LFS filter in the git config an LFS file is weighed like any other" {
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  limit 1; printf '*.mov filter=lfs\n' >"$PROJ/.gitattributes"; blob a.mov 2000000
  run "$SIZE" plan "$TASK"
  [ "$status" -eq 1 ] && [ "$(picked)" = a.mov ] || { echo "$status $output"; return 1; }
  # Git takes an empty command for none.
  git -C "$PROJ" config filter.lfs.clean ''; run "$SIZE" plan "$TASK"
  [ "$status" -eq 1 ] && [ "$(picked)" = a.mov ] || { echo "$status $output"; return 1; }
  git -C "$PROJ" config filter.lfs.process cat; run "$SIZE" plan "$TASK"
  silent
}

@test "a submodule, a nested repository and a link add nothing" {
  limit 1; mkdir -p "$TASK/sub" "$TASK/nested"
  for r in sub nested; do
    git -C "$TASK/$r" init -q
    head -c 1500000 /dev/urandom >"$TASK/$r/x.bin"; git -C "$TASK/$r" add -A
    git -C "$TASK/$r" -c user.name=t -c user.email=t@example.invalid commit -qm c
  done
  git -C "$PROJ" -c advice.addEmbeddedRepo=false add "$TASK/sub"; git -C "$PROJ" commit -qm c
  git -C "$TASK/sub" -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m d
  head -c 1500000 /dev/urandom >"$BATS_TEST_TMPDIR/out.bin"; ln -s "$BATS_TEST_TMPDIR/out.bin" "$TASK/link.bin"; ln -s nowhere "$TASK/dangling"
  run "$SIZE" plan "$TASK"
  silent
}

@test "an object this copy lacks counts nothing, and stderr says how many" {
  limit 1; blob a.png 900000; blob b.png 800000; commit_all
  id="$(git -C "$PROJ" rev-parse "HEAD:Tasks/ACTIVE/042-a/a.png")"; rm -f "$PROJ/.git/objects/${id:0:2}/${id:2}"
  rm "$TASK/a.png"; blob c.png 300000
  run --separate-stderr "$SIZE" plan "$TASK"
  [ "$status" -eq 1 ] && [[ "$output" =~ history=80[0-9]{4}\  ]] || { echo "$status $output $stderr"; return 1; }
  [[ "$stderr" == "task-size: "*"counted as 0: 1" ]] || { echo "$stderr"; return 1; }
}

@test "outside git and in an ignored task folder plan is silent" {
  limit 1; blob a.png 1500000; printf 'Tasks/\n' >"$PROJ/.gitignore"
  run "$SIZE" plan "$TASK"; silent
  rm -rf "$PROJ/.git"; run "$SIZE" plan "$TASK"; silent
}

@test "bad arguments and settings that cannot be read are exit 2" {
  limit 1; mkdir "$TASK/plain"
  for args in "" "nope" "plan" "plan $TASK/plain" "plan $TASK $TASK" "plan $TASK --nope" "plan $TASK --exclude" "plan $TASK --set" \
              "plan $TASK --set task_size.git=1.5" "plan $TASK --set task_size.disk=5" "plan $TASK --set walkthrough=off"; do
    run "$SIZE" $args
    [ "$status" -eq 2 ] || { echo "[$args] $status $output"; return 1; }
  done
  rm "$PROJ/SPINE.md"; run "$SIZE" plan "$TASK"
  [ "$status" -eq 2 ] || { echo "$status $output"; return 1; }
}

@test "an install without the shared module is exit 2, not 1" {
  mkdir -p "$BATS_TEST_TMPDIR/scripts"; cp "$SIZE" "$BATS_TEST_TMPDIR/scripts/"
  run "$BATS_TEST_TMPDIR/scripts/task-size.sh" plan "$TASK"
  [ "$status" -eq 2 ] && [[ "$output" == "task-size: "* ]] || { echo "$status $output"; return 1; }
}

@test "a name with a line break is weighed but not picked, and stderr names it" {
  limit 1; blob $'a\nb.png' 1200000; blob '"q" \.png' 300000
  run --separate-stderr "$SIZE" plan "$TASK"
  [ "$status" -eq 1 ] && [ "$(picked)" = '"q" \.png' ] || { echo "$status $output"; return 1; }
  [[ "$stderr" == *'"a\nb.png"'* ]] || { echo "$stderr"; return 1; }
}

@test "hold hides a file and itself for good, and plan does not ask again" {
  limit 1; blob Attachments/a.mov 1500000; "$SIZE" hold "$TASK" Attachments/a.mov
  run "$SIZE" plan "$TASK"; [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$output"; return 1; }
  commit_all; [ -z "$(git -C "$PROJ" status --porcelain)" ]
  ! git -C "$PROJ" -c core.quotePath=false ls-files | grep -q 'a.mov\|042-a/.gitignore' || return 1
  mkdir -p "$PROJ/Tasks/DONE"; mv "$TASK" "$PROJ/Tasks/DONE/"; TASK="$PROJ/Tasks/DONE/042-a"
  run "$SIZE" plan "$TASK"; [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "a second hold adds to the block, drops a file that is gone and keeps the owner's lines" {
  printf 'mine\n' >"$TASK/.gitignore"; blob a.mov 9; blob b.mov 9; blob c.mov 9
  "$SIZE" hold "$TASK" a.mov b.mov; rm "$TASK/a.mov"; "$SIZE" hold "$TASK" c.mov
  [ "$(cat "$TASK/.gitignore")" = "mine
# spine task_size: begin
/b.mov
/c.mov
# spine task_size: end" ] || { cat "$TASK/.gitignore"; return 1; }
}

@test "hold keeps what every block of the file says, a line the owner wrote in it too" {
  blob a.mov 9; blob b.mov 9; blob c.mov 9
  printf '%s\n' '# spine task_size: begin' '/a.mov' '# spine task_size: end' mine \
    '# spine task_size: begin' '/b.mov' '/shots/*.mov' '# spine task_size: end' >"$TASK/.gitignore"
  "$SIZE" hold "$TASK" c.mov
  [ "$(cat "$TASK/.gitignore")" = "mine
# spine task_size: begin
/shots/*.mov
/a.mov
/b.mov
/c.mov
# spine task_size: end" ] || { cat "$TASK/.gitignore"; return 1; }
}

@test "hold escapes names, and hides a decomposed one given in either spelling" {
  # The letter U+0439, composed and decomposed.
  local composed decomposed names n
  composed="$(printf '\320\271.mov')"; decomposed="$(printf '\320\270\314\206.mov')"
  names=('a b ' 'x*[1].mov' '#h.mov' '!n.mov' '--v.mov' "$decomposed")
  for n in "${names[@]}"; do blob "$n" 9; done; blob xy1.mov 9
  run "$SIZE" hold "$TASK" "${names[@]}"; silent
  [ "$(git -C "$TASK" -c core.quotePath=false ls-files --others --exclude-standard)" = "Task.md
xy1.mov" ] || { git -C "$TASK" -c core.quotePath=false ls-files --others --exclude-standard; cat "$TASK/.gitignore"; return 1; }
  before="$(cat "$TASK/.gitignore")"; "$SIZE" hold "$TASK" "$composed"; [ "$before" = "$(cat "$TASK/.gitignore")" ]
  rm "$TASK/.gitignore"; "$SIZE" hold "$TASK" "$composed"
  ! git -C "$TASK" -c core.quotePath=false ls-files --others --exclude-standard | grep -qF "$composed" || return 1
  ! git -C "$TASK" -c core.quotePath=false ls-files --others --exclude-standard | grep -qF "$decomposed"
}

@test "hold writes a step's file into the step's own .gitignore" {
  mkdir -p "$TASK/1.step/2.step"; blob 1.step/Attachments/a.mov 9; blob 1.step/2.step/b.mov 9; blob shots/x.step/c.mov 9
  "$SIZE" hold "$TASK" 1.step/Attachments/a.mov 1.step/2.step/b.mov
  [ ! -e "$TASK/.gitignore" ] && [ "$(cat "$TASK/1.step/.gitignore")" = "# spine task_size: begin
/.gitignore
/Attachments/a.mov
# spine task_size: end" ] && grep -qx '/b.mov' "$TASK/1.step/2.step/.gitignore" || { find "$TASK"; return 1; }
  "$SIZE" hold "$TASK" shots/x.step/c.mov; grep -qx '/shots/x.step/c.mov' "$TASK/.gitignore"
}

@test "hold leaves out a file the index holds, and a .gitignore in the index stays in git" {
  blob a.mov 9; commit_all; blob b.mov 9
  run "$SIZE" hold "$TASK" a.mov; silent; [ ! -e "$TASK/.gitignore" ]
  run "$SIZE" hold "$TASK" a.mov b.mov; silent
  [ "$(cat "$TASK/.gitignore")" = "# spine task_size: begin
/.gitignore
/b.mov
# spine task_size: end" ] || { cat "$TASK/.gitignore"; return 1; }
  git -C "$TASK" add -f .gitignore; blob c.mov 9; "$SIZE" hold "$TASK" c.mov
  [ "$(cat "$TASK/.gitignore")" = "# spine task_size: begin
/b.mov
/c.mov
# spine task_size: end" ] || { cat "$TASK/.gitignore"; return 1; }
}

@test "hold refuses a path it cannot hide, and writes nothing at all" {
  mkdir -p "$TASK/1.step" "$TASK/dir" "$BATS_TEST_TMPDIR/away"; blob a.mov 9; blob 1.step/b.mov 9; blob $'n\nl.mov' 9
  : >"$PROJ/out.mov"; : >"$BATS_TEST_TMPDIR/away/f.mov"; ln -s "$BATS_TEST_TMPDIR/away" "$TASK/link"
  git init -q "$TASK/clone"; : >"$TASK/clone/f.mov"
  for bad in ../../../out.mov "$PROJ/out.mov" "" . gone.mov dir link/f.mov clone/f.mov $'n\nl.mov' Task.md; do
    run "$SIZE" hold "$TASK" a.mov "$bad"
    [ "$status" -eq 2 ] && [[ "$output" == "task-size: hold: "* ]] && [ ! -e "$TASK/.gitignore" ] || { echo "[$bad] $status $output"; return 1; }
  done
  ln -s "$BATS_TEST_TMPDIR/away/ignore" "$TASK/1.step/.gitignore"
  run "$SIZE" hold "$TASK" a.mov 1.step/b.mov
  [ "$status" -eq 2 ] && [ ! -e "$TASK/.gitignore" ] && [ ! -e "$BATS_TEST_TMPDIR/away/ignore" ] || { echo "$status $output"; return 1; }
  run "$SIZE" hold "$TASK"; [ "$status" -eq 2 ]
  run "$SIZE" hold "$TASK/dir" a.mov; [ "$status" -eq 2 ]
}

@test "hold writes nothing outside git and in an ignored task folder" {
  blob a.mov 9; printf 'Tasks/\n' >"$PROJ/.gitignore"
  run "$SIZE" hold "$TASK" a.mov; silent; [ ! -e "$TASK/.gitignore" ]
  rm -rf "$PROJ/.git"; run "$SIZE" hold "$TASK" a.mov; silent; [ ! -e "$TASK/.gitignore" ]
}

@test "hold keeps the owner's lines of the block in their order, before its own" {
  blob z.mov 9; blob b.mov 9; blob shots/keep.mov 9; blob shots/x.mov 9; blob dir/f.mov 9
  printf '%s\n' '# spine task_size: begin' /.gitignore /z.mov '# videos' '/shots/*' '!/shots/keep.mov' /dir/ /gone.mov '# spine task_size: end' >"$TASK/.gitignore"
  "$SIZE" hold "$TASK" b.mov
  [ "$(cat "$TASK/.gitignore")" = "# spine task_size: begin
/.gitignore
# videos
/shots/*
!/shots/keep.mov
/dir/
/b.mov
/z.mov
# spine task_size: end" ] || { cat "$TASK/.gitignore"; return 1; }
  [ "$(git -C "$TASK" -c core.quotePath=false ls-files --others --exclude-standard)" = "Task.md
shots/keep.mov" ]
}

@test "hold leaves a block without its end line as the owner's text, and adds its own after it" {
  printf '%s\n' mine '# spine task_size: begin' /b.mov /a.mov >"$TASK/.gitignore"; blob a.mov 9; blob b.mov 9; blob c.mov 9
  "$SIZE" hold "$TASK" c.mov; "$SIZE" hold "$TASK" c.mov
  [ "$(cat "$TASK/.gitignore")" = "mine
# spine task_size: begin
/b.mov
/a.mov
# spine task_size: begin
/c.mov
# spine task_size: end" ] || { cat "$TASK/.gitignore"; return 1; }
}
