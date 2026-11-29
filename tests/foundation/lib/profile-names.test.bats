#!/usr/bin/env bats
# changed: sweep skills workflows
# The name of a profile is part of the platform contract: a platform dispatches
# `spine-toolkit:workflow-<x>` and the Workflow tool runs `spine-toolkit:profile-<x>`. The
# contract lists the eight pairs, and these tests hold that list equal to the tree, so a
# profile cannot be added, renamed or dropped without the contract saying so.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  DOC="$ROOT/conventions/platform-contract.md"
  HOOK="$ROOT/hooks/opening-block"
}

# The pair lines of the Stable names paragraph: one bullet per profile.
pair_lines() {
  grep -E '^- `spine-toolkit:workflow-[a-z]+` / `spine-toolkit:profile-[a-z]+`$' "$DOC"
}

@test "the contract lists the pairs" {
  [ "$(pair_lines | wc -l | tr -d ' ')" -gt 0 ]
}

@test "the contract lists every workflow skill" {
  listed="$(pair_lines | grep -oE 'spine-toolkit:workflow-[a-z]+' | sed 's/^spine-toolkit:workflow-//' | sort)"
  actual="$(ls "$ROOT/skills" | grep '^workflow-' | sed 's/^workflow-//' | sort)"
  [ -n "$listed" ]
  [ "$listed" = "$actual" ]
}

@test "the contract lists every profile script" {
  listed="$(pair_lines | grep -oE 'spine-toolkit:profile-[a-z]+' | sed 's/^spine-toolkit:profile-//' | sort)"
  actual=""
  for f in "$ROOT"/workflows/*.js; do
    n="$(sed -n '/^export const meta/,/^}/p' "$f" | grep -oE "name: '[^']+'" | head -1 | sed "s/^name: '//; s/'\$//")"
    case "$n" in profile-*) ;; *) echo "bad meta.name in $f: $n" >&2; return 1 ;; esac
    actual="$actual${n#profile-}"$'\n'
  done
  actual="$(printf '%s' "$actual" | sort)"
  [ -n "$listed" ]
  [ "$listed" = "$actual" ]
}

@test "each pair names one profile" {
  n=0
  while IFS= read -r line; do
    w="$(grep -oE 'workflow-[a-z]+' <<<"$line" | sed 's/^workflow-//')"
    p="$(grep -oE 'profile-[a-z]+' <<<"$line" | sed 's/^profile-//')"
    [ -n "$w" ]
    [ "$w" = "$p" ]
    n=$((n + 1))
  done < <(pair_lines)
  [ "$n" -gt 0 ]
}

@test "the opening-block hook matches every listed name" {
  # The hook's own patterns, read from it, so a change to them is caught here.
  wf_re="$(grep -oE "fullmatch\(r'spine-toolkit:workflow-[^']+'" "$HOOK" | sed "s/^fullmatch(r'//; s/'\$//")"
  pf_re="$(grep -oE "fullmatch\(r'spine-toolkit:profile-[^']+'" "$HOOK" | sed "s/^fullmatch(r'//; s/'\$//")"
  [ -n "$wf_re" ]
  [ -n "$pf_re" ]
  n=0
  while IFS= read -r line; do
    w="$(grep -oE 'spine-toolkit:workflow-[a-z]+' <<<"$line")"
    p="$(grep -oE 'spine-toolkit:profile-[a-z]+' <<<"$line")"
    grep -qE "^($wf_re)\$" <<<"$w"
    grep -qE "^($pf_re)\$" <<<"$p"
    n=$((n + 1))
  done < <(pair_lines)
  [ "$n" -gt 0 ]
}
