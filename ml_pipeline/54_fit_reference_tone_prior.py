"""무보정 사진 폴더에서 참조 톤 추정에 쓰는 통계를 구해 Dart 상수와 검증용 자료로 저장한다.

사진 자체는 저장하지 않는다. 남는 것은 특징 55개의 평균과 분산, 톤 값과의 관계, 무보정 사진들에
흔한 색과 그 넓이뿐이다. 알려진 카메라 톤은 앱에 들어 있는 후지필름 필터 표에서 구한다. 표는 RAW에
입히도록 만들어진 것이라, 표준 톤(프로비아)과 견주어 완성된 사진끼리의 차이로 바꾼다.

    python ml_pipeline/54_fit_reference_tone_prior.py --photos <무보정 사진 폴더> [<폴더> ...]
"""

from __future__ import annotations

import argparse
import base64
import io
import json
import textwrap
from pathlib import Path

import numpy as np
from PIL import Image, ImageCms, ImageOps
from scipy.spatial import cKDTree

import reference_tone as tone
from lut_axis_contract import load_float16_lut

ROOT = Path(__file__).resolve().parent.parent
# 순서가 곧 번호다. 앱의 CameraLook과 같아야 하고, 0번은 표준(프로비아)이다. 이터나, 클래식 네거,
# 노스탤직 네거는 표의 사용 조건을 확인할 때까지 넣지 않는다.
CAMERA_LOOKS = ("velvia", "astia", "classic_chrome", "pro_neg_std", "pro_neg_hi", "acros", "acros_ye",
                "acros_r", "acros_g", "mono", "mono_ye", "mono_r", "mono_g", "sepia")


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


def shot_with(rgb: np.ndarray, table: np.ndarray, standard: np.ndarray) -> np.ndarray:
    """표준으로 찍은 사진의 색을 이 톤으로 찍었을 때의 색으로 바꾼다. 두 표는 같은 RAW에서 출발한다."""
    distance, near = cKDTree(standard.reshape(-1, 3)).query(rgb, k=12)
    weight = 1 / (distance + 1e-4) ** 2
    weight /= weight.sum(1, keepdims=True)
    return np.clip((table.reshape(-1, 3)[near] * weight[..., None]).sum(1), 0, 1)


def camera_fields() -> np.ndarray:
    load_table = lambda name: load_float16_lut(ROOT / f"assets/luts/fuji_{name}.bin", expected_dim=65)
    rgb, standard = np.clip(tone.from_oklab(tone.NODES), 0, 1), load_table("provia")
    return np.stack([(tone.to_oklab(shot_with(rgb, load_table(name), standard)) - tone.to_oklab(rgb))
                     .reshape(*tone.SHAPE, 3) for name in CAMERA_LOOKS])


def rounded(prior: dict) -> tuple[dict, float]:
    """앱에 담는 정밀도로 줄인 값과, 색 이동량 한 칸의 크기."""
    step = float(np.float32(np.abs(prior["fields"]).max() / 127))
    kept = {key: value.astype(np.float32).astype(np.float64) for key, value in prior.items() if key != "fields"}
    return {**kept, "fields": np.round(prior["fields"] / step) * step}, step


