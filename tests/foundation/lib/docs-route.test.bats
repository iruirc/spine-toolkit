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

@test "a state component is read with its genre, strictness, places and covers" {
  map <<'EOF'
## Ledger

genre: state
strictness: blocking
places:
  - Documents/Ledger/
covers:
  - Sources/Ledger/**
  - Packages/LedgerCore/**
EOF
  run "$DR" registry "$PROJ"
  [ "$status" -eq 0 ]
  case "$output" in *"Ledger"*"state"*"blocking"*) ;; *) echo "$output"; return 1 ;; esac
}

@test "a component that declares no strictness inherits the block default" {
  # The field's value differs from the code's own fallback on purpose: with both at `advisory`
  # a stub config() that never opened the file would pass this test unchanged.
  printf '## Project settings\n\n[DOCS_MAP] = [DocsMap.md]\n[DOCS_STRICTNESS] = [blocking]\n[DOCS_FRESHNESS] = [on]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  map <<'EOF'
## Ledger

genre: state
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

@test "an unknown genre is a registry error, not a silently skipped component" {
  map <<'EOF'
## Ledger

genre: prose
places:
  - Documents/Ledger/
covers:
  - Sources/**
EOF
  run "$DR" registry "$PROJ"
  [ "$status" -eq 2 ]
  case "$output" in *"prose"*) ;; *) echo "$output"; return 1 ;; esac
}

@test "a state component with no covers is a registry error" {
  map <<'EOF'
## Ledger

genre: state
places:
  - Documents/Ledger/
EOF
  run "$DR" registry "$PROJ"
  [ "$status" -eq 2 ]
  case "$output" in *"covers"*) ;; *) echo "$output"; return 1 ;; esac
}

@test "a progress component with no fed_by is a registry error" {
  map <<'EOF'
## Snapping-Progress

genre: progress
places:
  - Progress/Snapping.md
EOF
  run "$DR" registry "$PROJ"
  [ "$status" -eq 2 ]
  case "$output" in *"fed_by"*) ;; *) echo "$output"; return 1 ;; esac
}

@test "a list value that lost its indentation is an error, not a silently dropped field" {
  map <<'EOF'
## Ledger

genre: state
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

genre: state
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

genre: state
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

genre: state
places:
  - Documents/Pricing/
covers:
  - Sources/**
EOF
  pkg Core <<'EOF'
## Pricing

genre: state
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

genre: state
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

genre: state
strictness: blocking
places:
  - Documents/Ledger/
covers:
  - Sources/Ledger/**

## Snapping-Progress

genre: progress
places:
  - Progress/Snapping.md
fed_by:
  - Tasks/*/042-*
EOF
}

@test "a changed path under covers opens a row for that component" {
  task; two_components
  run bash -c "printf 'M\tSources/Ledger/Resolver.txt\n' | '$DR' route '$PROJ' --task-dir '$TASK' --phase 3"
  [ "$status" -eq 0 ]
  grep -q '^| 3 | Ledger | state | blocking |  |  |$' "$TASK/Docs.md"
}

@test "a progress component is never asked — routing writes no row for it" {
  task; two_components
  run bash -c "printf 'M\tSources/Ledger/Resolver.txt\n' | '$DR' route '$PROJ' --task-dir '$TASK' --phase 3"
  [ "$status" -eq 0 ]
  ! grep -q 'Snapping-Progress' "$TASK/Docs.md"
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

@test "a progress component named in DOCS_NEW is named but never asked" {
  task; two_components
  printf '[TASK_TYPE] = [FEATURE]\n[DOCS_NEW] = [Restock-Progress:progress]\n' >"$TASK/Task.md"
  run bash -c "printf 'M\tSources/Export/Writer.txt\n' | '$DR' route '$PROJ' --task-dir '$TASK' --phase 3"
  [ "$status" -eq 0 ]
  case "$output" in *"Restock-Progress"*) ;; *) echo "$output"; return 1 ;; esac
  [ ! -f "$TASK/Docs.md" ] || ! grep -q 'Restock-Progress' "$TASK/Docs.md"
}

