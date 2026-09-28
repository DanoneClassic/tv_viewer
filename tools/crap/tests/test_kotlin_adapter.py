import os

from tools.crap.kotlin_adapter import metrics_from_jacoco_xml, parse_jacoco_xml

FIXTURE = os.path.join(os.path.dirname(__file__), "fixtures", "kotlin", "jacocoTestReport.xml")


def _xml_text():
    with open(FIXTURE, encoding="utf-8") as handle:
        return handle.read()


def test_parse_jacoco_xml_reads_methods_with_complexity_and_line_counters():
    methods = parse_jacoco_xml(_xml_text())
    by_name = {m.name: m for m in methods}
    assert by_name["addTwo"].complexity_missed == 0
    assert by_name["addTwo"].complexity_covered == 1
    assert by_name["classify"].complexity_missed == 1
    assert by_name["classify"].complexity_covered == 3
    assert by_name["neverCalled"].line_missed == 4
    assert by_name["neverCalled"].line_covered == 0


def test_parse_jacoco_xml_reads_the_class_source_file_and_package():
    methods = parse_jacoco_xml(_xml_text())
    addTwo = next(m for m in methods if m.name == "addTwo")
    assert addTwo.file == "com/tvcast/fixture/Fixture.kt"
    assert addTwo.line == 3


def test_metrics_from_jacoco_xml_computes_comp_and_cov():
    metrics = metrics_from_jacoco_xml(_xml_text())
    by_name = {m.function: m for m in metrics}

    add_two = by_name["addTwo"]
    assert add_two.comp == 1
    assert add_two.cov == 1.0

    classify = by_name["classify"]
    assert classify.comp == 4  # missed(1) + covered(3)
    assert round(classify.cov, 3) == round(4 / 6, 3)  # covered(4) / (missed(2)+covered(4))

    never_called = by_name["neverCalled"]
    assert never_called.comp == 2
    assert never_called.cov == 0.0


def test_method_with_zero_lines_gets_full_coverage():
    metrics = metrics_from_jacoco_xml(_xml_text())
    by_name = {m.function: m for m in metrics}
    no_branch = by_name["fullyCoveredNoBranch"]
    assert no_branch.comp == 1
    assert no_branch.cov == 1.0


def test_method_end_line_extends_to_just_before_the_next_method_in_the_class():
    # Reproduces the bug: with end_line == start_line, an edit anywhere in
    # a method's body except its very first line is invisible to
    # --changed-since. `classify` starts at line 8 and the next method
    # (`neverCalled`) starts at line 20, so classify's body spans 8..19.
    methods = parse_jacoco_xml(_xml_text())
    by_name = {m.name: m for m in methods}
    assert by_name["addTwo"].end_line == 7  # up to just before classify (line 8)
    assert by_name["classify"].end_line == 19  # up to just before neverCalled (line 20)


def test_last_method_in_a_class_falls_back_to_its_own_start_line_when_no_better_bound_exists():
    # `fullyCoveredNoBranch` (line 28) is the last method in the class, so
    # there is no next-sibling line to bound it. The fixture's
    # <sourcefile> only lists covered lines up to 8, which is below the
    # method's own start line, so the approximation falls back to the
    # method's start line rather than shrinking below it.
    methods = parse_jacoco_xml(_xml_text())
    by_name = {m.name: m for m in methods}
    last_method = by_name["fullyCoveredNoBranch"]
    assert last_method.end_line == last_method.line == 28
