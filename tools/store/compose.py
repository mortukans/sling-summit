"""Composes the App Store screenshots (6.9-inch, 1320 x 2868) from the raw Pro Max simulator shots.
   python -I tools/store/compose.py <folder with the CI screenshots> <out folder>
Night-to-sky gradient with falling snow, a Baloo headline, a gold line under it, and the real screen
below in a rounded frame that runs off the bottom like a phone rising into view."""
import sys, pathlib, random
from PIL import Image, ImageDraw, ImageFont, ImageFilter

ROOT = pathlib.Path(__file__).resolve().parents[2]
FONT = ROOT / 'app' / 'SlingSummit' / 'Resources' / 'Fonts' / 'baloo2-800.ttf'
SUBF = ROOT / 'app' / 'SlingSummit' / 'Resources' / 'Fonts' / 'nunito-900.ttf'
W, H = 1320, 2868
INK, NAVY, SKY, GOLD = (11, 27, 58), (16, 42, 92), (47, 123, 224), (255, 200, 58)

SHOTS = [  # file, headline (2 lines max), sub line
    ('08_launch', 'PULL BACK.\nLET GO!', 'Launch Pip from a giant slingshot'),
    ('09_ride_pinewood', 'STEER WITH\nONE THUMB', 'Dodge trees and grab the coins'),
    ('10_ride_trick', 'BIG AIR,\nBIG TRICKS', 'Land a trick for extra speed'),
    ('06_world_map', '30 LEVELS IN\n3 WORLDS', 'Frostfield, Pinewood and Aurora Ridge'),
    ('16_free_ride_aurora_night', 'THE WEEKLY\nMOUNTAIN', 'Same slope for everyone. How far can you go?'),
    ('20_wardrobe', 'DRESS UP\nPIP', 'Sleds, hats and scarves to collect'),
]


def background():
    bg = Image.new('RGB', (W, H))
    d = ImageDraw.Draw(bg)
    for y in range(H):
        t = y / H
        a, b = (NAVY, SKY) if t < 0.6 else (SKY, (169, 220, 255))
        k = t / 0.6 if t < 0.6 else (t - 0.6) / 0.4
        d.line([(0, y), (W, y)], fill=tuple(int(a[i] + (b[i] - a[i]) * k) for i in range(3)))
    rnd = random.Random(7)
    for _ in range(160):
        x, y, r = rnd.randrange(W), rnd.randrange(H), rnd.choice([3, 4, 5, 7])
        d.ellipse([x - r, y - r, x + r, y + r], fill=(235, 245, 255))
    return bg


def compose(src, out, n, name, head, sub):
    img = background()
    d = ImageDraw.Draw(img)
    hf = ImageFont.truetype(str(FONT), 150)
    y = 120
    for line in head.split('\n'):
        tw = d.textlength(line, font=hf)
        d.text(((W - tw) / 2, y + 10), line, font=hf, fill=INK)
        d.text(((W - tw) / 2, y), line, font=hf, fill='white')
        y += 150
    sf = ImageFont.truetype(str(SUBF), 54)
    tw = d.textlength(sub, font=sf)
    d.text(((W - tw) / 2, y + 40), sub, font=sf, fill=GOLD)
    top = y + 150

    shot = Image.open(src / f'{name}.png').convert('RGB')
    sw = int(W * 0.80)
    sh = int(shot.height * sw / shot.width)
    shot = shot.resize((sw, sh), Image.LANCZOS)
    x = (W - sw) // 2
    radius = 70
    mask = Image.new('L', (sw, sh), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, sw - 1, sh - 1], radius=radius, fill=255)
    shadow = Image.new('L', (sw + 120, sh + 120), 0)
    ImageDraw.Draw(shadow).rounded_rectangle([60, 70, sw + 60, sh + 70], radius=radius, fill=140)
    shadow = shadow.filter(ImageFilter.GaussianBlur(30))
    img.paste(INK, (x - 60, top - 60), shadow)
    frame = Image.new('RGB', (sw + 24, sh + 24), INK)
    fmask = Image.new('L', (sw + 24, sh + 24), 0)
    ImageDraw.Draw(fmask).rounded_rectangle([0, 0, sw + 23, sh + 23], radius=radius + 12, fill=255)
    img.paste(frame, (x - 12, top - 12), fmask)
    img.paste(shot, (x, top), mask)
    out.mkdir(parents=True, exist_ok=True)
    img.save(out / f'{n:02d}-{name}.png', optimize=True)


if __name__ == '__main__':
    src, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
    for i, (name, head, sub) in enumerate(SHOTS, 1):
        compose(src, out, i, name, head, sub)
        print('composed', i, name)
