"""Bakes every tiling texture the client uses.  python game/tools/bake_textures.py

Baked offline so phones only sample them. waves.png is a real FFT ocean patch, so the
fine chop has the look of an FFT sea without any compute at run time.
"""
import pathlib
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

OUT = pathlib.Path(__file__).parent.parent / "client" / "textures"
N = 512
rng = np.random.default_rng(11)

def even(a):
    """Histogram-equalise to 0..1, so a threshold of x covers x of the area."""
    r = np.empty(a.size); r[np.argsort(a, axis=None)] = np.linspace(0, 1, a.size)
    return r.reshape(a.shape)

def norm(a): return (a - a.min()) / (a.max() - a.min())

def fbm(beta, lo=1, hi=999, n=N, seed=0):
    """Tiling noise with a 1/f^beta spectrum between two frequencies."""
    r = np.random.default_rng(seed)
    f = np.fft.fftfreq(n, 1 / n); k = np.hypot(*np.meshgrid(f, f))
    s = np.where((k >= lo) & (k <= hi), np.maximum(k, 1) ** -beta, 0)
    return np.fft.ifft2(np.fft.fft2(r.normal(size=(n, n))) * s).real

def worley(cells, seed, warp=0.0):
    """Tiling cellular noise: distances to the two nearest points, in cell units."""
    r = np.random.default_rng(seed)
    pts = r.random((cells, cells, 2))
    y, x = np.mgrid[0:N, 0:N] / N * cells
    if warp:
        x = x + warp * fbm(1.8, 1, 24, seed=seed + 1) / 0.02 * 0.02 / fbm(1.8, 1, 24, seed=seed + 1).std()
        y = y + warp * fbm(1.8, 1, 24, seed=seed + 2) / fbm(1.8, 1, 24, seed=seed + 2).std()
    cx, cy = np.floor(x).astype(int), np.floor(y).astype(int)
    d1 = np.full((N, N), 9.0); d2 = d1.copy()
    for j in range(-1, 2):
        for i in range(-1, 2):
            p = pts[(cy + j) % cells, (cx + i) % cells]
            d = np.hypot(cx + i + p[..., 0] - x, cy + j + p[..., 1] - y)
            d2 = np.where(d < d1, d1, np.minimum(d2, d)); d1 = np.minimum(d1, d)
    return d1, d2

def save(name, *ch):
    a = np.stack([np.clip(c, 0, 1) for c in ch], -1)
    Image.fromarray((a * 255 + 0.5).astype(np.uint8)).save(OUT / name)
    meta(name)

def meta(name):
    f = OUT / (name + ".import")
    if not f.exists():
        f.write_text('[remap]\n\nimporter="texture"\ntype="CompressedTexture2D"\n\n[params]\n\n'
                     'compress/mode=0\nmipmaps/generate=true\nprocess/fix_alpha_border=false\ndetect_3d/compress_to=0\n', newline="\n")

def waves():
    f = np.fft.fftfreq(N, 1 / N); kx, ky = np.meshgrid(f, f); k = np.maximum(np.hypot(kx, ky), 1e-6)
    # Phillips-like spectrum, wind along +x, peak at about 5 waves per tile.
    spread = 0.12 + np.clip(kx / k, 0, 1) ** 2
    amp = np.exp(-(4.2 / k) ** 2) / k ** 1.75 * spread * np.exp(-(k / 110) ** 2)
    amp[0, 0] = 0
    H = (rng.normal(size=k.shape) + 1j * rng.normal(size=k.shape)) * amp
    h = np.fft.ifft2(H).real
    # Sharpen crests: pull points towards them, as choppy FFT displacement does.
    dx = np.fft.ifft2(-1j * kx / k * H).real; dy = np.fft.ifft2(-1j * ky / k * H).real
    c = 5.0 / h.std() * 0.55
    y, x = np.mgrid[0:N, 0:N]
    ix = np.round(x - dx * c).astype(int) % N; iy = np.round(y - dy * c).astype(int) % N
    h = h[iy, ix]
    F = np.fft.fft2(h) * np.exp(-(k / 90) ** 2); h = np.fft.ifft2(F).real
    sx = np.fft.ifft2(1j * kx * F).real; sy = np.fft.ifft2(1j * ky * F).real
    s = 3.2 * max(sx.std(), sy.std())
    save("waves.png", sx / s * .5 + .5, sy / s * .5 + .5, even(h))

def sea():
    a1, a2 = worley(9, 3, 0.16); b1, b2 = worley(23, 5, 0.12)
    lace = 1 - np.clip((a2 - a1) * 1.5, 0, 1)
    fine = 1 - np.clip((b2 - b1) * 1.4, 0, 1)
    foam = even(lace * 0.62 + fine * 0.38 + 0.35 * norm(fbm(1.2, 2, 60, seed=8)))
    bubbles = even(fine + 0.5 * norm(fbm(0.8, 8, 120, seed=9)))
    clouds = even(fbm(2.0, 1, 40, seed=21))
    c1, c2 = worley(8, 14, 0.22); d1, d2 = worley(8, 15, 0.22)
    caustic = np.maximum(np.exp(-(c2 - c1) * 7), np.exp(-(d2 - d1) * 7) * .7)
    save("sea.png", foam, bubbles, clouds, norm(caustic))

