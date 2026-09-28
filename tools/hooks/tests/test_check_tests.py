"""check-tests (Stop): refuse to stop while reports/test-tools.log shows failures."""

from tools.hooks.tests.hookrun import run

HOOK = "check-tests.sh"


def stop(stop_hook_active=False, cwd="."):
    return {"session_id": "s", "cwd": cwd, "hook_event_name": "Stop", "stop_hook_active": stop_hook_active}


def with_log(tmp_path, text):
    (tmp_path / "reports").mkdir()
    (tmp_path / "reports" / "test-tools.log").write_text(text)
    return str(tmp_path)


def test_blocks_when_log_shows_failures(tmp_path):
    proj = with_log(tmp_path, "..F\nFAILED tools/x/test_a.py::test_b - assert\n1 failed, 2 passed in 0.1s\n")
    rc, _, err = run(HOOK, stop(), project_dir=proj)
    assert rc == 2 and "failed" in err


def test_allows_when_log_is_green(tmp_path):
    proj = with_log(tmp_path, "...\n310 passed in 3.5s\n")
    assert run(HOOK, stop(), project_dir=proj)[0] == 0


def test_never_blocks_again_when_stop_hook_active(tmp_path):
    proj = with_log(tmp_path, "1 failed, 2 passed in 0.1s\n")
    assert run(HOOK, stop(stop_hook_active=True), project_dir=proj)[0] == 0


def test_fails_open_when_log_missing(tmp_path):
    assert run(HOOK, stop(), project_dir=str(tmp_path))[0] == 0


def test_fails_open_when_log_unreadable(tmp_path):
    (tmp_path / "reports" / "test-tools.log").mkdir(parents=True)
    assert run(HOOK, stop(), project_dir=str(tmp_path))[0] == 0


def test_falls_back_to_cwd_from_stdin(tmp_path):
    proj = with_log(tmp_path, "1 failed in 0.1s\n")
    assert run(HOOK, stop(cwd=proj))[0] == 2


def test_ignores_other_logs(tmp_path):
    (tmp_path / "reports").mkdir()
    (tmp_path / "reports" / "test-mac.log").write_text("1 failed\n")
    assert run(HOOK, stop(), project_dir=str(tmp_path))[0] == 0
