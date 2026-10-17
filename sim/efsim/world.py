"""The simulation loop.

Time moves in one-minute ticks. Each tick:
  1. commands that are due (decided earlier, delayed by reaction time) reach the real engine,
     in a deterministic order, together with that minute's exogenous issuance;
  2. trades are recorded on the public tape and in the metrics;
  3. agents whose turn it is look at the books, the tape and their own account, and decide.

Exogenous inputs (who arrives when, with what values, which scans find what) are generated up
front from their own random streams, so every market-maker condition run with the same seed
faces exactly the same players and the same discoveries.
"""

from __future__ import annotations

import hashlib
import math
from collections import defaultdict
from dataclasses import dataclass
from typing import Any

import numpy as np

from .agents import Agent, Collector, CollectorPlan, Explorer, ImpatientBuyer, View
from .bridge import EngineBridge
from .config import MINUTES_PER_DAY, RunSpec, Scenario
from .market_maker import MarketMaker, liquidation_value
from .metrics import Metrics
from .reference import Tape

MM_ID = "mm"


def intensity(tick: int, night: float) -> float:
    """Player activity by time of day: 1.0 at 4pm, `night` at 4am."""
    hour = (tick % MINUTES_PER_DAY) / 60.0
    return night + (1 - night) * (0.5 - 0.5 * math.cos(2 * math.pi * (hour - 4) / 24))


def _weights(sc: Scenario, tick: int, kind: str) -> np.ndarray:
    w = np.array([m.discovery_weight if kind == "supply" else m.demand_weight for m in sc.markets], dtype=float)
    day = tick / MINUTES_PER_DAY
    for s in sc.shocks:
        if s.kind == kind and s.start_day <= day < s.end_day:
            w[sc.market_names().index(s.market)] *= s.multiplier
    return w / w.sum()


def _value_multiplier(sc: Scenario, market: str, tick: int) -> float:
    day = tick / MINUTES_PER_DAY
    mult = 1.0
    for s in sc.shocks:
        if s.kind == "demand" and s.market == market and s.start_day <= day < s.end_day:
            mult *= s.multiplier
    return mult


@dataclass
class Exogenous:
    scans: dict[int, list[tuple[int, str]]]  # tick -> [(explorer index, market)]
    collectors: list[CollectorPlan]
    impatient: list[tuple[int, str, float]]  # (arrival, market, value)


def generate_exogenous(sc: Scenario, seed: int) -> Exogenous:
    ss = np.random.SeedSequence([seed, 0xE7F])
    scan_rng, coll_rng, imp_rng = (np.random.default_rng(s) for s in ss.spawn(3))
    names = sc.market_names()
    catalog = {m.market: m.base_value for m in sc.markets}
    mean_int = np.mean([intensity(t, sc.night_activity) for t in range(MINUTES_PER_DAY)])

    scans: dict[int, list[tuple[int, str]]] = defaultdict(list)
    collectors: list[CollectorPlan] = []
    impatient: list[tuple[int, str, float]] = []
    per_min_scan = sc.explorers * sc.scans_per_explorer_per_day / MINUTES_PER_DAY / mean_int
    per_min_coll = sc.collectors_per_day / MINUTES_PER_DAY / mean_int
    per_min_imp = sc.impatient_per_day / MINUTES_PER_DAY / mean_int
    T = sc.ticks
    for t in range(T):
        it = intensity(t, sc.night_activity)
        for _ in range(scan_rng.poisson(per_min_scan * it)):
            e = int(scan_rng.integers(sc.explorers))
            m = names[int(scan_rng.choice(len(names), p=_weights(sc, t, "supply")))]
            scans[t].append((e, m))
        for _ in range(coll_rng.poisson(per_min_coll * it)):
            k = int(coll_rng.integers(sc.collector_set_size[0], sc.collector_set_size[1] + 1))
            idx = coll_rng.choice(len(names), size=min(k, len(names)), replace=False, p=_weights(sc, t, "demand"))
            targets = {
                names[i]: catalog[names[i]] * _value_multiplier(sc, names[i], t) * float(coll_rng.lognormal(0.1, sc.valuation_sigma))
                for i in sorted(idx)
            }
            patience = float(coll_rng.uniform(*sc.collector_patience_days)) * MINUTES_PER_DAY
            coins = int(sc.collector_coins_mean * float(coll_rng.lognormal(-0.08, 0.4)))
            collectors.append(CollectorPlan(t, coins, targets, t + int(patience)))
        for _ in range(imp_rng.poisson(per_min_imp * it)):
            m = names[int(imp_rng.choice(len(names), p=_weights(sc, t, "demand")))]
            v = catalog[m] * _value_multiplier(sc, m, t) * float(imp_rng.lognormal(0.2, sc.valuation_sigma))
            impatient.append((t, m, v))
    return Exogenous(dict(scans), collectors, impatient)


