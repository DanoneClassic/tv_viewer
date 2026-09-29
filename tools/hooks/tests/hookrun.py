"""Helpers to run a Claude Code hook script with the real stdin JSON shape."""

import json
import os
import subprocess
from typing import Dict, Optional, Tuple

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))


def hook_path(name: str) -> str:
    return os.path.join(ROOT, ".claude", "hooks", name)


def run(name: str, payload: dict, project_dir: Optional[str] = None,
        env_extra: Optional[Dict[str, str]] = None) -> Tuple[int, str, str]:
    env = dict(os.environ)
    env.pop("CLAUDE_PROJECT_DIR", None)
    if project_dir is not None:
        env["CLAUDE_PROJECT_DIR"] = project_dir
    env.update(env_extra or {})
    proc = subprocess.run(["bash", hook_path(name)], input=json.dumps(payload),
                          capture_output=True, text=True, env=env)
    return proc.returncode, proc.stdout, proc.stderr


def bash_payload(command: str, cwd: str = ".") -> dict:
    return {"session_id": "s", "cwd": cwd, "hook_event_name": "PreToolUse",
            "tool_name": "Bash", "tool_input": {"command": command}}


def edit_payload(path: str, new: str, old: str = "") -> dict:
    return {"session_id": "s", "cwd": ".", "hook_event_name": "PreToolUse", "tool_name": "Edit",
            "tool_input": {"file_path": path, "old_string": old, "new_string": new}}


def write_payload(path: str, content: str) -> dict:
    return {"session_id": "s", "cwd": ".", "hook_event_name": "PreToolUse", "tool_name": "Write",
            "tool_input": {"file_path": path, "content": content}}


def multiedit_payload(path: str, news) -> dict:
    return {"session_id": "s", "cwd": ".", "hook_event_name": "PreToolUse", "tool_name": "MultiEdit",
            "tool_input": {"file_path": path,
                           "edits": [{"old_string": "x", "new_string": n} for n in news]}}
