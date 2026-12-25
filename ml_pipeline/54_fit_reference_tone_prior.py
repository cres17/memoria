"""무보정 사진 폴더에서 참조 톤 추정에 쓰는 통계를 구해 Dart 상수와 검증용 자료로 저장한다.

사진 자체는 저장하지 않는다. 남는 것은 특징 17개의 평균과 분산, 톤 값과의 관계, 무보정 사진의
평균적인 밝기와 색 분포뿐이다.

    python ml_pipeline/54_fit_reference_tone_prior.py --photos <무보정 사진 폴더>
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageOps

import reference_tone as tone

ROOT = Path(__file__).resolve().parent.parent


def load(path: Path, side: int = 320) -> np.ndarray:
    image = ImageOps.exif_transpose(Image.open(path)).convert("RGB")
    scale = side / max(image.size)
    if scale < 1:
        image = image.resize([max(1, round(v * scale)) for v in image.size], Image.BOX)
    return np.asarray(image).astype(np.float64) / 255


def dart_list(name: str, values: np.ndarray, note: str) -> str:
    numbers = [f"{v:.8g}" for v in np.asarray(values).reshape(-1)]
    numbers = [n if any(c in n for c in ".e") else f"{n}.0" for n in numbers]
    rows = [f"  {number}," for number in numbers]
    return f"/// {note}\nconst List<double> {name} = [\n" + "\n".join(rows) + "\n];\n"


def rounded(prior: dict) -> dict:
    return {k: np.array([float(f"{v:.8g}") for v in a.reshape(-1)]).reshape(a.shape) for k, a in prior.items()}


def flat(value: tone.Tone) -> list:
    return np.r_[value.curve, value.saturation, value.pull, value.tint.reshape(-1)].round(9).tolist()


def fixture(prior: dict) -> dict:
    """Dart 구현과 숫자가 같은지 확인할 작은 합성 이미지와 기대값."""
    rng = np.random.default_rng(54)
    probes = np.round(rng.random((40, 3)), 4)

    def scene(seed: int) -> np.ndarray:
        r = np.random.default_rng(seed)
        y, x = np.mgrid[0:18, 0:24] / 24.0
        base = 0.15 + 0.7 * np.clip(0.6 * y + 0.4 * x + r.normal(0, 0.12, y.shape), 0, 1)
        tint = r.normal(0, 0.10, (3, 4, 3)).repeat(6, 0).repeat(6, 1)
        return np.clip(base[..., None] + tint, 0, 1)

    cases = []
    for name, looks, grey in (("한 장", [1], None), ("세 장", [1, 1, 1], None),
                              ("한 장만 다른 다섯 장", [1, 1, 1, 1, 7], None), ("흑백 두 장", [2, 2], "grey"), ("세피아 한 장", [2], "sepia")):
        images = []
        for index, look in enumerate(looks):
            pixels = scene(100 + index).reshape(-1, 3)
            if grey:
                pixels = np.repeat(pixels.mean(1, keepdims=True), 3, 1)
            graded = tone.random_look(500 + look)(pixels)
            if grey:
                graded = np.repeat(graded.mean(1, keepdims=True), 3, 1) * np.array([1, 0.94, 0.84] if grey == "sepia" else [1, 1, 1])
            if look == 7:  # 나머지와 확연히 다른 사진
                graded = graded * np.array([0.35, 0.5, 0.95])
            images.append(np.round(graded * 255).astype(int))
        labs = [tone.to_oklab(image / 255) for image in images]
        feats = np.array([tone.features(lab) for lab in labs])
        weight, distance = tone.photo_weights(feats, prior)
        balanced, full, _ = tone.absorb(labs, prior)
        cases.append({
            "name": name, "width": 24, "height": 18,
            "images": [image.reshape(-1).tolist() for image in images],
            "features": feats.round(9).tolist(), "balanced": flat(balanced), "full": flat(full),
            "weights": weight.round(9).tolist(), "distances": distance.round(9).tolist(),
            "monochrome": round(tone.mono_share(labs, weight), 9),
            "output": tone.build(labs, prior, probes).round(9).tolist(),
            "mixedOutput": tone.build(labs, prior, probes, (0.4, 1.7, 0.6), lead=0).round(9).tolist(),
        })
    return {"probes": probes.tolist(), "cases": cases}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--photos", type=Path, required=True)
    parser.add_argument("--dart", type=Path, default=ROOT / "lib/engine/reference_tone_prior.dart")
    parser.add_argument("--fixture", type=Path, default=ROOT / "test/fixtures/reference_tone_fixture.json")
    args = parser.parse_args()

    paths = sorted(p for p in args.photos.iterdir() if p.suffix.lower() in {".jpg", ".jpeg", ".png"})
    if len(paths) < 10:
        parser.error("무보정 사진이 10장 이상 필요합니다.")
    prior = rounded(tone.fit_prior([load(p) for p in paths]))
    args.dart.write_text(
        "// ml_pipeline/54_fit_reference_tone_prior.py가 만든 파일이다. 직접 고치지 않는다.\n"
        f"// 무보정 사진 {len(paths)}장과 무작위 보정 300가지에서 구한 통계이며 사진 정보는 들어 있지 않다.\n\n"
        + "\n".join([
            dart_list("kToneFeatureMean", prior["mean"], "무보정 사진의 특징 평균 (17)."),
            dart_list("kToneLookCovariance", prior["tone"], "보정이 특징에 만드는 분산 (17x17)."),
            dart_list("kToneSceneCovariance", prior["scene"], "장면 차이가 특징에 만드는 분산 (17x17)."),
            dart_list("kToneCrossCovariance", prior["cross"], "특징과 톤 값의 공분산 (17x13)."),
            dart_list("kPlainToneFeatures", prior["plain"], "무보정 사진의 밝기 분위수 7개와 무채색의 치우침 (3x2)."),
            dart_list("kPlainBandColors", prior["band"], "무보정 사진의 밝기대별 평균 색 (3x2)."),
            dart_list("kPlainSpread", prior["spread"], "무보정 사진에서 색이 퍼진 모양: aa, ab, bb."),
        ]))
    args.fixture.write_text(json.dumps(fixture(prior), ensure_ascii=False, separators=(",", ":")) + "\n")
    print(f"사진 {len(paths)}장 → {args.dart.name}, {args.fixture.name}")


if __name__ == "__main__":
    main()
