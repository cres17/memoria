import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'color_utils.dart';
import 'custom_lut_core.dart';
import 'reference_tone_prior.dart';

// 참조 사진 1~5장에서 톤을 추정해 LUT로 만든다.
//
// 사진의 색은 "원래 장면의 색 + 보정"이라 한 장만 보면 둘을 나눌 수 없다. 무보정 사진에서
// 미리 구한 통계(reference_tone_prior.dart)로 장면 차이가 특징을 얼마나 흔드는지 알고 있으므로,
// 여러 장의 특징을 평균해 장면 차이를 줄인 뒤 남은 차이를 톤으로 되짚는다. 사진이 적어 장면
// 차이가 많이 남을수록 결과는 저절로 약해진다.
//
// 기준 구현과 통계를 만드는 스크립트는 ml_pipeline/reference_tone.py,
// ml_pipeline/54_fit_reference_tone_prior.py다. 두 구현은 같은 값을 내야 한다.

const int _maxSide = 160;
const _lightQuantiles = [0.02, 0.10, 0.25, 0.50, 0.75, 0.90, 0.98];
const _tintCenters = [0.25, 0.50, 0.80];
const _curveKnots = [0.0, 0.2, 0.4, 0.6, 0.8, 1.0];
const _tintKnots = [0.2, 0.5, 0.85];
const int _features = 17;
const int _params = 13;

const _sceneWeight = 2.0;
const _ridge = 0.01;
const _distanceShrink = 0.3;
const _distanceLimit = 1.3;
const _monoBins = 32;
const _monoTintCount = 17;

/// 신경망이 예측한 LUT를 섞는 비율. 처음 보는 보정에서는 신경망이 톤을 과장해 보조로만 쓴다.
const double kNeuralToneShare = 0.2;

/// 참조 사진 한 장에서 남기는 색 정보. 원본 사진은 들고 있지 않는다.
class ReferenceToneSample {
  /// 화소마다 Oklab L, a, b.
  final Float64List lab;

  late final List<double> features = _measureFeatures();

  /// 흑백·세피아 사진이면 1, 컬러 사진이면 0.
  late final double monochrome = _measureMonochrome();

  ReferenceToneSample._(this.lab);

  factory ReferenceToneSample.fromImage(img.Image image) {
    final side = math.max(image.width, image.height);
    final small = side <= _maxSide
        ? image
        : img.copyResize(
            image,
            width: math.max(1, (image.width * _maxSide / side).round()),
            height: math.max(1, (image.height * _maxSide / side).round()),
            interpolation: img.Interpolation.average,
          );
    final lab = Float64List(small.width * small.height * 3);
    var i = 0;
    for (final pixel in small) {
      final color = rgbToOklab(RgbColor(
        pixel.rNormalized.toDouble(),
        pixel.gNormalized.toDouble(),
        pixel.bNormalized.toDouble(),
      ));
      lab[i++] = color.l;
      lab[i++] = color.a;
      lab[i++] = color.b;
    }
    return ReferenceToneSample._(lab);
  }

  int get length => lab.length ~/ 3;

  List<double> _channel(int offset) =>
      [for (var i = offset; i < lab.length; i += 3) lab[i]];

  List<double> _chroma() => [
        for (var i = 0; i < lab.length; i += 3)
          math.sqrt(lab[i + 1] * lab[i + 1] + lab[i + 2] * lab[i + 2]),
      ];

  /// 밝기 분위수, 밝기대별 무채색의 치우침, 평균 색, 채도.
  List<double> _measureFeatures() {
    final light = _channel(0)..sort();
    final chroma = _chroma();
    final out = [for (final q in _lightQuantiles) _quantile(light, q)];

    final prior = 0.01 * length;
    for (final center in _tintCenters) {
      var total = prior, a = 0.0, b = 0.0;
      for (var i = 0; i < length; i++) {
        final weight = math.exp(-math.pow(chroma[i] / 0.055, 2)) *
            _bell(lab[i * 3], center, 0.14);
        total += weight;
        a += weight * lab[i * 3 + 1];
        b += weight * lab[i * 3 + 2];
      }
      out
        ..add(a / total)
        ..add(b / total);
    }

    final sorted = [...chroma]..sort();
    return out
      ..add(_mean(_channel(1)))
      ..add(_mean(_channel(2)))
      ..add(math.log(_mean(chroma) + 0.01))
      ..add(math.log(_quantile(sorted, 0.9) + 0.01));
  }

