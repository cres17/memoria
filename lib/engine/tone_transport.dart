import 'dart:math' as math;
import 'dart:typed_data';

import 'reference_tone_prior.dart';
import 'reference_tone_sample.dart';
import 'tone_math.dart';

// 참조 사진의 톤을 Oklab 격자 위의 색 이동량으로 바꾼다.
//
// 1. 조심스러운 추정: 장면 때문일 수 있는 차이를 빼고 남은 보정만 되짚는다.
// 2. 가까운 색끼리 옮기기: 1을 입힌 보통 사진의 색들을 참조 사진에 있는 가까운 색 쪽으로 당긴다.
//    밝기를 먼저 맞추고 비슷한 밝기끼리 색을 맞춘다. 참조에 비슷한 색이 없으면 그대로 둔다. 숲
//    사진으로 만들어도 파란 하늘은 파랗게 남는다.
//
// ml_pipeline/reference_tone.py와 같은 계산이다.

/// 격자의 칸 수. 밝기는 0.1, 색(a, b)은 0.05 간격이다.
const int toneLights = 11, toneAs = 12, toneBs = 12;
const int toneNodes = toneLights * toneAs * toneBs;
const double toneFirstA = -0.25, toneFirstB = -0.35, toneColorStep = 0.05;
const int _neutralA = 5, _neutralB = 7;

int toneNode(int light, int a, int b) => (light * toneAs + a) * toneBs + b;

const _curveKnots = [0.0, 0.2, 0.4, 0.6, 0.8, 1.0];
const _tintKnots = [0.2, 0.5, 0.85];
const int _features = ReferenceToneSample.featureCount;
const int _params = 13;
const _sceneWeight = 2.0;
const _ridge = 0.01;
const _curveSteps = 256;
const _curveSmooth = 6;
const _slopeLow = 0.3, _slopeHigh = 2.4;

/// 넓이가 이보다 작은 색은 버린다.
const _paletteFloor = 2e-4;

/// 옮길 때 가깝다고 볼 폭과, 밝기 차이를 색 차이의 몇 배로 칠지. 색을 맞출 때는 밝기가 비슷한
/// 것끼리 본다.
typedef _Step = ({double width, double lightScale});
const _Step _lightStep = (width: 0.08, lightScale: 0.5);
const _Step _colorStep = (width: 0.06, lightScale: 1.5);

/// 짝을 짓는 세기. 1이면 아무리 멀어도 짝을 지어 옮긴다.
const _slack = 0.875;
const _rounds = 40;

/// 기본 세기와 '사진 그대로'에서 2단계를 진행하는 비율.
const _shares = [0.45, 1.0];

const _skinHue = 58.0, _skinTurn = 11.0, _vividTurn = 32.0;
const _skinChromaLow = 0.6, _skinChromaHigh = 1.5;

/// 입힐 톤. 격자의 칸마다 달라지는 양을 밝기, 색감(a, b), 채도(a, b) 순서로 담는다.
class ToneField {
  static const int channels = 5;

  final Float64List values;

  const ToneField(this.values);

  ToneField.none() : values = Float64List(toneNodes * channels);

  /// 무채색의 밝기가 밝기 0부터 1까지 0.1 간격으로 달라지는 양.
  List<double> get neutralCurve => [
        for (var i = 0; i < toneLights; i++) at(i, _neutralA, _neutralB, 0),
      ];

  double at(int light, int a, int b, int channel) =>
      values[toneNode(light, a, b) * channels + channel];

  /// 밝기는 [light]에서, 색은 이 톤에서 가져온다.
  ToneField withLightOf(ToneField light) {
    final out = Float64List.fromList(values);
    for (var i = 0; i < out.length; i += channels) {
      out[i] = light.values[i];
    }
    return ToneField(out);
  }

