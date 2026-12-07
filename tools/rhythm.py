"""What the rhythm games' map generators share: the song's phrases and energy, the one-line-per-event map layout, and
how well a map's density follows the music."""
import json
import statistics

BARS_PER_PHRASE = 4
BEATS_PER_BAR = 4
# Phrase energy (0..1 of the song's loudest half-second) below which nothing happens.
REST_ENERGY = 0.12
LEVELS = ("calm", "mid", "loud", "peak")


def energy_at(energy: list, t: float) -> float:
    return energy[min(max(int(t / 0.5), 0), len(energy) - 1)][1]


def phrases(song: dict) -> list:
    """Phrases of BARS_PER_PHRASE bars from the downbeats, each with its mean energy and a level: rest below REST_ENERGY,
    else calm, mid, loud or peak by the energy's rank among the song's phrases."""
    downs = song["downbeats"] or song["beats"][::BEATS_PER_BAR]
    starts = downs[::BARS_PER_PHRASE]
    ends = starts[1:] + [song["duration"]]
    out = []
    for t, end in zip(starts, ends):
        samples = [v for s, v in song["energy"] if t <= s < end] or [energy_at(song["energy"], t)]
        out.append({"t": round(t, 3), "end": round(end, 3), "energy": round(sum(samples) / len(samples), 3)})
    loud = sorted(p["energy"] for p in out if p["energy"] >= REST_ENERGY)
    for p in out:
        if p["energy"] < REST_ENERGY:
            p["level"] = "rest"
            continue
        rank = sum(e < p["energy"] for e in loud) / max(len(loud) - 1, 1)
        p["level"] = "calm" if rank < 0.25 else "mid" if rank < 0.55 else "loud" if rank < 0.85 else "peak"
    return out


def dumps(m: dict, head: tuple, lists: tuple) -> str:
    """The map's `head` keys on the first line, then one entry of each of `lists` per line, so a hand edit is a one-line diff."""
    rows = lambda key: ",\n".join(" " + json.dumps(x) for x in m[key])
    first = json.dumps({k: m[k] for k in head})[:-1]
    return first + "".join(f',\n"{k}": [\n{rows(k)}]' for k in lists) + "}\n"


def intensity(pairs: list) -> float | None:
    """Pearson correlation of phrase energy with density, from (energy, density) pairs; None when either does not vary."""
    if len(pairs) < 2:
        return None
    xs, ys = zip(*pairs)
    if statistics.pstdev(xs) == 0 or statistics.pstdev(ys) == 0:
        return None
    return round(statistics.correlation(xs, ys), 3)
