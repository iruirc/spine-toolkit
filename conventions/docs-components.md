# Documentation Components

A **component** is a named unit of documentation a project declares once and refers to by name
ever after. The declaration lives in `DocsMap.md`; the levers are the project config's (`SPINE.md`)
`[DOCS]`, `[DOCS_MAP]`, `[DOCS_STRICTNESS]` and `[DOCS_FRESHNESS]`; the matching is
`scripts/docs-route.sh`.

## The record

```markdown
## Ledger

strictness: blocking
places:
  - Documents/Ledger/
covers:
  - Sources/Ledger/**
```

| Field | Meaning |
|---|---|
| H2 | the component's name, unique across the project and every package it holds |
| `strictness` | `blocking`, `advisory` or `off`; absent means the `[DOCS_STRICTNESS]` default |
| `places` | where the files are, one or more paths |
| `covers` | what the component describes: code paths, globs or exact files |

## What a component holds

A component says how the code works now and what must not break. It lives next to the code and is
versioned with it.

Two other kinds of documentation are **not declarable** here, because the toolkit already gives
each a home. What was done and in what order is the progress of a direction
(`conventions/directions.md`), generated from the tasks that name it. The history of decisions —
what was considered and rejected and why at the time — is the task root, `<tasks_root>`. That is why a
component carries no genre: another place for the same statement to live is another place for it
to diverge. A registry that still declares a genre, or the list of task folders an older
format fed into a component, is refused by name.

## A name, not a path

The name is the only way to refer to a component. A path can move and a repository can change;
the name does not. The same reason a task is referred to, inside the tasks root, by its full slug and not
by `<tasks_root>/ACTIVE/<slug>` — the path breaks on the day the task closes. A topic report names no task at
all (`skills/task-report/SKILL.md` → `## The document`).

## One component, one home

A component is not split along a repository boundary, even when its `covers` reach wider than
the repository holding its `places`. Splitting a single rule in half to satisfy a checkout
layout is how one rule becomes two rules that disagree. `places` may list several paths; they
are one document on one subject, never halves.

`scripts/docs-route.sh audit` reports a component none of whose coverage shares a repository
with its `places`. That is a finding, not an error: moving costs money, and knowing about the
wrong home is useful on its own, because routing names the touched document either way.

## One origin for every path

Every path the mechanism handles — in `places`, in `covers`, in a change set — is relative to the
**project root**. In a multi-repository project that root is the container the checkouts sit in,
and it is usually not a repository itself.

A diff is the one thing that does not arrive that way: `git` prints paths relative to the
checkout it ran in. Re-origin it before feeding it in:

```sh
{ git diff --name-status
  git -C <checkout> diff --name-status | scripts/docs-route.sh reorigin <checkout>
} | scripts/docs-route.sh check <project-root> --task-dir <dir> --phase <id>
```

One phase touching code in one checkout and its documentation in another is not an edge case —
it is the case the mechanism exists for, and it is the same shape in every ecosystem, whatever
the checkouts are called there.

### A place under a declared link

A project that keeps its documents in another repository usually reaches them through a link, and
declares it in `## Paths` of the project config: `- Link: /Docs -> ../MyApp-Docs`
(`docs/configuration.md`). The declaration changes four things here.

- **A missing link is a stop.** A place, or the `[DOCS_MAP]` path itself, under a declared link the
  disk does not hold stops `registry`, `route`, `check` and `audit` with exit 2 and a message that
  names the link and the command that mends it (`ln -s` for a link that is absent, `rm` and `ln -s`
  for one that reaches elsewhere), where an undeclared place that does not exist contributes nothing. `state` prints `on`, so the run meets the
  message instead of skipping a registry nobody could read. The check reads the fixed head of
  each place, up to its first glob; `covers` are never checked.
- **Both forms are one place.** A place, and every path of a change set, that lies under the target
  of a declared link is read through the link: `../MyApp-Docs/notes/` and `Docs/notes/` are one place,
  and a diff of the documents repository, re-origined as `../MyApp-Docs/notes/x.md`, meets
  `Docs/notes/x.md`. A component lists one of them. An older registry that lists both still works: the
  two collapse into one, and for such a component the advisory line of `audit` (the component is
  declared in one repository and all of its coverage is in another) may appear, since the place that
  named the other home is gone. `covers` are read the same way: a cover written by the real path
  of the target and one written through the link are one cover, whichever the change set uses.
- **`writable` follows the link.** A place under a declared link counts as writable by the place the
  link reaches, though that lies outside the project root, so a `blocking` component whose documents
  live in the other repository is not lowered to `advisory` on that account. A place outside the
  project with no declared link above it is lowered, as before.
