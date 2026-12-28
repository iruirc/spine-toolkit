#!/usr/bin/env bats
# Killed anywhere while the history moves, apply goes on when it is run again and ends as one that was not.

bats_require_minimum_version 1.5.0
load "$(dirname "$BATS_TEST_FILENAME")/../helpers/task-history"

setup_file() { prepare_repos base solo apart; }
setup() { need_filter_repo; fresh; }

# The branch of HEAD holds no big version, now or before, and another one did.
apart() {
  task DONE/041-a; save one; g update-ref refs/remotes/origin/main HEAD; g checkout -q -b side; blob DONE/041-a/x.png 120000; save two
  rm "$WORK/tasks/DONE/041-a/x.png"; save three; g checkout -q main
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

@test "a cleanup that has begun and not ended refuses a new one, and what comes from it is not told as the owner's" {
  # <codes>: what report names now, and prepare too.
  in_the_way() {
    cd "$PROJ"; run "$HIST" report; [ "$status" -eq 0 ] || fails report
    [ "$(sed -n 's/^refuse code=\([a-z-]*\) .*/\1/p' <<<"$output" | grep -vx nothing | paste -sd ' ' -)" = "$1" ] || fails "$2: report, not $1"
    [ -z "$1" ] || says "^refuse code=unfinished text=.*/$(basename "$MADE")\$"
    [ -z "$1" ] || { run "$HIST" prepare --linked take --sessions-closed; [ "$status" -eq 1 ] && says '^refuse code=unfinished ' || fails "$2: prepare"; }
  }
  local other name
  in_the_way '' prepared
  upto_hold 'die("fetch", "after")'; in_the_way '' 'nothing moved'
  for cut in "$(half side)" 'die("swap_index")' "$UNSAVED"; do fresh; upto_hold "$cut"; [ "$status" -eq 9 ]; in_the_way unfinished "$cut"; done
  fresh; steps 1; in_the_way unfinished transfer
  # The hidden files make a .gitignore in git differ; a fetch and a stash are what the owner may have done since.
  fresh; upto_hold; [ -n "$(g status --porcelain)" ]; g update-ref refs/stash HEAD
  g fetch -q "$MADE/backup.git" refs/heads/side:refs/remotes/origin/side; in_the_way unfinished hold
  printf 'x' >"$WORK/.git/index.lock"; in_the_way unfinished locked
  # What does not come from it is told beside it.
  : >"$WORK/tasks/ACTIVE/043-c/Run.json"; in_the_way 'unfinished run-json' both; rm "$WORK/tasks/ACTIVE/043-c/Run.json" "$WORK/.git/index.lock"
  g update-ref -d refs/stash; g update-ref -d refs/remotes/origin/side
  applies; [ "$status" -eq 0 ] || fails apply; in_the_way '' finished
  # One of another repository, one that cannot be read, and one that is a file.
  fresh; steps 1; other="$(dirname "$WORK")/Other"; cp -Rp "$WORK" "$other"; name="Other${MADE##*/Work}"
  mv "$MADE" "$(dirname "$WORK")/$name"
  python3 -c 'import json, sys
state = json.load(open(sys.argv[1])); state["top"] = sys.argv[2]; json.dump(state, open(sys.argv[1], "w"))' "$(dirname "$WORK")/$name/state" "$other"
  mkdir "$MADE"; printf '{' >"$MADE/state"; : >"$MADE-2"
  cd "$PROJ"; run "$HIST" report; [ "$status" -eq 0 ] && lacks 'code=unfinished' || fails other
}

@test "discard after an apply cut off with its lock and nothing moved takes the lock away too" {
  local before; before="$(snapshot)"
  for cut in 'die("link", "after", at=os)' 'die("check")' 'die("move_refs")' "$ANNOUNCED"; do
    fresh; upto_hold "$cut"; [ "$status" -eq 9 ] && [ -e "$WORK/.git/index.lock" ] || fails "$cut"
    run "$HIST" discard "$MADE"; [ "$status" -eq 0 ] && [ ! -e "$MADE" ] && [ -z "$(locks)" ] && [ "$before" = "$(snapshot)" ] || fails "$cut: discard"
  done
  fresh; upto_hold 'die("swap_index")'; kept; [ -e "$WORK/.git/index.lock" ]
}

@test "report names the work folders nothing goes on with, and which of them discard takes" {
  left() { cd "$PROJ"; run "$HIST" report; [ "$status" -eq 0 ] || fails report; [ "$(grep '^leftover ' <<<"$output" | sed 's:path=.*/:path=:')" = "$1" ] || fails "$2: not $1"; }
  local name="${MADE##*/}"
  left "leftover path=$name discard=yes" prepared
  upto_hold 'die("move_refs")'; left "leftover path=$name discard=yes" 'nothing moved'
  printf 'mine\n' >"$MADE/notes.txt"; left "leftover path=$name discard=no" 'something else in it'
  fresh; steps 1; left '' unfinished; applies; [ "$status" -eq 0 ] || fails apply; left '' finished
  mkdir "$WORK-history-2020-01-02-0304" "$WORK-history-mine"; : >"$WORK-history-2020-01-02-0305"
  left 'leftover path=Work-history-2020-01-02-0304 discard=no' 'no state'
}

restore() { mv "$WORK/.git" "$MADE/after-cleanup.git"; cp -Rp "$MADE/backup.git" "$WORK/.git"; g config core.bare false; }
record() { [ -e "$WORK/.git/spine-history" ]; }
reported() { cd "$PROJ"; run "$HIST" report; [ "$status" -eq 0 ] || fails report; }
taken_back() {   # <when>: neither apply nor report takes the work folder for one to go on with, and nothing changes
  local before; before="$(snapshot; g reflog; cat "$WORK/.git/config")"
  applies; [ "$status" -eq 1 ] && says 'put back' && lacks '^step ' || fails "$1: apply"
  [ "$before" = "$(snapshot; g reflog; cat "$WORK/.git/config")" ] || fails "$1: changed"
  reported; lacks 'code=unfinished' && says "^leftover path=.*/${MADE##*/} discard=no\$" || fails "$1: report"
}

@test "with the backup put back, apply refuses and nothing made since goes" {
  local lost
  for cut in 'die("swap_index")' "$(half side)" "$ANNOUNCED" 1 2 4 5; do
    fresh
    case "$cut" in [0-9]) steps "$cut"; [ "$status" -eq 0 ] || fails "$cut" ;; *) upto_hold "$cut"; [ "$status" -eq 9 ] || fails "$cut" ;; esac
    restore; taken_back "$cut, no commit"
    g commit -q --allow-empty -m lost; lost="$(g rev-parse HEAD)"; g reset -q --soft HEAD~1; g commit -q --allow-empty -m later
    taken_back "$cut"; g cat-file -e "$lost"; g rev-parse -q --verify refs/remotes/origin/main
  done
}

