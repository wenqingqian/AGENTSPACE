"""Deterministic sales reporting over SQLite."""

from .build import build_db, build_demo_db
from .report import report

__all__ = ["build_db", "build_demo_db", "report"]
__version__ = "1.0.0"
