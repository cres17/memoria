import 'dart:math' as math;
import 'dart:typed_data';

import 'camera_look.dart';
import 'camera_texture.dart';
import 'color_utils.dart';
import 'custom_lut_core.dart';
import 'reference_tone_prior.dart';
import 'reference_tone_sample.dart';
import 'tone_math.dart';
import 'tone_transport.dart';

export 'camera_look.dart';
export 'camera_texture.dart';
export 'reference_tone_sample.dart';

// 참조 사진 한 장부터 여러 장까지의 톤을 LUT로 옮긴다.
//
// 사진의 색은 "원래 장면의 색 + 보정"이라 둘을 완전히 나눌 수 없다. 어디까지 담고 싶은지는
// 사용자만 알기 때문에 장면의 색을 뺀 톤, 기본 세기, '사진 그대로'로 읽어 두고 고르게 한다.
// 읽는 방법은 tone_transport.dart에 있다. 기준 구현은 ml_pipeline/reference_tone.py다.

const int _features = ReferenceToneSample.featureCount;
const _distanceShrink = 0.3;
const _distanceLimit = 1.05;
const _leadWeight = 3.0;
const _monoLow = 0.35, _monoHigh = 0.65;
const _monoTintCount = 17;

/// 검정과 흰색의 휘도 차이는 이만큼 남기고, 이웃한 회색 단계(1/64)의 차이는 이보다 키우지 않는다.
const _neutralRange = 0.57, _neutralStep = 0.19;

/// 참조 사진 한 장을 어떻게 쓸지.
enum ReferenceRole {
  /// 다른 사진과 고르게 섞는다.
  even,

  /// 톤이 달라도 가장 많이 반영한다.
  lead,

  /// 밝기와 대비만 가져온다.
  lightOnly,

  /// 색만 가져온다.
  colorOnly,

  /// 쓰지 않는다.
  off,
}

/// 톤을 항목별로 얼마나 담고, 그 위에서 무엇을 더 조절할지.
///
/// 담는 정도는 0이 담지 않음, 1이 기본, 2가 사진 그대로다. 직접 조절은 -1부터 1까지다.
/// [toneOnly]면 장면의 색을 빼고 톤만 담는다. 이때 1은 읽은 그대로, 2는 두 배로 진하게다.
class ToneMix {
  static const double max = 2;

  /// 밝기와 대비
  final double light;

  /// 색조와 색 배합
  final double color;

  /// 색의 진하기. 흑백 사진에서는 색을 얼마나 뺄지다.
  final double saturation;

  final double brightness, contrast, warmth;

  /// 입자, 선명한 정도 같은 질감. 0이면 색만 담고, 1이면 잰 그대로 담는다.
  final double texture;

  final bool toneOnly;

  const ToneMix({
    this.light = 1,
    this.color = 1,
    this.saturation = 1,
    this.brightness = 0,
    this.contrast = 0,
    this.warmth = 0,
    this.texture = 1,
    this.toneOnly = false,
  });

  factory ToneMix.fromJson(Map<String, dynamic> json) {
    double read(String key, double fallback, double low, double high) {
      final value = json[key];
      return value is num && value.isFinite
          ? value.toDouble().clamp(low, high)
          : fallback;
    }

    return ToneMix(
      light: read('light', 1, 0, max),
      color: read('color', 1, 0, max),
      saturation: read('saturation', 1, 0, max),
      brightness: read('brightness', 0, -1, 1),
      contrast: read('contrast', 0, -1, 1),
      warmth: read('warmth', 0, -1, 1),
      texture: read('texture', 1, 0, max),
      toneOnly: json['toneOnly'] == true,
    );
  }

  /// 세 항목을 모두 [amount]만큼 담는다. 직접 조절한 값은 그대로 둔다.
  ToneMix withLevel(double amount, {bool toneOnly = false}) => copyWith(
        light: amount,
        color: amount,
        saturation: amount,
        toneOnly: toneOnly,
      );

