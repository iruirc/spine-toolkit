# Status icons

One set of icons for a status, in the direction table and in the progress table of `Plan.md`.
`scripts/lib/directions.py` holds a copy of it: `ICONS`, `BLOCKED_ICON` and `LEGEND`.
`tests/foundation/lib/directions.test.bats` holds `ICONS` to the table, `BLOCKED_ICON` to the
`BLOCKED` row, and the entries of `LEGEND` to the rows as a set. The order of `LEGEND` is the one
`conventions/directions.md` names.

## Icons

| State | Statuses | Icon | Old in Plan.md |
|---|---|---|---|
| done | `DONE` | ✅ | ✅ |
| in progress | `ACTIVE`, `IN_PROGRESS` | 🔵 | 🔄 |
| waiting | `TODO`, `PENDING` | ⚪ | ⬜ |
| paused | `DEFERRED` | ⏸️ | ⏸ |
| blocked | `BLOCKED` | ⛔ | 🚫 |
| skipped | `SKIPPED` | ⏭️ | ⊘ |
| unable to fix | `UNABLE_FIX` | ❌ | — |
| backlog | `BACKLOG` | 💤 | — |
| research | `RESEARCH` | 🔍 | — |
| check | `CHECK` | 🧪 | — |

Code points: ⚪ U+26AA, 🔵 U+1F535, ✅ U+2705, ⏸️ U+23F8 U+FE0F, ⛔ U+26D4, ⏭️ U+23ED U+FE0F.
The old ones: ⬜ U+2B1C, 🔄 U+1F504, ⏸ U+23F8, 🚫 U+1F6AB, ⊘ U+2298.

## Writing

Write only the Icon column. The last four rows are task statuses: a phase never takes them, and
`Plan.md` never shows them.

## Reading old Plan.md files

An icon in the Old column means the state of its row. ⏸ with U+FE0F and without it is one icon.
The rule holds until projects have run `scripts/plan-icons.sh migrate`. A later change removes it.

## The reader regex

`(?:⚪|⬜|🔵|🔄|✅|⏸️?|⛔|🚫|⏭️?|⊘)`

It finds any phase icon of both sets. A script that matches a phase icon uses it as is.
