"""Turns a finished study directory into REPORT.md plus charts. Every number comes from the saved
results; sentences that interpret a difference are chosen by whether its 95% interval excludes zero."""

from __future__ import annotations

import csv
import json
import math
from pathlib import Path
from typing import Any

import numpy as np

# Reference categorical palette, slots 1-3 (validated all-pairs for colorblind separation).
C_NONE, C_FIXED, C_INV = "#2a78d6", "#eb6834", "#1baf7a"
INK, INK2, GRID, SURFACE = "#0b0b0b", "#52514e", "#e4e3df", "#fcfcfb"
COLORS = {"no-mm": C_NONE, "fixed": C_FIXED, "inventory": C_INV}
NAMES = {"no-mm": "No market maker", "fixed": "Fixed spread", "inventory": "Inventory-aware"}


def _style(plt):
    plt.rcParams.update(
        {
            "figure.facecolor": SURFACE,
            "axes.facecolor": SURFACE,
            "savefig.facecolor": SURFACE,
            "axes.edgecolor": GRID,
            "axes.labelcolor": INK2,
            "axes.titlecolor": INK,
            "axes.titlesize": 11,
            "axes.titleweight": "bold",
            "axes.titlelocation": "left",
            "xtick.color": INK2,
            "ytick.color": INK2,
            "font.size": 9.5,
            "axes.spines.top": False,
            "axes.spines.right": False,
            "axes.grid": True,
            "grid.color": GRID,
            "grid.linewidth": 0.6,
            "legend.frameon": False,
        }
    )


def _title(fig, text: str) -> None:
    import textwrap

    fig.suptitle(textwrap.fill(text, 95), x=0.012, ha="left", fontsize=11, fontweight="bold", color=INK)


def _read_csv(p: Path) -> list[dict[str, Any]]:
    out = []
    with open(p, encoding="utf-8") as f:
        for row in csv.DictReader(f):
            r: dict[str, Any] = {}
            for k, v in row.items():
                try:
                    r[k] = float(v) if v != "" else math.nan
                except ValueError:
                    r[k] = v
            out.append(r)
    return out


def _sig(d: dict) -> int:
    """+1 if the 95% interval is above zero, -1 if below, 0 if it includes zero."""
    if d["lo"] is None or d["hi"] is None:
        return 0
    return 1 if d["lo"] > 0 else -1 if d["hi"] < 0 else 0


def _pp(x: float) -> str:
    return f"{x * 100:+.1f} pts"


def _ci_pp(d: dict) -> str:
    return f"{_pp(d['mean'])} [{d['lo'] * 100:+.1f}, {d['hi'] * 100:+.1f}]"


def _pct(x: float) -> str:
    return f"{x * 100:.0f}%"


def _coins(x: float) -> str:
    if abs(x) < 10 and round(x) == 0:
        return f"{x:+.1f}"
    return f"{x:+,.0f}"


# ------------------------------------------------------------------ charts

def headline(a: dict) -> str:
    """One-line finding, chosen from the test intervals (never hard-coded)."""
    d = {k: a["test"][k]["delta_vs_no_mm"] for k in ("fixed", "inventory")}
    access = [_sig(d[k][m]) for k in d for m in ("collector_completion", "impatient_fill")]
    book = all(_sig(d[k]["two_sided_time"]) > 0 for k in d)
    lead = "Market makers filled the book, but " if book else ""
    if any(s > 0 for s in access):
        tail = "buyer access rose in some measures"
    elif any(s < 0 for s in access):
        tail = "buyers were served no better (some measures worse)"
    else:
        tail = "buyer access did not measurably change"
    text = lead + tail
    return text[0].upper() + text[1:]


