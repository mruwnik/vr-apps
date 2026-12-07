#!/usr/bin/env python3
"""Synthesises the shipped songs into songs/<slug>.{ogg,beats.json} and writes every rhythm game's maps for them:
groove.py [slug...] [--no-maps]

Original songs anyone can have, so the rhythm apps ship playable maps across a workout's tempos. The beats are known
exactly, so no analysis.
"""
import argparse
import json
import subprocess
import wave
from pathlib import Path

import numpy as np

import addsong

ROOT = Path(__file__).resolve().parent.parent
SR = 44100
ENERGY_STEP_S = 0.5
DIFFICULTIES = ["easy", "normal", "hard"]

# Root notes in Hz, one per bar, cycling.
A1, B1, C2, D2, E2, F1, G1 = 55.0, 61.74, 65.41, 73.42, 82.41, 43.65, 49.0
# (bars, layers) sections give the energy curve the map generators read. Layers: kick (beats 1 and 3), four (every
# beat), broken (1 and the and of 2), snare and clap (2 and 4), hat (offbeat 8ths, long with "open"), hat16, bass (on
# the beat), bass_off (offbeats), arp (16ths over the root's chord), pad (a held chord per bar).
TRACKS = {
    "warmup-100": {
        "title": "Warm-up 100", "bpm": 100.0, "seed": 100, "roots": [A1, F1, C2, G1],
        "sections": [(8, {"pad", "hat"}), (16, {"kick", "hat", "bass", "pad"}), (16, {"kick", "snare", "hat", "bass", "pad"}),
                     (8, {"hat", "bass", "pad"}), (16, {"kick", "snare", "hat", "bass", "pad", "arp"}), (8, {"kick", "hat", "pad"})],
    },
    "groove-120": {
        "title": "Groove 120", "bpm": 120.0, "seed": 120, "roots": [A1, F1, C2, G1],
        "sections": [(8, {"kick", "hat"}), (16, {"kick", "snare", "hat", "bass"}), (8, {"hat", "bass"}),
                     (16, {"kick", "snare", "hat", "bass", "open"})],
    },
    "stride-128": {
        "title": "Stride 128", "bpm": 128.0, "seed": 128, "roots": [D2, D2, B1, G1],
        "sections": [(8, {"four", "hat16"}), (24, {"four", "clap", "hat", "open", "bass_off"}), (8, {"hat16", "bass_off", "pad"}),
                     (32, {"four", "clap", "hat", "open", "hat16", "bass_off", "arp"}), (8, {"four", "hat"})],
    },
    "drive-140": {
        "title": "Drive 140", "bpm": 140.0, "seed": 140, "roots": [E2, C2, D2, B1],
        "sections": [(8, {"broken", "hat16"}), (24, {"broken", "snare", "hat16", "bass"}), (8, {"hat", "bass", "pad"}),
                     (40, {"broken", "snare", "hat16", "bass", "arp"}), (16, {"broken", "snare", "hat", "bass"})],
    },
    "surge-150": {
        "title": "Surge 150", "bpm": 150.0, "seed": 150, "roots": [A1, A1, F1, G1],
        "sections": [(8, {"four", "hat"}), (24, {"four", "clap", "hat16", "bass_off"}), (8, {"hat16", "pad", "arp"}),
                     (48, {"four", "clap", "snare", "hat16", "hat", "open", "bass_off", "arp"}), (16, {"four", "hat16", "bass_off"})],
    },
}
CHORD = [1.0, 1.2, 1.5, 2.0]  # root, minor third, fifth, octave


def env(n: int, decay_s: float) -> np.ndarray:
    return np.exp(-np.arange(n) / (decay_s * SR))


def kick() -> np.ndarray:
    n = int(0.35 * SR)
    freq = 45 + 75 * env(n, 0.04)
    return np.sin(2 * np.pi * np.cumsum(freq) / SR) * env(n, 0.12)


def snare(rng: np.random.Generator) -> np.ndarray:
    n = int(0.2 * SR)
    t = np.arange(n) / SR
    return (0.6 * rng.standard_normal(n) * env(n, 0.05) + 0.5 * np.sin(2 * np.pi * 185 * t) * env(n, 0.03)) * 0.7


def clap(rng: np.random.Generator) -> np.ndarray:
    n = int(0.25 * SR)
    taps = sum(np.concatenate([np.zeros(int(k * 0.011 * SR)), env(n, 0.03 if k == 3 else 0.006)])[:n] for k in range(4))
    return np.diff(rng.standard_normal(n + 1)) * taps * 0.25


def hat(rng: np.random.Generator, length_s: float) -> np.ndarray:
    n = int(length_s * SR)
    return np.diff(rng.standard_normal(n + 1)) * env(n, length_s / 4) * 0.12


