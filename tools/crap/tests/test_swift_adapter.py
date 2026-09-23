import os

from tools.crap.swift_adapter import (
    line_coverage_for_span,
    metrics_from_lizard_and_codecov,
    parse_codecov_json,
    parse_lizard_csv,
)

FIXTURES = os.path.join(os.path.dirname(__file__), "fixtures", "swift")


def _lizard_csv():
    with open(os.path.join(FIXTURES, "Sources", "FixtureLib", "FixtureLib.swift"), encoding="utf-8") as handle:
        source = handle.read()
    assert "func addTwo" in source  # sanity: fixture source is the real file
    csv_path = os.path.join(FIXTURES, "lizard.csv")
    with open(csv_path, encoding="utf-8") as handle:
        return handle.read()


def test_parse_lizard_csv_reads_function_complexity_and_span():
    functions = parse_lizard_csv(_lizard_csv())
    by_name = {f.function: f for f in functions}
    assert by_name["addTwo"].comp == 1
    assert by_name["classify"].comp == 4
    assert by_name["classify"].start_line == 5
    assert by_name["classify"].end_line == 15
    assert by_name["neverCalled"].comp == 2


def test_lizard_csv_excludes_test_sources():
    csv_text = (
        '1,1,5,0,1,"foo@1-1@Sources/A.swift","Sources/A.swift","foo","foo",1,1\n'
        '1,1,5,0,1,"bar@1-1@Tests/ATests.swift","Tests/ATests.swift","bar","bar",1,1\n'
    )
    functions = parse_lizard_csv(csv_text)
    assert [f.function for f in functions] == ["foo"]


def test_parse_codecov_json_reads_functions_with_regions():
    with open(os.path.join(FIXTURES, "codecov.json"), encoding="utf-8") as handle:
        text = handle.read()
    functions = parse_codecov_json(text)
    names = {f.name for f in functions}
    assert "$s10FixtureLib8classifyySSSiF" in names


def test_line_coverage_uses_the_smallest_enclosing_region():
    # classify(): lines 6-9 (negative/zero branches) are exercised by the
    # fixture's tests, lines 10-14 (small/large branches) are not.
    regions = [
        (5, 42, 15, 2, 2, 0, 0, 0),
        (6, 8, 6, 13, 2, 0, 0, 0),
        (6, 14, 8, 6, 1, 0, 0, 0),
        (8, 15, 8, 21, 1, 0, 0, 0),
        (8, 22, 10, 6, 1, 0, 0, 0),
        (10, 15, 10, 21, 0, 0, 0, 0),
        (10, 22, 12, 6, 0, 0, 0, 0),
        (12, 12, 14, 6, 0, 0, 0, 0),
    ]
    cov = line_coverage_for_span(regions, start_line=5, end_line=15)
    assert round(cov, 3) == round(6 / 11, 3)


def test_line_coverage_is_full_when_the_only_region_is_executed():
    assert line_coverage_for_span([(1, 47, 3, 2, 1, 0, 0, 0)], start_line=1, end_line=3) == 1.0


def test_line_coverage_is_zero_when_never_executed():
    regions = [
        (17, 42, 22, 2, 0, 0, 0, 0),
        (18, 8, 18, 15, 0, 0, 0, 0),
    ]
    assert line_coverage_for_span(regions, start_line=17, end_line=22) == 0.0


def test_metrics_from_lizard_and_codecov_matches_by_file_and_line_span():
    metrics = metrics_from_lizard_and_codecov(_lizard_csv(), open(os.path.join(FIXTURES, "codecov.json"), encoding="utf-8").read())
    by_name = {m.function: m for m in metrics}
    assert by_name["addTwo"].cov == 1.0
    assert round(by_name["classify"].cov, 3) == round(6 / 11, 3)
    assert by_name["neverCalled"].cov == 0.0
