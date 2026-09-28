from tools.gate.commits import Commit, check_format, check_tdd_order, parse_git_log


def commits(*messages):
    return [Commit(message) for message in messages]


def test_parse_git_log_splits_records_and_keeps_full_message():
    raw = "test(a): One\n\x1efeat(a): Two\n\nbody line\n\x1e"
    assert [c.message for c in parse_git_log(raw)] == ["test(a): One", "feat(a): Two\n\nbody line"]


def test_parse_git_log_of_empty_output_is_empty():
    assert parse_git_log("") == []


def test_tdd_order_accepts_test_before_feat_in_same_scope():
    assert check_tdd_order(commits("test(x): A", "feat(x): A")) == []


def test_tdd_order_rejects_feat_before_test():
    problems = check_tdd_order(commits("feat(x): A", "test(x): A"))
    assert problems == ["scope 'x': first feat precedes first test"]


def test_tdd_order_rejects_feat_without_any_test_for_scope():
    problems = check_tdd_order(commits("test(y): A", "feat(x): A"))
    assert problems == ["scope 'x': feat without a preceding test commit"]


def test_tdd_order_judges_each_scope_independently():
    ok = commits("test(a): A", "test(b): B", "feat(b): B", "feat(a): A")
    assert check_tdd_order(ok) == []


def test_tdd_order_ignores_refactor_docs_chore_and_unparsable_messages():
    ignored = commits("refactor(x): A", "docs(x): A", "chore(x): A", "whatever")
    assert check_tdd_order(ignored) == []


def test_tdd_order_later_feat_does_not_need_new_test_once_scope_started():
    assert check_tdd_order(commits("test(x): A", "feat(x): A", "feat(x): B")) == []


def test_format_accepts_all_allowed_types():
    types = ["test", "feat", "refactor", "fix", "docs", "chore", "build"]
    assert check_format(commits(*[f"{t}(tools): Name" for t in types])) == []


def test_format_rejects_unknown_type():
    assert check_format(commits("wip(tools): Name")) == [
        "'wip(tools): Name': not `type(scope): Name` with an allowed type"
    ]


def test_format_rejects_missing_scope():
    assert len(check_format(commits("feat: Name"))) == 1


def test_format_rejects_body():
    problems = check_format(commits("feat(tools): Name\n\nlonger explanation"))
    assert problems == ["'feat(tools): Name': message has more than one line"]


def test_format_rejects_trailer_in_full_message():
    problems = check_format(commits("feat(tools): Name\n\nCo-Authored-By: Someone <a@b.c>"))
    assert any("trailer" in p for p in problems)
    assert any("more than one line" in p for p in problems)


def test_format_ignores_trailing_newline():
    assert check_format(commits("feat(tools): Name\n")) == []
