import math

from efsim.config import MMConfig
from efsim.experiment import TEST_SEEDS, TUNE_SEEDS, VALIDATE_SEEDS, STRESS_SEEDS, paired_delta, rank


def test_seed_sets_never_overlap():
    sets = [set(TUNE_SEEDS), set(VALIDATE_SEEDS), set(TEST_SEEDS), set(STRESS_SEEDS)]
    for i in range(len(sets)):
        for j in range(i + 1, len(sets)):
            assert not sets[i] & sets[j]


def test_paired_delta_is_per_seed():
    base = {1: {"x": 0.5}, 2: {"x": 0.1}, 3: {"x": 0.9}}
    other = {1: {"x": 0.6}, 2: {"x": 0.2}, 3: {"x": 1.0}}
    d = paired_delta(base, other, "x")
    assert math.isclose(d["mean"], 0.1) and math.isclose(d["lo"], 0.1) and math.isclose(d["hi"], 0.1)


def test_rank_prefers_feasible_settings():
    a, b = MMConfig(kind="fixed", half_spread=0.05), MMConfig(kind="fixed", half_spread=0.2)
    rows = []
    for s in range(5):
        rows.append({"mm": a.label(), "collector_completion": 0.9, "impatient_fill": 0.9, "mm_pnl_mark_last": -500, "mm_max_drawdown": 0.1})
        rows.append({"mm": b.label(), "collector_completion": 0.5, "impatient_fill": 0.5, "mm_pnl_mark_last": 100, "mm_max_drawdown": 0.1})
    ranked = rank([a, b], rows)
    assert ranked[0][0] == b and ranked[0][1]["feasible"] and not ranked[1][1]["feasible"]
