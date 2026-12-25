"""무보정 사진 폴더에서 참조 톤 추정에 쓰는 통계를 구해 Dart 상수와 검증용 자료로 저장한다.

사진 자체는 저장하지 않는다. 남는 것은 특징 23개의 평균과 분산, 톤 값과의 관계, 무보정 사진들에
흔한 색과 그 넓이뿐이다.

    python ml_pipeline/54_fit_reference_tone_prior.py --photos <무보정 사진 폴더> [<폴더> ...]
"""

from __future__ import annotations

import argparse
import io
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageCms, ImageOps

import reference_tone as tone

ROOT = Path(__file__).resolve().parent.parent


def open_srgb(path: Path) -> Image.Image:
    """회전 정보와 색 프로필을 반영해 sRGB로 연다. 프로필을 무시하면 P3 사진의 색이 바랜다."""
    image = Image.open(path)
    profile = image.info.get("icc_profile")
    image = ImageOps.exif_transpose(image).convert("RGB")
    if not profile:
        return image
    source = ImageCms.ImageCmsProfile(io.BytesIO(profile))
    return ImageCms.profileToProfile(image, source, ImageCms.createProfile("sRGB"),
                                     renderingIntent=ImageCms.Intent.RELATIVE_COLORIMETRIC)


def load(path: Path, side: int = 320) -> np.ndarray:
    image = open_srgb(path)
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
    prior = {**prior, "palette": prior["palette"].round(6)}
    return {k: np.array([float(f"{v:.8g}") for v in a.reshape(-1)]).reshape(a.shape) for k, a in prior.items()}


def fixture(prior: dict) -> dict:
    """Dart 구현과 숫자가 같은지 확인할 작은 합성 이미지와 기대값."""
    rng = np.random.default_rng(54)
    probes = np.round(rng.random((40, 3)), 4)
    picked = slice(None, None, 37)    # 격자 값은 많아서 일부만 비교한다

    def scene(seed: int) -> np.ndarray:
        r = np.random.default_rng(seed)
        y, x = np.mgrid[0:18, 0:24] / 24.0
        base = 0.15 + 0.7 * np.clip(0.6 * y + 0.4 * x + r.normal(0, 0.12, y.shape), 0, 1)
        tint = r.normal(0, 0.10, (3, 4, 3)).repeat(6, 0).repeat(6, 1)
        return np.clip(base[..., None] + tint, 0, 1)

    cases = []
    for name, looks, grey in (("한 장", [1], None), ("세 장", [1, 1, 1], None),
                              ("한 장만 다른 다섯 장", [1, 1, 1, 1, 7], None),
                              ("흑백 두 장", [2, 2], "grey"), ("세피아 한 장", [2], "sepia")):
        images = []
        for index, look in enumerate(looks):
            pixels = scene(100 + index).reshape(-1, 3)
            if grey:
                pixels = np.repeat(pixels.mean(1, keepdims=True), 3, 1)
            graded = tone.random_look(500 + look)(pixels)
            if grey:
                tint = np.array([1, 0.94, 0.84] if grey == "sepia" else [1, 1, 1])
                graded = np.repeat(graded.mean(1, keepdims=True), 3, 1) * tint
            if look == 7:  # 나머지와 확연히 다른 사진
                graded = graded * np.array([0.35, 0.5, 0.95])
            images.append(np.round(graded * 255).astype(int))
        labs = [tone.to_oklab(image / 255) for image in images]
        read = tone.ReferenceTone(labs, prior)
        mix = tone.ToneMix(0.4, 1.7, 0.6, brightness=0.3, contrast=-0.4, warmth=0.5)
        first = np.eye(len(labs))[0]    # 빛은 첫 사진에서만, 색은 나머지에서 가져온다
        rest = (1 - first) / (len(labs) - 1) if len(labs) > 1 else first
        split = tone.ReferenceTone(labs, prior, light_weight=first, colour_weight=rest)
        cases.append({
            "name": name, "width": 24, "height": 18,
            "images": [image.reshape(-1).tolist() for image in images],
            "features": np.array([tone.features(lab) for lab in labs]).round(9).tolist(),
            "balanced": read.balanced.values.reshape(-1)[picked].round(9).tolist(),
            "full": read.full.values.reshape(-1)[picked].round(9).tolist(),
            "weights": read.weight.round(9).tolist(), "distances": read.distance.round(9).tolist(),
            "monochrome": round(read.mono, 9),
            "output": read.look().apply(probes).round(9).tolist(),
            "mixedOutput": tone.ReferenceTone(labs, prior, lead=0).look(mix).apply(probes).round(9).tolist(),
            "splitOutput": split.look().apply(probes).round(9).tolist(),
        })
    return {"probes": probes.tolist(), "cases": cases}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--photos", type=Path, required=True, nargs="+")
    parser.add_argument("--dart", type=Path, default=ROOT / "lib/engine/reference_tone_prior.dart")
    parser.add_argument("--fixture", type=Path, default=ROOT / "test/fixtures/reference_tone_fixture.json")
    args = parser.parse_args()

    paths = sorted(p for folder in args.photos for p in folder.iterdir()
                   if p.suffix.lower() in {".jpg", ".jpeg", ".png"})
    if len(paths) < 10:
        parser.error("무보정 사진이 10장 이상 필요합니다.")
    prior = rounded(tone.fit_prior([load(p) for p in paths]))
    count = tone.FEATURES
    args.dart.write_text(
        "// ml_pipeline/54_fit_reference_tone_prior.py가 만든 파일이다. 직접 고치지 않는다.\n"
        f"// 무보정 사진 {len(paths)}장과 무작위 보정 300가지에서 구한 통계이며 사진 정보는 들어 있지 않다.\n\n"
        + "\n".join([
            dart_list("kToneFeatureMean", prior["mean"], f"무보정 사진의 특징 평균 ({count})."),
            dart_list("kToneLookCovariance", prior["tone"], f"보정이 특징에 만드는 분산 ({count}x{count})."),
            dart_list("kToneSceneCovariance", prior["scene"], f"장면 차이가 특징에 만드는 분산 ({count}x{count})."),
            dart_list("kToneCrossCovariance", prior["cross"], f"특징과 톤 값의 공분산 ({count}x{tone.PARAMS})."),
            dart_list("kPlainPalette", prior["palette"], "무보정 사진들에 흔한 색 (L, a, b)와 넓이."),
        ]))
    args.fixture.write_text(json.dumps(fixture(prior), ensure_ascii=False, separators=(",", ":")) + "\n")
    print(f"사진 {len(paths)}장 → {args.dart.name}, {args.fixture.name}")


if __name__ == "__main__":
    main()
