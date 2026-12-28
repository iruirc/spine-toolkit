#!/usr/bin/env bats
# With the history moved, apply still has to point the documents at the new commits, commit that, free the space and say
# how to push. It destroys the old history here, so nothing of the owner's may go with it.

bats_require_minimum_version 1.5.0
load "$(dirname "$BATS_TEST_FILENAME")/../helpers/task-history"

setup_file() { prepare_repos linked solo; }
setup() { need_filter_repo; fresh_linked; }

@test "ids of commits that changed are replaced in the documents, and every other byte stays" {
  local one was then; one="$(old_of main~2)"; then="$(now_is "$one")"; [ "$one" != "$then" ]; was="$BATS_FILE_TMPDIR/was"
  cp -p "$NOTES" "$was"; applies; passes apply
  python3 -c 'import sys
text, was, then = open(sys.argv[1], "rb").read(), sys.argv[2].encode(), sys.argv[3].encode()
for lead, digits in (b"full ", 40), (b"short (", 8), (b"last ", 12):
    assert lead + was[:digits] in text; text = text.replace(lead + was[:digits], lead + then[:digits])
open(sys.argv[1], "wb").write(text)' "$was" "$one" "$then"
  cmp "$was" "$NOTES"; [ -x "$NOTES" ]
  [ "$(cat "$WORK/tasks/ACTIVE/043-c/"*.md | grep -c "See ${then:0:7}\.")" -eq 1 ]
  says '^mentions replaced=4 files=2$'
}

