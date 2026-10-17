"""Scenario and strategy configuration. Every run is fully described by (Scenario, MMConfig, seed)."""

from __future__ import annotations

from dataclasses import asdict, dataclass, field, replace
from typing import Any

MINUTES_PER_DAY = 1440


@dataclass(frozen=True)
class MarketSpec:
    market: str  # engine market name, e.g. "cactus_v1"
    tier: str
    base_value: int  # documented catalog reference price, in coins
    discovery_weight: float  # share of scans that find this type
    demand_weight: float  # share of player demand aimed at this type


# Discovery shares follow the plan's initial 50/25/15/8/2 tier split.
DEFAULT_MARKETS: tuple[MarketSpec, ...] = (
    MarketSpec("pebble_v1", "common", 8, 0.25, 0.12),
    MarketSpec("mug_v1", "common", 12, 0.25, 0.13),
    MarketSpec("cactus_v1", "uncommon", 30, 0.25, 0.25),
    MarketSpec("guitar_v1", "rare", 75, 0.15, 0.25),
    MarketSpec("telescope_v1", "epic", 180, 0.08, 0.17),
    MarketSpec("flytrap_v1", "legendary", 450, 0.02, 0.08),
)


@dataclass(frozen=True)
class Shock:
    """A change to the world at a point in time (demand or supply)."""

    kind: str  # "demand" | "supply"
    market: str
    start_day: float
    end_day: float
    multiplier: float  # demand: valuation and demand-weight multiplier; supply: discovery-weight multiplier


@dataclass(frozen=True)
class Scenario:
    name: str = "base"
    days: float = 3.0
    markets: tuple[MarketSpec, ...] = DEFAULT_MARKETS
    fee_bps: int = 200  # seller-paid exchange fee

    # population and activity (daily averages; the hour-by-hour rate follows `intensity`)
    explorers: int = 30
    scans_per_explorer_per_day: float = 14.0
    collectors_per_day: float = 22.0
    impatient_per_day: float = 70.0
    night_activity: float = 0.3  # activity at 3am relative to peak

    # player economics
    collector_coins_mean: float = 900.0
    collector_set_size: tuple[int, int] = (3, 5)
    collector_patience_days: tuple[float, float] = (0.75, 2.0)
    valuation_sigma: float = 0.35  # lognormal spread of private values around the catalog value
    impatient_window_min: int = 20

    # human reaction time in minutes (geometric, at least 1)
    human_latency_mean: float = 3.0

    shocks: tuple[Shock, ...] = ()

    def with_(self, **kw: Any) -> "Scenario":
        return replace(self, **kw)

    @property
    def ticks(self) -> int:
        return int(self.days * MINUTES_PER_DAY)

    def market_names(self) -> list[str]:
        return [m.market for m in self.markets]


@dataclass(frozen=True)
class MMConfig:
    """Market maker strategy. kind: "none" | "fixed" | "inventory"."""

    kind: str = "none"
    capital: int = 15_000
    half_spread: float = 0.15  # fraction of the reference price
    quote_size: int = 2
    inventory_budget: float = 0.12  # max inventory value per market as a share of capital
    reference: str = "ewma"  # "catalog" | "last" | "ewma" | "mid"
    ewma_halflife_min: float = 240.0
    stale_after_min: float = 24 * 60.0  # no quotes if the reference hasn't updated for this long (non-catalog refs)

    # inventory-aware only
    skew: float = 0.25  # how far the quote center moves (fraction of ref) at full inventory
    target_inventory: float = 0.33  # target holding as a share of the per-market limit
    vol_widen: float = 4.0  # spread multiplier per unit of recent relative volatility
    drawdown_limit: float = 0.20  # reduce-only once liquidation equity falls this far below its peak (share of capital)

    def label(self) -> str:
        if self.kind == "none":
            return "no-mm"
        if self.kind == "fixed":
            return f"fixed(h={self.half_spread:g},ref={self.reference})"
        return f"inventory(h={self.half_spread:g},k={self.skew:g},ref={self.reference})"

    def with_(self, **kw: Any) -> "MMConfig":
        return replace(self, **kw)


def to_dict(obj: Any) -> dict[str, Any]:
    return asdict(obj)


# ---------------------------------------------------------------- named scenarios

BASE = Scenario()

STRESS: dict[str, Scenario] = {
    "thin": BASE.with_(name="thin", collectors_per_day=11.0, impatient_per_day=35.0, explorers=15),
    "high_fee": BASE.with_(name="high_fee", fee_bps=500),
    "slow_players": BASE.with_(name="slow_players", human_latency_mean=10.0),
    "demand_shock": BASE.with_(
        name="demand_shock",
        shocks=(Shock("demand", "guitar_v1", 1.0, 3.0, 2.5),),
    ),
    "supply_flood": BASE.with_(
        name="supply_flood",
        shocks=(Shock("supply", "telescope_v1", 1.0, 1.5, 6.0),),
    ),
}


@dataclass
class RunSpec:
    scenario: Scenario
    mm: MMConfig
    seed: int
    record_series: bool = False
    check_invariants: bool = False
    tags: dict[str, Any] = field(default_factory=dict)
