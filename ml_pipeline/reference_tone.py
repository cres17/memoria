"""참조 사진에서 톤을 추정하는 기준 구현. 앱의 lib/engine/reference_tone.dart와 같은 계산이다.

사진 한 장의 색 = 원래 장면의 색 + 보정(톤). 장면은 모르기 때문에
  특징 = 평균 + A·톤 + (장면 차이)
로 두고, 여러 사진의 특징을 평균해 장면 차이를 줄인 뒤 톤을 되짚는다.
사진이 적을수록 장면 차이가 크게 남으므로 결과를 자동으로 약하게 만든다.
"""

from __future__ import annotations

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
NEURAL_SHARE = 0.2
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


def to_oklab(rgb: np.ndarray) -> np.ndarray:
    linear = np.where(rgb <= 0.04045, rgb / 12.92, ((rgb + 0.055) / 1.055) ** 2.4)
    return np.cbrt(linear @ _LMS.T) @ _OK.T


def from_oklab(lab: np.ndarray) -> np.ndarray:
    linear = np.clip(((lab @ _OK_INV.T) ** 3) @ _LMS_INV.T, 0, 1)
    return np.clip(np.where(linear <= 0.0031308, 12.92 * linear,
                            1.055 * np.power(linear, 1 / 2.4) - 0.055), 0, 1)


def from_oklab_in_gamut(lab: np.ndarray) -> np.ndarray:
    """화면이 못 내는 색은 채널을 자르지 않고, 색상을 지킨 채 중간 회색 쪽으로 당긴다."""
    grey = np.array([0.5, 0, 0])
    toward = lambda scale: grey + (lab - grey) * scale[:, None]
    linear = lambda scale: ((toward(scale) @ _OK_INV.T) ** 3) @ _LMS_INV.T
    fits = lambda rgb: ((rgb >= GAMUT_LOW) & (rgb <= GAMUT_HIGH)).all(1)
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


def estimate(feats: np.ndarray, prior: dict) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """(톤 값, 사진별 반영 비율, 사진별 거리)"""
    distance = scene_distances(feats, prior["scene"])
    weight = np.minimum(1.0, (DISTANCE_LIMIT / np.maximum(distance, 1e-9)) ** 2)
    weight = weight / weight.sum()
    effective = 1 / np.sum(weight ** 2)
    system = prior["tone"] + SCENE_WEIGHT * prior["scene"] / effective
    system = system + RIDGE * np.diag(np.diag(system))
    delta = weight @ feats - prior["mean"]
    return np.linalg.solve(system, delta) @ prior["cross"], weight, distance


def tone_curve(params: np.ndarray, light: np.ndarray) -> np.ndarray:
    grid = np.linspace(0, 1, 257)
    curve = np.clip(np.maximum.accumulate(grid + hats(grid, CURVE_KNOTS) @ params[:6]), 0, 1)
    return np.interp(light, grid, curve)


def apply_params(params: np.ndarray, rgb: np.ndarray) -> np.ndarray:
    lab = to_oklab(rgb)
    tint = hats(lab[:, 0], TINT_KNOTS)
    scale = max(0.0, 1 + params[12])
    return from_oklab_in_gamut(np.c_[tone_curve(params, lab[:, 0]),
                            lab[:, 1] * scale + tint @ params[6:9],
                            lab[:, 2] * scale + tint @ params[9:12]])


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


def apply_mono(params: np.ndarray, tint: np.ndarray, rgb: np.ndarray) -> np.ndarray:
    light = tone_curve(params, to_oklab(rgb)[:, 0])
    centers = np.linspace(0, 1, 17)
    return from_oklab_in_gamut(np.c_[light, np.interp(light, centers, tint[:, 0]),
                            np.interp(light, centers, tint[:, 1])])


def build(labs: list[np.ndarray], prior: dict, rgb: np.ndarray) -> np.ndarray:
    """참조 사진들의 톤을 rgb에 입힌다."""
    params, weight, _ = estimate(np.array([features(lab) for lab in labs]), prior)
    colour = apply_params(params, rgb)
    share = float(np.median([monochrome(lab) for lab in labs]))
    if share == 0:
        return colour
    return colour * (1 - share) + apply_mono(params, tint_by_light(labs, weight), rgb) * share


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
            "cross": tone.T @ target / looks}
