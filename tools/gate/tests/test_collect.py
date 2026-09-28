import json
import os

from tools.gate.collect import collect_reports


def write(root, relative, text):
    path = os.path.join(str(root), relative)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as handle:
        handle.write(text)


def test_empty_root_yields_empty_inputs(tmp_path):
    found = collect_reports(str(tmp_path))
    assert (found.test_logs, found.statuses, found.crap, found.muter, found.pit) == ({}, {}, {}, {}, {})


def test_collects_test_logs_by_target_name_and_ignores_other_logs(tmp_path):
    write(tmp_path, "reports/test-tools.log", "ok")
    write(tmp_path, "reports/crap-mac-test.log", "not a test target")
    assert collect_reports(str(tmp_path)).test_logs == {"test-tools": "ok"}


def test_collects_recorded_statuses(tmp_path):
    write(tmp_path, "reports/gate/status.json", json.dumps({"arch": 0, "test-tools": 1}))
    assert collect_reports(str(tmp_path)).statuses == {"arch": 0, "test-tools": 1}


def test_collects_crap_json_per_report(tmp_path):
    write(tmp_path, "reports/crap/tv/crap.json", "[]")
    assert collect_reports(str(tmp_path)).crap == {"reports/crap/tv/crap.json": []}


def test_collects_muter_and_both_pit_layouts(tmp_path):
    write(tmp_path, "reports/mutation/mac/report.txt", "muter")
    write(tmp_path, "tv/domain/build/reports/pitest/mutations.xml", "a")
    write(tmp_path, "tv/domain/build/reports/pitest/202601/mutations.xml", "b")
    found = collect_reports(str(tmp_path))
    assert found.muter == {"reports/mutation/mac/report.txt": "muter"}
    assert found.pit == {
        "tv/domain/build/reports/pitest/mutations.xml": "a",
        "tv/domain/build/reports/pitest/202601/mutations.xml": "b",
    }
