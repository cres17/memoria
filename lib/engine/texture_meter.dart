import 'dart:math' as math;
import 'dart:typed_data';

import 'texture_net.dart';
import 'tone_math.dart';

// 사진의 질감을 잰다. 기준 구현은 ml_pipeline/camera_texture.py다.

/// 재고 옮기는 무늬의 크기. 사진 긴 변을 720으로 볼 때의 폭이다.
const kTextureSizes = [0.25, 0.5, 1.0, 2.0];

const int _largest = 4000, _smallestSide = 130, _block = 8;
const _shadow = (0.03, 0.30), _middle = (0.30, 0.62), _light = (0.62, 0.97);
const _spreads = [2, 8, 20, 40, 65, 90], _fewSpreads = [8, 30, 65];
const _edgeShares = [15, 35, 50, 65, 80, 92];
const double _tiny = 2e-4;

/// 아주 작은 값의 로그가 튀지 않게 더해 두는 값.
const double kTextureOffset = 5e-4;

const double kLumaR = 0.2126, kLumaG = 0.7152, kLumaB = 0.0722;

/// 사진 한 장에서 잰 질감. 목록의 순서는 [kTextureSizes]와 같고, 그 사진에 없는 크기는 null이다.
class TextureReading {
  final List<TextureAtSize?> sizes;

  /// 네 귀퉁이가 어두워진 비율(0~0.8).
  final double falloff;

  /// 잰 무늬를 얼마나 입자로 볼지(0~1). 벽돌이나 나뭇잎으로 꽉 찬 사진이면 0에 가깝다.
  ///
  /// 참조 사진에만 쓴다. 입힐 사진의 무늬는 장면이든 입자든 그 위에 입자를 얹어도 보이지 않는다.
  final double grainShare;

  const TextureReading(this.sizes, this.falloff, {this.grainShare = 1});
}

class TextureAtSize {
  /// 밝기 입자의 세기와, 어두운·중간·밝은 곳에서의 비율.
  final double grain;
  final List<double> byLight;

  /// 색 노이즈의 세기.
  final double color;

  /// 경계가 얼마나 또렷하게 남아 있는지. 1이면 그대로, 낮으면 흐리고 높으면 선명 효과가 걸렸다.
  final double edge;

  /// 위 값들을 얼마나 틀릴지. 로그로 잰 오차다.
  final double grainDoubt, colorDoubt, edgeDoubt;

  const TextureAtSize({
    required this.grain,
    required this.byLight,
    required this.color,
    required this.edge,
    this.grainDoubt = 0,
    this.colorDoubt = 0,
    this.edgeDoubt = 0,
  });
}

/// [rgb]는 화소마다 [channels]바이트이고 앞의 셋이 R, G, B다.
///
/// [withFalloff]를 끄면 가장자리 어두워짐을 재지 않는다.
TextureReading readTexture(
  Uint8List rgb,
  int width,
  int height,
  int channels, {
  bool withFalloff = true,
}) {
  final (pixels, features, calm) =
      textureFeatures(rgb, width, height, channels);
  var share = 1.0;
  final found = List<TextureAtSize?>.filled(kTextureSizes.length, null);
  if (pixels.isNotEmpty) {
    final at = [for (final pixel in pixels) _log2(pixel)];
    final answers = [for (final f in features) kTextureNet.answer(f)];
    final doubts = [for (final f in features) kTextureDoubtNet.answer(f)];
    share = grainShare(calm, [
      for (final answer in answers) math.exp(answer[0]) - kTextureOffset,
    ]);
    for (var i = 0; i < kTextureSizes.length; i++) {
      final size = _log2(kTextureSizes[i]);
      if (size < at.first - 0.5 || size > at.last + 0.5) continue;
      double read(List<Float64List> from, int k) =>
          math.exp(toneLerp(at, [for (final one in from) one[k]], size));
      found[i] = TextureAtSize(
        grain: math.max(0, read(answers, 0) - kTextureOffset),
        byLight: [for (var k = 1; k <= 3; k++) read(answers, k)],
        color: math.max(0, read(answers, 4) - kTextureOffset),
        edge: read(answers, 5),
        grainDoubt: read(doubts, 0),
        colorDoubt: read(doubts, 1),
        edgeDoubt: read(doubts, 2),
      );
    }
  }
  return TextureReading(
    found,
    withFalloff
        ? kFalloffNet
            .answer(falloffFeatures(rgb, width, height, channels))[0]
            .clamp(0.0, 0.8)
        : 0,
    grainShare: share,
  );
}

