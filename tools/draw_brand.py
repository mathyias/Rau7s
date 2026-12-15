"""Rebuild checked-in artwork with Python and Pillow. Never runs at build time."""
from pathlib import Path
import json
from PIL import Image, ImageDraw

CATALOG = Path(__file__).resolve().parents[1] / 'RAU7S' / 'Assets.xcassets'
INK, PAPER, LIME = '#101116', '#F6F5EE', '#D6FA61'
# Letter outlines on an 83-unit cap height. The seven drops below the baseline.
GLYPHS = [
    (0, [(0,83),(0,0),(50,0),(63,13),(63,40),(51,52),(65,83),(41,83),(29,55),(22,55),(22,83)],
        [(22,18),(38,18),(41,21),(41,34),(38,37),(22,37)]),
    (67, [(0,83),(17,0),(55,0),(71,83),(48,83),(46,70),(25,70),(23,83)],
        [(28,52),(34,18),(37,18),(43,52)]),
    (141, [(0,0),(23,0),(23,60),(27,64),(39,64),(43,60),(43,0),(65,0),(65,68),(50,83),(15,83),(0,68)]),
    (213, [(0,0),(65,0),(65,18),(30,99),(5,99),(41,20),(0,20)]),
    (282, [(3,13),(16,0),(52,0),(65,13),(65,27),(43,27),(43,21),(40,18),(28,18),(25,21),(25,29),(53,36),(64,47),(64,70),(51,83),(13,83),(0,70),(0,56),(22,56),(22,62),(25,65),(39,65),(42,62),(42,54),(13,46),(3,36)])]

def draw(icon):
    width, height = (1024, 1024) if icon else (1460, 400)
    aa = 4
    image = Image.new('RGB' if icon else 'RGBA', (width*aa, height*aa), LIME if icon else (0,0,0,0))
    pen = ImageDraw.Draw(image)
    scale = aa * (2.31 if icon else 4)
    for position, paths in enumerate(GLYPHS):
        offset, *outlines = paths
        for hole, path in enumerate(outlines):
            color = (LIME if icon else (0,0,0,0)) if hole else (INK if icon else (LIME if position == 3 else PAPER))
            pen.polygon([((x+offset+17-y*0.19-182)*scale+width*aa/2,
                          (y-(43 if icon else 49.5))*scale+height*aa/2) for x,y in path], fill=color)
    return image.resize((width,height), Image.Resampling.LANCZOS)

def catalog(folder, **keys):
    folder.mkdir(exist_ok=True, parents=True)
    (folder/'Contents.json').write_text(json.dumps(dict(**keys, info=dict(author='xcode', version=1)), indent=2)+'\n')

if __name__ == '__main__':
    catalog(CATALOG)
    for icon, name, suffix in [(True, 'AppIcon', 'appiconset'), (False, 'Wordmark', 'imageset')]:
        folder = CATALOG / f'{name}.{suffix}'
        attrs = dict(platform='ios', size='1024x1024') if icon else dict(scale='1x')
        catalog(folder, images=[dict(idiom='universal', filename=name+'.png', **attrs)])
        draw(icon).save(folder / (name+'.png'), optimize=True)
