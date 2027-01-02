import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// 얼굴 보정의 세기. 모두 0이면 아무것도 하지 않는다.
class FaceRetouch {
  /// 0~1.
  final double smooth;
  final double blemish;
  final double brighten;
  final double slim;
  final double eyes;

  /// -1(차분하게)~1(생기 있게). 피부의 붉은 기를 옮긴다.
  final double glow;

  const FaceRetouch({
    this.smooth = 0,
    this.blemish = 0,
    this.brighten = 0,
    this.slim = 0,
    this.eyes = 0,
    this.glow = 0,
  });

  bool get _skin => smooth > 0 || blemish > 0 || brighten > 0 || glow != 0;
  bool get _shape => slim > 0 || eyes > 0;
  bool get isNone => !_skin && !_shape;
}

/// [faces]의 얼굴마다 피부를 다듬고 얼굴선을 옮긴 새 사진을 돌려준다.
///
/// 얼굴은 468개 점이고 좌표는 사진의 가로와 세로를 1로 본 값이다(`FaceFinder`). 피부는 얼굴
/// 너비를 [_workWidth]에 맞춰 줄인 그림에서 고칠 만큼을 구해 원본에 더한다. 그래서 사진 크기와
/// 상관없이 같은 결과가 나오고, 줄이면서 사라진 잔결은 원본 그대로 남는다.
img.Image retouchFaces(
  img.Image image,
  List<Float32List> faces,
  FaceRetouch retouch,
) {
  if (faces.isEmpty || retouch.isNone) return image;
  final out = image.numChannels == 4 && image.format == img.Format.uint8
      ? image.clone()
      : image.convert(format: img.Format.uint8, numChannels: 4);
  final pixels = out.buffer.asUint8List();
  for (final points in faces) {
    final face = _Face.of(points, out.width, out.height);
    if (face == null) continue;
    if (retouch._skin) _retouchSkin(pixels, out.width, face, retouch);
    if (retouch._shape) _reshape(pixels, out.width, face, retouch);
  }
  return out;
}

const _workWidth = 320.0;

const _oval = [
  10, 338, 297, 332, 284, 251, 389, 356, 454, 323, 361, 288, //
  397, 365, 379, 378, 400, 377, 152, 148, 176, 149, 150, 136,
  172, 58, 132, 93, 234, 127, 162, 21, 54, 103, 67, 109,
];
const _lips = [
  61, 146, 91, 181, 84, 17, 314, 405, 321, 375, //
  291, 409, 270, 269, 267, 0, 37, 39, 40, 185,
];
const _leftEye = [
  263, 249, 390, 373, 374, 380, 381, 382, //
  362, 398, 384, 385, 386, 387, 388, 466,
];
const _rightEye = [
  33, 7, 163, 144, 145, 153, 154, 155, //
  133, 173, 157, 158, 159, 160, 161, 246,
];
const _leftBrow = [276, 283, 282, 295, 285, 336, 296, 334, 293, 300];
const _rightBrow = [46, 53, 52, 65, 55, 107, 66, 105, 63, 70];
const _nostrils = [64, 98, 97, 2, 326, 327, 294, 19];
const _forehead = 10, _chin = 152, _rightCheek = 234, _leftCheek = 454;

typedef _P = ({double x, double y});

