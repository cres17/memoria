"""'기본' 묶음의 필터를 만든다. 사진이나 다른 필터에서 가져온 색이 없고, 아래 숫자가 전부다.

    pip install numpy pillow scipy
    python tool/make_basic_filters.py

색은 밝기와 색을 따로 다룰 수 있는 OKLab에서 바꾼다. 결과는 assets/luts/basic_*.bin(65칸 LUT,
half float, 파랑 > 초록 > 빨강 순서로 빨강이 가장 빨리 변한다)과 견본 사진이다.
"""
import os
import numpy as np
from PIL import Image

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
SIZE = 65

# lift/top: 가장 어두운 곳과 밝은 곳의 밝기. gamma: 1보다 작으면 밝아진다.
# shadow/middle/light: 밝기마다 더하는 색(초록-빨강, 파랑-노랑).
# bands: (색상 각도, 너비, 돌리는 각도, 채도 더하기, 밝기 더하기)
FILTERS = {
    'clear': dict(lift=.02, gamma=.80, contrast=.10, vibrance=.10, light=(-.002, -.006),
                  bands=[(250, 35, -6, .12, .02)]),
    'vivid': dict(contrast=.34, saturation=1.18, vibrance=.16,
                  bands=[(145, 35, 4, .06, -.01), (255, 35, 0, .10, -.02)]),
    'warm': dict(lift=.03, gamma=.92, contrast=.12, saturation=1.02, shadow=(.006, .008),
                 middle=(.006, .020), light=(.004, .022)),
    'pastel': dict(lift=.14, top=.97, gamma=.80, contrast=-.10, saturation=.82, shadow=(.004, -.004),
                   light=(.006, .004)),
    'pink': dict(lift=.06, gamma=.86, contrast=.06, saturation=.94, shadow=(.010, -.010),
                 middle=(.014, -.002), light=(.010, .002)),
    'faded': dict(lift=.17, top=.94, gamma=.95, contrast=.10, saturation=.80, shadow=(-.008, -.004),
                  middle=(0, .008), light=(.006, .022), bands=[(140, 40, -12, -.2, 0)]),
    'cinema': dict(lift=.03, gamma=1.04, contrast=.28, saturation=.96, shadow=(-.018, -.020),
                   middle=(-.004, -.002), light=(.012, .026),
                   bands=[(140, 50, 14, -.25, -.01), (250, 60, -14, 0, -.01)]),
    'calm': dict(lift=.05, top=.95, gamma=1.06, contrast=.20, saturation=.68, shadow=(-.004, -.004),
                 middle=(.002, .006), light=(.002, .010), bands=[(140, 45, -14, -.25, -.02)]),
    'sunset': dict(lift=.03, gamma=.97, contrast=.20, saturation=1.10, shadow=(.018, -.012),
                   middle=(.016, .022), light=(.010, .045)),
    'dawn': dict(lift=.04, gamma=1.02, contrast=.14, saturation=.86, shadow=(-.010, -.036),
                 middle=(-.010, -.024), light=(-.006, -.008)),
    'food': dict(gamma=.86, contrast=.22, saturation=1.06, middle=(.006, .010), light=(.002, .006),
                 bands=[(45, 35, 2, .16, .01), (140, 35, -6, .14, .01)], skin=.2),
    'night': dict(gamma=.88, contrast=.36, saturation=1.04, shadow=(.002, -.024), middle=(.002, -.006),
                  light=(.008, .022), bands=[(70, 30, -6, .10, .01)]),
    'mono': dict(lift=.02, gamma=.96, contrast=.26, saturation=0, shadow=(0, .001), light=(0, .003)),
}

TO_LMS = np.array([[.4122214708, .5363325363, .0514459929],
                   [.2119034982, .6806995451, .1073969566],
                   [.0883024619, .2817188376, .6299787005]])
TO_LAB = np.array([[.2104542553, .7936177850, -.0040720468],
                   [1.9779984951, -2.4285922050, .4505937099],
                   [.0259040371, .7827717662, -.8086757660]])
TO_RGB, TO_CUBE = np.linalg.inv(TO_LMS), np.linalg.inv(TO_LAB)