  /// 흐린 하늘이나 흰 실내처럼 색이 적은 컬러 사진을 흑백으로 바꾸면 안 된다. 채도가 아예
  /// 없거나, 따뜻한 한 가지 색이 밝기에만 따라 변할 때만 단색으로 본다.
  double _measureMonochrome() {
    final chroma = _chroma()..sort();
    final light = _channel(0)..sort();
    final grey = _ramp(_quantile(chroma, 0.95), 0.004, 0.008);
    final strong = _quantile(chroma, 0.9);
    final spread = _quantile(light, 0.98) - _quantile(light, 0.02);
    if (grey == 1 ||
        _mean(_channel(2)) < 0.015 ||
        strong < 0.025 ||
        strong > 0.075 ||
        spread < 0.4) {
      return grey;
    }

    final count = List<double>.filled(_monoBins, 1e-9);
    final sumA = List<double>.filled(_monoBins, 0);
    final sumB = List<double>.filled(_monoBins, 0);
    int binOf(int i) =>
        (lab[i * 3] * _monoBins).toInt().clamp(0, _monoBins - 1);
    for (var i = 0; i < length; i++) {
      final bin = binOf(i);
      count[bin]++;
      sumA[bin] += lab[i * 3 + 1];
      sumB[bin] += lab[i * 3 + 2];
    }
    final residual = [
      for (var i = 0; i < length; i++)
        math.sqrt(
          math.pow(lab[i * 3 + 1] - sumA[binOf(i)] / count[binOf(i)], 2) +
              math.pow(lab[i * 3 + 2] - sumB[binOf(i)] / count[binOf(i)], 2),
        ),
    ]..sort();
    return math.max(grey, _ramp(_quantile(residual, 0.95), 0.013, 0.016));
  }
}

/// 참조 사진들에서 추정한 톤.
class ReferenceTone {
  /// 밝기 곡선 6개, 밝기대별 색 치우침 a·b 3개씩, 채도 1개.
  final List<double> params;

  /// 사진별 반영 비율. 합은 1이다.
  final List<double> weights;

  /// 나머지 사진과의 톤 거리. 1 안팎이면 장면 차이로 설명되고, 클수록 톤이 다르다.
  final List<double> distances;

  /// 흑백·단색조로 만들 정도(0~1).
  final double monochrome;

  final List<double> _curve;
  final List<OklabColor> _monoTint;

  ReferenceTone._({
    required this.params,
    required this.weights,
    required this.distances,
    required this.monochrome,
    required List<OklabColor> monoTint,
  })  : _curve = _buildCurve(params),
        _monoTint = monoTint;

  factory ReferenceTone.estimate(List<ReferenceToneSample> samples) {
    if (samples.isEmpty) throw ArgumentError('samples cannot be empty');
    final features = [for (final sample in samples) sample.features];
    final distances = _sceneDistances(features);
    final weights = [
      for (final d in distances)
        math.min(
            1.0, math.pow(_distanceLimit / math.max(d, 1e-9), 2).toDouble()),
    ];
    final total = weights.reduce((a, b) => a + b);
    for (var i = 0; i < weights.length; i++) {
      weights[i] /= total;
    }

    final effective = 1 / weights.fold(0.0, (sum, w) => sum + w * w);
    final system = List.generate(_features, (i) {
      return List.generate(_features, (j) {
        final at = i * _features + j;
        final value = kToneLookCovariance[at] +
            _sceneWeight * kToneSceneCovariance[at] / effective;
        return i == j ? value * (1 + _ridge) : value;
      });
    });
    final delta = List.generate(_features, (i) {
      var value = -kToneFeatureMean[i];
      for (var s = 0; s < samples.length; s++) {
        value += weights[s] * features[s][i];
      }
      return value;
    });
    final solved = _solve(system, delta);
    final params = List.generate(_params, (p) {
      var value = 0.0;
      for (var i = 0; i < _features; i++) {
        value += solved[i] * kToneCrossCovariance[i * _params + p];
      }
      return value;
    });

    final mono = [for (final sample in samples) sample.monochrome]..sort();
    final monochrome = _quantile(mono, 0.5);
    return ReferenceTone._(
      params: params,
      weights: weights,
      distances: distances,
      monochrome: monochrome,
      monoTint: monochrome == 0 ? const [] : _tintByLight(samples, weights),
    );
  }

