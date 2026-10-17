"""Market-making strategies: fixed spread, and inventory-aware with risk limits.

Both quote integer prices around a public reference, hold finite cash and inventory, and
never quote in a market whose reference input is unusable.
"""

from __future__ import annotations

import math
from typing import Any

import numpy as np

from .agents import Agent, Cmd, View, cancel, place
from .config import MMConfig


def book_ex_own(view: View, m: str, own: list[dict[str, Any]]) -> tuple[int | None, int | None]:
    """Best bid / ask in market m, ignoring the market maker's own orders."""
    own_qty: dict[tuple[str, int], int] = {}
    for o in own:
        if o["market"] == m:
            k = ("b" if o["side"] == "buy" else "a", o["price"])
            own_qty[k] = own_qty.get(k, 0) + o["remaining"]
    out: dict[str, int | None] = {"b": None, "a": None}
    for side in ("b", "a"):
        for price, qty in view.books.get(m, {}).get(side, []):
            if qty - own_qty.get((side, price), 0) > 0:
                out[side] = price
                break
    return out["b"], out["a"]


def liquidation_value(
    units: dict[str, int],
    books: dict[str, dict[str, list[list[int]]]],
    own_orders: list[dict[str, Any]],
    fee_bps: int,
) -> float:
    """Coins raised by selling all inventory into other players' bids right now (fees paid).
    Units beyond the visible bid depth are worth nothing: a deliberately conservative mark."""
    total = 0.0
    for m, q in units.items():
        if q <= 0:
            continue
        own = {o["price"]: o["remaining"] for o in own_orders if o["market"] == m and o["side"] == "buy"}
        left = q
        for price, qty in books.get(m, {}).get("b", []):
            avail = qty - own.get(price, 0)
            if avail <= 0:
                continue
            take = min(left, avail)
            gross = price * take
            total += gross - math.floor(gross * fee_bps / 10_000)
            left -= take
            if left == 0:
                break
    return total


class MarketMaker(Agent):
    cls = "mm"

    def __init__(self, agent_id: str, rng: np.random.Generator, cfg: MMConfig, catalog: dict[str, float], fee_bps: int):
        super().__init__(agent_id, rng, latency_mean=1)
        self.cfg = cfg
        self.catalog = catalog
        self.fee_bps = fee_bps
        self.qmax = {m: max(1, int(cfg.capital * cfg.inventory_budget / v)) for m, v in catalog.items()}
        self.peak_equity = float(cfg.capital)
        self.reduce_only = False
        self.reduce_only_since: int | None = None
        self.skipped_invalid = 0  # market-ticks where the reference was unusable

    def observe_equity(self, tick: int, equity: float) -> None:
        """Called by the world each tick with liquidation equity (cash + liquidation value)."""
        self.peak_equity = max(self.peak_equity, equity)
        if (
            self.cfg.kind == "inventory"
            and not self.reduce_only
            and (self.peak_equity - equity) / self.cfg.capital > self.cfg.drawdown_limit
        ):
            self.reduce_only = True
            self.reduce_only_since = tick

    # ------------------------------------------------------------------ quoting

    def target_quotes(self, v: View, m: str, q: int, own: list[dict[str, Any]]) -> tuple[tuple[int, int] | None, tuple[int, int] | None]:
        """Desired (price, size) for bid and ask, or None for no quote."""
        cfg = self.cfg
        bb, ba = book_ex_own(v, m, own)
        ref = v.tape.reference(cfg.reference, m, v.tick, bb, ba, cfg.stale_after_min)
        if ref is None or not math.isfinite(ref) or ref <= 0:
            self.skipped_invalid += 1
            return None, None
        qmax = self.qmax[m]
        h = cfg.half_spread
        center = ref
        bid_size = min(cfg.quote_size, qmax - q)
        ask_size = min(cfg.quote_size, q)

        if cfg.kind == "inventory":
            x = (q - cfg.target_inventory * qmax) / qmax  # < 0 short of target, > 0 long
            center = ref * (1.0 - cfg.skew * x)
            h = h * (1.0 + cfg.vol_widen * v.tape.volatility(m))
            if x > 0:  # long: quote smaller bids, bigger asks
                bid_size = min(bid_size, max(1, round(cfg.quote_size * (1 - x))))
                ask_size = min(q, cfg.quote_size + 1)
            if self.reduce_only:
                bid_size = 0

        bid_p = max(1, math.floor(center * (1 - h)))
        ask_p = max(bid_p + 1, math.ceil(center * (1 + h)))
        bid = (bid_p, bid_size) if bid_size > 0 else None
        ask = (ask_p, ask_size) if ask_size > 0 else None
        return bid, ask

    def decide(self, v: View) -> list[Cmd]:
        self.next_decision = v.tick + 1
        if self.cfg.kind == "none":
            return []
        own = v.account["orders"]
        cash = v.account["coins"][0]  # all coins: replaced bids release their reservations first
        cmds: list[Cmd] = []
        for m in self.catalog:
            q = v.owned(m)
            bid, ask = self.target_quotes(v, m, q, own)
            if bid is not None:
                if bid[0] * bid[1] > cash:
                    n = cash // bid[0]
                    bid = (bid[0], int(n)) if n > 0 else None
                if bid is not None:
                    cash -= bid[0] * bid[1]
            mine_b = [o for o in own if o["market"] == m and o["side"] == "buy"]
            mine_a = [o for o in own if o["market"] == m and o["side"] == "sell"]
            same_b = (bid is None and not mine_b) or (
                bid is not None and len(mine_b) == 1 and mine_b[0]["price"] == bid[0] and mine_b[0]["remaining"] == bid[1]
            )
            same_a = (ask is None and not mine_a) or (
                ask is not None and len(mine_a) == 1 and mine_a[0]["price"] == ask[0] and mine_a[0]["remaining"] == ask[1]
            )
            if same_b and same_a:
                continue
            # replace both sides together so a kept old quote can never cross a new one
            cmds += [cancel(o["id"]) for o in mine_b + mine_a]
            if bid is not None:
                cmds.append(place(m, "buy", bid[0], bid[1]))
            if ask is not None:
                cmds.append(place(m, "sell", ask[0], ask[1]))
        return cmds
