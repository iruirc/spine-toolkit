#!/usr/bin/env bats
# A link a project declares in ## Paths as `- Link: /<path> -> <target>` is checked like Work: four
# cases, in one order, the first that holds wins. links.sh is the one place that reports them and
# mends the missing link; a refusal changes nothing on disk, because a folder in the link's place may
# hold what the target should.

bats_require_minimum_version 1.5.0

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  LS="$ROOT/scripts/links.sh"
  P="$BATS_TEST_TMPDIR/proj"
  mkdir -p "$P" "$BATS_TEST_TMPDIR/repo"
}

# config <line ...>: SPINE.md with a ## Paths block holding the lines
config() {
  { printf '## Project settings\n\n## Paths\n\n'; [ "$#" -eq 0 ] || printf '%s\n' "$@"; printf '\n## Rules\n\n- Be kind\n'; } >"$P/SPINE.md"
}

# form <rel> [<project>]: to_link_form of the config in the project
form() {
  python3 -c '
import sys
sys.path.insert(0, sys.argv[1])
import links, tasks
print(links.to_link_form(tasks.find_config(sys.argv[3]), sys.argv[2]))' "$ROOT/scripts/lib" "$1" "${2:-$P}"
}

# ---- check, a folder target

@test "check: a missing link, with the target in place" {
  config '- Link: /Docs -> ../repo'
  run "$LS" check "$P"
  [ "$status" -eq 0 ]
  [ "$output" = "Docs missing-link" ]
}

@test "check: a missing target" {
  config '- Link: /Docs -> ../nowhere'
  run "$LS" check "$P"
  [ "$status" -eq 0 ]
  [ "$output" = "Docs missing-target" ]
}

@test "check: a folder where the link should be" {
  config '- Link: /Docs -> ../repo'
  mkdir "$P/Docs"
  run "$LS" check "$P"
  [ "$status" -eq 0 ]
  [ "$output" = "Docs not-a-link" ]
}

@test "check: a regular file where the link should be" {
  config '- Link: /Docs -> ../repo'
  : >"$P/Docs"
  run "$LS" check "$P"
  [ "$status" -eq 0 ]
  [ "$output" = "Docs not-a-link" ]
}

@test "check: a link to another folder" {
  config '- Link: /Docs -> ../repo'
  mkdir "$BATS_TEST_TMPDIR/other"
  ln -s ../other "$P/Docs"
  run "$LS" check "$P"
  [ "$status" -eq 0 ]
  [ "$output" = "Docs wrong-target" ]
}

@test "check: a link that reaches its target" {
  config '- Link: /Docs -> ../repo'
  ln -s ../repo "$P/Docs"
  run "$LS" check "$P"
  [ "$status" -eq 0 ]
  [ "$output" = "Docs ok" ]
}

@test "check: a missing target wins over a folder-less missing link and over a wrong link" {
  config '- Link: /Docs -> ../nowhere'
  mkdir "$BATS_TEST_TMPDIR/other"
  ln -s ../other "$P/Docs"
  run "$LS" check "$P"
  [ "$output" = "Docs missing-target" ]
}

@test "check: a folder in the place wins over a missing target" {
  config '- Link: /Docs -> ../nowhere'
  mkdir "$P/Docs"
  run "$LS" check "$P"
  [ "$output" = "Docs not-a-link" ]
}

# ---- check, a file target

@test "check: a file target, a missing link" {
  config '- Link: /DocsMap.md -> ../repo/DocsMap.md'
  : >"$BATS_TEST_TMPDIR/repo/DocsMap.md"
  run "$LS" check "$P"
  [ "$status" -eq 0 ]
  [ "$output" = "DocsMap.md missing-link" ]
}

@test "check: a file target, a missing target" {
  config '- Link: /DocsMap.md -> ../repo/DocsMap.md'
  run "$LS" check "$P"
  [ "$output" = "DocsMap.md missing-target" ]
}

@test "check: a file target, a folder in the place" {
  config '- Link: /DocsMap.md -> ../repo/DocsMap.md'
  : >"$BATS_TEST_TMPDIR/repo/DocsMap.md"
  mkdir "$P/DocsMap.md"
  run "$LS" check "$P"
  [ "$output" = "DocsMap.md not-a-link" ]
}

@test "check: a file target, a regular file in the place" {
  config '- Link: /DocsMap.md -> ../repo/DocsMap.md'
  : >"$BATS_TEST_TMPDIR/repo/DocsMap.md"
  printf 'own\n' >"$P/DocsMap.md"
  run "$LS" check "$P"
  [ "$output" = "DocsMap.md not-a-link" ]
}

@test "check: a file target, a link to another file" {
  config '- Link: /DocsMap.md -> ../repo/DocsMap.md'
  : >"$BATS_TEST_TMPDIR/repo/DocsMap.md"
  : >"$BATS_TEST_TMPDIR/other.md"
  ln -s ../other.md "$P/DocsMap.md"
  run "$LS" check "$P"
  [ "$output" = "DocsMap.md wrong-target" ]
}