  bool isLevel(double amount, {bool toneOnly = false}) =>
      this.toneOnly == toneOnly &&
      light == amount &&
      color == amount &&
      saturation == amount;

  bool get isAdjusted => brightness != 0 || contrast != 0 || warmth != 0;

  ToneMix copyWith({
    double? light,
    double? color,
    double? saturation,
    double? brightness,
    double? contrast,
    double? warmth,
    double? texture,
    bool? toneOnly,
  }) =>
      ToneMix(
        light: light ?? this.light,
        color: color ?? this.color,
        saturation: saturation ?? this.saturation,
        brightness: brightness ?? this.brightness,
        contrast: contrast ?? this.contrast,
        warmth: warmth ?? this.warmth,
        texture: texture ?? this.texture,
        toneOnly: toneOnly ?? this.toneOnly,
      );

  Map<String, Object> toJson() => {
        'light': light,
        'color': color,
        'saturation': saturation,
        'brightness': brightness,
        'contrast': contrast,
        'warmth': warmth,
        'texture': texture,
        'toneOnly': toneOnly,
      };

  @override
  bool operator ==(Object other) =>
      other is ToneMix &&
      other.light == light &&
      other.color == color &&
      other.saturation == saturation &&
      other.brightness == brightness &&
      other.contrast == contrast &&
      other.warmth == warmth &&
      other.texture == texture &&
      other.toneOnly == toneOnly;

  @override
  int get hashCode => Object.hash(light, color, saturation, brightness,
      contrast, warmth, texture, toneOnly);
}

/// 참조 사진들에서 읽은 톤. [look]으로 담는 정도를 정해 필터로 만든다.
class ReferenceTone {
  /// 장면의 색을 빼고 조심스럽게 읽은 톤.
  final ToneField careful;

  /// 기본 세기의 톤.
  final ToneField balanced;

  /// 장면의 색까지 사진 그대로 담은 톤.
  final ToneField full;

  /// 사진별 반영 비율. 합은 1이다.
  final List<double> weights;

  /// 나머지 사진과의 톤 거리. 1 안팎이면 장면 차이로 설명되고, 클수록 톤이 다르다.
  final List<double> distances;

  /// 톤이 뚜렷하게 달라 적게 반영하는 사진의 순번.
  final List<int> outliers;

  /// 흑백·단색조로 만들 정도(0~1).
  final double monochrome;

  /// 쓰는 사진 절반 넘게 원본에 적혀 있고, 사진의 색도 그렇게 보이는 카메라 톤.
  final CameraLook? recordedLook;

  /// 사진들에서 읽은 질감. 재지 않았거나 잴 만큼 큰 사진이 없으면 null이다.
  final CameraTexture? texture;

  /// 단색조에서 밝기마다 도는 색. (a, b)가 번갈아 [_monoTintCount]쌍 들어 있다.
  final Float64List _monoTint;

  ReferenceTone._({
    required this.careful,
    required this.balanced,
    required this.full,
    required this.weights,
    required this.distances,
    required this.outliers,
    required this.monochrome,
    required this.recordedLook,
    required this.texture,
    required Float64List monoTint,
  }) : _monoTint = monoTint;

