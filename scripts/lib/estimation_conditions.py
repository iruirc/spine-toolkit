"""The `### Estimation conditions` table of a Plan.md: read its rows, rewrite one row's answer.

The table's form is conventions/estimation-gate.md → ## Conditions. Lines keep their own ends, so a
rewrite changes the one row and no other byte.
"""

HEADING = "### Estimation conditions"
STATUSES = ("accepted", "deferred", "resolved")


def _body(line):
    """The line without its end."""
    return line.rstrip("\r\n")


def _end(line):
    return line[len(_body(line)):]


def split_cells(text):
    """The cells of a table row, split on `|` outside backtick spans and not escaped as `\\|`.
    None when the text is not a row: it must open and close with an unescaped `|`."""
    text = text.strip()
    if len(text) < 2 or text[0] != "|" or text[-1] != "|" or text.endswith("\\|"):
        return None
    inner = text[1:-1]
    cells, cur, in_code, i = [], "", False, 0
    while i < len(inner):
        c = inner[i]
        if c == "\\" and inner[i + 1:i + 2] == "|":
            cur += "\\|"
            i += 2
            continue
        if c == "`":
            in_code = not in_code
        if c == "|" and not in_code:
            cells.append(cur.strip())
            cur = ""
        else:
            cur += c
        i += 1
    cells.append(cur.strip())
    return cells


def read_table(lines):
    """(index of the heading line, rows, unreadable) — rows as dicts with `row`, the four cells and
    `line` (0-based index into lines); unreadable as (1-based line number, message). The heading
    index is None when there is no table."""
    start = next((i for i, l in enumerate(lines) if _body(l).rstrip() == HEADING), None)
    if start is None:
        return None, [], []
    i = start + 1
    while i < len(lines) and not _body(lines[i]).strip():
        i += 1
    table = []
    while i < len(lines) and _body(lines[i]).lstrip().startswith("|"):
        table.append(i)
        i += 1
    if len(table) < 2:
        return None, [], []
    rows, bad, n = [], [], 0
    for idx in table[2:]:
        n += 1
        cells = split_cells(_body(lines[idx]))
        if cells is None or len(cells) != 4:
            got = 0 if cells is None else len(cells)
            bad.append((idx + 1, "a condition row has %d cells, not 4" % got))
            continue
        rows.append({"row": n, "condition": cells[0], "owner": cells[1], "status": cells[2],
                     "evidence": cells[3], "line": idx})
    return start, rows, bad


def set_row(lines, row, status, evidence):
    """lines with row `row` (1-based, as read_table counts) answered: its Status and Evidence cells
    rewritten. Raises ValueError for a status outside STATUSES or a row that is not there."""
    if status not in STATUSES:
        raise ValueError("status must be one of: " + ", ".join(STATUSES))
    start, rows, _ = read_table(lines)
    if start is None:
        raise LookupError("no " + HEADING + " table")
    hit = next((r for r in rows if r["row"] == row), None)
    if hit is None:
        raise ValueError("no readable row %d" % row)
    evidence = " ".join(evidence.split()).replace("\\|", "|").replace("|", "\\|")
    out = list(lines)
    idx = hit["line"]
    out[idx] = "| %s | %s | %s | %s |%s" % (hit["condition"], hit["owner"], status, evidence,
                                          _end(lines[idx]))
    return out
