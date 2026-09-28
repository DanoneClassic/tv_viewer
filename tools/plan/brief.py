"""Build a small per-task brief: the plan row, deps and the protocol sections it cites."""

import re

_HEADER = re.compile(r"^(#{2,3})\s+(\d+(?:\.\d+)*)\.?\s+(.*)$")
_REF = re.compile(r"§\s*(\d+(?:\.\d+)*)")
# Words too common in task rows to indicate a specific protocol section.
_GENERIC = {"receiver", "sender", "control", "channel", "media", "payload",
            "message", "types", "rules", "policy", "latency", "first", "latency-first"}

REPORT_TEMPLATE = """\
Branch: <feature/...>
Commits: <count, test: before feat: order confirmed>
Gate: <make gate result, or which parts were run>
Files: <main paths touched>
Open questions: <none, or list>
"""


def protocol_sections(protocol_text, task_text):
    sections = _split_sections(protocol_text)
    refs = set(_REF.findall(task_text))
    words = set(re.findall(r"[a-z][a-z-]+", task_text.lower()))
    return [
        (number + " " + title if "." in number else number + ". " + title, body)
        for number, title, body in sections
        if _selected(number, title, refs, words)
    ]


def _selected(number, title, refs, words):
    by_ref = any(number == r or number.startswith(r + ".") for r in refs)
    keywords = {w for w in re.findall(r"[a-z][a-z-]+", title.lower())
                if len(w) >= 5 and w not in _GENERIC}
    return by_ref or bool(keywords & words)


def _split_sections(text):
    sections = []
    for line in text.splitlines():
        match = _HEADER.match(line)
        if match:
            sections.append([match.group(2), match.group(3).strip(), []])
        elif sections:
            sections[-1][2].append(line)
    return [(n, t, "\n".join(b).strip()) for n, t, b in sections]


def build_brief(task, protocol_text):
    lines = ["# Brief %s" % task["id"], "", "## Task row", "", task["raw"], "",
             _deps_line(task["deps"]), ""]
    sections = protocol_sections(protocol_text, task["raw"])
    if sections:
        lines += ["## docs/protocol.md sections", ""]
        for title, body in sections:
            lines += ["### " + title, "", body, ""]
    lines += ["## Report template", "", REPORT_TEMPLATE]
    return "\n".join(lines)


def _deps_line(deps):
    return "Dependencies: " + (", ".join(deps) if deps else "none")
