import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:memoria/domain/models/adjust_params.dart';
import 'package:memoria/engine/camera_texture.dart';
import 'package:memoria/engine/custom_lut_core.dart';
import 'package:memoria/engine/lut_engine.dart';
import 'package:memoria/engine/texture_meter.dart';

/// 기준 구현(56_fit_camera_texture.py)의 test_photos와 같은 그림.
List<img.Image> _testPhotos() {
  var state = 7;
  double random() {
    state ^= (state << 13) & 0xFFFFFFFF;
    state ^= state >> 17;
    state ^= (state << 5) & 0xFFFFFFFF;
    return state / 4294967296.0;
  }

  return [
    for (final (h, w, grain, cell) in const [
      (300, 400, 0.03, 1),
      (560, 420, 0.008, 1),
      (720, 1000, 0.05, 2),
    ])
      () {
        final across = w ~/ cell + 1;
        final noise = [
          for (var i = 0; i < (h ~/ cell + 1) * across; i++)
            random() + random() - 1,
        ];
        final out = img.Image(width: w, height: h);
        for (var y = 0; y < h; y++) {
          for (var x = 0; x < w; x++) {
            final board = (x ~/ 37 + y ~/ 29) % 2 * 0.35;
            final n = grain * noise[y ~/ cell * across + x ~/ cell];
            // numpy의 반올림은 .5에서 짝수로 간다.
            int byte(double v) {
              final scaled = (v + n).clamp(0.0, 1.0) * 255;
              final low = scaled.floor();
              if (scaled - low == 0.5) return low.isEven ? low : low + 1;
              return scaled.round();
            }

            out.setPixelRgb(
              x,
              y,
              byte(0.2 + board + 0.3 * x / w),
              byte(0.25 + board * 0.8 + 0.2 * y / h),
              byte(0.5 - board * 0.5 + 0.1 * x / w),
            );
          }
        }
        return out;
      }(),
  ];
}

TextureReading _read(img.Image image) =>
    readTexture(image.toUint8List(), image.width, image.height, 3);

List<double> _doubles(Object? values) =>
    [for (final v in values! as List) (v as num).toDouble()];

void _expectAll(
    List<double> actual, Object? expected, double within, String reason) {
  final wanted = _doubles(expected);
  expect(actual.length, wanted.length, reason: reason);
  for (var i = 0; i < wanted.length; i++) {
    expect(actual[i], closeTo(wanted[i], within), reason: '$reason [$i]');
  }
}

/// 이 사진에 남은 가장 가는 무늬의 세기(255단계).
double _roughness(img.Image image) {
  var sum = 0.0;
  var count = 0;
  for (var y = 0; y + 1 < image.height; y += 2) {
    for (var x = 0; x + 1 < image.width; x += 2) {
      double luma(int dx, int dy) =>
          image.getPixel(x + dx, y + dy).luminance.toDouble();
      final d = (luma(0, 0) - luma(1, 0) - luma(0, 1) + luma(1, 1)) / 2;
      sum += d * d;
      count++;
    }
  }
  return math.sqrt(sum / count);
}

const _film = CameraTexture(
  grain: [0.03, 0.03, 0.025, 0.012],
  byLight: [
    [1.2, 1, 0.7],
    [1.2, 1, 0.7],
    [1.2, 1, 0.7],
    [1.2, 1, 0.7],
  ],
  color: [0.008, 0.01, 0.012, 0.01],
  edge: [0.6, 0.7, 0.8, 1],
  falloff: 0.3,
);

