"""Player agents. Each decides only from what it could see at decision time (books, the public tape,
its own account), and its orders reach the exchange after a human reaction delay."""

from __future__ import annotations

import math
from dataclasses import dataclass, field
from typing import Any

import numpy as np

from .reference import Tape

Cmd = dict[str, Any]


@dataclass
class View:
    """What an agent can see when it decides."""

    tick: int
    books: dict[str, dict[str, list[list[int]]]]
    account: dict[str, Any]
    tape: Tape
    intensity: float

    def best_bid(self, m: str) -> int | None:
        b = self.books.get(m, {}).get("b") or []
        return b[0][0] if b else None

    def best_ask(self, m: str) -> int | None:
        a = self.books.get(m, {}).get("a") or []
        return a[0][0] if a else None

    def coins_available(self) -> int:
        owned, reserved = self.account["coins"]
        return owned - reserved

    def owned(self, m: str) -> int:
        return self.account["units"].get(m, [0, 0])[0]

    def reserved_units(self, m: str) -> int:
        return self.account["units"].get(m, [0, 0])[1]

    def my_orders(self, m: str | None = None, side: str | None = None) -> list[dict[str, Any]]:
        return [o for o in self.account["orders"] if (m is None or o["market"] == m) and (side is None or o["side"] == side)]


def place(m: str, side: str, price: int, qty: int) -> Cmd:
    return {"type": "placeOrder", "market": m, "side": side, "limitPrice": int(price), "quantity": int(qty)}


def cancel(order_id: str) -> Cmd:
    return {"type": "cancelOrder", "orderId": order_id}


class Agent:
    cls = "agent"

    def __init__(self, agent_id: str, rng: np.random.Generator, latency_mean: float):
        self.id = agent_id
        self.rng = rng
        self.latency_mean = latency_mean
        self.next_decision = 0
        self.active = True

    def latency(self) -> int:
        if self.latency_mean <= 1:
            return 1
        return int(self.rng.geometric(1.0 / self.latency_mean))

    def schedule(self, now: int, minutes: float, intensity: float) -> None:
        """Next decision in about `minutes`, slower when activity is low (night)."""
        gap = minutes / max(intensity, 0.05)
        self.next_decision = now + max(1, int(round(gap)))

    def decide(self, view: View) -> list[Cmd]:  # pragma: no cover - interface
        raise NotImplementedError


# --------------------------------------------------------------------------- explorers


@dataclass
class Listing:
    price: int
    floor: int
    listed_at: int


class Explorer(Agent):
    """Finds fighters by scanning. Keeps one of each type, sells duplicates patiently."""

    cls = "explorer"

    def __init__(self, agent_id, rng, latency_mean, catalog: dict[str, float], sigma: float):
        super().__init__(agent_id, rng, latency_mean)
        # private values, drawn once
        self.value = {m: v * float(rng.lognormal(0.0, sigma * 0.6)) for m, v in catalog.items()}
        self.listings: dict[str, Listing] = {}
        self.reprice_every = float(rng.uniform(45, 150))
        self.next_decision = 10**9  # wakes up when a scan lands
        self.listed_at: list[int] = []

    def wake(self, tick: int) -> None:
        self.next_decision = min(self.next_decision, tick + self.latency())

    def estimate(self, m: str, tape: Tape) -> float:
        last = tape.m[m].last
        return self.value[m] if last is None else 0.5 * self.value[m] + 0.5 * last

    def decide(self, v: View) -> list[Cmd]:
        cmds: list[Cmd] = []
        selling = False
        for m in self.value:
            owned, reserved = v.account["units"].get(m, [0, 0])
            for_sale = owned - 1  # keep one copy for the collection
            mine = v.my_orders(m, "sell")
            if for_sale <= 0:
                cmds += [cancel(o["id"]) for o in mine]
                self.listings.pop(m, None)
                continue
            selling = True
            est = self.estimate(m, v.tape)
            lst = self.listings.get(m)
            if lst is None or not mine:
                lst = Listing(max(1, math.ceil(est * float(self.rng.uniform(1.15, 1.6)))), max(1, int(0.6 * est)), v.tick)
                self.listings[m] = lst
                self.listed_at.append(v.tick)
                mine_qty = 0
                cmds += [cancel(o["id"]) for o in mine]
            else:
                mine_qty = reserved
            bid = v.best_bid(m)
            if bid is not None and bid >= max(lst.floor, int(0.85 * lst.price)):
                # good bid: sell into it (any remainder rests at that price)
                cmds += [cancel(o["id"]) for o in mine]
                cmds.append(place(m, "sell", bid, for_sale))
                self.listings[m] = Listing(bid, lst.floor, v.tick)
            elif mine_qty and v.tick - lst.listed_at >= self.reprice_every and lst.price > lst.floor:
                new_price = max(lst.floor, int(lst.price * 0.93))
                cmds += [cancel(o["id"]) for o in mine]
                cmds.append(place(m, "sell", new_price, for_sale))
                self.listings[m] = Listing(new_price, lst.floor, v.tick)
            elif for_sale > mine_qty:
                # list new duplicates at the current asking price; existing orders keep their priority
                cmds.append(place(m, "sell", lst.price, for_sale - mine_qty))
        if selling:
            self.schedule(v.tick, self.reprice_every / 2, v.intensity)
        else:
            self.next_decision = 10**9
        return cmds


