"""처음 보는 카메라의 질감을 얼마나 비슷하게 옮기는지 잰다.

답을 아는 가상의 카메라(흐림, 선명 효과, 입자, 색 노이즈, 가장자리 어두워짐, JPEG)로 찍은 사진만 주고
필터를 만든다. 그 필터를 다른 깨끗한 사진에 입힌 것과, 그 사진을 같은 카메라로 찍은 것을 견준다.
시험에 쓰는 사진은 신경망이 배우지 않은 사진이다.

--noisy에 같은 장면의 노이즈 낀 사진(*_Real.JPG)과 노이즈를 평균해 지운 사진(*_mean.JPG)이 든 폴더를
주면 실제 카메라의 노이즈도 얼마나 비슷하게 옮기는지 본다(PolyU Real-World Noisy Images Dataset).

    python ml_pipeline/57_evaluate_camera_texture.py --photos <학습에 쓴 폴더> --cache <56에서 만든 파일>
        [--leave-out leica] [--noisy <폴더>]
"""

from __future__ import annotations

import argparse
import importlib
from multiprocessing import Pool
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter

import camera_texture as texture
from camera_texture import LUMA, blocks, detail, half

fit = importlib.import_module("56_fit_camera_texture")
CAMERAS, SHOTS, TRIES = 60, (1, 5), 2
NAMES = ("입자 0.5", "입자 1", "입자 2", "색 노이즈 0.5", "색 노이즈 1", "색 노이즈 2",
         "선명 0.5", "선명 1", "선명 2")


def camera(rng) -> dict:
    return {
        "blur": rng.choice([0, rng.uniform(0.4, 1.4)]),
        "sharpen": rng.choice([0, rng.uniform(0.3, 1.2)]), "reach": rng.uniform(0.7, 1.6),
        "grain": rng.choice([0.0015, np.exp(rng.uniform(np.log(0.006), np.log(0.06)))], p=[0.25, 0.75]),
        "size": rng.choice([0, rng.uniform(0.4, 1.5)]),
        "colour": rng.choice([0, rng.uniform(0.2, 1)]), "colour_size": rng.uniform(0.4, 2.2),
        "light": np.exp(rng.uniform(-0.8, 0.4, 3)), "falloff": rng.choice([0, rng.uniform(0.3, 0.7)]),
        "quality": int(rng.integers(82, 97)),
    }


def shoot(rng, c: dict, photo: np.ndarray) -> np.ndarray:
    h, w = photo.shape[:2]
    if c["blur"]:
        photo = gaussian_filter(photo, (c["blur"], c["blur"], 0))
    if c["sharpen"]:
        photo = np.clip(photo + c["sharpen"] * (photo - gaussian_filter(photo, (c["reach"], c["reach"], 0))), 0, 1)
    v, u = (np.arange(h) + 0.5) / h - 0.5, (np.arange(w) + 0.5) / w - 0.5
    photo = photo * (1 - c["falloff"] * 2 * (v[:, None] ** 2 + u[None] ** 2))[..., None]
    colour = fit.noise(rng, photo.shape, c["colour_size"])
    colour -= (colour @ LUMA)[..., None]
    light = np.interp((photo @ LUMA)[..., None], [0.1, 0.5, 0.9], c["light"])
    photo = photo + c["grain"] * light * (fit.noise(rng, (h, w), c["size"])[..., None] + c["colour"] * colour)
    return fit.as_jpeg(np.clip(photo, 0, 1), c["quality"], 0)


