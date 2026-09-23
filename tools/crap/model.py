"""Shared data shapes between the Swift and Kotlin adapters."""

from dataclasses import dataclass


@dataclass(frozen=True)
class FunctionMetric:
    file: str
    function: str
    start_line: int
    end_line: int
    comp: float
    cov: float
