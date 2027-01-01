import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'camera_look.dart';
import 'color_utils.dart';
import 'texture_meter.dart';
import 'tone_math.dart';

const int _maxSide = 160;
const _lightQuantiles = [
  0.002, 0.02, 0.10, 0.25, 0.50, 0.75, 0.90, 0.98, 0.998, //
];
const _tintCenters = [0.25, 0.50, 0.80];

/// 가장 어둡고 가장 밝은 화소를 이만큼씩 따로 본다.
const _endShare = 0.02;
const _monoBins = 32;

/// 색상(도)을 이 간격으로 나눠, 어느 쪽으로 돌고 얼마나 진하고 밝은지 본다.
const _hueSector = 45;

/// 밝기 네 군데에서 회색에 얹힌 색을 촘촘히 본다.
const _greyDepths = [0.12, 0.35, 0.65, 0.92];

/// 비슷한 색을 하나로 묶는 칸의 크기.
const _cellLight = 0.05, _cellColor = 0.025;

/// 참조 사진 한 장에서 남기는 색 정보. 원본 사진은 들고 있지 않는다.
class ReferenceToneSample {
  static const int featureCount = 55;

  /// 화소마다 Oklab L, a, b.
  final Float64List lab;

  /// 카메라가 원본 파일에 적어 둔 톤. 없으면 null이다.
  final CameraLook? recordedLook;

  /// 입자, 선명한 정도 같은 질감. 색만 잴 때는 null이다.
  final TextureReading? texture;

  late final List<double> features;

  /// 흑백·세피아 사진이면 1, 컬러 사진이면 0.
  late final double monochrome;

  /// 비슷한 색끼리 묶은 칸. 값은 색의 합 (L, a, b)와 넓이다.
  late final Map<int, Float64List> cells;

  /// 다른 isolate로 넘길 때마다 다시 재지 않게 만들 때 모두 잰다.
  ReferenceToneSample._(this.lab, this.recordedLook, this.texture) {
    features = _measureFeatures();
    monochrome = _measureMonochrome();
    cells = _measureCells();
  }

  factory ReferenceToneSample.fromImage(
    img.Image image, {
    CameraLook? recordedLook,
    TextureReading? texture,
  }) {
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
    return ReferenceToneSample._(lab, recordedLook, texture);
  }

  int get length => lab.length ~/ 3;

  List<double> _channel(int offset) =>
      [for (var i = offset; i < lab.length; i += 3) lab[i]];

  List<double> _chroma() => [
        for (var i = 0; i < lab.length; i += 3)
          math.sqrt(lab[i + 1] * lab[i + 1] + lab[i + 2] * lab[i + 2]),
      ];

  /// 밝기 분위수, 밝기대별·양 끝 무채색의 치우침, 평균 색, 채도, 색상별 치우침.
  ///
  /// 어떤 사진이든 아주 어두운 점과 아주 밝은 점은 조금씩 있고, 원래는 색이 거의 없다. 그 끝이
  /// 떠 있거나 물들어 있으면 장면이 아니라 보정 때문일 때가 많다. 하늘, 나뭇잎, 피부처럼 흔한 것은
  /// 색상이 거의 정해져 있어, 색상마다 조금씩 돌아간 정도도 톤을 알려 준다.
  List<double> _measureFeatures() {
    final light = _channel(0)..sort();
    final chroma = _chroma();
    final neutral = [
      for (final value in chroma) math.exp(-math.pow(value / 0.055, 2)),
    ];
    final out = [for (final q in _lightQuantiles) toneQuantile(light, q)];

    void addTint(double Function(double light) weigh, double Function() rest) {
      var total = 0.0, a = 0.0, b = 0.0;
      for (var i = 0; i < length; i++) {
        final weight = neutral[i] * weigh(lab[i * 3]);
        total += weight;
        a += weight * lab[i * 3 + 1];
        b += weight * lab[i * 3 + 2];
      }
      total += rest();
      out
        ..add(a / total)
        ..add(b / total);
    }

    for (final center in _tintCenters) {
      addTint((value) => toneBell(value, center, 0.14), () => 0.01 * length);
    }
    final low = toneQuantile(light, _endShare);
    final high = toneQuantile(light, 1 - _endShare);
    for (final inside in [
      (double value) => value <= low,
      (double value) => value >= high,
    ]) {
      addTint((value) => inside(value) ? 1 : 0,
          () => 0.15 * light.where(inside).length);
    }

    final sorted = [...chroma]..sort();
    out
      ..add(toneMean(_channel(1)))
      ..add(toneMean(_channel(2)))
      ..add(math.log(toneMean(chroma) + 0.01))
      ..add(math.log(toneQuantile(sorted, 0.9) + 0.01))
      ..addAll(_measureHues(chroma));

    for (var i = 0; i < length; i++) {
      neutral[i] = math.exp(-math.pow(chroma[i] / 0.04, 2));
    }
    for (final depth in _greyDepths) {
      addTint((value) => toneBell(value, depth, 0.09), () => 0.01 * length);
    }
    return out;
  }