def linear(c):
    return np.where(c <= .04045, c / 12.92, ((c + .055) / 1.055) ** 2.4)


def encoded(c):
    c = np.clip(c, 0, 1)
    return np.where(c <= .0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - .055)


def lab_to_linear(lab):
    return ((lab @ TO_CUBE.T) ** 3) @ TO_RGB.T


def into_gamut(lab):
    """화면이 낼 수 없는 색은 가운데 회색 쪽으로 꼭 필요한 만큼만 당긴다.

    채도만 줄이면 밝은 노랑에서 이웃한 색끼리 결과가 크게 갈려 계조가 끊긴다.
    """
    center = np.array([.62, 0, 0])
    pulled = lambda k: center + (lab - center) * k[..., None]

    def fits(k):
        rgb = lab_to_linear(pulled(k))
        return ((rgb >= -1e-4) & (rgb <= 1 + 1e-4)).all(-1)

    low, high = np.zeros(lab.shape[:-1]), np.ones(lab.shape[:-1])
    whole = fits(high)
    for _ in range(14):
        mid = (low + high) / 2
        ok = fits(mid)
        low, high = np.where(ok, mid, low), np.where(ok, high, mid)
    return pulled(np.where(whole, 1, low))


def ease(a, b, t):
    u = np.clip((t - a) / (b - a), 0, 1)
    return u * u * (3 - 2 * u)


def develop(rgb, lift=0, top=1, gamma=1, contrast=0, saturation=1, vibrance=0,
            shadow=(0, 0), middle=(0, 0), light=(0, 0), bands=(), skin=.55):
    lab = np.cbrt(linear(rgb) @ TO_LMS.T) @ TO_LAB.T
    tone = np.clip(lab[..., 0], 0, 1) ** gamma
    tone = tone + contrast * (tone - .5) * (1 - (2 * tone - 1) ** 2)
    tone = lift + np.clip(tone, 0, 1) * (top - lift)
    chroma = np.hypot(lab[..., 1], lab[..., 2])
    hue = np.degrees(np.arctan2(lab[..., 2], lab[..., 1])) % 360
    # 피부색은 다른 색보다 덜 바꾼다.
    face = np.exp(-((hue - 55) / 22) ** 2) * ease(.02, .05, chroma) * ease(.25, .5, lab[..., 0])
    gain = saturation * (1 + vibrance * (1 - ease(.03, .16, chroma)))
    turn = 0
    for center, width, angle, more, brighter in bands:
        away = (hue - center + 180) % 360 - 180
        weight = np.exp(-(away / width) ** 2) * ease(.015, .07, chroma)
        turn = turn + weight * angle
        gain = gain * (1 + weight * more)
        tone = tone + weight * brighter
    gain = np.where(gain > 1, 1 + (gain - 1) * (1 - skin * face), gain)
    hue = np.radians(hue + turn * (1 - skin * face))
    a, b = chroma * gain * np.cos(hue), chroma * gain * np.sin(hue)
    dark, bright = 1 - ease(0, .55, tone), ease(.45, 1, tone)
    mid = 1 - dark - bright
    a = a + dark * shadow[0] + mid * middle[0] + bright * light[0]
    b = b + dark * shadow[1] + mid * middle[1] + bright * light[1]
    return encoded(lab_to_linear(into_gamut(np.stack([tone, a, b], -1))))


def main():
    axis = np.linspace(0, 1, SIZE)
    b, g, r = np.meshgrid(axis, axis, axis, indexing='ij')
    grid = np.stack([r, g, b], -1)
    sample = Image.open(os.path.join(ROOT, 'assets/images/original_thumb.jpg')).convert('RGB')
    pixels = np.asarray(sample, np.float64) / 255
    for name, recipe in FILTERS.items():
        develop(grid, **recipe).astype('<f2').tofile(os.path.join(ROOT, f'assets/luts/basic_{name}.bin'))
        Image.fromarray((develop(pixels, **recipe) * 255 + .5).astype(np.uint8)).save(
            os.path.join(ROOT, f'assets/images/basic_{name}_thumb.jpg'), quality=88)
        print(name)


if __name__ == '__main__':
    main()
