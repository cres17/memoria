"""Export platform icons from the selected, transparent Memoria artwork.

Run with Python 3 and Pillow: python3 tool/generate_brand_assets.py
The artwork itself is never redrawn, and no icon gets a dark backdrop. Everything
that may be transparent is; phone home screens need an opaque icon, so there it is white.
"""

import json
from pathlib import Path

from PIL import Image, ImageOps

ROOT = Path(__file__).resolve().parents[1]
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

    def canvas(size, fraction, background=(0, 0, 0, 0)):
        result = Image.new('RGBA', (size, size), background)
        extent = round(size * fraction)
        mark = ImageOps.contain(artwork, (extent, extent), Image.Resampling.LANCZOS)
        result.alpha_composite(mark, ((size - mark.width) // 2, (size - mark.height) // 2))
        return result

    master = canvas(1024, 0.84, 'white').convert('RGB')
    save(master, 'assets/icons/memoria-app-icon.png')
    # 앱 안에서는 작게만 보여 준다. 원본 두 장은 커서 앱에 넣지 않는다.
    save(ImageOps.contain(artwork, (360, 360), Image.Resampling.LANCZOS), 'assets/icons/memoria-logo.png')

    # Xcode makes every size from these. In dark mode iOS puts its own backdrop
    # behind the transparent one.
    icons = 'ios/Runner/Assets.xcassets/AppIcon.appiconset'
    save(master, f'{icons}/Icon-App.png')
    save(canvas(1024, 0.84), f'{icons}/Icon-App-Dark.png')
    entry = {'idiom': 'universal', 'platform': 'ios', 'size': '1024x1024'}
    images = [
        {**entry, 'filename': 'Icon-App.png'},
        {**entry, 'filename': 'Icon-App-Dark.png',
         'appearances': [{'appearance': 'luminosity', 'value': 'dark'}]},
    ]
    (ROOT / icons / 'Contents.json').write_text(
        json.dumps({'images': images, 'info': {'author': 'xcode', 'version': 1}}, indent=2) + '\n')

    for scale in (1, 2, 3):
        suffix = '' if scale == 1 else f'@{scale}x'
        save(source.resize((128 * scale, 128 * scale), Image.Resampling.LANCZOS),
             f'ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage{suffix}.png')

    # Launchers show the middle 72dp of 108dp; the mark has to fit the circle inside it.
    save(canvas(432, 0.52), 'android/app/src/main/res/drawable-nodpi/ic_launcher_foreground.png')
    for density, pixels in [('mdpi', 48), ('hdpi', 72), ('xhdpi', 96), ('xxhdpi', 144), ('xxxhdpi', 192)]:
        launch_pixels = round(128 * pixels / 48)
        save(source.resize((launch_pixels, launch_pixels), Image.Resampling.LANCZOS),
             f'android/app/src/main/res/drawable-{density}/memoria_launch_mark.png')
        for name in ('ic_launcher', 'ic_launcher_round'):
            save(canvas(pixels, 0.96), f'android/app/src/main/res/mipmap-{density}/{name}.png')

    for pixels in (192, 512):
        save(canvas(pixels, 0.96), f'web/icons/Icon-{pixels}.png')
        save(canvas(pixels, 0.60, 'white').convert('RGB'), f'web/icons/Icon-maskable-{pixels}.png')
    save(canvas(48, 1.0), 'web/favicon.png')
    canvas(256, 0.98).save(ROOT / 'windows/runner/resources/app_icon.ico', sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])
    print('Exported Memoria iOS, Android, web, Windows and launch assets.')


if __name__ == '__main__':
    main()
