"""참조 사진의 톤을 필터로 옮기는 기준 구현. 앱의 lib/engine/reference_tone.dart와 같은 계산이다.

사진 한 장의 색은 "원래 장면의 색 + 보정"이라 둘을 완전히 나눌 수 없다. 그래서 두 가지로 읽는다.
  조심스러운 추정: 장면 때문일 수 있는 차이를 빼고 남은 보정만 되짚는다. 사진이 적으면 약해진다.
  그대로 옮기기: 보통 사진의 밝기·색 분포를 참조 사진의 분포로 옮긴다. 장면의 색까지 담는다.
기본 세기는 둘의 중간이고, 사용자가 더 담으면 뒤쪽으로 간다.
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np

MAX_SIDE = 160
LIGHT_QUANTILES = (0.02, 0.10, 0.25, 0.50, 0.75, 0.90, 0.98)
TINT_CENTERS = (0.25, 0.50, 0.80)
CURVE_KNOTS = np.array([0.0, 0.2, 0.4, 0.6, 0.8, 1.0])
TINT_KNOTS = np.array([0.2, 0.5, 0.85])
FEATURES = len(LIGHT_QUANTILES) + 2 * len(TINT_CENTERS) + 4
PARAMS = len(CURVE_KNOTS) + 2 * len(TINT_KNOTS) + 1

SCENE_WEIGHT = 2.0       # 장면 차이를 얼마나 크게 볼지
RIDGE = 0.01
DISTANCE_SHRINK = 0.3    # 거리 계산에서 특징 간 상관을 얼마나 덜 믿을지
DISTANCE_LIMIT = 1.3     # 이보다 멀면 반영 비율을 낮춘다
GREY_FULL, GREY_NONE = 0.004, 0.008      # 거의 모든 화소의 채도가 이 아래면 흑백
SEPIA_FULL, SEPIA_NONE = 0.013, 0.016    # 같은 밝기끼리 색이 이만큼만 다르면 단색조
MONO_BINS = 32

OUTPUT_KNOTS = np.linspace(0, 1, 11)
FULL = (0.9, 1.0, 1.1)       # 사진 그대로 담을 때 옮기는 비율: 밝기, 색 분포, 색조
BALANCED = (0.6, 0.7, 0.8)   # 기본 세기에서 조심스러운 추정과 반씩 섞을 비율
PULL_LOW, PULL_HIGH = 0.45, 1.7          # 색 분포를 좁히거나 넓히는 한계
BAND_SHARE = 0.3             # 색조를 읽을 때 무채색 말고 전체 평균 색을 믿는 비율
TINT_LIMIT = 0.045
SLOPE_LOW, SLOPE_HIGH = 0.3, 2.4         # 밝기 곡선의 기울기 한계
SMOOTH = 6
LEAD_WEIGHT = 3.0            # 중심으로 고른 사진을 다른 사진의 몇 배로 볼지
MONO_LOW, MONO_HIGH = 0.35, 0.65         # 흑백 사진이 이만큼 섞이면 흑백 필터로 본다
GAMUT_LOW, GAMUT_HIGH = 0.0005, 0.9995   # 선형 RGB

_LMS = np.array([[0.4122214708, 0.5363325363, 0.0514459929],
                 [0.2119034982, 0.6806995451, 0.1073970077],
                 [0.0883024619, 0.2817188376, 0.6299787005]])
_OK = np.array([[0.2104542553, 0.7936177850, -0.0040720468],
                [1.9779984951, -2.4285922050, 0.4505937099],
                [0.0259040371, 0.7827717662, -0.8086757660]])
_OK_INV = np.array([[1, 0.3963377774, 0.2158037573],
                    [1, -0.1055613458, -0.0638541728],
                    [1, -0.0894841775, -1.2914855480]])
_LMS_INV = np.array([[4.0767416621, -3.3077115913, 0.2309699292],
                     [-1.2684380046, 2.6097574011, -0.3413193965],
                     [-0.0041960863, -0.7034186147, 1.7076147010]])


def to_linear(rgb: np.ndarray) -> np.ndarray:
    return np.where(rgb <= 0.04045, rgb / 12.92, ((rgb + 0.055) / 1.055) ** 2.4)


def to_oklab(rgb: np.ndarray) -> np.ndarray:
    return np.cbrt(to_linear(rgb) @ _LMS.T) @ _OK.T


def from_oklab(lab: np.ndarray) -> np.ndarray:
    linear = np.clip(((lab @ _OK_INV.T) ** 3) @ _LMS_INV.T, 0, 1)
    return np.clip(np.where(linear <= 0.0031308, 12.92 * linear,
                            1.055 * np.power(linear, 1 / 2.4) - 0.055), 0, 1)


def from_oklab_in_gamut(lab: np.ndarray, source: np.ndarray) -> np.ndarray:
    """화면이 못 내는 색은 채널을 자르지 않고, 색상을 지킨 채 중간 회색 쪽으로 당긴다.

    source(원래 색)가 이미 끝에 닿아 있던 만큼은 그대로 두어, 톤을 담지 않으면 색이 바뀌지 않는다.
    """
    linear_source = to_linear(source)
    floor = np.minimum(GAMUT_LOW, linear_source.min(1, keepdims=True) - 1e-5)
    ceiling = np.maximum(GAMUT_HIGH, linear_source.max(1, keepdims=True) + 1e-5)
    grey = np.array([0.5, 0, 0])
    toward = lambda scale: grey + (lab - grey) * scale[:, None]
    linear = lambda scale: ((toward(scale) @ _OK_INV.T) ** 3) @ _LMS_INV.T
    fits = lambda rgb: ((rgb >= floor) & (rgb <= ceiling)).all(1)
    keep = fits(linear(np.ones(len(lab))))
    low, high = keep.astype(float), np.ones(len(lab))
    for _ in range(12):
        middle = (low + high) / 2
        ok = fits(linear(middle))
        low, high = np.where(ok, middle, low), np.where(ok, high, middle)
    return from_oklab(toward(np.where(keep, 1, low)))


def hats(x: np.ndarray, knots: np.ndarray) -> np.ndarray:
    eye = np.eye(len(knots))
    return np.stack([np.interp(x, knots, eye[i]) for i in range(len(knots))], -1)


def features(lab: np.ndarray) -> np.ndarray:
    """한 장의 톤 특징: 밝기 분위수, 밝기대별 무채색의 치우침, 평균 색, 채도."""
    light, a, b = lab.T
    chroma = np.hypot(a, b)
    out = list(np.quantile(light, LIGHT_QUANTILES))
    neutral = np.exp(-(chroma / 0.055) ** 2)
    prior = 0.01 * len(light)
    for center in TINT_CENTERS:
        weight = neutral * np.exp(-0.5 * ((light - center) / 0.14) ** 2)
        total = weight.sum() + prior
        out += [(weight * a).sum() / total, (weight * b).sum() / total]
    out += [a.mean(), b.mean(), np.log(chroma.mean() + 0.01),
            np.log(np.quantile(chroma, 0.9) + 0.01)]
    return np.array(out)


def ramp(value: float, full: float, none: float) -> float:
    return float(np.clip((none - value) / (none - full), 0, 1))


def monochrome(lab: np.ndarray) -> float:
    """흑백·세피아 사진인지 0~1로 답한다.

    흐린 하늘이나 흰 실내처럼 색이 적은 컬러 사진을 흑백으로 바꾸면 안 되므로, 채도가 아예
    없거나 따뜻한 한 가지 색이 밝기에만 따라 변할 때만 단색으로 본다.
    """
    light, a, b = lab.T
    chroma = np.hypot(a, b)
    grey = ramp(np.quantile(chroma, 0.95), GREY_FULL, GREY_NONE)
    strong = np.quantile(chroma, 0.9)
    spread = np.quantile(light, 0.98) - np.quantile(light, 0.02)
    if grey == 1 or b.mean() < 0.015 or not 0.025 <= strong <= 0.075 or spread < 0.4:
        return grey
    index = np.clip((light * MONO_BINS).astype(int), 0, MONO_BINS - 1)
    count = np.bincount(index, minlength=MONO_BINS) + 1e-9
    mean_a = np.bincount(index, a, MONO_BINS) / count
    mean_b = np.bincount(index, b, MONO_BINS) / count
    residual = np.quantile(np.hypot(a - mean_a[index], b - mean_b[index]), 0.95)
    return max(grey, ramp(residual, SEPIA_FULL, SEPIA_NONE))


def distribution(lab: np.ndarray) -> dict:
    """색 분포를 그대로 옮길 때 쓰는 값: 밝기대별 평균 색과 색이 퍼진 모양(공분산)."""
    light, colour = lab[:, 0], lab[:, 1:]
    band = []
    for center in TINT_CENTERS:
        weight = np.exp(-0.5 * ((light - center) / 0.14) ** 2)
        band.append(weight @ colour / (weight.sum() + 0.01 * len(light)))
    centered = colour - colour.mean(0)
    spread = centered.T @ centered / len(centered)
    return {"band": np.array(band), "spread": np.array([spread[0, 0], spread[0, 1], spread[1, 1]])}


def scene_distances(feats: np.ndarray, scene_cov: np.ndarray) -> np.ndarray:
    """다른 사진들과의 톤 거리. 1 안팎이면 장면 차이로 설명되는 수준이다."""
    count = len(feats)
    if count < 3:
        return np.zeros(count)
    cov = (1 - DISTANCE_SHRINK) * scene_cov + DISTANCE_SHRINK * np.diag(np.diag(scene_cov))
    out = []
    for i in range(count):
        others = np.delete(feats, i, 0)
        center = np.median(others, 0) if count > 3 else others.mean(0)
        delta = feats[i] - center
        out.append(np.sqrt(delta @ np.linalg.solve(cov, delta) / len(delta) / (1 + 1 / (count - 1))))
    return np.array(out)


def photo_weights(feats: np.ndarray, prior: dict, lead: int | None = None) -> tuple[np.ndarray, np.ndarray]:
    """(사진별 반영 비율, 사진별 거리). lead는 사용자가 중심으로 고른 사진이다."""
    distance = scene_distances(feats, prior["scene"])
    weight = np.minimum(1.0, (DISTANCE_LIMIT / np.maximum(distance, 1e-9)) ** 2)
    if lead is not None:
        weight[lead] = LEAD_WEIGHT
    return weight / weight.sum(), distance


def estimate(feats: np.ndarray, weight: np.ndarray, prior: dict) -> np.ndarray:
    """장면 때문일 수 있는 차이를 뺀 조심스러운 톤 값 13개."""
    effective = 1 / np.sum(weight ** 2)
    system = prior["tone"] + SCENE_WEIGHT * prior["scene"] / effective
    system = system + RIDGE * np.diag(np.diag(system))
    delta = weight @ feats - prior["mean"]
    return np.linalg.solve(system, delta) @ prior["cross"]


@dataclass
class Tone:
    """입힐 톤. 밝기 곡선의 변화 11개, 채도, 색 분포를 당기는 방향 2개, 밝기대별 색조 3x2."""

    curve: np.ndarray
    saturation: float
    pull: np.ndarray
    tint: np.ndarray

    def __add__(self, other: "Tone") -> "Tone":
        return Tone(self.curve + other.curve, self.saturation + other.saturation,
                    self.pull + other.pull, self.tint + other.tint)

    def __mul__(self, share: float) -> "Tone":
        return Tone(self.curve * share, self.saturation * share, self.pull * share, self.tint * share)


def careful_tone(params: np.ndarray) -> Tone:
    return Tone(hats(OUTPUT_KNOTS, CURVE_KNOTS) @ params[:6], float(params[12]), np.zeros(2),
                np.stack([params[6:9], params[9:12]], 1))


def _root(matrix: np.ndarray) -> np.ndarray:
    values, vectors = np.linalg.eigh(matrix)
    return (vectors * np.sqrt(np.maximum(values, 1e-12))) @ vectors.T


def spread_transport(plain: np.ndarray, reference: np.ndarray) -> np.ndarray:
    """보통 사진의 색 분포를 참조 사진의 분포로 옮기는 2x2 행렬(최적 수송)."""
    square = lambda v: np.array([[v[0], v[1]], [v[1], v[2]]]) + 2e-5 * np.eye(2)
    root = _root(square(plain))
    inverse = np.linalg.inv(root)
    values, vectors = np.linalg.eigh(inverse @ _root(root @ square(reference) @ root) @ inverse)
    return (vectors * np.clip(values, PULL_LOW, PULL_HIGH)) @ vectors.T


def literal_tone(labs: list[np.ndarray], feats: np.ndarray, weight: np.ndarray, prior: dict,
                 share: tuple[float, float, float]) -> Tone:
    """참조 사진의 밝기와 색을 보이는 그대로 옮긴 톤."""
    shapes = [distribution(lab) for lab in labs]
    mean = weight @ feats
    lights = mean[:7] - prior["plain"][:7]
    curve = np.interp(OUTPUT_KNOTS, np.r_[0, prior["plain"][:7], 1],
                      np.r_[lights[0] * 0.8, lights, lights[-1] * 0.6])
    neutral = (mean[7:13] - prior["plain"][7:13]).reshape(3, 2)
    band = np.tensordot(weight, [shape["band"] for shape in shapes], 1) - prior["band"]
    tint = band * BAND_SHARE + neutral * (1 - BAND_SHARE)
    tint = tint * np.minimum(1, TINT_LIMIT / np.maximum(np.linalg.norm(tint, axis=1, keepdims=True), 1e-9))
    move = spread_transport(prior["spread"], weight @ np.array([shape["spread"] for shape in shapes]))
    return Tone(curve * share[0], (np.trace(move) / 2 - 1) * share[1],
                np.array([(move[0, 0] - move[1, 1]) / 2, move[0, 1]]) * share[1], tint * share[2])


def mix(balanced: Tone, full: Tone, light: float, colour: float, saturation: float) -> Tone:
    """세 항목을 따로 담는다. 0은 담지 않음, 1은 기본, 2는 사진 그대로."""
    level = lambda amount: balanced * amount if amount <= 1 else balanced * (2 - amount) + full * (amount - 1)
    return Tone(level(light).curve, level(saturation).saturation, level(colour).pull, level(colour).tint)


def tone_curve(change: np.ndarray, light: np.ndarray) -> np.ndarray:
    """밝기 곡선. 계조가 뭉개지거나 튀지 않게 기울기를 제한하고 변화만 부드럽게 한다."""
    step = OUTPUT_KNOTS[1]
    knots = OUTPUT_KNOTS + change
    rise = np.clip(np.diff(knots) / step, SLOPE_LOW, SLOPE_HIGH) * step
    limited = np.r_[0, np.cumsum(rise)]
    limited = limited - limited[5] + knots[5]
    grid = np.linspace(0, 1, 257)
    raw = np.interp(grid, OUTPUT_KNOTS, limited - OUTPUT_KNOTS)
    offsets = np.arange(-4 * SMOOTH, 4 * SMOOTH + 1)
    kernel = np.exp(-0.5 * (offsets / SMOOTH) ** 2)
    padded = np.pad(raw, 4 * SMOOTH, mode="edge")
    smooth = np.convolve(padded, kernel / kernel.sum(), mode="valid")
    curve = np.clip(np.maximum.accumulate(grid + smooth), 0, 1)
    return np.interp(light, grid, curve)


def apply_tone(tone: Tone, rgb: np.ndarray) -> np.ndarray:
    lab = to_oklab(rgb)
    scale = 1 + tone.saturation
    matrix = np.array([[scale + tone.pull[0], tone.pull[1]], [tone.pull[1], scale - tone.pull[0]]])
    return from_oklab_in_gamut(np.c_[tone_curve(tone.curve, lab[:, 0]),
                                     lab[:, 1:] @ matrix + hats(lab[:, 0], TINT_KNOTS) @ tone.tint], rgb)


def tint_by_light(labs: list[np.ndarray], weights: np.ndarray) -> np.ndarray:
    """흑백·단색조 사진에서 밝기별 색을 그대로 읽는다. 17개 밝기의 (a, b)."""
    centers = np.linspace(0, 1, 17)
    total, sums, mean = np.zeros(17), np.zeros((17, 2)), np.zeros(2)
    for lab, share in zip(labs, weights):
        w = np.exp(-0.5 * ((lab[:, :1] - centers) / 0.05) ** 2) * share / len(lab)
        total += w.sum(0)
        sums += w.T @ lab[:, 1:]
        mean += share * lab[:, 1:].mean(0)
    return (sums + 0.02 * mean) / (total + 0.02)[:, None]


def apply_mono(tone: Tone, tint: np.ndarray, rgb: np.ndarray) -> np.ndarray:
    light = tone_curve(tone.curve, to_oklab(rgb)[:, 0])
    centers = np.linspace(0, 1, 17)
    return from_oklab_in_gamut(np.c_[light, np.interp(light, centers, tint[:, 0]),
                                     np.interp(light, centers, tint[:, 1])], rgb)


def absorb(labs: list[np.ndarray], prior: dict, lead: int | None = None) -> tuple[Tone, Tone, np.ndarray]:
    """(기본 세기의 톤, 사진 그대로의 톤, 사진별 반영 비율)"""
    feats = np.array([features(lab) for lab in labs])
    weight, _ = photo_weights(feats, prior, lead)
    balanced = (careful_tone(estimate(feats, weight, prior))
                + literal_tone(labs, feats, weight, prior, BALANCED)) * 0.5
    return balanced, literal_tone(labs, feats, weight, prior, FULL), weight


def mono_share(labs: list[np.ndarray], weight: np.ndarray) -> float:
    mean = float(weight @ [monochrome(lab) for lab in labs])
    return float(np.clip((mean - MONO_LOW) / (MONO_HIGH - MONO_LOW), 0, 1))


def build(labs: list[np.ndarray], prior: dict, rgb: np.ndarray,
          amounts: tuple[float, float, float] = (1, 1, 1), lead: int | None = None) -> np.ndarray:
    """참조 사진들의 톤을 rgb에 입힌다. amounts는 밝기, 색감, 채도를 담는 정도다."""
    balanced, full, weight = absorb(labs, prior, lead)
    tone = mix(balanced, full, *amounts)
    colour = apply_tone(tone, rgb)
    share = mono_share(labs, weight) * min(1, amounts[2])
    if share == 0:
        return colour
    strength = amounts[1] if amounts[1] <= 1 else 1 + (amounts[1] - 1) / 2
    return colour * (1 - share) + apply_mono(tone, tint_by_light(labs, weight) * strength, rgb) * share


def fit_params(look) -> np.ndarray:
    """색 변환 함수 하나를 톤 값 13개로 옮긴다."""
    axis = np.linspace(0, 1, 9)
    cube = np.stack(np.meshgrid(axis, axis, axis, indexing="ij"), -1).reshape(-1, 3)
    rng = np.random.default_rng(3)
    grey = np.repeat(np.linspace(0, 1, 33)[:, None], 3, 1)
    near = np.clip(np.linspace(0.05, 0.95, 300)[:, None] + rng.normal(0, 0.08, (300, 3)), 0, 1)
    rgb = np.r_[cube, grey, near]
    before, after = to_oklab(rgb), to_oklab(np.clip(look(rgb), 0, 1))
    weight = np.exp(-(np.hypot(before[:, 1], before[:, 2]) / 0.12) ** 2) + 0.05
    curve = np.linalg.lstsq(hats(before[:, 0], CURVE_KNOTS) * weight[:, None],
                            (after[:, 0] - before[:, 0]) * weight, rcond=None)[0]
    tint = hats(before[:, 0], TINT_KNOTS)
    zero = np.zeros_like(tint)
    system = np.block([[tint, zero, before[:, 1:2]], [zero, tint, before[:, 2:3]]])
    target = np.r_[after[:, 1], after[:, 2]]
    both = np.r_[weight, weight]
    colour = np.linalg.lstsq(system * both[:, None], target * both, rcond=None)[0]
    return np.r_[curve, colour[:6], colour[6] - 1]


def random_look(seed: int):
    """노출·대비·들뜬 암부·눌린 명부·채도·암부/명부 색·색온도를 무작위로 섞은 보정."""
    rng = np.random.default_rng(seed)
    u = rng.uniform
    gain = 1 + 0.5 * u()
    contrast, lift = u(-0.5, 0.6) * gain, max(0.0, u(-0.10, 0.16))
    roll, exposure = max(0.0, u(-0.12, 0.14)), u(-0.22, 0.22) * gain
    saturation, angle = np.exp(u(-0.6, 0.4)), u(0, 2 * np.pi)
    shadow = np.array([np.cos(angle), np.sin(angle)]) * u(0, 0.05)
    other = angle + np.pi + u(-1.5, 1.5)
    highlight = np.array([np.cos(other), np.sin(other)]) * u(0, 0.05)
    white = np.array([rng.normal(0, 0.010), rng.normal(0, 0.022)])

    def look(rgb: np.ndarray) -> np.ndarray:
        lab = to_oklab(np.asarray(rgb, float))
        light = np.clip(lab[:, 0] + exposure * lab[:, 0] * (1 - lab[:, 0]) * 2, 0, 1)
        light = light + contrast * (light - 0.55) * light * (1 - light) * 2.2
        light = np.clip(lift + light * (1 - lift - roll), 0, 1)
        dark, bright = np.clip(1 - lab[:, 0], 0, 1) ** 1.3, np.clip(lab[:, 0], 0, 1) ** 1.3
        colour = lab[:, 1:] * saturation + dark[:, None] * shadow + bright[:, None] * highlight + white
        return from_oklab(np.c_[light, colour])

    return look


def fit_plain(photos: list[np.ndarray]) -> dict:
    """무보정 사진의 평균적인 밝기, 색조, 색 분포. 여기서 참조 사진까지의 거리가 옮길 양이다."""
    labs = [to_oklab(photo.reshape(-1, 3)) for photo in photos]
    shapes = [distribution(lab) for lab in labs]
    return {"plain": np.mean([features(lab)[:13] for lab in labs], 0),
            "band": np.mean([shape["band"] for shape in shapes], 0),
            "spread": np.mean([shape["spread"] for shape in shapes], 0)}


def fit_prior(photos: list[np.ndarray], looks: int = 300, crops: int = 8, seed: int = 11) -> dict:
    """무보정 사진과 무작위 보정으로 평균, 톤이 만드는 분산, 장면이 만드는 분산을 구한다."""
    rng = np.random.default_rng(seed)
    pieces = []
    for photo in photos:
        height, width = photo.shape[:2]
        for index in range(crops):
            zoom = 1.0 if index == 0 else rng.uniform(0.45, 0.95)
            h, w = int(height * zoom), int(width * zoom)
            y, x = rng.integers(0, height - h + 1), rng.integers(0, width - w + 1)
            piece = photo[y:y + h, x:x + w].reshape(-1, 3)
            pieces.append(piece[rng.choice(len(piece), min(2500, len(piece)), replace=False)])
    params, feats = [], []
    for index in range(looks):
        look = random_look(90000 + index)
        params.append(fit_params(look))
        feats.append([features(to_oklab(look(piece))) for piece in pieces])
    params, feats = np.array(params), np.array(feats)
    mean, by_look = feats.mean((0, 1)), feats.mean(1)
    scene = (feats - by_look[:, None]).reshape(-1, FEATURES)
    tone, target = by_look - mean, params - params.mean(0)
    return {"mean": mean, "tone": tone.T @ tone / looks,
            "scene": scene.T @ scene / len(scene) * (len(pieces) / (len(pieces) - crops)),
            "cross": tone.T @ target / looks, **fit_plain(photos)}
