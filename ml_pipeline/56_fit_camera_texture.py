"""질감을 재는 작은 신경망을 학습해 앱이 읽는 파일로 쓴다.

깨끗한 사진에 흐림, 선명 효과, 입자, 색 노이즈, JPEG 압축을 아는 만큼 입히고, 그 사진만 보고 값을
맞히게 한다. 깨끗한 사진은 카메라 원본을 3분의 1 아래로 줄여 원래 노이즈를 없앤 것이다. 벽이나 나뭇잎만
찍힌 사진도 배우도록 일부만 잘라 쓴 것을 섞는다.

    python ml_pipeline/56_fit_camera_texture.py --photos <긴 변 2900 이상인 카메라 원본 폴더> [<폴더> ...]
        [--leave-out leica] [--cache <계산한 특징을 둘 파일>]
"""

from __future__ import annotations

import argparse
import base64
import io
import json
from multiprocessing import Pool
from pathlib import Path

import numpy as np
from PIL import Image, ImageOps
from scipy.ndimage import gaussian_filter

import camera_texture as texture
from camera_texture import LUMA, blocks, detail, half

ROOT = Path(__file__).resolve().parent.parent
HIDDEN, DOUBT_HIDDEN, FALLOFF_HIDDEN = (32, 16), (16,), (12,)
COPIES = 3


