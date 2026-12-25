import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'color_utils.dart';
import 'custom_lut_core.dart';
import 'reference_tone_prior.dart';

// 참조 사진 1~5장의 톤을 LUT로 옮긴다.
//
// 사진의 색은 "원래 장면의 색 + 보정"이라 둘을 완전히 나눌 수 없다. 어디까지 담고 싶은지는
// 사용자만 알기 때문에 두 가지로 읽어 두고, 그 사이를 고를 수 있게 한다.
//
// - 조심스러운 추정: 무보정 사진의 통계(reference_tone_prior.dart)로 장면 때문일 수 있는 차이를
//   빼고 남은 보정만 되짚는다. 사진이 많을수록 정확하고, 한 장이면 저절로 약해진다.
// - 그대로 옮기기: 보통 사진의 밝기·색 분포를 참조 사진의 분포로 옮긴다. 노을빛이나 숲의
//   초록처럼 장면이 가진 색까지 담는다.
//
// 기본 세기는 둘을 섞은 것이고, 더 담으면 '그대로 옮기기'로 간다.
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

const _outputKnots = 11;
const _fullShare = (light: 0.9, spread: 1.0, tint: 1.1);
const _balancedShare = (light: 0.6, spread: 0.7, tint: 0.8);
const _pullLow = 0.45, _pullHigh = 1.7;
const _bandShare = 0.3;
const _tintLimit = 0.045;
const _slopeLow = 0.3, _slopeHigh = 2.4;
const _curveSteps = 256;
const _smooth = 6;
const _leadWeight = 3.0;
const _monoLow = 0.35, _monoHigh = 0.65;

/// 참조 사진 한 장에서 남기는 색 정보. 원본 사진은 들고 있지 않는다.
class ReferenceToneSample {
  /// 화소마다 Oklab L, a, b.
  final Float64List lab;

  late final List<double> features = _measureFeatures();

  /// 흑백·세피아 사진이면 1, 컬러 사진이면 0.
  late final double monochrome = _measureMonochrome();

  /// 밝기대별 평균 색 6개와 색이 퍼진 모양(공분산 aa, ab, bb) 3개.
  late final List<double> distribution = _measureDistribution();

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

