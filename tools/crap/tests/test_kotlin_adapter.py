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