  /// [roles]는 사진마다 사용자가 고른 쓰임이다. 고르지 않았으면 모두 고르게 섞는다.
  factory ReferenceTone.estimate(
    List<ReferenceToneSample> samples, {
    List<ReferenceRole>? roles,
  }) {
    if (samples.isEmpty) throw ArgumentError('samples cannot be empty');
    final role = roles ?? List.filled(samples.length, ReferenceRole.even);
    final used = [
      for (var i = 0; i < samples.length; i++)
        if (role[i] != ReferenceRole.off) i,
    ];
    final distances = List<double>.filled(samples.length, 0);
    final among = _sceneDistances([for (final i in used) samples[i].features]);
    for (var i = 0; i < used.length; i++) {
      distances[used[i]] = among[i];
    }
    final trust = [
      for (final d in distances)
        math.min(
            1.0, math.pow(_distanceLimit / math.max(d, 1e-9), 2).toDouble()),
    ];
    List<double> share(ReferenceRole only) => _normalize([
          for (var i = 0; i < samples.length; i++)
            switch (role[i]) {
              ReferenceRole.even => trust[i],
              ReferenceRole.lead => _leadWeight,
              final chosen => chosen == only ? 1.0 : 0.0,
            },
        ]);

    final light = share(ReferenceRole.lightOnly);
    final color = share(ReferenceRole.colorOnly);
    final weights = _normalize(
        [for (var i = 0; i < light.length; i++) light[i] + color[i]]);

    var (:careful, :balanced, :full, :look) = _absorb(samples, color);
    if (role.any(
        (r) => r == ReferenceRole.lightOnly || r == ReferenceRole.colorOnly)) {
      final lit = _absorb(samples, light);
      careful = careful.withLightOf(lit.careful);
      balanced = balanced.withLightOf(lit.balanced);
      full = full.withLightOf(lit.full);
    }

    var mono = 0.0;
    for (var i = 0; i < samples.length; i++) {
      if (color[i] > 0) mono += color[i] * samples[i].monochrome;
    }
    final monochrome =
        ((mono - _monoLow) / (_monoHigh - _monoLow)).clamp(0.0, 1.0);
    final most = [for (final i in used) trust[i]].fold(0.0, math.max);
    return ReferenceTone._(
      careful: careful,
      balanced: balanced,
      full: full,
      weights: weights,
      distances: distances,
      outliers: [
        for (final i in used)
          if (role[i] == ReferenceRole.even && trust[i] < 0.6 * most) i,
      ],
      monochrome: monochrome,
      recordedLook:
          used.where((i) => samples[i].recordedLook == look).length * 2 >
                  used.length
              ? look
              : null,
      texture: _blendTexture(samples, weights),
      monoTint: monochrome == 0
          ? Float64List(_monoTintCount * 2)
          : _tintByLight(samples, color),
    );
  }

  /// 완전한 흑백이 아니라 색이 도는 단색조(세피아)다.
  bool get isTintedMonochrome {
    if (monochrome == 0) return false;
    for (var i = 1; i < _monoTint.length; i += 2) {
      if (_monoTint[i].abs() > 0.01) return true;
    }
    return false;
  }

  /// [mix]만큼 담은 필터.
  ToneLook look([ToneMix mix = const ToneMix()]) {
    double level(int at, double amount) {
      if (mix.toneOnly) return careful.values[at] * amount;
      return amount <= 1
          ? balanced.values[at] * amount
          : balanced.values[at] * (2 - amount) + full.values[at] * (amount - 1);
    }

    final change = Float64List(toneNodes * 3);
    for (var node = 0; node < toneNodes; node++) {
      final at = node * ToneField.channels;
      var radialA = level(at + 3, mix.saturation);
      var radialB = level(at + 4, mix.saturation);
      if (mix.toneOnly) {
        // 두 배로 담으면 색이 빠지는 톤이 반대 색으로 넘어간다. 무채색에서 멈춘다.
        final a = toneFirstA + node ~/ toneBs % toneAs * toneColorStep;
        final b = toneFirstB + node % toneBs * toneColorStep;
        if (radialA * a + radialB * b < -(a * a + b * b)) {
          radialA = -a;
          radialB = -b;
        }
      }
      change[node * 3] = level(at, mix.light);
      change[node * 3 + 1] = level(at + 1, mix.color) + radialA;
      change[node * 3 + 2] = level(at + 2, mix.color) + radialB;
    }
    final tint = mix.color <= 1 ? mix.color : 1 + (mix.color - 1) / 2;
    final look = ToneLook._(
      change,
      monochrome * math.min(1, mix.saturation),
      Float64List.fromList([for (final value in _monoTint) value * tint]),
      mix,
    );
    // 거의 한 가지 밝기뿐인 사진을 끝까지 담으면 흑백 차이가 사라진다. 그 앞에서 멈춘다.
    for (var i = 0; i < 12 && !look._isEven; i++) {
      for (var k = 0; k < change.length; k++) {
        change[k] *= 0.85;
      }
    }
    return look;
  }