def bass(freq: float, length_s: float) -> np.ndarray:
    n = int(length_s * SR)
    t = np.arange(n) / SR
    saw = 2 * ((freq * t) % 1.0) - 1
    return saw * np.minimum(1.0, (n - np.arange(n)) / (0.02 * SR)) * 0.25


def pluck(freq: float, length_s: float) -> np.ndarray:
    n = int(length_s * SR)
    t = np.arange(n) / SR
    return np.sign(np.sin(2 * np.pi * freq * t)) * env(n, length_s / 3) * 0.06


def pad(freq: float, length_s: float) -> np.ndarray:
    n = int(length_s * SR)
    t = np.arange(n) / SR
    swell = np.minimum(1.0, np.minimum(t, length_s - t) / 0.4)
    return sum(np.sin(2 * np.pi * freq * 2 * k * t) for k in CHORD[:3]) * swell * 0.05


def render(spec: dict, slug: str) -> tuple[np.ndarray, dict]:
    rng = np.random.default_rng(spec["seed"])
    beat = 60.0 / spec["bpm"]
    roots = spec["roots"]
    bars = sum(b for b, _ in spec["sections"])
    out = np.zeros(int((bars * 4 * beat + 1.0) * SR))
    onsets: set[float] = set()

    def put(t: float, sound: np.ndarray) -> None:
        i = int(round(t * SR))
        out[i:i + len(sound)] += sound[:len(out) - i]
        onsets.add(round(t, 3))

    bar = 0
    for count, layers in spec["sections"]:
        for _ in range(count):
            t0 = bar * 4 * beat
            root = roots[bar % len(roots)]
            if "pad" in layers:
                put(t0, pad(root, 4 * beat))
            for b in range(4):
                t = t0 + b * beat
                if ("kick" in layers and b in (0, 2)) or "four" in layers or ("broken" in layers and b == 0):
                    put(t, kick())
                if "broken" in layers and b == 1:
                    put(t + beat / 2, kick())
                if "snare" in layers and b in (1, 3):
                    put(t, snare(rng))
                if "clap" in layers and b in (1, 3):
                    put(t, clap(rng))
                if "hat" in layers:
                    put(t + beat / 2, hat(rng, 0.25 if "open" in layers else 0.06))
                if "hat16" in layers:
                    for k in (0, 1, 3):
                        put(t + k * beat / 4, hat(rng, 0.04))
                if "bass" in layers:
                    put(t, bass(root, beat * 0.9))
                if "bass_off" in layers:
                    put(t + beat / 2, bass(root, beat * 0.45))
                if "arp" in layers:
                    for k in range(4):
                        put(t + k * beat / 4, pluck(root * 4 * CHORD[(b * 4 + k) % len(CHORD)], beat / 4))
            bar += 1
    out /= np.abs(out).max() * 1.1
    beats = [round(i * beat, 3) for i in range(bars * 4)]
    duration = len(out) / SR
    grid = np.arange(0.0, duration, ENERGY_STEP_S)
    rms = np.array([np.sqrt(np.mean(out[int(t * SR):int((t + ENERGY_STEP_S) * SR)] ** 2)) for t in grid])
    rms /= rms.max()
    song = {
        "slug": slug, "title": spec["title"], "file": f"{slug}.ogg", "duration": round(duration, 3), "bpm": spec["bpm"],
        "offset": 0.0, "beats": beats, "downbeats": beats[::4], "onsets": sorted(onsets),
        "energy": [[round(float(t), 3), round(float(v), 4)] for t, v in zip(grid, rms)],
    }
    return out, song


def write_song(slug: str, songs: Path) -> dict:
    audio, song = render(TRACKS[slug], slug)
    wav = songs / f"{slug}.wav"
    with wave.open(str(wav), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes((audio * 32767).astype("<i2").tobytes())
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", str(wav), "-c:a", "libvorbis", "-q:a", "5",
                    str(songs / song["file"])], check=True)
    wav.unlink()
    (songs / f"{slug}.beats.json").write_text(json.dumps(song))
    return song


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("slugs", nargs="*", help=f"default: every track ({', '.join(TRACKS)})")
    p.add_argument("--no-maps", action="store_true", help="only the audio and beats")
    a = p.parse_args()
    unknown = set(a.slugs) - set(TRACKS)
    if unknown:
        p.error(f"no such track: {', '.join(unknown)}")
    songs = ROOT / "songs"
    songs.mkdir(exist_ok=True)
    for slug in a.slugs or TRACKS:
        song = write_song(slug, songs)
        print(f"{slug}: {song['title']}, {len(song['beats'])} beats, {song['duration']} s")
        if a.no_maps:
            continue
        for game, gen in addsong.GAMES.items():
            maps = ROOT / "apps" / game / "maps"
            maps.mkdir(parents=True, exist_ok=True)
            for (path, _, report), d in zip(gen.write(song, maps, DIFFICULTIES), DIFFICULTIES):
                print(f"  {game:9} {d:6} flow {report['flow']}% ({report['flagged']} flagged)  {path.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
