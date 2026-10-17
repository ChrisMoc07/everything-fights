"""The study: tune on one set of seeds, choose on another, report on untouched seeds.

Protocol (fixed before any results were looked at; see docs/sim-protocol.md):
  * TUNE seeds pick the best 3 settings of each strategy by the objective below.
  * VALIDATE seeds pick 1 winner per strategy from those 3.
  * TEST seeds (never used for any choice) compare no-MM, fixed-spread and inventory-aware.
  * STRESS scenarios rerun the three chosen conditions on separate seeds.

Objective: maximize buyer access W = (collector completion + impatient fill rate) / 2, subject to
  * median mark-to-last P&L >= 0 (the strategy pays for itself), and
  * 90th-percentile max drawdown <= 25% of capital.
If no setting meets the limits, the one with the smallest limit violation is chosen and the
report says the strategy is not viable under those limits.
"""

from __future__ import annotations

import hashlib
import itertools
import json
import math
import multiprocessing as mp
import os
import subprocess
import sys
import time
from dataclasses import asdict
from pathlib import Path
from typing import Any, Callable

import numpy as np

from .bridge import EngineBridge
from .config import BASE, STRESS, MMConfig, RunSpec, Scenario
from .run import run_one

TUNE_SEEDS = list(range(0, 10))
VALIDATE_SEEDS = list(range(100, 110))
TEST_SEEDS = list(range(1000, 1040))
STRESS_SEEDS = list(range(2000, 2016))

MAX_DD = 0.25

GRID_FIXED = [
    MMConfig(kind="fixed", half_spread=h, reference=r) for h in (0.05, 0.10, 0.20) for r in ("ewma", "mid", "last")
]
GRID_INVENTORY = [
    MMConfig(kind="inventory", half_spread=h, skew=k, reference=r)
    for h in (0.05, 0.10, 0.20)
    for k in (0.15, 0.35, 0.60)
    for r in ("ewma", "mid")
]

# ------------------------------------------------------------------ parallel runs

_bridge: EngineBridge | None = None


def _worker(args: tuple[dict, dict, int, bool]) -> dict[str, Any]:
    global _bridge
    sc_d, mm_d, seed, series = args
    if _bridge is None:
        _bridge = EngineBridge()
    sc = _scenario_from_dict(sc_d)
    mm = MMConfig(**mm_d)
    out = run_one(RunSpec(sc, mm, seed, record_series=series), _bridge)
    out.update({"scenario": sc.name, "mm": mm.label(), "mm_kind": mm.kind, "seed": seed})
    if not series:
        for k in [k for k in out if k.startswith("_")]:
            out.pop(k)
    return out


def _scenario_from_dict(d: dict) -> Scenario:
    from .config import MarketSpec, Shock

    d = dict(d)
    d["markets"] = tuple(MarketSpec(**m) for m in d["markets"])
    d["shocks"] = tuple(Shock(**s) for s in d["shocks"])
    d["collector_set_size"] = tuple(d["collector_set_size"])
    d["collector_patience_days"] = tuple(d["collector_patience_days"])
    return Scenario(**d)


def run_many(jobs: list[tuple[Scenario, MMConfig, int, bool]], procs: int, progress: Callable[[str], None]) -> list[dict]:
    payload = [(asdict(sc), asdict(mm), seed, series) for sc, mm, seed, series in jobs]
    out: list[dict] = []
    t0 = time.time()
    with mp.get_context("spawn").Pool(procs) as pool:
        for i, r in enumerate(pool.imap_unordered(_worker, payload, chunksize=1), 1):
            out.append(r)
            if i % 20 == 0 or i == len(payload):
                progress(f"  {i}/{len(payload)} runs ({time.time() - t0:.0f}s)")
    return out


# ------------------------------------------------------------------ scoring

def welfare(r: dict) -> float:
    return (r["collector_completion"] + r["impatient_fill"]) / 2


def score_config(rows: list[dict], capital: int) -> dict[str, float]:
    w = float(np.nanmean([welfare(r) for r in rows]))
    pnl = float(np.median([r["mm_pnl_mark_last"] for r in rows]))
    dd90 = float(np.percentile([r["mm_max_drawdown"] for r in rows], 90))
    violation = max(0.0, -pnl / capital) + max(0.0, dd90 - MAX_DD)
    return {"welfare": w, "median_pnl_last": pnl, "p90_drawdown": dd90, "violation": violation, "feasible": violation == 0}


def rank(configs: list[MMConfig], rows: list[dict]) -> list[tuple[MMConfig, dict]]:
    scored = []
    for c in configs:
        mine = [r for r in rows if r["mm"] == c.label()]
        scored.append((c, score_config(mine, c.capital)))
    # feasible first by welfare; then infeasible by smallest violation
    return sorted(scored, key=lambda x: (not x[1]["feasible"], -x[1]["welfare"] if x[1]["feasible"] else x[1]["violation"]))


