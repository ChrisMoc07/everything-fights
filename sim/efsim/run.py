"""Run one simulation."""

from __future__ import annotations

import time
from typing import Any

from .bridge import EngineBridge
from .config import RunSpec
from .world import Simulation


def run_one(spec: RunSpec, bridge: EngineBridge | None = None) -> dict[str, Any]:
    own = bridge is None
    b = bridge or EngineBridge()
    try:
        t0 = time.perf_counter()
        out = Simulation(spec, b).run()
        out["runtime_s"] = round(time.perf_counter() - t0, 3)
        return out
    finally:
        if own:
            b.close()
