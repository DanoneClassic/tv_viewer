"""print-status (SessionStart): exactly two short lines, never fails."""

import os
import subprocess

from tools.hooks.tests.hookrun import ROOT, run

HOOK = "print-status.sh"
START = {"session_id": "s", "cwd": ".", "hook_event_name": "SessionStart"}


def lines(out):
    return out.rstrip("\n").split("\n")


def test_two_lines_for_real_project():
    rc, out, _ = run(HOOK, START, project_dir=ROOT)
    assert rc == 0
    assert len(lines(out)) == 2 and all(lines(out))


def test_second_line_is_capped():
    _, out, _ = run(HOOK, START, project_dir=ROOT)
    assert len(lines(out)[1]) <= 120


def test_never_fails_outside_a_git_repo_or_project(tmp_path):
    rc, out, _ = run(HOOK, START, project_dir=str(tmp_path))
    assert rc == 0
    assert len(lines(out)) == 2


def test_never_fails_on_garbage_stdin(tmp_path):
    env = dict(os.environ, CLAUDE_PROJECT_DIR=str(tmp_path))
    p = subprocess.run(["bash", os.path.join(ROOT, ".claude/hooks", HOOK)], input="not json",
                       capture_output=True, text=True, env=env)
    assert p.returncode == 0
    assert len(lines(p.stdout)) == 2