  /// 색상 구역마다 가운데에서 돌아간 정도, 진하기, 밝기. 색마다 가까운 두 구역에 나눠 더한다.
  List<double> _measureHues(List<double> chroma) {
    const count = 360 ~/ _hueSector;
    final sums = Float64List(count * 4);
    for (var i = 0; i < length; i++) {
      final clear = toneSmoothstep(chroma[i], 0.015, 0.05);
      if (clear == 0) continue;
      final hue = math.atan2(lab[i * 3 + 2], lab[i * 3 + 1]) * 180 / math.pi;
      final at = hue % 360 / _hueSector;
      final below = at.floor() % count, part = at - at.floor();
      final strength = math.log(chroma[i] / 0.08 + 0.05);
      for (final (sector, turn) in [
        (below, part),
        ((below + 1) % count, part - 1),
      ]) {
        final weight = clear * (1 - turn.abs());
        sums[sector * 4] += weight * turn;
        sums[sector * 4 + 1] += weight * strength;
        sums[sector * 4 + 2] += weight * (lab[i * 3] - 0.55);
        sums[sector * 4 + 3] += weight;
      }
    }
    return [
      for (var sector = 0; sector < count; sector++)
        for (var c = 0; c < 3; c++)
          sums[sector * 4 + c] / (sums[sector * 4 + 3] + 0.01 * length),
    ];
  }

  /// 흐린 하늘이나 흰 실내처럼 색이 적은 컬러 사진을 흑백으로 바꾸면 안 된다. 채도가 아예
  /// 없거나, 따뜻한 한 가지 색이 밝기에만 따라 변할 때만 단색으로 본다. 컬러로 찍었다고 적혀 있으면
  /// 돌바닥처럼 누런 장면을 세피아로 보지 않는다.
  double _measureMonochrome() {
    final chroma = _chroma()..sort();
    final light = _channel(0)..sort();
    final grey = toneRamp(toneQuantile(chroma, 0.95), 0.004, 0.008);
    final strong = toneQuantile(chroma, 0.9);
    final spread = toneQuantile(light, 0.98) - toneQuantile(light, 0.02);
    if (grey == 1 ||
        !(recordedLook?.isMonochrome ?? true) ||
        toneMean(_channel(2)) < 0.015 ||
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
    return math.max(grey, toneRamp(toneQuantile(residual, 0.95), 0.013, 0.016));
  }

  Map<int, Float64List> _measureCells() {
    final out = <int, Float64List>{};
    for (var i = 0; i < lab.length; i += 3) {
      final key = (lab[i] / _cellLight).floor() * 10000 +
          ((lab[i + 1] / _cellColor + 0.5).floor() + 50) * 100 +
          (lab[i + 2] / _cellColor + 0.5).floor() +
          50;
      final cell = out[key] ??= Float64List(4);
      cell[0] += lab[i];
      cell[1] += lab[i + 1];
      cell[2] += lab[i + 2];
      cell[3]++;
    }
    for (final cell in out.values) {
      for (var c = 0; c < 4; c++) {
        cell[c] /= length;
      }
    }
    return out;
  }
}