def clean_photo(path: Path) -> np.ndarray | None:
    """쓰기에 작거나 거의 한 색이거나 깨진 사진이면 None이다."""
    try:
        image = Image.open(path)
        longest = max(image.size)
        if longest < 2900:
            return None
        image = ImageOps.exif_transpose(image).convert("RGB")
    except OSError:
        return None
    scale = min(1440, longest // 3) / longest
    image = image.resize((round(image.width * scale), round(image.height * scale)), Image.BOX)
    pixels = np.asarray(image, float) / 255
    return pixels if min(image.size) >= 400 and pixels.std() >= 0.06 else None


def resize(pixels: np.ndarray, scale: float) -> np.ndarray:
    size = (int(pixels.shape[1] * scale), int(pixels.shape[0] * scale))
    return np.clip(np.stack([np.asarray(Image.fromarray(pixels[..., k].astype(np.float32)).resize(size, Image.BOX))
                             for k in range(3)], -1).astype(float), 0, 1)


def as_jpeg(pixels: np.ndarray, quality: int, subsampling: int) -> np.ndarray:
    data = io.BytesIO()
    Image.fromarray((np.clip(pixels, 0, 1) * 255 + 0.5).astype(np.uint8)).save(
        data, "JPEG", quality=quality, subsampling=subsampling)
    return np.asarray(Image.open(data).convert("RGB"), float) / 255


def noise(rng, shape: tuple[int, ...], size: float) -> np.ndarray:
    n = rng.standard_normal(shape)
    if size > 0.25:
        n = gaussian_filter(n, (size, size) + (0,) * (len(shape) - 2))
        n /= n.std()
    return n


def shoot(rng, photo: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """아무 카메라로 찍은 것처럼 만든 사진, 노이즈만 없는 사진, 흐림과 선명 효과도 없는 사진."""
    h, w = photo.shape[:2]
    if rng.random() < 0.65:
        s = rng.uniform(0.4, 0.85)
        top, left = int(rng.uniform(0, 1 - s) * h), int(rng.uniform(0, 1 - s) * w)
        photo = photo[top:top + int(s * h), left:left + int(s * w)]
    if rng.random() < 0.5 and min(photo.shape[:2]) > 600:
        photo = resize(photo, rng.uniform(0.5, 1))
    h, w = photo.shape[:2]
    photo = np.clip(photo, 0, 1) ** rng.uniform(0.75, 1.3)
    if rng.random() < 0.25:                                                   # 바랜 필름
        black = rng.uniform(0, 0.12)
        photo = black + photo * (1 - black - rng.uniform(0, 0.1))
    if rng.random() < 0.12:
        photo = np.repeat((photo @ LUMA)[..., None], 3, 2)
    base = photo
    if rng.random() < 0.5:
        photo = gaussian_filter(photo, (rng.uniform(0.2, 1.8),) * 2 + (0,))
    if rng.random() < 0.35:
        soft = gaussian_filter(photo, (rng.uniform(0.6, 2),) * 2 + (0,))
        photo = np.clip(photo + rng.uniform(0.2, 1.5) * (photo - soft), 0, 1)
    chance = rng.random()
    strength = 0.0 if chance < 0.1 else np.exp(rng.uniform(*np.log((0.0008, 0.006) if chance < 0.32 else (0.002, 0.09))))
    grain = noise(rng, (h, w), rng.choice([0, rng.uniform(0.3, 1.6)]))
    if rng.random() < 0.45:                                                   # 얼룩
        grain = grain + rng.uniform(0.1, 0.9) * noise(rng, (h, w), rng.uniform(1.2, 5))
        grain /= grain.std()
    colour = noise(rng, (h, w, 3), rng.choice([0, rng.uniform(0.3, 3)]))
    if rng.random() < 0.45:
        colour = colour + rng.uniform(0.2, 1.2) * noise(rng, (h, w, 3), rng.uniform(1.5, 6))
        colour /= colour.std()
    colour -= (colour @ LUMA)[..., None]
    light = (photo @ LUMA)[..., None]
    by_light = np.interp(light, [0.1, 0.5, 0.9], np.exp(rng.uniform(-1, 0.45, 3)))
    shot = np.clip(photo + strength * by_light * (grain[..., None] + rng.choice([0, rng.uniform(0, 1.3)]) * colour), 0, 1)
    if rng.random() < 0.2:
        shot, photo, base = half(shot), half(photo), half(base)
    if rng.random() < 0.8:
        shot = as_jpeg(shot, int(rng.integers(68, 97)), int(rng.choice([0, 2])))
    else:
        shot = np.round(shot * 255) / 255
    return shot, photo, base


def answers(shot: np.ndarray, clean: np.ndarray, base: np.ndarray) -> np.ndarray:
    """그 사진의 정답. 노이즈는 매끈한 절반에서, 선명한 정도는 가장 뚜렷한 경계 3%에서 잰다."""
    left, y = shot - clean, clean @ LUMA
    light = blocks(half(y)).mean(1)
    ok = (light > texture.SHADOW[0]) & (light < texture.LIGHT[1])
    if ok.sum() < 40:
        ok[:] = True
    busy = (blocks(detail(y)[0]) ** 2).mean(1)
    calm = ok & (busy <= np.median(busy[ok]))

    def level(plane: np.ndarray, where: np.ndarray) -> float:
        return float(np.sqrt((blocks(detail(plane)[0])[where] ** 2).mean()))

    grain = level(left @ LUMA, calm)
    by_light = []
    for low, high in (texture.SHADOW, texture.MIDDLE, texture.LIGHT):
        here = calm & (light >= low) & (light < high)
        by_light.append(np.clip(level(left @ LUMA, here) / grain, 0.1, 6)
                        if here.sum() >= 25 and grain >= 0.0025 else np.nan)
    luma = left @ LUMA
    colour = np.sqrt((level(left[..., 2] - luma, calm) ** 2 + level(left[..., 0] - luma, calm) ** 2) / 2)
    before = np.concatenate([d.ravel() for d in detail(base @ LUMA)[1:]])
    after = np.concatenate([d.ravel() for d in detail(y)[1:]])
    edge = np.abs(before) >= np.percentile(np.abs(before), 97)
    kept = (before[edge] * after[edge]).sum() / (before[edge] ** 2).sum()
    return np.log([grain + texture.OFFSET, *by_light, colour + texture.OFFSET, np.clip(kept, 0.03, 3)])


def darken(rng, photo: np.ndarray) -> tuple[np.ndarray, float]:
    h, w = photo.shape[:2]
    if rng.random() < 0.67:
        s = rng.uniform(0.6, 0.95)
        top, left = int(rng.uniform(0, 1 - s) * h), int(rng.uniform(0, 1 - s) * w)
        photo = photo[top:top + int(s * h), left:left + int(s * w)]
    if rng.random() < 0.5:
        photo = photo[:, ::-1]
    h, w = photo.shape[:2]
    amount = 0.0 if rng.random() < 0.3 else rng.uniform(0, 0.8)
    v, u = (np.arange(h) + 0.5) / h - 0.5, (np.arange(w) + 0.5) / w - 0.5
    shade = 1 - amount * 2 * (v[:, None] ** 2 + u[None] ** 2)
    return photo ** rng.uniform(0.8, 1.25) * shade[..., None], amount


def examples(task: tuple[int, Path, int]) -> list[tuple]:
    index, path, count = task
    photo = clean_photo(path)
    if photo is None:
        return []
    out = []
    for k in range(count):
        rng = np.random.default_rng(index * 1000 + k)
        shot, clean, base = shoot(rng, photo)
        chain = [texture.Level(y := shot @ LUMA, shot[..., 2] - y, shot[..., 0] - y)]
        chain += [chain[0].smaller()]
        chain += [chain[1].smaller()]
        dark, amount = darken(rng, photo)
        out.append((index, texture.features(*chain), answers(shot, clean, base), texture.falloff_features(dark), amount))
    return out


def learn(x: np.ndarray, t: np.ndarray, hidden: tuple[int, ...], rounds: int) -> texture.Net:
    """빈 정답(nan)은 세지 않는다. 한두 장이 답을 끌고 가지 않도록 큰 오차는 한 걸음만큼만 본다."""
    mean, scale = x.mean(0), x.std(0) + 1e-3
    known = np.isfinite(t)
    filled = np.nan_to_num(t)
    middle = filled.sum(0) / known.sum(0)
    width = np.sqrt((known * (filled - middle) ** 2).sum(0) / known.sum(0))
    x, goal = np.clip((x - mean) / scale, -4, 4), (filled - middle) / width
    nets = []
    for seed in range(COPIES):
        rng = np.random.default_rng(seed)
        sizes = (x.shape[1],) + hidden + (t.shape[1],)
        p = [rng.standard_normal((a, b)) / np.sqrt(a) for a, b in zip(sizes, sizes[1:])]
        p += [np.zeros(b) for b in sizes[1:]]
        depth, m, v, step = len(sizes) - 1, [0 * q for q in p], [0 * q for q in p], 0
        for turn in range(rounds):
            order = rng.permutation(len(x))
            rate = 1.5e-3 * (1 + np.cos(np.pi * turn / rounds)) + 1e-5
            for start in range(0, len(x), 64):
                j = order[start:start + 64]
                seen = [x[j] + rng.standard_normal((len(j), x.shape[1])) * 0.08]
                for k in range(depth):
                    out = seen[-1] @ p[k] + p[depth + k]
                    seen.append(np.tanh(out) if k < depth - 1 else out)
                back = known[j] * np.clip(seen[-1] - goal[j], -1, 1) / len(j)
                grads = [None] * (2 * depth)
                for k in range(depth - 1, -1, -1):
                    grads[k], grads[depth + k] = seen[k].T @ back + 2e-3 * p[k], back.sum(0)
                    if k:
                        back = (back @ p[k].T) * (1 - seen[k] ** 2)
                step += 1
                for q in range(2 * depth):
                    m[q] = 0.9 * m[q] + 0.1 * grads[q]
                    v[q] = 0.999 * v[q] + 0.001 * grads[q] ** 2
                    p[q] -= rate * (m[q] / (1 - 0.9 ** step)) / (np.sqrt(v[q] / (1 - 0.999 ** step)) + 1e-8)
        layers = [(p[k], p[depth + k]) for k in range(depth)]
        layers[-1] = (layers[-1][0] * width, layers[-1][1] * width + middle)
        nets.append(layers)
    return texture.Net(mean, scale, nets)


def _learn(task: tuple) -> texture.Net:
    return learn(*task)


def fit(data: dict[str, np.ndarray], keep: np.ndarray, pool) -> tuple[texture.Net, texture.Net, texture.Net]:
    """[keep]인 예만 배운다. 얼마나 틀릴지는, 그 사진을 배우지 않은 신경망의 오차로 배운다."""
    x, t, photo = data["x"][keep], data["t"][keep], data["photo"][keep]
    fold = np.unique(photo, return_inverse=True)[1] % 5
    jobs = [(x[fold != k], t[fold != k], HIDDEN, 100) for k in range(5)] + [(x, t, HIDDEN, 100)]
    jobs.append((data["dark_x"][keep], data["dark"][keep, None], FALLOFF_HIDDEN, 60))
    *parts, main, falloff = pool.map(_learn, jobs, chunksize=1)
    miss = np.zeros_like(t)
    for k in range(5):
        miss[fold == k] = np.abs(parts[k](x[fold == k]) - t[fold == k])
    doubt = learn(x, np.log(miss[:, [0, 4, 5]] + 0.03), DOUBT_HIDDEN, 60)
    return main, doubt, falloff


def gather(folders: list[Path], skip: str | None, count: int, cache: Path | None, pool) -> dict[str, np.ndarray]:
    paths = sorted(p for folder in folders for p in folder.rglob("*") if p.suffix.lower() in {".jpg", ".jpeg"})
    paths = [p for p in paths if not skip or skip.lower() not in p.name.lower()]
    if cache and cache.exists():
        return dict(np.load(cache))
    rows = sum(pool.imap(examples, [(i, p, count) for i, p in enumerate(paths)]), [])
    data = {name: np.array([row[k] for row in rows])
            for k, name in enumerate(("photo", "x", "t", "dark_x", "dark"))}
    if cache:
        np.savez(cache, **data)
    return data


def flat(net: texture.Net) -> np.ndarray:
    parts = [net.mean, net.scale]
    for layers in net.layers:
        for weight, bias in layers:
            parts += [weight.ravel(), bias]
    return np.concatenate(parts)


def rounded(net: texture.Net) -> texture.Net:
    """앱에 담기는 정밀도(float32)로 바꾼 신경망."""
    def r(a):
        return a.astype(np.float32).astype(float)
    return texture.Net(r(net.mean), r(net.scale), [[(r(w), r(b)) for w, b in layers] for layers in net.layers])


def test_photos() -> list[np.ndarray]:
    """저장소에 사진을 넣지 않고도 앱과 견줄 수 있게 식으로 그린 그림."""
    random = texture.Xorshift(7)
    out = []
    for h, w, grain, cell in ((300, 400, 0.03, 1), (560, 420, 0.008, 1), (720, 1000, 0.05, 2)):
        y, x = np.mgrid[:h, :w]
        board = ((x // 37 + y // 29) % 2) * 0.35
        photo = np.stack([0.2 + board + 0.3 * x / w, 0.25 + board * 0.8 + 0.2 * y / h, 0.5 - board * 0.5 + 0.1 * x / w], -1)
        n = np.array([random.next() + random.next() - 1 for _ in range((h // cell + 1) * (w // cell + 1))])
        n = n.reshape(h // cell + 1, w // cell + 1)[y // cell, x // cell]
        out.append(np.round(np.clip(photo + grain * n[..., None], 0, 1) * 255).astype(int))
    return out


def fixture(nets: tuple[texture.Net, texture.Net, texture.Net]) -> dict:
    tiles = texture.grain_tiles()
    images = test_photos()
    readings = [texture.read(image / 255, *nets) for image in images]
    look = texture.CameraTexture.of(readings)
    thumb = images[0] / 255
    cases = []
    for image, reading in zip(images, readings):
        sizes, found, calm = texture.levels(image / 255)
        cases.append({"height": image.shape[0], "width": image.shape[1], "sizes": sizes,
                      "features": [f.round(7).tolist() for f in found],
                      "calm": np.round(calm, 7).tolist(), "grainShare": round(reading.grain_share, 7),
                      "falloffFeatures": texture.falloff_features(image / 255).round(7).tolist(),
                      "values": np.nan_to_num(reading.values, nan=-1).round(7).tolist(),
                      "doubts": np.nan_to_num(reading.doubts, nan=-1).round(7).tolist(),
                      "falloff": round(reading.falloff, 7)})
    rough = texture.CameraTexture(np.array([0.03, 0.03, 0.025, 0.012]), np.array([[1.2, 1, 0.7]] * 4),
                                  np.array([0.008, 0.01, 0.012, 0.01]), np.array([0.6, 0.7, 0.8, 1.0]), 0.3)
    recipe = texture.TextureRecipe(rough, readings[0], 720 / max(thumb.shape[:2]), 1.0, tiles)
    made = np.round(recipe.apply(thumb) * 255).astype(int)
    at = np.arange(0, made.shape[0] * made.shape[1], 997)
    return {
        "cases": cases,
        "blend": {"grain": look.grain.round(7).tolist(), "byLight": look.by_light.round(7).tolist(),
                  "colour": look.colour.round(7).tolist(), "edge": np.nan_to_num(look.edge, nan=-1).round(7).tolist(),
                  "falloff": round(look.falloff, 7)},
        "tile": tiles[1][2].reshape(-1)[:40].round(7).tolist(),
        "recipe": {"bands": recipe.bands.round(7).tolist(), "grain": recipe.grain.round(7).tolist(),
                   "colour": recipe.colour.round(7).tolist()},
        "pixels": {"at": at.tolist(), "rgb": made.reshape(-1, 3)[at].tolist()},
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--photos", type=Path, required=True, nargs="+")
    parser.add_argument("--leave-out", help="파일 이름에 이 글자가 있는 사진은 배우지 않는다")
    parser.add_argument("--count", type=int, default=60, help="사진 한 장으로 만들 예의 수")
    parser.add_argument("--cache", type=Path)
    parser.add_argument("--dart", type=Path, default=ROOT / "lib/engine/texture_net_data.dart")
    parser.add_argument("--fixture", type=Path, default=ROOT / "test/fixtures/camera_texture_fixture.json")
    args = parser.parse_args()
    with Pool() as pool:
        data = gather(args.photos, args.leave_out, args.count, args.cache, pool)
        nets = tuple(rounded(net) for net in fit(data, np.ones(len(data["x"]), bool), pool))
    photos = len(np.unique(data["photo"]))
    if photos < 50:
        parser.error("긴 변이 2900 이상인 사진이 50장 이상 필요합니다.")
    text = base64.b64encode(np.concatenate([flat(net) for net in nets]).astype("<f4").tobytes()).decode()
    lines = "\n".join(f"    '{text[i:i + 100]}'" for i in range(0, len(text), 100))
    args.dart.write_text(
        "// ml_pipeline/56_fit_camera_texture.py가 만든 파일이다. 직접 고치지 않는다.\n"
        f"// 카메라 사진 {photos}장에 흐림과 노이즈를 입힌 예 {len(data['x'])}개로 배운 값이며 사진은 들어 있지 않다.\n\n"
        "/// float32 값들을 이어 붙인 것. 순서는 texture_net.dart에 있다.\n"
        f"const String kTextureNets =\n{lines};\n")
    args.fixture.write_text(json.dumps(fixture(nets), separators=(",", ":")) + "\n")
    print(f"사진 {photos}장, 예 {len(data['x'])}개 → {args.dart.name}, {args.fixture.name}")


if __name__ == "__main__":
    main()
