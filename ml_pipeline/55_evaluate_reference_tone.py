"""참조 톤 추정을 정답이 있는 문제로 잰다.

무보정 사진에 알려진 보정을 입혀 참조로 주고, 만들어진 필터를 참조에 없던 사진에 적용해
정답 보정과의 색차(ΔE2000)를 구한다. 사진은 세 묶음으로 나눠, 참조로 쓰는 사진은 통계를
구할 때 쓰지 않는다.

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
    for group, looks in groups.items():
        for count in (1, 2, 3, 5):
            before, after = [], []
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
                    before.append(deltaE_ciede2000(rgb2lab(rgb[None]), truth).mean())
                    after.append(deltaE_ciede2000(rgb2lab(tone.build(labs, priors[fold], rgb)[None]), truth).mean())
            print(f"{group} 참조 {count}장 (n={len(after)}): 필터 없음 {np.mean(before):.2f} → 톤 추정 {np.mean(after):.2f}")


if __name__ == "__main__":
    main()
