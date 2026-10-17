"""Command line.

  python -m efsim run --mm inventory --seed 1         one run, prints its metrics
  python -m efsim study --out results                 the full study (tune, validate, test, stress)
  python -m efsim study --quick --out results-quick   a small version for a fast check
  python -m efsim report results                      charts + REPORT.md from a finished study
"""

from __future__ import annotations

import argparse
import json
import math
from pathlib import Path

from .config import BASE, STRESS, MMConfig, RunSpec


def main() -> None:
    p = argparse.ArgumentParser(prog="efsim")
    sub = p.add_subparsers(dest="cmd", required=True)
    r = sub.add_parser("run")
    r.add_argument("--mm", default="none", choices=["none", "fixed", "inventory"])
    r.add_argument("--scenario", default="base", choices=["base", *STRESS])
    r.add_argument("--seed", type=int, default=1)
    r.add_argument("--half-spread", type=float)
    r.add_argument("--skew", type=float)
    r.add_argument("--reference", choices=["catalog", "last", "ewma", "mid"])
    r.add_argument("--check", action="store_true", help="check engine invariants after every minute (slow)")
    s = sub.add_parser("study")
    s.add_argument("--out", default="results")
    s.add_argument("--procs", type=int)
    s.add_argument("--quick", action="store_true")
    rp = sub.add_parser("report")
    rp.add_argument("dir")
    a = p.parse_args()

    if a.cmd == "run":
        from .run import run_one

        mm = MMConfig(kind=a.mm)
        for k in ("half_spread", "skew", "reference"):
            if getattr(a, k) is not None:
                mm = mm.with_(**{k: getattr(a, k)})
        sc = BASE if a.scenario == "base" else STRESS[a.scenario]
        out = run_one(RunSpec(sc, mm, a.seed, check_invariants=a.check))
        print(json.dumps({k: (None if isinstance(v, float) and math.isnan(v) else v) for k, v in out.items()}, indent=2))
    elif a.cmd == "study":
        from .experiment import run_study

        run_study(Path(a.out), procs=a.procs, quick=a.quick)
        from .report import write_report

        write_report(Path(a.out))
    elif a.cmd == "report":
        from .report import write_report

        write_report(Path(a.dir))


if __name__ == "__main__":
    main()
