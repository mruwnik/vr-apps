"""Generates the van's tileable surface textures into apps/van/assets/textures/.

Run: .venv/bin/python tools/van_textures.py
Noise is shaped in the frequency domain, so every texture wraps seamlessly.
"""

import struct
import zlib
from pathlib import Path

import numpy as np

OUT = Path(__file__).resolve().parent.parent / "apps/van/assets/textures"


def write_png(path: Path, img: np.ndarray) -> None:
    img = np.clip(img * 255 + 0.5, 0, 255).astype(np.uint8)
    if img.ndim == 2:
        img = img[..., None]
    h, w, c = img.shape
    colour_type = {1: 0, 3: 2, 4: 6}[c]
    raw = b"".join(b"\0" + img[y].tobytes() for y in range(h))

    def chunk(kind: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

    head = struct.pack(">IIBBBBB", w, h, 8, colour_type, 0, 0, 0)
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", head) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def noise(n: int, seed: int, fu: float, fv: float, power: float = 2.0) -> np.ndarray:
    """Periodic noise in [0,1]; fu, fv are the feature frequencies (cycles per tile) along u (columns) and v (rows)."""
    rng = np.random.default_rng(seed)
    f = np.fft.fftfreq(n) * n
    u, v = np.meshgrid(f, f)
    shape = 1 / (1 + (u / fu) ** 2 + (v / fv) ** 2) ** power
    field = np.fft.ifft2(np.fft.fft2(rng.standard_normal((n, n))) * shape).real
    return normalise(field)


def normalise(a: np.ndarray) -> np.ndarray:
    lo, hi = np.percentile(a, [0.5, 99.5])
    return np.clip((a - lo) / (hi - lo), 0, 1)


def mix(a: np.ndarray, b: np.ndarray, t: np.ndarray) -> np.ndarray:
    return a + (b - a) * t[..., None]


def rgb(*c: int) -> np.ndarray:
    return np.array(c, dtype=float) / 255


def normal_map(height: np.ndarray, strength: float) -> np.ndarray:
    dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * strength
    dy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * strength
    n = np.stack([-dx, dy, np.ones_like(height)], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    return n * 0.5 + 0.5


def grain(n: int, seed: int, lines: float, wobble: float) -> np.ndarray:
    """Wood figure: growth lines running along u, bent by slow noise, uneven in spacing and strength. 0..1, 1 = latewood."""
    v = np.arange(n)[:, None] / n
    bend = (noise(n, seed, 1.5, 2.5) - 0.5) * wobble
    jitter = (noise(n, seed + 1, 1, lines / 2, 1.5) - 0.5) * 2.5
    strength = 0.3 + 0.7 * noise(n, seed + 2, 1, lines / 4)
    line = 0.5 + 0.5 * np.cos(2 * np.pi * ((v + bend) * lines + jitter))
    return line**4 * strength


def planks(n: int = 1024) -> tuple[np.ndarray, np.ndarray]:
    """Wood-effect vinyl: 8 rows of 150 mm x 600 mm planks in a 1.2 m tile, joints staggered per row, grain along u."""
    rows = 8
    rng = np.random.default_rng(20)
    figure = grain(n, 21, 60, 0.05)
    streak = noise(n, 22, 1.5, 80, 1.0)
    y, x = np.mgrid[0:n, 0:n]
    row = y * rows // n
    joints = rng.uniform(0, 1, rows)
    # Each plank gets its own tone and its own slice of the figure.
    plank_id = row * 2 + (((x / n) - joints[row]) % 1 < 0.5)
    joint_x = np.abs(((x / n) - joints[row] + 0.25) % 0.5 - 0.25) * n
    tones = rng.uniform(0, 1, rows * 2)
    shifts = rng.integers(0, n, rows * 2)
    fig = figure[(y + shifts[plank_id]) % n, x]
    base = mix(rgb(176, 146, 112), rgb(138, 108, 78), tones[plank_id])
    out = mix(base, rgb(105, 78, 52), fig * 0.5 + streak * 0.2)
    edge_y = np.minimum(y % (n // rows), n // rows - 1 - y % (n // rows))
    seam = np.minimum(edge_y, joint_x)
    bevel = np.clip(seam / 3, 0, 1)
    out = out * (0.55 + 0.45 * bevel)[..., None]
    return out, normal_map(bevel, 2.0)


def cladding(n: int = 1024) -> tuple[np.ndarray, np.ndarray]:
    """Whitewashed pine tongue-and-groove, 8 boards of 95 mm in a 0.76 m tile, boards along u."""
    boards = 8
    figure = grain(n, 30, 40, 0.1)
    y = np.arange(n)[:, None] * np.ones((1, n))
    tone = noise(n, 32, 0.5, 4)
    base = mix(rgb(236, 232, 222), rgb(222, 214, 198), tone)
    out = mix(base, rgb(205, 190, 165), figure * 0.35)
    groove = np.clip(np.abs((y % (n / boards)) - n / boards / 2) - (n / boards / 2 - 3), 0, 3) / 3
    out = out * (1 - 0.45 * groove)[..., None]
    return out, normal_map(1 - groove, 2.5)


def carpet(n: int = 512) -> tuple[np.ndarray, np.ndarray]:
    """Four-way stretch van lining carpet, mid grey, 0.25 m tile."""
    fibre = noise(n, 40, 120, 120, 1.0)
    clump = noise(n, 41, 12, 12, 1.5)
    tone = noise(n, 42, 2, 2)
    height = fibre * 0.6 + clump * 0.4
    base = mix(rgb(92, 93, 96), rgb(126, 126, 128), height)
    return mix(base, base * 0.9, tone), normal_map(height, 3.0)


def stipple(n: int = 256) -> np.ndarray:
    """Grained moulded plastic: a fine bumpy height field, 0.08 m tile."""
    return normal_map(noise(n, 50, 40, 40, 1.5), 4.0)


def weave(n: int = 256) -> tuple[np.ndarray, np.ndarray]:
    """Plain-weave upholstery, greyscale (tinted in the material), 0.04 m tile with 16 threads each way."""
    threads = 16
    y, x = np.mgrid[0:n, 0:n] / n * threads
    over = ((np.floor(x) + np.floor(y)) % 2).astype(float)
    across = np.sin(np.pi * (y % 1)) ** 0.7
    along = np.sin(np.pi * (x % 1)) ** 0.7
    height = np.where(over > 0, across, along) * 0.8 + noise(n, 60, 60, 60, 1.0) * 0.2
    albedo = 0.75 + 0.25 * height + (noise(n, 61, 8, 8) - 0.5) * 0.08
    return np.repeat(albedo[..., None], 3, -1), normal_map(height, 2.0)


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    for name, (albedo, normal) in {"planks": planks(), "cladding": cladding(), "carpet": carpet(), "weave": weave()}.items():
        write_png(OUT / f"{name}.png", albedo)
        write_png(OUT / f"{name}_n.png", normal)
    write_png(OUT / "stipple_n.png", stipple())


if __name__ == "__main__":
    main()
