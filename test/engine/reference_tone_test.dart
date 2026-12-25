import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:memoria/engine/color_utils.dart';
import 'package:memoria/engine/custom_lut_core.dart';
import 'package:memoria/engine/lut_engine.dart';
import 'package:memoria/engine/reference_tone.dart';
import 'package:memoria/engine/reference_tone_summary.dart';
import 'package:memoria/engine/tone_preview.dart';

img.Image _image(int width, int height, List<int> rgb) {
  final image = img.Image(width: width, height: height);
  for (var i = 0; i < width * height; i++) {
    image.setPixelRgb(
        i % width, i ~/ width, rgb[i * 3], rgb[i * 3 + 1], rgb[i * 3 + 2]);
  }
  return image;
}

/// 여러 색과 밝기가 섞인 장면에 [grade]를 입힌 사진. [seed]가 다르면 다른 장면이다.
img.Image _scene(int seed, List<double> Function(double, double, double) grade,
    {int size = 96}) {
  final random = math.Random(seed);
  final tints = List.generate(
      16, (_) => List.generate(3, (_) => random.nextDouble() * 0.36 - 0.18));
  final image = img.Image(width: size, height: size);
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      final light = 0.1 + 0.8 * (x + y) / (2 * size);
      final tint = tints[(y * 4 ~/ size) * 4 + x * 4 ~/ size];
      final rgb = grade(
        (light + tint[0]).clamp(0.0, 1.0),
        (light + tint[1]).clamp(0.0, 1.0),
        (light + tint[2]).clamp(0.0, 1.0),
      );
      image.setPixelRgb(
          x,
          y,
          (rgb[0] * 255).round().clamp(0, 255),
          (rgb[1] * 255).round().clamp(0, 255),
          (rgb[2] * 255).round().clamp(0, 255));
    }
  }
  return image;
}

List<double> _plain(double r, double g, double b) => [r, g, b];
List<double> _warm(double r, double g, double b) =>
    [0.10 + r * 0.9, 0.05 + g * 0.86, b * 0.68];
List<double> _grey(double r, double g, double b) =>
    List.filled(3, 0.3 * r + 0.59 * g + 0.11 * b);