/// 매끈한 곳의 굵은 무늬가 가는 무늬의 몇 배면 입자이고, 몇 배면 장면인지.
const _calmFades = (0.66, 0.85);

/// 신경망이 답한 값으로는 몇 배인지.
const _grainFades = (0.45, 0.70);

/// 잰 무늬를 얼마나 입자로 볼지(0~1). 둘 다 원본 화소에서 시작해 반씩 줄인 단계마다의 값이다.
///
/// 필름 입자든 센서 노이즈든 굵게 볼수록 평균되어 옅어진다. 벽돌이나 나뭇잎처럼 장면에 있는 무늬는
/// 굵게 봐도 그대로 남는다. 매끈한 곳에서 잰 무늬나 신경망이 답한 입자 가운데 하나라도 옅어지면
/// 입자로 본다. 굵은 필름 입자는 두 단계 아래에서 아직 진하므로 세 단계 아래까지 본다.
double grainShare(List<double> calm, List<double> grain) {
  double fades(List<double> values, (double, double) limits) {
    if (values.length < 3) return 1;
    final finer = values.sublist(0, values.length - 1).reduce(math.max);
    return finer <= 0 ? 1 : toneRamp(values.last / finer, limits.$1, limits.$2);
  }

  final byNet = fades(grain.take(4).toList(), _grainFades);
  return calm.length == 4 ? math.max(byNet, fades(calm, _calmFades)) : byNet;
}

double _log2(double value) => math.log(value) / math.ln2;

/// 매끈한 곳을 고를 수 있는 가장 적은 묶음의 수.
const int _fewestBlocks = 24;

/// 반씩 줄여 가는 단계마다 화소의 폭(긴 변 720 기준)과 특징, 처음 네 단계에서 매끈한 곳에 남은
/// 무늬의 세기.
(List<double>, List<List<double>>, List<double>) textureFeatures(
  Uint8List rgb,
  int width,
  int height,
  int channels,
) {
  final pixels = <double>[];
  final features = <List<double>>[];
  final calm = <double>[];
  var pixel = 720 / math.max(width, height);
  _Planes planes = _PhotoPlanes(rgb, width, height, channels);
  while (math.max(planes.width, planes.height) > _largest) {
    planes = planes.half();
    pixel *= 2;
  }
  bool measured(_Planes p, double size) =>
      math.min(p.width, p.height) >= _smallestSide &&
      size <= kTextureSizes.last * math.sqrt2;
  if (!measured(planes, pixel)) return (pixels, features, calm);

  var (now, nextPlanes) = _Level.of(planes);
  var (next, afterPlanes) = _Level.of(nextPlanes);
  while (true) {
    final (after, rest) = _Level.of(afterPlanes);
    pixels.add(pixel);
    features.add(_describe(now, next, after));
    if (calm.length < 4) calm.add(now.calm);
    pixel *= 2;
    if (!measured(nextPlanes, pixel)) {
      var (level, smaller) = (next, afterPlanes);
      while (calm.length < 4 && level.diagonal.length >= _fewestBlocks) {
        calm.add(level.calm);
        (level, smaller) = _Level.of(smaller);
      }
      return (pixels, features, calm);
    }
    nextPlanes = afterPlanes;
    afterPlanes = rest;
    now = next;
    next = after;
  }
}

/// 밝기와, 밝기를 뺀 파랑·빨강. 한 줄씩 읽는다.
abstract class _Planes {
  int get width;
  int get height;

