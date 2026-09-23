"""The CRAP (Change Risk Anti-Patterns) formula.

CRAP(m) = comp(m)^2 * (1 - cov(m))^3 + comp(m)

comp is cyclomatic complexity, cov is line coverage in [0, 1].
"""


def crap_score(comp: float, cov: float) -> float:
    return comp * comp * (1 - cov) ** 3 + comp
