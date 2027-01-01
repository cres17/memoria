"""Export platform icons from the selected, transparent Memoria artwork.

Run with Python 3 and Pillow: python3 tool/generate_brand_assets.py
The artwork itself is never redrawn. Phones always put an app icon on an opaque
shape, so the film's own surface is continued to the edges instead of adding a
plain background. Web and Windows icons stay transparent.
"""

import json
import random
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageOps

ROOT = Path(__file__).resolve().parents[1]
BACKGROUND = '#121316'
SOURCE = ROOT / 'assets/icons/memoria-mark.png'


def save(image, relative):
    path = ROOT / relative
    path.parent.mkdir(parents=True, exist_ok=True)
    image.save(path)


def main():
    source = Image.open(SOURCE).convert('RGBA')
    bounds = source.getchannel('A').point(lambda value: 255 if value > 16 else 0).getbbox()
    if bounds is None:
        raise ValueError('Memoria artwork is empty')
    artwork = source.crop(bounds)

    def canvas(size, fraction=0.84, background=BACKGROUND):
        result = Image.new('RGBA', (size, size), background or (0, 0, 0, 0))
        extent = round(size * fraction)
        mark = ImageOps.contain(artwork, (extent, extent), Image.Resampling.LANCZOS)
        result.alpha_composite(mark, ((size - mark.width) // 2, (size - mark.height) // 2))
        return result

    def surface(size):
        """Plain film: the frame's own colour with a little of its grain."""
        frame = [artwork.crop(box).convert('RGB') for box in ((330, 8, 770, 34), (330, 888, 770, 914))]
        tone = tuple(round(0.44 * sum(f.resize((1, 1), Image.Resampling.BOX).getpixel((0, 0))[c] for f in frame)) for c in range(3))
        grain = random.Random(7)
        noise = Image.new('L', (size, size))
        noise.putdata([max(0, min(255, round(grain.gauss(128, 26)))) for _ in range(size * size)])
        noise = noise.filter(ImageFilter.GaussianBlur(size / 1400))
        result = ImageChops.add(Image.new('RGB', (size, size), tone), Image.merge('RGB', [noise] * 3).point(lambda v: 64 + v // 2), offset=-128)
        return result.convert('RGBA')

    def film(size, fraction):
        """The mark with dark sprocket holes, its outer rim faded into the film."""
        width = round(size * fraction)
        mark = artwork.resize((width, round(artwork.height * width / artwork.width)), Image.Resampling.LANCZOS)
        holes = Image.new('RGBA', mark.size, BACKGROUND)
        holes.alpha_composite(mark)
        fade = Image.new('L', mark.size)
        edge = width * 0.022
        ImageDraw.Draw(fade).rounded_rectangle(
            (edge, edge, mark.width - edge, mark.height - edge), width * 0.03, fill=255)
        holes.putalpha(fade.filter(ImageFilter.GaussianBlur(width * 0.007)))
        result = Image.new('RGBA', (size, size))
        result.alpha_composite(holes, ((size - mark.width) // 2, (size - mark.height) // 2))
        return result

    def icon(size, fraction):
        result = surface(1024).resize((size, size), Image.Resampling.LANCZOS)
        result.alpha_composite(film(size, fraction))
        return result

    # Asset catalogs need opaque icons; the logo used inside the app stays RGBA.
    master = icon(1024, 1.0).convert('RGB')
    save(master, 'assets/icons/memoria-app-icon.png')
    # 앱 안에서는 작게만 보여 준다. 원본 두 장은 커서 앱에 넣지 않는다.
    save(ImageOps.contain(artwork, (360, 360), Image.Resampling.LANCZOS), 'assets/icons/memoria-logo.png')
    ios = ROOT / 'ios/Runner/Assets.xcassets/AppIcon.appiconset'
    images = []
    for idiom, sizes in (
        ('iphone', [('20x20', 2), ('20x20', 3), ('29x29', 2), ('29x29', 3),
                    ('40x40', 2), ('40x40', 3), ('60x60', 2), ('60x60', 3)]),
        ('ipad', [('20x20', 1), ('20x20', 2), ('29x29', 1), ('29x29', 2),
                  ('40x40', 1), ('40x40', 2), ('76x76', 1), ('76x76', 2), ('83.5x83.5', 2)]),
        ('ios-marketing', [('1024x1024', 1)]),
    ):
        for size, scale in sizes:
            filename = f'Icon-App-{size}@{scale}x.png'
            pixels = round(float(size.split('x')[0]) * scale)
            master.resize((pixels, pixels), Image.Resampling.LANCZOS).save(ios / filename)
            images.append({'idiom': idiom, 'size': size, 'scale': f'{scale}x', 'filename': filename})
    (ios / 'Contents.json').write_text(json.dumps({'images': images, 'info': {'author': 'xcode', 'version': 1}}, indent=2) + '\n')

    for scale in (1, 2, 3):
        suffix = '' if scale == 1 else f'@{scale}x'
        save(source.resize((128 * scale, 128 * scale), Image.Resampling.LANCZOS),
             f'ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage{suffix}.png')

    # Launchers show the middle 72dp of 108dp and cut it to their own shape.
    save(film(432, 0.64), 'android/app/src/main/res/drawable-nodpi/ic_launcher_foreground.png')
    save(surface(1024).convert('RGB').resize((432, 432), Image.Resampling.LANCZOS), 'android/app/src/main/res/drawable-nodpi/ic_launcher_film.png')
    for density, pixels in [('mdpi', 48), ('hdpi', 72), ('xhdpi', 96), ('xxhdpi', 144), ('xxxhdpi', 192)]:
        launch_pixels = round(128 * pixels / 48)
        save(source.resize((launch_pixels, launch_pixels), Image.Resampling.LANCZOS),
             f'android/app/src/main/res/drawable-{density}/memoria_launch_mark.png')
        # Before Android 8 the icon is shown as it is, so it can stay transparent.
        for name in ('ic_launcher', 'ic_launcher_round'):
            save(canvas(pixels, 0.96, None), f'android/app/src/main/res/mipmap-{density}/{name}.png')

    for pixels in (192, 512):
        save(canvas(pixels, 0.96, None), f'web/icons/Icon-{pixels}.png')
        save(icon(pixels, 0.80).convert('RGB'), f'web/icons/Icon-maskable-{pixels}.png')
    save(canvas(48, 1.0, None), 'web/favicon.png')
    canvas(256, 0.98, None).save(ROOT / 'windows/runner/resources/app_icon.ico', sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])
    print('Exported Memoria iOS, Android, web, Windows and launch assets.')


if __name__ == '__main__':
    main()
