import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:memoria/engine/color_utils.dart';
import 'package:memoria/engine/custom_lut_core.dart';
import 'package:memoria/engine/reference_tone.dart';
import 'package:memoria/engine/reference_tone_summary.dart';
import 'package:memoria/engine/tone_preview.dart';

import '../support/tone_fixtures.dart';

img.Image _image(int width, int height, List<int> rgb) {
  final image = img.Image(width: width, height: height);
  for (var i = 0; i < width * height; i++) {
    image.setPixelRgb(
        i % width, i ~/ width, rgb[i * 3], rgb[i * 3 + 1], rgb[i * 3 + 2]);
  }
  return image;
}

ReferenceTone _toneOf(List<img.Image> images) => ReferenceTone.estimate(
    [for (final image in images) ReferenceToneSample.fromImage(image)]);

double _hue(OklabColor color) => math.atan2(color.b, color.a) * 180 / math.pi;
double _turn(ToneLook look, RgbColor color) {
  final before = _hue(rgbToOklab(color));
  final after = _hue(rgbToOklab(look.apply(color)));
  return ((after - before + 180) % 360 - 180).abs();
}

const _fullMix = ToneMix(light: 2, color: 2, saturation: 2);
const _none = ToneMix(light: 0, color: 0, saturation: 0);

