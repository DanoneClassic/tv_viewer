"""Corrects Muter's plain report for mutants Muter never applied.

Muter 16 lists some mutants without writing their schema into the sources
(see mac/scripts/muter-test.sh). Their runs test unmodified code, so Muter
reports them as "survived". muter-test.sh records their ids
(<File>_<line>_<column>_<offset>); this module takes them out of the score.
"""
import re
from typing import Dict, Iterable, List, Optional

ROW = re.compile(r"^(\w+\.swift:\d+)\s+(\w+)\s+(\S.*?)\s*$", re.MULTILINE)
MUTANT_ID = re.compile(r"^(\w+?)_(\d+)_\d+_\d+$")


def classify(muter_result: str) -> str:
    if muter_result.startswith("mutant killed"):
        return "killed"
    if muter_result == "mutant survived":
        return "survived"
    return "excluded"  # build errors: Muter leaves them out of its score too


def parse_rows(report: str) -> List[Dict[str, str]]:
    return [
        {"location": loc, "operator": op, "muter_result": res, "outcome": classify(res)}
        for loc, op, res in ROW.findall(report)
        if res.startswith("mutant") or "error" in res
    ]


def location_of(mutant_id: str) -> Optional[str]:
    match = MUTANT_ID.match(mutant_id)
    return f"{match.group(1)}.swift:{match.group(2)}" if match else None


def mark_not_applied(mutants: List[Dict[str, str]], not_applied: Iterable[str]) -> None:
    # Each id takes exactly one survived row at its line: a line can hold a
    # killed mutant and a dropped one (e.g. RemoveSideEffects plus `==`).
    for location in filter(None, map(location_of, not_applied)):
        row = next((m for m in mutants
                    if m["location"] == location and m["outcome"] == "survived"), None)
        if row is not None:
            row["outcome"] = "not_applied"


def count(mutants: List[Dict[str, str]], outcome: str) -> int:
    return sum(1 for m in mutants if m["outcome"] == outcome)


MAX_NOT_APPLIED_SHARE = 0.20


def warnings_for(not_applied: List[str], total: int, verified_text: str) -> List[str]:
    # Taking mutants out of the score is only safe while they are few and a
    # human has confirmed the tests kill them (reports/mutation/equivalent.md).
    warnings = []
    share = len(not_applied) / total
    if share > MAX_NOT_APPLIED_SHARE:
        warnings.append(f"{len(not_applied)} of {total} mutants ({share:.0%}) were not applied"
                        f" by Muter, more than {MAX_NOT_APPLIED_SHARE:.0%}; the adjusted score"
                        " rests on few mutants")
    unverified = [m for m in not_applied if m not in verified_text]
    if unverified:
        warnings.append("not applied and not verified by hand in equivalent.md: "
                        + ", ".join(unverified))
    return warnings


def summarize(report: str, not_applied: Iterable[str], verified_text: str = "") -> dict:
    mutants = parse_rows(report)
    if not mutants:
        raise ValueError("no mutant rows in the Muter report")
    not_applied = list(not_applied)
    mark_not_applied(mutants, not_applied)
    killed, survived = count(mutants, "killed"), count(mutants, "survived")
    tested = killed + survived
    return {
        "killed": killed,
        "survived": survived,
        "not_applied": count(mutants, "not_applied"),
        "excluded": count(mutants, "excluded"),
        "score": round(100.0 * killed / tested, 2) if tested else None,
        "warnings": warnings_for(not_applied, len(mutants), verified_text) if not_applied else [],
        "mutants": mutants,
    }


def render(summary: dict) -> str:
    tested = summary["killed"] + summary["survived"]
    lines = [f"mutation-mac: adjusted mutation score {summary['killed']}/{tested}"
             f" = {summary['score']}%"]
    for outcome, label in (("not_applied", "not applied by Muter (left out of the score)"),
                           ("survived", "survived")):
        locations = [m["location"] for m in summary["mutants"] if m["outcome"] == outcome]
        if locations:
            lines.append(f"mutation-mac: {len(locations)} {label}: {', '.join(locations)}")
    lines.extend(f"mutation-mac: WARNING {w}" for w in summary["warnings"])
    return "\n".join(lines)