double _smoothstep(double from, double to, double value) {
  final t = ((value - from) / (to - from)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

/// 사진 안의 얼굴 하나와, 보정이 닿을 둘레.
class _Face {
  final List<_P> points;
  final double width;
  final int left, top, right, bottom;

  const _Face._(
      this.points, this.width, this.left, this.top, this.right, this.bottom);

  static _Face? of(Float32List normalized, int imageWidth, int imageHeight) {
    final points = [
      for (var i = 0; i + 1 < normalized.length; i += 2)
        (x: normalized[i] * imageWidth, y: normalized[i + 1] * imageHeight),
    ];
    if (points.length <= _leftCheek) return null;
    final oval = [for (final i in _oval) points[i]];
    final minX = oval.map((p) => p.x).reduce(math.min);
    final maxX = oval.map((p) => p.x).reduce(math.max);
    final minY = oval.map((p) => p.y).reduce(math.min);
    final maxY = oval.map((p) => p.y).reduce(math.max);
    final cheeks = math.sqrt(
        math.pow(points[_rightCheek].x - points[_leftCheek].x, 2) +
            math.pow(points[_rightCheek].y - points[_leftCheek].y, 2));
    final width = math.max(cheeks, (maxX - minX) * 0.8);
    // 이보다 작은 얼굴은 다듬어도 보이지 않고 뭉개지기만 한다.
    if (!width.isFinite || width < 24) return null;
    final left = (minX - width * 0.7).floor().clamp(0, imageWidth);
    final top = (minY - width * 0.3).floor().clamp(0, imageHeight);
    final right = (maxX + width * 0.7).ceil().clamp(0, imageWidth);
    final bottom = (maxY + width * 0.9).ceil().clamp(0, imageHeight);
    if (right - left < 16 || bottom - top < 16) return null;
    return _Face._(points, width, left, top, right, bottom);
  }
}

// ── 피부 ─────────────────────────────────────────────────────────

/// 작업 크기의 그림 한 장(0~1).
class _Plane {
  final Float32List data;
  final int width;
  final int height;

  _Plane(this.width, this.height, [Float32List? data])
      : data = data ?? Float32List(width * height);

  _Plane map(double Function(double value, int at) change) {
    final out = _Plane(width, height);
    for (var i = 0; i < data.length; i++) {
      out.data[i] = change(data[i], i);
    }
    return out;
  }

  /// 반지름 [radius]의 네모 평균. 가장자리는 끝 색이 이어진 것으로 본다.
  _Plane box(int radius) {
    if (radius < 1) return this;
    final across = _Plane(width, height), out = _Plane(width, height);
    _slide(data, across.data, height, width, width, 1, radius);
    _slide(across.data, out.data, width, height, 1, width, radius);
    return out;
  }

  static void _slide(Float32List from, Float32List to, int lines, int length,
      int line, int step, int radius) {
    final scale = 1 / (radius * 2 + 1);
    for (var n = 0; n < lines; n++) {
      final start = n * line, last = start + (length - 1) * step;
      var sum = from[start] * radius;
      for (var i = 0; i < radius; i++) {
        sum += from[start + math.min(i, length - 1) * step];
      }
      for (var i = 0; i < length; i++) {
        sum += from[i + radius < length ? start + (i + radius) * step : last];
        to[start + i * step] = sum * scale;
        sum -= from[i - radius > 0 ? start + (i - radius) * step : start];
      }
    }
  }

  /// 네모 평균을 세 번 겹친 가우시안 흐림.
  _Plane blur(double sigma) {
    if (sigma < 0.3) return this;
    if (sigma < 0.7) {
      final soft = box(1);
      return map((value, i) => (value + soft.data[i]) / 2);
    }
    final radius =
        math.max(1, ((math.sqrt(4 * sigma * sigma + 1) - 1) / 2).round());
    return box(radius).box(radius).box(radius);
  }

  double at(int x, int y) =>
      data[y.clamp(0, height - 1) * width + x.clamp(0, width - 1)];
}

void _retouchSkin(
    Uint8List pixels, int stride, _Face face, FaceRetouch retouch) {
  final fullWidth = face.right - face.left;
  final fullHeight = face.bottom - face.top;
  final scale = math.min(1.0, _workWidth / face.width);
  final w = math.max(8, (fullWidth * scale).round());
  final h = math.max(8, (fullHeight * scale).round());
  final photo = _shrink(pixels, stride, face, w, h);
  final points = [
    for (final p in face.points)
      (
        x: (p.x - face.left) * w / fullWidth,
        y: (p.y - face.top) * h / fullHeight
      ),
  ];
  final size = face.width * scale;
  final skin = _SkinMap.of(photo, points, size);

  var work = photo;
  _Plane? spots;
  if (retouch.blemish > 0) {
    final found = _spots(photo, skin.spots, size)
        .map((value, _) => value * math.min(1, retouch.blemish * 1.25));
    spots = found;
    work = _fillSpots(photo, found, skin.spots, size);
  }
  if (retouch.smooth > 0) {
    work = _smoothSkin(work, skin.face, size, retouch.smooth);
  }
  if (retouch.brighten > 0 || retouch.glow != 0) {
    final red = retouch.glow * 0.06;
    final shift = [red, -red * 0.15, -red * 0.35];
    work = [
      for (final (c, plane) in work.indexed)
        plane.map((value, i) {
          final lift = retouch.brighten * 0.45 * value * (1 - value);
          return value + (lift + shift[c]) * skin.light.data[i];
        }),
    ];
  }
  _addBack(pixels, stride, face, photo, work, spots);
}

List<_Plane> _shrink(
    Uint8List pixels, int stride, _Face face, int width, int height) {
  final out = [for (var c = 0; c < 3; c++) _Plane(width, height)];
  final fullWidth = face.right - face.left;
  final fullHeight = face.bottom - face.top;
  for (var y = 0; y < height; y++) {
    final y0 = face.top + y * fullHeight ~/ height;
    final y1 = math.max(y0 + 1, face.top + (y + 1) * fullHeight ~/ height);
    for (var x = 0; x < width; x++) {
      final x0 = face.left + x * fullWidth ~/ width;
      final x1 = math.max(x0 + 1, face.left + (x + 1) * fullWidth ~/ width);
      var (r, g, b) = (0, 0, 0);
      for (var sy = y0; sy < y1; sy++) {
        for (var i = (sy * stride + x0) * 4;
            i < (sy * stride + x1) * 4;
            i += 4) {
          r += pixels[i];
          g += pixels[i + 1];
          b += pixels[i + 2];
        }
      }
      final share = 1 / (255 * (x1 - x0) * (y1 - y0));
      final at = y * width + x;
      out[0].data[at] = r * share;
      out[1].data[at] = g * share;
      out[2].data[at] = b * share;
    }
  }
  return out;
}

/// 작업 크기에서 바뀐 만큼만 원본에 더한다. 잡티가 있던 자리는 원본의 잔결까지 덮는다.
void _addBack(Uint8List pixels, int stride, _Face face, List<_Plane> before,
    List<_Plane> after, _Plane? spots) {
  final w = before[0].width, h = before[0].height;
  final fullWidth = face.right - face.left;
  final fullHeight = face.bottom - face.top;
  final change = [
    for (var c = 0; c < 3; c++)
      after[c].map((value, i) => value - before[c].data[i]),
  ];
  // 가로 방향의 두 칸과 섞는 비율은 줄마다 같다.
  final x0 = Int32List(fullWidth), fx = Float32List(fullWidth);
  for (var x = 0; x < fullWidth; x++) {
    final at = ((x + 0.5) * w / fullWidth - 0.5).clamp(0.0, w - 1.0);
    x0[x] = math.min(at.floor(), w - 2);
    fx[x] = at - x0[x];
  }
  for (var y = 0; y < fullHeight; y++) {
    final at = ((y + 0.5) * h / fullHeight - 0.5).clamp(0.0, h - 1.0);
    final y0 = math.min(at.floor(), h - 2);
    final fy = at - y0;
    var i = ((face.top + y) * stride + face.left) * 4;
    for (var x = 0; x < fullWidth; x++, i += 4) {
      final a = y0 * w + x0[x];
      final wb = fx[x] * (1 - fy), wd = fx[x] * fy;
      final wa = 1 - fx[x] - fy + wd, wc = fy - wd;
      double read(Float32List d) =>
          d[a] * wa + d[a + 1] * wb + d[a + w] * wc + d[a + w + 1] * wd;
      final spot = spots == null ? 0.0 : read(spots.data);
      for (var c = 0; c < 3; c++) {
        final delta = read(change[c].data);
        if (spot < 0.002 && delta.abs() < 0.0005) continue;
        var value = pixels[i + c] / 255;
        if (spot >= 0.002) value += (read(before[c].data) - value) * spot;
        pixels[i + c] = ((value + delta).clamp(0.0, 1.0) * 255 + 0.5).floor();
      }
    }
  }
}

/// 어디가 피부인지.
class _SkinMap {
  /// 눈, 눈썹, 입술, 콧구멍, 머리카락을 뺀 얼굴.
  final _Plane face;

  /// 밝기와 혈색을 바꿀 자리. 눈과 입술만 빼고 이마, 귀, 목까지 경계 없이 이어진다.
  final _Plane light;

  /// 잡티를 찾을 자리. 피부색과 다른 여드름이 빠지지 않도록 둘레의 색으로 판단하고, 주름과
  /// 그늘이 많은 눈 밑은 뺀다.
  final _Plane spots;

  const _SkinMap(this.face, this.light, this.spots);

  static _SkinMap of(List<_Plane> photo, List<_P> points, double size) {
    final w = photo[0].width, h = photo[0].height;
    final inside = _polygon([for (final i in _oval) points[i]], w, h)
        .blur(size * 0.02)
        .map((value, _) => _smoothstep(0.5, 0.95, value));

    _P beyond(int from, int to, double amount, [double up = 0]) {
      final a = points[from], b = points[to];
      final top = points[_forehead], chin = points[_chin];
      final tall =
          math.sqrt(math.pow(top.x - chin.x, 2) + math.pow(top.y - chin.y, 2));
      final lift = tall == 0 ? 0.0 : up * size / tall;
      return (
        x: a.x + (a.x - b.x) * amount + (top.x - chin.x) * lift,
        y: a.y + (a.y - b.y) * amount + (top.y - chin.y) * lift,
      );
    }

    // 눈꼬리의 속눈썹과 화장, 입꼬리까지 남기도록 조금 더 바깥을 함께 뺀다.
    final parts = [
      (_leftEye, 0.040, [beyond(263, 362, 0.5), beyond(263, 362, 0.5, 0.07)]),
      (_rightEye, 0.040, [beyond(33, 133, 0.5), beyond(33, 133, 0.5, 0.07)]),
      (_leftBrow, 0.022, const <_P>[]),
      (_rightBrow, 0.022, const <_P>[]),
      (_lips, 0.022, [beyond(61, 291, 0.07), beyond(291, 61, 0.07)]),
      (_nostrils, 0.018, const <_P>[]),
    ];
    Float32List all() => Float32List(w * h)..fillRange(0, w * h, 1);
    void leaveOut(Float32List from, List<_P> shape, double margin) {
      final part = _polygon(_hull(shape), w, h).blur(size * margin);
      for (var i = 0; i < from.length; i++) {
        from[i] = math.min(from[i], 1 - _smoothstep(0.04, 0.4, part.data[i]));
      }
    }

    final keep = all(), color = all(), calm = all();
    for (final (indices, margin, more) in parts) {
      leaveOut(keep, [for (final i in indices) points[i], ...more], margin);
    }
    for (final part in const [_leftEye, _rightEye, _lips]) {
      leaveOut(color, [for (final i in part) points[i]], 0.008);
    }
    for (final (eye, corner, inner) in const [
      (_leftEye, 263, 362),
      (_rightEye, 33, 133),
    ]) {
      leaveOut(
        calm,
        [
          for (final i in eye) points[i],
          beyond(corner, inner, 0.1, -0.13),
          beyond(inner, corner, 0.1, -0.13),
        ],
        0.02,
      );
    }

    final light = _Plane(w, h), blue = _Plane(w, h), red = _Plane(w, h);
    for (var i = 0; i < keep.length; i++) {
      final r = photo[0].data[i], g = photo[1].data[i], b = photo[2].data[i];
      final y = 0.299 * r + 0.587 * g + 0.114 * b;
      light.data[i] = y;
      blue.data[i] = (b - y) * 0.564;
      red.data[i] = (r - y) * 0.713;
    }
    final core = <int>[
      for (var i = 0; i < keep.length; i++)
        if (inside.data[i] * keep[i] > 0.9) i,
    ];
    final face = inside.map((value, i) => value * keep[i]);
    if (core.length < 50) return _SkinMap(face, face, face);

    double middle(_Plane plane) {
      final values = Float32List.fromList([for (final i in core) plane.data[i]])
        ..sort();
      return values[values.length ~/ 2];
    }

    final usualLight = math.max(middle(light), 0.02);
    final usualBlue = middle(blue), usualRed = middle(red);
    final softLight = light.blur(1.5);
    final softBlue = blue.blur(1.5), softRed = red.blur(1.5);
    final distance = _Plane(w, h);
    for (var i = 0; i < keep.length; i++) {
      final a = softBlue.data[i] - usualBlue, b = softRed.data[i] - usualRed;
      distance.data[i] = math.sqrt(a * a + b * b);
    }
    final around = distance.blur(size * 0.02);
    final aroundLight = light.blur(size * 0.02);

    final top = points[_forehead], chin = points[_chin];
    final cx = (top.x + chin.x) / 2, cy = (top.y + chin.y) / 2;
    final alike = _Plane(w, h), near = _Plane(w, h);
    for (var i = 0; i < keep.length; i++) {
      alike.data[i] = (1 - _smoothstep(0.05, 0.11, distance.data[i])) *
          _smoothstep(0.35, 0.6, softLight.data[i] / usualLight);
      near.data[i] = (1 - _smoothstep(0.07, 0.15, around.data[i])) *
          _smoothstep(0.35, 0.6, aroundLight.data[i] / usualLight);
    }
    final reach = _Plane(w, h);
    for (var i = 0; i < keep.length; i++) {
      final dx = (i % w - cx) / (0.95 * size);
      final dy = (i ~/ w - cy - 0.15 * size) / (1.15 * size);
      // 눈썹과 수염도 둘레와 함께 밝아져야 그 자리만 어둡게 남지 않는다.
      reach.data[i] = math.max(alike.data[i], inside.data[i] * 0.75) *
          (1 - _smoothstep(0.6, 1, math.sqrt(dx * dx + dy * dy)));
    }
    final soft = reach.blur(size * 0.03);
    final spots = face.map((value, i) => value * near.data[i]);
    return _SkinMap(
      // 여드름 자리도 둘레와 똑같이 다듬어야 지운 자국이 남지 않는다.
      face.map((value, i) =>
          value * math.max(alike.data[i], near.data[i] * near.data[i])),
      soft.map((value, i) => value * color[i]),
      spots.map((value, i) => value * calm[i]),
    );
  }
}

/// 둘레보다 어두운 점을 찾는다. 주름처럼 한쪽으로 긴 것은 잡티로 보지 않는다.
_Plane _spots(List<_Plane> photo, _Plane skin, double size) {
  final w = skin.width, h = skin.height;
  // 붉은 여드름과 갈색 점은 모두 초록과 파랑이 어둡다.
  final base = photo[1].map((value, i) => value * 0.6 + photo[2].data[i] * 0.4);
  final out = _Plane(w, h);
  for (final spot in const [0.007, 0.012, 0.019]) {
    final soft = base.blur(size * spot);
    final k = math.max(1, (size * spot).round());
    final dark = _Plane(w, h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final middle = 2 * soft.at(x, y);
        final xx = soft.at(x + k, y) + soft.at(x - k, y) - middle;
        final yy = soft.at(x, y + k) + soft.at(x, y - k) - middle;
        final xy = (soft.at(x + k, y + k) +
                soft.at(x - k, y - k) -
                soft.at(x + k, y - k) -
                soft.at(x - k, y + k)) /
            4;
        final half = (xx - yy) / 2;
        // 가장 덜 휜 방향으로도 파여 있어야 점이다.
        final least = (xx + yy) / 2 - math.sqrt(half * half + xy * xy);
        dark.data[y * w + x] = _smoothstep(0.006, 0.016, least);
      }
    }
    final grown = dark.blur(size * spot);
    for (var i = 0; i < out.data.length; i++) {
      out.data[i] = math.max(out.data[i], math.min(1, grown.data[i] * 4));
    }
  }
  // 여드름은 드문드문 있다. 한곳에 몰려 있으면 수염이나 주름, 그늘이다.
  final crowd = out.blur(size * 0.045);
  return out.map((value, i) =>
      value *
      (1 - _smoothstep(0.38, 0.6, crowd.data[i])) *
      _smoothstep(0.35, 0.8, skin.data[i]));
}

/// 잡티 자리를 둘레의 깨끗한 피부색으로 메운다.
List<_Plane> _fillSpots(
    List<_Plane> photo, _Plane spots, _Plane skin, double size) {
  final clean = spots.map((value, i) =>
      (1 - math.min(1.0, value * 1.5)) * math.max(skin.data[i], 0.001));
  final share = clean.blur(size * 0.022);
  return [
    for (final plane in photo)
      () {
        final around =
            plane.map((value, i) => value * clean.data[i]).blur(size * 0.022);
        return plane.map((value, i) {
          final fill = around.data[i] / math.max(share.data[i], 1e-4);
          return value + (fill - value) * spots.data[i];
        });
      }(),
  ];
}

/// 밝기가 크게 바뀌는 윤곽은 두고 얼룩만 고른다(가이디드 필터). 잔결은 절반을 남긴다.
List<_Plane> _smoothSkin(
    List<_Plane> photo, _Plane skin, double size, double amount) {
  final radius = (size * 0.03).floor();
  final guide = photo[0].map((value, i) =>
      0.299 * value + 0.587 * photo[1].data[i] + 0.114 * photo[2].data[i]);
  final mean = guide.box(radius);
  final spread = guide
      .map((value, _) => value * value)
      .box(radius)
      .map((value, i) => value - mean.data[i] * mean.data[i]);
  return [
    for (final plane in photo)
      () {
        final usual = plane.box(radius);
        final slope = plane
            .map((value, i) => value * guide.data[i])
            .box(radius)
            .map((value, i) =>
                (value - mean.data[i] * usual.data[i]) /
                (spread.data[i] + 0.045 * 0.045));
        final level = usual
            .map((value, i) => value - slope.data[i] * mean.data[i])
            .box(radius);
        final softSlope = slope.box(radius);
        final coarse = plane.blur(size * 0.0035);
        return plane.map((value, i) {
          final even = softSlope.data[i] * guide.data[i] + level.data[i];
          final grain = value - coarse.data[i];
          return value +
              (even + grain * 0.5 - value) * skin.data[i] * amount * 0.8;
        });
      }(),
  ];
}

/// 점들을 이은 안쪽이 1인 그림.
_Plane _polygon(List<_P> points, int width, int height) {
  final out = _Plane(width, height);
  final crossings = <double>[];
  for (var y = 0; y < height; y++) {
    crossings.clear();
    for (var i = 0; i < points.length; i++) {
      final a = points[i], b = points[(i + 1) % points.length];
      if ((a.y <= y) == (b.y <= y)) continue;
      crossings.add(a.x + (y - a.y) * (b.x - a.x) / (b.y - a.y));
    }
    crossings.sort();
    for (var i = 0; i + 1 < crossings.length; i += 2) {
      final from = crossings[i].ceil().clamp(0, width);
      final to = (crossings[i + 1].floor() + 1).clamp(from, width);
      out.data.fillRange(y * width + from, y * width + to, 1);
    }
  }
  return out;
}

/// 점들을 모두 감싸는 가장 작은 볼록한 모양.
List<_P> _hull(List<_P> points) {
  final sorted = [...points]
    ..sort((a, b) => a.x == b.x ? a.y.compareTo(b.y) : a.x.compareTo(b.x));
  List<_P> half(Iterable<_P> from) {
    final out = <_P>[];
    for (final p in from) {
      while (out.length > 1) {
        final a = out[out.length - 2], b = out.last;
        if ((b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x) > 0) break;
        out.removeLast();
      }
      out.add(p);
    }
    return out..removeLast();
  }

  return [...half(sorted), ...half(sorted.reversed)];
}

// ── 얼굴선과 눈 ──────────────────────────────────────────────────

/// 이마와 턱을 잇는 축을 기준으로 볼과 턱선을 안쪽으로 옮기고, 눈을 키운다.
///
/// 옮기는 양은 얼굴선에서 가장 크고 안팎으로 부드럽게 줄어든다. 눈, 코, 입이 몰려 보이거나
/// 머리카락과 배경이 휘어 보이지 않게 하려는 것이다.
void _reshape(Uint8List pixels, int stride, _Face face, FaceRetouch retouch) {
  final width = face.right - face.left, height = face.bottom - face.top;
  final source = Uint8List(width * height * 4);
  for (var y = 0; y < height; y++) {
    final from = ((face.top + y) * stride + face.left) * 4;
    source.setRange(y * width * 4, (y + 1) * width * 4, pixels, from);
  }
  _P local(int i) =>
      (x: face.points[i].x - face.left, y: face.points[i].y - face.top);

  final top = local(_forehead), chin = local(_chin);
  final tall =
      math.sqrt(math.pow(chin.x - top.x, 2) + math.pow(chin.y - top.y, 2));
  if (tall < 1) return;
  final downX = (chin.x - top.x) / tall, downY = (chin.y - top.y) / tall;
  final acrossX = downY, acrossY = -downX;
  // 높이마다 축에서 얼굴선까지의 거리. 옆을 본 얼굴은 양쪽이 다르다.
  final sides = [<(double, double)>[], <(double, double)>[]];
  for (final i in _oval) {
    final p = local(i);
    final v = ((p.x - top.x) * downX + (p.y - top.y) * downY) / tall;
    final u = (p.x - top.x) * acrossX + (p.y - top.y) * acrossY;
    sides[u >= 0 ? 0 : 1].add((v, u.abs()));
  }
  if (sides.any((side) => side.isEmpty)) return;
  for (final side in sides) {
    side.sort((a, b) => a.$1.compareTo(b.$1));
  }
  const steps = 256, range = 2.0;
  final half = sides
          .map((side) => side.map((p) => p.$2).reduce(math.max))
          .reduce((a, b) => a + b) /
      2;
  final reach = [
    for (final side in sides)
      Float32List.fromList([
        for (var i = 0; i < steps; i++)
          math.max(_along(side, i / steps * range), half * 0.38),
      ]),
  ];
  final amount = Float32List.fromList([
    for (var i = 0; i < steps; i++)
      () {
        final v = i / steps * range;
        return retouch.slim *
            0.105 *
            _smoothstep(0.28, 0.75, v) *
            (1 - _smoothstep(0.98, 1.7, v));
      }(),
  ]);
  final eyes = [
    for (final eye in const [_leftEye, _rightEye])
      () {
        final points = eye.map(local).toList();
        double mean(double Function(_P p) of) =>
            points.map(of).reduce((a, b) => a + b) / points.length;
        double span(double Function(_P p) of) =>
            points.map(of).reduce(math.max) - points.map(of).reduce(math.min);
        final (w, h) = (span((p) => p.x), span((p) => p.y));
        return (
          x: mean((p) => p.x),
          y: mean((p) => p.y),
          radius: math.max(1.0, math.sqrt(w * w + h * h) * 1.05),
        );
      }(),
  ];

  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      var moveX = 0.0, moveY = 0.0;
      final dx = x - top.x, dy = y - top.y;
      final v = (dx * downX + dy * downY) / tall;
      if (v > 0 && v < range) {
        final step = (v / range * steps).floor().clamp(0, steps - 1);
        final strength = amount[step];
        if (strength > 0) {
          final u = dx * acrossX + dy * acrossY;
          final edge = reach[u >= 0 ? 0 : 1][step];
          final r = u.abs() / edge;
          final weight =
              r < 1 ? _smoothstep(0, 1, r) : 1 - _smoothstep(1, 2.3, r);
          // 사진 끝에서는 밖에서 가져올 것이 없어 움직임을 줄인다.
          final room =
              _smoothstep(0, face.width * 0.15, math.min(x, width - 1 - x) + 1);
          final move = (u >= 0 ? 1 : -1) * edge * strength * weight * room;
          moveX = move * acrossX;
          moveY = move * acrossY;
        }
      }
      if (retouch.eyes > 0) {
        for (final eye in eyes) {
          final ex = x - eye.x, ey = y - eye.y;
          final r = math.sqrt(ex * ex + ey * ey) / eye.radius;
          if (r >= 1) continue;
          final pull = retouch.eyes * 0.16 * (1 - _smoothstep(0, 1, r));
          moveX -= ex * pull;
          moveY -= ey * pull;
        }
      }
      if (moveX.abs() + moveY.abs() < 0.02) continue;
      // 둘레의 끝까지 밀려나지 않게 해 네모난 자국을 막는다.
      final sx = (x + moveX).clamp(0.0, width - 1.0);
      final sy = (y + moveY).clamp(0.0, height - 1.0);
      final x0 = math.min(sx.floor(), width - 2);
      final y0 = math.min(sy.floor(), height - 2);
      final fx = sx - x0, fy = sy - y0;
      final a = (y0 * width + x0) * 4, c = a + width * 4;
      final to = ((face.top + y) * stride + face.left + x) * 4;
      for (var k = 0; k < 4; k++) {
        final upper = source[a + k] * (1 - fx) + source[a + 4 + k] * fx;
        final lower = source[c + k] * (1 - fx) + source[c + 4 + k] * fx;
        pixels[to + k] = (upper * (1 - fy) + lower * fy + 0.5).floor();
      }
    }
  }
}

/// 높이 순서로 놓인 [side]에서 높이 [v]의 거리를 읽는다.
double _along(List<(double, double)> side, double v) {
  if (v <= side.first.$1) return side.first.$2;
  for (var i = 1; i < side.length; i++) {
    final (from, a) = side[i - 1];
    final (to, b) = side[i];
    if (v > to) continue;
    return to == from ? b : a + (b - a) * (v - from) / (to - from);
  }
  return side.last.$2;
}
