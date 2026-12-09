#!/usr/bin/env bats
# A document names a file by a backticked path; the file is renamed and the reference points nowhere
# without anyone noticing. These tests hold what counts as a path, where it is looked for, and the
# marker that keeps a path missing on purpose. They run through directions.sh check, the command
# that reports the path findings of direction files.

setup() {
  # Claude Code sets it for its commands; directions.sh would then compare this core with the
  # owner's installed one (scripts/lib/core_compat.py stale_core).
  unset CLAUDECODE
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  DS="$ROOT/scripts/directions.sh"
  WS="$BATS_TEST_TMPDIR/ws"
  PROJ="$WS/main/app"
  mkdir -p "$PROJ/Sources" "$PROJ/Scripts" "$PROJ/directions" "$PROJ/Tasks"
  : >"$PROJ/Sources/A.swift"
  paths
}

# paths [line ...]: SPINE.md with the Directions line and the extra ## Paths lines given
paths() {
  { printf '## Project settings\n\n## Paths\n\n- Directions: /directions\n'; [ "$#" -eq 0 ] || printf '%s\n' "$@"; } >"$PROJ/SPINE.md"
}

# doc: a complete direction file whose goal is stdin
doc() {
  {
    printf '> Status: LIVE\n\n# d\n\n## Goal\n\n'
    cat
    printf '\n## Stages\n\n## Tasks\n<!-- spine:direction:begin -->\n<!-- spine:direction:end -->\n\n## Journal\n- 2026-01-02 — a note\n'
  } >"$PROJ/directions/d.md"
}

# the path findings of a check, nothing else
found() {
  run "$DS" check "$PROJ"
  printf '%s\n' "$output" | grep -E ': (broken-path|stale-missing-ok): ' || true
}

@test "a missing path is reported and a present one is not" {
  doc <<'EOF'
See `Sources/A.swift` and `Sources/Gone.swift`.
EOF
  out="$(found)"
  [ "$out" = 'directions/d.md:7: broken-path: Sources/Gone.swift' ] || { echo "$out"; return 1; }
}

@test "tokens that are not paths are skipped" {
  doc <<'EOF'
`and/or` `Scripts/*.sh` `<root>/x` `https://a/b` `/abs/Sources/x` `~/Sources/x` `Sources/x...` `Sources/a b` `{Sources}/x` `$ROOT/Sources`
EOF
  out="$(found)"
  [ -z "$out" ] || { echo "$out"; return 1; }
}

@test "a line suffix and a leading ./ are cut" {
  doc <<'EOF'
`Sources/A.swift:12-40` and `./Sources/A.swift:7`
EOF
  out="$(found)"
  [ -z "$out" ] || { echo "$out"; return 1; }
}

@test "a folder reference passes" {
  mkdir -p "$PROJ/Scripts/lib"
  doc <<'EOF'
`Sources/` and `Scripts/lib`
EOF
  out="$(found)"
  [ -z "$out" ] || { echo "$out"; return 1; }
}

@test "a fenced block is not checked" {
  doc <<'EOF'
```
`Sources/Gone.swift`
```

~~~
`Sources/Gone.swift`
~~~
EOF
  out="$(found)"
  [ -z "$out" ] || { echo "$out"; return 1; }
}

@test "a missing-ok marker silences the line" {
  doc <<'EOF'
`Sources/Gone.swift` <!-- missing-ok: not written yet -->
EOF
  out="$(found)"
  [ -z "$out" ] || { echo "$out"; return 1; }
}

@test "a missing-ok marker on a line whose paths all exist is stale" {
  : >"$PROJ/Sources/Gone.swift"
  doc <<'EOF'
`Sources/Gone.swift` <!-- missing-ok: not written yet -->
EOF
  out="$(found)"
  [ "$out" = 'directions/d.md:7: stale-missing-ok: Sources/Gone.swift' ] || { echo "$out"; return 1; }
}

@test "a missing-ok marker on a line with no path is stale" {
  doc <<'EOF'
Nothing here. <!-- missing-ok: left over -->
EOF
  out="$(found)"
  [ "$out" = 'directions/d.md:7: stale-missing-ok: ' ] || { echo "$out"; return 1; }
}

@test "a path found only in a sibling checkout passes" {
  mkdir -p "$WS/other/app/Sources"
  : >"$WS/other/app/Sources/New.swift"
  doc <<'EOF'
`Sources/New.swift`
EOF
  out="$(found)"
  [ "$out" = 'directions/d.md:7: broken-path: Sources/New.swift' ] || { echo "$out"; return 1; }
  paths '- Sibling checkouts: /../../*/app'
  out="$(found)"
  [ -z "$out" ] || { echo "$out"; return 1; }
}

