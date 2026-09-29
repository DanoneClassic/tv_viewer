"""Parse the task tables of docs/plan.md into task dicts."""

import re

_MILESTONE = re.compile(r"^##\s+(M\d+)\b")
_ID = re.compile(r"^(?:T\d+\.\d+|CP-[A-Z])$")
_RANGE = re.compile(r"^T(\d+)\.(\d+)\s*[–-]\s*T(\d+)\.(\d+)$")
_MILESTONE_REF = re.compile(r"^M\d+$")


def parse_plan(text):
    rows = _collect_rows(text)
    ids = [r["id"] for r in rows]
    for row in rows:
        row["deps"] = _expand_deps(row.pop("deps_raw"), rows, ids)
    for row in rows:
        del row["milestone"]
    return rows


def _collect_rows(text):
    milestone = None
    rows = []
    for line in text.splitlines():
        match = _MILESTONE.match(line)
        if match:
            milestone = match.group(1)
        row = _parse_row(line, milestone)
        if row:
            rows.append(row)
    return rows


def _parse_row(line, milestone):
    if not line.startswith("|"):
        return None
    cells = [c.strip() for c in line.strip().strip("|").split("|")]
    if len(cells) != 5:
        return None
    task_id = _plain(cells[0])
    if not _ID.match(task_id):
        return None
    return {
        "id": task_id,
        "title": _plain(cells[1]),
        "agent": cells[2],
        "tier": _tier(cells[3]),
        "deps_raw": cells[4],
        "milestone": milestone,
        "raw": line.strip(),
    }


def _plain(cell):
    return cell.replace("**", "").strip()


def _tier(cell):
    tier = _plain(cell)
    return tier if tier in ("S", "M", "L") else None


def _expand_deps(raw, rows, ids):
    deps = []
    for token in (t.strip() for t in raw.split(",")):
        for dep in _expand_token(_plain(token), rows, ids):
            if dep not in deps:
                deps.append(dep)
    return deps


def _expand_token(token, rows, ids):
    if _MILESTONE_REF.match(token):
        return [r["id"] for r in rows if r["milestone"] == token]
    match = _RANGE.match(token)
    if match:
        return _expand_range(match, ids)
    return [token] if _ID.match(token) else []


def _expand_range(match, ids):
    major, lo, hi = match.group(1), int(match.group(2)), int(match.group(4))
    wanted = ["T%s.%d" % (major, n) for n in range(lo, hi + 1)]
    return [i for i in wanted if i in ids]