void main() {
  group('Python 기준 구현과 같은 값을 낸다', () {
    final fixture = jsonDecode(
      File('test/fixtures/reference_tone_fixture.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    List<double> numbers(Object? values) =>
        [for (final value in values! as List) (value as num).toDouble()];
    void expectClose(List<double> actual, List<double> expected, String what) {
      expect(actual.length, expected.length, reason: what);
      for (var i = 0; i < actual.length; i++) {
        expect(actual[i], closeTo(expected[i], 1e-6), reason: '$what[$i]');
      }
    }

    for (final raw in fixture['cases'] as List) {
      final sample = raw as Map<String, dynamic>;
      test(sample['name'], () {
        final images = sample['images'] as List;
        final records = sample['records'] as List;
        final samples = [
          for (var i = 0; i < images.length; i++)
            ReferenceToneSample.fromImage(
              _image(sample['width'] as int, sample['height'] as int,
                  (images[i] as List).cast<int>()),
              recordedLook: records[i] == null
                  ? null
                  : CameraLook.values[records[i] as int],
            ),
        ];
        final features = sample['features'] as List;
        for (var i = 0; i < samples.length; i++) {
          expectClose(samples[i].features, numbers(features[i]), '특징 $i');
        }

        final tone = ReferenceTone.estimate(samples);
        List<double> picked(List<double> values) =>
            [for (var i = 0; i < values.length; i += 37) values[i]];
        expectClose(
            picked(tone.careful.values), numbers(sample['careful']), '톤만');
        expectClose(picked(tone.balanced.values), numbers(sample['balanced']),
            '기본 세기의 톤');
        expectClose(
            picked(tone.full.values), numbers(sample['full']), '사진 그대로의 톤');
        expectClose(tone.weights, numbers(sample['weights']), '반영 비율');
        expectClose(tone.distances, numbers(sample['distances']), '거리');
        expect(tone.monochrome,
            closeTo((sample['monochrome'] as num).toDouble(), 1e-6));

        List<ReferenceRole> roles(ReferenceRole first, ReferenceRole rest) => [
              for (var i = 0; i < samples.length; i++) i == 0 ? first : rest,
            ];
        final led = ReferenceTone.estimate(samples,
            roles: roles(ReferenceRole.lead, ReferenceRole.even));
        final split = samples.length == 1
            ? tone
            : ReferenceTone.estimate(samples,
                roles: roles(ReferenceRole.lightOnly, ReferenceRole.colorOnly));
        final probes = fixture['probes'] as List;
        for (final (look, key) in [
          (tone.look(), 'output'),
          (
            tone.look(const ToneMix(
                light: 1.4, color: 1.2, saturation: 1.7, toneOnly: true)),
            'toneOutput'
          ),
          (
            led.look(const ToneMix(
              light: 0.4,
              color: 1.7,
              saturation: 0.6,
              brightness: 0.3,
              contrast: -0.4,
              warmth: 0.5,
            )),
            'mixedOutput'
          ),
          (split.look(), 'splitOutput'),
        ]) {
          final expected = sample[key] as List;
          for (var i = 0; i < probes.length; i++) {
            final p = numbers(probes[i]);
            final color = look.apply(RgbColor(p[0], p[1], p[2]));
            expectClose(
                [color.r, color.g, color.b], numbers(expected[i]), '$key $i');
          }
        }
      });
    }
  });

  group('여러 장을 섞는다', () {
    List<double> dark(double r, double g, double b) =>
        [r * 0.5, g * 0.5, b * 0.5];
    List<double> light(double r, double g, double b) =>
        [0.4 + r * 0.6, 0.4 + g * 0.6, 0.4 + b * 0.6];
    double middle(ReferenceTone tone) => tone.full.neutralCurve[5];

    test('두 장이면 두 사진 사이의 톤이 된다', () {
      final a = toneSample(1, grade: dark), b = toneSample(2, grade: light);
      final both = middle(ReferenceTone.estimate([a, b]));
      expect(both, greaterThan(middle(ReferenceTone.estimate([a]))));
      expect(both, lessThan(middle(ReferenceTone.estimate([b]))));
    });

    test('톤이 확연히 다른 사진만 골라 반영을 줄인다', () {
      final tone = ReferenceTone.estimate([
        for (var i = 1; i <= 4; i++) toneSample(i),
        toneSample(9,
            grade: (r, g, b) => [r * 0.10, g * 0.22, 0.25 + b * 0.75]),
      ]);
      expect(tone.outliers, [4]);
      expect(tone.weights.last, lessThan(tone.weights.first * 0.6));
      expect(tone.weights.reduce((a, b) => a + b), closeTo(1, 1e-9));
    });

    test('두 장이면 어느 쪽이 다른지 알 수 없어 똑같이 반영한다', () {
      final tone = ReferenceTone.estimate(
          [toneSample(1), toneSample(2, grade: warmGrade)]);
      expect(tone.weights, [0.5, 0.5]);
      expect(tone.outliers, isEmpty);
    });

    test('중심으로 고른 사진은 톤이 달라도 가장 많이 반영한다', () {
      final samples = [
        for (var i = 1; i <= 4; i++) toneSample(i),
        toneSample(9,
            grade: (r, g, b) => [r * 0.10, g * 0.22, 0.25 + b * 0.75]),
      ];
      final tone = ReferenceTone.estimate(samples, roles: [
        for (var i = 0; i < 4; i++) ReferenceRole.even,
        ReferenceRole.lead,
      ]);
      expect(tone.weights.last, greaterThan(tone.weights.first * 2.9));
      expect(tone.outliers, isEmpty);
    });

    test('빛과 색을 서로 다른 사진에서 가져온다', () {
      final bright = toneSample(1, grade: light);
      final warm = toneSample(2, grade: warmGrade);
      final tone = ReferenceTone.estimate([bright, warm],
          roles: [ReferenceRole.lightOnly, ReferenceRole.colorOnly]);
      final lightOnly = ReferenceTone.estimate([bright]).full;
      final colorOnly = ReferenceTone.estimate([warm]).full;
      for (var i = 0; i < tone.full.values.length; i++) {
        final from = i % 5 == 0 ? lightOnly : colorOnly;
        expect(tone.full.values[i], closeTo(from.values[i], 1e-12));
      }
      expect(tone.weights, [0.5, 0.5]);
    });

    test('뺀 사진은 처음부터 없던 것과 같다', () {
      final samples = [for (var i = 1; i <= 3; i++) toneSample(i)];
      final other = toneSample(7, grade: warmGrade);
      final without = ReferenceTone.estimate(samples);
      final off = ReferenceTone.estimate([
        other,
        ...samples
      ], roles: [
        ReferenceRole.off,
        for (final _ in samples) ReferenceRole.even
      ]);
      expect(off.weights.first, 0);
      expect(off.weights.skip(1), without.weights);
      expect(off.distances.skip(1), without.distances);
      expect(off.balanced.values, without.balanced.values);
    });

    test('모든 사진에서 색만 가져오면 밝기는 그대로다', () {
      final tone = ReferenceTone.estimate(
          [toneSample(1, grade: dark), toneSample(2, grade: warmGrade)],
          roles: [ReferenceRole.colorOnly, ReferenceRole.colorOnly]);
      expect(tone.full.neutralCurve, everyElement(0));
    });
  });

  test('한 장만 골라도 더 담을수록 그 사진의 색에 가까워진다', () {
    final warm = toneSample(1, grade: warmGrade);
    final tone = ReferenceTone.estimate([warm]);
    double mean(ReferenceToneSample sample) {
      var sum = 0.0;
      for (var i = 2; i < sample.lab.length; i += 3) {
        sum += sample.lab[i];
      }
      return sum / sample.length;
    }

    double gap(double amount) {
      final look = tone.look(const ToneMix().withLevel(amount));
      final graded = toneSample(5, grade: (r, g, b) {
        final color = look.apply(RgbColor(r, g, b));
        return [color.r, color.g, color.b];
      });
      return (mean(graded) - mean(warm)).abs();
    }

    expect(gap(1), lessThan(gap(0) * 0.8));
    expect(gap(2), lessThan(gap(1)));
  });

  group('톤만', () {
    const onlyTone = ToneMix(toneOnly: true);

    test('장면의 색에 끌려가지 않는다', () {
      // 톤은 평범하고 장면만 온통 초록인 사진.
      final forest = [
        for (var i = 1; i <= 3; i++)
          toneSample(i,
              grade: (r, g, b) => [r * 0.62, 0.12 + g * 0.8, b * 0.45]),
      ];
      final tone = ReferenceTone.estimate(forest);
      double turned(ToneMix mix) {
        final lab =
            rgbToOklab(tone.look(mix).apply(const RgbColor(0.5, 0.5, 0.5)));
        return math.sqrt(lab.a * lab.a + lab.b * lab.b);
      }

      expect(turned(onlyTone), lessThan(turned(const ToneMix()) * 0.7));
    });

    test('원본에 톤이 적혀 있으면 한 장만으로도 그 톤을 담는다', () {
      double chroma(CameraLook look, RgbColor color) {
        final tone = ReferenceTone.estimate([recordedSample(look)]);
        expect(tone.recordedLook, look);
        final lab = rgbToOklab(tone.look(onlyTone).apply(color));
        return math.sqrt(lab.a * lab.a + lab.b * lab.b);
      }

      const colors = [
        RgbColor(0.25, 0.45, 0.75),
        RgbColor(0.35, 0.60, 0.30),
        RgbColor(0.75, 0.35, 0.30),
      ];
      for (final color in colors) {
        final lab = rgbToOklab(color);
        final own = math.sqrt(lab.a * lab.a + lab.b * lab.b);
        expect(chroma(CameraLook.standard, color), closeTo(own, 0.006));
        expect(chroma(CameraLook.velvia, color), greaterThan(own));
        expect(chroma(CameraLook.proNegStd, color), lessThan(own));
      }
    });

    test('적힌 톤과 사진이 어긋나면 사진을 믿는다', () {
      // 흑백으로 찍었다고 적혀 있지만 색이 또렷한 사진.
      final tone = ReferenceTone.estimate([
        ReferenceToneSample.fromImage(toneScene(1),
            recordedLook: CameraLook.acros),
      ]);
      expect(tone.recordedLook, isNull);
      final lab = rgbToOklab(
          tone.look(onlyTone).apply(const RgbColor(0.25, 0.45, 0.75)));
      expect(math.sqrt(lab.a * lab.a + lab.b * lab.b), greaterThan(0.08));
    });

    test('담는 정도를 올리면 같은 방향으로 더 진해진다', () {
      final tone = ReferenceTone.estimate([recordedSample(CameraLook.velvia)]);
      const color = RgbColor(0.35, 0.60, 0.30);
      double chroma(double amount) {
        final look =
            tone.look(const ToneMix().withLevel(amount, toneOnly: true));
        final lab = rgbToOklab(look.apply(color));
        return math.sqrt(lab.a * lab.a + lab.b * lab.b);
      }

      expect(chroma(1), greaterThan(chroma(0)));
      expect(chroma(2), greaterThan(chroma(1)));
    });

    test('색을 빼는 톤은 두 배로 담아도 반대 색이 되지 않는다', () {
      final tone =
          ReferenceTone.estimate([recordedSample(CameraLook.proNegStd)]);
      const mix = ToneMix(toneOnly: true, saturation: 2);
      for (final color in const [
        RgbColor(0.25, 0.45, 0.75),
        RgbColor(0.75, 0.35, 0.30),
      ]) {
        expect(_turn(tone.look(mix), color), lessThan(15));
      }
    });
  });

  test('참조에 없는 색과 피부색은 끝까지 담아도 제 색을 지킨다', () {
    // 숲처럼 초록과 어두운 그늘뿐인 사진.
    final forest = _toneOf([
      toneScene(3, grade: (r, g, b) {
        final light = 0.3 * r + 0.6 * g + 0.1 * b;
        return [light * 0.55, light * 0.85, light * 0.12];
      }),
    ]).look(_fullMix);

    expect(_turn(forest, const RgbColor(0.15, 0.30, 0.80)), lessThan(20),
        reason: '파랑이 보라나 청록이 되면 안 된다');
    for (final skin in const [
      RgbColor(0.95, 0.76, 0.62),
      RgbColor(0.78, 0.55, 0.42),
      RgbColor(0.51, 0.33, 0.24),
    ]) {
      expect(_turn(forest, skin), lessThan(20), reason: '피부가 녹색이 되면 안 된다');
    }
  });

  test('노을처럼 밝은 곳에만 있는 색은 밝은 곳에만 담는다', () {
    // 어두운 곳은 푸르고, 넓지 않은 밝은 곳만 주황인 사진.
    List<double> sunset(double r, double g, double b) {
      final light = math.pow(0.3 * r + 0.59 * g + 0.11 * b, 1.3).toDouble();
      final glow = ((light - 0.55) * 5).clamp(0.0, 1.0);
      return [
        (light + 0.12 * glow - 0.05 * (1 - glow)).clamp(0.0, 1.0),
        light,
        (light + 0.09 * (1 - glow) - 0.25 * glow).clamp(0.0, 1.0),
      ];
    }

    var bright = 0.0, dark = 0.0;
    for (var seed = 1; seed <= 6; seed++) {
      final look = _toneOf([toneScene(seed, grade: sunset)]).look(_fullMix);
      double warmth(double grey) =>
          rgbToOklab(look.apply(RgbColor(grey, grey, grey))).b;
      bright += warmth(0.9) / 6;
      dark += warmth(0.3) / 6;
    }
    expect(bright, greaterThan(0.028));
    expect(dark, lessThan(-0.03));
  });

  test('담지 않으면 원본 그대로이고, 항목마다 따로 담긴다', () {
    final tone = _toneOf([toneScene(1, grade: warmGrade)]);
    final none = tone.look(_none);
    const colors = [
      RgbColor(0, 0, 1),
      RgbColor(1, 1, 0),
      RgbColor(1, 1, 1),
      RgbColor(0.2, 0.6, 0.4),
    ];
    for (final color in colors) {
      final same = none.apply(color);
      expect(same.r, closeTo(color.r, 0.01));
      expect(same.g, closeTo(color.g, 0.01));
      expect(same.b, closeTo(color.b, 0.01));
    }

    const grey = RgbColor(0.5, 0.5, 0.5);
    final light = tone.look(const ToneMix(color: 0, saturation: 0)).apply(grey);
    expect(light.r, closeTo(light.b, 0.002));
    final color = tone.look(const ToneMix(light: 0, saturation: 0)).apply(grey);
    expect(rgbToOklab(color).l, closeTo(rgbToOklab(grey).l, 0.002));
  });

  test('직접 조절은 담은 톤 위에 더해지고 검정과 흰색은 지킨다', () {
    final tone = _toneOf([toneScene(1)]);
    ToneLook look(ToneMix mix) => tone.look(mix);
    final plain = look(_none);
    OklabColor at(ToneLook look, double value) =>
        rgbToOklab(look.apply(RgbColor(value, value, value)));

    final brighter = look(_none.copyWith(brightness: 1));
    expect(at(brighter, 0.4).l, greaterThan(at(plain, 0.4).l + 0.05));
    final contrast = look(_none.copyWith(contrast: 1));
    expect(at(contrast, 0.15).l, lessThan(at(plain, 0.15).l - 0.02));
    expect(at(contrast, 0.8).l, greaterThan(at(plain, 0.8).l + 0.01));
    final warm = look(_none.copyWith(warmth: 1));
    expect(at(warm, 0.5).b, greaterThan(0.02));
    final cool = look(_none.copyWith(warmth: -1));
    expect(at(cool, 0.5).b, lessThan(-0.02));

    for (final changed in [brighter, contrast, warm, cool]) {
      expect(at(changed, 0).l, closeTo(0, 0.02));
      expect(at(changed, 1).l, greaterThan(0.97));
    }
  });

  test('어떤 사진으로 끝까지 담아도 저장할 때 약해지지 않는다', () {
    img.Image solid(List<int> rgb) =>
        _image(24, 24, List.generate(1728, (i) => rgb[i % 3]));
    final photos = [
      for (final rgb in const [
        [250, 250, 250],
        [4, 4, 4],
        [205, 26, 26],
        [30, 90, 250],
        [20, 255, 60],
        [255, 230, 0],
      ])
        solid(rgb),
      toneScene(1, grade: (r, g, b) => [0.8 + r * 0.2, 0.8 + g * 0.2, 0.9]),
      toneScene(2, grade: (r, g, b) => [r * 0.1, g * 0.1, b * 0.2]),
      toneScene(3, grade: greyGrade),
    ];
    const pushed = ToneMix(
        light: 2,
        color: 2,
        saturation: 2,
        brightness: 1,
        contrast: 1,
        warmth: 1);
    for (final (index, photo) in photos.indexed) {
      for (final mix in const [ToneMix(), _fullMix, pushed]) {
        final look = _toneOf([photo]).look(mix);
        final result = constrainCustomLut(look.buildLut(),
            monochrome: look.monochrome >= 0.5);
        expect(result.appliedStrength, 1,
            reason: '$index번 사진, ${mix.toJson()}');
      }
    }
  });

  test('미리보기는 저장할 필터와 같은 색을 보여 준다', () {
    final look = _toneOf([toneScene(1, grade: warmGrade)]).look(_fullMix);
    final lut = look.buildLut();
    final random = math.Random(3);
    final pixels = Uint8List.fromList([
      for (var i = 0; i < 400; i++) ...[
        for (var c = 0; c < 3; c++) random.nextInt(256),
        255,
      ],
    ]);
    final [preview, again] = applyToneToAll(look, [pixels, pixels]);
    expect(again, preview);
    var sum = 0.0, most = 0.0;
    for (var i = 0; i < pixels.length; i += 4) {
      final saved = applyCustomLut(lut,
          RgbColor(pixels[i] / 255, pixels[i + 1] / 255, pixels[i + 2] / 255));
      for (final (c, value) in [saved.r, saved.g, saved.b].indexed) {
        final gap = (preview[i + c] - value * 255).abs();
        sum += gap;
        most = math.max(most, gap);
      }
      expect(preview[i + 3], 255);
    }
    expect(sum / 1200, lessThan(0.8));
    expect(most, lessThan(10));
  });

  test('저장한 톤을 다시 열면 같은 필터가 나온다', () {
    for (final grade in [warmGrade, greyGrade]) {
      final tone = _toneOf([toneScene(1, grade: grade)]);
      final bytes = tone.toBytes();
      final reopened = ReferenceTone.fromBytes(bytes)!;
      expect(reopened.monochrome, tone.monochrome);
      const mix = ToneMix(light: 1.4, color: 0.7, saturation: 0.9, warmth: 0.3);
      for (final chosen in [mix, mix.copyWith(toneOnly: true)]) {
        for (final color in const [
          RgbColor(0.2, 0.3, 0.7),
          RgbColor(0.9, 0.8, 0.6),
          RgbColor(0.5, 0.5, 0.5),
        ]) {
          final a = tone.look(chosen).apply(color);
          final b = reopened.look(chosen).apply(color);
          expect(b.r, closeTo(a.r, 1e-4));
          expect(b.g, closeTo(a.g, 1e-4));
          expect(b.b, closeTo(a.b, 1e-4));
        }
      }

      expect(ReferenceTone.fromBytes(bytes.sublist(4)), isNull);
      expect(
          ReferenceTone.fromBytes(Uint8List.fromList(bytes)..[0] = 9), isNull);
    }
  });

  test('담는 정도는 저장했다가 그대로 읽고, 벗어난 값은 범위 안으로 맞춘다', () {
    const mix = ToneMix(light: 0.4, color: 1.7, brightness: -0.3, warmth: 0.5);
    for (final chosen in [mix, mix.copyWith(toneOnly: true)]) {
      expect(ToneMix.fromJson(chosen.toJson()), chosen);
    }
    expect(
      ToneMix.fromJson(const {'light': 9, 'contrast': -4, 'color': 'x'}),
      const ToneMix(light: 2, contrast: -1),
    );
  });

  test('흑백 사진은 완전한 흑백 필터가 되고 안전 검사를 통과한다', () {
    final tone = _toneOf([toneScene(1, grade: greyGrade)]);
    expect(tone.monochrome, 1);
    expect(describeTone(tone).first, ToneTag.mono);

    final lut = constrainCustomLut(tone.look().buildLut(), monochrome: true);
    expect(lut.appliedStrength, 1);
    final red = applyCustomLut(lut.bytes, const RgbColor(0.9, 0.1, 0.1));
    expect((red.r - red.g).abs(), lessThan(0.01));
    expect((red.g - red.b).abs(), lessThan(0.01));
  });

  test('색이 적은 흐린 풍경은 흑백으로 보지 않는다', () {
    final tone = _toneOf([
      toneScene(1, grade: (r, g, b) {
        final light = 0.3 * r + 0.59 * g + 0.11 * b;
        return [light * 0.90, light * 0.97, 0.06 + light * 0.94];
      }),
    ]);
    expect(tone.monochrome, 0);
  });

  test('톤을 말로 설명한다', () {
    Set<ToneTag> tags(Grade grade) => describeTone(ReferenceTone.estimate(
        [for (var i = 1; i <= 4; i++) toneSample(i, grade: grade)])).toSet();
    expect(tags(warmGrade), contains(ToneTag.warm));
    expect(tags((r, g, b) => [r * 0.8, g * 0.92, 0.12 + b * 0.88]),
        contains(ToneTag.cool));
    expect(
        tags((r, g, b) => [r * 0.5, g * 0.5, b * 0.5]), contains(ToneTag.dark));
    expect(tags((r, g, b) => [0.25 + r * 0.7, 0.25 + g * 0.7, 0.25 + b * 0.7]),
        containsAll([ToneTag.faded, ToneTag.bright]));
  });

  test('LUT는 R이 가장 빨리 변한다', () {
    final look = _toneOf([toneScene(1, grade: warmGrade)]).look();
    const dim = 5;
    final values = look.buildLut(dim: dim).buffer.asUint16List();
    final red = look.apply(const RgbColor(1, 0, 0));
    expect(halfToFloat(values[(dim - 1) * 3]), closeTo(red.r, 0.001));
  });

  test('팔레트에 모든 참조 사진의 색이 들어간다', () {
    final red = ReferenceToneSample.fromImage(
        _image(8, 8, List.generate(192, (i) => const [200, 40, 40][i % 3])));
    final blue = ReferenceToneSample.fromImage(
        _image(8, 8, List.generate(192, (i) => const [40, 60, 200][i % 3])));

    final palette = extractPalette([red, blue], const [0.5, 0.5]);
    expect(palette, hasLength(2));
    expect(palette.any((c) => c.r > 0.7 && c.b < 0.3), isTrue);
    expect(palette.any((c) => c.b > 0.7 && c.r < 0.3), isTrue);
  });
}