  /// 옮긴 뒤의 색을 달라지는 양으로 바꾸고, 색 변화를 색감과 채도로 나눈다.
  factory ToneField._of(Float64List moved) {
    final out = Float64List(toneNodes * channels);
    for (var a = 0; a < toneAs; a++) {
      for (var b = 0; b < toneBs; b++) {
        final levels = _limitRise([
          for (var i = 0; i < toneLights; i++) moved[toneNode(i, a, b) * 3],
        ]);
        for (var i = 0; i < toneLights; i++) {
          moved[toneNode(i, a, b) * 3] = levels[i].clamp(0.0, 1.0);
        }
      }
    }
    for (var i = 0; i < toneLights; i++) {
      final neutral = toneNode(i, _neutralA, _neutralB) * 3;
      final tintA = moved[neutral + 1], tintB = moved[neutral + 2];
      for (var a = 0; a < toneAs; a++) {
        for (var b = 0; b < toneBs; b++) {
          final node = toneNode(i, a, b);
          final pa = toneFirstA + a * toneColorStep;
          final pb = toneFirstB + b * toneColorStep;
          final size = math.max(math.sqrt(pa * pa + pb * pb), 1e-9);
          final da = moved[node * 3 + 1] - pa, db = moved[node * 3 + 2] - pb;
          // 무채색에 얹는 색을 뺀 나머지에서 바깥쪽(진해지는 방향) 성분만 채도다.
          final outward = ((da - tintA) * pa + (db - tintB) * pb) / size;
          final sa = outward * pa / size, sb = outward * pb / size;
          out[node * channels] = moved[node * 3] - i / (toneLights - 1);
          out[node * channels + 1] = da - sa;
          out[node * channels + 2] = db - sb;
          out[node * channels + 3] = sa;
          out[node * channels + 4] = sb;
        }
      }
    }
    return ToneField(out);
  }
}

/// [weights]로 섞은 참조 사진의 톤. 앞은 기본 세기, 뒤는 사진 그대로다.
(ToneField, ToneField) absorbTone(
  List<ReferenceToneSample> samples,
  List<double> weights,
) {
  final careful = _CarefulTone.estimate(samples, weights);
  final plain = _Palette.plain().map(careful.move);
  final target = _Palette.of(samples, weights);

  // 밝기와 색을 한 번에 옮기면 노을의 밝은 주황이 중간 밝기의 푸른빛과 섞여 사라진다.
  final light = _Mover(plain, target, _lightStep);
  final lit = plain.map((color) => (
        (color.$1 + light.move(color).$1).clamp(0.0, 1.0),
        color.$2,
        color.$3,
      ));
  final colors = _Mover(lit, target, _colorStep);

  final after = [for (final _ in _shares) Float64List(toneNodes * 3)];
  for (var i = 0; i < toneLights; i++) {
    for (var a = 0; a < toneAs; a++) {
      for (var b = 0; b < toneBs; b++) {
        final node = (
          i / (toneLights - 1),
          toneFirstA + a * toneColorStep,
          toneFirstB + b * toneColorStep,
        );
        final start = careful.move(node);
        final rise = light.move(start).$1;
        final (_, da, db) = colors
            .move(((start.$1 + rise).clamp(0.0, 1.0), start.$2, start.$3));
        final at = toneNode(i, a, b) * 3;
        for (var s = 0; s < _shares.length; s++) {
          final share = _shares[s];
          final color = _limitTurn(node, (
            (start.$1 + share * rise).clamp(0.0, 1.0),
            start.$2 + share * da,
            start.$3 + share * db,
          ));
          after[s][at] = color.$1;
          after[s][at + 1] = color.$2;
          after[s][at + 2] = color.$3;
        }
      }
    }
  }
  return (ToneField._of(after[0]), ToneField._of(after[1]));
}

typedef _Lab = (double, double, double);

/// 장면 때문일 수 있는 차이를 뺀 톤. 사진이 적을수록 약해진다.
class _CarefulTone {
  final Float64List curve;
  final List<double> tintA, tintB;
  final double saturation;

  const _CarefulTone(this.curve, this.tintA, this.tintB, this.saturation);

  factory _CarefulTone.estimate(
    List<ReferenceToneSample> samples,
    List<double> weights,
  ) {
    final effective = 1 / weights.fold(0.0, (sum, w) => sum + w * w);
    final system = List.generate(_features, (i) {
      return List.generate(_features, (j) {
        final at = i * _features + j;
        final value = kToneLookCovariance[at] +
            _sceneWeight * kToneSceneCovariance[at] / effective;
        return i == j ? value * (1 + _ridge) : value;
      });
    });
    final solved = toneSolve(system, [
      for (var i = 0; i < _features; i++)
        [
              for (var s = 0; s < samples.length; s++)
                if (weights[s] > 0) weights[s] * samples[s].features[i],
            ].reduce((a, b) => a + b) -
            kToneFeatureMean[i],
    ]);
    final params = List.generate(_params, (p) {
      var value = 0.0;
      for (var i = 0; i < _features; i++) {
        value += solved[i] * kToneCrossCovariance[i * _params + p];
      }
      return value;
    });
    return _CarefulTone(
      _buildCurve(params.sublist(0, 6)),
      params.sublist(6, 9),
      params.sublist(9, 12),
      params[12],
    );
  }

