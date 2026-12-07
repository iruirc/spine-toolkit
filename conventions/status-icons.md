# Status icons

One set of icons for a status, in the direction table and in the progress table of `Plan.md`.
`scripts/lib/directions.py` holds a copy of it: `ICONS`, `BLOCKED_ICON` and `LEGEND`.
`tests/foundation/lib/directions.test.bats` holds `ICONS` to the table, `BLOCKED_ICON` to the
`BLOCKED` row, and the entries of `LEGEND` to the rows as a set. The order of `LEGEND` is the one
`conventions/directions.md` names.

## Icons

| State | Statuses | Icon |
|---|---|---|
| done | `DONE` | ✅ |
| in progress | `ACTIVE`, `IN_PROGRESS` | 🔵 |
| waiting | `TODO`, `PENDING` | ⚪ |
| paused | `DEFERRED` | ⏸️ |
| blocked | `BLOCKED` | ⛔ |
| skipped | `SKIPPED` | ⏭️ |
| unable to fix | `UNABLE_FIX` | ❌ |
| backlog | `BACKLOG` | 💤 |
| research | `RESEARCH` | 🔍 |
| check | `CHECK` | 🧪 |

Code points: ⚪ U+26AA, 🔵 U+1F535, ✅ U+2705, ⏸️ U+23F8 U+FE0F, ⛔ U+26D4, ⏭️ U+23ED U+FE0F.

## Writing

Write the Icon column as it stands, U+FE0F included where the code points name it. The last four
rows are task statuses: a phase never takes them, and `Plan.md` never shows them.

## Reading

⏸️ and ⏭️ with U+FE0F and without it are one icon: an agent may drop the selector, and the reader
takes the bare code point for the same state.

A project that still has `Plan.md` files with the icons used before this set converts them once with
`scripts/plan-icons.sh migrate <project-root>`. No reader takes those icons.

## The reader regex

`(?:⚪|🔵|✅|⏸️?|⛔|⏭️?)`

It finds any phase icon. A script that matches a phase icon uses it as is.
