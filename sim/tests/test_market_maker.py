import math

import numpy as np

from efsim.agents import View
from efsim.config import MMConfig
from efsim.market_maker import MarketMaker, book_ex_own, liquidation_value
from efsim.reference import Tape

CAT = {"cactus_v1": 30.0, "flytrap_v1": 450.0}


def view(books, coins=10_000, units=None, orders=None, tape=None, tick=100):
    acct = {"coins": [coins, 0], "units": {m: [q, 0] for m, q in (units or {}).items()}, "orders": orders or []}
    return View(tick, books, acct, tape or Tape(CAT), 1.0)


def mm(kind="inventory", **kw):
    return MarketMaker("mm", np.random.default_rng(0), MMConfig(kind=kind, **kw), CAT, fee_bps=200)


def test_liquidation_walks_other_players_bids_after_fees_and_ignores_own():
    books = {"cactus_v1": {"b": [[30, 2], [25, 5]], "a": []}}
    own = [{"market": "cactus_v1", "side": "buy", "price": 30, "remaining": 1, "id": "o1"}]
    # 1 at 30 (the other unit at 30 is ours), 2 at 25; fee 2% floored per level
    v = liquidation_value({"cactus_v1": 3}, books, own, fee_bps=200)
    assert v == (30 - 0) + (50 - 1)
    # beyond visible depth is worth nothing
    assert liquidation_value({"cactus_v1": 100}, {"cactus_v1": {"b": [[10, 1]], "a": []}}, [], 0) == 10


def test_book_excluding_own_orders():
    books = {"cactus_v1": {"b": [[31, 2], [29, 1]], "a": [[35, 1], [40, 3]]}}
    own = [
        {"market": "cactus_v1", "side": "buy", "price": 31, "remaining": 2, "id": "a"},
        {"market": "cactus_v1", "side": "sell", "price": 35, "remaining": 1, "id": "b"},
    ]
    assert book_ex_own(view(books), "cactus_v1", own) == (29, 40)


def test_quotes_are_integers_ordered_and_within_limits():
    m = mm(half_spread=0.1)
    for q in range(0, m.qmax["cactus_v1"] + 1):
        bid, ask = m.target_quotes(view({}), "cactus_v1", q, [])
        if bid:
            assert isinstance(bid[0], int) and bid[0] >= 1 and 1 <= bid[1] and q + bid[1] <= m.qmax["cactus_v1"]
        if ask:
            assert ask[1] <= q
        if bid and ask:
            assert bid[0] < ask[0]
    bid, _ = m.target_quotes(view({}), "cactus_v1", m.qmax["cactus_v1"], [])
    assert bid is None  # full: no more buying


def test_inventory_skew_lowers_quotes_when_long():
    m = mm(half_spread=0.1, skew=0.5)
    flat_bid, _ = m.target_quotes(view({}), "cactus_v1", 0, [])
    long_bid, long_ask = m.target_quotes(view({}), "cactus_v1", m.qmax["cactus_v1"] - 1, [])
    assert long_bid[0] < flat_bid[0]


def test_reduce_only_after_drawdown_limit():
    m = mm(drawdown_limit=0.2)
    m.observe_equity(1, 15_000)
    m.observe_equity(2, 15_000 * 0.75)
    assert m.reduce_only
    bid, ask = m.target_quotes(view({}), "cactus_v1", 3, [])
    assert bid is None and ask is not None


def test_no_quotes_when_reference_is_stale():
    tape = Tape(CAT)
    tape.on_trade("cactus_v1", 30, tick=0)
    m = mm(reference="ewma", stale_after_min=60)
    bid, ask = m.target_quotes(view({}, tape=tape, tick=500), "cactus_v1", 2, [])
    assert bid is None and ask is None and m.skipped_invalid == 1


def test_bids_never_exceed_cash():
    m = mm(kind="fixed", half_spread=0.05, quote_size=5)
    cmds = m.decide(view({}, coins=200))
    notional = sum(c["limitPrice"] * c["quantity"] for c in cmds if c["type"] == "placeOrder" and c["side"] == "buy")
    assert notional <= 200


def test_none_strategy_does_nothing():
    assert mm(kind="none").decide(view({})) == []
