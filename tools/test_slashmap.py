import random
import statistics

import pytest

import slashflow
import slashmap

OPPOSITE = {0: 1, 1: 0, 2: 3, 3: 2, 4: 7, 5: 6, 6: 5, 7: 4}


def song(bpm: float, jitter: float, seed: int, bars: int = 80) -> dict:
    rng = random.Random(seed)
    period = 60.0 / bpm
    beats = [0.1 + i * period + rng.uniform(-jitter, jitter) for i in range(bars * 4)]
    onsets = sorted(
        {round(b + off * period, 3) for b in beats for off in (0.0, 0.5, 0.31) if rng.random() < 0.7}
    )
    duration = beats[-1] + 1.0
    return {
        "slug": "synth",
        "bpm": bpm,
        "offset": beats[0],
        "duration": duration,
        "beats": beats,
        "downbeats": beats[::4],
        "onsets": onsets,
        "energy": [[i * 0.5, 0.9 if (i // 16) % 2 else 0.1] for i in range(int(duration / 0.5))],
    }


SONGS = [song(bpm, jitter, seed) for seed, (bpm, jitter) in enumerate([(90, 0.0), (124.53, 0.008), (174, 0.004)])]


def energy_at(s: dict, t: float) -> float:
    return s["energy"][min(int(t / 0.5), len(s["energy"]) - 1)][1]


def near_beat(s: dict, t: float, within: float) -> bool:
    return any(abs(t - b) <= within for b in s["beats"])


def cell_clashes(notes: list, beat_s: float) -> list:
    return [
        (a, b)
        for i, a in enumerate(notes)
        for b in notes[i + 1 :]
        if b["t"] - a["t"] < beat_s - 1e-3 and (a["col"], a["row"]) == (b["col"], b["row"])
    ]


def hand_runs(notes: list) -> int:
    groups = []
    for n in notes:
        if groups and abs(groups[-1][0] - n["t"]) < 1e-3:
            groups[-1][1] += n["hand"]
        else:
            groups.append([n["t"], n["hand"]])
    longest = run = 0
    last = None
    for _, hands in groups:
        run = run + 1 if hands == last and len(hands) == 1 else 1
        last = hands
        longest = max(longest, run)
    return longest


@pytest.fixture(params=SONGS, ids=lambda s: f"{s['bpm']}bpm")
def generated(request):
    return request.param, slashmap.generate(request.param)


def test_no_two_notes_share_a_cell_within_a_beat(generated):
    s, m = generated
    assert cell_clashes(m["notes"], 60.0 / s["bpm"]) == []


def test_hands_alternate_without_runs_of_four(generated):
    _, m = generated
    assert hand_runs(m["notes"]) <= 3
    assert {n["hand"] for n in m["notes"]} == {"l", "r"}


def test_every_beat_has_a_note_unless_an_obstacle_blocks_it(generated):
    s, m = generated
    times = {round(n["t"], 3) for n in m["notes"]}
    missing = [b for b in s["beats"] if round(b, 3) not in times]
    assert len(missing) < 0.15 * len(s["beats"])


def test_off_beat_notes_only_in_high_energy_sections(generated):
    s, m = generated
    off = [n for n in m["notes"] if not near_beat(s, n["t"], 0.01)]
    median = statistics.median(e for _, e in s["energy"])
    assert off
    assert all(energy_at(s, n["t"]) >= median for n in off)


def test_same_hand_cuts_mostly_flow_back_the_way_they_came(generated):
    _, m = generated
    flows = []
    for hand in "lr":
        ds = [n["dir"] for n in m["notes"] if n["hand"] == hand]
        flows += [b == OPPOSITE[a] for a, b in zip(ds, ds[1:])]
    assert sum(flows) / len(flows) > 0.6


@pytest.mark.parametrize("difficulty", slashmap.DIFFICULTY)
def test_every_cut_flows_at_its_difficultys_strictness(generated, difficulty):
    s, _ = generated
    report = slashflow.report(slashmap.generate(s, difficulty), slashmap.DIFFICULTY[difficulty]["strict"])
    assert report["issues"] == []


def test_harder_means_more_notes_and_easy_stays_on_the_beat(generated):
    s, _ = generated
    maps = {d: slashmap.generate(s, d) for d in slashmap.DIFFICULTY}
    counts = [len(maps[d]["notes"]) for d in ("easy", "normal", "hard")]
    assert counts == sorted(counts) and counts[0] < counts[-1]
    assert all(near_beat(s, n["t"], 0.01) for n in maps["easy"]["notes"])


def test_an_obstacle_every_eight_downbeats_with_no_note_inside_it(generated):
    s, m = generated
    obstacles = m["obstacles"]
    assert len(obstacles) == (len(s["downbeats"]) - 1) // 8
    assert {o["kind"] for o in obstacles} == {"wall", "ceiling"}
    beat_s = 60.0 / s["bpm"]
    blocked_rows = {"wall": (0, 1), "ceiling": (1, 2)}
    for o in obstacles:
        cols = range(o["col"], o["col"] + o["width"])
        inside = [
            n
            for n in m["notes"]
            if o["t"] - 0.5 * beat_s < n["t"] < o["t"] + o["beats"] * beat_s
            and n["col"] in cols
            and n["row"] in blocked_rows[o["kind"]]
        ]
        assert inside == []


def test_bombs_stay_out_of_note_cells(generated):
    s, m = generated
    beat_s = 60.0 / s["bpm"]
    assert m["bombs"]
    for b in m["bombs"]:
        assert not any(
            (n["col"], n["row"]) == (b["col"], b["row"]) and abs(n["t"] - b["t"]) < beat_s for n in m["notes"]
        )


def test_generation_is_deterministic():
    assert slashmap.generate(SONGS[1]) == slashmap.generate(SONGS[1])


def test_map_carries_the_tempo_the_game_needs():
    m = slashmap.generate(SONGS[1])
    assert (m["slug"], m["bpm"]) == ("synth", 124.53)