@test "a component named in DOCS_NEW opens a row even though nothing covers it yet" {
  task
  map <<'EOF'
## Ledger

genre: state
places:
  - Documents/Ledger/
covers:
  - Sources/Ledger/**
EOF
  printf '[TASK_TYPE] = [FEATURE]\n[DOCS_NEW] = [StockLevel:state]\n' >"$TASK/Task.md"
  run bash -c "printf 'M\tSources/Export/Writer.txt\n' | '$DR' route '$PROJ' --task-dir '$TASK' --phase 3"
  [ "$status" -eq 0 ]
  grep -q '^| 3 | StockLevel | state | .* |  |  |$' "$TASK/Docs.md"
}

routed() {
  printf 'M\tSources/Ledger/Resolver.txt\n' | "$DR" route "$PROJ" --task-dir "$TASK" --phase 3
}

verdict() {
  python3 - "$TASK/Docs.md" "$1" "$2" <<'EOF'
import re, sys
p, v, n = sys.argv[1], sys.argv[2], sys.argv[3]
t = open(p, encoding='utf-8').read()
t = re.sub(r'^\| 3 \| Ledger \| state \| (\S+) \|  \|  \|$',
           lambda m: '| 3 | Ledger | state | %s | %s | %s |' % (m.group(1), v, n),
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
open(p, 'w', encoding='utf-8').write(t.replace('| Ledger | state | blocking |', '| Ledger | state | advisory |'))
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

genre: state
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

genre: state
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
  printf '| 3 | Ledger | state |\n' >>"$TASK/Docs.md"
  run bash -c "printf 'M\tSources/Ledger/Resolver.txt\n' | '$DR' check '$PROJ' --task-dir '$TASK' --phase 3"
  [ "$status" -eq 2 ]
  case "$output" in *"malformed row"*) ;; *) echo "$output"; return 1 ;; esac
}

@test "a component whose strictness is off is never asked" {
  task
  map <<'EOF'
## Ledger

genre: state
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

genre: state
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

genre: state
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

genre: state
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

genre: state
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

genre: state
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

genre: state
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

genre: state
places:
  - Documents/Ledger/
covers:
  - Sources/Ledger/**
EOF
  run bash -c "printf 'M\tSources/Export/Writer.txt\n' | '$DR' audit '$PROJ'"
  [ "$status" -eq 0 ]
  ! grep -q 'Writer.txt' <<<"$output"
}

progress_map() {
  map <<'EOF'
## Snapping-Progress

genre: progress
places:
  - Progress/Snapping.md
fed_by:
  - Tasks/*/351-*
EOF
}

step() {
  d="$PROJ/Tasks/$1/$2"
  mkdir -p "$d"
  printf '**Date:** %s\n# %s\n' "$3" "$2" >"$d/Task.md"
}

@test "a progress component regenerates the rows between its markers and touches nothing outside" {
  progress_map
  step DONE 351-a-snapping-step 2026-08-07
  mkdir -p "$PROJ/Progress"
  cat >"$PROJ/Progress/Snapping.md" <<'EOF'
# Snapping

Handwritten intent that no generator can produce.

<!-- spine:steps:begin -->
stale
<!-- spine:steps:end -->

Handwritten lessons.
EOF
  run "$DR" progress "$PROJ"
  [ "$status" -eq 0 ]
  grep -q 'Handwritten intent' "$PROJ/Progress/Snapping.md"
  grep -q 'Handwritten lessons' "$PROJ/Progress/Snapping.md"
  grep -q '351-a-snapping-step' "$PROJ/Progress/Snapping.md"
  ! grep -q 'stale' "$PROJ/Progress/Snapping.md"
}