# ------------------------------------------------------------------ statistics

METRICS_FOR_DELTA = [
    "collector_completion",
    "impatient_fill",
    "player_price_index",
    "explorer_sell_through",
    "two_sided_time",
    "median_rel_spread",
    "unfilled_demand_units",
    "trade_volatility",
]


def paired_delta(base: dict[int, dict], other: dict[int, dict], metric: str, seed: int = 7, n_boot: int = 5000) -> dict:
    seeds = sorted(set(base) & set(other))
    d = np.array([other[s][metric] - base[s][metric] for s in seeds], dtype=float)
    d = d[~np.isnan(d)]
    if len(d) == 0:
        return {"mean": math.nan, "lo": math.nan, "hi": math.nan, "n": 0}
    rng = np.random.default_rng(seed)
    boots = rng.choice(d, size=(n_boot, len(d)), replace=True).mean(axis=1)
    return {"mean": float(d.mean()), "lo": float(np.percentile(boots, 2.5)), "hi": float(np.percentile(boots, 97.5)), "n": int(len(d))}


def summary_stats(vals: list[float]) -> dict:
    a = np.array([v for v in vals if v is not None and not (isinstance(v, float) and math.isnan(v))], dtype=float)
    if len(a) == 0:
        return {"mean": math.nan, "p10": math.nan, "median": math.nan, "p90": math.nan}
    return {"mean": float(a.mean()), "p10": float(np.percentile(a, 10)), "median": float(np.median(a)), "p90": float(np.percentile(a, 90))}


# ------------------------------------------------------------------ provenance

def code_version() -> dict[str, str]:
    root = Path(__file__).resolve().parents[2]
    h = hashlib.sha256()
    files = sorted(list((root / "server" / "src" / "engine").glob("*.ts")) + [root / "server" / "src" / "sim" / "bridge.ts"] + sorted((root / "sim" / "efsim").glob("*.py")))
    for f in files:
        h.update(f.name.encode())
        h.update(f.read_bytes())
    commit = ""
    try:
        commit = subprocess.run(["git", "rev-parse", "HEAD"], cwd=root, capture_output=True, text=True, timeout=5).stdout.strip()
    except Exception:
        pass
    return {"source_sha256": h.hexdigest(), "git_commit": commit or "unknown", "python": sys.version.split()[0]}


# ------------------------------------------------------------------ the study

