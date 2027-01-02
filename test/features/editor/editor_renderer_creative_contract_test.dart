import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:memoria/domain/models/adjust_params.dart';
import 'package:memoria/domain/models/edit_operation.dart';
import 'package:memoria/engine/artistic_effects.dart';
import 'package:memoria/engine/blend_modes.dart' as bm;
import 'package:memoria/engine/photo_frame.dart';
import 'package:memoria/features/editor/editor_render_recipe.dart';
import 'package:memoria/features/editor/editor_renderer.dart';

void main() {
  test('모든 테는 사진의 크기와 가운데를 지키고 둘레만 바꾼다', () async {
    final source = _solid(96, 96, 19, 101, 173);
    for (final frame in PhotoFrame.values) {
      final output = await EditorRenderer.applyVisual(
        source,
        _recipe(creative: CreativeParams(frameIndex: frame.index)),
        const EditorRenderResources(),
      );
      expect((output.width, output.height), (96, 96));
      final center = output.getPixel(48, 44);
      expect([center.r, center.g, center.b], <num>[19, 101, 173],
          reason: frame.name);
      final changed = [
        for (var i = 0; i < 8; i++) output.getPixel(48, i),
      ].any((pixel) => pixel.r != 19);
      expect(changed, isTrue, reason: frame.name);
    }
  });

  test('자르고 돌리는 동안에는 테를 두르지 않는다', () async {
    final source = _solid(32, 32, 19, 101, 173);
    final output = await EditorRenderer.applyVisual(
      source,
      _recipe(creative: const CreativeParams(frameIndex: 0)),
      const EditorRenderResources(hideFrame: true),
    );
    expect(output.getPixel(0, 0).r, 19);
  });

  test('blend and text raster resources composite at their expected positions',
      () async {
    final source = _solid(64, 64, 20, 40, 60);
    final blend = _solid(64, 64, 220, 120, 20);
    final text = img.Image(width: 64, height: 64, numChannels: 4);
    text.setPixelRgba(46, 11, 255, 255, 255, 255);

    final output = await EditorRenderer.applyVisual(
      source,
      _recipe(
        creative: const CreativeParams(
          blendMode: bm.BlendMode.normal,
          blendOpacity: 0.5,
        ),
      ),
      EditorRenderResources(
        blendImageBytes: img.encodePng(blend),
        textOverlayBytes: img.encodePng(text),
      ),
    );

    final blended = output.getPixel(4, 4);
    final textPixel = output.getPixel(46, 11);
    expect([blended.r, blended.g, blended.b], <num>[120, 80, 40]);
    expect([textPixel.r, textPixel.g, textPixel.b], <num>[255, 255, 255]);
  });
}

img.Image _solid(int width, int height, int red, int green, int blue) {
  final image = img.Image(width: width, height: height, numChannels: 4);
  image.clear(img.ColorRgba8(red, green, blue, 255));
  return image;
}

EditorRenderRecipe _recipe({CreativeParams creative = CreativeParams.zero}) =>
    EditorRenderRecipe(
      adjustParams: AdjustParams.zero,
      lutBytes: null,
      intensity: 1,
      crop: CropState.identity,
      cropAspectRatio: null,
      effect: ArtisticEffect.none,
      effectStrength: 1,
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
      tiltActive: false,
      tiltFocusCenter: 0.5,
      tiltBandWidth: 0.3,
      tiltMaxBlur: 0,
      lensActive: false,
      lensFocusDepth: 0,
      lensMaxRadius: 0,
      portrait: PortraitParams.zero,
      creative: creative,
      brushStrokes: const [],
    );
