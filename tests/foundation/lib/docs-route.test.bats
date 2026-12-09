#!/usr/bin/env bats
# The registry is the one place a project says which documentation exists and what it covers.
# A parser that silently drops a field turns a declared component into an undeclared one, and
# the run then reports the absence of an obligation instead of the obligation — which is the
# failure this whole mechanism was built to stop.

setup() {
  ROOT="$(cd -- "$(dirname -- "$BATS_TEST_FILENAME")/../../.." && pwd)"
  DR="$ROOT/scripts/docs-route.sh"
  PROJ="$BATS_TEST_TMPDIR/proj"
  mkdir -p "$PROJ"
  printf '## Project settings\n\n[DOCS_MAP] = [DocsMap.md]\n[DOCS_STRICTNESS] = [advisory]\n[DOCS_FRESHNESS] = [on]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
}

map() { cat >"$PROJ/DocsMap.md"; }

pkg() {
  mkdir -p "$PROJ/Packages/$1"
  cat >"$PROJ/Packages/$1/DocsMap.md"
}

paths_block() {
  printf '\n## Paths\n\n- External packages: /Packages/*\n' >>"$PROJ/CLAUDE-spine-toolkit.md"
}

@test "a component is read with its strictness, places and covers" {
  map <<'EOF'
## Ledger

strictness: blocking
places:
  - Documents/Ledger/
covers:
  - Sources/Ledger/**
  - Packages/LedgerCore/**
EOF
  run "$DR" registry "$PROJ"
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf 'Ledger\tblocking\tDocsMap.md')" ] || { echo "$output"; return 1; }
  run "$DR" registry "$PROJ" --paths
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf 'Ledger\tblocking\tDocsMap.md\n\tplaces\tDocuments/Ledger/\n\tcovers\tSources/Ledger/**\n\tcovers\tPackages/LedgerCore/**')" ] || { echo "$output"; return 1; }
}

@test "a component that declares no strictness inherits the block default" {
  # The field's value differs from the code's own fallback on purpose: with both at `advisory`
  # a stub config() that never opened the file would pass this test unchanged.
  printf '## Project settings\n\n[DOCS_MAP] = [DocsMap.md]\n[DOCS_STRICTNESS] = [blocking]\n[DOCS_FRESHNESS] = [on]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  map <<'EOF'
## Ledger

places:
  - Documents/Ledger/
covers:
  - Sources/Ledger/**
EOF
  run "$DR" registry "$PROJ"
  [ "$status" -eq 0 ]
  case "$output" in *"blocking"*) ;; *) echo "$output"; return 1 ;; esac
}

@test "an absent registry is not an error — the mechanism is simply off" {
  run "$DR" registry "$PROJ"
  [ "$status" -eq 0 ]
  [ -z "$(printf '%s' "$output" | tr -d '[:space:]')" ] || { echo "$output"; return 1; }
}

@test "a component that declares genre is a registry error that names it and the line to delete" {
  for g in 'genre: state' 'genre: progress' 'genre:'; do
    printf '## Ledger\n\n%s\nplaces:\n  - Documents/Ledger/\ncovers:\n  - Sources/**\n' "$g" >"$PROJ/DocsMap.md"
    run "$DR" registry "$PROJ"
    [ "$status" -eq 2 ] || { echo "$g: status $status"; return 1; }
    case "$output" in *'component "Ledger" declares genre — delete the line'*) ;; *) echo "$g: $output"; return 1 ;; esac
  done
}

@test "a component that declares fed_by is a registry error" {
  printf '## Ledger\n\nplaces:\n  - Documents/Ledger/\ncovers:\n  - Sources/**\nfed_by: Tasks/*/351-*\n' >"$PROJ/DocsMap.md"
  run "$DR" registry "$PROJ"
  [ "$status" -eq 2 ]
  case "$output" in *'component "Ledger" declares fed_by'*) ;; *) echo "$output"; return 1 ;; esac
  printf '## Ledger\n\nplaces:\n  - Documents/Ledger/\ncovers:\n  - Sources/**\nfed_by:\n  - Tasks/*/351-*\n' >"$PROJ/DocsMap.md"
  run "$DR" registry "$PROJ"
  [ "$status" -eq 2 ]
  case "$output" in *'component "Ledger" declares fed_by'*) ;; *) echo "$output"; return 1 ;; esac
  ! grep -q 'not indented' <<<"$output"
}