@test "a task outside fed_by does not enter the progress component" {
  progress_map
  step DONE 351-a-snapping-step 2026-08-07
  step ACTIVE 410-attachment 2026-09-01
  mkdir -p "$PROJ/Progress"
  printf '# S\n\n<!-- spine:steps:begin -->\n<!-- spine:steps:end -->\n' >"$PROJ/Progress/Snapping.md"
  run "$DR" progress "$PROJ"
  [ "$status" -eq 0 ]
  ! grep -q '410-attachment' "$PROJ/Progress/Snapping.md"
}

@test "regenerating twice changes nothing" {
  progress_map
  step DONE 351-a-snapping-step 2026-08-07
  mkdir -p "$PROJ/Progress"
  printf '# S\n\n<!-- spine:steps:begin -->\n<!-- spine:steps:end -->\n' >"$PROJ/Progress/Snapping.md"
  "$DR" progress "$PROJ"
  cp "$PROJ/Progress/Snapping.md" "$BATS_TEST_TMPDIR/first"
  "$DR" progress "$PROJ"
  diff "$BATS_TEST_TMPDIR/first" "$PROJ/Progress/Snapping.md"
}

@test "an existing progress file with no markers is refused, not appended to" {
  progress_map
  step DONE 351-a-snapping-step 2026-08-07
  mkdir -p "$PROJ/Progress"
  printf '# S\n\nHandwritten only.\n' >"$PROJ/Progress/Snapping.md"
  cp "$PROJ/Progress/Snapping.md" "$BATS_TEST_TMPDIR/before"
  run "$DR" progress "$PROJ"
  [ "$status" -eq 1 ]
  case "$output" in *"no marker pair"*) ;; *) echo "$output"; return 1 ;; esac
  diff "$BATS_TEST_TMPDIR/before" "$PROJ/Progress/Snapping.md"
}

@test "a progress file that does not exist yet is created with its markers" {
  progress_map
  step DONE 351-a-snapping-step 2026-08-07
  run "$DR" progress "$PROJ"
  [ "$status" -eq 0 ]
  grep -q 'spine:steps:begin' "$PROJ/Progress/Snapping.md"
  grep -q '351-a-snapping-step' "$PROJ/Progress/Snapping.md"
}