  /// 저장 기록에 쓰는 요약. 사진이나 경로는 들어가지 않는다.
  Map<String, dynamic> toJson() => {
        'inputReferenceCount': weights.length,
        'weights': weights,
        'distances': distances,
        'outlierReferenceCount': outliers.length,
        'monochrome': monochrome,
      };

  static const double _format = 1, _formatWithTexture = 2;
  static const int _storedLength =
      2 + _monoTintCount * 2 + toneNodes * ToneField.channels * 3;

  /// 나중에 사진 없이 다시 조절할 수 있게 읽어 둔 톤을 저장한다. 사진 정보는 들어가지 않는다.
  Uint8List toBytes() => Float32List.fromList([
        texture == null ? _format : _formatWithTexture,
        monochrome,
        ..._monoTint,
        ...careful.values,
        ...balanced.values,
        ...full.values,
        ...?texture?.toValues(),
      ]).buffer.asUint8List();

  /// [toBytes]로 저장한 톤을 읽는다. 알 수 없는 형식이면 null이다.
  static ReferenceTone? fromBytes(Uint8List bytes) {
    if (bytes.length % 4 != 0 || bytes.length < _storedLength * 4) return null;
    final values = Uint8List.fromList(bytes).buffer.asFloat32List();
    final more = switch (values[0]) {
      _format => 0,
      _formatWithTexture => CameraTexture.valueCount,
      _ => null,
    };
    if (more == null ||
        values.length != _storedLength + more ||
        values.any((value) => !value.isFinite)) {
      return null;
    }
    const start = 2 + _monoTintCount * 2;
    const size = toneNodes * ToneField.channels;
    ToneField field(int from) => ToneField(Float64List.fromList(
        Float32List.sublistView(values, from, from + size)));
    return ReferenceTone._(
      careful: field(start),
      balanced: field(start + size),
      full: field(start + size * 2),
      weights: const [],
      distances: const [],
      outliers: const [],
      monochrome: values[1],
      recordedLook: null,
      texture: more == 0
          ? null
          : CameraTexture.fromValues(
              [...Float32List.sublistView(values, _storedLength)]),
      monoTint: Float64List.fromList(Float32List.sublistView(values, 2, start)),
    );
  }
}

/// 담을 정도까지 정해진 톤. 색 하나를 바꾸거나 LUT로 굽는다.
class ToneLook {
  final Float64List _change;

  /// 흑백·단색조로 바꾸는 비율(0~1).
  final double monochrome;

  final Float64List _monoTint;
  final ToneMix _mix;

  ToneLook._(this._change, this.monochrome, this._monoTint, this._mix);

  RgbColor apply(RgbColor rgb) {
    final lab = rgbToOklab(rgb);
    final (dl, da, db) = readToneGrid(_change, lab.l, lab.a, lab.b);
    var light = (lab.l + dl).clamp(0.0, 1.0);
    var a = lab.a + da, b = lab.b + db;
    if (monochrome > 0) {
      final at = light * (_monoTintCount - 1);
      final low = math.min(at.toInt(), _monoTintCount - 2);
      final part = at - low;
      double tint(int axis) =>
          _monoTint[low * 2 + axis] * (1 - part) +
          _monoTint[low * 2 + 2 + axis] * part;
      a = a * (1 - monochrome) + tint(0) * monochrome;
      b = b * (1 - monochrome) + tint(1) * monochrome;
    }
    if (_mix.isAdjusted) {
      light += _mix.brightness * 0.5 * light * (1 - light);
      light += _mix.contrast * 1.4 * (light - 0.55) * light * (1 - light);
      final warm = _mix.warmth * (0.4 + 2.4 * light * (1 - light));
      a += warm * 0.008;
      b += warm * 0.035;
    }
    return oklabToRgbInGamut(OklabColor(light, a, b), rgb);
  }

