"""Generate the bundled logo and iOS app icon. Only this artwork tool needs Pillow."""
import json
from pathlib import Path

from PIL import Image, ImageDraw

CATALOG = Path(__file__).resolve().parents[1] / "RAU7S" / "Assets.xcassets"
INK = "#171819"
PAPER = "#FAFAF9"

# Original contours in a 400 × 100 grid. Each tuple is a point or a cubic Bézier
# (control point 1, control point 2, end point). The curved letters overshoot
# the cap and baseline slightly to align optically with their neighbours.
R = [
    [(0, 100), (0, 0), (37, 0), (59, 0, 72, 12, 72, 32),
     (72, 47, 64, 57, 51, 61), (73, 100), (52, 100), (31, 64),
     (18, 64), (18, 100)],
    [(18, 16), (18, 48), (36, 48), (48, 48, 54, 42, 54, 32),
     (54, 22, 48, 16, 36, 16)],
]
A = [
    [(0, 100), (35, 0), (55, 0), (90, 100), (71, 100), (64, 79),
     (26, 79), (19, 100)],
    [(31, 63), (59, 63), (45, 20)],
]
U = [
    [(0, 0), (18, 0), (18, 62), (18, 77, 26, 85, 39, 85),
     (52, 85, 60, 77, 60, 62), (60, 0), (78, 0), (78, 62),
     (78, 87, 63, 101.5, 39, 101.5), (15, 101.5, 0, 87, 0, 62)],
]
# A half-turn of a capital L, drawn as one uninterrupted right angle.
SEVEN = [
    [(0, 0), (62, 0), (62, 100), (44, 100), (44, 16), (0, 16)],
]
S = [
    [(1, 72), (19, 72), (20, 81, 27, 86, 38, 86),
     (49, 86, 55, 81, 55, 73), (55, 65, 50, 62, 33, 58),
     (13, 53, 3, 45, 3, 28), (3, 11, 17, -1.5, 37, -1.5),
     (57, -1.5, 70, 10, 71, 27), (53, 27), (52, 19, 46, 14, 36, 14),
     (27, 14, 21, 19, 21, 26), (21, 34, 26, 37, 42, 41),
     (63, 46, 73, 54, 73, 71), (73, 90, 59, 101.5, 37, 101.5),
     (16, 101.5, 2, 91, 1, 72)],
]
LETTERS = [(0, R), (80, A), (169, U), (256, SEVEN), (327, S)]


def contour(commands):
    points = []
    for command in commands:
        if len(command) == 2:
            points.append(command)
            continue
        x, y = points[-1]
        a, b, c, d, e, f = command
        for step in range(1, 33):
            t = step / 32
            s = 1 - t
            points.append((s**3*x + 3*s*s*t*a + 3*s*t*t*c + t**3*e,
                           s**3*y + 3*s*s*t*b + 3*s*t*t*d + t**3*f))
    return points


def draw(icon):
    width, height = (1024, 1024) if icon else (1600, 400)
    aa = 4
    scale = aa * (2.1 if icon else 3.84)
    background = INK if icon else (0, 0, 0, 0)
    canvas = Image.new("RGB" if icon else "RGBA", (width * aa, height * aa), background)
    pen = ImageDraw.Draw(canvas)
    for left, glyph in LETTERS:
        for index, commands in enumerate(glyph):
            points = [((left + x - 200) * scale + canvas.width / 2,
                       (y - 50) * scale + canvas.height / 2) for x, y in contour(commands)]
            pen.polygon(points, fill=background if index else PAPER)
    return canvas.resize((width, height), Image.Resampling.LANCZOS)


def catalog(folder, **keys):
    folder.mkdir(exist_ok=True, parents=True)
    spec = dict(**keys, info=dict(author="xcode", version=1))
    (folder / "Contents.json").write_text(json.dumps(spec, indent=2) + "\n")


if __name__ == "__main__":
    catalog(CATALOG)
    for icon, name, suffix in [(True, "AppIcon", "appiconset"), (False, "Wordmark", "imageset")]:
        folder = CATALOG / f"{name}.{suffix}"
        attrs = dict(platform="ios", size="1024x1024") if icon else dict(scale="1x")
        extra = {} if icon else {"properties": {"template-rendering-intent": "template"}}
        catalog(folder, images=[dict(idiom="universal", filename=name + ".png", **attrs)], **extra)
        draw(icon).save(folder / (name + ".png"), optimize=True)

    # UILaunchScreen uses the natural point size and cannot tint a template.
    folder = CATALOG / "LaunchLogo.imageset"
    folder.mkdir(exist_ok=True)
    images = []
    mask = draw(False).getchannel("A")
    for dark, ink in [(False, PAPER), (True, PAPER)]:
        for scale in (1, 2, 3):
            logo = Image.new("RGB", (148 * scale, 37 * scale), ink)
            logo.putalpha(mask.resize(logo.size, Image.Resampling.LANCZOS))
            filename = f"Logo{'Dark' if dark else 'Light'}@{scale}x.png"
            logo.save(folder / filename, optimize=True)
            spec = dict(idiom="universal", filename=filename, scale=f"{scale}x")
            if dark:
                spec["appearances"] = [dict(appearance="luminosity", value="dark")]
            images.append(spec)
    catalog(folder, images=images)