  void readRow(int row, Float32List y, Float32List cb, Float32List cr);

  _FloatPlanes half() => _Level.of(this).$2;
}

class _PhotoPlanes extends _Planes {
  final Uint8List _rgb;
  final int _channels;

  @override
  final int width, height;

  _PhotoPlanes(this._rgb, this.width, this.height, this._channels);

  @override
  void readRow(int row, Float32List y, Float32List cb, Float32List cr) {
    var at = row * width * _channels;
    for (var x = 0; x < width; x++, at += _channels) {
      final r = _rgb[at] / 255, b = _rgb[at + 2] / 255;
      final luma = kLumaR * r + kLumaG * _rgb[at + 1] / 255 + kLumaB * b;
      y[x] = luma;
      cb[x] = b - luma;
      cr[x] = r - luma;
    }
  }
}

class _FloatPlanes extends _Planes {
  @override
  final int width, height;

  final Float32List y, cb, cr;

  _FloatPlanes(this.width, this.height)
      : y = Float32List(width * height),
        cb = Float32List(width * height),
        cr = Float32List(width * height);

  @override
  void readRow(int row, Float32List y, Float32List cb, Float32List cr) {
    final at = row * width;
    y.setRange(0, width, this.y, at);
    cb.setRange(0, width, this.cb, at);
    cr.setRange(0, width, this.cr, at);
  }
}

/// 한 단계의 사진에서 남기는 것. 2x2 화소마다 대각선, 가로, 세로로 달라지는 양을 본다.
class _Level {
  /// 8x8칸 묶음마다 대각선 무늬, 가로·세로 무늬, 색 무늬의 세기와 밝기.
  final Float64List diagonal, straight, blue, red, light;
  late final List<int> usable;

  /// 가로·세로로 달라지는 양의 크기. 다음으로 가는 단계의 경계를 찾을 때 쓴다.
  final Float32List across, down;
  final int width, height;

  /// 가로·세로로 달라지는 양을 2x2칸씩 모은 세기.
  final Float32List acrossEnergy, downEnergy;

  /// 매끈한 곳에 남은 무늬의 세기.
  double get calm =>
      toneQuantile([for (final i in usable) diagonal[i]]..sort(), 0.20);

  _Level._(this.width, this.height)
      : across = Float32List(width * height),
        down = Float32List(width * height),
        acrossEnergy = Float32List((width ~/ 2) * (height ~/ 2)),
        downEnergy = Float32List((width ~/ 2) * (height ~/ 2)),
        diagonal = Float64List((width ~/ _block) * (height ~/ _block)),
        straight = Float64List((width ~/ _block) * (height ~/ _block)),
        blue = Float64List((width ~/ _block) * (height ~/ _block)),
        red = Float64List((width ~/ _block) * (height ~/ _block)),
        light = Float64List((width ~/ _block) * (height ~/ _block));