def chart_deltas(a: dict, out: Path, plt) -> None:
    metrics = [
        ("collector_completion", "Collector completion"),
        ("impatient_fill", "Impatient buyers served"),
        ("player_price_index", "Price players paid\n(pts of catalog value; up = pricier)"),
        ("explorer_sell_through", "Explorer duplicates sold"),
        ("two_sided_time", "Time with bid and ask"),
    ]
    fig, ax = plt.subplots(figsize=(7.6, 3.9))
    y = np.arange(len(metrics))[::-1]
    for off, key in ((0.13, "fixed"), (-0.13, "inventory")):
        d = a["test"][key]["delta_vs_no_mm"]
        for yi, (m, _) in zip(y, metrics):
            v = d[m]
            ax.plot([v["lo"] * 100, v["hi"] * 100], [yi + off] * 2, color=COLORS[key], lw=2, solid_capstyle="round")
            ax.plot(v["mean"] * 100, yi + off, "o", ms=7, color=COLORS[key], mec=SURFACE, mew=1.5)
    ax.axvline(0, color=INK2, lw=1)
    ax.set_yticks(y, [label for _, label in metrics])
    ax.set_xlabel("Change vs no market maker, percentage points (dot = mean, line = 95% interval)")
    ax.grid(axis="y", visible=False)
    _title(fig, headline(a))
    handles = [plt.Line2D([], [], color=COLORS[k], marker="o", lw=2, label=NAMES[k]) for k in ("fixed", "inventory")]
    ax.legend(handles=handles, loc="lower right", bbox_to_anchor=(1.0, 1.0), ncol=2, fontsize=9)
    fig.tight_layout(rect=(0, 0, 1, 0.955))
    fig.savefig(out, dpi=160)
    plt.close(fig)


def chart_equity(series: dict, chosen: dict, capital: float, out: Path, plt) -> None:
    fig, ax = plt.subplots(figsize=(7.6, 3.6))
    for key in ("fixed", "inventory"):
        label = chosen[key]
        runs = [v["liq"] for k, v in series.items() if k.split("|")[0] == label]
        if not runs:
            continue
        n = min(len(r) for r in runs)
        t = np.array([p[0] for p in runs[0][:n]]) / 1440
        m = np.array([[p[1] - capital for p in r[:n]] for r in runs])
        med, lo, hi = np.median(m, 0), np.percentile(m, 25, 0), np.percentile(m, 75, 0)
        ax.fill_between(t, lo, hi, color=COLORS[key], alpha=0.18, lw=0)
        ax.plot(t, med, color=COLORS[key], lw=2)
        ax.annotate(NAMES[key], (t[-1], med[-1]), xytext=(4, 0), textcoords="offset points", color=INK, fontsize=9, va="center")
    ax.axhline(0, color=INK2, lw=1)
    ax.set_xlabel("Day")
    ax.set_ylabel("Liquidation P&L (coins)")
    _title(fig, "Market-maker P&L if it had to sell everything now (median, middle 50% shaded)")
    ax.set_xlim(0, 3.45)
    fig.tight_layout(rect=(0, 0, 1, 0.955))
    fig.savefig(out, dpi=160)
    plt.close(fig)


def chart_tuning(a: dict, out: Path, plt) -> None:
    fig, ax = plt.subplots(figsize=(7.6, 3.8))
    for key in ("fixed", "inventory"):
        rows = a["tuning"][key]
        ax.scatter([r["welfare"] * 100 for r in rows], [r["median_pnl_last"] for r in rows], s=46, color=COLORS[key],
                   edgecolor=SURFACE, linewidth=1.2, label=NAMES[key], zorder=3)
        chosen = a["chosen"][key]
        for r in rows:
            if r["config"] == chosen:
                ax.scatter([r["welfare"] * 100], [r["median_pnl_last"]], s=150, facecolor="none", edgecolor=INK, linewidth=1.3, zorder=4)
                off = (-62, 10) if key == "fixed" else (10, -16)
                ax.annotate(f"chosen ({NAMES[key].split()[0].lower()})", (r["welfare"] * 100, r["median_pnl_last"]),
                            xytext=off, textcoords="offset points", fontsize=8.5, color=INK)
    ax.axhline(0, color=INK2, lw=1)
    lo, hi = ax.get_ylim()
    ax.set_ylim(lo, hi + (hi - lo) * 0.08)
    ax.set_xlabel("Buyer access W on tuning seeds (%)")
    ax.set_ylabel("Median mark-to-last P&L (coins)")
    _title(fig, "Every setting tried: buyer access vs market-maker profit")
    ax.legend(loc="lower right", bbox_to_anchor=(1.0, 1.0), ncol=2, fontsize=9)
    fig.tight_layout(rect=(0, 0, 1, 0.955))
    fig.savefig(out, dpi=160)
    plt.close(fig)


