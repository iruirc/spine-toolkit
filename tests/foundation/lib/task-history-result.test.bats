#!/usr/bin/env bats
# How apply ends: the old history goes only with a whole backup beside it, and what the owner is told to push takes
# nothing from the server that this repository does not have.

bats_require_minimum_version 1.5.0
load "$(dirname "$BATS_TEST_FILENAME")/../helpers/task-history"

setup_file() { prepare_repos linked; }
setup() { need_filter_repo; fresh_linked; }

@test "apply on a finished work folder changes nothing, and says again what is left and how to push" {
  applies; passes first; local before first; before="$(final)"; first="$(grep -E '^(after|left|backup|push)' <<<"$output")"
  applies; passes second; [ "$before" = "$(final)" ]; [ "$output" = "$first" ]
  # What has been pushed since needs no command.
  g push -q --force origin main; applies; passes pushed; lacks '^push branch=main '; says '^push branch=feat/x '
}

loose() { local id; id="$(old_of "$1")"; echo "$MADE/backup.git/objects/${id:0:2}/${id:2}"; }   # <object>: its file in the backup

@test "without a whole backup nothing is destroyed" {
  steps 4; local before; before="$(g for-each-ref; objects)"
  for harm in 'rm -rf "$MADE/backup.git"' 'git -C "$MADE/backup.git" update-ref -d refs/tags/v1' \
      'rm -rf "$MADE/backup.git/objects/pack" "$MADE/backup.git/objects/"??' 'rm -f "$(loose main~2^{tree})"' \
      'rm -f "$(loose refs/tags/v1)"' 'cp -f "$(loose main:zero)" "$(loose main:three)"'; do
    cp -Rp "$MADE/backup.git" "$BATS_FILE_TMPDIR/live/aside"; eval "$harm"
    applies; stopped free 'backup'; [ "$before" = "$(g for-each-ref; objects)" ]; [ -n "$(g reflog)" ]
    rm -rf "$MADE/backup.git"; mv "$BATS_FILE_TMPDIR/live/aside" "$MADE/backup.git"
  done
  applies; passes whole
}

@test "a backup with an old object that is only badly formed is whole" {
  # Git calls this tree an error, and it holds all it names.
  printf '120000 blob %s\t.gitmodules\n' "$(old_of main:zero)" | git -C "$MADE/backup.git" mktree >/dev/null
  run git -C "$MADE/backup.git" fsck; [ "$status" -ne 0 ]; applies; passes apply
}

@test "the push commands overwrite what the server had, and nothing newer" {
  applies; passes apply; local line old
  says '^push-tag name=v1$'; says '^push-tag name=gone$'; lacks 'push-tag name=zero'
  says '^push-other ref=origin/only-there$'; [ "$(grep -c '^push' <<<"$output")" -eq 5 ]
  for branch in main feat/x; do
    old="$(git -C "$MADE/backup.git" rev-parse "refs/remotes/origin/$branch")"
    line="$(sed -n "s|^push branch=$branch command=||p" <<<"$output")"
    [ "$line" = "git push --force-with-lease=refs/heads/$branch:$old origin $branch" ]
  done
  (cd "$WORK" && eval "$(sed -n 's/^push branch=main command=//p' <<<"$output")") 2>/dev/null
  [ "$(git -C "$SERVER" rev-parse main)" = "$(g rev-parse main)" ]
  # Somebody else pushes to the other branch first.
  git clone -q -b feat/x "$SERVER" "$BATS_FILE_TMPDIR/live/other"; git -C "$BATS_FILE_TMPDIR/live/other" -c user.name=o -c user.email=o@example.invalid commit -q --allow-empty -m theirs
  git -C "$BATS_FILE_TMPDIR/live/other" push -q; old="$(git -C "$SERVER" rev-parse feat/x)"
  line="$(sed -n 's/^push branch=feat\/x command=//p' <<<"$output")"
  run bash -c "cd '$WORK' && $line"; [ "$status" -ne 0 ] && says 'stale info|rejected' || fails lease
  [ "$(git -C "$SERVER" rev-parse feat/x)" = "$old" ]
}

@test "the push lines: only what the server lacks, and no command that would take a commit from it" {
  steps 5; passes steps; local main zero; main="$(old_of main)"; zero="$(old_of zero)"
  g branch "it's;x"; g config remote.origin/two.url "$SERVER"
  g branch same "$zero"; g branch ahead; g branch behind "$zero"; g branch aside feat/x; g tag main
  printf '%s\n' "$main refs/remotes/origin/two/main" "$main refs/remotes/origin/it's;x" "$main refs/remotes/dropped/main" \
    "$zero refs/remotes/origin/same" "$zero refs/remotes/origin/ahead" "$main refs/remotes/origin/behind" "$main refs/remotes/origin/aside" >"$BATS_FILE_TMPDIR/more"
  run python3 -B -c 'import sys
sys.path.insert(0, sys.argv[1])
import history_apply as a, history_select as s
state = a.load_state(sys.argv[2])
state["refs"].update(reversed(l.split(" ", 1)) for l in open(sys.argv[3]).read().splitlines())
print(*a.push_lines(s.open_repo(state["project"]), sys.argv[2], state), sep="\n")' "$ROOT/scripts/lib" "$MADE" "$BATS_FILE_TMPDIR/more"
  passes lines
  # A remote with a slash in its name and a tag named as the branch; a name for a shell to misread.
  grep -Fx "push branch=main command=git push --force-with-lease=refs/heads/main:$main origin/two refs/heads/main" <<<"$output"
  grep -Fx "push branch=it's;x command=git push '--force-with-lease=refs/heads/it'\"'\"'s;x:$main' origin 'it'\"'\"'s;x'" <<<"$output"
  says '^push branch=ahead command=git push origin ahead$'; lacks 'same'; lacks dropped
  says '^push-behind branch=behind remote=origin$'; says '^push-behind branch=aside remote=origin$'; lacks '^push branch=(behind|aside)'
}

@test "the backup put in place of .git brings back the old refs, with every file on the disk" {
  local before; before="$(sums | grep -v '\.md$')"; applies; passes apply
  rm -rf "$WORK/.git"; cp -Rp "$MADE/backup.git" "$WORK/.git"; g config core.bare false
  python3 -c 'import json, sys
for name, at in sorted(json.load(open(sys.argv[1]))["refs"].items()): print(at, name)' "$MADE/state" >"$BATS_FILE_TMPDIR/refs"
  g for-each-ref --format='%(objectname) %(refname)' | sort -k2 | cmp - <(sort -k2 "$BATS_FILE_TMPDIR/refs")
  [ "$before" = "$(sums | grep -v '\.md$')" ]; [ -z "$(g status --porcelain | grep -vE '\.md"?$|\.gitignore$')" ]
}