def run_study(out_dir: Path, procs: int | None = None, quick: bool = False, log: Callable[[str], None] = print) -> dict:
    out_dir.mkdir(parents=True, exist_ok=True)
    procs = procs or max(1, (os.cpu_count() or 2))
    tune, val, test, stress = TUNE_SEEDS, VALIDATE_SEEDS, TEST_SEEDS, STRESS_SEEDS
    grid_f, grid_i = GRID_FIXED, GRID_INVENTORY
    if quick:
        tune, val, test, stress = tune[:3], val[:3], test[:6], stress[:3]
        grid_f, grid_i = grid_f[::4], grid_i[::6]

    manifest = {
        "protocol": __doc__,
        "code": code_version(),
        "seeds": {"tune": tune, "validate": val, "test": test, "stress": stress},
        "base_scenario": asdict(BASE),
        "stress_scenarios": {k: asdict(v) for k, v in STRESS.items()},
        "grid_fixed": [asdict(c) for c in grid_f],
        "grid_inventory": [asdict(c) for c in grid_i],
        "quick": quick,
        "started": time.strftime("%Y-%m-%d %H:%M:%S"),
    }
    t0 = time.time()

    log(f"[1/4] tuning {len(grid_f) + len(grid_i)} settings on {len(tune)} seeds")
    tune_rows = run_many([(BASE, c, s, False) for c in grid_f + grid_i for s in tune], procs, log)
    top_f = [c for c, _ in rank(grid_f, tune_rows)[:3]]
    top_i = [c for c, _ in rank(grid_i, tune_rows)[:3]]

    log(f"[2/4] validating the top 3 of each on {len(val)} seeds")
    val_rows = run_many([(BASE, c, s, False) for c in top_f + top_i for s in val], procs, log)
    best_f, best_f_score = rank(top_f, val_rows)[0]
    best_i, best_i_score = rank(top_i, val_rows)[0]
    chosen = {"no-mm": MMConfig(kind="none"), "fixed": best_f, "inventory": best_i}
    log(f"      chosen: {best_f.label()} | {best_i.label()}")

    log(f"[3/4] test: 3 conditions on {len(test)} untouched seeds")
    test_rows = run_many([(BASE, c, s, True) for c in chosen.values() for s in test], procs, log)

    log(f"[4/4] stress: {len(STRESS)} scenarios x 3 conditions on {len(stress)} seeds")
    stress_rows = run_many([(sc, c, s, False) for sc in STRESS.values() for c in chosen.values() for s in stress], procs, log)

    # ---- analysis
    def by_seed(rows, label, scen="base"):
        return {r["seed"]: r for r in rows if r["mm"] == label and r["scenario"] == scen}

    analysis: dict[str, Any] = {"chosen": {k: v.label() for k, v in chosen.items()}}
    analysis["tuning"] = {
        "fixed": [{"config": c.label(), **s} for c, s in rank(grid_f, tune_rows)],
        "inventory": [{"config": c.label(), **s} for c, s in rank(grid_i, tune_rows)],
    }
    analysis["validation"] = {
        "fixed": [{"config": c.label(), **s} for c, s in rank(top_f, val_rows)],
        "inventory": [{"config": c.label(), **s} for c, s in rank(top_i, val_rows)],
    }
    base_t = by_seed(test_rows, chosen["no-mm"].label())
    analysis["test"] = {}
    for name, cfg in chosen.items():
        rows = list(by_seed(test_rows, cfg.label()).values())
        entry: dict[str, Any] = {"config": cfg.label(), "n": len(rows)}
        for m in METRICS_FOR_DELTA + ["mm_pnl_mark_last", "mm_pnl_liquidation", "mm_realized", "mm_max_drawdown",
                                      "mm_trades", "player_buys_from_mm_share", "mm_reduce_only", "mm_limit_breaches",
                                      "invariant_violations", "orders_rejected"]:
            entry[m] = summary_stats([r[m] for r in rows])
        if name != "no-mm":
            entry["delta_vs_no_mm"] = {m: paired_delta(base_t, by_seed(test_rows, cfg.label()), m) for m in METRICS_FOR_DELTA}
        analysis["test"][name] = entry
    analysis["stress"] = {}
    for sname in STRESS:
        b = by_seed(stress_rows, chosen["no-mm"].label(), sname)
        analysis["stress"][sname] = {}
        for name, cfg in chosen.items():
            o = by_seed(stress_rows, cfg.label(), sname)
            rows = list(o.values())
            e: dict[str, Any] = {
                "welfare": summary_stats([welfare(r) for r in rows]),
                "player_price_index": summary_stats([r["player_price_index"] for r in rows]),
                "mm_pnl_mark_last": summary_stats([r["mm_pnl_mark_last"] for r in rows]),
                "mm_max_drawdown": summary_stats([r["mm_max_drawdown"] for r in rows]),
            }
            if name != "no-mm":
                e["delta_completion"] = paired_delta(b, o, "collector_completion")
                e["delta_fill"] = paired_delta(b, o, "impatient_fill")
                e["delta_price_index"] = paired_delta(b, o, "player_price_index")
            analysis["stress"][sname][name] = e

    manifest["finished"] = time.strftime("%Y-%m-%d %H:%M:%S")
    manifest["runtime_s"] = round(time.time() - t0, 1)
    manifest["runs"] = len(tune_rows) + len(val_rows) + len(test_rows) + len(stress_rows)

    # ---- save everything
    def dump_rows(name: str, rows: list[dict]):
        keys = sorted({k for r in rows for k in r if not k.startswith("_")})
        with open(out_dir / name, "w", encoding="utf-8") as f:
            f.write(",".join(keys) + "\n")
            for r in sorted(rows, key=lambda r: (r["scenario"], r["mm"], r["seed"])):
                f.write(",".join(_csv(r.get(k)) for k in keys) + "\n")

    dump_rows("tune_runs.csv", tune_rows)
    dump_rows("validate_runs.csv", val_rows)
    dump_rows("test_runs.csv", test_rows)
    dump_rows("stress_runs.csv", stress_rows)
    series = {
        r["mm"] + f"|{r['seed']}": {"liq": r["_series_mm_liq"], "inv": r["_series_mm_inv"]}
        for r in test_rows
        if r["mm_kind"] != "none"
    }
    (out_dir / "test_series.json").write_text(json.dumps(series))
    (out_dir / "analysis.json").write_text(json.dumps(analysis, indent=2, default=_json_default))
    (out_dir / "manifest.json").write_text(json.dumps(manifest, indent=2, default=_json_default))
    log(f"done: {manifest['runs']} runs in {manifest['runtime_s']}s -> {out_dir}")
    return analysis


def _csv(v: Any) -> str:
    if v is None:
        return ""
    if isinstance(v, float):
        return "" if math.isnan(v) else f"{v:.6g}"
    s = str(v)
    return f'"{s}"' if "," in s else s


def _json_default(o: Any) -> Any:
    if isinstance(o, float) and math.isnan(o):
        return None
    if isinstance(o, (np.floating, np.integer)):
        return o.item()
    if isinstance(o, tuple):
        return list(o)
    return str(o)
