#!/usr/bin/env python3
"""Copy Check - synthetic nursery line data (English letters, digits, maths)."""
import csv, os, random
from PIL import Image, ImageDraw, ImageFilter, ImageFont

random.seed(42)
# Kaggle/AIKosh safe: write under the current working folder, not a home path
BASE = os.getcwd()
OUT = os.path.join(BASE, "data", "synthetic")
os.makedirs(OUT, exist_ok=True)

import glob
_CANDIDATES = [
 "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
 "/usr/share/fonts/truetype/dejavu/DejaVuSerif.ttf",
 "/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf",
 "/usr/share/fonts/truetype/liberation/LiberationSerif-Regular.ttf",
 "/usr/share/fonts/truetype/noto/NotoSans-Regular.ttf",
 "/usr/share/fonts/truetype/noto/NotoSans-Italic.ttf",
]
FONTS = [f for f in _CANDIDATES if os.path.exists(f)] or glob.glob("/usr/share/fonts/**/*.ttf", recursive=True)
print("fonts found:", len(FONTS))
WORDS = """cat dog sun moon star fish bird tree book pen cup ball apple mango banana
red blue green black white happy good bad big small boy girl mother father
school home water milk rice bread hand eye nose ear leg one two three four five
six seven eight nine ten day night rain wind fire earth sky cow goat hen duck
frog lion tiger bear monkey rabbit elephant orange grapes lemon potato tomato""".split()

def make_text():
    r = random.random()
    if r < 0.45:
        return " ".join(random.choices(WORDS, k=random.randint(1, 2)))
    if r < 0.65:
        return " ".join(random.choices(list("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"), k=random.randint(3, 6)))
    if r < 0.82:
        a, b = random.randint(1, 50), random.randint(1, 30)
        op = random.choice(["+", "-", "x"])
        ans = a + b if op == "+" else (a - b if op == "-" else a * random.randint(2, 9))
        if op == "x":
            b = random.randint(2, 9); ans = a * b if a < 13 else a
            a = random.randint(2, 12); ans = a * b
        if random.random() < 0.35:
            ans += random.choice([-2, -1, 1, 2])  # wrong answer, model must still read it
        return f"{a}{op}{b}={ans}"
    return " ".join(str(random.randint(0, 99)) for _ in range(random.randint(2, 5)))

def render(text):
    W, H = 512, 64
    bg = random.randint(235, 255)
    img = Image.new("L", (W, H), bg)
    d = ImageDraw.Draw(img)
    if random.random() < 0.8:  # ruled copy lines
        for y in (14, 32, 50):
            d.line([(0, y), (W, y)], fill=random.randint(170, 205), width=1)
    font_path = random.choice(FONTS)
    size = random.randint(28, 38)
    # shrink font until the whole text fits - label must match the image
    while size > 18:
        f0 = ImageFont.truetype(font_path, size)
        if sum(f0.getlength(c) + 6 for c in text) < W - 60:
            break
        size -= 2
    if len(text) > 12:
        size = random.randint(24, 30)
    x = random.randint(8, 30)
    ink = random.randint(20, 110)
    for ch in text:
        if ch == " ":
            x += random.randint(10, 18); continue
        f = ImageFont.truetype(font_path, size + random.randint(-4, 4))
        tile = Image.new("L", (60, 64), bg)
        td = ImageDraw.Draw(tile)
        td.text((8, 10), ch, font=f, fill=ink)
        tile = tile.rotate(random.uniform(-9, 9), resample=Image.BILINEAR, fillcolor=bg)
        img.paste(tile, (x, random.randint(-5, 5)))
        x += int(f.getlength(ch)) + random.randint(1, 6)
    img = img.rotate(random.uniform(-2.5, 2.5), resample=Image.BILINEAR, fillcolor=bg)
    if random.random() < 0.4:
        img = img.filter(ImageFilter.GaussianBlur(random.uniform(0.4, 1.1)))
    return img

N = int(os.environ.get("N_LINES", "3000"))
rows = []
for i in range(N):
    text = make_text()
    img = render(text)
    name = f"line_{i:05d}.png"
    img.save(os.path.join(OUT, name))
    rows.append((name, text))
with open(os.path.join(OUT, "labels.csv"), "w", newline="") as f:
    w = csv.writer(f); w.writerow(["image", "text"]); w.writerows(rows)

# sample sheet: first 24
sheet = Image.new("L", (1024, 64 * 12), 255)
for i in range(24):
    im = Image.open(os.path.join(OUT, rows[i][0]))
    sheet.paste(im, ((i % 2) * 512, (i // 2) * 64))
sheet.save(os.path.join(BASE, "synthetic-sample.png"))
print(f"{N} images -> {OUT}")
print("sample labels:", rows[:8])