  /// 톤이 뚜렷하게 달라 적게 반영한 사진의 순번.
  List<int> get outliers {
    final most = weights.reduce(math.max);
    return [
      for (var i = 0; i < weights.length; i++)
        if (weights[i] < 0.6 * most) i,
    ];
  }

  /// 완전한 흑백이 아니라 색이 도는 단색조(세피아)다.
  bool get isTintedMonochrome =>
      monochrome > 0 && _monoTint.any((tint) => tint.b.abs() > 0.01);

  RgbColor apply(RgbColor rgb) {
    final lab = rgbToOklab(rgb);
    final light = _interpolate(_curve, lab.l);
    final share = monochrome;

    var color = const RgbColor(0, 0, 0);
    if (share < 1) {
      final scale = math.max(0.0, 1 + params[12]);
      color = oklabToRgbInGamut(OklabColor(
        light,
        lab.a * scale + _atKnots(params, 6, lab.l),
        lab.b * scale + _atKnots(params, 9, lab.l),
      ));
    }
    if (share == 0) return color;

    final position = light.clamp(0.0, 1.0) * (_monoTintCount - 1);
    final low = position.floor().clamp(0, _monoTintCount - 2);
    final part = position - low;
    final from = _monoTint[low], to = _monoTint[low + 1];
    final mono = oklabToRgbInGamut(OklabColor(
      light,
      from.a + (to.a - from.a) * part,
      from.b + (to.b - from.b) * part,
    ));
    return RgbColor(
      color.r + (mono.r - color.r) * share,
      color.g + (mono.g - color.g) * share,
      color.b + (mono.b - color.b) * share,
    );
  }

  /// R이 가장 빨리 변하는 float16 LUT. [neural]은 같은 순서의 0~1 값이다.
  Uint8List buildLut({int dim = customLutDim, Float32List? neural}) {
    final share = neural == null ? 0.0 : kNeuralToneShare * (1 - monochrome);
    final out = Uint16List(dim * dim * dim * 3);
    final last = (dim - 1).toDouble();
    var i = 0;
    for (var b = 0; b < dim; b++) {
      for (var g = 0; g < dim; g++) {
        for (var r = 0; r < dim; r++) {
          final color = apply(RgbColor(r / last, g / last, b / last));
          for (final value in [color.r, color.g, color.b]) {
            out[i] = floatToHalf(share == 0
                ? value
                : value + (neural![i].clamp(0.0, 1.0) - value) * share);
            i++;
          }
        }
      }
    }
    return out.buffer.asUint8List();
  }

  /// 화면 문구와 저장 기록에 쓰는 요약. 사진이나 경로는 들어가지 않는다.
  Map<String, dynamic> toJson() => {
        'inputReferenceCount': weights.length,
        'weights': weights,
        'distances': distances,
        'outlierReferenceCount': outliers.length,
        'monochrome': monochrome,
        'toneParams': params,
      };
}

List<double> _sceneDistances(List<List<double>> features) {
  final count = features.length;
  if (count < 3) return List.filled(count, 0);
  final covariance = List.generate(_features, (i) {
    return List.generate(_features, (j) {
      final value = kToneSceneCovariance[i * _features + j];
      return i == j ? value : value * (1 - _distanceShrink);
    });
  });
  return List.generate(count, (i) {
    final delta = List.generate(_features, (f) {
      final others = [
        for (var o = 0; o < count; o++)
          if (o != i) features[o][f],
      ]..sort();
      final center = count > 3 ? _quantile(others, 0.5) : _mean(others);
      return features[i][f] - center;
    });
    final solved = _solve(covariance, delta);
    var square = 0.0;
    for (var f = 0; f < _features; f++) {
      square += delta[f] * solved[f];
    }
    return math.sqrt(square / _features / (1 + 1 / (count - 1)));
  });
}