def _agent_rng(seed: int, idx: int) -> np.random.Generator:
    return np.random.default_rng(np.random.SeedSequence([seed, 0xA6E, idx]))


def _order_key(seed: int, agent_id: str, batch: int) -> int:
    """Deterministic tie-break between batches due in the same minute. Depends only on who sent
    the batch, so adding a market maker doesn't reshuffle everyone else's order."""
    h = hashlib.blake2b(f"{seed}:{agent_id}:{batch}".encode(), digest_size=8).digest()
    return int.from_bytes(h, "big")


class Simulation:
    def __init__(self, spec: RunSpec, bridge: EngineBridge):
        self.spec = spec
        self.sc = spec.scenario
        self.bridge = bridge
        self.catalog = {m.market: float(m.base_value) for m in self.sc.markets}
        self.tape = Tape(self.catalog, spec.mm.ewma_halflife_min)
        self.exo = generate_exogenous(self.sc, spec.seed)
        self.metrics = Metrics(self.sc, spec, self.catalog)

        self.agents: dict[str, Agent] = {}
        self.explorers: list[Explorer] = []
        for i in range(self.sc.explorers):
            e = Explorer(f"ex{i}", _agent_rng(spec.seed, i), self.sc.human_latency_mean, self.catalog, self.sc.valuation_sigma)
            self.explorers.append(e)
            self.agents[e.id] = e
        self.mm = MarketMaker(MM_ID, _agent_rng(spec.seed, 10**6), spec.mm, self.catalog, self.sc.fee_bps)
        self.agents[MM_ID] = self.mm

        self.pending: dict[int, list[tuple[int, int, str, list[dict[str, Any]]]]] = defaultdict(list)
        self.req_counter: dict[str, int] = defaultdict(int)
        self.batch_counter: dict[str, int] = defaultdict(int)
        self.order_owner_cls: dict[str, str] = {}
        self.books: dict[str, Any] = {}
        self.issuance: dict[int, list[dict[str, Any]]] = defaultdict(list)
        self._schedule_exogenous()

    # ------------------------------------------------------------------ setup

    def _issue_coins(self, tick: int, acct: str, amount: int) -> None:
        if amount > 0:
            self.issuance[tick].append(
                {"type": "issueCoins", "accountId": acct, "requestKey": f"grant:{acct}", "amount": int(amount), "rewardRef": f"grant:{acct}"}
            )

    def _schedule_exogenous(self) -> None:
        sc, seed = self.sc, self.spec.seed
        for t, events in self.exo.scans.items():
            for n, (e, m) in enumerate(events):
                self.issuance[t].append(
                    {"type": "issueUnits", "accountId": f"ex{e}", "requestKey": f"scan:{t}:{n}", "market": m, "quantity": 1, "rewardRef": f"scan:{t}:{n}"}
                )
        self.arrivals: dict[int, list[Agent]] = defaultdict(list)
        base = 10_000
        for i, plan in enumerate(self.exo.collectors):
            a = Collector(f"col{i}", _agent_rng(seed, base + i), sc.human_latency_mean, plan)
            self.arrivals[plan.arrival].append(a)
            self._issue_coins(plan.arrival, a.id, plan.coins)
        for i, (t, m, v) in enumerate(self.exo.impatient):
            a = ImpatientBuyer(f"imp{i}", _agent_rng(seed, 2 * base + i), sc.human_latency_mean, t, m, v, sc.impatient_window_min)
            self.arrivals[t].append(a)
            self._issue_coins(t, a.id, math.ceil(v) + 5)
        if self.spec.mm.kind != "none":
            self._issue_coins(0, MM_ID, self.spec.mm.capital)

    # ------------------------------------------------------------------ main loop

    def submit(self, agent: Agent, tick: int, cmds: list[dict[str, Any]]) -> None:
        if not cmds:
            return
        for c in cmds:
            self.req_counter[agent.id] += 1
            c["accountId"] = agent.id
            c["requestKey"] = f"{agent.id}:{self.req_counter[agent.id]}"
        self.batch_counter[agent.id] += 1
        due = tick + agent.latency()
        self.pending[due].append((_order_key(self.spec.seed, agent.id, self.batch_counter[agent.id]), tick, agent.id, cmds))

    def run(self) -> dict[str, Any]:
        sc = self.sc
        self.bridge.reset(sc.fee_bps)
        T = sc.ticks
        for t in range(T):
            it = intensity(t, sc.night_activity)

            # 1. this minute's commands: exogenous issuance first, then due orders in deterministic order
            batches = sorted(self.pending.pop(t, []), key=lambda b: (b[0], b[1]))
            cmds = list(self.issuance.pop(t, []))
            for _, _, aid, bc in batches:
                cmds.extend(bc)
            if cmds:
                res = self.bridge.execute(cmds, depth=20)
                self.books = res["books"]
                for c, r in zip(cmds, res["results"]):
                    if c["type"] == "placeOrder":
                        cls = self.agents[c["accountId"]].cls if c["accountId"] in self.agents else "?"
                        self.metrics.on_order(cls, r)
                        if r["ok"]:
                            self.order_owner_cls[r["orderId"]] = cls
                    elif not r["ok"] and c["type"] == "cancelOrder":
                        self.metrics.on_cancel_reject(r["code"])
                for tr in res["trades"]:
                    self.tape.on_trade(tr["market"], tr["price"], t)
                    self.metrics.on_trade(t, tr, self._cls(tr["buyer"]), self._cls(tr["seller"]))
                    for side in ("buyer", "seller"):
                        a = self.agents.get(tr[side])
                        if isinstance(a, Explorer) or isinstance(a, Collector) or isinstance(a, ImpatientBuyer):
                            a.next_decision = min(a.next_decision, t + 1)
                if self.spec.check_invariants:
                    v = self.bridge.check()
                    assert not v, f"engine invariants broken at tick {t}: {v}"

            # 2. arrivals and scans wake agents up
            for a in self.arrivals.pop(t, []):
                self.agents[a.id] = a
            for e, _ in self.exo.scans.get(t, []):
                self.explorers[e].wake(t)

            # 3. decisions
            due = [a for a in self.agents.values() if a.active and a.next_decision <= t]
            if self.spec.mm.kind != "none" and self.mm not in due:
                due.append(self.mm)
            if due:
                accts = self.bridge.accounts([a.id for a in due])
                for a in due:
                    view = View(t, self.books, accts[a.id], self.tape, it)
                    if a is self.mm:
                        self._observe_mm(t, accts[a.id])
                    self.submit(a, t, a.decide(view))

            if t % 5 == 0:
                self.metrics.sample_books(t, self.books, self._mm_orders_cache)

        return self._finish()

    _mm_orders_cache: list[dict[str, Any]] = []

    def _cls(self, account: str) -> str:
        a = self.agents.get(account)
        return a.cls if a else "?"

    def _observe_mm(self, t: int, acct: dict[str, Any]) -> None:
        if self.spec.mm.kind == "none":
            return
        self._mm_orders_cache = acct["orders"]
        units = {m: h[0] for m, h in acct["units"].items()}
        cash = acct["coins"][0]
        liq = cash + liquidation_value(units, self.books, acct["orders"], self.sc.fee_bps)
        last = cash + sum(q * (self.tape.m[m].last or self.catalog[m]) for m, q in units.items())
        self.mm.observe_equity(t, liq)
        self.metrics.on_mm_state(t, cash, units, liq, last, self.mm)

    def _finish(self) -> dict[str, Any]:
        T = self.sc.ticks
        final = self.bridge.accounts([MM_ID] + [e.id for e in self.explorers])
        if self.spec.mm.kind != "none":
            self._observe_mm(T, final[MM_ID])
        holdings = self.bridge.accounts([a.id for a in self.agents.values() if a.cls != "mm"])
        stats = self.bridge.stats()
        violations = self.bridge.check()
        return self.metrics.summarize(
            T,
            agents=list(self.agents.values()),
            explorers=self.explorers,
            mm=self.mm,
            holdings=holdings,
            engine_stats=stats,
            violations=violations,
            tape=self.tape,
            explorer_received=self._explorer_received(),
        )

    def _explorer_received(self) -> dict[str, int]:
        out: dict[str, int] = defaultdict(int)
        for events in self.exo.scans.values():
            for e, _ in events:
                out[f"ex{e}"] += 1
        return out
