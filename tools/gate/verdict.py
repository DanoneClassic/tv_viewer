"""Verdict assembly. `skipped` (nothing to check yet) never rejects; `fail` always does."""

from dataclasses import dataclass, field
from typing import Dict, List


@dataclass(frozen=True)
class Check:
    status: str  # "pass" | "fail" | "skipped"
    details: List[str] = field(default_factory=list)


def build_verdict(checks: Dict[str, Check]) -> dict:
    reasons = [f"{name}: {detail}" for name, check in checks.items() if check.status == "fail" for detail in check.details]
    failed = any(check.status == "fail" for check in checks.values())
    return {
        "verdict": "REJECT" if failed else "APPROVE",
        "reasons": reasons,
        "checks": {name: {"status": c.status, "details": list(c.details)} for name, c in checks.items()},
    }