def describe(photo: np.ndarray, clean: np.ndarray) -> np.ndarray:
    """깨끗한 사진의 매끈한 곳과 경계에서 직접 잰 값. 신경망을 거치지 않는다."""
    grain, colour, edges = [], [], []
    for _ in range(3):
        y, before = photo @ LUMA, clean @ LUMA
        light = blocks(half(before)).mean(1)
        ok = (light > 0.04) & (light < 0.96)
        busy = (blocks(detail(before)[0]) ** 2).mean(1)
        calm = ok & (busy <= np.median(busy[ok])) if ok.any() else ok

        def level(plane):
            return np.sqrt((blocks(detail(plane)[0])[calm] ** 2).mean())

        grain.append(level(y))
        colour.append(np.sqrt((level(photo[..., 2] - y) ** 2 + level(photo[..., 0] - y) ** 2) / 2))
        a = np.concatenate([d.ravel() for d in detail(before)[1:]])
        b = np.concatenate([d.ravel() for d in detail(y)[1:]])
        strong = np.abs(a) >= np.percentile(np.abs(a), 97)
        edges.append((a[strong] * b[strong]).sum() / (a[strong] ** 2).sum())
        photo, clean = half(photo), half(clean)
    return np.array(grain + colour + edges)


_shared: dict = {}


def _start(paths, nets):
    _shared.update(photos={}, paths=paths, nets=nets, tiles=texture.grain_tiles())


def _photo(i: int) -> np.ndarray:
    if i not in _shared["photos"]:
        _shared["photos"][i] = fit.clean_photo(_shared["paths"][i])
    return _shared["photos"][i]


def trial(seed: int) -> list[tuple[dict, list[np.ndarray]]]:
    rng = np.random.default_rng(9000 + seed)
    c = camera(rng)
    order = rng.permutation(len(_shared["paths"]))
    readings = [texture.read(shoot(rng, c, _photo(i)), *_shared["nets"]) for i in order[:max(SHOTS)]]
    out = []
    for i in order[max(SHOTS):max(SHOTS) + TRIES]:
        clean = _photo(i)
        own, pixel = texture.read(clean, *_shared["nets"]), 720 / max(clean.shape[:2])
        rows = [describe(shoot(rng, c, clean), clean), describe(clean, clean)]
        for n in SHOTS:
            look = texture.CameraTexture.of(readings[:n])
            made = texture.TextureRecipe(look, own, pixel, 1.0, _shared["tiles"]).apply(clean)
            rows.append(describe(np.round(made * 255) / 255, clean))
        out.append((c, rows))
    return out


def open_plain(path: Path) -> np.ndarray:
    return np.asarray(Image.open(path).convert("RGB"), float) / 255


def read_real(task) -> tuple[texture.Reading, list[tuple[float, float]]]:
    path, nets = task
    shot, mean = open_plain(path), open_plain(mean_of(path))
    y = shot @ LUMA
    levels = [texture.Level(y, shot[..., 2] - y, shot[..., 0] - y)]
    levels += [levels[0].smaller()]
    levels += [levels[1].smaller()]
    guess = np.exp(nets[0](texture.features(*levels)))
    truth = np.exp(fit.answers(shot, mean, mean))
    return texture.read(shot, *nets), [(truth[0], guess[0]), (truth[4], guess[4])]


def mean_of(path: Path) -> Path:
    return path.with_name(path.name.replace("_Real", "_mean"))


def copy_real(task) -> list[np.ndarray]:
    """다른 장면을 찍은 사진들의 질감을 노이즈 없는 사진에 입혀, 같은 장면을 그 카메라로 찍은 사진과 견준다."""
    path, others, nets = task
    clean = open_plain(mean_of(path))
    recipe = texture.TextureRecipe(texture.CameraTexture.of(others), texture.read(clean, *nets),
                                   720 / max(clean.shape[:2]), 1.0, texture.grain_tiles())
    return [describe(image, clean) for image in (open_plain(path), clean, np.round(recipe.apply(clean) * 255) / 255)]


