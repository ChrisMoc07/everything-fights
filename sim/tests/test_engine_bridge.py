"""The simulator uses the real engine: same rules, same results."""


def test_worked_example_through_the_bridge(bridge):
    bridge.reset(fee_bps=0)
    r = bridge.execute([
        {"type": "issueUnits", "accountId": "s", "requestKey": "1", "market": "cactus_v1", "quantity": 3, "rewardRef": "u1"},
        {"type": "issueCoins", "accountId": "b", "requestKey": "2", "amount": 500, "rewardRef": "c1"},
        {"type": "placeOrder", "accountId": "s", "requestKey": "3", "market": "cactus_v1", "side": "sell", "limitPrice": 40, "quantity": 3},
        {"type": "placeOrder", "accountId": "b", "requestKey": "4", "market": "cactus_v1", "side": "buy", "limitPrice": 45, "quantity": 2},
    ])
    assert r["results"][3] == {"ok": True, "orderId": "o2", "state": "filled", "filled": 2, "remaining": 0}
    assert [(t["price"], t["qty"]) for t in r["trades"]] == [(40, 2)]
    assert r["books"]["cactus_v1"] == {"b": [], "a": [[40, 1]]}
    acct = bridge.accounts(["b"])["b"]
    assert acct["coins"] == [420, 0]
    assert bridge.check() == []


def test_engine_rejections_reach_python(bridge):
    bridge.reset()
    r = bridge.execute([
        {"type": "placeOrder", "accountId": "ghost", "requestKey": "1", "market": "cactus_v1", "side": "buy", "limitPrice": 5, "quantity": 1},
        {"type": "placeOrder", "accountId": "ghost", "requestKey": "2", "market": "cactus_v1", "side": "buy", "limitPrice": 5.5, "quantity": 1},
    ])
    assert r["results"] == [{"ok": False, "code": "ACCOUNT_NOT_FOUND"}, {"ok": False, "code": "INVALID_PRICE"}]


def test_reset_clears_state(bridge):
    bridge.reset()
    bridge.execute([{"type": "issueCoins", "accountId": "x", "requestKey": "1", "amount": 5, "rewardRef": "r"}])
    bridge.reset()
    assert bridge.stats()["commands"] == 0