@test "only numbered task folders under a visible status are steps — .git and _calibration are not" {
  map <<'EOF'
## Changelog

genre: progress
places:
  - CHANGELOG.md
fed_by:
  - Tasks/*/*
EOF
  step DONE 182-ui-api 2026-11-01
  step ACTIVE 183-contract 2026-11-05
  mkdir -p "$PROJ/Tasks/.git/hooks" "$PROJ/Tasks/.git/objects" "$PROJ/Tasks/.git/refs" \
    "$PROJ/Tasks/_calibration/runs" "$PROJ/Tasks/DONE/.cache" "$PROJ/Tasks/DONE/notes"
  printf '# C\n\n<!-- spine:steps:begin -->\n<!-- spine:steps:end -->\n' >"$PROJ/CHANGELOG.md"
  run "$DR" progress "$PROJ"
  [ "$status" -eq 0 ]
  case "$output" in *"regenerated 2 step(s)"*) ;; *) echo "$output"; return 1 ;; esac
  [ "$(grep -c '^| [0-9]' "$PROJ/CHANGELOG.md")" -eq 2 ]
  ! grep -Eq 'hooks|objects|refs|runs|\.cache|notes' "$PROJ/CHANGELOG.md"
}

@test "an unclosed marker is refused, not reshaped" {
  progress_map
  step DONE 351-a-snapping-step 2026-08-07
  mkdir -p "$PROJ/Progress"
  printf '# S\n\n<!-- spine:steps:begin -->\nstale\n\nHandwritten lessons after the missing end marker.\n' >"$PROJ/Progress/Snapping.md"
  cp "$PROJ/Progress/Snapping.md" "$BATS_TEST_TMPDIR/before"
  run "$DR" progress "$PROJ"
  [ "$status" -eq 1 ]
  case "$output" in *"malformed marker"*) ;; *) echo "$output"; return 1 ;; esac
  diff "$BATS_TEST_TMPDIR/before" "$PROJ/Progress/Snapping.md"
}

@test "markers in the wrong order are refused, not reshaped" {
  progress_map
  step DONE 351-a-snapping-step 2026-08-07
  mkdir -p "$PROJ/Progress"
  printf '# S\n\n<!-- spine:steps:end -->\nHandwritten text below a stray end marker.\n<!-- spine:steps:begin -->\n' >"$PROJ/Progress/Snapping.md"
  cp "$PROJ/Progress/Snapping.md" "$BATS_TEST_TMPDIR/before"
  run "$DR" progress "$PROJ"
  [ "$status" -eq 1 ]
  diff "$BATS_TEST_TMPDIR/before" "$PROJ/Progress/Snapping.md"
}

@test "a doubled opening marker is refused, not reshaped" {
  progress_map
  step DONE 351-a-snapping-step 2026-08-07
  mkdir -p "$PROJ/Progress"
  printf '# S\n\n<!-- spine:steps:begin -->\nA\n<!-- spine:steps:begin -->\nB\n<!-- spine:steps:end -->\n' >"$PROJ/Progress/Snapping.md"
  cp "$PROJ/Progress/Snapping.md" "$BATS_TEST_TMPDIR/before"
  run "$DR" progress "$PROJ"
  [ "$status" -eq 1 ]
  diff "$BATS_TEST_TMPDIR/before" "$PROJ/Progress/Snapping.md"
}

@test "one malformed progress component does not stop a well-formed one" {
  map <<'EOF'
## Broken

genre: progress
places:
  - Progress/Broken.md
fed_by:
  - Tasks/*/351-*

## Sound

genre: progress
places:
  - Progress/Sound.md
fed_by:
  - Tasks/*/410-*
EOF
  step DONE 351-a-step 2026-08-07
  step ACTIVE 410-b-step 2026-09-01
  mkdir -p "$PROJ/Progress"
  printf '# B\n\n<!-- spine:steps:begin -->\nunclosed\n' >"$PROJ/Progress/Broken.md"
  printf '# S\n\n<!-- spine:steps:begin -->\n<!-- spine:steps:end -->\n' >"$PROJ/Progress/Sound.md"
  run "$DR" progress "$PROJ"
  [ "$status" -eq 1 ]
  grep -q '410-b-step' "$PROJ/Progress/Sound.md"
}

@test "a task is fed to the first progress component whose pattern matched, not to both" {
  map <<'EOF'
## Snapping-Progress

genre: progress
places:
  - Progress/Snapping.md
fed_by:
  - Tasks/*/351-*

## Catch-All

genre: progress
places:
  - Progress/All.md
fed_by:
  - Tasks/*/*
EOF
  step DONE 351-a-snapping-step 2026-08-07
  mkdir -p "$PROJ/Progress"
  for f in Snapping All; do
    printf '# t\n\n<!-- spine:steps:begin -->\n<!-- spine:steps:end -->\n' >"$PROJ/Progress/$f.md"
  done
  run "$DR" progress "$PROJ"
  [ "$status" -eq 0 ]
  grep -q '351-a-snapping-step' "$PROJ/Progress/Snapping.md"
  ! grep -q '351-a-snapping-step' "$PROJ/Progress/All.md"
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

@test "a project lever of off silences audit and progress but not registry" {
  mkdir -p "$PROJ/.git" "$PROJ/Packages/Core/.git" "$PROJ/Documents/Barcode"
  printf '## Project settings\n\n[DOCS_MAP] = [DocsMap.md]\n\n## Task defaults\n\n[DOCS] = [off]\n' >"$PROJ/CLAUDE-spine-toolkit.md"
  step DONE 351-a-step 2026-08-07
  mkdir -p "$PROJ/Progress"
  printf '# S\n\n<!-- spine:steps:begin -->\n<!-- spine:steps:end -->\n' >"$PROJ/Progress/Snapping.md"
  cp "$PROJ/Progress/Snapping.md" "$BATS_TEST_TMPDIR/progress-before"
  map <<'EOF'
## BarcodeScanner

genre: state
places:
  - Documents/Barcode/
covers:
  - Packages/Core/Sources/Barcode/**

## Snapping-Progress

genre: progress
places:
  - Progress/Snapping.md
fed_by:
  - Tasks/*/351-*
EOF
  run bash -c "'$DR' audit '$PROJ' </dev/null"
  [ "$status" -eq 0 ]
  [ -z "$output" ] || { echo "$output"; return 1; }
  run "$DR" progress "$PROJ"
  [ "$status" -eq 0 ]
  [ -z "$output" ] || { echo "$output"; return 1; }
  # The progress run had a component, a task to feed it and a file to rewrite — its silence is the
  # lever's doing, not the fixture's.
  diff "$BATS_TEST_TMPDIR/progress-before" "$PROJ/Progress/Snapping.md"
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

genre: state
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
  run "$DR" progress "$PROJ"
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

genre: state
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

genre: state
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

genre: state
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

@test "progress exits 2 with the reason when the Tasks line is refused" {
  progress_map
  printf '\n## Paths\n\n- Tasks: /\n' >>"$PROJ/CLAUDE-spine-toolkit.md"
  run "$DR" progress "$PROJ"
  [ "$status" -eq 2 ]
  case "$output" in "## Paths: Tasks '/' "*) ;; *) echo "$output"; return 1 ;; esac
  ! grep -q 'Traceback' <<<"$output"
}

