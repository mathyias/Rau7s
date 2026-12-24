"""Generate the bundled logo and iOS app icon. Only this artwork tool needs Pillow and a copy of Archivo (OFL).

    python3 tools/draw_brand.py path/to/Archivo[wdth,wght].ttf

The sign is a T with a step: its right arm stands higher than the left one, the place somebody has just climbed to.
Without that arm it is a 7, an L turned half a circle: the sign of our tags.
"""
import json
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

CATALOG = Path(__file__).resolve().parents[1] / "RAU7S" / "Assets.xcassets"
SIGNAL = "#F2400F"
PAPER = "#FFFFFF"

# In a grid 100 high; the right edge of the stem is at 0.
STROKE = 24
STEP = 12
SEVEN = [(-62, STEP), (0, STEP), (0, 100), (-STROKE, 100), (-STROKE, STEP + STROKE), (-62, STEP + STROKE)]
ARM = [(0, 0), (38, 0), (38, STROKE), (0, STROKE)]
LEFT, RIGHT = 62, 38


def poly(pen, shape, x, y, unit, fill):
    pen.polygon([(x + a * unit, y + b * unit) for a, b in shape], fill=fill)


def rest(font_file, height):
    """The other letters, cut to their ink, each as high as the T."""
    font = ImageFont.truetype(font_file, round(height * 1.6))
    font.set_variation_by_axes([800, 92])
    top, bottom = font.getbbox("E")[1], font.getbbox("E")[3]
    font = ImageFont.truetype(font_file, round(height * 1.6 * height / (bottom - top)))
    font.set_variation_by_axes([800, 92])
    top = font.getbbox("E")[1]
    glyphs = []
    for letter in "RENDY":
        box = font.getbbox(letter)
        glyphs.append((letter, box))
    return font, top, glyphs


def wordmark(font_file):
    """Letters in ink on a transparent ground, 1600 x 400, and where each of them begins and ends (0...1)."""
    height, aa = 1200, 4
    unit = height / 100
    font, top, glyphs = rest(font_file, height)
    gap = 9 * unit
    width = (LEFT + RIGHT) * unit + sum(b[2] - b[0] for _, b in glyphs) + gap * 5 - 9 * unit
    canvas = Image.new("L", (round(width), height))
    pen = ImageDraw.Draw(canvas)
    poly(pen, SEVEN, LEFT * unit, 0, unit, 255)
    poly(pen, ARM, LEFT * unit, 0, unit, 255)
    x = (LEFT + RIGHT) * unit + gap - 4 * unit
    edges = [(0, (LEFT + RIGHT) * unit)]
    for letter, box in glyphs:
        pen.text((x - box[0], -top), letter, font=font, fill=255)
        edges.append((x, x + box[2] - box[0]))
        x += box[2] - box[0] + gap - (3 * unit if letter == "D" else 0)
    canvas = canvas.crop((0, 0, round(edges[-1][1]), height))
    size = (1600, round(1600 * canvas.height / canvas.width))
    mask = canvas.resize(size, Image.Resampling.LANCZOS)
    sheet = Image.new("L", (1600, 400))
    sheet.paste(mask, (0, (400 - size[1]) // 2))
    logo = Image.new("RGBA", (1600, 400), PAPER)
    logo.putalpha(sheet)
    return logo, [(round(a / canvas.width, 4), round(b / canvas.width, 4)) for a, b in edges], size[1]


def sign(size, shapes, ink, ground, share):
    aa = 4
    canvas = Image.new("RGB" if ground else "RGBA", (size * aa, size * aa), ground or (0, 0, 0, 0))
    pen = ImageDraw.Draw(canvas)
    unit = size * aa * share / 100
    xs = [x for shape in shapes for x, _ in shape]
    left = (size * aa - (max(xs) + min(xs)) * unit) / 2
    for shape in shapes:
        poly(pen, shape, left, (size * aa - 100 * unit) / 2, unit, ink)
    return canvas.resize((size, size), Image.Resampling.LANCZOS)


def catalog(folder, **keys):
    folder.mkdir(exist_ok=True, parents=True)
    spec = dict(**keys, info=dict(author="xcode", version=1))
    (folder / "Contents.json").write_text(json.dumps(spec, indent=2) + "\n")


if __name__ == "__main__":
    logo, edges, height = wordmark(sys.argv[1])
    print("letters", edges, "height", height)
    template = {"properties": {"template-rendering-intent": "template"}}
    for name, picture in [("Wordmark", logo), ("TrendMark", sign(512, [SEVEN, ARM], PAPER, None, 1)),
                          ("TagMark", sign(512, [[(x, y - STEP) for x, y in SEVEN]], PAPER, None, 1))]:
        folder = CATALOG / f"{name}.imageset"
        catalog(folder, images=[dict(idiom="universal", filename=name + ".png", scale="1x")], **template)
        picture.save(folder / (name + ".png"), optimize=True)
    folder = CATALOG / "AppIcon.appiconset"
    catalog(folder, images=[dict(idiom="universal", filename="AppIcon.png", platform="ios", size="1024x1024")])
    sign(1024, [SEVEN, ARM], PAPER, SIGNAL, 0.56).save(folder / "AppIcon.png", optimize=True)

    # UILaunchScreen uses the natural point size and cannot tint a template.
    folder = CATALOG / "LaunchLogo.imageset"
    images = []
    mask = logo.getchannel("A")
    for dark in (False, True):
        for scale in (1, 2, 3):
            picture = Image.new("RGB", (148 * scale, 37 * scale), PAPER)
            picture.putalpha(mask.resize(picture.size, Image.Resampling.LANCZOS))
            filename = f"Logo{'Dark' if dark else 'Light'}@{scale}x.png"
            catalog(folder)
            picture.save(folder / filename, optimize=True)
            spec = dict(idiom="universal", filename=filename, scale=f"{scale}x")
            if dark:
                spec["appearances"] = [dict(appearance="luminosity", value="dark")]
            images.append(spec)
    catalog(folder, images=images)
