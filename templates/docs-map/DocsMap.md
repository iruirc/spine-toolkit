# DocsMap

Documentation components this project declares. One H2 per component; the format and the
doctrine are `conventions/docs-components.md`. Delete the examples below and declare what this
project actually has — an empty file is a valid registry and means the mechanism stays quiet.

A package with its own documentation declares it in its own `DocsMap.md`, at the package root,
with paths relative to that root. Every project holding that package reads the same record.

A `fed_by` pattern is matched against the path of each task folder from the project root, so a pattern
that starts with `**/` fits wherever the task root is; one that names the root spells its path out. A
pattern in the legacy spelling `Tasks/<status>/<slug>` keeps matching too, wherever the task root is now,
so a registry written before the root became configurable needs no edit.

## Example-State

genre: state
strictness: advisory
places:
  - Documents/Example/
covers:
  - Sources/Example/**

## Example-Progress

genre: progress
strictness: advisory
places:
  - Progress/Example-Progress.md
fed_by:
  - **/*-example-*
