#!/usr/bin/env bats
# changed: sweep skills conventions templates workflows commands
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
  [[ "$stderr" == *"no SPINE.md"* ]] || false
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
  [[ "$stderr" == *"/Docs"* ]] || false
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
  [[ "$stderr" == "## Paths: Link '"* ]] || false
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
  [[ "$output" == "refused: "* ]] || false
  [ -d "$P/Docs" ] && [ ! -L "$P/Docs" ]
  [ -f "$P/Docs/keep.md" ]
}

@test "link: a missing target is refused and creates nothing" {
  config '- Link: /Docs -> ../nowhere'
  run "$LS" link "$P"
  [ "$status" -eq 1 ]
  [[ "$output" == "refused: "* ]] || false
  [ ! -e "$P/Docs" ] && [ ! -L "$P/Docs" ]
}

@test "link: a link to another folder is refused and kept" {
  config '- Link: /Docs -> ../repo'
  mkdir "$BATS_TEST_TMPDIR/other"
  ln -s ../other "$P/Docs"
  run "$LS" link "$P"
  [ "$status" -eq 1 ]
  [[ "$output" == "refused: "* ]] || false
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
  [[ "$output" == "refused: "* ]] || false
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
  [[ "$stderr" == "usage: "* ]] || false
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

@test "to_link_form: a leading slash reads from the project folder, as literal_prefix does" {
  mkdir -p "$P/real/notes"
  config '- Link: /Docs -> real'
  [ "$(form /real/notes/a.md)" = "Docs/notes/a.md" ]
  [ "$(form real/notes/a.md)" = "Docs/notes/a.md" ]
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
  [[ "${lines[2]}" == "## Paths: Link '/Docs -> ../repo': there is no link "*"; create it: ln -s ../repo "* ]] || false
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
  [[ "${lines[1]}" == "## Paths: Work '/Work -> ../repo': there is no link "* ]] || false
}

@test "declared_links: no config is an empty list" {
  run python3 -c '
import sys
sys.path.insert(0, sys.argv[1])
import links
print(links.declared_links(None))' "$ROOT/scripts/lib"
  [ "$output" = "[]" ]
}

# ---- scan and declare

# gitproj: P as a git repository with SPINE.md and a DocsMap.md naming `places: Docs/notes/`, and
# Docs -> ../repo committed
gitproj() {
  config
  printf '## Notes\n\nplaces:\n  - Docs/notes/\ncovers:\n  - src/**\n' >"$P/DocsMap.md"
  git -C "$P" init -q
  ln -s ../repo "$P/Docs"
  git -C "$P" add -A
  git -C "$P" -c user.name=t -c user.email=t@example.com commit -q -m init
}

@test "scan: a committed link the registry reads through" {
  gitproj
  run "$LS" scan "$P"
  [ "$status" -eq 0 ]
  [ "$output" = "Docs -> ../repo tracked" ]
}

@test "scan: an untracked link says untracked" {
  gitproj
  git -C "$P" rm --cached -q Docs
  run "$LS" scan "$P"
  [ "$status" -eq 0 ]
  [ "$output" = "Docs -> ../repo untracked" ]
}

@test "scan: nothing once the link is declared" {
  gitproj
  config '- Link: /Docs -> ../repo'
  run "$LS" scan "$P"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "scan: a link the registry does not read through is not printed" {
  gitproj
  ln -s ../repo "$P/Other"
  run "$LS" scan "$P"
  [ "$status" -eq 0 ]
  [ "$output" = "Docs -> ../repo tracked" ]
}

@test "scan: a link under a place's literal prefix, once, whatever the glob after it" {
  config
  printf '## A\n\nplaces:\n  - Docs/*.md\n  - Docs/sub/\ncovers:\n  - src/**\n' >"$P/DocsMap.md"
  ln -s ../repo "$P/Docs"
  run "$LS" scan "$P"
  [ "$status" -eq 0 ]
  [ "$output" = "Docs -> ../repo untracked" ]
}

@test "scan: the first link walking down from the root" {
  config
  printf '## A\n\nplaces:\n  - Docs/deep/more/\ncovers:\n  - src/**\n' >"$P/DocsMap.md"
  mkdir "$P/Docs"
  ln -s ../../repo "$P/Docs/deep"
  run "$LS" scan "$P"
  [ "$status" -eq 0 ]
  [ "$output" = "Docs/deep -> ../../repo untracked" ]
}

@test "scan: DocsMap.md itself a link" {
  config
  mkdir "$BATS_TEST_TMPDIR/notes"
  printf '## A\n\nplaces:\n  - Plain/\ncovers:\n  - src/**\n' >"$BATS_TEST_TMPDIR/notes/DocsMap.md"
  ln -s ../notes/DocsMap.md "$P/DocsMap.md"
  run "$LS" scan "$P"
  [ "$status" -eq 0 ]
  [ "$output" = "DocsMap.md -> ../notes/DocsMap.md untracked" ]
}

@test "scan: the [DOCS_MAP] setting names the map" {
  { printf '## Project settings\n\n[DOCS_MAP] = [Maps/Docs.md]\n\n## Paths\n\n'; } >"$P/SPINE.md"
  mkdir "$P/Maps"
  ln -s ../../repo "$P/Maps/Docs.md"
  run "$LS" scan "$P"
  [ "$status" -eq 0 ]
  [ "$output" = "Maps/Docs.md -> ../../repo untracked" ]
}

@test "scan: a malformed registry is no places, and the map path is still checked" {
  docs_route="$ROOT/scripts/docs-route.sh"
  config
  mkdir "$BATS_TEST_TMPDIR/notes"
  printf '## A\n\nplaces:\n  - Docs/\n' >"$BATS_TEST_TMPDIR/notes/DocsMap.md"
  ln -s ../notes/DocsMap.md "$P/DocsMap.md"
  ln -s ../repo "$P/Docs"
  run "$docs_route" registry "$P" --paths
  [ "$status" -eq 2 ]
  run "$LS" scan "$P"
  [ "$status" -eq 0 ]
  [ "$output" = "DocsMap.md -> ../notes/DocsMap.md untracked" ]
}

@test "scan: no registry, no output" {
  config
  run "$LS" scan "$P"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "declare ignore: a tracked link is declared, untracked and ignored, once" {
  gitproj
  run "$LS" declare "$P" Docs ignore
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "wrote - Link: /Docs -> ../repo" ]
  [ "${lines[1]}" = "untracked Docs" ]
  [ "${lines[2]}" = "ignored /Docs in .gitignore" ]
  [ "${#lines[@]}" -eq 3 ]
  grep -qx -- '- Link: /Docs -> ../repo' "$P/SPINE.md"
  [ -z "$(git -C "$P" ls-files Docs)" ]
  [ -L "$P/Docs" ]
  [ "$(grep -cx '/Docs' "$P/.gitignore")" -eq 1 ]
  run "$LS" declare "$P" /Docs ignore
  [ "$status" -eq 0 ]
  [ "$output" = "ok" ]
  [ "$(grep -cx '/Docs' "$P/.gitignore")" -eq 1 ]
  [ "$(grep -c '^- Link:' "$P/SPINE.md")" -eq 1 ]
  run "$LS" check "$P"
  [ "$output" = "Docs ok" ]
}

@test "declare ignore: an untracked link is not untracked again, and an entry already there is kept" {
  config
  ln -s ../repo "$P/Docs"
  printf 'build/\nDocs/\n' >"$P/.gitignore"
  run "$LS" declare "$P" Docs ignore
  [ "$status" -eq 0 ]
  [ "$output" = "wrote - Link: /Docs -> ../repo" ]
  [ "$(cat "$P/.gitignore")" = "$(printf 'build/\nDocs/')" ]
}

@test "declare ignore: a git rm --cached that fails refuses and leaves the config as it was" {
  gitproj
  before="$(cat "$P/SPINE.md")"
  : >"$P/.git/index.lock"
  run "$LS" declare "$P" Docs ignore
  rm -f "$P/.git/index.lock"
  [ "$status" -eq 1 ]
  [ "${lines[0]%%:*}" = "refused" ] || { echo "$output"; return 1; }
  case "$output" in *wrote*) echo "$output"; return 1 ;; esac
  [ "$(cat "$P/SPINE.md")" = "$before" ]
  [ -n "$(git -C "$P" ls-files Docs)" ]
  [ ! -e "$P/.gitignore" ] || ! grep -qx '/Docs' "$P/.gitignore"
}

@test "declare commit: writes the line and leaves the index and .gitignore" {
  gitproj
  printf 'build/\n' >"$P/.gitignore"
  git -C "$P" add .gitignore
  run "$LS" declare "$P" Docs commit
  [ "$status" -eq 0 ]
  [ "$output" = "wrote - Link: /Docs -> ../repo" ]
  [ -n "$(git -C "$P" ls-files Docs)" ]
  [ "$(cat "$P/.gitignore")" = "build/" ]
  grep -qx -- '- Link: /Docs -> ../repo' "$P/SPINE.md"
}

@test "declare: the line goes after the last Link line" {
  config '- Link: /A -> ../repo' '- Link: /B -> ../repo' '- Tasks: /Tasks'
  ln -s ../repo "$P/C"
  run "$LS" declare "$P" C commit
  [ "$status" -eq 0 ]
  run grep -n -- '^- ' "$P/SPINE.md"
  [ "${lines[0]}" = "5:- Link: /A -> ../repo" ]
  [ "${lines[1]}" = "6:- Link: /B -> ../repo" ]
  [ "${lines[2]}" = "7:- Link: /C -> ../repo" ]
  [ "${lines[3]}" = "8:- Tasks: /Tasks" ]
}

@test "declare: a path in a folder, with no Link line yet" {
  config '- Tasks: /Tasks'
  mkdir "$P/Docs"
  ln -s ../../repo "$P/Docs/notes"
  run "$LS" declare "$P" Docs/notes ignore
  [ "$status" -eq 0 ]
  grep -qx -- '- Link: /Docs/notes -> ../../repo' "$P/SPINE.md"
  grep -qx '/Docs/notes' "$P/.gitignore"
}

@test "declare: the same path with another target is refused and nothing changes" {
  config '- Link: /Docs -> ../elsewhere'
  ln -s ../repo "$P/Docs"
  cp "$P/SPINE.md" "$BATS_TEST_TMPDIR/before"
  run "$LS" declare "$P" Docs ignore
  [ "$status" -eq 1 ]
  [[ "$output" == "refused: "* ]] || false
  [[ "$output" == *"../elsewhere"* ]] || false
  cmp "$P/SPINE.md" "$BATS_TEST_TMPDIR/before"
  [ ! -e "$P/.gitignore" ]
}

@test "declare: Work is refused, with and without an arrow" {
  config '- Work: /Work -> ../repo'
  ln -s ../repo "$P/Work"
  run "$LS" declare "$P" Work commit
  [ "$status" -eq 1 ]
  [[ "$output" == "refused: "* ]] || false
  config '- Work: /Work'
  run "$LS" declare "$P" /Work commit
  [ "$status" -eq 1 ]
  [[ "$output" == "refused: "* ]] || false
  [ "$(grep -c '^- Link:' "$P/SPINE.md")" -eq 0 ]
}

@test "declare: a path under another declared path is refused" {
  config '- Link: /Docs -> ../repo'
  mkdir "$BATS_TEST_TMPDIR/repo/sub"
  ln -s ../repo "$P/Docs"
  cp "$P/SPINE.md" "$BATS_TEST_TMPDIR/before"
  run "$LS" declare "$P" Docs/sub commit
  [ "$status" -eq 1 ]
  [[ "$output" == "refused: "* ]] || false
  cmp "$P/SPINE.md" "$BATS_TEST_TMPDIR/before"
}

@test "declare: a path that is not a symlink is refused, a folder, a file and nothing" {
  config
  mkdir "$P/Dir"
  : >"$P/File"
  for p in Dir File Nothing; do
    run "$LS" declare "$P" "$p" ignore
    [ "$status" -eq 1 ]
    [[ "$output" == "refused: "* ]] || false
  done
  [ "$(grep -c '^- Link:' "$P/SPINE.md")" -eq 0 ]
  [ ! -e "$P/.gitignore" ]
}

@test "declare: a path outside the project is refused" {
  config
  ln -s ../repo "$BATS_TEST_TMPDIR/out"
  run "$LS" declare "$P" ../out commit
  [ "$status" -eq 1 ]
  [[ "$output" == "refused: "* ]] || false
}

@test "declare: usage" {
  config
  run "$LS" declare "$P" Docs
  [ "$status" -eq 2 ]
  run "$LS" declare "$P" Docs sometimes
  [ "$status" -eq 2 ]
  run "$LS" scan "$P" extra
  [ "$status" -eq 2 ]
}

@test "declare: a declared path that is no symlink is refused, not ok" {
  config '- Link: /Dir -> ../repo'
  mkdir "$P/Dir"
  cp "$P/SPINE.md" "$BATS_TEST_TMPDIR/before"
  run "$LS" declare "$P" Dir commit
  [ "$status" -eq 1 ]
  [[ "$output" == "refused: "* ]] || false
  [ "${#lines[@]}" -eq 1 ]
  cmp "$P/SPINE.md" "$BATS_TEST_TMPDIR/before"
}