ReferenceTone _toneOf(List<img.Image> images) => ReferenceTone.estimate(
    [for (final image in images) ReferenceToneSample.fromImage(image)]);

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
        final samples = [
          for (final pixels in sample['images'] as List)
            ReferenceToneSample.fromImage(_image(sample['width'] as int,
                sample['height'] as int, (pixels as List).cast<int>())),
        ];
        final features = sample['features'] as List;
        for (var i = 0; i < samples.length; i++) {
          expectClose(samples[i].features, numbers(features[i]), '특징 $i');
        }

        final tone = ReferenceTone.estimate(samples);
        expectClose(
            tone.balanced.toList(), numbers(sample['balanced']), '기본 톤');
        expectClose(tone.full.toList(), numbers(sample['full']), '그대로 옮긴 톤');
        expectClose(tone.weights, numbers(sample['weights']), '반영 비율');
        expectClose(tone.distances, numbers(sample['distances']), '거리');
        expect(tone.monochrome,
            closeTo((sample['monochrome'] as num).toDouble(), 1e-6));

        final probes = fixture['probes'] as List;
        final mixed = ReferenceTone.estimate(samples, lead: 0)
            .look(const ToneMix(light: 0.4, color: 1.7, saturation: 0.6));
        for (final (look, key) in [
          (tone.look(), 'output'),
          (mixed, 'mixedOutput'),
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

  test('두 장이면 두 사진의 가운데 톤을 담는다', () {
    final dark = _scene(1, (r, g, b) => [r * 0.5, g * 0.5, b * 0.5]);
    final light =
        _scene(2, (r, g, b) => [0.4 + r * 0.6, 0.4 + g * 0.6, 0.4 + b * 0.6]);
    final both = _toneOf([dark, light]).full.curve;
    final one = _toneOf([dark]).full.curve, other = _toneOf([light]).full.curve;
    for (var i = 0; i < both.length; i++) {
      expect(both[i], closeTo((one[i] + other[i]) / 2, 1e-9));
    }
    expect(one[5], lessThan(both[5]));
    expect(other[5], greaterThan(both[5]));
  });

  test('톤이 확연히 다른 사진만 골라 반영을 줄인다', () {
    final tone = _toneOf([
      for (var i = 0; i < 4; i++) _scene(i + 1, _plain),
      _scene(9, (r, g, b) => [r * 0.10, g * 0.22, 0.25 + b * 0.75]),
    ]);

    expect(tone.outliers, [4]);
    expect(tone.weights.last, lessThan(tone.weights.first * 0.6));
    expect(tone.weights.reduce((a, b) => a + b), closeTo(1, 1e-9));
  });

  test('두 장이면 어느 쪽이 다른지 알 수 없어 똑같이 반영한다', () {
    final tone = _toneOf([_scene(1, _plain), _scene(2, _warm)]);
    expect(tone.weights, [0.5, 0.5]);
    expect(tone.outliers, isEmpty);
  });

  test('중심으로 고른 사진은 톤이 달라도 가장 많이 반영한다', () {
    final samples = [
      for (var i = 0; i < 4; i++)
        ReferenceToneSample.fromImage(_scene(i + 1, _plain)),
      ReferenceToneSample.fromImage(
          _scene(9, (r, g, b) => [r * 0.10, g * 0.22, 0.25 + b * 0.75])),
    ];
    final tone = ReferenceTone.estimate(samples, lead: 4);

    expect(tone.weights.last, closeTo(3 / 7, 1e-9));
    expect(tone.outliers, isEmpty);
  });

  test('한 장만 골라도 더 담을수록 그 사진의 색에 가까워진다', () {
    final warm = ReferenceToneSample.fromImage(_scene(1, _warm));
    final tone = ReferenceTone.estimate([warm]);
    double mean(ReferenceToneSample sample, int offset) {
      var sum = 0.0;
      for (var i = offset; i < sample.lab.length; i += 3) {
        sum += sample.lab[i];
      }
      return sum / sample.length;
    }

    final target = mean(warm, 2);
    double gap(double amount) {
      final look = tone.look(ToneMix.all(amount));
      final graded = _scene(5, (r, g, b) {
        final color = look.apply(RgbColor(r, g, b));
        return [color.r, color.g, color.b];
      });
      return (mean(ReferenceToneSample.fromImage(graded), 2) - target).abs();
    }

    expect(gap(1), lessThan(gap(0) * 0.8));
    expect(gap(2), lessThan(gap(1)));
  });

  test('담지 않으면 원본 그대로이고, 항목마다 따로 담긴다', () {
    final tone = _toneOf([_scene(1, _warm)]);
    final none = tone.look(const ToneMix.all(0));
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

    final light = tone.look(const ToneMix(color: 0, saturation: 0));
    final grey = light.apply(const RgbColor(0.5, 0.5, 0.5));
    expect(grey.r, closeTo(grey.b, 0.002));
    final color = tone.look(const ToneMix(light: 0, saturation: 0));
    expect(rgbToOklab(color.apply(const RgbColor(0.5, 0.5, 0.5))).l,
        closeTo(rgbToOklab(const RgbColor(0.5, 0.5, 0.5)).l, 0.002));
  });

  test('한 가지 색뿐인 사진으로도 안전한 필터를 만든다', () {
    for (final rgb in const [
      [242, 242, 240],
      [205, 26, 26],
      [184, 191, 199],
      [30, 90, 150],
    ]) {
      final image = _image(24, 24, List.generate(1728, (i) => rgb[i % 3]));
      for (final amount in [1.0, 2.0]) {
        final look = _toneOf([image]).look(ToneMix.all(amount));
        final result = constrainCustomLut(look.buildLut(),
            monochrome: look.monochrome >= 0.5);
        expect(result.appliedStrength, 1, reason: '$rgb $amount');
      }
    }
  });

  test('미리보기는 저장할 필터와 같은 색을 보여 준다', () {
    final look = _toneOf([_scene(1, _warm)]).look(const ToneMix.all(2));
    final lut = look.buildLut();
    final random = math.Random(3);
    final pixels = Uint8List.fromList([
      for (var i = 0; i < 400; i++) ...[
        for (var c = 0; c < 3; c++) random.nextInt(256),
        255,
      ],
    ]);
    final preview = applyToneToRgba(look, pixels);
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

  test('흑백 사진은 완전한 흑백 필터가 되고 안전 검사를 통과한다', () {
    final tone = _toneOf([_scene(1, _grey)]);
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
      _scene(1, (r, g, b) {
        final light = 0.3 * r + 0.59 * g + 0.11 * b;
        return [light * 0.90, light * 0.97, 0.06 + light * 0.94];
      }),
    ]);
    expect(tone.monochrome, 0);
  });

  test('LUT는 R이 가장 빨리 변한다', () {
    final look = _toneOf([_scene(1, _warm)]).look();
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

  test('참조 사진의 결을 입자로 착각해 노이즈를 넣지 않는다', () async {
    final directory = await Directory.systemTemp.createTemp('memoria-tone-');
    addTearDown(() => directory.delete(recursive: true));
    final paths = <String>[];
    for (var i = 0; i < 3; i++) {
      final file = File('${directory.path}/$i.png');
      await file.writeAsBytes(img.encodePng(_scene(i + 1, _warm)));
      paths.add(file.path);
    }
    await File('${directory.path}/broken.png').writeAsString('not an image');

    final result = await generateLutFromStyle(
      ['${directory.path}/broken.png', ...paths],
      basePath: directory.path,
      mix: const ToneMix(light: 0.5),
      leadPath: paths[1],
    );

    expect((result['defaultParams'] as Map)['grainStrength'] ?? 0, 0);
    expect(result['generatorType'], 'reference_tone');
    expect(result['skippedReferenceCount'], 1);
    expect(result['fallbackReason'], isNull);
    final recipe = result['filterRecipe'] as Map;
    expect(recipe['referenceCount'], 3);
    // 읽지 못한 사진이 앞에 있어도 중심 사진이 밀리지 않는다.
    final fusion = recipe['referenceFusion'] as Map;
    expect(fusion['leadReference'], 1);
    expect(fusion['mix'], {'light': 0.5, 'color': 1.0, 'saturation': 1.0});
    expect(recipe['engineVersion'], 'on_device_lut_engine_v3');
    expect(jsonEncode(recipe), isNot(contains(directory.path)));
  });
}
