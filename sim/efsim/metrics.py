"""Metrics, each defined with its denominator before any run (see docs/sim-protocol.md)."""

from __future__ import annotations

import math
from collections import Counter, defaultdict
from typing import Any

import numpy as np

from .config import MINUTES_PER_DAY, RunSpec, Scenario

PLAYER_BUYERS = ("collector", "impatient")


class Metrics:
    def __init__(self, sc: Scenario, spec: RunSpec, catalog: dict[str, float]):
        self.sc = sc
        self.spec = spec
        self.catalog = catalog
        self.trades: list[tuple[int, str, int, int, str, str, int]] = []
        self.order_results: Counter[str] = Counter()
        self.cancel_rejects: Counter[str] = Counter()
        # book samples: market -> list of (two_sided, has_ask, rel_spread or nan, depth10)
        self.book_samples: dict[str, list[tuple[bool, bool, float, int]]] = defaultdict(list)
        # market maker
        self.mm_avg_cost: dict[str, float] = defaultdict(float)
        self.mm_pos: dict[str, int] = defaultdict(int)
        self.mm_realized = 0.0
        self.mm_fees = 0
        self.mm_trades = 0
        self.mm_liq_series: list[tuple[int, float]] = []
        self.mm_inv_series: list[tuple[int, dict[str, int]]] = []
        self.mm_peak = None
        self.mm_max_dd = 0.0
        self.mm_breaches = 0
        self.mm_max_inv_share = 0.0
        self.mm_last_state: tuple[float, float, dict[str, int]] | None = None

    # ------------------------------------------------------------------ events

    def on_order(self, cls: str, r: dict[str, Any]) -> None:
        self.order_results[f"{cls}:{'ok' if r['ok'] else r['code']}"] += 1

    def on_cancel_reject(self, code: str) -> None:
        self.cancel_rejects[code] += 1

    def on_trade(self, t: int, tr: dict[str, Any], buyer_cls: str, seller_cls: str) -> None:
        self.trades.append((t, tr["market"], tr["price"], tr["qty"], buyer_cls, seller_cls, tr["fee"]))
        m, p, q = tr["market"], tr["price"], tr["qty"]
        if buyer_cls == "mm":
            pos = self.mm_pos[m]
            self.mm_avg_cost[m] = (self.mm_avg_cost[m] * pos + p * q) / (pos + q)
            self.mm_pos[m] = pos + q
            self.mm_trades += 1
        if seller_cls == "mm":
            self.mm_realized += (p - self.mm_avg_cost[m]) * q - tr["fee"]
            self.mm_fees += tr["fee"]
            self.mm_pos[m] -= q
            self.mm_trades += 1

    def sample_books(self, t: int, books: dict[str, Any], _mm_orders: list[dict[str, Any]]) -> None:
        for m in self.catalog:
            b = books.get(m, {}).get("b") or []
            a = books.get(m, {}).get("a") or []
            two = bool(b and a)
            spread = math.nan
            depth = 0
            if two:
                bb, ba = b[0][0], a[0][0]
                mid = (bb + ba) / 2
                spread = (ba - bb) / mid
                depth = sum(q for p, q in b if p >= 0.9 * mid) + sum(q for p, q in a if p <= 1.1 * mid)
            self.book_samples[m].append((two, bool(a), spread, depth))

    def on_mm_state(self, t: int, cash: float, units: dict[str, int], liq: float, last: float, mm: Any) -> None:
        cap = mm.cfg.capital
        self.mm_peak = liq if self.mm_peak is None else max(self.mm_peak, liq)
        self.mm_max_dd = max(self.mm_max_dd, (self.mm_peak - liq) / cap)
        inv_vals = {m: q * self.catalog[m] for m, q in units.items() if q > 0}
        total = cash + sum(inv_vals.values())
        if inv_vals and total > 0:
            self.mm_max_inv_share = max(self.mm_max_inv_share, max(inv_vals.values()) / total)
        for m, q in units.items():
            if q > mm.qmax[m]:
                self.mm_breaches += 1
        if t % 15 == 0:
            self.mm_liq_series.append((t, liq))
            self.mm_inv_series.append((t, dict(units)))
        self.mm_last_state = (liq, last, dict(units))

    # ------------------------------------------------------------------ summary

    def summarize(self, T: int, agents, explorers, mm, holdings, engine_stats, violations, tape, explorer_received) -> dict[str, Any]:
        sc, cat = self.sc, self.catalog
        out: dict[str, Any] = {}

        # ---- collectors (cohort: deadline inside the horizon, so the outcome is known)
        cols = [a for a in agents if a.cls == "collector" and a.plan.deadline <= T]
        done = [c for c in cols if c.completed_at is not None]
        out["collectors"] = len(cols)
        out["collector_completion"] = len(done) / len(cols) if cols else math.nan
        out["collector_hours_to_complete"] = (
            float(np.mean([(c.completed_at - c.plan.arrival) / 60 for c in done])) if done else math.nan
        )
        late = [c for c in cols if c.plan.arrival >= MINUTES_PER_DAY]
        out["late_collector_completion"] = (
            sum(c.completed_at is not None for c in late) / len(late) if late else math.nan
        )
        wanted = sum(len(c.plan.targets) for c in cols)
        got = 0
        for c in cols:
            u = holdings.get(c.id, {}).get("units", {})
            got += sum(1 for m in c.plan.targets if u.get(m, [0])[0] > 0)
        out["collector_unit_fill"] = got / wanted if wanted else math.nan

        # ---- impatient buyers (cohort: window inside the horizon)
        imps = [a for a in agents if a.cls == "impatient" and a.arrival + a.window + 10 <= T]
        filled = [i for i in imps if holdings.get(i.id, {}).get("units", {}).get(i.market, [0])[0] > 0]
        out["impatient"] = len(imps)
        out["impatient_fill"] = len(filled) / len(imps) if imps else math.nan

        out["unfilled_demand_units"] = (len(imps) - len(filled)) + (wanted - got)

        # ---- prices players paid, normalized by catalog value (mix-free price index)
        player_buys = [(m, p, q) for (_, m, p, q, bc, _, _) in self.trades if bc in PLAYER_BUYERS]
        units_bought = sum(q for _, _, q in player_buys)
        out["player_price_index"] = (
            sum(p / cat[m] * q for m, p, q in player_buys) / units_bought if units_bought else math.nan
        )
        out["player_units_bought"] = units_bought
        out["player_buys_from_mm_share"] = (
            sum(q for (_, m, p, q, bc, sc_, _) in self.trades if bc in PLAYER_BUYERS and sc_ == "mm") / units_bought
            if units_bought
            else 0.0
        )

        # ---- explorers: duplicates = units received from scans beyond one kept copy per type
        received = sum(explorer_received.values())
        kept = 0
        for e in explorers:
            u = holdings.get(e.id, {}).get("units", {})
            kept += sum(1 for h in u.values() if h[0] > 0)
        sells = [(m, p, q) for (_, m, p, q, _, s, _) in self.trades if s == "explorer"]
        sold = sum(q for _, _, q in sells)
        dupes = max(received - kept, 0)
        out["explorer_duplicates"] = dupes
        out["explorer_sell_through"] = sold / dupes if dupes else math.nan
        out["explorer_sale_index"] = sum(p / cat[m] * q for m, p, q in sells) / sold if sold else math.nan

        # ---- liquidity
        two, ask, spreads, depth = [], [], [], []
        for m, s in self.book_samples.items():
            arr_two = [x[0] for x in s]
            two.append(np.mean(arr_two) if s else 0.0)
            ask.append(np.mean([x[1] for x in s]) if s else 0.0)
            spreads += [x[2] for x in s if x[0]]
            depth += [x[3] for x in s if x[0]]
        out["two_sided_time"] = float(np.mean(two)) if two else 0.0
        out["ask_present_time"] = float(np.mean(ask)) if ask else 0.0
        out["median_rel_spread"] = float(np.median(spreads)) if spreads else math.nan
        out["mean_depth_10pct"] = float(np.mean(depth)) if depth else 0.0

        # ---- activity and stability
        out["trades"] = len(self.trades)
        out["volume_units"] = sum(t[3] for t in self.trades)
        vols = []
        for m, mt in tape.m.items():
            ps = mt.prices
            if len(ps) >= 10:
                r = np.diff(np.log(ps))
                vols.append(float(np.std(r)))
        out["trade_volatility"] = float(np.mean(vols)) if vols else math.nan
        hh = []
        per_market: dict[str, list[int]] = defaultdict(list)
        for aid, acct in holdings.items():
            for m, h in acct.get("units", {}).items():
                if h[0] > 0:
                    per_market[m].append(h[0])
        if mm.cfg.kind != "none" and self.mm_last_state:
            for m, q in self.mm_last_state[2].items():
                if q > 0:
                    per_market[m].append(q)
        for m, qs in per_market.items():
            tot = sum(qs)
            hh.append(sum((q / tot) ** 2 for q in qs))
        out["holdings_hhi"] = float(np.mean(hh)) if hh else math.nan

        # ---- market maker
        cap = mm.cfg.capital
        if mm.cfg.kind != "none" and self.mm_last_state:
            liq, last, units = self.mm_last_state
            out["mm_pnl_liquidation"] = liq - cap
            out["mm_pnl_mark_last"] = last - cap
            out["mm_realized"] = self.mm_realized
            out["mm_unrealized_last"] = (last - cap) - self.mm_realized
            out["mm_fees_paid"] = self.mm_fees
            out["mm_max_drawdown"] = self.mm_max_dd
            out["mm_trades"] = self.mm_trades
            out["mm_inventory_value_end"] = sum(q * (tape.m[m].last or cat[m]) for m, q in units.items())
            out["mm_max_inventory_share"] = self.mm_max_inv_share
            out["mm_limit_breaches"] = self.mm_breaches
            out["mm_reduce_only"] = int(mm.reduce_only)
            out["mm_invalid_reference_skips"] = mm.skipped_invalid
        else:
            for k in (
                "mm_pnl_liquidation mm_pnl_mark_last mm_realized mm_unrealized_last mm_fees_paid mm_max_drawdown "
                "mm_trades mm_inventory_value_end mm_max_inventory_share mm_limit_breaches mm_reduce_only "
                "mm_invalid_reference_skips"
            ).split():
                out[k] = math.nan

        out["orders_rejected"] = sum(v for k, v in self.order_results.items() if not k.endswith(":ok"))
        out["orders_accepted"] = sum(v for k, v in self.order_results.items() if k.endswith(":ok"))
        out["engine_commands"] = engine_stats["commands"]
        out["invariant_violations"] = len(violations)

        if self.spec.record_series:
            out["_series_mm_liq"] = self.mm_liq_series
            out["_series_mm_inv"] = self.mm_inv_series
            out["_trades"] = self.trades
        return out
