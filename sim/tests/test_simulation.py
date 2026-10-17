"""Whole-simulation properties."""

from efsim.config import BASE, MMConfig, RunSpec
from efsim.run import run_one
from efsim.world import generate_exogenous

SHORT = BASE.with_(days=0.4)


def test_same_seed_same_world_same_result(bridge):
    spec = RunSpec(SHORT, MMConfig(kind="inventory"), seed=3, record_series=True)
    a = run_one(spec, bridge)
    b = run_one(spec, bridge)
    a.pop("runtime_s"), b.pop("runtime_s")
    assert a == b


def test_every_condition_faces_the_same_players_and_discoveries():
    a = generate_exogenous(BASE, 11)
    b = generate_exogenous(BASE, 11)
    assert a.scans == b.scans and a.impatient == b.impatient
    assert [(c.arrival, c.coins, c.targets, c.deadline) for c in a.collectors] == [
        (c.arrival, c.coins, c.targets, c.deadline) for c in b.collectors
    ]
    c = generate_exogenous(BASE, 12)
    assert c.impatient != a.impatient


def test_mm_does_not_change_the_exogenous_inputs(bridge):
    none = run_one(RunSpec(SHORT, MMConfig(kind="none"), seed=5), bridge)
    mm = run_one(RunSpec(SHORT, MMConfig(kind="fixed"), seed=5), bridge)
    assert none["collectors"] == mm["collectors"]
    assert none["impatient"] == mm["impatient"]
    assert none["explorer_duplicates"] == mm["explorer_duplicates"] or abs(none["explorer_duplicates"] - mm["explorer_duplicates"]) <= 6


def test_engine_invariants_hold_every_minute_for_every_strategy(bridge):
    for kind in ("none", "fixed", "inventory"):
        r = run_one(RunSpec(SHORT.with_(days=0.25), MMConfig(kind=kind), seed=9, check_invariants=True), bridge)
        assert r["invariant_violations"] == 0
        if kind != "none":
            assert r["mm_limit_breaches"] == 0


def test_metrics_are_in_range(bridge):
    r = run_one(RunSpec(SHORT, MMConfig(kind="inventory"), seed=2), bridge)
    for k in ("collector_completion", "impatient_fill", "two_sided_time", "ask_present_time", "explorer_sell_through"):
        v = r[k]
        assert v != v or 0.0 <= v <= 1.0, k  # NaN allowed when the cohort is empty
    assert r["trades"] > 0
