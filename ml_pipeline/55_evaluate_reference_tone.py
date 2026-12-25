"""참조 톤으로 만든 필터를 두 가지로 잰다.

무보정 사진에 알려진 보정을 입혀 참조로 주고, 만들어진 필터를 참조에 없던 사진에 적용한다.
  정답과의 차이: 같은 사진에 정답 보정을 입힌 것과의 색차(ΔE2000).
  분위기의 거리: 필터를 입힌 사진들과 참조 사진들의 밝기·색 분포가 떨어진 정도.
사진은 세 묶음으로 나눠, 참조로 쓰는 사진은 통계를 구할 때 쓰지 않는다.

    python ml_pipeline/55_evaluate_reference_tone.py --photos <무보정 사진 폴더>
"""

from __future__ import annotations

import argparse
import importlib
import io
from pathlib import Path

import numpy as np
from PIL import Image
from skimage.color import deltaE_ciede2000, rgb2lab

import reference_tone as tone
from lut_axis_contract import load_float16_lut

fit = importlib.import_module("54_fit_reference_tone_prior")
ROOT = Path(__file__).resolve().parent.parent
FILM = ("fuji_provia", "fuji_velvia", "fuji_astia", "fuji_classic_chrome", "fuji_classic_neg",
        "fuji_nostalgic_neg", "fuji_pro_neg_hi", "fuji_pro_neg_std", "fuji_eterna", "leica_m8")
MONO = ("fuji_acros", "fuji_acros_ye", "fuji_mono_r", "fuji_mono_g", "fuji_sepia", "leica_m8_bw",
        "leica_chocolate_hc")


def sample_lut(lut: np.ndarray, rgb: np.ndarray) -> np.ndarray:
    """[R,G,B,3] LUT의 삼선형 보간."""
    position = np.clip(rgb, 0, 1) * (lut.shape[0] - 1)
    low = np.minimum(position.astype(int), lut.shape[0] - 2)
    part = position - low
    out = np.zeros_like(rgb)
    for corner in range(8):
        bits = np.array([corner & 1, corner >> 1 & 1, corner >> 2 & 1])
        weight = np.prod(np.where(bits, part, 1 - part), -1, keepdims=True)
        index = low + bits
        out += weight * lut[index[..., 0], index[..., 1], index[..., 2]]
    return out


def as_jpeg(image: np.ndarray) -> np.ndarray:
    buffer = io.BytesIO()
    Image.fromarray((np.clip(image, 0, 1) * 255).round().astype("uint8")).save(buffer, "JPEG", quality=90)
    return np.asarray(Image.open(buffer)).astype(np.float64) / 255


def shrink(image: np.ndarray) -> np.ndarray:
    height, width = image.shape[:2]
    scale = min(1, tone.MAX_SIDE / max(height, width))
    size = (max(1, round(width * scale)), max(1, round(height * scale)))
    small = Image.fromarray((image * 255).round().astype("uint8")).resize(size, Image.BOX)
    return np.asarray(small).astype(np.float64).reshape(-1, 3) / 255


def distribution_gap(a: np.ndarray, b: np.ndarray, directions: int = 40) -> float:
    """두 색 분포의 거리. 여러 방향으로 비춰 본 1차원 분포 차이의 평균이다."""
    axes = np.random.default_rng(0).normal(size=(directions, 3))
    axes /= np.linalg.norm(axes, axis=1, keepdims=True)
    points, scale = np.linspace(0.01, 0.99, 60), np.array([1, 2, 2])
    gaps = [np.mean((np.quantile(a * scale @ axis, points) - np.quantile(b * scale @ axis, points)) ** 2)
            for axis in axes]
    return float(np.sqrt(np.mean(gaps)))


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--photos", type=Path, required=True)
    parser.add_argument("--draws", type=int, default=2)
    args = parser.parse_args()

    paths = sorted(p for p in args.photos.iterdir() if p.suffix.lower() in {".jpg", ".jpeg", ".png"})
    photos = [fit.load(p, 768) for p in paths]
    rng = np.random.default_rng(4242)
    colours = [p.reshape(-1, 3)[rng.choice(p.shape[0] * p.shape[1], 500)] for p in photos]
    priors = [tone.fit_prior([fit.load(p) for i, p in enumerate(paths) if i % 3 != fold]) for fold in range(3)]

    def bundled(name: str):
        lut = load_float16_lut(ROOT / f"assets/luts/{name}.bin", expected_dim=65)
        return lambda rgb: sample_lut(lut, rgb)

    groups = {"필름": [bundled(n) for n in FILM], "무작위": [tone.random_look(7000 + i) for i in range(24)],
              "흑백": [bundled(n) for n in MONO]}
    levels = {"필터 없음": (0, 0, 0), "기본": (1, 1, 1), "사진 그대로": (2, 2, 2)}
    for group, looks in groups.items():
        for count in (1, 2, 3, 5):
            rows = []
            for look in looks:
                for _ in range(args.draws):
                    fold = int(rng.integers(3))
                    own = [i for i in range(len(paths)) if i % 3 == fold]
                    refs = rng.permutation(own)[:count]
                    others = rng.permutation([i for i in range(len(paths)) if i not in own])[:6]
                    rgb = np.concatenate([colours[i] for i in others])
                    labs = [tone.to_oklab(shrink(as_jpeg(look(photos[i].reshape(-1, 3)).reshape(photos[i].shape))))
                            for i in refs]
                    truth = rgb2lab(np.clip(look(rgb), 0, 1)[None])
                    mood = np.concatenate([lab[:: max(1, len(lab) // 3000)] for lab in labs])
                    row = []
                    for amounts in levels.values():
                        out = np.clip(tone.build(labs, priors[fold], rgb, amounts), 0, 1)
                        row += [deltaE_ciede2000(rgb2lab(out[None]), truth).mean(),
                                100 * distribution_gap(tone.to_oklab(out), mood)]
                    rows.append(row)
            mean = np.mean(rows, 0)
            print(f"{group} 참조 {count}장 (n={len(rows)}): " + ", ".join(
                f"{name} 정답과의 차이 {mean[2 * i]:.2f} 분위기 거리 {mean[2 * i + 1]:.1f}"
                for i, name in enumerate(levels)))


if __name__ == "__main__":
    main()
