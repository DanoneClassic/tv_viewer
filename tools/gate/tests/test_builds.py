import json
import os

from tools.gate.builds import check_arch, check_crap, check_mutation, check_tests

FIXTURES = os.path.join(os.path.dirname(__file__), "fixtures")


def fixture(name):
    with open(os.path.join(FIXTURES, name), encoding="utf-8") as handle:
        return handle.read()


def test_tests_pass_when_exit_status_is_zero():
    check = check_tests({"test-tools": fixture("pytest_pass.log")}, {"test-tools": 0})
    assert (check.status, check.details) == ("pass", [])


def test_tests_fail_when_exit_status_is_nonzero_and_name_the_target():
    check = check_tests({"test-tools": fixture("pytest_pass.log")}, {"test-tools": 1})
    assert check.status == "fail"
    assert check.details == ["test-tools: exit status 1"]


def test_tests_without_status_fall_back_to_the_log_and_fail_on_failures():
    check = check_tests({"test-tools": fixture("pytest_fail.log")}, {})
    assert check.status == "fail"
    assert check.details[0].startswith("test-tools: ")


def test_tests_without_status_pass_on_a_clean_log():
    assert check_tests({"test-tools": fixture("pytest_pass.log")}, {}).status == "pass"


def test_tests_fail_when_no_results_exist_at_all():
    check = check_tests({}, {})
    assert (check.status, check.details) == ("fail", ["no test results found"])


def test_arch_passes_on_exit_zero_and_fails_otherwise():
    assert check_arch(0).status == "pass"
    assert check_arch(1).details == ["make arch exit status 1"]


def test_arch_fails_when_never_run():
    assert check_arch(None).details == ["no arch result (run with --run)"]


def rows(*specs):
    return [
        {"file": f, "function": fn, "crap": crap, "changed": changed, "allowlisted": allow}
        for f, fn, crap, changed, allow in specs
    ]


def test_crap_skipped_when_no_report_exists():
    assert check_crap({}).status == "skipped"


def test_crap_passes_within_thresholds():
    report = {"m": rows(("a.swift", "a()", 30, False, False), ("b.swift", "b()", 15, True, False))}
    assert check_crap(report).status == "pass"


def test_crap_fails_over_30_anywhere():
    report = {"m": rows(("a.swift", "a()", 30.5, False, False))}
    assert check_crap(report).details == ["a.swift a(): CRAP 30.5 > 30"]


def test_crap_fails_over_15_for_changed_functions():
    report = {"m": rows(("a.swift", "a()", 15.5, True, False))}
    assert check_crap(report).details == ["a.swift a(): CRAP 15.5 > 15 (changed)"]


def test_crap_ignores_allowlisted_functions():
    report = {"m": rows(("a.swift", "a()", 99, True, True))}
    assert check_crap(report).status == "pass"


def test_crap_reads_the_real_report_format():
    check = check_crap({"crap_mac.json": json.loads(fixture("crap_mac.json"))})
    assert check.status == "fail"
    assert check.details == ["Sources/CastDomain/C.swift c(): CRAP 738.0 > 30"]


def test_mutation_skipped_without_reports():
    assert check_mutation({}, {}).status == "skipped"


def test_mutation_pit_below_threshold_names_module_and_score():
    check = check_mutation({}, {"tv/protocol/build/reports/pitest/mutations.xml": fixture("pit_mutations.xml")})
    assert check.status == "fail"
    assert check.details == ["tv/protocol: mutation score 33% < 85%"]


def test_mutation_pit_adapter_module_uses_the_lower_threshold():
    xml = fixture("pit_mutations.xml")
    check = check_mutation({}, {"tv/platform/build/reports/pitest/mutations.xml": xml})
    assert check.details == ["tv/platform: mutation score 33% < 70%"]


def test_mutation_pit_boundary_score_passes():
    xml = "<mutations>" + "<mutation status='KILLED'/>" * 7 + "<mutation status='SURVIVED'/>" * 3 + "</mutations>"
    assert check_mutation({}, {"tv/platform/build/reports/pitest/mutations.xml": xml}).status == "pass"
    assert check_mutation({}, {"tv/domain/build/reports/pitest/mutations.xml": xml}).status == "fail"


def test_mutation_pit_ignores_non_viable_mutants():
    xml = "<mutations><mutation status='KILLED'/><mutation status='NON_VIABLE'/></mutations>"
    assert check_mutation({}, {"tv/domain/build/reports/pitest/mutations.xml": xml}).status == "pass"


def test_mutation_muter_groups_files_by_layer():
    check = check_mutation({"reports/mutation/mac/report.txt": fixture("muter_report.txt")}, {})
    assert check.status == "fail"
    assert check.details == ["mac domain/protocol: mutation score 77% < 85%"]


def test_mutation_muter_adapters_at_threshold_pass():
    text = "Sources/CastInfrastructure/Net.swift   10   70\n"
    assert check_mutation({"r.txt": text}, {}).status == "pass"


def test_tests_fail_when_log_has_no_test_summary():
    check = check_tests({"test-mac": "error: build failed\n"}, {})
    assert (check.status, check.details) == ("fail", ["test-mac: no test summary in log"])


def test_crap_fails_when_target_failed_without_a_report():
    assert check_crap({}, status=2).details == ["make crap exit status 2 and no report"]


def test_crap_without_report_or_status_fails_only_when_required():
    assert check_crap({}, status=None, required=True).status == "fail"
    assert check_crap({}, status=None).status == "skipped"
    assert check_crap({}, status=0, required=True).status == "skipped"


def test_mutation_fails_when_target_failed_without_a_report():
    assert check_mutation({}, {}, status=3).details == ["make mutation exit status 3 and no report"]


def test_mutation_without_report_or_status_fails_only_when_required():
    assert check_mutation({}, {}, status=None, required=True).status == "fail"
    assert check_mutation({}, {}, status=None).status == "skipped"


def test_mutation_muter_report_without_score_table_fails():
    text = fixture("muter_real_no_mutants.txt")
    check = check_mutation({"r.txt": text}, {})
    assert check.details == ["mac: no mutation score table in Muter report"]
