import os

from tools.quiet.mutation import main, survivors_from_muter, survivors_from_pit

FIXTURES = os.path.join(os.path.dirname(__file__), "fixtures")


def fixture_path(name):
    return os.path.join(FIXTURES, name)


def fixture(name):
    with open(fixture_path(name), encoding="utf-8") as handle:
        return handle.read()


def test_muter_survivor_becomes_file_line_mutator():
    assert survivors_from_muter(fixture("muter_survived.txt")) == ["L.swift:2 RelationalOperatorReplacement"]


def test_muter_ignores_killed_mutants():
    text = (
        "File        Applied Mutation Operator       Mutation Test Result\n"
        "----        -------------------------       --------------------\n"
        "L.swift:2   RelationalOperatorReplacement   mutant killed (runtime error)\n"
        "A/B.swift:14   RemoveSideEffects   mutant survived\n"
        "A/C.swift:3   ChangeLogicalConnector   mutant killed (build error)\n"
    )
    assert survivors_from_muter(text) == ["A/B.swift:14 RemoveSideEffects"]


def test_pit_survived_and_no_coverage_are_listed_with_package_path():
    lines = survivors_from_pit(fixture("pit_mutations.xml"))
    assert lines == [
        "com/tvcast/protocol/Seq.kt:12 ConditionalsBoundaryMutator",
        "com/tvcast/protocol/Header.kt:30 NullReturnValsMutator",
    ]


def test_pit_class_without_package_uses_bare_file_name():
    xml = (
        "<mutations><mutation status='SURVIVED'><sourceFile>A.kt</sourceFile><mutatedClass>A</mutatedClass>"
        "<lineNumber>1</lineNumber><mutator>x.y.MathMutator</mutator></mutation></mutations>"
    )
    assert survivors_from_pit(xml) == ["A.kt:1 MathMutator"]


def test_cli_prints_only_survivor_lines(capsys):
    code = main(["--format", "pit", fixture_path("pit_mutations.xml")])
    assert code == 0
    assert capsys.readouterr().out.splitlines() == [
        "com/tvcast/protocol/Seq.kt:12 ConditionalsBoundaryMutator",
        "com/tvcast/protocol/Header.kt:30 NullReturnValsMutator",
    ]


def test_cli_missing_file_is_a_usage_error(capsys):
    assert main(["--format", "muter", "/no/such/file"]) == 2


def test_cli_glob_without_match_prints_nothing_and_succeeds(capsys):
    assert main(["--format", "pit", "/no/such/dir/*.xml"]) == 0
    assert capsys.readouterr().out == ""