def ground():
    y, x = np.mgrid[0:N, 0:N] / N
    sand = np.sin((y * 26 + norm(fbm(2.2, 1, 12, seed=31)) * 3.0) * 2 * np.pi) * .16 + .5 + fbm(.3, 30, 250, seed=32) / fbm(.3, 30, 250, seed=32).std() * .06
    tuft1, tuft2 = worley(38, 33, .1)
    grass = .62 - tuft1 * .45 + (norm(fbm(1.4, 2, 60, seed=34)) - .5) * .55
    # Rock: layered strata broken by cracks.
    st = norm(fbm(1.7, 1, 40, seed=36)); strata = .5 + .5 * np.sin((y * 9 + st * 2.6) * 2 * np.pi)
    r1, r2 = worley(11, 37, .2)
    rock = .30 + strata * .28 + norm(fbm(1.1, 3, 120, seed=38)) * .34 - np.exp(-(r2 - r1) * 12) * .30
    planks = np.ones((N, N))
    rows = 16
    row = np.floor(y * rows).astype(int); off = np.random.default_rng(40).random(rows)[row]
    tone = np.random.default_rng(41).random((rows, 8)); seg = ((x + off) * 3)
    planks = .68 + tone[row, np.floor(seg).astype(int) % 3] * .26
    f = fbm(1.0, 2, 200, seed=42); g = np.roll(f, 0)
    grain = np.fft.ifft2(np.fft.fft2(f) * np.exp(-(np.fft.fftfreq(N, 1 / N)[None, :] / 9) ** 2)).real
    planks += grain / grain.std() * .055
    fy = (y * rows) % 1; planks *= np.where((fy < .09), .52, 1)
    planks *= np.where(seg % 1 < .008, .55, 1)
    save("ground.png", sand, grass, rock, planks)

def emblems():
    """Painted sail devices, left to right: player compass star, merchant sheaf bars, pirate skull."""
    S = 1024
    im = Image.new("L", (S * 3, S), 0); d = ImageDraw.Draw(im)
    c = S / 2
    for i in range(8):
        a = np.pi / 4 * i - np.pi / 2; R = 430 if i % 2 == 0 else 250; w = np.pi / 8
        d.polygon([(c + R * np.cos(a), c + R * np.sin(a)), (c + 105 * np.cos(a + w), c + 105 * np.sin(a + w)), (c, c), (c + 105 * np.cos(a - w), c + 105 * np.sin(a - w))], fill=255)
    d.ellipse([c - 330, c - 330, c + 330, c + 330], outline=255, width=26); d.ellipse([c - 48, c - 48, c + 48, c + 48], fill=0)
    o = S
    for k in (-1, 0, 1): d.rectangle([o + c + k * 210 - 62, 120, o + c + k * 210 + 62, S - 120], fill=255)
    d.ellipse([o + c - 210, c - 210, o + c + 210, c + 210], fill=0); d.ellipse([o + c - 165, c - 165, o + c + 165, c + 165], fill=255)
    o = 2 * S
    for s in (-1, 1):
        d.line([o + c - 360 * s, 560, o + c + 360 * s, 900], fill=255, width=74)
        for yy, xx in ((560, -360), (900, 360)):
            for q in (-36, 36): d.ellipse([o + c + xx * s - 58, yy + q - 58, o + c + xx * s + 58, yy + q + 58], fill=255)
    d.ellipse([o + c - 285, 90, o + c + 285, 610], fill=255); d.rounded_rectangle([o + c - 165, 500, o + c + 165, 740], 50, fill=255)
    for s in (-1, 1): d.ellipse([o + c + s * 128 - 82, 300, o + c + s * 128 + 82, 465], fill=0)
    d.polygon([(o + c, 465), (o + c - 42, 550), (o + c + 42, 550)], fill=0)
    for q in (-82, 0, 82): d.rectangle([o + c + q - 9, 625, o + c + q + 9, 740], fill=0)
    im.resize((768, 256), Image.LANCZOS).filter(ImageFilter.GaussianBlur(.6)).save(OUT / "emblems.png"); meta("emblems.png")

waves(); sea(); ground(); emblems()
# Contact sheet for checking tiling by eye.
import sys
if len(sys.argv) > 1:
    W = Image.new("RGB", (1536, 1024))
    for i, (n, c) in enumerate([("waves", 0), ("waves", 2), ("sea", 0), ("sea", 1), ("sea", 3), ("ground", 0), ("ground", 1), ("ground", 2), ("ground", 3)][:12]):
        a = np.asarray(Image.open(OUT / f"{n}.png"))[..., c]; a = np.tile(a, (2, 2))[256:768, 256:768]
        W.paste(Image.fromarray(a).resize((300, 300)), ((i % 5) * 306, (i // 5) * 306))
    W.paste(Image.open(OUT / "emblems.png"), (0, 640)); W.save(sys.argv[1])
