import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:memoria/domain/models/adjust_params.dart';
import 'package:memoria/domain/models/edit_operation.dart';
import 'package:memoria/engine/artistic_effects.dart';
import 'package:memoria/engine/fast_blur.dart';
import 'package:memoria/engine/reference_blur.dart';
import 'package:memoria/features/editor/editor_render_recipe.dart';
import 'package:memoria/features/editor/editor_renderer.dart';

img.Image _noise(int width, int height, {int channels = 3}) {
  final random = math.Random(7);
  final image = img.Image(width: width, height: height, numChannels: channels);
  for (final pixel in image) {
    pixel.setRgba(random.nextInt(256), random.nextInt(256), random.nextInt(256),
        channels == 4 ? random.nextInt(256) : 255);
  }
  return image;
}

img.Image _shrink(img.Image image, int longEdge) {
  final factor = math.max(image.width, image.height) / longEdge;
  return factor <= 1 ? image : reduceByArea(image, factor);
}

double _difference(img.Image a, img.Image b) {
  expect((a.width, a.height), (b.width, b.height));
  var sum = 0.0;
  for (var y = 0; y < a.height; y++) {
    for (var x = 0; x < a.width; x++) {
      final p = a.getPixel(x, y);
      final q = b.getPixel(x, y);
      sum += (p.r - q.r).abs() + (p.g - q.g).abs() + (p.b - q.b).abs();
    }
  }
  return sum / (3 * a.width * a.height);
}

img.Image _blur(img.Image source, int radius) {
  final blur = ReferenceBlur(img.Image.from(source), radius);
  blur.operation.resolveCpu();
  return blur.result;
}

EditorRenderRecipe _recipe({
  AdjustParams params = AdjustParams.zero,
  ArtisticEffect effect = ArtisticEffect.none,
  double tilt = 0,
  double lens = 0,
  double smooth = 0,
}) =>
    EditorRenderRecipe(
      adjustParams: params,
      lutBytes: null,
      intensity: 1,
      crop: const CropState(),
      cropAspectRatio: null,
      effect: effect,
      effectStrength: 1,
      grainVariant: 0,
      selectiveActive: false,
      selectiveX: 0.5,
      selectiveY: 0.5,
      selectiveBrightness: 0,
      selectiveContrast: 0,
      selectiveSaturation: 0,
      selectiveRadius: 0.3,
      dodgeBurnActive: false,
      dodgeStrength: 0,
      dodgeY: 0.5,
      dodgeRadius: 0.3,
      burnStrength: 0,
      burnY: 0.5,
      burnRadius: 0.3,
      tiltActive: tilt > 0,
      tiltFocusCenter: 0.5,
      tiltBandWidth: 0.3,
      tiltMaxBlur: tilt,
      lensActive: lens > 0,
      lensFocusDepth: 0,
      lensMaxRadius: lens,
      portrait: PortraitParams(smooth: smooth),
      creative: CreativeParams.zero,
      brushStrokes: const [],
    );