void main() {
  final fixture = jsonDecode(
    File('test/fixtures/camera_texture_fixture.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final photos = _testPhotos();
  final cases = (fixture['cases'] as List).cast<Map<String, dynamic>>();

  group('기준 구현과 같다', () {
    test('특징', () {
      for (var i = 0; i < photos.length; i++) {
        final photo = photos[i];
        final (sizes, features, calm) =
            textureFeatures(photo.toUint8List(), photo.width, photo.height, 3);
        _expectAll(sizes, cases[i]['sizes'], 1e-9, '크기');
        _expectAll(calm, cases[i]['calm'], 1e-5, '매끈한 곳');
        final expected = cases[i]['features'] as List;
        expect(features.length, expected.length);
        for (var k = 0; k < features.length; k++) {
          _expectAll(features[k], expected[k], 5e-3, '사진 $i 단계 $k');
        }
        _expectAll(
          falloffFeatures(photo.toUint8List(), photo.width, photo.height, 3),
          cases[i]['falloffFeatures'],
          1e-5,
          '가장자리 $i',
        );
      }
    });

    test('잰 값과 얼마나 틀릴지', () {
      for (var i = 0; i < photos.length; i++) {
        final reading = _read(photos[i]);
        final values = cases[i]['values'] as List;
        final doubts = cases[i]['doubts'] as List;
        for (var k = 0; k < kTextureSizes.length; k++) {
          final at = reading.sizes[k];
          final expected = _doubles(values[k]);
          expect(at == null, expected.last < 0, reason: '사진 $i 크기 $k');
          if (at == null) continue;
          _expectAll([at.grain, ...at.byLight, at.color, at.edge], expected,
              4e-3, '사진 $i 크기 $k');
          _expectAll([at.grainDoubt, at.colorDoubt, at.edgeDoubt], doubts[k],
              4e-3, '오차 $i 크기 $k');
        }
        expect(reading.falloff, closeTo(cases[i]['falloff'] as num, 1e-4));
        expect(
            reading.grainShare, closeTo(cases[i]['grainShare'] as num, 1e-3));
      }
    });

    test('여러 장을 섞은 값', () {
      final texture = CameraTexture.blend([for (final p in photos) _read(p)])!;
      final expected = fixture['blend'] as Map<String, dynamic>;
      _expectAll(texture.grain, expected['grain'], 2e-4, '입자');
      _expectAll(texture.color, expected['colour'], 2e-4, '색 노이즈');
      _expectAll([for (final e in texture.edge) e ?? -1], expected['edge'],
          4e-3, '선명한 정도');
      for (var i = 0; i < 4; i++) {
        _expectAll(texture.byLight[i], (expected['byLight'] as List)[i], 4e-3,
            '밝기 비율');
      }
      expect(texture.falloff, closeTo(expected['falloff'] as num, 1e-4));
    });

    test('입힌 화소', () {
      final photo = photos.first;
      _expectAll(grainTile(1, 2).sublist(0, 40), fixture['tile'], 1e-5, '타일');
      final recipe = TextureRecipe(_film, _read(photo), 720 / 400, 1);
      final expected = fixture['recipe'] as Map<String, dynamic>;
      _expectAll(recipe.bands, expected['bands'], 1e-2, '선명');
      _expectAll(recipe.grain, expected['grain'], 4e-4, '입자');
      _expectAll(recipe.color, expected['colour'], 4e-4, '색 입자');

      final made = applyCameraTexture(photo, _film, 1);
      final pixels = fixture['pixels'] as Map<String, dynamic>;
      final at = (pixels['at'] as List).cast<int>();
      final rgb = (pixels['rgb'] as List).cast<List<dynamic>>();
      for (var i = 0; i < at.length; i++) {
        final p = made.getPixel(at[i] % made.width, at[i] ~/ made.width);
        _expectAll([p.r.toDouble(), p.g.toDouble(), p.b.toDouble()], rgb[i],
            1.01, '화소 ${at[i]}');
      }
    });
  });

  test('너무 작은 사진은 재지 않고, 잰 사진이 없으면 질감도 없다', () {
    final small = img.Image(width: 120, height: 120);
    final reading = _read(small);
    expect(reading.sizes, everyElement(isNull));
    expect(CameraTexture.blend([reading]), isNull);
    expect(CameraTexture.blend(const []), isNull);
  });

  test('벽돌처럼 굵게 봐도 그대로인 무늬는 입자로 보지 않는다', () {
    expect(grainShare([7, 8, 8, 7.7], [5, 6, 6, 5]), 0);
    // 매끈한 곳이 없어도 신경망이 답한 입자가 옅어지면 입자다.
    expect(grainShare([7, 8, 8, 7.7], [5, 6, 4, 2]), 1);
    // 굵은 필름 입자는 세 단계 아래에서야 옅어진다.
    expect(grainShare([4, 7, 6, 4], [5, 7, 6]), 1);
  });

  test('쓰지 않기로 한 사진은 세지 않는다', () {
    final rough = _read(photos[2]), clean = _read(photos[1]);
    final onlyClean = CameraTexture.blend([rough, clean], [0, 1])!;
    expect(onlyClean.grain, CameraTexture.blend([clean])!.grain);
    expect(
        onlyClean.grain[2], lessThan(CameraTexture.blend([rough])!.grain[2]));
  });

  test('이미 거친 사진에는 입자를 또 얹지 않는다', () {
    double added(img.Image photo) =>
        TextureRecipe(_film, _read(photo), 720 / 560, 1)
            .grain
            .reduce((a, b) => a + b);
    final rough = applyCameraTexture(photos[1], _film, 1);
    expect(_roughness(rough), greaterThan(_roughness(photos[1]) + 2));
    expect(added(rough), lessThan(added(photos[1]) * 0.9));
  });

  test('담는 정도가 0이면 그대로이고 클수록 진해진다', () {
    final photo = photos[1];
    expect(identical(applyCameraTexture(photo, _film, 0), photo), isTrue);
    final half = _roughness(applyCameraTexture(photo, _film, 0.5));
    final full = _roughness(applyCameraTexture(photo, _film, 1));
    expect(full, greaterThan(half));
    expect(half, greaterThan(_roughness(photo)));
  });

  group('필터 파일', () {
    final lut = buildIdentityCustomLut();

    test('색 표 뒤에 붙인 질감을 그대로 읽는다', () {
      final file = _film.attachTo(lut, 0.5);
      final (texture, amount) = CameraTexture.attachedTo(file)!;
      expect(amount, 0.5);
      _expectAll(texture.toValues(), _film.toValues(), 1e-6, '값');
      expect(Uint8List.sublistView(file, 0, lut.length), lut);
      expect(tryDecodeCustomLut(file)!.values, tryDecodeCustomLut(lut)!.values);
    });

    test('색만 있는 필터와 깨진 파일에서는 질감을 찾지 않는다', () {
      expect(CameraTexture.attachedTo(null), isNull);
      expect(CameraTexture.attachedTo(lut), isNull);
      final cut = _film.attachTo(lut, 1);
      expect(CameraTexture.attachedTo(cut.sublist(0, cut.length - 1)), isNull);
      cut[lut.length] = 0;
      expect(CameraTexture.attachedTo(cut), isNull);
    });

    test('필터를 입힐 때 질감도 입고, 세기를 0으로 내리면 원본이 된다', () {
      final photo = photos[1];
      img.Image apply(Uint8List filter, double intensity) => applyImagePipeline(
            image: photo,
            params: AdjustParams.zero,
            lutBytes: filter,
            intensity: intensity,
          );
      final filter = _film.attachTo(lut, 1);
      expect(_roughness(apply(filter, 1)),
          greaterThan(_roughness(apply(lut, 1)) + 1));
      expect(apply(filter, 0).toUint8List(), photo.toUint8List());
    });

    test('크기가 달라도 화면에서 비슷한 만큼 거칠다', () {
      img.Image flat(int width) {
        final image = img.Image(width: width, height: width * 3 ~/ 4);
        img.fill(image, color: img.ColorRgb8(120, 120, 120));
        return applyCameraTexture(image, _film, 1);
      }

      img.Image shrink(img.Image image) => img.copyResize(image,
          width: 720, interpolation: img.Interpolation.average);
      final small = _roughness(shrink(flat(1440)));
      final large = _roughness(shrink(flat(2880)));
      expect(large / small, closeTo(1, 0.2));
    });
  });
}