@test "the whole of apply: one commit, a clean status, no old version, and the backup beside it" {
  local before size; before="$(count)"; size="$(du -sk "$WORK/.git" | cut -f1)"; sums | grep -v '\.md$' >"$BATS_FILE_TMPDIR/sums"
  applies; passes apply
  [ -z "$(g status --porcelain)" ]; [ "$(count)" -eq $((before + 1)) ]; [ "$(g log -1 --format=%B)" = "$DOC" ]
  [ "$(g show --name-only --format= HEAD | sort | grep -c .)" -eq 3 ]; g show --name-only --format= HEAD | grep -qx tasks/DONE/044-d/.gitignore
  [ -z "$(chosen_left)" ]; [ "$(sums | grep -v '\.md$')" = "$(cat "$BATS_FILE_TMPDIR/sums")" ]
  # Nothing of the old history: no commit of it, no remote-tracking ref, no reflog.
  [ -z "$(objects | grep -Fxf <(awk '$1 != $2 { print $1 }' "$MADE/commit-map.tsv"))" ]
  [ -z "$(g for-each-ref refs/remotes refs/spine-history)" ]; [ -z "$(g reflog)" ]; [ ! -e "$WORK/.git/FETCH_HEAD" ]
  [ "$(ls "$MADE")" = "backup.git
commit-map.tsv
removed.tsv
state" ]; [ "$(du -sk "$WORK/.git" | cut -f1)" -lt "$size" ]
  says "^commit id=$(g rev-parse HEAD)\$"; says '^after bytes=[0-9]+$'; says "^backup path=$(cd "$MADE" && pwd -P)/backup\.git bytes=[0-9]+\$"
  lacks '^(left|step) '; g fsck --connectivity-only
}

@test "nothing to replace and no .gitignore in git: no commit, and no push line without a server" {
  fresh solo; local before; before="$(count)"; applies; passes apply
  [ "$(count)" -eq "$before" ]; says '^mentions replaced=0 files=0$'; lacks '^(commit|push)'
}

@test "apply on a finished work folder changes nothing" {
  applies; passes first; local before; before="$(final)"; applies; passes second; [ "$before" = "$(final)" ]
}

@test "a commit hook that fails is exit 3, and apply goes on once it is gone" {
  printf '#!/bin/sh\necho "no commits today" >&2; exit 1\n' >"$WORK/.git/hooks/pre-commit"; chmod +x "$WORK/.git/hooks/pre-commit"
  applies; stopped commit 'no commits today'; [ -n "$(g for-each-ref refs/remotes)" ]
  rm "$WORK/.git/hooks/pre-commit"; applies; passes again; [ -z "$(g status --porcelain)" ]; [ "$(g log -1 --format=%B)" = "$DOC" ]
}

@test "an interrupted commit leaves no lock behind" {
  printf '#!/bin/sh\nkill -TERM %s; sleep 5\n' '"$(cat "$0.pid")"' >"$WORK/.git/hooks/pre-commit"; chmod +x "$WORK/.git/hooks/pre-commit"
  steps 6 'open(os.path.join(os.environ["WORK"], ".git", "hooks", "pre-commit.pid"), "w").write(str(os.getpid()))'
  stopped commit interrupted; [ -z "$(locks)" ]
  rm "$WORK/.git/hooks/pre-commit"; applies; passes again
}

@test "a document with changes of the owner is named, and nothing is written until they are committed" {
  steps 2; local tip other; tip="$(g rev-parse HEAD)"; other="$(cat "$WORK/tasks/ACTIVE/043-c/"*.md)"
  printf 'mine\n' >>"$NOTES"; cp "$NOTES" "$BATS_FILE_TMPDIR/mine"
  applies; stopped mentions 'tasks/DONE/041-a/Notes\.md'
  cmp "$NOTES" "$BATS_FILE_TMPDIR/mine"; [ "$other" = "$(cat "$WORK/tasks/ACTIVE/043-c/"*.md)" ]; [ "$tip" = "$(g rev-parse HEAD)" ]
  # Staged, and one whose changes git was told not to show.
  g add "$NOTES"; applies; stopped mentions 'Notes\.md'
  g restore --staged "$NOTES"; g update-index --assume-unchanged "$NOTES"; applies; stopped mentions 'Notes\.md'
  g update-index --no-assume-unchanged "$NOTES"; g commit -qm mine "$NOTES"
  applies; passes committed; grep -q mine "$NOTES"; [ -z "$(g status --porcelain)" ]
}

@test "a document changed after it was rewritten is named and not committed; what else is staged stays staged" {
  steps 3; printf 'more\n' >"$WORK/more"; g add more; printf 'mine\n' >>"$NOTES"
  applies; stopped commit 'tasks/DONE/041-a/Notes\.md'; [ "$(g log -1 --format=%s)" = three ]
  g commit -qm mine "$NOTES"; applies; passes again
  [ "$(g status --porcelain)" = "A  more" ]; [ "$(g log -2 --format=%s)" = "$DOC
mine" ]
}

@test "a .gitignore the owner changed too is named; one that only the owner changed is left alone" {
  local ignore="$WORK/tasks/DONE/044-d/.gitignore"
  steps 2; printf '# later\n' >>"$ignore"; applies; stopped commit 'tasks/DONE/044-d/\.gitignore'; [ "$(g log -1 --format=%s)" = three ]
  g commit -qm mine "$ignore"; printf '# and later\n' >>"$ignore"; applies; passes again
  [ "$(g status --porcelain)" = " M tasks/DONE/044-d/.gitignore" ]; ! g show HEAD:tasks/DONE/044-d/.gitignore | grep 'and later'
}

@test "refs the owner made after the move stay, each stash among them" {
  steps 4; printf 'a\n' >>"$WORK/three"; g stash -q; printf 'b\n' >>"$WORK/three"; g stash -q
  g branch late; g update-ref refs/remotes/origin/later HEAD; g update-ref refs/notes/mine HEAD
  applies; passes apply; [ "$(g stash list | grep -c .)" -eq 2 ]; g stash drop -q; g stash pop -q; [ "$(tail -n 1 "$WORK/three")" = a ]
  g rev-parse -q --verify late; g rev-parse -q --verify refs/remotes/origin/later; g rev-parse -q --verify refs/notes/mine
  [ "$(g for-each-ref refs/remotes | grep -c .)" -eq 1 ]
}

@test "without a whole backup nothing is destroyed" {
  steps 4; local before; before="$(g for-each-ref; objects)"
  for harm in 'rm -rf "$MADE/backup.git"' 'git -C "$MADE/backup.git" update-ref -d refs/tags/v1' \
      'rm -rf "$MADE/backup.git/objects/pack" "$MADE/backup.git/objects/"??'; do
    cp -Rp "$MADE/backup.git" "$BATS_FILE_TMPDIR/live/aside"; eval "$harm"
    applies; stopped free 'backup'; [ "$before" = "$(g for-each-ref; objects)" ]; [ -n "$(g reflog)" ]
    rm -rf "$MADE/backup.git"; mv "$BATS_FILE_TMPDIR/live/aside" "$MADE/backup.git"
  done
  applies; passes whole
}

@test "a pack that is kept holds the old versions, and apply says so" {
  fresh solo; g repack -adq; local pack; pack="$(ls "$WORK/.git/objects/pack/"*.pack)"; : >"${pack%.pack}.keep"
  applies; passes apply; says '^left versions=1$'; [ -n "$(chosen_left)" ]
}

@test "a version the owner committed again counts as left" {
  steps 2; g add -f tasks/DONE/041-a/x.png; g commit -qm again; applies; passes apply; says '^left versions=1$'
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

@test "the push lines: a remote with a slash in its name, a name for a shell to misread, a tag named as a branch" {
  # As prepare would have seen them.
  local at; at="$(old_of main)"
  g config remote.origin/two.url "$SERVER"; g branch "it's;x"; g tag main
  python3 -c 'import json, sys
s = json.load(open(sys.argv[1])); at = sys.argv[2]
print(*("%s %s" % (at, n) for n in ("refs/remotes/origin/two/main", "refs/remotes/origin/it\x27s;x", "refs/remotes/dropped/main")), sep="\n")' "$MADE/state" "$at" >"$BATS_FILE_TMPDIR/more"
  run python3 -B -c 'import sys
sys.path.insert(0, sys.argv[1])
import history_apply as a, history_select as s
state = a.load_state(sys.argv[2])
state["refs"].update(reversed(l.split(" ", 1)) for l in open(sys.argv[3]).read().splitlines())
print(*a.push_lines(s.open_repo(state["project"]), state), sep="\n")' "$ROOT/scripts/lib" "$MADE" "$BATS_FILE_TMPDIR/more"
  passes lines
  grep -Fx "push branch=main command=git push --force-with-lease=refs/heads/main:$at origin/two refs/heads/main" <<<"$output"
  grep -Fx "push branch=it's;x command=git push '--force-with-lease=refs/heads/it'\"'\"'s;x:$at' origin 'it'\"'\"'s;x'" <<<"$output"
  lacks dropped
}

@test "a short id is lengthened until nothing else begins with it, what the commit made included" {
  local then; then="$(now_is "$(old_of main~2)")"
  # From its second look on, the repository has an object that begins with the same nine digits.
  steps 6 "real, looks = a.object_ids, []
def more(repo):
    looks.append(1); same = '$then'[:9]
    return sorted(real(repo) + ([same + ('0' if '$then'[9] != '0' else '1') * 31] if len(looks) > 1 else []))
a.object_ids = more"
  passes apply; grep -q "short (${then:0:10})" "$NOTES"; grep -q "last ${then:0:12}\$" "$NOTES"; grep -q "See ${then:0:10}\." "$WORK/tasks/ACTIVE/043-c/"*.md
  [ -z "$(g status --porcelain)" ]; [ "$(g log -2 --format=%s | sort -u)" = "$DOC" ]
  # The same when the first run was killed between its commit and the look after it.
  local whole; whole="$(final)"; fresh linked; steps 6 "$KILLED_AFTER_COMMIT"; [ "$status" -eq 9 ]; steps 6 "real = a.object_ids
a.object_ids = lambda repo: sorted(real(repo) + ['$then'[:9] + ('0' if '$then'[9] != '0' else '1') * 31])"
  passes killed; [ "$whole" = "$(final)" ] || diff <(echo "$whole") <(final)
}

@test "no commit is made off every branch" {
  steps 3; g update-ref --no-deref HEAD HEAD; applies; stopped commit 'on no branch'; g symbolic-ref HEAD refs/heads/main
  applies; passes again; [ "$(g log -1 --format=%B main)" = "$DOC" ]
}

@test "the backup put in place of .git brings back the old refs, with every file on the disk" {
  local before; before="$(sums | grep -v '\.md$')"; applies; passes apply
  rm -rf "$WORK/.git"; cp -Rp "$MADE/backup.git" "$WORK/.git"; g config core.bare false
  python3 -c 'import json, sys
for name, at in sorted(json.load(open(sys.argv[1]))["refs"].items()): print(at, name)' "$MADE/state" >"$BATS_FILE_TMPDIR/refs"
  g for-each-ref --format='%(objectname) %(refname)' | sort -k2 | cmp - <(sort -k2 "$BATS_FILE_TMPDIR/refs")
  [ "$before" = "$(sums | grep -v '\.md$')" ]; [ -z "$(g status --porcelain | grep -vE '\.md"?$|\.gitignore$')" ]
}