/// 단색 사진에서는 밝기별 색을 추정할 필요 없이 그대로 읽는다.
List<OklabColor> _tintByLight(
  List<ReferenceToneSample> samples,
  List<double> weights,
) {
  final total = List<double>.filled(_monoTintCount, 0.02);
  final sumA = List<double>.filled(_monoTintCount, 0);
  final sumB = List<double>.filled(_monoTintCount, 0);
  var meanA = 0.0, meanB = 0.0;
  for (var s = 0; s < samples.length; s++) {
    final lab = samples[s].lab;
    final share = weights[s] / samples[s].length;
    for (var i = 0; i < lab.length; i += 3) {
      meanA += share * lab[i + 1];
      meanB += share * lab[i + 2];
      for (var c = 0; c < _monoTintCount; c++) {
        final weight = share * _bell(lab[i], c / (_monoTintCount - 1), 0.05);
        total[c] += weight;
        sumA[c] += weight * lab[i + 1];
        sumB[c] += weight * lab[i + 2];
      }
    }
  }
  return List.generate(
    _monoTintCount,
    (c) => OklabColor(
      0,
      (sumA[c] + 0.02 * meanA) / total[c],
      (sumB[c] + 0.02 * meanB) / total[c],
    ),
  );
}

List<double> _buildCurve(List<double> params) {
  var highest = double.negativeInfinity;
  return List.generate(257, (i) {
    final light = i / 256;
    highest = math.max(highest, light + _hat(params, 0, _curveKnots, light));
    return highest.clamp(0.0, 1.0);
  });
}

double _atKnots(List<double> params, int offset, double light) =>
    _hat(params, offset, _tintKnots, light);

/// [knots] 위치의 값을 직선으로 이어 읽는다. 바깥은 끝값을 유지한다.
double _hat(
    List<double> values, int offset, List<double> knots, double position) {
  if (position <= knots.first) return values[offset];
  for (var i = 1; i < knots.length; i++) {
    if (position > knots[i]) continue;
    final part = (position - knots[i - 1]) / (knots[i] - knots[i - 1]);
    return values[offset + i - 1] * (1 - part) + values[offset + i] * part;
  }
  return values[offset + knots.length - 1];
}

double _interpolate(List<double> table, double position) {
  final at = position.clamp(0.0, 1.0) * (table.length - 1);
  final low = at.floor().clamp(0, table.length - 2);
  return table[low] + (table[low + 1] - table[low]) * (at - low);
}

double _bell(double value, double center, double width) {
  final z = (value - center) / width;
  return math.exp(-0.5 * z * z);
}

double _ramp(double value, double full, double none) =>
    ((none - value) / (none - full)).clamp(0.0, 1.0);

double _mean(List<double> values) =>
    values.fold(0.0, (sum, value) => sum + value) / values.length;

double _quantile(List<double> sorted, double q) {
  final position = (sorted.length - 1) * q;
  final low = position.floor();
  final high = math.min(low + 1, sorted.length - 1);
  return sorted[low] + (sorted[high] - sorted[low]) * (position - low);
}

/// 부분 피벗 가우스 소거. 공분산 행렬이라 항상 풀린다.
List<double> _solve(List<List<double>> matrix, List<double> right) {
  final n = right.length;
  final a = [
    for (var i = 0; i < n; i++) [...matrix[i], right[i]],
  ];
  for (var column = 0; column < n; column++) {
    var pivot = column;
    for (var row = column + 1; row < n; row++) {
      if (a[row][column].abs() > a[pivot][column].abs()) pivot = row;
    }
    final swap = a[column];
    a[column] = a[pivot];
    a[pivot] = swap;
    for (var row = column + 1; row < n; row++) {
      final factor = a[row][column] / a[column][column];
      for (var k = column; k <= n; k++) {
        a[row][k] -= factor * a[column][k];
      }
    }
  }
  final out = List<double>.filled(n, 0);
  for (var row = n - 1; row >= 0; row--) {
    var value = a[row][n];
    for (var k = row + 1; k < n; k++) {
      value -= a[row][k] * out[k];
    }
    out[row] = value / a[row][row];
  }
  return out;
}