- **A path in a document under a link that is gone is one finding** (`broken-link`, see "Paths in a
  document").

## Declaration order

The registry is assembled project map first, then each package map in path order. A name
declared twice stops the assembly and names both files: merging them silently would produce the
divergence this mechanism exists to catch.

## Patterns

List items are indented by two spaces. A bullet at column zero is prose, not a value — the file
is Markdown, and a format that reads every dash as data cannot carry a sentence.

A pattern with no glob character matches the path itself and everything under it, so a bare
directory need not remember its trailing slash. `**` crosses separators; `*` does not.

Globs and exact files mix in one `covers` list, and both are needed. A glob covers a domain cut
along directories. An explicit list of files covers an entity spread across someone else's
layout — three unrelated branches of one package, where a glob either misses or over-reaches.

## Paths in a document

A document that describes current state names files by a backticked path, and a file renamed or
deleted leaves that path pointing nowhere. Two commands report it, each over the documents it owns:
`scripts/docs-route.sh audit` over every Markdown file under the `places` of every component, and
`scripts/directions.sh check` over the direction files (`conventions/directions.md`). Task documents
are not checked: they are history, and a path in them may stop existing without anything being
wrong. Both commands only report.

**Bases.** A path is looked for in each of:

- the project root, and every folder the globs of `- Sibling checkouts:` in `## Paths` resolve to.
  The key may repeat; its value is written from the project root with a leading `/`, as
  `External packages` is: `- Sibling checkouts: /../*/MyApp`. It names the other clones of the same
  project, for documents shared between them — a path that exists in any one of them is alive;
- for each value of `External packages` and `Roots`, the folder that holds its first named segment,
  from every one of those checkouts: `/../packages/*` gives `<checkout>/..`. A value written from the
  home folder with `~` is taken once;
- for a document under the root of an external package, that package's root too: a package's own
  documents name its files from there.

**What counts as a path.** The text between a pair of backticks on one line, when:

- it holds a `/` and none of a space, `*`, `...`, `<`, `>`, `{`, `$`, `://`;
- it does not start with `/` or `~` — an absolute path belongs to one machine;
- after a leading `./` and a trailing `:12` or `:12-40` are cut, its first segment is the name of
  something at the top level of a base. `Scripts/build.sh` is a path when the project has
  `Scripts/`; `and/or` is not, because nothing is called `and`;
- it matches no `- Not paths:` pattern of `## Paths`, or it matches one and the segment the
  pattern's first `*` stands for, with every segment before it, exists in a base of the document.

**Not paths.** A name in a namespace — an API route, a protocol method, a queue topic — may start with
the name of a top-level folder and still be no file. The project declares such names in `## Paths`,
one pattern a line, written as the name appears in a document, without a leading `/`:

```
- Not paths: api/*/*
```

A `*` stands for one whole, non-empty segment; the other segments are compared as written, and a
token matches when it has as many segments and every written one is equal. Under this line
`api/users/list` is not a path while `api/users` exists in no base, and `api/src/Nope.txt` is one
when `api/src` exists, so it is still reported. A pattern without a `*` takes its one name. A pattern
that starts with `*`, holds `**` or an empty segment silences nothing. The cost: a renamed folder in
the place of a `*` inside a declared namespace is not caught. A path under a declared link that is gone
is still a `broken-link`, whatever pattern takes it.

Lines inside a fenced block are examples and are not read. A fence is three or more backticks or
tildes; it closes on a line of the same character, at least as long, and a backtick fence that holds
another backtick on its line is inline code, not a fence. Markdown links
`[text](path)` are not checked.

**Alive.** The path exists, as a file or a folder, from at least one base; links are followed.

**On purpose.** A path that is missing on purpose — a folder the build generates, an analysis not
written yet — carries a marker on the same line as the path:

```
`Sources/Generated/Model` <!-- missing-ok: written by the build, not in the repository -->
```

A token whose first segment is not a top-level name is not a path and needs no marker; a marker on
such a line is reported as stale. A name that is not a path though its first segment is a top-level
name is declared with `Not paths`, not marked; a marker on a line that holds only such names is stale
too.

`<!-- missing-ok` anywhere on the line clears every path of that line; the reason after it is free
text. The marker lives with the reference and goes when the line goes.

**Findings,** one line each, the document relative to the project root:

```
Docs/Overview.md:12: broken-path: Sources/Ledger/Store
Docs/Overview.md:30: stale-missing-ok: Sources/Ledger/Index
```

- `broken-path` — a path alive in no base, on a line without the marker. One per document and path,
  at its first line.
- `stale-missing-ok` — a line with the marker whose paths are all alive, or that holds none; the
  first path is printed, or nothing. The marker can go.
- `broken-link` — a path under a declared link (`- Link:` in `## Paths`) that the disk does not
  hold, with the link and the message that names the command. One per document and link, at the line
  of its first path, instead of a `broken-path` for each; a marker on the line clears it like any
  other. The first segment of a declared link counts as the name of something at the top level of a
  base, so the path is read though the link is gone; a path with `..` is not read.

## What the mechanism does not decide

Routing says a component **may** have been touched. Whether documentation is owed is a separate
question, answered per phase in the task's `Docs.md`, in one of three states: **Applicable**,
**N/A (reason)** or **Pending**, defaulting to Applicable. The criterion,
and what makes a good reason, is the `docs-route` skill.

## Suspending the mechanism

`[DOCS] = [off]` in the project's config stops the three commands a run invokes — `route`, `check`
and `audit` — while leaving `registry` able to read the file. That is the difference
between a pause and a deletion: the declarations survive, and a single task can still opt back in
with `[DOCS] = [on]`.

A registry that does not exist has the same effect and needs no lever, which is the state every
project starts in.

## Independent of task scale

`conventions/task-scale.md` does not move `strictness`. The floor is identical at both values.