@test "a backup put back is known though the branch of HEAD kept its id, and an amended and pruned tip is not taken for one" {
  fresh apart; steps 1; [ "$status" -eq 0 ]; [ "$(g rev-parse main)" = "$(git -C "$MADE/backup.git" rev-parse main)" ]
  reported; says 'code=unfinished'; restore; taken_back apart
  fresh solo; steps 5; [ "$status" -eq 0 ] || fails steps; g commit -q --amend -m other
  g reflog expire --expire=now --expire-unreachable=now --all; g gc -q --prune=now
  if g cat-file -e "$(in_state moving)" 2>/dev/null; then return 1; fi
  reported; says 'code=unfinished'; applies; [ "$status" -eq 0 ] || fails apply
}

@test "killed around the record of a cleanup, apply and discard still find their way, and it goes at the end" {
  local before whole; before="$(snapshot)"; upto_hold; whole="$(result)"
  for cut in 'die("write_record")' 'die("write_record", "after")' "$ANNOUNCED"; do
    fresh; upto_hold "$cut"; [ "$status" -eq 9 ] || fails "$cut"
    [ "$cut" = 'die("write_record")' ] || record || fails "$cut: no record"
    reported; lacks 'code=unfinished' && says ' discard=yes$' || fails "$cut: report"
    upto_hold; [ "$status" -eq 0 ] && [ "$whole" = "$(result)" ] && record || fails "$cut: apply"
    fresh; upto_hold "$cut"; run "$HIST" discard "$MADE"; [ "$status" -eq 0 ] && [ "$before" = "$(snapshot)" ] || fails "$cut: discard"
    if record; then return 1; fi
  done
  # A refusal before anything moved takes it away; so does the end, a second run when the first was killed there.
  fresh; printf '#!/bin/sh\n[ "$1" != prepared ]\n' >"$WORK/.git/hooks/reference-transaction"; chmod +x "$WORK/.git/hooks/reference-transaction"
  applies; [ "$status" -eq 1 ] || [ "$status" -eq 2 ] || fails hook; if record; then return 1; fi
  fresh; steps 6 'die("drop_record")'; [ "$status" -eq 9 ] && record || fails end
  reported; lacks 'unfinished|leftover'; applies; [ "$status" -eq 0 ] || fails again; if record; then return 1; fi
}

@test "the record of another cleanup is replaced when that one did not begin, and stops this one when it did" {
  other() { python3 -c 'import json, sys
s = json.load(open(sys.argv[1])); s["id"] = "other"; json.dump(s, open(sys.argv[1], "w"))' "$1/state"; }
  fresh solo; printf 'somebody\nelse\n' >"$WORK/.git/spine-history"; applies; [ "$status" -eq 0 ] || fails replaced; if record; then return 1; fi
  fresh solo; cp -Rp "$MADE" "$MADE-2"; other "$MADE-2"; steps 2; MADE="$MADE-2"
  applies; [ "$status" -eq 1 ] && says '^refuse code=unfinished ' || fails stopped
}
