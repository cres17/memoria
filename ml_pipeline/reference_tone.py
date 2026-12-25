"""참조 사진의 톤을 필터로 옮기는 기준 구현. 앱의 lib/engine/reference_tone.dart와 같은 계산이다.

사진 한 장의 색은 "원래 장면의 색 + 보정"이라 둘을 완전히 나눌 수 없다. 그래서 두 단계로 옮긴다.
  1. 조심스러운 추정: 장면 때문일 수 있는 차이를 빼고 남은 톤만 되짚는다. 보정이 없는 사진, 알려진
     카메라 톤, 센 보정 가운데 무엇이 이 사진들을 가장 잘 설명하는지 견주어 섞는다.
  2. 가까운 색끼리 옮기기: 1을 입힌 보통 사진의 색들을, 참조 사진에 있는 가까운 색 쪽으로 당긴다.
     밝기를 먼저 맞추고 비슷한 밝기끼리 색을 맞춘다. 참조에 비슷한 색이 없으면 그대로 둔다.
     숲 사진으로 만들어도 파란 하늘은 파랗게 남는다.
1만 하면 '톤만', 2를 조금 하면 기본 세기, 끝까지 하면 '사진 그대로'다. 결과는 Oklab의 작은 격자에
담아 이어 읽는다.
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np

MAX_SIDE = 160
LIGHT_QUANTILES = (0.002, 0.02, 0.10, 0.25, 0.50, 0.75, 0.90, 0.98, 0.998)
TINT_CENTERS = (0.25, 0.50, 0.80)
END_SHARE = 0.02         # 가장 어둡고 가장 밝은 화소를 이만큼씩 따로 본다
HUE_SECTORS = np.arange(0, 360, 45)      # 색상마다 어느 쪽으로 돌고, 얼마나 진하고 밝은지 본다
GREY_DEPTHS = (0.12, 0.35, 0.65, 0.92)   # 밝기 네 군데에서 회색에 얹힌 색을 촘촘히 본다
CURVE_KNOTS = np.array([0.0, 0.2, 0.4, 0.6, 0.8, 1.0])
TINT_KNOTS = np.array([0.2, 0.5, 0.85])
FEATURES = len(LIGHT_QUANTILES) + 2 * len(TINT_CENTERS) + 4 + 4 + 3 * len(HUE_SECTORS) + 2 * len(GREY_DEPTHS)
PARAMS = len(CURVE_KNOTS) + 2 * len(TINT_KNOTS) + 1

SCENE_WEIGHT = 1.5       # 장면 차이를 얼마나 크게 볼지
RIDGE = 0.01
KNOWN_SPREAD = 0.02      # 알려진 톤과 이만큼은 달라도 같은 톤으로 본다
COLOUR_LOOKS = 5         # 알려진 톤 가운데 앞의 다섯은 컬러고 나머지는 흑백이다
STRONG_CHANCE = 30.0     # 보정이 없을 가능성을 1로 볼 때 센 보정일 가능성
RECORD_TRUST = 1e12      # 사진 절반에 같은 카메라 톤이 적혀 있으면 그 톤일 가능성을 이만큼 곱한다
DISTANCE_SHRINK = 0.3    # 거리 계산에서 특징 간 상관을 얼마나 덜 믿을지
DISTANCE_LIMIT = 1.05    # 이보다 멀면 반영 비율을 낮춘다
LEAD_WEIGHT = 3.0        # 중심으로 고른 사진을 다른 사진의 몇 배로 볼지
GREY_FULL, GREY_NONE = 0.004, 0.008      # 거의 모든 화소의 채도가 이 아래면 흑백
SEPIA_FULL, SEPIA_NONE = 0.013, 0.016    # 같은 밝기끼리 색이 이만큼만 다르면 단색조
MONO_BINS = 32
MONO_LOW, MONO_HIGH = 0.35, 0.65         # 흑백 사진이 이만큼 섞이면 흑백 필터로 본다

CURVE_STEPS, CURVE_SMOOTH = 256, 6
SLOPE_LOW, SLOPE_HIGH = 0.3, 2.4         # 밝기 기울기의 한계

PALETTE_LIGHT, PALETTE_COLOUR = 0.05, 0.025    # 비슷한 색을 하나로 묶는 칸의 크기
PALETTE_FLOOR = 2e-4     # 넓이가 이보다 작은 색은 버린다
# 옮길 때 가깝다고 볼 폭과, 밝기 차이를 색 차이의 몇 배로 칠지. 색을 맞출 때는 밝기가 비슷한 것끼리 본다.
LIGHT_STEP = (0.08, 0.5)
COLOUR_STEP = (0.06, 1.5)
SLACK = 0.875            # 짝을 짓는 세기. 1이면 아무리 멀어도 짝을 지어 옮긴다
ROUNDS = 40
SHARES = (0.0, 0.45, 1.0)       # '톤만', 기본 세기, '사진 그대로'에서 옮기는 비율

GRID_LIGHT = np.linspace(0, 1, 11)
GRID_A = np.arange(-5, 7) * 0.05
GRID_B = np.arange(-7, 5) * 0.05
SHAPE = (len(GRID_LIGHT), len(GRID_A), len(GRID_B))
NODES = np.stack(np.meshgrid(GRID_LIGHT, GRID_A, GRID_B, indexing="ij"), -1).reshape(-1, 3)

SKIN_HUE, SKIN_TURN, VIVID_TURN = 58.0, 11.0, 32.0    # 피부색과 진한 색의 색상이 돌아가는 한계(도)
SKIN_CHROMA = (0.6, 1.5)                              # 피부색의 채도가 변하는 한계(배)
GAMUT_LOW, GAMUT_HIGH = 0.0005, 0.9995                # 선형 RGB
NEUTRAL_RANGE = 0.57     # 검정과 흰색의 휘도 차이는 이만큼 남긴다
NEUTRAL_STEP = 0.19      # 이웃한 회색 단계(1/64)의 휘도 차이는 이보다 커지지 않게 한다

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
_LUMA = np.array([0.2126, 0.7152, 0.0722])


def to_linear(rgb: np.ndarray) -> np.ndarray:
    return np.where(rgb <= 0.04045, rgb / 12.92, ((rgb + 0.055) / 1.055) ** 2.4)


def to_oklab(rgb: np.ndarray) -> np.ndarray:
    return np.cbrt(to_linear(rgb) @ _LMS.T) @ _OK.T


def from_oklab(lab: np.ndarray) -> np.ndarray:
    linear = np.clip(((lab @ _OK_INV.T) ** 3) @ _LMS_INV.T, 0, 1)
    return np.clip(np.where(linear <= 0.0031308, 12.92 * linear,
                            1.055 * np.power(linear, 1 / 2.4) - 0.055), 0, 1)


def from_oklab_in_gamut(lab: np.ndarray, source: np.ndarray) -> np.ndarray:
    """화면이 못 내는 색은 채널을 자르지 않고, 색상을 지킨 채 안쪽으로 당긴다.

    색이 옅으면 밝기를 지키며 채도만 줄이고, 진할수록 중간 회색 쪽으로 당긴다. 흰색에 색조를 얹어도
    어두워지지 않고, 밝은 노랑이 갑자기 흰색이 되지도 않는다.
    source(원래 색)가 이미 끝에 닿아 있던 만큼은 그대로 두어, 톤을 담지 않으면 색이 바뀌지 않는다.
    """
    linear_source = to_linear(source)
    floor = np.minimum(GAMUT_LOW, linear_source.min(1, keepdims=True) - 1e-5)
    ceiling = np.maximum(GAMUT_HIGH, linear_source.max(1, keepdims=True) + 1e-5)
    away = np.abs(lab[:, 0] - 0.5)
    e = 0.5 + away + 0.5 * np.hypot(lab[:, 1], lab[:, 2])
    anchor = 0.5 * (1 + np.sign(lab[:, 0] - 0.5) * (e - np.sqrt(np.maximum(e * e - 2 * away, 0))))
    grey = np.c_[anchor, np.zeros((len(lab), 2))]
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


def smoothstep(x: np.ndarray, low: float, high: float) -> np.ndarray:
    t = np.clip((x - low) / (high - low), 0, 1)
    return t * t * (3 - 2 * t)


def features(lab: np.ndarray) -> np.ndarray:
    """한 장의 톤 특징: 밝기 분위수, 밝기대별·양 끝 무채색의 치우침, 평균 색, 채도, 색상별 치우침.

    어떤 사진이든 아주 어두운 점과 아주 밝은 점은 조금씩 있고, 원래는 색이 거의 없다. 그 끝이 떠 있거나
    물들어 있으면 장면이 아니라 보정 때문일 때가 많다. 하늘, 나뭇잎, 피부처럼 흔한 것은 색상이 거의
    정해져 있어, 색상마다 조금씩 돌아간 정도도 톤을 알려 준다.
    """
    light, colour = lab[:, 0], lab[:, 1:]
    chroma = np.hypot(colour[:, 0], colour[:, 1])
    count = len(light)
    out = list(np.quantile(light, LIGHT_QUANTILES))
    neutral = np.exp(-(chroma / 0.055) ** 2)
    for center in TINT_CENTERS:
        weight = neutral * np.exp(-0.5 * ((light - center) / 0.14) ** 2)
        out += list(weight @ colour / (weight.sum() + 0.01 * count))
    low, high = np.quantile(light, [END_SHARE, 1 - END_SHARE])
    for inside in (light <= low, light >= high):
        weight = neutral * inside
        out += list(weight @ colour / (weight.sum() + 0.15 * inside.sum()))
    out += [*colour.mean(0), np.log(chroma.mean() + 0.01), np.log(np.quantile(chroma, 0.9) + 0.01)]

    hue = np.degrees(np.arctan2(colour[:, 1], colour[:, 0]))
    clear, strength = smoothstep(chroma, 0.015, 0.05), np.log(chroma / 0.08 + 0.05)
    for sector in HUE_SECTORS:
        turn = ((hue - sector + 180) % 360 - 180) / 45
        weight = np.maximum(1 - np.abs(turn), 0) * clear
        out += list(weight @ np.c_[turn, strength, light - 0.55] / (weight.sum() + 0.01 * count))
    grey = np.exp(-(chroma / 0.04) ** 2)
    for depth in GREY_DEPTHS:
        weight = grey * np.exp(-0.5 * ((light - depth) / 0.09) ** 2)
        out += list(weight @ colour / (weight.sum() + 0.01 * count))
    return np.array(out)


def ramp(value: float, full: float, none: float) -> float:
    return float(np.clip((none - value) / (none - full), 0, 1))


def monochrome(lab: np.ndarray, coloured: bool = False) -> float:
    """흑백·세피아 사진인지 0~1로 답한다.

    흐린 하늘이나 흰 실내처럼 색이 적은 컬러 사진을 흑백으로 바꾸면 안 되므로, 채도가 아예
    없거나 따뜻한 한 가지 색이 밝기에만 따라 변할 때만 단색으로 본다. 컬러로 찍었다고 적혀 있으면
    (coloured) 돌바닥처럼 누런 장면을 세피아로 보지 않는다.
    """
    light, a, b = lab.T
    chroma = np.hypot(a, b)
    grey = ramp(np.quantile(chroma, 0.95), GREY_FULL, GREY_NONE)
    strong = np.quantile(chroma, 0.9)
    spread = np.quantile(light, 0.98) - np.quantile(light, 0.02)
    if grey == 1 or coloured or b.mean() < 0.015 or not 0.025 <= strong <= 0.075 or spread < 0.4:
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


def photo_weights(feats: np.ndarray, prior: dict, lead: int | None = None) -> tuple[np.ndarray, np.ndarray]:
    """(사진별 반영 비율, 사진별 거리). lead는 사용자가 중심으로 고른 사진이다."""
    distance = scene_distances(feats, prior["scene"])
    weight = np.minimum(1.0, (DISTANCE_LIMIT / np.maximum(distance, 1e-9)) ** 2)
    if lead is not None:
        weight[lead] = LEAD_WEIGHT
    return weight / weight.sum(), distance


def ridge(cov: np.ndarray) -> np.ndarray:
    return cov + RIDGE * np.diag(np.diag(cov))


def log_density(gaps: np.ndarray, cov: np.ndarray) -> np.ndarray:
    """gaps의 줄마다, 분산이 cov인 정규분포에서 나올 가능성의 로그(상수는 뺀다)."""
    half = np.linalg.solve(np.linalg.cholesky(cov), gaps.T)
    return -0.5 * ((half ** 2).sum(0) + np.linalg.slogdet(cov)[1])


@dataclass
class CarefulTone:
    """장면 때문일 수 있는 차이를 뺀 톤: 알려진 카메라 톤의 색 이동량에 톤 값 13개를 더한 것."""

    params: np.ndarray    # 밝기 곡선 6, 색조 a 3, 색조 b 3, 채도
    known: np.ndarray     # SHAPE + (3,)
    chances: np.ndarray   # 보정 없음, 알려진 톤마다, 센 보정의 가능성. 합은 1이다

    def move(self, lab: np.ndarray) -> np.ndarray:
        moved = lab + read_grid(self.known, lab)
        light = np.clip(moved[:, 0], 0, 1)
        tint = np.stack([self.params[6:9], self.params[9:12]], 1)
        curve = tone_curve(hats(GRID_LIGHT, CURVE_KNOTS) @ self.params[:6], light)
        return np.c_[curve, moved[:, 1:] * (1 + self.params[12]) + hats(light, TINT_KNOTS) @ tint]


def estimate(feats: np.ndarray, weight: np.ndarray, prior: dict,
             records: list[int | None] | None = None) -> CarefulTone:
    """사진들의 특징을 보정이 없는 사진, 알려진 톤, 센 보정으로 설명해 보고 가능성만큼 섞는다.

    records는 파일에 적힌 톤의 번호다. 0은 표준, 1부터는 prior["looks"]의 순서고, 없으면 None이다.
    """
    effective = 1 / np.sum(weight ** 2)
    scene = SCENE_WEIGHT * prior["scene"] / effective
    average = weight @ feats
    strong, tight = ridge(prior["tone"] + scene), ridge(KNOWN_SPREAD * prior["tone"] + scene)
    gap = average - prior["mean"]
    gaps = average - prior["plain"] - np.vstack([np.zeros(FEATURES), prior["looks"]])
    chances = np.r_[log_density(gaps, tight), log_density(gap[None], strong) + np.log(STRONG_CHANCE)]
    chances[1:-1] -= np.log(max(1, len(prior["looks"])))
    for record in {record for record in records or [] if record is not None}:
        share = sum(w for w, r in zip(weight, records) if r == record)
        chances[record] += np.log(RECORD_TRUST) * min(1, 2 * share)
    chances = np.exp(chances - chances.max())
    chances /= chances.sum()
    return CarefulTone(chances[-1] * (np.linalg.solve(strong, gap) @ prior["cross"]),
                       np.tensordot(chances[1:-1], prior["fields"], 1).reshape(*SHAPE, 3), chances)


def tone_curve(change: np.ndarray, light: np.ndarray) -> np.ndarray:
    """밝기 곡선. change는 밝기 0부터 1까지 0.1 간격으로 달라지는 양이고, 변화만 부드럽게 한다."""
    grid = np.linspace(0, 1, CURVE_STEPS + 1)
    raw = np.interp(grid, GRID_LIGHT, limit_rise(GRID_LIGHT + change) - GRID_LIGHT)
    offsets = np.arange(-4 * CURVE_SMOOTH, 4 * CURVE_SMOOTH + 1)
    kernel = np.exp(-0.5 * (offsets / CURVE_SMOOTH) ** 2)
    smooth = np.convolve(np.pad(raw, 4 * CURVE_SMOOTH, mode="edge"), kernel / kernel.sum(), mode="valid")
    return np.interp(light, grid, np.clip(np.maximum.accumulate(grid + smooth), 0, 1))


def limit_rise(levels: np.ndarray) -> np.ndarray:
    """계조가 뭉개지거나 튀지 않게, 밝기 0.1마다 오르는 폭을 제한한다. 가운데 밝기는 지킨다."""
    rise = np.clip(np.diff(levels, axis=0) * 10, SLOPE_LOW, SLOPE_HIGH) / 10
    limited = np.concatenate([np.zeros_like(levels[:1]), np.cumsum(rise, 0)])
    return limited - limited[5] + levels[5]


def palette(labs: list[np.ndarray], weight: np.ndarray) -> np.ndarray:
    """사진들의 색을 비슷한 것끼리 묶는다. 한 줄은 색 (L, a, b)와 넓이다."""
    step = np.array([PALETTE_LIGHT, PALETTE_COLOUR, PALETTE_COLOUR])
    shift = np.array([0, 0.5, 0.5])    # 무채색이 칸의 한가운데에 오게 한다
    cells: dict[tuple, np.ndarray] = {}
    for lab, share in zip(labs, weight):
        keys, index = np.unique(np.floor(lab / step + shift).astype(int), axis=0, return_inverse=True)
        sums = np.stack([np.bincount(index.ravel(), column) for column in (*lab.T, np.ones(len(lab)))], 1)
        for key, total in zip(map(tuple, keys), sums * share / len(lab)):
            cells[key] = cells.get(key, 0) + total
    rows = np.array([cells[key] for key in sorted(cells)])
    rows = rows[rows[:, 3] > PALETTE_FLOOR]
    return np.c_[rows[:, :3] / rows[:, 3:], rows[:, 3] / rows[:, 3].sum()]


def nearness(x: np.ndarray, y: np.ndarray, step: tuple[float, float]) -> np.ndarray:
    width, light_scale = step
    gap = (x[:, None] - y[None]) * np.array([light_scale, 1, 1])
    return np.exp(-(gap ** 2).sum(-1) / (2 * width ** 2))


def demand(source: np.ndarray, target: np.ndarray, step: tuple[float, float]) -> np.ndarray:
    """source의 색을 target으로 옮길 때 target의 색마다 끌어당기는 힘(불균형 최적 수송).

    모든 색을 억지로 옮기지 않는다. 멀리 있는 색은 짝을 찾지 못한 채 남는다.
    """
    kernel = nearness(source[:, :3], target[:, :3], step) + 1e-30
    pull = np.ones(len(target))
    for _ in range(ROUNDS):
        push = (source[:, 3] / (kernel @ pull)) ** SLACK
        pull = (target[:, 3] / (push @ kernel)) ** SLACK
    return pull


def mover(source: np.ndarray, target: np.ndarray, step: tuple[float, float]):
    """source를 target으로 옮기는 방법을 구한다. 돌려주는 함수에 색을 넣으면 옮길 양이 나온다."""
    to_target, to_source = demand(source, target, step), demand(source, source, step)

    def pulled(points: np.ndarray, rows: np.ndarray, pull: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
        """(points가 끌려가는 자리, 끌어당기는 힘의 합)"""
        weight = nearness(points, rows[:, :3], step) * pull
        total = weight.sum(1)
        return weight @ rows[:, :3] / (total[:, None] + 1e-12), total

    def move(points: np.ndarray) -> np.ndarray:
        there, strength = pulled(points, target, to_target)
        here, crowd = pulled(points, source, to_source)
        share = np.minimum(1, strength / (crowd + 1e-12)) ** (1 - SLACK) * np.minimum(1, crowd / 0.002)
        return (there - here) * share[:, None]

    return move


def turn_limit(before: np.ndarray, after: np.ndarray) -> np.ndarray:
    """색마다 정체성을 지킨다. 피부색은 거의 돌지 않게, 진한 색은 이웃한 색까지만 돌게 한다."""
    light, chroma = before[:, 0], np.hypot(before[:, 1], before[:, 2])
    hue = np.degrees(np.arctan2(before[:, 2], before[:, 1]))
    chroma_after = np.hypot(after[:, 1], after[:, 2])
    turn = (np.degrees(np.arctan2(after[:, 2], after[:, 1])) - hue + 180) % 360 - 180
    away = np.abs((hue - SKIN_HUE + 180) % 360 - 180)
    skin = ((1 - smoothstep(away, 20, 55)) * smoothstep(chroma, 0, 0.05)
            * (1 - smoothstep(chroma, 0.15, 0.22)) * smoothstep(light, 0.2, 0.4))
    vivid = smoothstep(chroma, 0.02, 0.10)
    soft = lambda value, limit: limit * np.tanh(value / limit)
    turn = turn * (1 - vivid) + soft(turn, VIVID_TURN) * vivid
    turn = turn * (1 - skin) + soft(turn, SKIN_TURN) * skin
    ratio = np.log(np.maximum(chroma_after / np.maximum(chroma, 1e-6), 1e-3))
    ratio = np.exp(np.where(ratio > 0, soft(ratio, np.log(SKIN_CHROMA[1])), soft(ratio, -np.log(SKIN_CHROMA[0]))))
    kept = chroma_after * (1 - skin) + chroma * ratio * skin
    angle = np.radians(hue + turn)
    return np.where(chroma[:, None] < 1e-6, after,
                    np.c_[after[:, 0], kept * np.cos(angle), kept * np.sin(angle)])


@dataclass
class ToneField:
    """입힐 톤. Oklab 격자의 칸마다 밝기, 색감(a, b), 채도(a, b)가 달라지는 양이다."""

    values: np.ndarray    # SHAPE + (5,)

    @staticmethod
    def of(moved: np.ndarray) -> "ToneField":
        moved = moved.reshape(*SHAPE, 3).copy()
        nodes = NODES.reshape(*SHAPE, 3)
        moved[..., 0] = np.clip(limit_rise(moved[..., 0]), 0, 1)
        change = moved - nodes
        neutral = change[:, 5:6, 7:8, 1:]
        outward = nodes[..., 1:] / np.maximum(np.linalg.norm(nodes[..., 1:], axis=-1, keepdims=True), 1e-9)
        radial = ((change[..., 1:] - neutral) * outward).sum(-1, keepdims=True) * outward
        return ToneField(np.concatenate([change[..., :1], change[..., 1:] - radial, radial], -1))


def read_grid(values: np.ndarray, lab: np.ndarray) -> np.ndarray:
    position = np.c_[lab[:, 0] * 10, (lab[:, 1] - GRID_A[0]) / 0.05, (lab[:, 2] - GRID_B[0]) / 0.05]
    position = np.clip(position, 0, np.array(SHAPE) - 1)
    low = np.minimum(position.astype(int), np.array(SHAPE) - 2)
    part, out = position - low, 0
    for corner in range(8):
        bits = np.array([corner & 1, corner >> 1 & 1, corner >> 2 & 1])
        weight = np.prod(np.where(bits, part, 1 - part), 1, keepdims=True)
        at = low + bits
        out = out + weight * values[at[:, 0], at[:, 1], at[:, 2]]
    return out


def absorb(labs: list[np.ndarray], feats: np.ndarray, weight: np.ndarray, prior: dict,
           records: list[int | None] | None = None) -> list[ToneField]:
    """[톤만, 기본 세기, 사진 그대로]"""
    careful = estimate(feats, weight, prior, records)
    plain = np.c_[careful.move(prior["palette"][:, :3]), prior["palette"][:, 3]]
    target = palette(labs, weight)
    start = careful.move(NODES)

    # 밝기와 색을 한 번에 옮기면 노을의 밝은 주황이 중간 밝기의 푸른빛과 섞여 사라진다.
    light = mover(plain, target, LIGHT_STEP)
    lit = lambda colours: np.c_[np.clip(colours[:, 0] + light(colours[:, :3])[:, 0], 0, 1), colours[:, 1:]]
    colour = mover(lit(plain), target, COLOUR_STEP)
    move = np.c_[light(start)[:, 0], colour(lit(start))[:, 1:]]
    fields = []
    for amount in SHARES:
        after = start + amount * move
        after[:, 0] = np.clip(after[:, 0], 0, 1)
        fields.append(ToneField.of(turn_limit(NODES, after)))
    return fields


@dataclass
class ToneMix:
    """담는 정도(0은 담지 않음, 1은 기본, 2는 사진 그대로)와 직접 조절(-1~1).

    tone_only면 장면의 색을 빼고 톤만 담는다. 이때 1은 읽은 그대로, 2는 두 배로 진하게다.
    """

    light: float = 1
    colour: float = 1
    saturation: float = 1
    brightness: float = 0
    contrast: float = 0
    warmth: float = 0
    tone_only: bool = False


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


class ReferenceTone:
    """참조 사진들에서 읽은 톤. light_weight를 따로 주면 빛과 색을 서로 다른 사진에서 가져온다."""

    def __init__(self, labs: list[np.ndarray], prior: dict, lead: int | None = None,
                 light_weight: np.ndarray | None = None, colour_weight: np.ndarray | None = None,
                 records: list[int | None] | None = None):
        feats = np.array([features(lab) for lab in labs])
        self.weight, self.distance = photo_weights(feats, prior, lead)
        colour_weight = self.weight if colour_weight is None else colour_weight
        fields = self.careful, self.balanced, self.full = absorb(labs, feats, colour_weight, prior, records)
        if light_weight is not None:
            for field, other in zip(fields, absorb(labs, feats, light_weight, prior, records)):
                field.values[..., 0] = other.values[..., 0]
        coloured = [record is not None and record <= COLOUR_LOOKS for record in records or [None] * len(labs)]
        mean = float(colour_weight @ [monochrome(lab, known) for lab, known in zip(labs, coloured)])
        self.mono = float(np.clip((mean - MONO_LOW) / (MONO_HIGH - MONO_LOW), 0, 1))
        self.mono_tint = tint_by_light(labs, colour_weight)

    def look(self, mix: ToneMix = ToneMix()) -> "ToneLook":
        def level(channels: slice, amount: float) -> np.ndarray:
            if mix.tone_only:
                return self.careful.values[..., channels] * amount
            low, high = self.balanced.values[..., channels], self.full.values[..., channels]
            return low * amount if amount <= 1 else low * (2 - amount) + high * (amount - 1)

        radial = level(slice(3, 5), mix.saturation)
        if mix.tone_only:
            # 두 배로 담으면 색이 빠지는 톤이 반대 색으로 넘어간다. 무채색에서 멈춘다.
            nodes = NODES.reshape(*SHAPE, 3)[..., 1:]
            radial = np.where((radial * nodes).sum(-1, keepdims=True) < -(nodes ** 2).sum(-1, keepdims=True),
                              -nodes, radial)
        colour = level(slice(1, 3), mix.colour) + radial
        tint = mix.colour if mix.colour <= 1 else 1 + (mix.colour - 1) / 2
        look = ToneLook(np.concatenate([level(slice(0, 1), mix.light), colour], -1),
                        self.mono * min(1, mix.saturation), self.mono_tint * tint, mix)
        # 거의 한 가지 밝기뿐인 사진에서 끝까지 담으면 흑백 차이가 사라진다. 그 앞에서 멈춘다.
        for _ in range(12):
            if look.is_even():
                break
            look.change = look.change * 0.85
        return look


@dataclass
class ToneLook:
    change: np.ndarray     # SHAPE + (3,)
    mono: float
    mono_tint: np.ndarray
    mix: ToneMix

    def apply(self, rgb: np.ndarray) -> np.ndarray:
        lab = to_oklab(rgb)
        lab = lab + read_grid(self.change, lab)
        light = np.clip(lab[:, 0], 0, 1)
        centers = np.linspace(0, 1, 17)
        tint = np.c_[np.interp(light, centers, self.mono_tint[:, 0]), np.interp(light, centers, self.mono_tint[:, 1])]
        colour = lab[:, 1:] * (1 - self.mono) + tint * self.mono
        light = light + self.mix.brightness * 0.5 * light * (1 - light)
        light = light + self.mix.contrast * 1.4 * (light - 0.55) * light * (1 - light)
        warm = self.mix.warmth * (0.4 + 2.4 * light * (1 - light))
        colour = colour + warm[:, None] * np.array([0.008, 0.035])
        return from_oklab_in_gamut(np.c_[light, colour], rgb)

    def is_even(self) -> bool:
        """회색이 어두운 쪽부터 끊기지 않고 밝아지고, 검정과 흰색이 충분히 떨어져 있는지."""
        steps = np.linspace(0, 1, 65)
        luma = self.apply(np.repeat(steps[:, None], 3, 1)) @ _LUMA
        rise = np.diff(luma)
        return bool(rise.min() >= -0.0005 and rise.max() <= NEUTRAL_STEP and luma[-1] - luma[0] >= NEUTRAL_RANGE)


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


def fit_prior(photos: list[np.ndarray], fields: np.ndarray, looks: int = 300, crops: int = 2,
              seed: int = 11) -> dict:
    """무보정 사진에서 평균, 톤이 만드는 분산, 장면이 만드는 분산과 알려진 톤마다의 특징 변화를 구한다.

    fields는 표준으로 찍은 사진을 알려진 카메라 톤으로 바꾸는 색 이동량이다. (톤 수,) + SHAPE + (3,)
    """
    rng = np.random.default_rng(seed)
    pieces = []
    for photo in photos:
        height, width = photo.shape[:2]
        for index in range(crops):
            zoom = 1.0 if index == 0 else rng.uniform(0.45, 0.95)
            h, w = int(height * zoom), int(width * zoom)
            y, x = rng.integers(0, height - h + 1), rng.integers(0, width - w + 1)
            piece = photo[y:y + h, x:x + w].reshape(-1, 3)
            pieces.append(piece[rng.choice(len(piece), min(4000, len(piece)), replace=False)])
    params, feats = [], []
    for index in range(looks):
        look = random_look(90000 + index)
        params.append(fit_params(look))
        feats.append([features(to_oklab(look(piece))) for piece in pieces])
    params, feats = np.array(params), np.array(feats)
    mean, by_look = feats.mean((0, 1)), feats.mean(1)
    scene = (feats - by_look[:, None]).reshape(-1, FEATURES)
    tone, target = by_look - mean, params - params.mean(0)

    labs = [to_oklab(piece) for piece in pieces]
    plain = np.mean([features(lab) for lab in labs], 0)
    shown = [[features(to_oklab(from_oklab(lab + read_grid(field, lab)))) for lab in labs] for field in fields]
    whole = [to_oklab(photo.reshape(-1, 3)) for photo in photos]
    return {"mean": mean, "tone": tone.T @ tone / looks,
            "scene": scene.T @ scene / len(scene) * (len(pieces) / (len(pieces) - crops)),
            "cross": tone.T @ target / looks, "plain": plain, "looks": np.mean(shown, 1) - plain,
            "palette": palette(whole, np.full(len(whole), 1 / len(whole))), "fields": fields}