  /// 이 단계에서 잰 것과 반으로 줄인 사진.
  static (_Level, _FloatPlanes) of(_Planes planes) {
    final width = planes.width ~/ 2, height = planes.height ~/ 2;
    final level = _Level._(width, height);
    final half = _FloatPlanes(width, height);
    final y0 = Float32List(planes.width), y1 = Float32List(planes.width);
    final b0 = Float32List(planes.width), b1 = Float32List(planes.width);
    final r0 = Float32List(planes.width), r1 = Float32List(planes.width);
    final blocksAcross = width ~/ _block;
    final blockColumns = blocksAcross * _block;
    final blockRows = height ~/ _block * _block;
    final cells = width ~/ 2, evenRows = height ~/ 2 * 2;

    for (var row = 0; row < height; row++) {
      planes.readRow(row * 2, y0, b0, r0);
      planes.readRow(row * 2 + 1, y1, b1, r1);
      final blockBase = row ~/ _block * blocksAcross;
      final cellBase = row ~/ 2 * cells;
      for (var x = 0; x < width; x++) {
        final l = x * 2, r = l + 1, at = row * width + x;
        final a = y0[l], b = y0[r], c = y1[l], d = y1[r];
        final across = (a - b + c - d) / 2, down = (a + b - c - d) / 2;
        final mean = (a + b + c + d) / 4;
        half.y[at] = mean;
        half.cb[at] = (b0[l] + b0[r] + b1[l] + b1[r]) / 4;
        half.cr[at] = (r0[l] + r0[r] + r1[l] + r1[r]) / 4;
        level.across[at] = across.abs();
        level.down[at] = down.abs();
        if (row < evenRows && x < cells * 2) {
          level.acrossEnergy[cellBase + x ~/ 2] += across * across;
          level.downEnergy[cellBase + x ~/ 2] += down * down;
        }
        if (row < blockRows && x < blockColumns) {
          final block = blockBase + x ~/ _block;
          final diagonal = (a - b - c + d) / 2;
          final blue = (b0[l] - b0[r] - b1[l] + b1[r]) / 2;
          final red = (r0[l] - r0[r] - r1[l] + r1[r]) / 2;
          level.diagonal[block] += diagonal * diagonal;
          level.straight[block] += (across * across + down * down) / 2;
          level.blue[block] += blue * blue;
          level.red[block] += red * red;
          level.light[block] += mean;
        }
      }
    }
    const count = _block * _block;
    for (final sums in [
      level.diagonal,
      level.straight,
      level.blue,
      level.red,
    ]) {
      for (var i = 0; i < sums.length; i++) {
        sums[i] = math.sqrt(sums[i] / count);
      }
    }
    for (var i = 0; i < level.light.length; i++) {
      level.light[i] /= count;
    }
    for (final energy in [level.acrossEnergy, level.downEnergy]) {
      for (var i = 0; i < energy.length; i++) {
        energy[i] = math.sqrt(energy[i] / 4);
      }
    }
    final inside = [
      for (var i = 0; i < level.light.length; i++)
        if (level.light[i] > _shadow.$1 && level.light[i] < _light.$2) i,
    ];
    level.usable = inside.length < 40
        ? List.generate(level.light.length, (i) => i)
        : inside;
    return (level, half);
  }
}

List<double> _logs(Iterable<double> values, List<int> at) {
  final sorted = values.toList()..sort();
  return [
    for (final q in at) math.log(toneQuantile(sorted, q / 100) + _tiny),
  ];
}

List<double> _describe(_Level now, _Level next, _Level after) {
  Iterable<double> usable(Float64List values) =>
      now.usable.map((i) => values[i]);
  final out = [
    ..._logs(usable(now.diagonal), _spreads),
    ..._logs(usable(now.straight), _spreads),
    ..._logs(next.diagonal, _spreads),
    ..._logs(next.straight, _spreads),
  ];
  final base = out[2];
  for (final (low, high) in const [_shadow, _middle, _light]) {
    final here = [
      for (var i = 0; i < now.light.length; i++)
        if (now.light[i] >= low && now.light[i] < high) now.diagonal[i],
    ];
    final share = math.min(1.0, here.length / 60);
    out
      ..addAll(here.length >= 12
          ? [
              for (final v in _logs(here, const [10, 30])) share * (v - base),
            ]
          : const [0, 0])
      ..add(share);
  }
  out
    ..addAll(_logs(usable(now.blue), _fewSpreads))
    ..addAll(_logs(next.blue, _fewSpreads))
    ..addAll(_logs(usable(now.red), _fewSpreads))
    ..addAll(_logs(next.red, _fewSpreads));
  final (shares, top) = _edges(now, next);
  return out
    ..addAll(shares)
    ..addAll(_edges(next, after).$1)
    ..add(math.log(top + 1e-3));
}