# --------------------------------------------------------------------------- collectors


@dataclass
class CollectorPlan:
    arrival: int
    coins: int
    targets: dict[str, float]  # market -> private valuation
    deadline: int


class Collector(Agent):
    """Wants a set of fighter types before a deadline. Takes asks under its value, otherwise bids,
    raising the bid as the deadline approaches."""

    cls = "collector"

    def __init__(self, agent_id, rng, latency_mean, plan: CollectorPlan):
        super().__init__(agent_id, rng, latency_mean)
        self.plan = plan
        self.next_decision = plan.arrival + self.latency()
        self.completed_at: int | None = None
        self.gave_up_at: int | None = None
        self.bought: dict[str, int] = {}  # market -> price paid (first unit)

    def decide(self, v: View) -> list[Cmd]:
        p = self.plan
        missing = [m for m in p.targets if v.owned(m) == 0]
        cmds: list[Cmd] = []
        if not missing:
            self.completed_at = v.tick
            self.active = False
            return [cancel(o["id"]) for o in v.my_orders()]
        if v.tick >= p.deadline:
            self.gave_up_at = v.tick
            self.active = False
            return [cancel(o["id"]) for o in v.my_orders()]

        progress = (v.tick - p.arrival) / max(p.deadline - p.arrival, 1)
        budget = v.coins_available() + sum(o["price"] * o["remaining"] for o in v.my_orders(side="buy"))
        for m in missing:
            val = p.targets[m]
            ask = v.best_ask(m)
            mine = v.my_orders(m, "buy")
            if ask is not None and ask <= val and ask <= budget:
                cmds += [cancel(o["id"]) for o in mine]
                cmds.append(place(m, "buy", ask, 1))
                budget -= ask
                continue
            target = max(1, int(val * (0.55 + 0.4 * min(progress, 1.0))))
            if ask is not None:
                target = min(target, ask - 1) if ask > 1 else target
            if target < 1 or target > budget:
                cmds += [cancel(o["id"]) for o in mine]
                continue
            if mine and mine[0]["price"] == target:
                budget -= target
                continue
            cmds += [cancel(o["id"]) for o in mine]
            cmds.append(place(m, "buy", target, 1))
            budget -= target
        self.schedule(v.tick, float(self.rng.uniform(20, 60)), v.intensity)
        return cmds


# --------------------------------------------------------------------------- impatient buyers


class ImpatientBuyer(Agent):
    """Wants one specific fighter right now. Buys if the best ask is under its value within a short
    window, otherwise leaves (unfilled demand)."""

    cls = "impatient"

    def __init__(self, agent_id, rng, latency_mean, arrival: int, market: str, value: float, window: int):
        super().__init__(agent_id, rng, latency_mean)
        self.arrival = arrival
        self.market = market
        self.value = value
        self.window = window
        self.next_decision = arrival + self.latency()
        self.filled_at: int | None = None
        self.left_at: int | None = None

    def decide(self, v: View) -> list[Cmd]:
        if v.owned(self.market) > 0:
            self.filled_at = self.filled_at or v.tick
            self.active = False
            return [cancel(o["id"]) for o in v.my_orders()]
        cmds = [cancel(o["id"]) for o in v.my_orders()]  # no resting orders: take or leave
        if v.tick - self.arrival > self.window:
            self.left_at = v.tick
            self.active = False
            return cmds
        ask = v.best_ask(self.market)
        if ask is not None and ask <= self.value and ask <= v.coins_available() + sum(
            o["price"] * o["remaining"] for o in v.my_orders(side="buy")
        ):
            cmds.append(place(self.market, "buy", ask, 1))
        self.next_decision = v.tick + 5
        return cmds
