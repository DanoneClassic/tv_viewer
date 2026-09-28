"""Derive task status from git history and pick the next ready task."""

import re

# Both eras of subjects: "merge: T1.2 title" and "Merge T1.7: title".
_MERGE = re.compile(r"^merge:?\s+((?:T\d+\.\d+)(?:\s*,\s*T\d+\.\d+)*)", re.IGNORECASE)
_TASK_ID = re.compile(r"T\d+\.\d+")
_MODELS = {"S": "haiku", "M": "sonnet", "L": "opus"}


def merged_ids(subjects):
    done = set()
    for subject in subjects:
        match = _MERGE.match(subject)
        if match:
            done.update(_TASK_ID.findall(match.group(1)))
    return done


def apply_status(tasks, done, tags, backfill=frozenset()):
    out = []
    for task in tasks:
        finished = (task["id"] in done or task["id"] in backfill
                    or _tag_for(task["id"]) in tags)
        out.append(dict(task, status="done" if finished else "todo"))
    return out


def _tag_for(task_id):
    # Checkpoints are annotated tags cp-A, cp-B ... (CLAUDE.md, git workflow).
    return "cp-" + task_id[3:] if task_id.startswith("CP-") else None


def next_ready(tasks):
    done = {t["id"] for t in tasks if t["status"] == "done"}
    for task in tasks:
        if _dispatchable(task) and all(d in done for d in task["deps"]):
            return task
    return None


def _dispatchable(task):
    # The orchestrator does its own tasks; they are never handed to a subagent.
    return task["status"] == "todo" and task["agent"] != "orchestrator"


def model_for(tier):
    return _MODELS.get(tier, "-")
