#!/usr/bin/env python3
"""Add a song to the rhythm games in one go:
addsong.py <audio file> [--slug S] [--bpm X] [--offset S] [--game G]... [--difficulty D]... [--force]

Converts the audio to songs/<slug>.ogg, finds its beats (songs/<slug>.beats.json), writes each game's map per difficulty
to apps/<game>/maps/ and prints each map's check. A running game lists the song within a couple of seconds.
"""
import os
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
VENV_PYTHON = ROOT / ".venv" / "bin" / "python"
# The analysis needs librosa, which lives in the repo's venv: rerun under it when started with another python.
if __name__ == "__main__" and VENV_PYTHON.exists() and Path(sys.prefix).resolve() != VENV_PYTHON.parent.parent.resolve():
    os.execv(VENV_PYTHON, [str(VENV_PYTHON), *sys.argv])

import argparse  # noqa: E402
import json  # noqa: E402
import re  # noqa: E402
import shutil  # noqa: E402
import subprocess  # noqa: E402

import numpy as np  # noqa: E402

import beats  # noqa: E402
import beatshotmap  # noqa: E402
import drumsmap  # noqa: E402
import padmap  # noqa: E402
import slashmap  # noqa: E402
import weavemap  # noqa: E402

# Each game's map generator: write(song, maps_dir, difficulties) -> [(path, map, report)], plus DIFFICULTY and map_name.
GAMES = {"slash": slashmap, "beatshot": beatshotmap, "weave": weavemap, "pads": padmap, "drums": drumsmap}
MIN_BEATS = 8
BEATS_PER_BAR = 4


class AddSongError(Exception):
    pass


def slugify(name: str) -> str:
    return re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-")


def regrid(song: dict, bpm: float | None, offset: float | None) -> dict:
    """Replaces the detected beats with an exact grid where the detection was wrong."""
    bpm = bpm or song["bpm"]
    offset = song["beats"][0] if offset is None and song["beats"] else offset or 0.0
    grid = [round(float(t), 3) for t in np.arange(offset, song["duration"], 60.0 / bpm)]
    return song | {"bpm": bpm, "offset": offset, "beats": grid, "downbeats": grid[::BEATS_PER_BAR]}


def add(src: Path, songs: Path = ROOT / "songs", maps: dict | None = None, slug: str | None = None, bpm: float | None = None,
        offset: float | None = None, difficulties: list | None = None, force: bool = False) -> dict:
    """maps: {game: maps dir}, default every game in GAMES at apps/<game>/maps."""
    if shutil.which("ffmpeg") is None:
        raise AddSongError("ffmpeg is not installed; it converts the audio (pacman -S ffmpeg)")
    if not src.is_file():
        raise AddSongError(f"no such file: {src}")
    slug = slug or slugify(src.stem)
    maps = maps or {g: ROOT / "apps" / g / "maps" for g in GAMES}
    difficulties = difficulties or ["easy", "normal", "hard"]
    targets = [(g, GAMES[g], d) for g, d in maps.items()]
    existing = [str(d / gen.map_name(slug, x)) for _, gen, d in targets for x in difficulties if (d / gen.map_name(slug, x)).exists()]
    if existing and not force:
        raise AddSongError(f"{', '.join(existing)} already exist (hand edits?); pass --force to overwrite")
    songs.mkdir(parents=True, exist_ok=True)
    ogg = songs / f"{slug}.ogg"
    try:
        beats.convert(src, ogg)
    except subprocess.CalledProcessError:
        raise AddSongError(f"could not read {src} as audio (ffmpeg's message is above)") from None
    song = beats.analyse(ogg, slug, src.stem, ogg.name)
    if bpm or offset is not None:
        song = regrid(song, bpm, offset)
    if len(song["beats"]) < MIN_BEATS or song["bpm"] <= 0:
        raise AddSongError(f"no beat found in {src}; give one with --bpm (and --offset, the first beat in seconds)")
    (songs / f"{slug}.beats.json").write_text(json.dumps(song))
    written = []
    for game, gen, d in targets:
        d.mkdir(parents=True, exist_ok=True)
        for (p, m, f), difficulty in zip(gen.write(song, d, difficulties), difficulties):
            written.append({"game": game, "difficulty": difficulty, "path": str(p), "notes": len(m.get("notes") or m.get("events") or []),
                            "flow": f["flow"], "flagged": f["flagged"]})
    return {"slug": slug, "bpm": song["bpm"], "offset": song["offset"], "duration": song["duration"], "maps": written}


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("audio", type=Path, help="mp3, ogg, flac, wav or anything ffmpeg reads")
    p.add_argument("--slug", help="name in the song list (default: from the file name)")
    p.add_argument("--bpm", type=float, help="override the detected tempo")
    p.add_argument("--offset", type=float, help="override the first beat, in seconds")
    p.add_argument("--game", choices=GAMES, action="append", help="repeatable; default all")
    p.add_argument("--difficulty", choices=slashmap.DIFFICULTY, action="append", help="repeatable; default all")
    p.add_argument("--force", action="store_true", help="overwrite existing maps for this slug")
    a = p.parse_args()
    try:
        maps = {g: ROOT / "apps" / g / "maps" for g in a.game} if a.game else None
        r = add(a.audio, maps=maps, slug=a.slug, bpm=a.bpm, offset=a.offset, difficulties=a.difficulty, force=a.force)
    except AddSongError as e:
        sys.exit(f"addsong: {e}")
    print(f"{r['slug']}: {r['bpm']} bpm, first beat {r['offset']} s, {r['duration']} s")
    for m in r["maps"]:
        print(f"  {m['game']:9} {m['difficulty']:6} {m['notes']:4} notes, flow {m['flow']}% ({m['flagged']} flagged)  {m['path']}")
    print("A running game lists it within a couple of seconds, else on its next start.")
    print("Wrong tempo or first beat? Rerun with --bpm/--offset --force.")


if __name__ == "__main__":
    main()