# a project whose task folders are reached through one link, Work -> ../x-tasks, with - Tasks: /Work/tasks
work_layout() {
  mkdir -p "$BATS_TEST_TMPDIR/x-tasks/tasks/DONE/351-a-snap" "$BATS_TEST_TMPDIR/x-tasks/tasks/ACTIVE/410-b-other"
  ln -s ../x-tasks "$PROJ/Work"
  printf '\n## Paths\n\n- Tasks: /Work/tasks\n' >>"$PROJ/CLAUDE-spine-toolkit.md"
  printf '**Date:** 2026-08-07\n# s\n' >"$PROJ/Work/tasks/DONE/351-a-snap/Task.md"
  printf '**Date:** 2026-09-01\n# o\n' >"$PROJ/Work/tasks/ACTIVE/410-b-other/Task.md"
  mkdir -p "$PROJ/Progress"
  printf '# S\n\n<!-- spine:steps:begin -->\n<!-- spine:steps:end -->\n' >"$PROJ/Progress/Snapping.md"
}

@test "on a Work layout a progress row carries the slug and the status, not the folders above them" {
  work_layout
  map <<'EOF2'
## Snapping-Progress

genre: progress
places:
  - Progress/Snapping.md
fed_by:
  - Work/tasks/*/351-*
EOF2
  run "$DR" progress "$PROJ"
  [ "$status" -eq 0 ]
  grep -q '^| 351-a-snap | DONE | 2026-08-07 |' "$PROJ/Progress/Snapping.md"
  ! grep -q '410-b-other' "$PROJ/Progress/Snapping.md"
}

@test "a fed_by in the legacy Tasks spelling keeps feeding after the task root moves" {
  work_layout
  progress_map
  run "$DR" progress "$PROJ"
  [ "$status" -eq 0 ]
  grep -q '^| 351-a-snap | DONE | 2026-08-07 |' "$PROJ/Progress/Snapping.md"
  ! grep -q '410-b-other' "$PROJ/Progress/Snapping.md"
}
