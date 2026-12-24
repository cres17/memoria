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
        expectClose(tone.params, numbers(sample['params']), '톤');
        expectClose(tone.weights, numbers(sample['weights']), '반영 비율');
        expectClose(tone.distances, numbers(sample['distances']), '거리');
        expect(tone.monochrome,
            closeTo((sample['monochrome'] as num).toDouble(), 1e-6));

        final probes = fixture['probes'] as List;
        final output = sample['output'] as List;
        for (var i = 0; i < probes.length; i++) {
          final p = numbers(probes[i]);
          final color = tone.apply(RgbColor(p[0], p[1], p[2]));
          expectClose([color.r, color.g, color.b], numbers(output[i]), '색 $i');
        }
      });
    }
  });

  test('같은 보정을 여러 장에서 볼수록 톤을 더 뚜렷하게 되찾는다', () {
    double shift(int count) => _toneOf([
          for (var i = 0; i < count; i++) _scene(i + 1, _warm),
        ]).params.sublist(9, 12).reduce((a, b) => a + b);

    expect(shift(5), greaterThan(0.03));
    expect(shift(5), greaterThan(shift(1)));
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

  test('흑백 사진은 완전한 흑백 필터가 되고 안전 검사를 통과한다', () {
    final tone = _toneOf([_scene(1, _grey)]);
    expect(tone.monochrome, 1);
    expect(describeTone(tone).first, ToneTag.mono);

    final lut = constrainCustomLut(tone.buildLut(), monochrome: true);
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

  test('LUT는 R이 가장 빨리 변하고 신경망은 정한 비율만 섞인다', () {
    final tone = _toneOf([_scene(1, _warm)]);
    const dim = 5;
    final plain = tone.buildLut(dim: dim).buffer.asUint16List();
    final red = tone.apply(const RgbColor(1, 0, 0));
    expect(halfToFloat(plain[(dim - 1) * 3]), closeTo(red.r, 0.001));

    final black = Float32List(dim * dim * dim * 3);
    final mixed = tone.buildLut(dim: dim, neural: black).buffer.asUint16List();
    for (var i = 0; i < plain.length; i += 7) {
      expect(halfToFloat(mixed[i]),
          closeTo(halfToFloat(plain[i]) * (1 - kNeuralToneShare), 0.001));
    }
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
      [...paths, '${directory.path}/broken.png'],
      basePath: directory.path,
    );

    expect((result['defaultParams'] as Map)['grainStrength'] ?? 0, 0);
    expect(result['generatorType'], 'reference_tone');
    expect(result['skippedReferenceCount'], 1);
    expect(result['fallbackReason'], 'neural_model_unavailable');
    final recipe = result['filterRecipe'] as Map;
    expect(recipe['referenceCount'], 3);
    expect(recipe['engineVersion'], 'on_device_lut_engine_v2');
    expect(jsonEncode(recipe), isNot(contains(directory.path)));
  });
}