def dart_text(name: str, data: np.ndarray, note: str) -> str:
    lines = textwrap.wrap(base64.b64encode(data.tobytes()).decode(), 96)
    return f"/// {note}\nconst String {name} =\n" + "\n".join(f"    '{line}'" for line in lines) + ";\n"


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
    chrome, acros = CAMERA_LOOKS.index("classic_chrome") + 1, CAMERA_LOOKS.index("acros_r") + 1
    for name, looks, grey, records in (
            ("한 장", [1], None, [None]), ("세 장", [1, 1, 1], None, [None] * 3),
            ("한 장만 다른 다섯 장", [1, 1, 1, 1, 7], None, [None] * 5),
            ("흑백 두 장", [2, 2], "grey", [None] * 2), ("세피아 한 장", [2], "sepia", [None]),
            ("카메라 톤이 적힌 두 장", [3, 3], None, [chrome, chrome]),
            ("한 장에만 적힌 흑백 두 장", [2, 2], "grey", [acros, None]),
            ("컬러라고 적힌 누런 사진", [2], "sepia", [chrome])):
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
        read = tone.ReferenceTone(labs, prior, records=records)
        mix = tone.ToneMix(0.4, 1.7, 0.6, brightness=0.3, contrast=-0.4, warmth=0.5)
        first = np.eye(len(labs))[0]    # 빛은 첫 사진에서만, 색은 나머지에서 가져온다
        rest = (1 - first) / (len(labs) - 1) if len(labs) > 1 else first
        split = tone.ReferenceTone(labs, prior, light_weight=first, colour_weight=rest, records=records)
        lead = tone.ReferenceTone(labs, prior, lead=0, records=records)
        cases.append({
            "name": name, "width": 24, "height": 18, "records": records,
            "images": [image.reshape(-1).tolist() for image in images],
            "features": np.array([tone.features(lab) for lab in labs]).round(9).tolist(),
            "careful": read.careful.values.reshape(-1)[picked].round(9).tolist(),
            "balanced": read.balanced.values.reshape(-1)[picked].round(9).tolist(),
            "full": read.full.values.reshape(-1)[picked].round(9).tolist(),
            "weights": read.weight.round(9).tolist(), "distances": read.distance.round(9).tolist(),
            "monochrome": round(read.mono, 9),
            "output": read.look().apply(probes).round(9).tolist(),
            "toneOutput": read.look(tone.ToneMix(1.4, 1.2, 1.7, tone_only=True)).apply(probes).round(9).tolist(),
            "mixedOutput": lead.look(mix).apply(probes).round(9).tolist(),
            "splitOutput": split.look().apply(probes).round(9).tolist(),
        })
    return {"probes": probes.tolist(), "cases": cases}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--photos", type=Path, required=True, nargs="+")
    parser.add_argument("--dart", type=Path, default=ROOT / "lib/engine/reference_tone_prior_data.dart")
    parser.add_argument("--fixture", type=Path, default=ROOT / "test/fixtures/reference_tone_fixture.json")
    args = parser.parse_args()

    paths = sorted(p for folder in args.photos for p in folder.iterdir()
                   if p.suffix.lower() in {".jpg", ".jpeg", ".png"})
    if len(paths) < 10:
        parser.error("무보정 사진이 10장 이상 필요합니다.")
    prior, step = rounded(tone.fit_prior([load(p) for p in paths], camera_fields()))
    keys = ("mean", "tone", "scene", "cross", "plain", "looks", "palette")
    stats = np.concatenate([prior[key].reshape(-1) for key in keys]).astype("<f4")
    args.dart.write_text(
        "// ml_pipeline/54_fit_reference_tone_prior.py가 만든 파일이다. 직접 고치지 않는다.\n"
        f"// 무보정 사진 {len(paths)}장과 무작위 보정 300가지에서 구한 통계이며 사진 정보는 들어 있지 않다.\n\n"
        + "\n".join([
            f"const int kPlainPaletteLength = {len(prior['palette'])};\n",
            f"/// 카메라 톤의 색 이동량 한 칸의 크기.\nconst double kCameraLookStep = {step:.10g};\n",
            dart_text("kToneStatistics", stats, "float32 값들을 이어 붙인 것. 순서는 reference_tone_prior.dart에 있다."),
            dart_text("kCameraLookChangesText", np.round(prior["fields"] / step).astype(np.int8),
                      "알려진 카메라 톤마다 격자 칸의 색 이동량 (L, a, b). int8이다."),
        ]))
    args.fixture.write_text(json.dumps(fixture(prior), ensure_ascii=False, separators=(",", ":")) + "\n")
    print(f"사진 {len(paths)}장 → {args.dart.name}, {args.fixture.name}")


if __name__ == "__main__":
    main()