  _Lab move(_Lab color) {
    final (light, a, b) = color;
    return (
      toneTable(curve, light),
      a * (1 + saturation) + toneLerp(_tintKnots, tintA, light),
      b * (1 + saturation) + toneLerp(_tintKnots, tintB, light),
    );
  }

  /// [change]는 밝기 여섯 군데에서 달라지는 양이다. 변화만 부드럽게 해서 곡선으로 만든다.
  static Float64List _buildCurve(List<double> change) {
    final knots = [for (var i = 0; i < toneLights; i++) i / (toneLights - 1)];
    final levels = _limitRise(
        [for (final knot in knots) knot + toneLerp(_curveKnots, change, knot)]);
    final moved = [for (var i = 0; i < toneLights; i++) levels[i] - knots[i]];
    final raw = [
      for (var i = 0; i <= _curveSteps; i++)
        toneLerp(knots, moved, i / _curveSteps),
    ];
    const reach = 4 * _curveSmooth;
    final kernel = [
      for (var o = -reach; o <= reach; o++)
        math.exp(-0.5 * o * o / (_curveSmooth * _curveSmooth)),
    ];
    final total = kernel.reduce((a, b) => a + b);
    final curve = Float64List(_curveSteps + 1);
    var highest = double.negativeInfinity;
    for (var i = 0; i <= _curveSteps; i++) {
      var smooth = 0.0;
      for (var k = 0; k < kernel.length; k++) {
        smooth += kernel[k] * raw[(i + k - reach).clamp(0, _curveSteps)];
      }
      highest = math.max(highest, i / _curveSteps + smooth / total);
      curve[i] = highest.clamp(0.0, 1.0);
    }
    return curve;
  }
}

/// 계조가 뭉개지거나 튀지 않게, 밝기 0.1마다 오르는 폭을 제한한다. 가운데 밝기는 지킨다.
List<double> _limitRise(List<double> levels) {
  final out = [0.0];
  for (var i = 1; i < levels.length; i++) {
    out.add(out.last +
        ((levels[i] - levels[i - 1]) * 10).clamp(_slopeLow, _slopeHigh) / 10);
  }
  final shift = levels[5] - out[5];
  return [for (final value in out) value + shift];
}

/// 비슷한 것끼리 묶은 색들. 한 줄은 색 (L, a, b)와 넓이다.
class _Palette {
  final Float64List rows;

  const _Palette(this.rows);

  int get length => rows.length ~/ 4;

  factory _Palette.plain() => _Palette(Float64List.fromList(kPlainPalette));

  factory _Palette.of(
    List<ReferenceToneSample> samples,
    List<double> weights,
  ) {
    final cells = <int, Float64List>{};
    for (var s = 0; s < samples.length; s++) {
      if (weights[s] == 0) continue;
      samples[s].cells.forEach((key, cell) {
        final sum = cells[key] ??= Float64List(4);
        for (var c = 0; c < 4; c++) {
          sum[c] += weights[s] * cell[c];
        }
      });
    }
    final kept = [
      for (final key in cells.keys.toList()..sort())
        if (cells[key]![3] > _paletteFloor) cells[key]!,
    ];
    final total = kept.fold(0.0, (sum, cell) => sum + cell[3]);
    return _Palette(Float64List.fromList([
      for (final cell in kept) ...[
        cell[0] / cell[3],
        cell[1] / cell[3],
        cell[2] / cell[3],
        cell[3] / total,
      ],
    ]));
  }

  _Palette map(_Lab Function(_Lab color) move) {
    final out = Float64List.fromList(rows);
    for (var i = 0; i < rows.length; i += 4) {
      final color = move((rows[i], rows[i + 1], rows[i + 2]));
      out[i] = color.$1;
      out[i + 1] = color.$2;
      out[i + 2] = color.$3;
    }
    return _Palette(out);
  }
}

/// [source]를 [target]으로 옮기는 방법. 색을 넣으면 옮길 양이 나온다.
///
/// 모든 색을 억지로 옮기지 않는다. 멀리 있는 색은 짝을 찾지 못한 채 남는다.
class _Mover {
  final _Palette source, target;
  final _Step step;

  /// target과 source의 색마다 끌어당기는 힘.
  final Float64List _toTarget, _toSource;

  _Mover(this.source, this.target, this.step)
      : _toTarget = _demand(source, target, step),
        _toSource = _demand(source, source, step);

