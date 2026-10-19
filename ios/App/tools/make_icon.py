"""Draws the Everything Fights app icon (1024x1024, no transparency, as App Store requires)."""
import sys
from PIL import Image, ImageDraw, ImageFilter, ImageChops

S = 1024
out = sys.argv[1]

def hexrgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))

INK = hexrgb("#07070C")
CORAL = hexrgb("#FF5A36")
PINK = hexrgb("#FF2D87")
VIOLET = hexrgb("#7C5CFF")
CYAN = hexrgb("#22D3EE")
GOLD = hexrgb("#FFD23F")

def gradient(size, c1, c2, diagonal=True):
    w, h = size
    g = Image.new("RGB", size)
    px = g.load()
    for y in range(h):
        for x in range(w):
            t = ((x + y) / (w + h)) if diagonal else y / h
            px[x, y] = tuple(int(c1[i] + (c2[i] - c1[i]) * t) for i in range(3))
    return g

# background: near-black with blurred color blobs (the aurora)
bg = Image.new("RGB", (S, S), INK)
blobs = Image.new("RGB", (S, S), (0, 0, 0))
d = ImageDraw.Draw(blobs)
d.ellipse((-180, -160, 560, 520), fill=tuple(int(c * 0.55) for c in VIOLET))
d.ellipse((520, 560, 1220, 1240), fill=tuple(int(c * 0.6) for c in PINK))
d.ellipse((560, -220, 1180, 360), fill=tuple(int(c * 0.35) for c in CYAN))
blobs = blobs.filter(ImageFilter.GaussianBlur(170))
bg = ImageChops.add(bg, blobs)

# viewfinder brackets
br = Image.new("L", (S, S), 0)
db = ImageDraw.Draw(br)
m, L, T = 150, 190, 46  # margin, arm length, thickness
for (x, y, sx, sy) in [(m, m, 1, 1), (S - m, m, -1, 1), (m, S - m, 1, -1), (S - m, S - m, -1, -1)]:
    db.rounded_rectangle((min(x, x + sx * L), min(y, y + sy * T), max(x, x + sx * L), max(y, y + sy * T)), radius=T // 2, fill=255)
    db.rounded_rectangle((min(x, x + sx * T), min(y, y + sy * L), max(x, x + sx * T), max(y, y + sy * L)), radius=T // 2, fill=255)
white = Image.new("RGB", (S, S), (245, 243, 250))
glow_b = Image.new("RGB", (S, S), (255, 255, 255))
bg = Image.composite(ImageChops.add(bg, Image.new("RGB", (S, S), (0, 0, 0))), bg, br)
bloom = br.filter(ImageFilter.GaussianBlur(18)).point(lambda v: int(v * 0.45))
bg = Image.composite(glow_b, bg, bloom)
bg = Image.composite(white, bg, br)

# lightning bolt: the fight inside the scan
bolt = [(575, 196), (330, 560), (492, 560), (436, 828), (700, 446), (532, 446), (602, 196)]
mask = Image.new("L", (S, S), 0)
ImageDraw.Draw(mask).polygon(bolt, fill=255)
mask = mask.filter(ImageFilter.GaussianBlur(1.2))
fill = gradient((S, S), GOLD, PINK, diagonal=False)
fill = Image.composite(fill, gradient((S, S), GOLD, CORAL, diagonal=False), Image.linear_gradient("L").resize((S, S)))
# outer glow
for radius, strength in [(80, 0.9), (34, 0.9)]:
    g = mask.filter(ImageFilter.GaussianBlur(radius)).point(lambda v, s=strength: int(min(255, v * s)))
    bg = Image.composite(Image.new("RGB", (S, S), CORAL), bg, g)
bg = Image.composite(fill, bg, mask)
# highlight along the bolt's top edge
hi = Image.new("L", (S, S), 0)
ImageDraw.Draw(hi).polygon([(575, 196), (602, 196), (560, 290), (530, 290)], fill=150)
bg = Image.composite(Image.new("RGB", (S, S), (255, 255, 255)), bg, hi.filter(ImageFilter.GaussianBlur(6)))

# fine grain
noise = Image.effect_noise((S, S), 40).convert("RGB").point(lambda v: max(0, v - 110) // 6)
bg = ImageChops.add(bg, noise)

bg.save(out, "PNG")
print("wrote", out)