@test "a package registry that declares genre is named by its own file" {
  paths_block
  pkg Core <<'EOF'
## CoreDocs

genre: state
places:
  - Docs/
covers:
  - Sources/**
EOF
  run "$DR" registry "$PROJ"
  [ "$status" -eq 2 ]
  case "$output" in *'Packages/Core/DocsMap.md: component "CoreDocs" declares genre'*) ;; *) echo "$output"; return 1 ;; esac
}

@test "a component with no covers is a registry error" {
  map <<'EOF'
## Ledger

places:
  - Documents/Ledger/
EOF
  run "$DR" registry "$PROJ"
  [ "$status" -eq 2 ]
  case "$output" in *"covers"*) ;; *) echo "$output"; return 1 ;; esac
}

@test "a list value that lost its indentation is an error, not a silently dropped field" {
  map <<'EOF'
## Ledger

places:
  - Documents/Ledger/
covers:
  - Sources/Ledger/**
- Packages/LedgerCore/**
EOF
  run "$DR" registry "$PROJ"
  [ "$status" -eq 2 ]
  case "$output" in *"LedgerCore"*"indented"*) ;; *) echo "$output"; return 1 ;; esac
}

@test "a package registry contributes its components with package-relative paths resolved" {
  paths_block
  pkg Core <<'EOF'
## Pricing

places:
  - Documents/Pricing/
covers:
  - Sources/Pricing/**
EOF
  run "$DR" registry "$PROJ"
  [ "$status" -eq 0 ]
  case "$output" in *"Pricing"*"Packages/Core/DocsMap.md"*) ;; *) echo "$output"; return 1 ;; esac
}

@test "a package's own places and covers come back prefixed with the package path" {
  # `source` is prefixed by relpath, not by under(), so the test above cannot see whether the
  # list values inside a package map are prefixed at all. This one can.
  paths_block
  pkg Core <<'EOF'
## Pricing

places:
  - Documents/Pricing/
covers:
  - Sources/Pricing/**
EOF
  run "$DR" registry "$PROJ" --paths
  [ "$status" -eq 0 ]
  case "$output" in *"covers"*"Packages/Core/Sources/Pricing/**"*) ;; *) echo "$output"; return 1 ;; esac
  case "$output" in *"places"*"Packages/Core/Documents/Pricing/"*) ;; *) echo "$output"; return 1 ;; esac
}

@test "one name declared in two registries stops the assembly and names both files" {
  paths_block
  map <<'EOF'
## Pricing

places:
  - Documents/Pricing/
covers:
  - Sources/**
EOF
  pkg Core <<'EOF'
## Pricing

places:
  - Documents/Pricing/
covers:
  - Sources/Pricing/**
EOF
  run "$DR" registry "$PROJ"
  [ "$status" -eq 2 ]
  case "$output" in *"DocsMap.md"*"Packages/Core/DocsMap.md"*) ;; *) echo "$output"; return 1 ;; esac
}

@test "a package without a registry contributes nothing and is not an error" {
  paths_block
  mkdir -p "$PROJ/Packages/Quiet"
  map <<'EOF'
## Ledger

places:
  - Documents/Ledger/
covers:
  - Sources/**
EOF
  run "$DR" registry "$PROJ"
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | grep -c .)" -eq 1 ]
  case "$output" in *Ledger*) ;; *) echo "$output"; return 1 ;; esac
}

task() {
  TASK="$PROJ/Tasks/ACTIVE/042-a-task"
  mkdir -p "$TASK"
  printf '[TASK_TYPE] = [FEATURE]\n' >"$TASK/Task.md"
}

two_components() {
  map <<'EOF'
## Ledger

strictness: blocking
places:
  - Documents/Ledger/
covers:
  - Sources/Ledger/**

EOF
}

@test "a changed path under covers opens a row for that component" {
  task; two_components
  run bash -c "printf 'M\tSources/Ledger/Resolver.txt\n' | '$DR' route '$PROJ' --task-dir '$TASK' --phase 3"
  [ "$status" -eq 0 ]
  grep -q '^| 3 | Ledger | blocking |  |  |$' "$TASK/Docs.md"
}

@test "a path outside every covers opens no row at all" {
  task; two_components
  run bash -c "printf 'M\tSources/Export/Writer.txt\n' | '$DR' route '$PROJ' --task-dir '$TASK' --phase 3"
  [ "$status" -eq 0 ]
  ! grep -q '^| 3 |' "$TASK/Docs.md"
}

@test "a bare path with no status column is read as modified" {
  task; two_components
  run bash -c "printf 'Sources/Ledger/Resolver.txt\n' | '$DR' route '$PROJ' --task-dir '$TASK' --phase 1"
  [ "$status" -eq 0 ]
  grep -q '^| 1 | Ledger |' "$TASK/Docs.md"
}

@test "a rename is routed by its destination path" {
  task; two_components
  run bash -c "printf 'R100\tSources/Export/Old.txt\tSources/Ledger/New.txt\n' | '$DR' route '$PROJ' --task-dir '$TASK' --phase 2"
  [ "$status" -eq 0 ]
  grep -q '^| 2 | Ledger |' "$TASK/Docs.md"
}

@test "routing the same phase twice does not duplicate a row" {
  task; two_components
  printf 'M\tSources/Ledger/Resolver.txt\n' | "$DR" route "$PROJ" --task-dir "$TASK" --phase 3
  printf 'M\tSources/Ledger/Other.txt\n' | "$DR" route "$PROJ" --task-dir "$TASK" --phase 3
  [ "$(grep -c '^| 3 | Ledger |' "$TASK/Docs.md")" -eq 1 ]
}

@test "the same component in a later phase is a new row" {
  task; two_components
  printf 'M\tSources/Ledger/Resolver.txt\n' | "$DR" route "$PROJ" --task-dir "$TASK" --phase 3
  printf 'M\tSources/Ledger/Other.txt\n' | "$DR" route "$PROJ" --task-dir "$TASK" --phase 4
  [ "$(grep -c '| Ledger |' "$TASK/Docs.md")" -eq 2 ]
}

@test "[DOCS] = [off] in Task.md silences routing for that task" {
  task; two_components
  printf '[TASK_TYPE] = [FEATURE]\n[DOCS] = [off]\n' >"$TASK/Task.md"
  run bash -c "printf 'M\tSources/Ledger/Resolver.txt\n' | '$DR' route '$PROJ' --task-dir '$TASK' --phase 3"
  [ "$status" -eq 0 ]
  [ ! -f "$TASK/Docs.md" ]
}

@test "the commented override line in the task template is not a value" {
  task; two_components
  printf '[TASK_TYPE] = [FEATURE]\n# [DOCS] = [off]         # on | off\n' >"$TASK/Task.md"
  run bash -c "printf 'M\tSources/Ledger/Resolver.txt\n' | '$DR' route '$PROJ' --task-dir '$TASK' --phase 3"
  [ "$status" -eq 0 ]
  grep -q '^| 3 | Ledger |' "$TASK/Docs.md"
}

@test "a checkout's diff is re-origined to the project root" {
  run bash -c "printf 'M\tSources/Ledger/Resolver.txt\n' | '$DR' reorigin Packages/Core"
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf 'M\tPackages/Core/Sources/Ledger/Resolver.txt')" ]
}

@test "re-origining carries both path columns of a rename" {
  run bash -c "printf 'R100\tA/Old.txt\tA/New.txt\n' | '$DR' reorigin ../shared"
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf 'R100\t../shared/A/Old.txt\t../shared/A/New.txt')" ]
}

@test "a component named in DOCS_NEW opens a row even though nothing covers it yet" {
  task
  map <<'EOF'
## Ledger

places:
  - Documents/Ledger/
covers:
  - Sources/Ledger/**
EOF
  printf '[TASK_TYPE] = [FEATURE]\n[DOCS_NEW] = [StockLevel]\n' >"$TASK/Task.md"
  run bash -c "printf 'M\tSources/Export/Writer.txt\n' | '$DR' route '$PROJ' --task-dir '$TASK' --phase 3"
  [ "$status" -eq 0 ]
  grep -q '^| 3 | StockLevel | .* |  |  |$' "$TASK/Docs.md"
}

@test "a DOCS_NEW item with a genre suffix is refused" {
  task
  map <<'EOF'
## Ledger

places:
  - Documents/Ledger/
covers:
  - Sources/Ledger/**
EOF
  for item in 'StockLevel:state' 'StockLevel:progress' 'StockLevel:'; do
    printf '[TASK_TYPE] = [FEATURE]\n[DOCS_NEW] = [%s]\n' "$item" >"$TASK/Task.md"
    run bash -c "printf 'M\tSources/Ledger/Resolver.txt\n' | '$DR' route '$PROJ' --task-dir '$TASK' --phase 3"
    [ "$status" -eq 2 ] || { echo "$item: status $status"; return 1; }
    case "$output" in *"[DOCS_NEW] item \"$item\" carries a genre"*) ;; *) echo "$item: $output"; return 1 ;; esac
    [ ! -f "$TASK/Docs.md" ] || { echo "$item: Docs.md written"; return 1; }
  done
}

@test "a Docs.md with a Genre column is refused, not misread" {
  task; two_components
  printf '# Docs\n\n| Phase | Component | Genre | Strictness | Verdict | Note |\n|---|---|---|---|---|---|\n| 3 | Ledger | state | blocking |  |  |\n' >"$TASK/Docs.md"
  cp "$TASK/Docs.md" "$BATS_TEST_TMPDIR/docs-before"
  run bash -c "printf 'M\tSources/Ledger/Resolver.txt\n' | '$DR' check '$PROJ' --task-dir '$TASK' --phase 3"
  [ "$status" -eq 2 ]
  case "$output" in *"written with a Genre column by an older toolkit"*) ;; *) echo "$output"; return 1 ;; esac
  run bash -c "printf 'M\tSources/Ledger/Resolver.txt\n' | '$DR' route '$PROJ' --task-dir '$TASK' --phase 3"
  [ "$status" -eq 2 ]
  case "$output" in *"written with a Genre column by an older toolkit"*) ;; *) echo "$output"; return 1 ;; esac
  diff "$BATS_TEST_TMPDIR/docs-before" "$TASK/Docs.md"
}

routed() {
  printf 'M\tSources/Ledger/Resolver.txt\n' | "$DR" route "$PROJ" --task-dir "$TASK" --phase 3
}

verdict() {
  python3 - "$TASK/Docs.md" "$1" "$2" <<'EOF'
import re, sys
p, v, n = sys.argv[1], sys.argv[2], sys.argv[3]
t = open(p, encoding='utf-8').read()
t = re.sub(r'^\| 3 \| Ledger \| (\S+) \|  \|  \|$',
           lambda m: '| 3 | Ledger | %s | %s | %s |' % (m.group(1), v, n),
           t, flags=re.M)
open(p, 'w', encoding='utf-8').write(t)
EOF
}

@test "an unanswered question on a blocking component fails the check" {
  task; two_components; routed
  run bash -c "printf 'M\tSources/Ledger/Resolver.txt\n' | '$DR' check '$PROJ' --task-dir '$TASK' --phase 3"
  [ "$status" -eq 1 ]
  case "$output" in *"Ledger"*) ;; *) echo "$output"; return 1 ;; esac
}

@test "N/A with a reason closes the question" {
  task; two_components; routed
  verdict "N/A" "behaviour unchanged, refactor under tests"
  run bash -c "printf 'M\tSources/Ledger/Resolver.txt\n' | '$DR' check '$PROJ' --task-dir '$TASK' --phase 3"
  [ "$status" -eq 0 ]
}

@test "the registry, not the routed row, is the authority on strictness" {
  task; two_components; routed
  # Raise the lever after the row was written, the way a project would mid-task.
  python3 - "$TASK/Docs.md" <<'EOF'
import re, sys
p = sys.argv[1]
t = open(p, encoding='utf-8').read()
open(p, 'w', encoding='utf-8').write(t.replace('| Ledger | blocking |', '| Ledger | advisory |'))
EOF
  run bash -c "printf 'M\tSources/Ledger/Resolver.txt\n' | '$DR' check '$PROJ' --task-dir '$TASK' --phase 3"
  [ "$status" -eq 1 ]
}

@test "N/A with no reason does not close it" {
  task; two_components; routed
  verdict "N/A" ""
  run bash -c "printf 'M\tSources/Ledger/Resolver.txt\n' | '$DR' check '$PROJ' --task-dir '$TASK' --phase 3"
  [ "$status" -eq 1 ]
  case "$output" in *reason*) ;; *) echo "$output"; return 1 ;; esac
}

@test "Pending is an open question, not an answer" {
  task; two_components; routed
  verdict "Pending" "next phase"
  run bash -c "printf 'M\tSources/Ledger/Resolver.txt\n' | '$DR' check '$PROJ' --task-dir '$TASK' --phase 3"
  [ "$status" -eq 1 ]
}

@test "Applicable without a touched file under places does not close it" {
  task; two_components; routed
  verdict "Applicable" "wrote the resolution rule"
  run bash -c "printf 'M\tSources/Ledger/Resolver.txt\n' | '$DR' check '$PROJ' --task-dir '$TASK' --phase 3"
  [ "$status" -eq 1 ]
  case "$output" in *"Documents/Ledger/"*) ;; *) echo "$output"; return 1 ;; esac
}

@test "Applicable with a file under places changed in the same range closes it" {
  task; two_components; routed
  verdict "Applicable" "wrote the resolution rule"
  run bash -c "printf 'M\tSources/Ledger/Resolver.txt\nM\tDocuments/Ledger/Resolution.md\n' | '$DR' check '$PROJ' --task-dir '$TASK' --phase 3"
  [ "$status" -eq 0 ]
}

@test "an advisory component reports the same gap and does not fail" {
  task
  map <<'EOF'
## Ledger

strictness: advisory
places:
  - Documents/Ledger/
covers:
  - Sources/Ledger/**
EOF
  routed
  run bash -c "printf 'M\tSources/Ledger/Resolver.txt\n' | '$DR' check '$PROJ' --task-dir '$TASK' --phase 3"
  [ "$status" -eq 0 ]
  case "$output" in *"Ledger"*) ;; *) echo "$output"; return 1 ;; esac
}

@test "a blocking component whose places cannot be written degrades to advisory, out loud" {
  task
  map <<'EOF'
## Ledger

strictness: blocking
places:
  - ../elsewhere/Documents/Ledger/
covers:
  - Sources/Ledger/**
EOF
  routed
  run bash -c "printf 'M\tSources/Ledger/Resolver.txt\n' | '$DR' check '$PROJ' --task-dir '$TASK' --phase 3"
  [ "$status" -eq 0 ]
  case "$output" in *degrad*) ;; *) echo "$output"; return 1 ;; esac
}

@test "a lite project does not lower strictness" {
  task; two_components; routed
  printf '## Project settings\n\n[DOCS_MAP] = [DocsMap.md]\n\n## Task defaults\n\n[SCALE] = [lite]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  run bash -c "printf 'M\tSources/Ledger/Resolver.txt\n' | '$DR' check '$PROJ' --task-dir '$TASK' --phase 3"
  [ "$status" -eq 1 ]
}

@test "check without Docs.md is clean — nothing was routed, nothing is owed" {
  task; two_components
  run bash -c "printf 'M\tSources/Export/Writer.txt\n' | '$DR' check '$PROJ' --task-dir '$TASK' --phase 3"
  [ "$status" -eq 0 ]
}

@test "a pipe inside a note does not hide an open question" {
  task; two_components; routed
  verdict "Pending" "choosing X|Y next phase"
  run bash -c "printf 'M\tSources/Ledger/Resolver.txt\n' | '$DR' check '$PROJ' --task-dir '$TASK' --phase 3"
  [ "$status" -eq 1 ]
}

@test "an unrecognised verdict is an open question, not a closed one" {
  task; two_components; routed
  verdict "Aplicable" "a typo"
  run bash -c "printf 'M\tSources/Ledger/Resolver.txt\n' | '$DR' check '$PROJ' --task-dir '$TASK' --phase 3"
  [ "$status" -eq 1 ]
  case "$output" in *"Aplicable"*) ;; *) echo "$output"; return 1 ;; esac
}

@test "a row that does not parse is refused, not skipped" {
  task; two_components; routed
  printf '| 3 | Ledger |\n' >>"$TASK/Docs.md"
  run bash -c "printf 'M\tSources/Ledger/Resolver.txt\n' | '$DR' check '$PROJ' --task-dir '$TASK' --phase 3"
  [ "$status" -eq 2 ]
  case "$output" in *"malformed row, expected five columns"*) ;; *) echo "$output"; return 1 ;; esac
}

@test "a component whose strictness is off is never asked" {
  task
  map <<'EOF'
## Ledger

strictness: off
places:
  - Documents/Ledger/
covers:
  - Sources/Ledger/**
EOF
  routed
  run bash -c "printf 'M\tSources/Ledger/Resolver.txt\n' | '$DR' check '$PROJ' --task-dir '$TASK' --phase 3"
  [ "$status" -eq 0 ]
  [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "a component whose covers share no repository with its places is reported" {
  mkdir -p "$PROJ/.git" "$PROJ/Packages/Core/.git" "$PROJ/Documents/BarcodeScanner"
  printf '\n## Paths\n\n- External packages: /Packages/*\n' >>"$PROJ/CLAUDE-spine-toolkit.md"
  map <<'EOF'
## BarcodeScanner

places:
  - Documents/BarcodeScanner/
covers:
  - Packages/Core/Sources/Barcode/**
EOF
  run bash -c "'$DR' audit '$PROJ' </dev/null"
  [ "$status" -eq 0 ]
  case "$output" in *"BarcodeScanner"*) ;; *) echo "$output"; return 1 ;; esac
}

@test "a checkout whose .git is a file is still a repository" {
  # A submodule and a worktree checkout both carry .git as a file, and this mechanism exists for
  # trees holding several checkouts at once.
  mkdir -p "$PROJ/.git" "$PROJ/Packages/Core" "$PROJ/Documents/Barcode"
  printf 'gitdir: ../../.git/modules/Core\n' >"$PROJ/Packages/Core/.git"
  map <<'EOF'
## BarcodeScanner

places:
  - Documents/Barcode/
covers:
  - Packages/Core/Sources/Barcode/**
EOF
  run bash -c "'$DR' audit '$PROJ' </dev/null"
  [ "$status" -eq 0 ]
  case "$output" in *"BarcodeScanner"*"Packages/Core"*) ;; *) echo "$output"; return 1 ;; esac
}

@test "a component living with its coverage is not reported" {
  mkdir -p "$PROJ/.git" "$PROJ/Documents/Ledger"
  map <<'EOF'
## Ledger

places:
  - Documents/Ledger/
covers:
  - Sources/Ledger/**
EOF
  run bash -c "'$DR' audit '$PROJ' </dev/null"
  [ "$status" -eq 0 ]
  ! grep -q 'Ledger' <<<"$output"
}

@test "a wildcard-led covers pattern is unresolvable, not a claim about the project root" {
  mkdir -p "$PROJ/.git" "$PROJ/Packages/Core/.git" "$PROJ/Packages/Core/Documents/Barcode"
  map <<'EOF'
## BarcodeScanner

places:
  - Packages/Core/Documents/Barcode/
covers:
  - **/Barcode/**
EOF
  run bash -c "'$DR' audit '$PROJ' </dev/null"
  [ "$status" -eq 0 ]
  ! grep -q 'BarcodeScanner' <<<"$output"
}

@test "new files outside every covers are named as a candidate component" {
  mkdir -p "$PROJ/.git"
  map <<'EOF'
## Ledger

places:
  - Documents/Ledger/
covers:
  - Sources/Ledger/**
EOF
  run bash -c "printf 'A\tSources/Stock/Graph.txt\n' | '$DR' audit '$PROJ'"
  [ "$status" -eq 0 ]
  case "$output" in *"Sources/Stock/Graph.txt"*) ;; *) echo "$output"; return 1 ;; esac
}

@test "a file created under a component's places is not a candidate for a new component" {
  mkdir -p "$PROJ/.git"
  map <<'EOF'
## Ledger

places:
  - Documents/Ledger/
covers:
  - Sources/Ledger/**
EOF
  run bash -c "printf 'A\tDocuments/Ledger/PerfBaseline.md\nA\tSources/Stock/Graph.txt\n' | '$DR' audit '$PROJ'"
  [ "$status" -eq 0 ]
  case "$output" in *PerfBaseline.md*) echo "$output"; return 1 ;; esac
  case "$output" in *"Sources/Stock/Graph.txt"*) ;; *) echo "$output"; return 1 ;; esac
}

@test "a modified file outside every covers is not reported — coverage is knowingly partial" {
  mkdir -p "$PROJ/.git"
  map <<'EOF'
## Ledger

places:
  - Documents/Ledger/
covers:
  - Sources/Ledger/**
EOF
  run bash -c "printf 'M\tSources/Export/Writer.txt\n' | '$DR' audit '$PROJ'"
  [ "$status" -eq 0 ]
  ! grep -q 'Writer.txt' <<<"$output"
}

step() {
  d="$PROJ/Tasks/$1/$2"
  mkdir -p "$d"
  printf '**Date:** %s\n# %s\n' "$3" "$2" >"$d/Task.md"
}

@test "a project lever of off silences routing" {
  task; two_components
  printf '## Project settings\n\n[DOCS_MAP] = [DocsMap.md]\n[DOCS_STRICTNESS] = [blocking]\n\n## Task defaults\n\n[DOCS] = [off]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  run bash -c "printf 'M\tSources/Ledger/Resolver.txt\n' | '$DR' route '$PROJ' --task-dir '$TASK' --phase 3"
  [ "$status" -eq 0 ]
  [ -z "$output" ] || { echo "$output"; return 1; }
  [ ! -f "$TASK/Docs.md" ]
}

@test "a project lever of off silences the lever itself" {
  task; two_components; routed
  printf '## Project settings\n\n[DOCS_MAP] = [DocsMap.md]\n[DOCS_STRICTNESS] = [blocking]\n\n## Task defaults\n\n[DOCS] = [off]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  run bash -c "printf 'M\tSources/Ledger/Resolver.txt\n' | '$DR' check '$PROJ' --task-dir '$TASK' --phase 3"
  [ "$status" -eq 0 ]
  [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "a project lever of off silences audit but not registry" {
  mkdir -p "$PROJ/.git" "$PROJ/Packages/Core/.git" "$PROJ/Documents/Barcode"
  printf '## Project settings\n\n[DOCS_MAP] = [DocsMap.md]\n\n## Task defaults\n\n[DOCS] = [off]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  printf '`Packages/Gone.swift`\n' >"$PROJ/Documents/Barcode/x.md"
  map <<'EOF'
## BarcodeScanner

places:
  - Documents/Barcode/
covers:
  - Packages/Core/Sources/Barcode/**
EOF
  run bash -c "'$DR' audit '$PROJ' </dev/null"
  [ "$status" -eq 0 ]
  [ -z "$output" ] || { echo "$output"; return 1; }
  # registry is what a person runs to inspect what they suspended, and it still answers.
  run "$DR" registry "$PROJ"
  [ "$status" -eq 0 ]
  case "$output" in *BarcodeScanner*) ;; *) echo "$output"; return 1 ;; esac
}

@test "a task that says on overrides a suspended project" {
  task; two_components
  printf '## Project settings\n\n[DOCS_MAP] = [DocsMap.md]\n[DOCS_STRICTNESS] = [blocking]\n\n## Task defaults\n\n[DOCS] = [off]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  printf '[TASK_TYPE] = [FEATURE]\n[DOCS] = [on]\n' >"$TASK/Task.md"
  run bash -c "printf 'M\tSources/Ledger/Resolver.txt\n' | '$DR' route '$PROJ' --task-dir '$TASK' --phase 3"
  [ "$status" -eq 0 ]
  grep -q '^| 3 | Ledger |' "$TASK/Docs.md"
}

@test "a component whose strictness is off is recorded but not asked" {
  task
  map <<'EOF'
## Ledger

strictness: off
places:
  - Documents/Ledger/
covers:
  - Sources/Ledger/**
EOF
  run bash -c "printf 'M\tSources/Ledger/Resolver.txt\n' | '$DR' route '$PROJ' --task-dir '$TASK' --phase 3"
  [ "$status" -eq 0 ]
  grep -q '^| 3 | Ledger |' "$TASK/Docs.md"
  case "$output" in *"not asked"*) ;; *) echo "$output"; return 1 ;; esac
  case "$output" in *"alter what the component asserts"*) echo "still asked: $output"; return 1 ;; *) ;; esac
}

@test "a suspended project stays quiet even when its registry is malformed" {
  # The guard has to run before the registry is read. If it did not, a suspended project would
  # die with exit 2 on a bad registry — louder than an unsuspended one, which is backwards.
  printf '## Project settings\n\n[DOCS_MAP] = [DocsMap.md]\n\n## Task defaults\n\n[DOCS] = [off]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  map <<'EOF'
## Broken

genre: prose
places:
  - Documents/B/
covers:
  - Sources/**
EOF
  run bash -c "'$DR' audit '$PROJ' </dev/null"
  [ "$status" -eq 0 ]
  [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "state answers off when nothing is declared" {
  task
  run "$DR" state "$PROJ" --task-dir "$TASK"
  [ "$status" -eq 0 ]
  [ "$output" = "off" ]
}

@test "state answers on when a component is declared" {
  task; two_components
  run "$DR" state "$PROJ" --task-dir "$TASK"
  [ "$status" -eq 0 ]
  [ "$output" = "on" ]
}

@test "state answers on for a package-only registry" {
  task; paths_block
  pkg Core <<'EOF'
## Pricing

places:
  - Documents/Pricing/
covers:
  - Sources/Pricing/**
EOF
  run "$DR" state "$PROJ" --task-dir "$TASK"
  [ "$status" -eq 0 ]
  [ "$output" = "on" ]
}

@test "state follows the levers in both directions" {
  task; two_components
  printf '## Project settings\n\n[DOCS_MAP] = [DocsMap.md]\n[DOCS_STRICTNESS] = [blocking]\n\n## Task defaults\n\n[DOCS] = [off]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  run "$DR" state "$PROJ" --task-dir "$TASK"
  [ "$output" = "off" ]
  printf '[TASK_TYPE] = [FEATURE]\n[DOCS] = [on]\n' >"$TASK/Task.md"
  run "$DR" state "$PROJ" --task-dir "$TASK"
  [ "$output" = "on" ]
}

@test "state answers on for a malformed registry, so the run meets the error by name" {
  task
  map <<'EOF'
## Broken

genre: prose
places:
  - Documents/B/
covers:
  - Sources/**
EOF
  run "$DR" state "$PROJ" --task-dir "$TASK"
  [ "$status" -eq 0 ]
  [ "$output" = "on" ]
}

@test "state fails loud on a resolver failure, and never turns a suspended project back on" {
  printf '## Project settings\n\n[DOCS_MAP] = [DocsMap.md]\n[DOCS_STRICTNESS] = [blocking]\n\n## Task defaults\n\n[DOCS] = [off]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  run "$DR" state "$PROJ" --task-dir "$PROJ/Tasks/ACTIVE/does-not-exist"
  [ "$status" -eq 2 ]
  [ "$output" != "on" ] || { echo "a failed resolver call flipped off to on"; return 1; }
  [ "$output" != "off" ] || { echo "a failed resolver call defaulted to off, silently"; return 1; }
  case "$output" in *"resolve-settings.sh failed"*) ;; *) echo "$output"; return 1 ;; esac
}

# Copies the router next to a stub resolve-settings.sh, so a resolver failure can be forced
# without touching the real script: ${BASH_SOURCE[0]} makes the router look for its resolver
# beside itself, and for the task model in lib/ beside that.
broken_resolver() {
  cp "$DR" "$BATS_TEST_TMPDIR/dr.sh"
  ln -s "$ROOT/scripts/lib" "$BATS_TEST_TMPDIR/lib"
  printf '#!/usr/bin/env bash\necho "boom: resolver exploded" >&2\nexit 2\n' >"$BATS_TEST_TMPDIR/resolve-settings.sh"
  chmod +x "$BATS_TEST_TMPDIR/resolve-settings.sh"
}

@test "a resolver failure is an error, not a default: registry stops at exit 2" {
  broken_resolver
  map <<'EOF'
## Ledger

places:
  - Documents/Ledger/
covers:
  - Sources/Ledger/**
EOF
  run "$BATS_TEST_TMPDIR/dr.sh" registry "$PROJ"
  [ "$status" -eq 2 ]
  case "$output" in *"boom: resolver exploded"*) ;; *) echo "$output"; return 1 ;; esac
}

@test "package_roots treats a failed raw the same way — an error, not an empty package list" {
  broken_resolver
  paths_block
  pkg Core <<'EOF'
## Pricing

places:
  - Documents/Pricing/
covers:
  - Sources/Pricing/**
EOF
  run "$BATS_TEST_TMPDIR/dr.sh" registry "$PROJ"
  [ "$status" -eq 2 ]
  case "$output" in *"Pricing"*) echo "silently dropped the package registry instead of failing: $output"; return 1 ;; *) ;; esac
}

@test "a resolver warning shared across route's several resolver calls is printed once" {
  task; two_components
  printf '## Project settings\n\n[DOCS_MAP] = [DocsMap.md]\n[DOCS_STRICTNESS] = [strict]\n[DOCS_FRESHNESS] = [on]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  run bash -c "printf 'M\tSources/Ledger/Resolver.txt\n' | '$DR' route '$PROJ' --task-dir '$TASK' --phase 3"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  n="$(printf '%s\n' "$output" | grep -c "strict' not recognized")"
  [ "$n" -eq 1 ] || { echo "printed $n time(s): $output"; return 1; }
}

@test "the router forwards only the resolver lines about the fields it asked for" {
  # Every caller shares one resolver, so an unfiltered forward reports a tuning typo as a
  # documentation problem — and again, differently labelled, from the next caller.
  task; two_components
  printf '## Project settings\n\n[DOCS_MAP] = [DocsMap.md]\n[DOCS_STRICTNESS] = [strict]\n\n## Task defaults\n\n[MODELS] = [architect: gpt]\n' \
    >"$PROJ/CLAUDE-spine-toolkit.md"
  run bash -c "printf 'M\tSources/Ledger/Resolver.txt\n' | '$DR' route '$PROJ' --task-dir '$TASK' --phase 3"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  case "$output" in *"strict' not recognized"*) ;; *) echo "dropped its own field: $output"; return 1 ;; esac
  case "$output" in *"architect: gpt"*) echo "forwarded another field's line: $output"; return 1 ;; *) ;; esac
}

@test "an epic's [DOCS] = [off] reaches its .step/ children, same as every other field's chain" {
  EPIC="$PROJ/Tasks/ACTIVE/060-an-epic"
  STEP="$EPIC/1-first.step"
  mkdir -p "$STEP"
  printf '[TASK_TYPE] = [EPIC]\n[DOCS] = [off]\n' >"$EPIC/Task.md"
  printf '[TASK_TYPE] = [FEATURE]\n' >"$STEP/Task.md"
  run "$DR" state "$PROJ" --task-dir "$STEP"
  [ "$status" -eq 0 ]
  [ "$output" = "off" ] || { echo "$output"; return 1; }
}

@test "the skill names artifact-reader and holds the Note rule for an Applicable row and an N/A row" {
  s="$(tr '\n' ' ' <"$ROOT/skills/docs-route/SKILL.md" | tr -s ' ')"
  for token in '`artifact-reader`' 'The `Note` of an **Applicable** row is one sentence' 'what changed in the document' 'names the file' \
               'An **N/A** reason stays one line' 'meaning first, the identifier in brackets'; do
    grep -qF -- "$token" <<<"$s" || { echo "docs-route skill lacks: $token"; return 1; }
  done
}


@test "audit reports a broken path in a places document and exits 0" {
  mkdir -p "$PROJ/Documents/Ledger" "$PROJ/Sources"
  printf '# Ledger\n\nSee `Sources/Gone.swift`.\n' >"$PROJ/Documents/Ledger/Overview.md"
  map <<'EOF2'
## Ledger

places:
  - Documents/Ledger/
covers:
  - Sources/Ledger/**
EOF2
  run bash -c "'$DR' audit '$PROJ' </dev/null"
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -qxF 'Documents/Ledger/Overview.md:3: broken-path: Sources/Gone.swift' || { echo "$output"; return 1; }
}

@test "audit checks a places entry that is a single file" {
  mkdir -p "$PROJ/Documents" "$PROJ/Sources"
  printf '`Sources/Gone.swift`\n' >"$PROJ/Documents/Guide.md"
  map <<'EOF2'
## Guide

places:
  - Documents/Guide.md
covers:
  - Sources/**
EOF2
  run bash -c "'$DR' audit '$PROJ' </dev/null"
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -qxF 'Documents/Guide.md:1: broken-path: Sources/Gone.swift' || { echo "$output"; return 1; }
}

@test "audit checks a package's places" {
  paths_block
  mkdir -p "$PROJ/Sources" "$PROJ/Packages/Core/Docs"
  printf '\n`Sources/Gone.swift`\n' >"$PROJ/Packages/Core/Docs/a.md"
  pkg Core <<'EOF2'
## Core

places:
  - Docs/
covers:
  - Sources/**
EOF2
  run bash -c "'$DR' audit '$PROJ' </dev/null"
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -qxF 'Packages/Core/Docs/a.md:2: broken-path: Sources/Gone.swift' || { echo "$output"; return 1; }
}

@test "audit is silent about a places folder that does not exist" {
  mkdir -p "$PROJ/Sources"
  map <<'EOF2'
## Ghost

places:
  - Documents/Ghost/
covers:
  - Sources/**
EOF2
  run bash -c "'$DR' audit '$PROJ' </dev/null"
  [ "$status" -eq 0 ]
  case "$output" in *broken-path*|*Traceback*) echo "$output"; return 1 ;; esac
}

@test "audit reads a places document that is not UTF-8" {
  mkdir -p "$PROJ/Documents" "$PROJ/Sources"
  printf 'bad \xff byte\n`Sources/Gone.swift`\n' >"$PROJ/Documents/Guide.md"
  map <<'EOF2'
## Guide

places:
  - Documents/Guide.md
covers:
  - Sources/**
EOF2
  run bash -c "'$DR' audit '$PROJ' </dev/null"
  [ "$status" -eq 0 ]
  case "$output" in *Traceback*) echo "$output"; return 1 ;; esac
  printf '%s\n' "$output" | grep -qxF 'Documents/Guide.md:2: broken-path: Sources/Gone.swift' || { echo "$output"; return 1; }
}

@test "audit resolves a package document's paths from the package too" {
  paths_block
  mkdir -p "$PROJ/Sources" "$PROJ/Packages/Core/Docs" "$PROJ/Packages/Core/Sources/Core"
  : >"$PROJ/Packages/Core/Sources/Core/X.txt"
  printf 'Entry: `Sources/Core/X.txt`\n' >"$PROJ/Packages/Core/Docs/a.md"
  pkg Core <<'EOF2'
## Core

places:
  - Docs/
covers:
  - Sources/**
EOF2
  run bash -c "'$DR' audit '$PROJ' </dev/null"
  [ "$status" -eq 0 ]
  case "$output" in *broken-path*) echo "$output"; return 1 ;; esac
}

@test "audit looks for a Not paths prefix in the package root too" {
  paths_block
  printf -- '- Not paths: lib/*/*\n' >>"$PROJ/CLAUDE-spine-toolkit.md"
  mkdir -p "$PROJ/Packages/Core/Docs" "$PROJ/Packages/Core/lib/src"
  printf '`lib/src/Nope.kt` and `lib/users/list`\n' >"$PROJ/Packages/Core/Docs/a.md"
  pkg Core <<'EOF2'
## Core

places:
  - Docs/
covers:
  - lib/**
EOF2
  run bash -c "'$DR' audit '$PROJ' </dev/null"
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -qxF 'Packages/Core/Docs/a.md:1: broken-path: lib/src/Nope.kt' || { echo "$output"; return 1; }
  case "$output" in *lib/users/list*) echo "$output"; return 1 ;; esac
}

# ---- declared links: the registry reads through `- Link: /<path> -> <target>` of ## Paths

linked() {
  # $1 = the Link line; the target folder sits beside the project, as a docs checkout does.
  mkdir -p "$BATS_TEST_TMPDIR/x-docs/notes"
  printf '\n## Paths\n\n%s\n' "$1" >>"$PROJ/CLAUDE-spine-toolkit.md"
}

notes_component() {
  map <<'EOF2'
## Notes

strictness: blocking
places:
  - Docs/notes/
covers:
  - Sources/Notes/**
EOF2
}

@test "registry: a place under a missing declared link stops with the command" {
  linked '- Link: /Docs -> ../x-docs'
  notes_component
  run "$DR" registry "$PROJ"
  [ "$status" -eq 2 ]
  case "$output" in *'ln -s'*) ;; *) echo "$output"; return 1 ;; esac
  case "$output" in *Docs*) ;; *) echo "$output"; return 1 ;; esac
}

@test "registry: with the link in place the component is listed" {
  linked '- Link: /Docs -> ../x-docs'
  ln -s ../x-docs "$PROJ/Docs"
  notes_component
  run "$DR" registry "$PROJ"
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf 'Notes\tblocking\tDocsMap.md')" ] || { echo "$output"; return 1; }
}

@test "registry: an undeclared place that does not exist is listed, not refused" {
  linked '- Link: /Docs -> ../x-docs'
  ln -s ../x-docs "$PROJ/Docs"
  map <<'EOF2'
## Guide

places:
  - Guides/Missing/
covers:
  - Sources/**
EOF2
  run "$DR" registry "$PROJ"
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf 'Guide\tadvisory\tDocsMap.md')" ] || { echo "$output"; return 1; }
}

@test "every command but state exits 2 with the link message for a missing declared link" {
  linked '- Link: /Docs -> ../x-docs'
  notes_component
  task
  for c in registry audit; do
    run bash -c "'$DR' $c '$PROJ' </dev/null"
    [ "$status" -eq 2 ] || { echo "$c: $status $output"; return 1; }
    case "$output" in *'ln -s'*) ;; *) echo "$c: $output"; return 1 ;; esac
  done
  for c in route check; do
    run bash -c "printf 'M\tSources/Notes/a.txt\n' | '$DR' $c '$PROJ' --task-dir '$TASK' --phase 1"
    [ "$status" -eq 2 ] || { echo "$c: $status $output"; return 1; }
    case "$output" in *'ln -s'*) ;; *) echo "$c: $output"; return 1 ;; esac
  done
}

@test "state: a DocsMap.md declared as a link and missing answers on, and registry names the link" {
  mkdir -p "$BATS_TEST_TMPDIR/x-docs"
  : >"$BATS_TEST_TMPDIR/x-docs/DocsMap.md"
  linked '- Link: /DocsMap.md -> ../x-docs/DocsMap.md'
  run "$DR" state "$PROJ"
  [ "$status" -eq 0 ]
  [ "$output" = "on" ] || { echo "$output"; return 1; }
  run "$DR" registry "$PROJ"
  [ "$status" -eq 2 ]
  case "$output" in *'ln -s'*) ;; *) echo "$output"; return 1 ;; esac
}

@test "check: a change written by the real path counts for a place written through the link" {
  linked '- Link: /Docs -> ../x-docs'
  ln -s ../x-docs "$PROJ/Docs"
  notes_component
  task
  printf 'M\tSources/Notes/a.txt\n' | "$DR" route "$PROJ" --task-dir "$TASK" --phase 1 >/dev/null
  python3 - "$TASK/Docs.md" <<'EOF2'
import re, sys
p = sys.argv[1]
t = open(p, encoding='utf-8').read()
t = re.sub(r'^\| 1 \| Notes \| (\S+) \|  \|  \|$', r'| 1 | Notes | \1 | Applicable | edited |', t, flags=re.M)
open(p, 'w', encoding='utf-8').write(t)
EOF2
  run bash -c "printf 'M\t../x-docs/notes/a.md\n' | '$DR' check '$PROJ' --task-dir '$TASK' --phase 1"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  case "$output" in *Applicable*) echo "$output"; return 1 ;; esac
}

@test "registry --paths: the real path and the path through the link are one place" {
  linked '- Link: /Docs -> ../x-docs'
  ln -s ../x-docs "$PROJ/Docs"
  map <<'EOF2'
## Notes

places:
  - Docs/notes/
  - ../x-docs/notes/
covers:
  - Sources/Notes/**
EOF2
  run "$DR" registry "$PROJ" --paths
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | grep -c 'places')" -eq 1 ] || { echo "$output"; return 1; }
  printf '%s\n' "$output" | grep -qF "$(printf 'places\tDocs/notes/')" || { echo "$output"; return 1; }
}

@test "route: a cover written by the real target path matches a change set in either spelling" {
  linked '- Link: /Docs -> ../x-docs'
  ln -s ../x-docs "$PROJ/Docs"
  map <<'EOF2'
## Api

places:
  - Docs/api/
covers:
  - ../x-docs/api/**
EOF2
  task
  run bash -c "printf 'M\tDocs/api/a.md\n' | '$DR' route '$PROJ' --task-dir '$TASK' --phase 1"
  [ "$status" -eq 0 ]
  case "$output" in *Api*) ;; *) echo "$output"; return 1 ;; esac
  run bash -c "printf 'M\t../x-docs/api/a.md\n' | '$DR' route '$PROJ' --task-dir '$TASK' --phase 2"
  [ "$status" -eq 0 ]
  case "$output" in *Api*) ;; *) echo "$output"; return 1 ;; esac
}

@test "check: a blocking place through a declared link to a writable folder outside the project is not degraded" {
  linked '- Link: /Docs -> ../x-docs'
  ln -s ../x-docs "$PROJ/Docs"
  map <<'EOF2'
## Notes

strictness: blocking
places:
  - ../x-docs/notes/
covers:
  - Sources/Notes/**
EOF2
  task
  printf 'M\tSources/Notes/a.txt\n' | "$DR" route "$PROJ" --task-dir "$TASK" --phase 1 >/dev/null
  run bash -c "printf 'M\tSources/Notes/a.txt\n' | '$DR' check '$PROJ' --task-dir '$TASK' --phase 1"
  case "$output" in *degrad*) echo "$output"; return 1 ;; esac
  case "$output" in *'(blocking)'*) ;; *) echo "$output"; return 1 ;; esac
  [ "$status" -eq 1 ]
}

@test "check: the same place with no Link line is degraded as before" {
  mkdir -p "$BATS_TEST_TMPDIR/x-docs/notes"
  map <<'EOF2'
## Notes

strictness: blocking
places:
  - ../x-docs/notes/
covers:
  - Sources/Notes/**
EOF2
  task
  printf 'M\tSources/Notes/a.txt\n' | "$DR" route "$PROJ" --task-dir "$TASK" --phase 1 >/dev/null
  run bash -c "printf 'M\tSources/Notes/a.txt\n' | '$DR' check '$PROJ' --task-dir '$TASK' --phase 1"
  [ "$status" -eq 0 ]
  case "$output" in *degrad*) ;; *) echo "$output"; return 1 ;; esac
}

@test "check: a link to a read-only folder degrades the blocking component" {
  linked '- Link: /Docs -> ../x-docs'
  ln -s ../x-docs "$PROJ/Docs"
  notes_component
  task
  printf 'M\tSources/Notes/a.txt\n' | "$DR" route "$PROJ" --task-dir "$TASK" --phase 1 >/dev/null
  chmod a-w "$BATS_TEST_TMPDIR/x-docs" "$BATS_TEST_TMPDIR/x-docs/notes"
  run bash -c "printf 'M\tSources/Notes/a.txt\n' | '$DR' check '$PROJ' --task-dir '$TASK' --phase 1"
  chmod u+w "$BATS_TEST_TMPDIR/x-docs" "$BATS_TEST_TMPDIR/x-docs/notes"
  if [ "$(id -u)" -ne 0 ]; then
    case "$output" in *degrad*) ;; *) echo "$output"; return 1 ;; esac
  fi
}
