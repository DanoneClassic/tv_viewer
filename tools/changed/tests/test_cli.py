import json
import os
import subprocess

from tools.changed.cli import main

LAYERS_TOML = """
[[layer]]
name = "domain"
paths = ["mac/Sources/CastDomain", "tv/domain/src/main"]
modules = ["CastDomain"]
allow_layers = []

[[layer]]
name = "app"
paths = ["mac/Sources/TVCastApp", "tv/app/src/main"]
modules = ["TVCastApp"]
allow_layers = ["domain"]
"""


def layers_file(tmp_path):
    path = tmp_path / "layers.toml"
    path.write_text(LAYERS_TOML)
    return str(path)


def run(tmp_path, capsys, *args):
    code = main(["--config", layers_file(tmp_path), "--out", str(tmp_path / "changed.json")] + list(args))
    return code, capsys.readouterr()


def test_prints_json_selection_and_writes_report(tmp_path, capsys):
    code, captured = run(tmp_path, capsys, "--paths", "mac/Sources/CastDomain/A.swift")
    assert code == 0
    data = json.loads(captured.out)
    assert data["swift_tests"] == ["CastDomainTests", "TVCastAppTests"]
    assert data["swift_mutation"] == ["CastDomain"]
    assert json.loads((tmp_path / "changed.json").read_text()) == data


def test_field_prints_space_separated_values_for_make(tmp_path, capsys):
    code, captured = run(tmp_path, capsys, "--paths", "mac/Sources/CastDomain/A.swift", "--field", "swift_tests")
    assert code == 0
    assert captured.out == "CastDomainTests TVCastAppTests\n"


def test_field_for_empty_selection_prints_empty_line(tmp_path, capsys):
    code, captured = run(tmp_path, capsys, "--paths", "docs/a.md", "--field", "gradle_tests")
    assert code == 0
    assert captured.out == "\n"


def test_everything_flag_is_exposed_as_field(tmp_path, capsys):
    code, captured = run(tmp_path, capsys, "--paths", "Makefile", "--field", "everything")
    assert captured.out == "1\n"
    code, captured = run(tmp_path, capsys, "--paths", "docs/a.md", "--field", "everything")
    assert captured.out == "0\n"


def test_unknown_field_is_a_usage_error(tmp_path, capsys):
    code, captured = run(tmp_path, capsys, "--paths", "docs/a.md", "--field", "nope")
    assert code == 2


def test_missing_config_is_an_input_error(tmp_path, capsys):
    code = main(["--config", str(tmp_path / "none.toml"), "--paths", "x"])
    assert code == 2


def git(cwd, *args):
    subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@t"] + list(args),
                   cwd=cwd, check=True, capture_output=True)


def test_default_paths_come_from_diff_against_merge_base_of_base_and_head(tmp_path, capsys, monkeypatch):
    repo = tmp_path / "repo"
    (repo / "mac/Sources/CastDomain").mkdir(parents=True)
    git(str(repo), "init", "-q", "-b", "main")
    (repo / "mac/Sources/CastDomain/A.swift").write_text("a")
    git(str(repo), "add", ".")
    git(str(repo), "commit", "-qm", "init")
    git(str(repo), "checkout", "-qb", "feature")
    (repo / "mac/Sources/CastDomain/A.swift").write_text("b")
    git(str(repo), "commit", "-qam", "change")
    git(str(repo), "checkout", "-q", "main")
    (repo / "other.txt").write_text("x")  # main moves on; must not appear
    git(str(repo), "add", ".")
    git(str(repo), "commit", "-qm", "main moves")
    git(str(repo), "checkout", "-q", "feature")
    monkeypatch.chdir(repo)
    code, captured = run(tmp_path, capsys, "--base", "main", "--field", "swift_files")
    assert code == 0
    assert captured.out == "mac/Sources/CastDomain/A.swift\n"
