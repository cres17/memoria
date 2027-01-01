"""사진의 질감(입자, 색 노이즈, 선명한 정도, 가장자리 어두워짐)을 재서 다른 사진에 옮기는 기준 구현.
앱의 lib/engine/camera_texture.dart, texture_meter.dart, texture_net.dart와 같은 계산이다.

LUT는 색을 색으로 바꾸는 표라서 입자나 흐림을 담지 못한다. 그래서 필터에 질감을 따로 붙인다.
  1. 재기: 사진을 반씩 줄여 가며 단계마다 가장 가는 무늬를 본다. 매끈한 곳에 남은 무늬는 노이즈,
     뚜렷한 경계가 가는 단계까지 남은 비율은 선명한 정도다. 나무나 벽돌 같은 장면의 결과 헷갈리지
     않도록, 답을 아는 사진으로 학습한 작은 신경망이 값과 함께 얼마나 틀릴지도 답한다.
  2. 옮기기: 입힐 사진도 같은 방법으로 재서 모자란 만큼만 더한다. 이미 거친 사진에 입자를 또 얹지 않는다.
무늬의 크기는 사진 긴 변을 720으로 볼 때의 폭으로 센다. 해상도가 달라도 화면에서 같아 보인다.
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np
from scipy.ndimage import correlate1d

LUMA = np.array([0.2126, 0.7152, 0.0722])
OCTAVES = np.array([0.25, 0.5, 1.0, 2.0])   # 재고 옮기는 무늬의 크기
LARGEST = 4000                              # 이보다 긴 사진은 반으로 줄여서 잰다
SMALLEST_SIDE = 130                         # 짧은 변이 이보다 작아지면 그만 줄인다
BLOCK = 8
SHADOW, MIDDLE, LIGHT = (0.03, 0.30), (0.30, 0.62), (0.62, 0.97)
LIGHT_KNOTS = (0.15, 0.46, 0.80)            # 입자의 세기를 밝기 세 곳에서 정하고 사이를 잇는다
SPREADS, FEW_SPREADS = (2, 8, 20, 40, 65, 90), (8, 30, 65)
EDGE_SHARES = (15, 35, 50, 65, 80, 92)
TINY, OFFSET = 2e-4, 5e-4
FEATURES, VALUES = 58, 6                    # 입자, 그 어두운·중간·밝은 곳의 비율, 색 노이즈, 선명한 정도
ERRORS = 3                                  # 입자, 색 노이즈, 선명한 정도를 얼마나 틀릴지(로그)


def half(plane: np.ndarray) -> np.ndarray:
    h, w = plane.shape[0] // 2 * 2, plane.shape[1] // 2 * 2
    p = plane[:h, :w]
    return (p[0::2, 0::2] + p[1::2, 0::2] + p[0::2, 1::2] + p[1::2, 1::2]) / 4


def detail(plane: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """2x2 화소마다 대각선, 가로, 세로로 달라지는 양."""
    h, w = plane.shape[0] // 2 * 2, plane.shape[1] // 2 * 2
    a, b, c, d = plane[0:h:2, 0:w:2], plane[0:h:2, 1:w:2], plane[1:h:2, 0:w:2], plane[1:h:2, 1:w:2]
    return (a - b - c + d) / 2, (a - b + c - d) / 2, (a + b - c - d) / 2


def blocks(plane: np.ndarray) -> np.ndarray:
    h, w = plane.shape[0] // BLOCK, plane.shape[1] // BLOCK
    return (plane[:h * BLOCK, :w * BLOCK].reshape(h, BLOCK, w, BLOCK)
            .transpose(0, 2, 1, 3).reshape(-1, BLOCK * BLOCK))


def spread(plane: np.ndarray) -> np.ndarray:
    return np.sqrt((blocks(plane) ** 2).mean(1))


def logs(values: np.ndarray, at: tuple[int, ...]) -> list[float]:
    return list(np.log(np.percentile(values, at) + TINY))


class Level:
    """한 단계의 사진에서 남기는 것."""

    def __init__(self, y: np.ndarray, cb: np.ndarray, cr: np.ndarray):
        self.y, self.cb, self.cr = y, cb, cr
        diagonal, self.across, self.down = detail(y)
        self.diagonal = spread(diagonal)
        self.straight = np.sqrt((spread(self.across) ** 2 + spread(self.down) ** 2) / 2)
        self.colours = [spread(detail(c)[0]) for c in (cb, cr)]
        self.light = blocks(half(y)).mean(1)
        self.usable = (self.light > SHADOW[0]) & (self.light < LIGHT[1])
        if self.usable.sum() < 40:
            self.usable[:] = True

    def smaller(self) -> "Level":
        return Level(half(self.y), half(self.cb), half(self.cr))


def edge_shares(fine: Level, coarse: Level) -> list[float]:
    """뚜렷한 경계마다 가는 무늬가 굵은 무늬의 몇 배로 남아 있는지."""
    ratios = []
    for u, v in ((fine.across, coarse.across), (fine.down, coarse.down)):
        h, w = min(u.shape[0] // 2, v.shape[0]), min(u.shape[1] // 2, v.shape[1])
        u, v = u[:h * 2, :w * 2], np.abs(v[:h, :w])
        energy = np.sqrt((u[0::2, 0::2] ** 2 + u[1::2, 0::2] ** 2 + u[0::2, 1::2] ** 2 + u[1::2, 1::2] ** 2) / 4)
        top = np.percentile(v, 97)
        strong = v >= max(top, 0.01)
        if strong.sum() < 30:
            strong = v >= top
        ratios.append(np.log((energy[strong] + 1e-4) / (v[strong] + 1e-4)))
    return list(np.percentile(np.concatenate(ratios), EDGE_SHARES))


def features(now: Level, next_: Level, after: Level) -> np.ndarray:
    ok = now.usable
    out = (logs(now.diagonal[ok], SPREADS) + logs(now.straight[ok], SPREADS)
           + logs(next_.diagonal, SPREADS) + logs(next_.straight, SPREADS))
    base = np.log(np.percentile(now.diagonal[ok], 20) + TINY)
    for low, high in (SHADOW, MIDDLE, LIGHT):
        here = (now.light >= low) & (now.light < high)
        share = min(1.0, here.sum() / 60)
        if here.sum() >= 12:
            out += [share * (value - base) for value in logs(now.diagonal[here], (10, 30))]
        else:
            out += [0.0, 0.0]
        out.append(share)
    for c in range(2):
        out += logs(now.colours[c][ok], FEW_SPREADS) + logs(next_.colours[c], FEW_SPREADS)
    out += edge_shares(now, next_) + edge_shares(next_, after)
    out.append(np.log(np.percentile(np.abs(next_.across), 97) + 1e-3))
    return np.array(out)


def levels(rgb: np.ndarray) -> tuple[list[float], list[np.ndarray], list[float]]:
    """단계마다 화소의 폭(긴 변 720 기준)과 특징, 처음 네 단계에서 매끈한 곳에 남은 무늬의 세기."""
    y = rgb @ LUMA
    now = Level(y, rgb[..., 2] - y, rgb[..., 0] - y)
    pixel = 720 / max(y.shape)
    while max(now.y.shape) > LARGEST:
        now, pixel = now.smaller(), pixel * 2
    sizes, found, calm = [], [], []
    chain = [now]
    while min(chain[0].y.shape) >= SMALLEST_SIDE and pixel <= OCTAVES[-1] * 2 ** 0.5:
        while len(chain) < 3:
            chain.append(chain[-1].smaller())
        sizes.append(pixel)
        found.append(features(*chain))
        calm.append(np.percentile(chain[0].diagonal[chain[0].usable], 20))
        chain.pop(0)
        pixel *= 2
    while found and len(calm) < 4 and len(chain[0].diagonal) >= FEWEST_BLOCKS:
        calm.append(np.percentile(chain[0].diagonal[chain[0].usable], 20))
        chain = chain[1:] or [chain[0].smaller()]
    return sizes, found, calm[:4]


@dataclass
class Net:
    """입력 -> 32 -> 16 -> 답. 여러 벌의 답을 평균한다."""
    mean: np.ndarray
    scale: np.ndarray
    layers: list[list[tuple[np.ndarray, np.ndarray]]]

    def __call__(self, x: np.ndarray) -> np.ndarray:
        x = np.clip((x - self.mean) / self.scale, -4, 4)
        total = 0.0
        for net in self.layers:
            v = x
            for k, (weight, bias) in enumerate(net):
                v = v @ weight + bias
                if k < len(net) - 1:
                    v = np.tanh(v)
            total = total + v
        return total / len(self.layers)


CALM_FADES = (0.66, 0.85)   # 매끈한 곳의 굵은 무늬가 가는 무늬의 몇 배면 입자이고, 몇 배면 장면인지
GRAIN_FADES = (0.45, 0.70)  # 신경망이 답한 값으로는 몇 배인지
FEWEST_BLOCKS = 24
SCENE_DOUBT = 1.0           # 장면의 무늬로 보이면 그만큼 자신 없다고 본다
DOUBT = 0.35                # 자신 없는 만큼 입자를 적게 본다. 없는 입자를 뿌리는 쪽이 더 눈에 띈다
TRUST_FLOOR = 0.02          # 아주 확실하다는 사진 한 장이 답을 독차지하지 않게 한다
VISIBLE = 0.35 / 255        # 이보다 옅은 입자는 더하지 않는다
EDGE_LOW, EDGE_HIGH = 0.4, 2.0              # 선명한 정도를 이보다 많이 바꾸지 않는다
BAND_LOW, BAND_HIGH = -0.85, 1.5            # 한 크기의 무늬를 이보다 많이 빼거나 더하지 않는다
SAME_EDGE = 0.05            # 선명한 정도가 이만큼(로그)까지 다르면 같다고 본다
# 화소 1, 2, 4배 크기의 무늬를 하나씩 더했을 때(열) 경계가 크기마다(행) 얼마나 또렷해지는지.
# 크기마다 따로 움직이지 않아서, 원하는 결과가 나오도록 이 표를 거꾸로 푼다. 사진 12장에서 쟀다.
SHARPENS = np.array([[0.49, 0.25, 0.14], [0.26, 0.29, 0.24], [0.10, 0.19, 0.30]])
BAND_RIDGE = 0.01
TILE = 256
TILE_SEED = 20270101
TILE_ANGLES = (0.35, 0.95, 0.60)            # 격자 방향이 보이지 않게 밝기, 파랑, 빨강 입자를 돌려 놓는다
MIX_SIDE = 384
FALLOFF_RINGS = ((0.30, 0.55), (0.55, 0.75), (0.75, 1.01))
FALLOFF_FLOOR = 0.18        # 어두워지지 않은 사진도 이만큼은 어두워졌다고 답하곤 한다
FALLOFF_PHOTOS = 3          # 가장자리 어두워짐은 사진이 이보다 적으면 장면 탓인지 알 수 없다


@dataclass
class Reading:
    """사진 한 장에서 잰 것. 크기마다 한 줄이고, 그 사진에 없는 크기는 비어 있다(nan)."""
    values: np.ndarray      # 크기 x 값(입자, 어두운·중간·밝은 곳의 비율, 색 노이즈, 선명한 정도)
    doubts: np.ndarray      # 크기 x 틀릴 정도(입자, 색 노이즈, 선명한 정도)
    falloff: float          # 네 귀퉁이가 어두워진 비율
    grain_share: float = 1.0    # 잰 무늬를 얼마나 입자로 볼지


def grain_share(calm: list[float], grain: np.ndarray) -> float:
    """잰 무늬를 얼마나 입자로 볼지(0~1). 둘 다 원본 화소에서 시작해 반씩 줄인 단계마다의 값이다.

    필름 입자든 센서 노이즈든 굵게 볼수록 평균되어 옅어진다. 벽돌이나 나뭇잎처럼 장면에 있는 무늬는
    굵게 봐도 그대로 남는다. 매끈한 곳에서 잰 무늬나 신경망이 답한 입자 가운데 하나라도 옅어지면 입자로
    본다. 굵은 필름 입자는 두 단계 아래에서 아직 진하므로 세 단계 아래까지 본다.
    """
    def fades(values, full: float, none: float) -> float:
        if len(values) < 3 or max(values[:-1]) <= 0:
            return 1.0
        return float(np.clip((none - values[-1] / max(values[:-1])) / (none - full), 0, 1))

    by_net = fades(list(grain[:4]), *GRAIN_FADES)
    return max(by_net, fades(calm, *CALM_FADES)) if len(calm) == 4 else by_net


def read(rgb: np.ndarray, net: Net, doubt: Net, falloff: Net | None = None) -> Reading:
    sizes, found, calm = levels(rgb)
    share = 1.0
    values = np.full((len(OCTAVES), VALUES), np.nan)
    doubts = np.full((len(OCTAVES), ERRORS), np.nan)
    if sizes:
        at = np.log2(sizes)
        answers, errors = np.array([net(f) for f in found]), np.array([doubt(f) for f in found])
        share = grain_share(calm, np.exp(answers[:, 0]) - OFFSET)
        for i, size in enumerate(np.log2(OCTAVES)):
            if at[0] - 0.5 <= size <= at[-1] + 0.5:
                values[i] = [np.exp(np.interp(size, at, answers[:, k])) for k in range(VALUES)]
                doubts[i] = [np.exp(np.interp(size, at, errors[:, k])) for k in range(ERRORS)]
        values[:, [0, 4]] = np.maximum(values[:, [0, 4]] - OFFSET, 0)
    dark = float(np.clip(falloff(falloff_features(rgb))[0], 0, 0.8)) if falloff else 0.0
    return Reading(values, doubts, dark, share)


@dataclass
class CameraTexture:
    """사진들에서 읽은 질감. 필터에 이 값만 저장한다."""
    grain: np.ndarray       # 크기마다 밝기 입자의 세기
    by_light: np.ndarray    # 크기마다 어두운, 중간, 밝은 곳의 비율
    colour: np.ndarray      # 크기마다 색 노이즈의 세기
    edge: np.ndarray        # 크기마다 선명한 정도. 사진에 없는 크기는 nan이다
    falloff: float

    @staticmethod
    def of(photos: list[Reading], weights: np.ndarray | None = None) -> "CameraTexture":
        given = np.ones(len(photos)) if weights is None else weights
        values = np.stack([p.values for p in photos])
        doubts = np.stack([p.doubts for p in photos])
        shares = np.array([p.grain_share for p in photos])

        def blend(k: int, error: int, is_grain: bool = False) -> np.ndarray:
            # 입자만 장면의 무늬와 헷갈린다. 헷갈리는 사진은 입자를 깎고, 다른 사진보다 덜 믿는다.
            offset, careful = (OFFSET, DOUBT) if is_grain else (0.0, 0.0)
            out = np.full(len(OCTAVES), np.nan)
            for i in range(len(OCTAVES)):
                here = np.isfinite(values[:, i, k]) & (given > 0)
                if not here.any():
                    continue
                share = shares[here] if is_grain else np.ones(here.sum())
                q = doubts[here, i, error] + SCENE_DOUBT * (1 - share)
                w = given[here] / (TRUST_FLOOR + q ** 2)
                w /= w.sum()
                guess = (w * np.log(values[here, i, k] * share + offset)).sum()
                out[i] = np.exp(guess - careful * (w * q).sum()) - offset
            return out

        grain = np.maximum(blend(0, 0, True), 0)
        colour = np.maximum(blend(4, 1, True), 0)
        by_light = np.stack([blend(k, 0) for k in (1, 2, 3)], 1)
        used = given > 0
        falloff = float(np.median([p.falloff for p, u in zip(photos, used) if u]))
        return CameraTexture(np.nan_to_num(grain), np.where(np.isfinite(by_light), by_light, 1.0),
                             np.nan_to_num(colour), blend(5, 2),
                             falloff if used.sum() >= FALLOFF_PHOTOS and falloff >= FALLOFF_FLOOR else 0.0)


def falloff_features(rgb: np.ndarray) -> np.ndarray:
    """중심에서 바깥으로 갈 때 밝기가 달라지는 정도를, 중심에서 떨어진 거리 세 구간에서 본다."""
    y = rgb @ LUMA
    step = max(1, max(y.shape) // 128)
    h, w = y.shape[0] // step, y.shape[1] // step
    y = y[:h * step, :w * step].reshape(h, step, w, step).mean((1, 3))
    light = 2.2 * np.log(np.maximum(y, 0.02))
    across, down = (light[1:-1, 2:] - light[1:-1, :-2]) / 2, (light[2:, 1:-1] - light[:-2, 1:-1]) / 2
    row, column = np.mgrid[1:h - 1, 1:w - 1]
    dx, dy = (column + 0.5) / w - 0.5, (row + 0.5) / h - 0.5
    far = np.maximum(np.hypot(dx, dy), 1e-3)
    outward = (across * w * dx + down * h * dy) / far
    far, middle = far / 0.5 ** 0.5, y[1:-1, 1:-1]
    ok = (middle > 0.03) & (middle < 0.95)
    out = []
    for low, high in FALLOFF_RINGS:
        ring = outward[ok & (far > low) & (far <= high)]
        if len(ring) < 40:
            out += [0.0] * 6
            continue
        out += [np.median(ring), *(np.clip(ring, -c, c).mean() for c in (0.15, 0.5, 1.5)),
                np.percentile(ring, 25), np.percentile(ring, 75)]
    inner, outer = middle[ok & (far < 0.35)], middle[ok & (far > 0.8)]
    out.append(np.log(outer.mean() / inner.mean()) if len(inner) and len(outer) else 0.0)
    return np.array(out)


class Xorshift:
    """앱과 같은 난수."""

    def __init__(self, seed: int):
        self.state = seed

    def next(self) -> float:
        x = self.state
        x ^= (x << 13) & 0xFFFFFFFF
        x ^= x >> 17
        x ^= (x << 5) & 0xFFFFFFFF
        self.state = x
        return x / 4294967296.0


def grain_tiles() -> list[list[np.ndarray]]:
    """한 가지 크기의 무늬만 든 타일. 밝기, 파랑, 빨강마다 크기별로 한 장씩이다."""
    random = Xorshift(TILE_SEED)
    out = []
    for _ in range(3):
        row = []
        for _ in OCTAVES:
            n = np.array([random.next() + random.next() + random.next() - 1.5 for _ in range(TILE * TILE)])
            n = n.reshape(TILE, TILE)
            n = n - np.repeat(np.repeat(half(n), 2, 0), 2, 1)
            row.append(n / np.sqrt((n ** 2).mean()))
        out.append(row)
    return out


def sample_tile(tile: np.ndarray, angle: float, cell: float, y: np.ndarray, x: np.ndarray) -> np.ndarray:
    c, s = np.cos(angle) / cell, np.sin(angle) / cell
    u, v = c * x + s * y, c * y - s * x
    i, j = np.floor(u).astype(int), np.floor(v).astype(int)
    a, b = u - i, v - j
    i, j = i % TILE, j % TILE
    i2, j2 = (i + 1) % TILE, (j + 1) % TILE
    return ((tile[j, i] * (1 - a) + tile[j, i2] * a) * (1 - b)
            + (tile[j2, i] * (1 - a) + tile[j2, i2] * a) * b)


def shows_as(tiles: list[np.ndarray], pixel: float) -> np.ndarray:
    """크기 i의 입자 1만큼이 크기 j의 무늬로 얼마나 재어지는지(분산)."""
    out = np.zeros((len(OCTAVES), len(OCTAVES)))
    y, x = np.mgrid[:MIX_SIDE, :MIX_SIDE]
    for i, size in enumerate(OCTAVES):
        if size < pixel * 2 ** -0.5:
            continue
        g = sample_tile(tiles[i], TILE_ANGLES[0], size / pixel, y, x)
        at, found = [], []
        for k in range(5):
            at.append(np.log2(pixel) + k)
            found.append(np.log((detail(g)[0] ** 2).mean() + 1e-9))
            g = half(g)
        out[:, i] = np.exp(np.interp(np.log2(OCTAVES), at, found))
    return out


def amounts(need: np.ndarray, use: list[int], mix: np.ndarray) -> np.ndarray:
    """더했을 때 크기마다 필요한 세기가 나오는 입자들의 양."""
    power = np.zeros(len(OCTAVES))
    for _ in range(40):
        for k in use:
            if mix[k, k] == 0:      # 화소보다 가는 무늬는 만들 수 없다
                continue
            other = sum(mix[k, i] * power[i] for i in use if i != k)
            power[k] = max(0.0, (need[k] ** 2 - other) / mix[k, k])
    return np.sqrt(power)


def sharpens(edge: float, band: float) -> float:
    """SHARPENS를 그 사이의 크기에서도 읽는다. 둘 다 화소의 몇 배인지를 2를 밑으로 한 로그로 준다."""
    shift = max(0.0, min(edge, band) - 1)   # 충분히 크면 둘의 비율만 중요하다
    j, k = np.clip([edge - shift, band - shift], 0, 2)
    at = np.arange(3)
    return float(np.interp(j, at, [np.interp(k, at, row) for row in SHARPENS]))


def bands(want: np.ndarray, sizes: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """경계를 want배로 만들려면 크기마다 무늬를 얼마나 더할지와, 그때 실제로 몇 배가 되는지."""
    table = np.array([[sharpens(j, k) for k in sizes] for j in sizes])
    add = np.zeros(len(sizes))
    for _ in range(60):
        for k in range(len(sizes)):
            left = want - 1 - table @ add + table[:, k] * add[k]
            add[k] = np.clip(table[:, k] @ left / (table[:, k] @ table[:, k] + BAND_RIDGE), BAND_LOW, BAND_HIGH)
    return add, 1 + table @ add


def blur(plane: np.ndarray, sigma: float) -> np.ndarray:
    radius = int(np.ceil(3 * sigma))
    at = np.arange(-radius, radius + 1)
    kernel = np.exp(-at ** 2 / (2 * sigma ** 2))
    kernel /= kernel.sum()
    return correlate1d(correlate1d(plane, kernel, 1, mode="nearest"), kernel, 0, mode="nearest")


class TextureRecipe:
    """[own]을 가진 사진에 [target]의 질감을 [amount]만큼 입힐 때 할 일."""

    def __init__(self, target: CameraTexture, own: Reading, pixel: float, amount: float,
                 tiles: list[list[np.ndarray]]):
        have = own.values
        use = [i for i in range(len(OCTAVES)) if np.isfinite(have[i, 0])]
        self.bands, kept = np.zeros(len(OCTAVES)), np.ones(len(OCTAVES))
        sharp = [i for i in use if i < len(OCTAVES) - 1]    # 가장 큰 무늬는 카메라보다 장면을 더 따른다
        want = np.ones(len(sharp))
        for k, i in enumerate(sharp):
            if np.isfinite(target.edge[i]):
                gap = np.log(target.edge[i] / have[i, 5])
                gap = np.sign(gap) * max(0.0, abs(gap) - SAME_EDGE) / (1 + own.doubts[i, 2])
                want[k] = np.clip(np.exp(gap * amount), EDGE_LOW, EDGE_HIGH)
        if (want != 1).any():
            self.bands[sharp], kept[sharp] = bands(want, np.log2(OCTAVES[sharp] / pixel))
        mix = shows_as(tiles[0], pixel)
        grain, colour = np.zeros(len(OCTAVES)), np.zeros(len(OCTAVES))
        for i in use:
            grain[i] = np.sqrt(max(0.0, target.grain[i] ** 2 - (have[i, 0] * kept[i]) ** 2)) * amount
            colour[i] = np.sqrt(max(0.0, target.colour[i] ** 2 - have[i, 4] ** 2)) * amount
        grain[grain < VISIBLE], colour[colour < VISIBLE] = 0, 0
        self.grain, self.colour = amounts(grain, use, mix), amounts(colour, use, mix)
        self.by_light = target.by_light
        self.falloff = target.falloff * amount
        self.pixel, self.tiles, self.use = pixel, tiles, use

    def apply(self, rgb: np.ndarray) -> np.ndarray:
        h, w = rgb.shape[:2]
        y = rgb @ LUMA
        out = rgb.copy()
        if self.falloff > 0:
            v, u = (np.arange(h) + 0.5) / h - 0.5, (np.arange(w) + 0.5) / w - 0.5
            out *= (1 - self.falloff * 2 * (v[:, None] ** 2 + u[None] ** 2))[..., None]
        change = np.zeros_like(y)
        if self.bands.any():
            before = y
            for i in self.use:
                if OCTAVES[i] == OCTAVES[-1]:
                    break
                after = blur(y, OCTAVES[i] / self.pixel)
                change += self.bands[i] * (before - after)
                before = after
        light = np.clip(y + change, 0, 1)
        row, column = np.mgrid[:h, :w]
        blue, red = np.zeros_like(y), np.zeros_like(y)
        for i in self.use:
            strength = np.interp(light, LIGHT_KNOTS, self.by_light[i])
            cell = OCTAVES[i] / self.pixel
            if self.grain[i] > 0:
                change += strength * self.grain[i] * sample_tile(self.tiles[0][i], TILE_ANGLES[0], cell, row, column)
            if self.colour[i] > 0:
                blue += strength * self.colour[i] * sample_tile(self.tiles[1][i], TILE_ANGLES[1], cell, row, column)
                red += strength * self.colour[i] * sample_tile(self.tiles[2][i], TILE_ANGLES[2], cell, row, column)
        green = -(LUMA[0] * red + LUMA[2] * blue) / LUMA[1]
        return np.clip(out + np.stack([change + red, change + green, change + blue], -1), 0, 1)