  List<double> _measureDistribution() {
    final out = <double>[];
    for (final center in _tintCenters) {
      var total = 0.01 * length, a = 0.0, b = 0.0;
      for (var i = 0; i < lab.length; i += 3) {
        final weight = _bell(lab[i], center, 0.14);
        total += weight;
        a += weight * lab[i + 1];
        b += weight * lab[i + 2];
      }
      out
        ..add(a / total)
        ..add(b / total);
    }
    final meanA = _mean(_channel(1)), meanB = _mean(_channel(2));
    var aa = 0.0, ab = 0.0, bb = 0.0;
    for (var i = 0; i < lab.length; i += 3) {
      final da = lab[i + 1] - meanA, db = lab[i + 2] - meanB;
      aa += da * da;
      ab += da * db;
      bb += db * db;
    }
    return out..addAll([aa / length, ab / length, bb / length]);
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

/// 참조 사진의 톤을 항목별로 얼마나 담을지. 0은 담지 않음, 1은 기본, 2는 사진 그대로다.
class ToneMix {
  static const double max = 2;

  /// 밝기와 대비
  final double light;

  /// 색조와 색 배합
  final double color;

  /// 색의 진하기. 흑백 사진에서는 색을 얼마나 뺄지다.
  final double saturation;

  const ToneMix({this.light = 1, this.color = 1, this.saturation = 1});

  const ToneMix.all(double amount)
      : light = amount,
        color = amount,
        saturation = amount;

  ToneMix copyWith({double? light, double? color, double? saturation}) =>
      ToneMix(
        light: light ?? this.light,
        color: color ?? this.color,
        saturation: saturation ?? this.saturation,
      );

  Map<String, double> toJson() =>
      {'light': light, 'color': color, 'saturation': saturation};

  @override
  bool operator ==(Object other) =>
      other is ToneMix &&
      other.light == light &&
      other.color == color &&
      other.saturation == saturation;

  @override
  int get hashCode => Object.hash(light, color, saturation);
}

/// 입힐 톤의 값.
class ToneValues {
  /// 밝기 0부터 1까지 11군데에서 밝기가 달라지는 양.
  final List<double> curve;

  final double saturation;

  /// 색 분포를 당기는 방향. [0]은 a·b축, [1]이 크면 청록과 주황으로 갈라진다.
  final List<double> pull;

  /// 암부, 중간, 명부에 얹는 색 (a, b).
  final List<double> tint;

  const ToneValues({
    required this.curve,
    required this.saturation,
    required this.pull,
    required this.tint,
  });

  /// 두 톤을 비율대로 더한다.
  static ToneValues blend(ToneValues x, double p, ToneValues y, double q) {
    List<double> add(List<double> u, List<double> v) =>
        [for (var i = 0; i < u.length; i++) u[i] * p + v[i] * q];
    return ToneValues(
      curve: add(x.curve, y.curve),
      saturation: x.saturation * p + y.saturation * q,
      pull: add(x.pull, y.pull),
      tint: add(x.tint, y.tint),
    );
  }

  List<double> toList() => [...curve, saturation, ...pull, ...tint];
}

/// 참조 사진들에서 읽은 톤. [look]으로 담는 정도를 정해 필터로 만든다.
class ReferenceTone {
  /// 기본 세기의 톤.
  final ToneValues balanced;

  /// 장면의 색까지 사진 그대로 담은 톤.
  final ToneValues full;

  /// 사진별 반영 비율. 합은 1이다.
  final List<double> weights;

  /// 나머지 사진과의 톤 거리. 1 안팎이면 장면 차이로 설명되고, 클수록 톤이 다르다.
  final List<double> distances;

  /// 톤이 뚜렷하게 달라 적게 반영하는 사진의 순번.
  final List<int> outliers;

  /// 흑백·단색조로 만들 정도(0~1).
  final double monochrome;

  final List<OklabColor> _monoTint;

  ReferenceTone._({
    required this.balanced,
    required this.full,
    required this.weights,
    required this.distances,
    required this.outliers,
    required this.monochrome,
    required List<OklabColor> monoTint,
  }) : _monoTint = monoTint;

  /// [lead]는 사용자가 중심으로 고른 사진의 순번이다. 톤이 다르더라도 가장 많이 반영한다.
  factory ReferenceTone.estimate(
    List<ReferenceToneSample> samples, {
    int? lead,
  }) {
    if (samples.isEmpty) throw ArgumentError('samples cannot be empty');
    final features = [for (final sample in samples) sample.features];
    final distances = _sceneDistances(features);
    final trust = [
      for (final d in distances)
        math.min(
            1.0, math.pow(_distanceLimit / math.max(d, 1e-9), 2).toDouble()),
    ];
    final raw = [
      for (var i = 0; i < trust.length; i++) i == lead ? _leadWeight : trust[i],
    ];
    final total = raw.reduce((a, b) => a + b);
    final weights = [for (final weight in raw) weight / total];
    final most = trust.reduce(math.max);

    final mean = _weightedMean(features, weights);
    final shape = _weightedMean(
        [for (final sample in samples) sample.distribution], weights);
    final mono = _weightedMean([
      for (final sample in samples) [sample.monochrome],
    ], weights)
        .single;
    final monochrome =
        ((mono - _monoLow) / (_monoHigh - _monoLow)).clamp(0.0, 1.0);
    return ReferenceTone._(
      balanced: ToneValues.blend(_carefulTone(mean, weights), 0.5,
          _literalTone(mean, shape, _balancedShare), 0.5),
      full: _literalTone(mean, shape, _fullShare),
      weights: weights,
      distances: distances,
      outliers: [
        for (var i = 0; i < trust.length; i++)
          if (i != lead && trust[i] < 0.6 * most) i,
      ],
      monochrome: monochrome,
      monoTint: monochrome == 0 ? const [] : _tintByLight(samples, weights),
    );
  }

  /// 완전한 흑백이 아니라 색이 도는 단색조(세피아)다.
  bool get isTintedMonochrome =>
      monochrome > 0 && _monoTint.any((tint) => tint.b.abs() > 0.01);

  /// [mix]만큼 담은 필터.
  ToneLook look([ToneMix mix = const ToneMix()]) {
    ToneValues level(double amount) => amount <= 1
        ? ToneValues.blend(balanced, amount, full, 0)
        : ToneValues.blend(balanced, 2 - amount, full, amount - 1);
    final color = level(mix.color);
    final tintStrength = mix.color <= 1 ? mix.color : 1 + (mix.color - 1) / 2;
    return ToneLook._(
      ToneValues(
        curve: level(mix.light).curve,
        saturation: level(mix.saturation).saturation,
        pull: color.pull,
        tint: color.tint,
      ),
      monochrome * math.min(1, mix.saturation),
      [
        for (final tint in _monoTint)
          OklabColor(0, tint.a * tintStrength, tint.b * tintStrength),
      ],
    );
  }

  /// 저장 기록에 쓰는 요약. 사진이나 경로는 들어가지 않는다.
  Map<String, dynamic> toJson() => {
        'inputReferenceCount': weights.length,
        'weights': weights,
        'distances': distances,
        'outlierReferenceCount': outliers.length,
        'monochrome': monochrome,
      };
}

/// 담을 정도까지 정해진 톤. 색 하나를 바꾸거나 LUT로 굽는다.
class ToneLook {
  final ToneValues values;

  /// 흑백·단색조로 바꾸는 비율(0~1).
  final double monochrome;

  final List<OklabColor> _monoTint;
  final Float64List _curve;

  ToneLook._(this.values, this.monochrome, this._monoTint)
      : _curve = _buildCurve(values.curve);

  RgbColor apply(RgbColor rgb) {
    final lab = rgbToOklab(rgb);
    final light = _interpolate(_curve, lab.l);
    final share = monochrome;

    var color = const RgbColor(0, 0, 0);
    if (share < 1) {
      final scale = 1 + values.saturation;
      final [along, cross] = values.pull;
      color = oklabToRgbInGamut(
          OklabColor(
            light,
            lab.a * (scale + along) + lab.b * cross + _tintAt(0, lab.l),
            lab.a * cross + lab.b * (scale - along) + _tintAt(1, lab.l),
          ),
          rgb);
    }
    if (share == 0) return color;

    final position = light.clamp(0.0, 1.0) * (_monoTintCount - 1);
    final low = position.floor().clamp(0, _monoTintCount - 2);
    final part = position - low;
    final from = _monoTint[low], to = _monoTint[low + 1];
    final mono = oklabToRgbInGamut(
        OklabColor(
          light,
          from.a + (to.a - from.a) * part,
          from.b + (to.b - from.b) * part,
        ),
        rgb);
    return RgbColor(
      color.r + (mono.r - color.r) * share,
      color.g + (mono.g - color.g) * share,
      color.b + (mono.b - color.b) * share,
    );
  }

  /// 암부·중간·명부의 색을 이어 읽는다. [axis]는 0이면 a, 1이면 b다.
  double _tintAt(int axis, double light) {
    final tint = values.tint;
    if (light <= _tintKnots.first) return tint[axis];
    for (var i = 1; i < _tintKnots.length; i++) {
      if (light > _tintKnots[i]) continue;
      final part =
          (light - _tintKnots[i - 1]) / (_tintKnots[i] - _tintKnots[i - 1]);
      return tint[(i - 1) * 2 + axis] * (1 - part) + tint[i * 2 + axis] * part;
    }
    return tint[(_tintKnots.length - 1) * 2 + axis];
  }

  /// 0~1 값의 LUT. R이 가장 빨리 변한다.
  Float32List sampleGrid(int dim) {
    final out = Float32List(dim * dim * dim * 3);
    final last = (dim - 1).toDouble();
    var i = 0;
    for (var b = 0; b < dim; b++) {
      for (var g = 0; g < dim; g++) {
        for (var r = 0; r < dim; r++) {
          final color = apply(RgbColor(r / last, g / last, b / last));
          out[i++] = color.r;
          out[i++] = color.g;
          out[i++] = color.b;
        }
      }
    }
    return out;
  }

  /// 필터로 저장하는 float16 LUT.
  Uint8List buildLut({int dim = customLutDim}) {
    final grid = sampleGrid(dim);
    final out = Uint16List(grid.length);
    for (var i = 0; i < grid.length; i++) {
      out[i] = floatToHalf(grid[i]);
    }
    return out.buffer.asUint8List();
  }
}

List<double> _weightedMean(List<List<double>> rows, List<double> weights) => [
      for (var i = 0; i < rows.first.length; i++)
        [for (var s = 0; s < rows.length; s++) weights[s] * rows[s][i]]
            .reduce((a, b) => a + b),
    ];

/// 장면 때문일 수 있는 차이를 뺀 톤. 사진이 적을수록 약해진다.
ToneValues _carefulTone(List<double> mean, List<double> weights) {
  final effective = 1 / weights.fold(0.0, (sum, w) => sum + w * w);
  final system = List.generate(_features, (i) {
    return List.generate(_features, (j) {
      final at = i * _features + j;
      final value = kToneLookCovariance[at] +
          _sceneWeight * kToneSceneCovariance[at] / effective;
      return i == j ? value * (1 + _ridge) : value;
    });
  });
  final solved = _solve(system,
      [for (var i = 0; i < _features; i++) mean[i] - kToneFeatureMean[i]]);
  final params = List.generate(_params, (p) {
    var value = 0.0;
    for (var i = 0; i < _features; i++) {
      value += solved[i] * kToneCrossCovariance[i * _params + p];
    }
    return value;
  });
  return ToneValues(
    curve: [
      for (var i = 0; i < _outputKnots; i++)
        _lerpKnots(_curveKnots, params, i / (_outputKnots - 1)),
    ],
    saturation: params[12],
    pull: const [0, 0],
    tint: [
      for (var k = 0; k < 3; k++) ...[params[6 + k], params[9 + k]],
    ],
  );
}

/// 무보정 사진의 평균적인 밝기와 색을 참조 사진 쪽으로 [share]만큼 옮긴 톤.
ToneValues _literalTone(
  List<double> mean,
  List<double> shape,
  ({double light, double spread, double tint}) share,
) {
  final count = _lightQuantiles.length;
  final lights = [
    for (var i = 0; i < count; i++) mean[i] - kPlainToneFeatures[i],
  ];
  final knots = [0.0, ...kPlainToneFeatures.take(count), 1.0];
  final changes = [lights.first * 0.8, ...lights, lights.last * 0.6];

  final tint = <double>[];
  for (var k = 0; k < 3; k++) {
    double at(int axis) {
      final i = k * 2 + axis;
      return (shape[i] - kPlainBandColors[i]) * _bandShare +
          (mean[count + i] - kPlainToneFeatures[count + i]) * (1 - _bandShare);
    }

    final a = at(0), b = at(1);
    final size = math.max(math.sqrt(a * a + b * b), 1e-9);
    final scale = math.min(1, _tintLimit / size) * share.tint;
    tint
      ..add(a * scale)
      ..add(b * scale);
  }

  final move = _spreadTransport(
    (kPlainSpread[0], kPlainSpread[1], kPlainSpread[2]),
    (shape[6], shape[7], shape[8]),
  );
  return ToneValues(
    curve: [
      for (var i = 0; i < _outputKnots; i++)
        _lerpKnots(knots, changes, i / (_outputKnots - 1)) * share.light,
    ],
    saturation: ((move.$1 + move.$3) / 2 - 1) * share.spread,
    pull: [(move.$1 - move.$3) / 2 * share.spread, move.$2 * share.spread],
    tint: tint,
  );
}

/// 대칭 2x2 행렬 (aa, ab, bb).
typedef _Symmetric = (double, double, double);

/// 색이 퍼진 모양을 [plain]에서 [reference]로 옮기는 행렬(가우시안 최적 수송).
_Symmetric _spreadTransport(_Symmetric plain, _Symmetric reference) {
  const floor = 2e-5;
  _Symmetric lift(_Symmetric m) => (m.$1 + floor, m.$2, m.$3 + floor);
  double root(double value) => math.sqrt(math.max(value, 1e-12));
  final half = _mapEigen(lift(plain), root);
  final inverse = _mapEigen(half, (value) => 1 / value);
  final middle = _mapEigen(_sandwich(half, lift(reference)), root);
  return _mapEigen(_sandwich(inverse, middle),
      (value) => value.clamp(_pullLow, _pullHigh).toDouble());
}

/// 고윳값마다 [change]를 적용한 행렬.
_Symmetric _mapEigen(_Symmetric m, double Function(double value) change) {
  final center = (m.$1 + m.$3) / 2, half = (m.$1 - m.$3) / 2;
  final radius = math.sqrt(half * half + m.$2 * m.$2);
  final high = change(center + radius), low = change(center - radius);
  final mean = (high + low) / 2;
  if (radius < 1e-15) return (mean, 0, mean);
  final spread = (high - low) / 2 / radius;
  return (mean + spread * half, spread * m.$2, mean - spread * half);
}

/// [outer] · [inner] · [outer]
_Symmetric _sandwich(_Symmetric outer, _Symmetric inner) {
  final (a, b, c) = outer;
  final (x, y, z) = inner;
  final p = a * x + b * y, q = a * y + b * z;
  final r = b * x + c * y, s = b * y + c * z;
  return (p * a + q * b, p * b + q * c, r * b + s * c);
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

/// 밝기 곡선. 계조가 뭉개지거나 튀지 않게 기울기를 제한하고 변화만 부드럽게 한다.
Float64List _buildCurve(List<double> change) {
  const step = 1 / (_outputKnots - 1);
  double at(int i) => i * step + change[i];
  final limited = [0.0];
  for (var i = 1; i < _outputKnots; i++) {
    limited.add(limited.last +
        ((at(i) - at(i - 1)) / step).clamp(_slopeLow, _slopeHigh) * step);
  }
  const middle = _outputKnots ~/ 2;
  final shift = at(middle) - limited[middle];
  final knots = [for (var i = 0; i < _outputKnots; i++) i * step];
  final moved = [
    for (var i = 0; i < _outputKnots; i++) limited[i] + shift - knots[i],
  ];
  final raw = [
    for (var i = 0; i <= _curveSteps; i++)
      _lerpKnots(knots, moved, i / _curveSteps),
  ];

  final kernel = [
    for (var o = -4 * _smooth; o <= 4 * _smooth; o++)
      math.exp(-0.5 * o * o / (_smooth * _smooth)),
  ];
  final total = kernel.reduce((a, b) => a + b);
  final curve = Float64List(_curveSteps + 1);
  var highest = double.negativeInfinity;
  for (var i = 0; i <= _curveSteps; i++) {
    var smooth = 0.0;
    for (var k = 0; k < kernel.length; k++) {
      smooth +=
          kernel[k] * raw[(i + k - 4 * _smooth).clamp(0, _curveSteps).toInt()];
    }
    highest = math.max(highest, i / _curveSteps + smooth / total);
    curve[i] = highest.clamp(0.0, 1.0);
  }
  return curve;
}

/// [knots] 위치의 값을 직선으로 이어 읽는다. 바깥은 끝값을 유지한다.
double _lerpKnots(List<double> knots, List<double> values, double position) {
  if (position <= knots.first) return values.first;
  for (var i = 1; i < knots.length; i++) {
    if (position > knots[i]) continue;
    final part = (position - knots[i - 1]) / (knots[i] - knots[i - 1]);
    return values[i - 1] * (1 - part) + values[i] * part;
  }
  return values[knots.length - 1];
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