/// 뚜렷한 경계마다 가는 무늬가 굵은 무늬의 몇 배로 남아 있는지. 가로 경계의 세기도 함께 돌려준다.
(List<double>, double) _edges(_Level fine, _Level coarse) {
  final ratios = <double>[];
  var acrossTop = 0.0;
  for (final (energy, steps) in [
    (fine.acrossEnergy, coarse.across),
    (fine.downEnergy, coarse.down),
  ]) {
    // 가는 무늬는 2x2칸씩 모아 두어 굵은 무늬와 칸이 꼭 맞는다.
    final top = toneQuantile(Float32List.fromList(steps)..sort(), 0.97);
    if (identical(steps, coarse.across)) acrossTop = top;
    Iterable<int> above(double limit) sync* {
      for (var i = 0; i < steps.length; i++) {
        if (steps[i] >= limit) yield i;
      }
    }

    var strong = above(math.max(top, 0.01)).toList();
    if (strong.length < 30) strong = above(top).toList();
    for (final i in strong) {
      ratios.add(math.log((energy[i] + 1e-4) / (steps[i] + 1e-4)));
    }
  }
  ratios.sort();
  return (
    [for (final q in _edgeShares) toneQuantile(ratios, q / 100)],
    acrossTop,
  );
}

const _falloffRings = [(0.30, 0.55), (0.55, 0.75), (0.75, 1.01)];

/// 중심에서 바깥으로 갈 때 밝기가 달라지는 정도를, 중심에서 떨어진 거리 세 구간에서 본다.
List<double> falloffFeatures(
  Uint8List rgb,
  int width,
  int height,
  int channels,
) {
  final step = math.max(1, math.max(width, height) ~/ 128);
  final w = width ~/ step, h = height ~/ step;
  final small = Float64List(w * h);
  for (var y = 0; y < h * step; y++) {
    var at = y * width * channels;
    final base = y ~/ step * w;
    for (var x = 0; x < w * step; x++, at += channels) {
      small[base + x ~/ step] +=
          kLumaR * rgb[at] + kLumaG * rgb[at + 1] + kLumaB * rgb[at + 2];
    }
  }
  final light = Float64List(w * h);
  for (var i = 0; i < small.length; i++) {
    small[i] /= 255 * step * step;
    light[i] = 2.2 * math.log(math.max(small[i], 0.02));
  }

  final rings = [for (final _ in _falloffRings) <double>[]];
  var innerSum = 0.0, innerCount = 0, outerSum = 0.0, outerCount = 0;
  for (var y = 1; y < h - 1; y++) {
    for (var x = 1; x < w - 1; x++) {
      final at = y * w + x, value = small[at];
      if (value <= 0.03 || value >= 0.95) continue;
      final dx = (x + 0.5) / w - 0.5, dy = (y + 0.5) / h - 0.5;
      final far = math.max(math.sqrt(dx * dx + dy * dy), 1e-3);
      final across = (light[at + 1] - light[at - 1]) / 2;
      final down = (light[at + w] - light[at - w]) / 2;
      final outward = (across * w * dx + down * h * dy) / far;
      final reach = far * math.sqrt2;
      for (var k = 0; k < rings.length; k++) {
        if (reach > _falloffRings[k].$1 && reach <= _falloffRings[k].$2) {
          rings[k].add(outward);
        }
      }
      if (reach < 0.35) {
        innerSum += value;
        innerCount++;
      } else if (reach > 0.8) {
        outerSum += value;
        outerCount++;
      }
    }
  }
  return [
    for (final ring in rings)
      if (ring.length < 40) ...const [
        0.0,
        0.0,
        0.0,
        0.0,
        0.0,
        0.0
      ] else ...[
        toneQuantile(ring..sort(), 0.5),
        for (final limit in const [0.15, 0.5, 1.5])
          toneMean([for (final v in ring) v.clamp(-limit, limit)]),
        toneQuantile(ring, 0.25),
        toneQuantile(ring, 0.75),
      ],
    innerCount > 0 && outerCount > 0
        ? math.log(outerSum / outerCount / (innerSum / innerCount))
        : 0,
  ];
}