@test "sibling glob that also matches the project root" {
  mkdir -p "$WS/other/app/Sources"
  paths '- Sibling checkouts: /../../*/app'
  doc <<'EOF'
`Sources/Gone.swift`
EOF
  out="$(found)"
  [ "$out" = 'directions/d.md:7: broken-path: Sources/Gone.swift' ] || { echo "$out"; return 1; }
}

@test "an external package path resolves from every checkout" {
  mkdir -p "$WS/main/packages" "$WS/other/app" "$WS/other/packages/Foo"
  : >"$WS/other/packages/Foo/X.swift"
  paths '- External packages: /../packages/*' '- Sibling checkouts: /../../*/app'
  doc <<'EOF'
`packages/Foo/X.swift` and `packages/Foo/Gone.swift`
EOF
  out="$(found)"
  [ "$out" = 'directions/d.md:7: broken-path: packages/Foo/Gone.swift' ] || { echo "$out"; return 1; }
}

@test "a path through a symlink to another folder passes" {
  mkdir -p "$BATS_TEST_TMPDIR/shared/notes"
  : >"$BATS_TEST_TMPDIR/shared/notes/a.md"
  ln -s "$BATS_TEST_TMPDIR/shared" "$PROJ/Shared"
  doc <<'EOF'
`Shared/notes/a.md` and `Shared/notes/gone.md`
EOF
  out="$(found)"
  [ "$out" = 'directions/d.md:7: broken-path: Shared/notes/gone.md' ] || { echo "$out"; return 1; }
}

@test "a path repeated in one document is reported once" {
  doc <<'EOF'
`Sources/Gone.swift`

`Sources/Gone.swift` again
EOF
  out="$(found)"
  [ "$out" = 'directions/d.md:7: broken-path: Sources/Gone.swift' ] || { echo "$out"; return 1; }
}

@test "a backtick fence inside a tilde fence does not end it" {
  doc <<'EOF2'
~~~markdown
```text
`Sources/Gone1.swift`
```
`Sources/Gone2.swift`
~~~
EOF2
  out="$(found)"
  [ -z "$out" ] || { echo "$out"; return 1; }
}

@test "inline code that opens a line is not a fence" {
  doc <<'EOF2'
```inline``` code first
`Sources/Gone.swift`
EOF2
  out="$(found)"
  [ "$out" = 'directions/d.md:8: broken-path: Sources/Gone.swift' ] || { echo "$out"; return 1; }
}

# ---- a path under a declared link: `- Link: /<path> -> <target>` of ## Paths

# linked_found: the broken-link findings of a check, nothing else
linked_found() {
  run "$DS" check "$PROJ"
  printf '%s\n' "$output" | grep -E ': broken-link: ' || true
}

@test "a path under a missing declared link is one broken-link finding with the command" {
  mkdir -p "$WS/main/x-docs/notes"
  paths '- Link: /Docs -> ../x-docs'
  doc <<'EOF2'
See `Docs/notes/a.md` and `Docs/notes/b.md`.
EOF2
  out="$(linked_found)"
  [ "$(printf '%s\n' "$out" | wc -l)" -eq 1 ] || { echo "$out"; return 1; }
  case "$out" in
    'directions/d.md:7: broken-link: Docs: '*'ln -s'*) ;;
    *) echo "$out"; return 1 ;;
  esac
  case "$(found)" in *broken-path*) echo "$(found)"; return 1 ;; esac
}

@test "a broken declared link is reported once per document and link" {
  mkdir -p "$WS/main/x-docs/notes"
  paths '- Link: /Docs -> ../x-docs'
  doc <<'EOF2'
`Docs/notes/a.md`

`Docs/notes/b.md`
EOF2
  out="$(linked_found)"
  [ "$(printf '%s\n' "$out" | wc -l)" -eq 1 ] || { echo "$out"; return 1; }
  case "$out" in 'directions/d.md:7: broken-link: Docs: '*) ;; *) echo "$out"; return 1 ;; esac
}

@test "the same paths under a declared link that is in place are quiet" {
  mkdir -p "$WS/main/x-docs/notes"
  : >"$WS/main/x-docs/notes/a.md"
  : >"$WS/main/x-docs/notes/b.md"
  ln -s ../x-docs "$PROJ/Docs"
  paths '- Link: /Docs -> ../x-docs'
  doc <<'EOF2'
See `Docs/notes/a.md` and `Docs/notes/b.md`.
EOF2
  run "$DS" check "$PROJ"
  case "$output" in *broken-*) echo "$output"; return 1 ;; esac
}