def test_real_cameras(folder: Path, nets, pool) -> None:
    shots = sorted(folder.glob("*_Real.JPG"))
    read = pool.map(read_real, [(p, nets) for p in shots])
    pairs = np.array([pair for _, pair in read])
    print(f"\n실제 카메라 사진 {len(shots)}장에서 한 장만 보고 잰 오차")
    for k, name in enumerate(("입자", "색 노이즈")):
        off = np.abs(np.log((pairs[:, k, 1] + 1e-3) / (pairs[:, k, 0] + 1e-3)))
        print(f"  {name}: {np.expm1(np.median(off)):.0%}")
    cameras: dict[str, list[int]] = {}
    for i, path in enumerate(shots):
        cameras.setdefault(path.name.split("_")[0], []).append(i)
    print("같은 카메라로 다른 장면을 찍은 사진 1~5장으로 만든 필터(가장 가는 입자의 세기, 255단계)")
    for name, mine in cameras.items():
        if len(mine) < 4:
            continue
        rows = np.array(pool.map(copy_real, [(shots[i], [read[j][0] for j in mine if j != i][:5], nets) for i in mine]))
        real, clean, made = np.median(rows[:, :, 0], 0) * 255
        print(f"  {name} ({len(mine)}장): 진짜 {real:.2f}, 입히기 전 {clean:.2f}, 입힌 뒤 {made:.2f}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--photos", type=Path, required=True, nargs="+")
    parser.add_argument("--leave-out")
    parser.add_argument("--cache", type=Path, required=True)
    parser.add_argument("--noisy", type=Path)
    args = parser.parse_args()
    data = dict(np.load(args.cache))
    paths = sorted(p for folder in args.photos for p in folder.rglob("*") if p.suffix.lower() in {".jpg", ".jpeg"})
    paths = [p for p in paths if not args.leave_out or args.leave_out.lower() not in p.name.lower()]
    known = np.unique(data["photo"])
    hidden = known[::5]
    with Pool() as pool:
        nets = fit.fit(data, ~np.isin(data["photo"], hidden), pool)
    unseen = np.isin(data["photo"], hidden)
    miss = np.abs(nets[0](data["x"][unseen]) - data["t"][unseen])
    doubt = np.exp(nets[1](data["x"][unseen]))
    print(f"배우지 않은 사진 {len(hidden)}장, 예 {unseen.sum()}개에서 한 장만 보고 잰 오차(중앙값)")
    for k, q, name in ((0, 0, "입자"), (4, 1, "색 노이즈"), (5, 2, "선명한 정도")):
        sure = doubt[:, q] <= np.percentile(doubt[:, q], 25)
        unsure = doubt[:, q] >= np.percentile(doubt[:, q], 75)
        print(f"  {name}: {np.expm1(np.median(miss[:, k])):.0%} "
              f"(확실하다고 한 1/4은 {np.expm1(np.median(miss[sure, k])):.0%}, "
              f"자신 없다고 한 1/4은 {np.expm1(np.median(miss[unsure, k])):.0%})")

    with Pool(initializer=_start, initargs=([paths[i] for i in hidden], nets)) as pool:
        trials = sum(pool.imap(trial, range(CAMERAS)), [])
    rows = np.array([r for _, r in trials])
    cameras = [c for c, _ in trials]
    floor = np.array([1e-3] * 6 + [0.0] * 3)
    gap = np.abs(np.log((rows[:, 1:] + floor) / (rows[:, :1] + floor)))
    print(f"\n가상 카메라 {CAMERAS}대로 찍은 정답 사진과의 차이(중앙값, 0%면 같다)")
    print("  크기는 긴 변을 720으로 볼 때의 폭. 원본 -> 참조 1장 -> 참조 5장")
    for k, name in enumerate(NAMES):
        shown = rows[:, 0, k] > 1 / 255 if k < 6 else np.ones(len(rows), bool)
        print(f"  {name} (n={shown.sum()}): " + " -> ".join(f"{np.expm1(np.median(gap[shown, j, k])):.0%}" for j in range(3)))
    clean = np.array([c["grain"] < 0.002 for c in cameras])
    added = (rows[clean, 3, 0] - rows[clean, 1, 0]) * 255
    print(f"  입자가 없는 카메라에서 잘못 더한 입자: 중앙값 {np.median(added):.2f}, 가장 큰 값 {added.max():.2f} (255단계)")

    if args.noisy:
        with Pool() as pool:
            test_real_cameras(args.noisy, nets, pool)


if __name__ == "__main__":
    main()