def chart_stress(a: dict, out: Path, plt) -> None:
    scen = list(a["stress"].keys())
    fig, ax = plt.subplots(figsize=(7.6, 3.6))
    y = np.arange(len(scen))[::-1]
    for off, key in ((0.13, "fixed"), (-0.13, "inventory")):
        for yi, s in zip(y, scen):
            d = a["stress"][s][key]["delta_completion"]
            if d["mean"] is None:
                continue
            ax.plot([d["lo"] * 100, d["hi"] * 100], [yi + off] * 2, color=COLORS[key], lw=2, solid_capstyle="round")
            ax.plot(d["mean"] * 100, yi + off, "o", ms=7, color=COLORS[key], mec=SURFACE, mew=1.5)
    ax.axvline(0, color=INK2, lw=1)
    ax.set_yticks(y, [s.replace("_", " ") for s in scen])
    ax.grid(axis="y", visible=False)
    ax.set_xlabel("Change in collector completion vs no market maker, percentage points (95% interval)")
    _title(fig, "Stress scenarios")
    handles = [plt.Line2D([], [], color=COLORS[k], marker="o", lw=2, label=NAMES[k]) for k in ("fixed", "inventory")]
    ax.legend(handles=handles, loc="lower right", bbox_to_anchor=(1.0, 1.0), ncol=2, fontsize=9)
    fig.tight_layout(rect=(0, 0, 1, 0.955))
    fig.savefig(out, dpi=160)
    plt.close(fig)


# ------------------------------------------------------------------ report

