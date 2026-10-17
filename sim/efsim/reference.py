"""Public reference prices. Everything here is computed only from information a player could see
at that moment: the catalog, executed trades so far, and the current book."""

from __future__ import annotations

import math
from dataclasses import dataclass, field


@dataclass
class MarketTape:
    catalog: float
    last: float | None = None
    last_tick: int = -1
    ewma: float | None = None
    ewma_tick: int = -1
    vol: float = 0.0  # EWMA of |log return| between consecutive trades
    trades: int = 0
    prices: list[float] = field(default_factory=list)


class Tape:
    """Trade tape + derived references, per market."""

    def __init__(self, catalog: dict[str, float], halflife_min: float = 240.0):
        self.m = {k: MarketTape(catalog=float(v)) for k, v in catalog.items()}
        self.halflife = halflife_min

    def on_trade(self, market: str, price: float, tick: int) -> None:
        t = self.m[market]
        if t.last is not None and t.last > 0:
            r = abs(math.log(price / t.last))
            t.vol = 0.9 * t.vol + 0.1 * r
        t.last = price
        t.last_tick = tick
        if t.ewma is None:
            t.ewma = price
        else:
            w = 1.0 - 0.5 ** (max(tick - t.ewma_tick, 0) / self.halflife)
            # at least a small weight for trades in the same minute
            w = max(w, 0.05)
            t.ewma = (1 - w) * t.ewma + w * price
        t.ewma_tick = tick
        t.trades += 1
        t.prices.append(price)

    def reference(
        self,
        kind: str,
        market: str,
        tick: int,
        best_bid: float | None = None,
        best_ask: float | None = None,
        stale_after: float = math.inf,
    ) -> float | None:
        """Returns a reference price, or None when the input is unusable (e.g. stale)."""
        t = self.m[market]
        if kind == "catalog":
            return t.catalog
        if kind == "mid" and best_bid is not None and best_ask is not None and best_bid < best_ask:
            return (best_bid + best_ask) / 2.0
        base = t.last if kind == "last" else t.ewma
        if base is None:
            # no trades yet: the documented initial reference is the catalog value
            return t.catalog
        if tick - t.last_tick > stale_after:
            return None
        return base

    def volatility(self, market: str) -> float:
        return self.m[market].vol
