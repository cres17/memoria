import 'dart:math' as math;

import 'color_utils.dart';
import 'reference_tone.dart';

// 추정한 톤을 화면에 보여 줄 말과 색으로 옮긴다.

/// 톤의 특징. 순서가 곧 보여 주는 순서다.
enum ToneTag {
  mono,
  sepia,
  dark,
  bright,
  tealOrange,
  warm,
  cool,
  green,
  pink,
  faded,
  contrast,
  soft,
  vivid,
  muted,
  moody,
  natural,
}

/// 추정값이 이만큼은 되어야 눈에 보이는 차이로 친다.
const _lightStep = 0.03;
const _contrastStep = 0.06;
const _tintStep = 0.006;
const _shadowTintStep = 0.012;
const _saturationStep = 0.08;
const _tealOrangeStep = 0.08;

List<ToneTag> describeTone(ReferenceTone tone) {
  final values = tone.balanced;
  if (tone.monochrome >= 0.5) {
    return [
      tone.isTintedMonochrome ? ToneTag.sepia : ToneTag.mono,
      ..._describeLight(values.curve),
    ].take(3).toList();
  }

  final tint = values.tint;
  final a = (tint[0] + tint[2] + tint[4]) / 3;
  final b = (tint[1] + tint[3] + tint[5]) / 3;
  final tags = [
    ..._describeLight(values.curve),
    if (b > _tintStep) ToneTag.warm,
    if (b < -_tintStep) ToneTag.cool,
    // 푸른 쪽으로도 기울면 청록이라 '차갑게'로 충분하다.
    if (a < -_tintStep && b >= -_tintStep) ToneTag.green,
    if (a > _tintStep) ToneTag.pink,
    if (values.saturation > _saturationStep) ToneTag.vivid,
    if (values.saturation < -_saturationStep) ToneTag.muted,
    if (values.pull[1] > _tealOrangeStep) ToneTag.tealOrange,
    if (tint[1] < -_shadowTintStep && b > -_tintStep) ToneTag.moody,
  ]..sort((x, y) => x.index.compareTo(y.index));
  return tags.isEmpty ? const [ToneTag.natural] : tags.take(4).toList();
}

/// [curve]는 밝기 0부터 1까지 0.1 간격으로 밝기가 달라지는 양이다.
List<ToneTag> _describeLight(List<double> curve) {
  final light = (curve[4] + curve[6]) / 2;
  final slope = curve[8] - curve[2];
  return [
    if (light < -_lightStep) ToneTag.dark,
    if (light > _lightStep) ToneTag.bright,
    if (curve[0] > _lightStep) ToneTag.faded,
    if (slope > _contrastStep) ToneTag.contrast,
    if (slope < -_contrastStep && curve[0] <= _lightStep) ToneTag.soft,
  ];
}

/// 모든 참조 사진에서 넓이가 큰 색을 고른다. 반영 비율이 낮은 사진의 색은 덜 들어간다.
///
/// Oklab 거리로 묶어 사람이 보기에 비슷한 색은 하나로 합치고, 어두운 색부터 돌려준다.
List<RgbColor> extractPalette(
  List<ReferenceToneSample> samples,
  List<double> weights, {
  int count = 4,
}) {
  final points = <OklabColor>[];
  final shares = <double>[];
  for (var s = 0; s < samples.length; s++) {
    final lab = samples[s].lab;
    final step = math.max(1, samples[s].length ~/ 1500);
    for (var i = 0; i < samples[s].length; i += step) {
      points.add(OklabColor(lab[i * 3], lab[i * 3 + 1], lab[i * 3 + 2]));
      shares.add(weights[s] * step / samples[s].length);
    }
  }
  if (points.isEmpty) return const [];

  // 평균에서 시작해, 이미 고른 색에서 멀고 넓이가 큰 색을 하나씩 더한다.
  var centers = [_average(points, shares, (_) => true)!];
  while (centers.length < count) {
    var best = 0.0;
    OklabColor? next;
    for (var i = 0; i < points.length; i++) {
      final gap = centers.map((c) => _gap(points[i], c)).reduce(math.min);
      if (gap * shares[i] > best) {
        best = gap * shares[i];
        next = points[i];
      }
    }
    if (next == null) break;
    centers.add(next);
  }

  var owner = List<int>.filled(points.length, 0);
  for (var round = 0; round < 10; round++) {
    owner = [
      for (final point in points) _nearest(centers, point),
    ];
    centers = [
      for (var c = 0; c < centers.length; c++)
        _average(points, shares, (i) => owner[i] == c) ?? centers[c],
    ];
  }

  final merged = <OklabColor>[];
  final area = List<double>.filled(centers.length, 0);
  for (var i = 0; i < points.length; i++) {
    area[owner[i]] += shares[i];
  }
  final order = [for (var c = 0; c < centers.length; c++) c]
    ..sort((x, y) => area[y].compareTo(area[x]));
  for (final c in order) {
    if (area[c] < 0.02) continue;
    if (merged.any((m) => _gap(m, centers[c]) < 0.003)) continue;
    merged.add(centers[c]);
  }
  merged.sort((x, y) => x.l.compareTo(y.l));
  return [for (final color in merged) oklabToRgb(color)];
}

double _gap(OklabColor x, OklabColor y) {
  // 색 차이가 밝기 차이에 묻히지 않도록 a, b에 두 배를 준다.
  final dl = x.l - y.l, da = 2 * (x.a - y.a), db = 2 * (x.b - y.b);
  return dl * dl + da * da + db * db;
}

int _nearest(List<OklabColor> centers, OklabColor point) {
  var best = 0;
  for (var c = 1; c < centers.length; c++) {
    if (_gap(point, centers[c]) < _gap(point, centers[best])) best = c;
  }
  return best;
}

OklabColor? _average(
  List<OklabColor> points,
  List<double> shares,
  bool Function(int index) include,
) {
  var total = 0.0, l = 0.0, a = 0.0, b = 0.0;
  for (var i = 0; i < points.length; i++) {
    if (!include(i)) continue;
    total += shares[i];
    l += points[i].l * shares[i];
    a += points[i].a * shares[i];
    b += points[i].b * shares[i];
  }
  return total == 0 ? null : OklabColor(l / total, a / total, b / total);
}
