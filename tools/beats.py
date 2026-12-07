"""Analyse a song into the beat JSON the rhythm apps read: beats.py <input audio> <slug>."""
import json
import subprocess
import sys
from pathlib import Path

import librosa
import numpy as np

SR = 22050
HOP = 128
ENERGY_STEP_S = 0.5
SNAP_S = 0.03
BEATS_PER_BAR = 4


def convert(src: Path, dst: Path) -> None:
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", str(src), "-vn", "-c:a", "libvorbis", "-q:a", "5", str(dst)], check=True)


def snap_to_onsets(beats: np.ndarray, onsets: np.ndarray) -> np.ndarray:
    if len(onsets) == 0:
        return beats
    nearest = onsets[np.abs(onsets[None, :] - beats[:, None]).argmin(axis=1)]
    return np.where(np.abs(nearest - beats) <= SNAP_S, nearest, beats)


def pick_downbeats(beats: np.ndarray, strength: np.ndarray, frame_times: np.ndarray) -> np.ndarray:
    if len(beats) == 0:
        return beats
    at_beat = np.interp(beats, frame_times, strength)
    phase = max(range(min(BEATS_PER_BAR, len(beats))), key=lambda p: at_beat[p::BEATS_PER_BAR].sum())
    return beats[phase::BEATS_PER_BAR]


def energy_curve(y: np.ndarray, duration: float) -> list[list[float]]:
    rms = librosa.feature.rms(y=y, frame_length=2048, hop_length=HOP)[0]
    times = librosa.times_like(rms, sr=SR, hop_length=HOP)
    grid = np.arange(0.0, duration, ENERGY_STEP_S)
    values = np.array([rms[(times >= t) & (times < t + ENERGY_STEP_S)].mean() if ((times >= t) & (times < t + ENERGY_STEP_S)).any() else 0.0 for t in grid])
    peak = values.max()
    values = values / peak if peak > 0 else values
    return [[round(float(t), 3), round(float(v), 4)] for t, v in zip(grid, values)]


def analyse(path: Path, slug: str, title: str, ogg_name: str) -> dict:
    y, _ = librosa.load(str(path), sr=SR, mono=True)
    duration = len(y) / SR
    strength = librosa.onset.onset_strength(y=y, sr=SR, hop_length=HOP)
    frame_times = librosa.times_like(strength, sr=SR, hop_length=HOP)
    onsets = librosa.onset.onset_detect(onset_envelope=strength, sr=SR, hop_length=HOP, units="time")
    tempo, beat_times = librosa.beat.beat_track(onset_envelope=strength, sr=SR, hop_length=HOP, units="time")
    beats = snap_to_onsets(np.asarray(beat_times), onsets)
    downbeats = pick_downbeats(beats, strength, frame_times)
    return {
        "slug": slug, "title": title, "file": ogg_name, "duration": round(duration, 3),
        "bpm": round(float(np.atleast_1d(tempo)[0]), 2), "offset": round(float(beats[0]), 3) if len(beats) else 0.0,
        "beats": [round(float(t), 3) for t in beats], "downbeats": [round(float(t), 3) for t in downbeats],
        "onsets": [round(float(t), 3) for t in onsets], "energy": energy_curve(y, duration),
    }


def main(src: Path, slug: str) -> None:
    songs = Path(__file__).resolve().parent.parent / "songs"
    songs.mkdir(parents=True, exist_ok=True)
    ogg = songs / f"{slug}.ogg"
    convert(src, ogg)
    result = analyse(ogg, slug, src.stem, ogg.name)
    (songs / f"{slug}.beats.json").write_text(json.dumps(result))
    print(f"{slug}: {result['bpm']} bpm, {len(result['beats'])} beats, {result['duration']} s")


if __name__ == "__main__":
    main(Path(sys.argv[1]), sys.argv[2])