@test "a path outside every declared link is not a broken-link finding" {
  mkdir -p "$WS/main/x-docs"
  paths '- Link: /Docs -> ../x-docs'
  doc <<'EOF2'
`Sources/Gone.swift`
EOF2
  [ -z "$(linked_found)" ]
  [ "$(found)" = 'directions/d.md:7: broken-path: Sources/Gone.swift' ]
}

# ---- Not paths: a namespace name under a top-level folder

# api/ at the top with a real api/src/Real.kt; the extra ## Paths lines are the arguments
api_tree() { mkdir -p "$PROJ/api/src"; : >"$PROJ/api/src/Real.kt"; paths "$@"; }

@test "a name under a Not paths pattern whose star segment is not on disk is not a path" {
  api_tree '- Not paths: api/*/*'
  doc <<'EOF2'
`api/users/list` `api/users/list:12` `./api/users/list`
EOF2
  out="$(found)"
  [ -z "$out" ] || { echo "$out"; return 1; }
}

@test "a broken path under the same folder whose star segment exists is still reported" {
  api_tree '- Not paths: api/*/*'
  doc <<'EOF2'
`api/src/Nope.kt`
EOF2
  out="$(found)"
  [ "$out" = 'directions/d.md:7: broken-path: api/src/Nope.kt' ] || { echo "$out"; return 1; }
}

@test "a token with another segment count than the pattern is checked as before" {
  api_tree '- Not paths: api/*/*'
  doc <<'EOF2'
`api/src/main/Nope.kt`
EOF2
  out="$(found)"
  [ "$out" = 'directions/d.md:7: broken-path: api/src/main/Nope.kt' ] || { echo "$out"; return 1; }
}

@test "a pattern without a star silences that one token only" {
  api_tree '- Not paths: api/users/list'
  doc <<'EOF2'
`api/users/list` `api/users/show`
EOF2
  out="$(found)"
  [ "$out" = 'directions/d.md:7: broken-path: api/users/show' ] || { echo "$out"; return 1; }
}

@test "a pattern that starts with a star, holds ** or has an empty segment silences nothing" {
  api_tree '- Not paths: */users/*' '- Not paths: api/**' '- Not paths: api//list' '- Not paths: api/users/'
  doc <<'EOF2'
`api/users/list`
EOF2
  out="$(found)"
  [ "$out" = 'directions/d.md:7: broken-path: api/users/list' ] || { echo "$out"; return 1; }
}

@test "without a Not paths line the findings are the same as before" {
  api_tree
  doc <<'EOF2'
`api/users/list` `api/src/Real.kt` `Sources/Gone.swift`
EOF2
  out="$(found)"
  [ "$out" = "$(printf '%s\n' 'directions/d.md:7: broken-path: api/users/list' 'directions/d.md:7: broken-path: Sources/Gone.swift')" ] || { echo "$out"; return 1; }
}

@test "a missing-ok marker on a line that holds only a not-path is stale" {
  api_tree '- Not paths: api/*/*'
  doc <<'EOF2'
`api/users/list` <!-- missing-ok: a method -->
EOF2
  out="$(found)"
  [ "$out" = 'directions/d.md:7: stale-missing-ok: ' ] || { echo "$out"; return 1; }
}

@test "a star does not match an empty last segment" {
  api_tree '- Not paths: api/*/*'
  doc <<'EOF2'
`api/users/`
EOF2
  out="$(found)"
  [ "$out" = 'directions/d.md:7: broken-path: api/users/' ] || { echo "$out"; return 1; }
}

@test "a star segment that exists as a file keeps the token a path" {
  api_tree '- Not paths: api/*/*'
  : >"$PROJ/api/users"
  doc <<'EOF2'
`api/users/list`
EOF2
  out="$(found)"
  [ "$out" = 'directions/d.md:7: broken-path: api/users/list' ] || { echo "$out"; return 1; }
}

@test "a Not paths pattern over a missing declared link leaves the broken-link finding" {
  mkdir -p "$WS/main/x-docs/notes"
  paths '- Link: /Docs -> ../x-docs' '- Not paths: Docs/*/*'
  doc <<'EOF2'
See `Docs/notes/a.md`.
EOF2
  out="$(linked_found)"
  case "$out" in
    'directions/d.md:7: broken-link: Docs: '*) ;;
    *) echo "$out"; return 1 ;;
  esac
}
