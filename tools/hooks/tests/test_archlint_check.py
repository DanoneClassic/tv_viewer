"""archlint-check (PostToolUse): silent on success, violations on stderr with exit 2."""

import os

from tools.hooks.tests.hookrun import ROOT, edit_payload, run

HOOK = "archlint-check.sh"


def make_project(tmp_path, source):
    (tmp_path / "tools").symlink_to(os.path.join(ROOT, "tools"))
    d = tmp_path / "mac" / "Sources" / "CastDomain"
    d.mkdir(parents=True)
    (d / "Foo.swift").write_text(source)
    return str(tmp_path)


def test_silent_success_for_clean_swift_file(tmp_path):
    proj = make_project(tmp_path, "import Foundation\n")
    rc, out, err = run(HOOK, edit_payload("mac/Sources/CastDomain/Foo.swift", "x"), project_dir=proj)
    assert (rc, out, err) == (0, "", "")


def test_violation_goes_to_stderr_with_exit_2(tmp_path):
    proj = make_project(tmp_path, "import Network\n")
    rc, out, err = run(HOOK, edit_payload(proj + "/mac/Sources/CastDomain/Foo.swift", "x"), project_dir=proj)
    assert rc == 2
    assert "Network" in err and "Foo.swift" in err
    assert out == ""


def test_kotlin_files_are_checked_too(tmp_path):
    proj = make_project(tmp_path, "import Network\n")
    rc, _, _ = run(HOOK, edit_payload("tv/domain/src/main/Foo.kt", "x"), project_dir=proj)
    assert rc == 2


def test_unrelated_files_skip_archlint_even_with_violations(tmp_path):
    proj = make_project(tmp_path, "import Network\n")
    for path in ["README.md", "tools/x.py", "docs/a.swift.md"]:
        assert run(HOOK, edit_payload(path, "x"), project_dir=proj) == (0, "", "")


def test_reports_duration_on_violation(tmp_path):
    proj = make_project(tmp_path, "import Network\n")
    _, _, err = run(HOOK, edit_payload("mac/Sources/CastDomain/Foo.swift", "x"), project_dir=proj)
    assert " ms" in err


def test_real_project_run_finishes_with_known_exit_code():
    rc, _, _ = run(HOOK, edit_payload("mac/Sources/CastDomain/Foo.swift", "x"), project_dir=ROOT)
    assert rc in (0, 2)