  _Lab move(_Lab color) {
    final (there, strength) = _pulled(color, target, _toTarget);
    final (here, crowd) = _pulled(color, source, _toSource);
    final share =
        math.pow(math.min(1.0, strength / (crowd + 1e-12)), 1 - _slack) *
            math.min(1.0, crowd / 0.002);
    return (
      (there.$1 - here.$1) * share,
      (there.$2 - here.$2) * share,
      (there.$3 - here.$3) * share,
    );
  }

  /// (끌려가는 자리, 끌어당기는 힘의 합)
  (_Lab, double) _pulled(_Lab color, _Palette palette, Float64List pull) {
    final rows = palette.rows;
    var total = 0.0, l = 0.0, a = 0.0, b = 0.0;
    for (var j = 0; j < pull.length; j++) {
      final weight =
          pull[j] * _nearness(color.$1, color.$2, color.$3, rows, j * 4, step);
      total += weight;
      l += weight * rows[j * 4];
      a += weight * rows[j * 4 + 1];
      b += weight * rows[j * 4 + 2];
    }
    final sum = total + 1e-12;
    return ((l / sum, a / sum, b / sum), total);
  }

  /// 불균형 최적 수송을 푼다.
  static Float64List _demand(_Palette source, _Palette target, _Step step) {
    final m = source.length, n = target.length;
    final from = source.rows, to = target.rows;
    final kernel = Float64List(m * n);
    for (var i = 0, k = 0; i < m; i++) {
      final l = from[i * 4], a = from[i * 4 + 1], b = from[i * 4 + 2];
      for (var j = 0; j < n; j++, k++) {
        kernel[k] = 1e-30 + _nearness(l, a, b, to, j * 4, step);
      }
    }
    final pull = Float64List(n)..fillRange(0, n, 1);
    final sums = Float64List(n);
    for (var round = 0; round < _rounds; round++) {
      sums.fillRange(0, n, 0);
      for (var i = 0; i < m; i++) {
        final row = i * n;
        var sum = 0.0;
        for (var j = 0; j < n; j++) {
          sum += kernel[row + j] * pull[j];
        }
        final push = math.pow(from[i * 4 + 3] / sum, _slack).toDouble();
        for (var j = 0; j < n; j++) {
          sums[j] += push * kernel[row + j];
        }
      }
      for (var j = 0; j < n; j++) {
        pull[j] = math.pow(to[j * 4 + 3] / sums[j], _slack).toDouble();
      }
    }
    return pull;
  }

  static double _nearness(
      double l, double a, double b, Float64List rows, int at, _Step step) {
    final dl = (l - rows[at]) * step.lightScale;
    final da = a - rows[at + 1], db = b - rows[at + 2];
    return math
        .exp(-(dl * dl + da * da + db * db) / (2 * step.width * step.width));
  }
}

/// 색마다 정체성을 지킨다. 피부색은 거의 돌지 않게, 진한 색은 이웃한 색까지만 돌게 한다.
_Lab _limitTurn(_Lab before, _Lab after) {
  final chroma = math.sqrt(before.$2 * before.$2 + before.$3 * before.$3);
  if (chroma < 1e-6) return after;
  final chromaAfter = math.sqrt(after.$2 * after.$2 + after.$3 * after.$3);
  final hue = math.atan2(before.$3, before.$2) * 180 / math.pi;
  final hueAfter = math.atan2(after.$3, after.$2) * 180 / math.pi;
  double wrap(double degrees) => (degrees + 180) % 360 - 180;
  double soft(double value, double limit) => limit * _tanh(value / limit);

  final skin = (1 - toneSmoothstep(wrap(hue - _skinHue).abs(), 20, 55)) *
      toneSmoothstep(chroma, 0, 0.05) *
      (1 - toneSmoothstep(chroma, 0.15, 0.22)) *
      toneSmoothstep(before.$1, 0.2, 0.4);
  final vivid = toneSmoothstep(chroma, 0.02, 0.10);
  var turn = wrap(hueAfter - hue);
  turn = turn * (1 - vivid) + soft(turn, _vividTurn) * vivid;
  turn = turn * (1 - skin) + soft(turn, _skinTurn) * skin;

  final ratio = math.log(math.max(chromaAfter / chroma, 1e-3));
  final limited = math.exp(ratio > 0
      ? soft(ratio, math.log(_skinChromaHigh))
      : soft(ratio, -math.log(_skinChromaLow)));
  final kept = chromaAfter * (1 - skin) + chroma * limited * skin;
  final angle = (hue + turn) * math.pi / 180;
  return (after.$1, kept * math.cos(angle), kept * math.sin(angle));
}

double _tanh(double x) {
  final e = math.exp(2 * x);
  return (e - 1) / (e + 1);
}