@test "check: a file target, a link that reaches it" {
  config '- Link: /DocsMap.md -> ../repo/DocsMap.md'
  : >"$BATS_TEST_TMPDIR/repo/DocsMap.md"
  ln -s ../repo/DocsMap.md "$P/DocsMap.md"
  run "$LS" check "$P"
  [ "$output" = "DocsMap.md ok" ]
}

@test "check: one line per Link, in file order, Work not among them" {
  config '- Work: /Work -> ../repo' '- Link: /Docs -> ../repo' '- Link: /Notes -> ../nowhere'
  run "$LS" check "$P"
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf 'Docs missing-link\nNotes missing-target')" ]
}

@test "check: the project reached through a symlinked parent" {
  config '- Link: /Docs -> ../repo'
  ln -s ../repo "$P/Docs"
  ln -s "$BATS_TEST_TMPDIR" "$BATS_TEST_TMPDIR/alias"
  run "$LS" check "$BATS_TEST_TMPDIR/alias/proj"
  [ "$status" -eq 0 ]
  [ "$output" = "Docs ok" ]
}

@test "check: a Work-only config prints nothing" {
  config '- Work: /Work -> ../repo'
  run "$LS" check "$P"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "check: no Paths lines prints nothing" {
  config
  run "$LS" check "$P"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "check: no config is exit 2 on stderr" {
  run --separate-stderr "$LS" check "$BATS_TEST_TMPDIR/repo"
  [ "$status" -eq 2 ]
  [ -z "$output" ]
  [[ "$stderr" == *"no SPINE.md"* ]]
}

# ---- refusals

refused() {
  run --separate-stderr "$LS" check "$P"
  [ "$status" -eq 2 ]
  [ -z "$output" ]
  [[ "$stderr" == "## Paths: Link '"* ]] || { echo "$stderr"; return 1; }
}

@test "refused: no arrow" {
  config '- Link: /Docs'
  refused
  [[ "$stderr" == *"/Docs"* ]]
}

@test "refused: an arrow and no target" {
  config '- Link: /Docs ->'
  refused
}

@test "refused: a path that starts with ~" {
  config '- Link: ~/x -> ../repo'
  refused
}

@test "refused: the project folder itself" {
  config '- Link: / -> ../repo'
  refused
}

@test "refused: a path that leaves the project" {
  config '- Link: /../x -> ../repo'
  refused
}

@test "refused: the path of Work" {
  config '- Work: /Work -> ../w' '- Link: /Work -> ../repo'
  refused
}

@test "refused: the same path twice" {
  config '- Link: /Docs -> ../repo' '- Link: /Docs -> ../repo'
  refused
}

@test "refused: a path under another Link" {
  config '- Link: /Docs -> ../repo' '- Link: /Docs/notes -> ../repo'
  refused
}

@test "refused: a path under a Work with an arrow" {
  config '- Work: /Work -> ../w' '- Link: /Work/x -> ../repo'
  refused
}

@test "refused: link refuses the same lines" {
  config '- Link: /Docs'
  run --separate-stderr "$LS" link "$P"
  [ "$status" -eq 2 ]
  [[ "$stderr" == "## Paths: Link '"* ]]
}

@test "a Link under a Work with no arrow is not refused" {
  config '- Work: /Work' '- Link: /Work/x -> ../../repo'
  run "$LS" check "$P"
  [ "$status" -eq 0 ]
  [ "$output" = "Work/x missing-link" ]
}

# ---- link

@test "link: creates a missing link" {
  config '- Link: /Docs -> ../repo'
  run "$LS" link "$P"
  [ "$status" -eq 0 ]
  [ "$output" = "linked Docs -> ../repo" ]
  [ -L "$P/Docs" ]
  [ "$(readlink "$P/Docs")" = "../repo" ]
}

@test "link: one path out of two" {
  config '- Link: /Docs -> ../repo' '- Link: /Notes -> ../repo'
  run "$LS" link "$P" Notes
  [ "$status" -eq 0 ]
  [ "$output" = "linked Notes -> ../repo" ]
  [ -L "$P/Notes" ]
  [ ! -e "$P/Docs" ]
}

@test "link: a folder in the place is refused and untouched" {
  config '- Link: /Docs -> ../repo'
  mkdir "$P/Docs"
  : >"$P/Docs/keep.md"
  run "$LS" link "$P"
  [ "$status" -eq 1 ]
  [[ "$output" == "refused: "* ]]
  [ -d "$P/Docs" ] && [ ! -L "$P/Docs" ]
  [ -f "$P/Docs/keep.md" ]
}

@test "link: a missing target is refused and creates nothing" {
  config '- Link: /Docs -> ../nowhere'
  run "$LS" link "$P"
  [ "$status" -eq 1 ]
  [[ "$output" == "refused: "* ]]
  [ ! -e "$P/Docs" ] && [ ! -L "$P/Docs" ]
}

@test "link: a link to another folder is refused and kept" {
  config '- Link: /Docs -> ../repo'
  mkdir "$BATS_TEST_TMPDIR/other"
  ln -s ../other "$P/Docs"
  run "$LS" link "$P"
  [ "$status" -eq 1 ]
  [[ "$output" == "refused: "* ]]
  [ "$(readlink "$P/Docs")" = "../other" ]
}

@test "link: a link that is there is not touched" {
  config '- Link: /Docs -> ../repo'
  ln -s ../repo "$P/Docs"
  run "$LS" link "$P" Docs
  [ "$status" -eq 0 ]
  [ "$output" = "ok" ]
}

@test "link: a path that is no declared Link is refused" {
  config '- Link: /Docs -> ../repo'
  run "$LS" link "$P" Other
  [ "$status" -eq 1 ]
  [[ "$output" == "refused: "* ]]
}

@test "link: the Work link is not its business" {
  config '- Work: /Work -> ../repo'
  run "$LS" link "$P"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ ! -e "$P/Work" ] && [ ! -L "$P/Work" ]
}

@test "usage: no command, an unknown one, a missing root" {
  run --separate-stderr "$LS"
  [ "$status" -eq 2 ]
  run --separate-stderr "$LS" nope "$P"
  [ "$status" -eq 2 ]
  run --separate-stderr "$LS" check
  [ "$status" -eq 2 ]
  [[ "$stderr" == "usage: "* ]]
}

# ---- the library

@test "to_link_form: a path beside the project, under the target" {
  config '- Link: /Docs -> ../repo'
  [ "$(form ../repo/notes/a.md)" = "Docs/notes/a.md" ]
}

@test "to_link_form: a glob keeps its glob" {
  config '- Link: /Docs -> ../repo'
  [ "$(form '../repo/notes/*.md')" = "Docs/notes/*.md" ]
}

@test "to_link_form: a path already through the link is unchanged" {
  config '- Link: /Docs -> ../repo'
  [ "$(form Docs/notes/a.md)" = "Docs/notes/a.md" ]
  ln -s ../repo "$P/Docs"
  [ "$(form Docs/notes/a.md)" = "Docs/notes/a.md" ]
}

@test "to_link_form: a path outside every target is unchanged" {
  config '- Link: /Docs -> ../repo'
  [ "$(form src/a.swift)" = "src/a.swift" ]
}

@test "to_link_form: the target itself is the link path" {
  config '- Link: /DocsMap.md -> ../repo/DocsMap.md'
  [ "$(form ../repo/DocsMap.md)" = "DocsMap.md" ]
}

@test "to_link_form: no declared link, no change" {
  config
  [ "$(form ../repo/notes/a.md)" = "../repo/notes/a.md" ]
}

@test "to_link_form: the project reached through a symlinked parent" {
  config '- Link: /Docs -> ../repo'
  ln -s "$BATS_TEST_TMPDIR" "$BATS_TEST_TMPDIR/alias"
  [ "$(form ../repo/notes/a.md "$BATS_TEST_TMPDIR/alias/proj")" = "Docs/notes/a.md" ]
}

@test "check_under_links: a path under a broken link raises its error, outside it does not" {
  config '- Link: /Docs -> ../repo'
  run python3 -c '
import sys
sys.path.insert(0, sys.argv[1])
import links, tasks
cfg = tasks.find_config(sys.argv[2])
links.check_under_links(cfg, sys.argv[2] + "/src/a.swift")
print("outside ok")
try:
    links.check_under_links(cfg, sys.argv[2] + "/Docs/notes/a.md")
except tasks.LinkError as e:
    print(e.kind, e.path == sys.argv[2] + "/Docs", e.target)
    print(e)' "$ROOT/scripts/lib" "$P"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "outside ok" ]
  [ "${lines[1]}" = "missing-link True ../repo" ]
  [[ "${lines[2]}" == "## Paths: Link '/Docs -> ../repo': there is no link "*"; create it: ln -s ../repo "* ]]
}

@test "link_error: Work keeps WorkLinkError and its text" {
  config '- Work: /Work -> ../repo'
  run python3 -c '
import sys
sys.path.insert(0, sys.argv[1])
import links, tasks
cfg = tasks.find_config(sys.argv[2])
(path, target, label), = links.declared_links(cfg)
e = links.link_error(cfg, path, target)
print(label, type(e).__name__, isinstance(e, tasks.LinkError), e.path == e.work)
print(e)' "$ROOT/scripts/lib" "$P"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "Work WorkLinkError True True" ]
  [[ "${lines[1]}" == "## Paths: Work '/Work -> ../repo': there is no link "* ]]
}

@test "declared_links: no config is an empty list" {
  run python3 -c '
import sys
sys.path.insert(0, sys.argv[1])
import links
print(links.declared_links(None))' "$ROOT/scripts/lib"
  [ "$output" = "[]" ]
}
