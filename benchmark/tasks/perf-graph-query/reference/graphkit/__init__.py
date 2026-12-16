"""Directed graph reachability and shortest-path queries."""

from .batch import run_batch
from .graph import Graph

__all__ = ["Graph", "run_batch"]
__version__ = "1.0.0"
