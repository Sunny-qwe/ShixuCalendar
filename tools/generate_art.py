"""Prepare bundled artwork, preferring crops from the user-supplied prototype."""
from pathlib import Path
from PIL import Image, ImageDraw, ImageOps
import json

ROOT = Path(__file__).resolve().parents[1] / 'ShixuCalendar/Resources/Assets.xcassets'


def gradient(size, stops):
    w, h = size
    image = Image.new('RGB', size)
    draw = ImageDraw.Draw(image)
    for y in range(h):
        t = y / max(1, h - 1) * (len(stops) - 1)
        i = min(len(stops) - 2, int(t))
        f = t - i
        c = tuple(round(a + (b - a) * f) for a, b in zip(stops[i], stops[i + 1]))
        draw.line((0, y, w, y), fill=c)
    return image


def save(name, image, appicon=False):
    folder = ROOT / (name + ('.appiconset' if appicon else '.imageset'))
    folder.mkdir(parents=True, exist_ok=True)
    filename = name + '.png'
    image.convert('RGB').save(folder / filename, optimize=True)
    item = {'filename': filename, 'idiom': 'universal'}
    if appicon:
        item.update(platform='ios', size='1024x1024')
    (folder / 'Contents.json').write_text(json.dumps({'images': [item], 'info': {'author': 'xcode', 'version': 1}}, indent=2), encoding='utf-8')


def main():
    ROOT.mkdir(parents=True, exist_ok=True)
    icon = gradient((1024, 1024), [(49, 113, 251), (125, 157, 255), (172, 129, 241)])
    d = ImageDraw.Draw(icon)
    d.rounded_rectangle((162, 196, 848, 812), 129, fill='#FDFDFF')
    for x in (343, 663):
        d.rounded_rectangle((x - 23, 128, x + 23, 281), 22, fill='#FFFFFF')
    colors = ['#3978FF', '#A58BFF', '#55CBB3', '#A7ABC6', '#FFB547', '#FF9DB7']
    for row in range(3):
        for col in range(4):
            x, y = 223 + col * 143, 378 + row * 121
            d.rounded_rectangle((x, y, x + 86, y + 82), 23, fill=colors[(row * 2 + col) % len(colors)])
    d.ellipse((573, 572, 939, 938), fill='#FFFFFF')
    d.ellipse((607, 606, 905, 904), fill='#4D7DFF')
    d.line((756, 657, 756, 762, 831, 798), fill='white', width=23, joint='curve')
    d.ellipse((740, 746, 772, 778), fill='white')
    save('AppIcon', icon, True)
    save('BrandIcon', icon)
    designs = [
        ('WallpaperLavender', [(152, 139, 238), (224, 200, 251), (249, 224, 238), (154, 143, 226)]),
        ('WallpaperSea', [(105, 185, 243), (192, 222, 245), (250, 225, 210), (129, 172, 210)]),
        ('WallpaperSage', [(90, 176, 195), (187, 221, 221), (236, 228, 204), (104, 174, 165)]),
        ('WallpaperMeadow', [(234, 166, 192), (249, 220, 206), (235, 224, 196), (126, 182, 156)]),
    ]
    for name, stops in designs:
        im = gradient((640, 960), stops)
        d = ImageDraw.Draw(im, 'RGBA')
        d.ellipse((413, 131, 542, 260), fill=(255, 247, 225, 150))
        d.polygon([(0, 625), (128, 393), (257, 599), (394, 369), (540, 600), (640, 485), (640, 960), (0, 960)], fill=(119, 131, 190, 150))
        d.polygon([(0, 700), (113, 528), (260, 724), (379, 544), (537, 729), (640, 594), (640, 960), (0, 960)], fill=(84, 117, 169, 170))
        d.polygon([(0, 825), (191, 667), (345, 825), (519, 700), (640, 786), (640, 960), (0, 960)], fill=(68, 148, 146, 160))
        save(name, im)
    avatar = Image.new('RGB', (300, 300), '#F7E8F6')
    d = ImageDraw.Draw(avatar)
    d.ellipse((31, 24, 269, 277), fill='#EAD5F0')
    d.ellipse((72, 55, 228, 270), fill='#423246')
    d.ellipse((90, 80, 210, 221), fill='#FFDDC6')
    d.pieslice((84, 51, 219, 177), 180, 360, fill='#423246')
    d.ellipse((113, 142, 122, 152), fill='#453740')
    d.ellipse((176, 142, 185, 152), fill='#453740')
    d.arc((140, 156, 162, 173), 5, 175, fill='#C7737D', width=3)
    d.ellipse((97, 153, 117, 162), fill='#F4A5B2')
    d.ellipse((181, 153, 201, 162), fill='#F4A5B2')
    d.polygon([(82, 229), (111, 200), (189, 200), (217, 230), (238, 300), (61, 300)], fill='#FCFCFF')
    d.ellipse((122, 191, 178, 235), fill='#FFDDC6')
    save('ProfileAvatar', avatar)
    # The supplied prototype is a composite image, not an asset export. Preserve
    # its actual artwork where available; these crops retain its limited detail.
    reference = ROOT.parents[2] / 'docs/reference/prototype-original.jpg'
    if reference.exists():
        with Image.open(reference) as prototype:
            crops = {
                'ProfileAvatar': ((307, 775, 351, 819), (300, 300)),
                'WallpaperLavender': ((557, 804, 610, 889), (640, 960)),
                'WallpaperSea': ((617, 804, 668, 889), (640, 960)),
                'WallpaperSage': ((675, 804, 726, 889), (640, 960)),
                'WallpaperMeadow': ((735, 804, 786, 889), (640, 960)),
            }
            for name, (bounds, size) in crops.items():
                save(name, ImageOps.fit(prototype.crop(bounds), size, method=Image.Resampling.LANCZOS))
            icon = ImageOps.fit(prototype.crop((1262, 51, 1366, 154)), (1024, 1024), method=Image.Resampling.LANCZOS)
            save('AppIcon', icon, True)
            save('BrandIcon', icon)
    for name, rgb in [('AccentColor', ('0.224', '0.471', '1.000')), ('LaunchBackground', ('0.961', '0.965', '1.000'))]:
        folder = ROOT / (name + '.colorset')
        folder.mkdir(exist_ok=True)
        (folder / 'Contents.json').write_text(json.dumps({'colors': [{'idiom': 'universal', 'color': {'color-space': 'srgb', 'components': {'red': rgb[0], 'green': rgb[1], 'blue': rgb[2], 'alpha': '1.000'}}}], 'info': {'author': 'xcode', 'version': 1}}, indent=2), encoding='utf-8')
    (ROOT / 'Contents.json').write_text(json.dumps({'info': {'author': 'xcode', 'version': 1}}), encoding='utf-8')
    print('Prepared app icon, brand artwork, four wallpapers, avatar and colors.')


if __name__ == '__main__':
    main()