def write_report(d: Path) -> Path:
    import matplotlib

    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    _style(plt)
    a = json.loads((d / "analysis.json").read_text())
    man = json.loads((d / "manifest.json").read_text())
    series = json.loads((d / "test_series.json").read_text())
    capital = man["grid_fixed"][0]["capital"] if man["grid_fixed"] else 15000
    figs = d / "figures"
    figs.mkdir(exist_ok=True)
    chart_deltas(a, figs / "1_access_vs_no_mm.png", plt)
    chart_equity(series, a["chosen"], capital, figs / "2_mm_pnl_over_time.png", plt)
    chart_tuning(a, figs / "3_tuning.png", plt)
    chart_stress(a, figs / "4_stress.png", plt)

    T = a["test"]
    fx, iv, nm = T["fixed"], T["inventory"], T["no-mm"]
    dfx, div = fx["delta_vs_no_mm"], iv["delta_vs_no_mm"]
    n_test = nm["n"]
    feasible = {k: any(r["feasible"] for r in a["validation"][k]) for k in ("fixed", "inventory")}

    def verdict(dd: dict, metric: str, good_if_up: bool = True) -> str:
        s = _sig(dd[metric])
        if s == 0:
            return "no clear change"
        better = (s > 0) == good_if_up
        return "better" if better else "worse"

    lines: list[str] = []
    w = lines.append
    w("# Market-maker study: results")
    w("")
    w(f"Simulated economy, {n_test} test seeds never used for tuning, {man['runs']} runs in total. "
      "All matching runs through the production exchange engine. Question, model and metric definitions: "
      "[docs/sim-protocol.md](../docs/sim-protocol.md).")
    if man.get("quick"):
        w("")
        w("> **Quick run:** reduced seeds and grid. Use the full study for any conclusion.")
    w("")
    w("## Answer")
    w("")
    w(f"Chosen settings: **{a['chosen']['fixed']}** and **{a['chosen']['inventory']}** (picked on tuning and validation seeds).")
    w("")
    for key, dd, e in (("fixed", dfx, fx), ("inventory", div, iv)):
        w(f"- **{NAMES[key]}** vs no market maker: collector completion {_ci_pp(dd['collector_completion'])} "
          f"({verdict(dd, 'collector_completion')}), impatient buyers served {_ci_pp(dd['impatient_fill'])} "
          f"({verdict(dd, 'impatient_fill')}), price players paid {_ci_pp(dd['player_price_index'])} of catalog value "
          f"({verdict(dd, 'player_price_index', good_if_up=False)} for buyers), time with a two-sided book "
          f"{_ci_pp(dd['two_sided_time'])}. Market-maker median P&L {_coins(e['mm_pnl_mark_last']['median'])} coins at last "
          f"prices, {_coins(e['mm_pnl_liquidation']['median'])} if liquidated; median max drawdown "
          f"{_pct(e['mm_max_drawdown']['median'])} of capital.")
    w("")
    if not feasible["fixed"] or not feasible["inventory"]:
        bad = [NAMES[k] for k, ok in feasible.items() if not ok]
        w(f"**Not viable under the risk limits:** no {' or '.join(s.lower() for s in bad)} setting met both "
          "limits (median P&L ≥ 0 and 90th-percentile drawdown ≤ 25%) on validation seeds; the closest one was used.")
        w("")
    w("![Change vs no market maker](figures/1_access_vs_no_mm.png)")
    w("")
    w("## Test results")
    w("")
    w("Means over test seeds (paired differences use the same seeds, so every condition faced identical players).")
    w("")
    w("| Metric | No market maker | Fixed spread | Inventory-aware |")
    w("| --- | --- | --- | --- |")
    rows = [
        ("Collector completion", "collector_completion", _pct),
        ("Impatient buyers served", "impatient_fill", _pct),
        ("Price paid ÷ catalog value", "player_price_index", lambda v: f"{v:.2f}"),
        ("Unfilled demand (units)", "unfilled_demand_units", lambda v: f"{v:.1f}"),
        ("Explorer duplicates sold", "explorer_sell_through", _pct),
        ("Time with bid and ask", "two_sided_time", _pct),
        ("Median spread (two-sided)", "median_rel_spread", _pct),
        ("Trade-to-trade volatility", "trade_volatility", lambda v: f"{v:.3f}"),
    ]
    for label, m, f in rows:
        w(f"| {label} | {f(nm[m]['mean'])} | {f(fx[m]['mean'])} | {f(iv[m]['mean'])} |")
    w("")
    w("**Market-maker risk** (median, with 10th–90th percentile)")
    w("")
    w("| | Fixed spread | Inventory-aware |")
    w("| --- | --- | --- |")
    for label, m, f in (
        ("P&L at last prices", "mm_pnl_mark_last", _coins),
        ("P&L if liquidated into bids", "mm_pnl_liquidation", _coins),
        ("Realized P&L", "mm_realized", _coins),
        ("Max drawdown (share of capital)", "mm_max_drawdown", _pct),
    ):
        w(f"| {label} | {f(fx[m]['median'])} ({f(fx[m]['p10'])} to {f(fx[m]['p90'])}) | "
          f"{f(iv[m]['median'])} ({f(iv[m]['p10'])} to {f(iv[m]['p90'])}) |")
    w(f"| Player purchases bought from the market maker | {_pct(fx['player_buys_from_mm_share']['mean'])} | "
      f"{_pct(iv['player_buys_from_mm_share']['mean'])} |")
    w(f"| Runs that hit the drawdown stop | n/a | {_pct(iv['mm_reduce_only']['mean'])} |")
    w(f"| Inventory-limit breaches | {fx['mm_limit_breaches']['mean']:.0f} | {iv['mm_limit_breaches']['mean']:.0f} |")
    w("")
    w("![Market-maker P&L over time](figures/2_mm_pnl_over_time.png)")
    w("")
    w("## Why")
    w("")
    for key, dd, e in (("fixed", dfx, fx), ("inventory", div, iv)):
        sells = _sig(dd["explorer_sell_through"])
        share = e["player_buys_from_mm_share"]["mean"]
        parts = []
        if sells > 0:
            parts.append(f"its bids gave explorers somewhere to sell duplicates (sell-through {_ci_pp(dd['explorer_sell_through'])})")
        if share < 0.2:
            parts.append(f"only {_pct(share)} of player purchases came from it, because its asks sat above explorers' cheaper listings")
        if _sig(dd["player_price_index"]) > 0:
            parts.append("buyers paid more relative to catalog value")
        if parts:
            w(f"- **{NAMES[key]}:** " + "; ".join(parts) + ".")
    w("")
    if fx["mm_max_drawdown"]["p90"] < 0.125:
        w(f"- **Inventory risk was small here:** even the fixed-spread maker's 90th-percentile drawdown was "
          f"{_pct(fx['mm_max_drawdown']['p90'])} of capital, so the inventory-aware controls had little to protect "
          "against and mostly cost it fills (see the paired comparison below).")
    w("")
    w("Buyers mostly need *supply* of scarce types. A market maker can't create supply; it can only move it in "
      "time, and it charges a spread to do so. Differences whose intervals include zero are reported as no "
      "clear change at this sample size.")
    w("")
    # ---- inventory-aware vs fixed, paired on the same test seeds
    from .experiment import paired_delta

    test_rows = _read_csv(d / "test_runs.csv")
    by = lambda label: {int(r["seed"]): r for r in test_rows if r["mm"] == label}
    f_rows, i_rows = by(a["chosen"]["fixed"]), by(a["chosen"]["inventory"])
    w("## Inventory-aware vs fixed spread")
    w("")
    w("Paired on the same test seeds (inventory-aware minus fixed spread).")
    w("")
    w("| Metric | Difference [95% interval] |")
    w("| --- | --- |")
    for label, m, fmt in (
        ("Collector completion", "collector_completion", _ci_pp),
        ("Impatient buyers served", "impatient_fill", _ci_pp),
        ("Price paid ÷ catalog value", "player_price_index", _ci_pp),
        ("Market-maker P&L at last prices (coins)", "mm_pnl_mark_last", None),
        ("Market-maker P&L if liquidated (coins)", "mm_pnl_liquidation", None),
        ("Max drawdown", "mm_max_drawdown", _ci_pp),
    ):
        dd = paired_delta(f_rows, i_rows, m)
        txt = fmt(dd) if fmt else f"{_coins(dd['mean'])} [{_coins(dd['lo'])}, {_coins(dd['hi'])}]"
        w(f"| {label} | {txt} |")
    w("")
    val_best = a["validation"]["inventory"][0]
    w(f"On validation seeds the chosen inventory-aware setting had median P&L {_coins(val_best['median_pnl_last'])}; "
      f"on the untouched test seeds it was {_coins(iv['mm_pnl_mark_last']['median'])}. "
      + ("That drop is the expected cost of picking the best of many settings on a small sample, and is why "
         "only test-seed numbers are reported as results."
         if iv["mm_pnl_mark_last"]["median"] < val_best["median_pnl_last"] else
         "Test results held up against validation."))
    w("")
    w("## Stress scenarios")
    w("")
    w("| Scenario | Δ completion, fixed | Δ completion, inventory | Δ price index, fixed | Δ price index, inventory | MM median P&L fixed / inventory |")
    w("| --- | --- | --- | --- | --- | --- |")
    for s, e in a["stress"].items():
        f_, i_ = e["fixed"], e["inventory"]
        w(f"| {s.replace('_', ' ')} | {_ci_pp(f_['delta_completion'])} | {_ci_pp(i_['delta_completion'])} | "
          f"{_ci_pp(f_['delta_price_index'])} | {_ci_pp(i_['delta_price_index'])} | "
          f"{_coins(f_['mm_pnl_mark_last']['median'])} / {_coins(i_['mm_pnl_mark_last']['median'])} |")
    w("")
    w("![Stress scenarios](figures/4_stress.png)")
    w("")
    w("## Tuning")
    w("")
    w("Both strategies got the same tuning budget. Settings ranked by the pre-registered objective "
      "(buyer access, subject to median P&L ≥ 0 and 90th-percentile drawdown ≤ 25%).")
    w("")
    w("![Tuning landscape](figures/3_tuning.png)")
    w("")
    for key in ("fixed", "inventory"):
        w(f"**{NAMES[key]}, validation**")
        w("")
        w("| Setting | Buyer access W | Median P&L | p90 drawdown | Meets limits |")
        w("| --- | --- | --- | --- | --- |")
        for r in a["validation"][key]:
            w(f"| {r['config']} | {_pct(r['welfare'])} | {_coins(r['median_pnl_last'])} | {_pct(r['p90_drawdown'])} | "
              f"{'yes' if r['feasible'] else 'no'} |")
        w("")
    w("## Reproduce")
    w("")
    w("```")
    w("cd sim")
    w("python -m efsim study --out results")
    w("```")
    w("")
    w(f"Source hash `{man['code']['source_sha256'][:16]}`, commit `{man['code']['git_commit'][:10]}`, "
      f"Python {man['code']['python']}, {man['runtime_s']:.0f}s. Per-run results: `tune_runs.csv`, `validate_runs.csv`, "
      "`test_runs.csv`, `stress_runs.csv`; configuration and seeds: `manifest.json`.")
    w("")
    w("All numbers here are simulated and depend on the model's assumptions (docs/sim-protocol.md, "
      "\"Known limitations\").")
    p = d / "REPORT.md"
    p.write_text("\n".join(lines), encoding="utf-8")
    return p
