from tools.gate.verdict import Check, build_verdict


def test_approve_when_no_check_fails_and_skipped_counts_as_ok():
    verdict = build_verdict({"a": Check("pass", []), "b": Check("skipped", ["no report"])})
    assert verdict["verdict"] == "APPROVE"
    assert verdict["reasons"] == []
    assert verdict["checks"] == {
        "a": {"status": "pass", "details": []},
        "b": {"status": "skipped", "details": ["no report"]},
    }


def test_reject_lists_reasons_prefixed_by_check_in_input_order():
    verdict = build_verdict({"tdd": Check("fail", ["x", "y"]), "arch": Check("fail", ["z"]), "ok": Check("pass", [])})
    assert verdict["verdict"] == "REJECT"
    assert verdict["reasons"] == ["tdd: x", "tdd: y", "arch: z"]