void main() {
  group('크기를 바꾸는 계산', () {
    test('정수 배로 줄이면 칸 안의 평균과 같다', () {
      for (final channels in [3, 4]) {
        final source = _noise(12, 8, channels: channels);
        final small = reduceByArea(source, 4);
        expect((small.width, small.height), (3, 2));
        var sum = 0.0;
        for (var y = 4; y < 8; y++) {
          for (var x = 8; x < 12; x++) {
            sum += source.getPixel(x, y).g;
          }
        }
        expect(small.getPixel(2, 1).g, closeTo(sum / 16, 0.51));
      }
    });

    test('나누어떨어지지 않는 크기도 전체 밝기를 지킨다', () {
      double mean(img.Image image) =>
          image.fold<double>(0, (sum, pixel) => sum + pixel.g) /
          (image.width * image.height);
      final source = _noise(101, 67);
      final small = reduceByArea(source, 2.7);
      expect((small.width, small.height), (37, 25));
      expect(mean(small), closeTo(mean(source), 0.6));
    });

    test('한 가지 색은 줄였다 키워도 그대로다', () {
      final flat = img.Image(width: 97, height: 53);
      img.fill(flat, color: img.ColorRgb8(255, 128, 3));
      final back = enlargeSmoothly(reduceByArea(flat, 5.36), 97, 53);
      expect(back.toUint8List(), flat.toUint8List());
    });
  });

  group('사진 크기와 상관없는 흐림', () {
    test('화면 크기 이하에서는 예전 계산과 바이트까지 같다', () {
      final source = _noise(kBlurReferenceEdge, 90, channels: 4);
      expect(blurScaleFor(kBlurReferenceEdge, 90), 1);
      for (final radius in [1, 2, 7, 10]) {
        final expected =
            fastGaussianBlur(img.Image.from(source), radius: radius);
        expect(_blur(source, radius).toUint8List(), expected.toUint8List());
      }
    });

    test('세 배 큰 사진을 흐려도 화면에서 본 것과 같다', () {
      final photo = img
          .decodeImage(
              File('assets/images/summer_sapporo.jpg').readAsBytesSync())!
          .convert(numChannels: 3);
      final large = img.copyResize(photo,
          width: 2160,
          height: (photo.height * 2160 / photo.width).round(),
          interpolation: img.Interpolation.linear);
      final small = _shrink(large, kBlurReferenceEdge);
      for (final radius in [1, 2, 5, 8, 20]) {
        final shown = _blur(small, radius);
        final saved = _shrink(_blur(large, radius), kBlurReferenceEdge);
        expect(_difference(shown, saved), lessThan(1.2), reason: '반지름 $radius');
      }
    });
  });

  test('저장한 사진이 편집 화면에서 본 효과와 같다', () async {
    final photo = img
        .decodeImage(
            File('assets/images/summer_sapporo.jpg').readAsBytesSync())!
        .convert(numChannels: 4);
    final large = img.copyResize(photo,
        width: 2160,
        height: (photo.height * 2160 / photo.width).round(),
        interpolation: img.Interpolation.linear);
    final small = _shrink(large, kBlurReferenceEdge);
    final face = EditorRenderResources(
      segmentMask: Float32List(16)..fillRange(0, 16, 1),
      segmentMaskWidth: 4,
      segmentMaskHeight: 4,
    );

    for (final (name, recipe) in [
      ('틸트 시프트', _recipe(tilt: 8)),
      ('원형 초점 흐림', _recipe(lens: 8)),
      ('피부결', _recipe(smooth: 80)),
      ('선명도', _recipe(params: const AdjustParams(clarity: 80))),
      ('구조', _recipe(params: const AdjustParams(structure: 100))),
      ('샤픈', _recipe(params: const AdjustParams(sharpen: 60))),
      ('글로우', _recipe(params: const AdjustParams(glowStrength: 60))),
      ('할레이션', _recipe(params: const AdjustParams(halationStrength: 80))),
      ('HDR', _recipe(params: const AdjustParams(hdrStrength: 60))),
      ('HDR 스타일', _recipe(effect: ArtisticEffect.hdrStrong)),
      ('드라마', _recipe(effect: ArtisticEffect.drama2)),
    ]) {
      final shown = await EditorRenderer.renderPreview(
        source: small.clone(),
        recipe: recipe,
        resources: face,
      );
      final saved = _shrink(
        await EditorRenderer.renderExport(
          source: large.clone(),
          recipe: recipe,
          resources: face,
        ),
        kBlurReferenceEdge,
      );
      final effect = _difference(shown, small);
      expect(effect, greaterThan(0.5), reason: '$name: 효과가 보여야 한다');
      expect(_difference(saved, small), closeTo(effect, effect * 0.15),
          reason: '$name: 저장한 뒤의 세기');
      expect(_difference(shown, saved), lessThan(math.max(0.8, effect * 0.25)),
          reason: '$name: 화면과 저장한 사진의 차이');
    }
  });

  test('필름 입자는 크게 저장해도 화면과 같은 자리에 같은 크기로 보인다', () async {
    final large = img.Image(width: 2160, height: 1441, numChannels: 4);
    img.fill(large, color: img.ColorRgba8(128, 128, 128, 255));
    final small = _shrink(large, kBlurReferenceEdge);
    final recipe =
        _recipe(params: const AdjustParams(grainStrength: 80, grainSize: 2));
    final shown =
        await EditorRenderer.renderPreview(source: small, recipe: recipe);
    final saved = _shrink(
      await EditorRenderer.renderExport(source: large, recipe: recipe),
      kBlurReferenceEdge,
    );
    final effect = _difference(shown, small);
    expect(_difference(saved, small), closeTo(effect, effect * 0.25));
    expect(_difference(shown, saved), lessThan(effect * 0.5));
  });
}