  /// 회색이 어두운 쪽부터 끊기지 않고 밝아지고, 검정과 흰색이 충분히 떨어져 있는지.
  bool get _isEven {
    double luma(double value) {
      final color = apply(RgbColor(value, value, value));
      return 0.2126 * color.r + 0.7152 * color.g + 0.0722 * color.b;
    }

    final first = luma(0);
    var previous = first;
    for (var i = 1; i <= 64; i++) {
      final next = luma(i / 64);
      final rise = next - previous;
      if (rise < -0.0005 || rise > _neutralStep) return false;
      previous = next;
    }
    return previous - first >= _neutralRange;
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

CameraTexture? _blendTexture(
  List<ReferenceToneSample> samples,
  List<double> weights,
) {
  final measured = [
    for (var i = 0; i < samples.length; i++)
      if (samples[i].texture case final texture?) (texture, weights[i]),
  ];
  return CameraTexture.blend(
    [for (final (texture, _) in measured) texture],
    [for (final (_, weight) in measured) weight],
  );
}

/// 쓸 사진이 하나도 없으면 아무것도 바꾸지 않는다.
AbsorbedTone _absorb(
  List<ReferenceToneSample> samples,
  List<double> weights,
) =>
    weights.every((weight) => weight == 0)
        ? (
            careful: ToneField.none(),
            balanced: ToneField.none(),
            full: ToneField.none(),
            look: null,
          )
        : absorbTone(samples, weights);

List<double> _normalize(List<double> values) {
  final total = values.fold(0.0, (sum, value) => sum + value);
  return total == 0 ? values : [for (final value in values) value / total];
}

List<double> _sceneDistances(List<List<double>> features) {
  final count = features.length;
  if (count < 3) return List.filled(count, 0);
  final covariance = ToneCovariance(_features, (i, j) {
    final value = kToneSceneCovariance[i * _features + j];
    return i == j ? value : value * (1 - _distanceShrink);
  });
  return List.generate(count, (i) {
    final delta = List.generate(_features, (f) {
      final others = [
        for (var o = 0; o < count; o++)
          if (o != i) features[o][f],
      ]..sort();
      final center = count > 3 ? toneQuantile(others, 0.5) : toneMean(others);
      return features[i][f] - center;
    });
    return math.sqrt(
        covariance.squaredDistance(delta) / _features / (1 + 1 / (count - 1)));
  });
}

/// 단색 사진에서는 밝기별 색을 추정할 필요 없이 그대로 읽는다.
Float64List _tintByLight(
  List<ReferenceToneSample> samples,
  List<double> weights,
) {
  final total = List<double>.filled(_monoTintCount, 0.02);
  final sums = Float64List(_monoTintCount * 2);
  var meanA = 0.0, meanB = 0.0;
  for (var s = 0; s < samples.length; s++) {
    final lab = samples[s].lab;
    final share = weights[s] / samples[s].length;
    if (share == 0) continue;
    for (var i = 0; i < lab.length; i += 3) {
      meanA += share * lab[i + 1];
      meanB += share * lab[i + 2];
      for (var c = 0; c < _monoTintCount; c++) {
        final weight = share * toneBell(lab[i], c / (_monoTintCount - 1), 0.05);
        total[c] += weight;
        sums[c * 2] += weight * lab[i + 1];
        sums[c * 2 + 1] += weight * lab[i + 2];
      }
    }
  }
  for (var c = 0; c < _monoTintCount; c++) {
    sums[c * 2] = (sums[c * 2] + 0.02 * meanA) / total[c];
    sums[c * 2 + 1] = (sums[c * 2 + 1] + 0.02 * meanB) / total[c];
  }
  return sums;
}
