import 'dart:ui' show Offset, Rect, Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:memoria/domain/models/crop_ratio_preset.dart';
import 'package:memoria/domain/models/edit_operation.dart';
import 'package:memoria/domain/models/filter_preset.dart';
import 'package:memoria/domain/models/adjust_params.dart';
import 'package:memoria/features/editor/editor_edit_state.dart';
import 'package:memoria/features/editor/editor_geometry.dart';
import 'package:memoria/features/editor/editor_renderer.dart';

void main() {
  test('containRect centres the photo inside the viewport', () {
    expect(
      EditorGeometry.containRect(const Size(390, 440), const Size(48, 32)),
      const Rect.fromLTWH(0, 90, 390, 260),
    );
  });

  test('rotation splits into quarter turns and a small straightening angle',
      () {
    expect(EditorGeometry.quarterTurns(-90), 3);
    expect(EditorGeometry.quarterTurns(97), 1);
    expect(EditorGeometry.straighten(97), 7);
    expect(EditorGeometry.straighten(-12), -12);
    expect(EditorGeometry.normalizeRotation(190), -170);
    expect(EditorGeometry.normalizeRotation(-180), 180);
  });

  test('straightenScale keeps the largest rectangle inside the turned photo',
      () {
    expect(EditorGeometry.straightenScale(400, 300, 0), 1);
    final small = EditorGeometry.straightenScale(400, 300, 5);
    final large = EditorGeometry.straightenScale(400, 300, 30);
    expect(small, inExclusiveRange(0.8, 1));
    expect(large, lessThan(small));
    expect(EditorGeometry.straightenScale(400, 300, -5), small);
  });

  /// 화면에 보이는 사진을 그대로 돌리거나 뒤집은 것과, 편집 값을 바꿔 다시 그린
  /// 결과가 같아야 한다.
  img.Image render(EditorEditState state, img.Image source) =>
      EditorRenderer.prepareExportSource(
        source,
        state.toSnapshot(localSubTabName: 'tiltShift').toRenderRecipe(
              lutBytes: null,
              cropAspectRatio: null,
            ),
      );

  final source = img.Image(width: 80, height: 60);
  for (final pixel in source) {
    pixel.setRgb(pixel.x * 3, pixel.y * 4, (pixel.x + pixel.y) % 200);
  }

  EditorEditState cropped() => EditorEditState()
    ..cropRect = const Rect.fromLTRB(0.25, 0.1, 0.75, 0.6)
    ..cropRatio = CropRatioPreset.r4x3
    ..flipV = true;

  test('a quarter turn rotates exactly what was on screen', () {
    final state = cropped();
    final before = render(state, source);
    state.turnQuarter(clockwise: true);
    expect(
      render(state, source).getBytes(),
      img.copyRotate(before, angle: 90).getBytes(),
    );
    expect(state.cropRatio, CropRatioPreset.free);
    state.turnQuarter(clockwise: false);
    expect(render(state, source).getBytes(), before.getBytes());
  });

  test('mirroring flips exactly what was on screen, also after a turn', () {
    final state = cropped()..turnQuarter(clockwise: true);
    final before = render(state, source);
    state.mirror(horizontal: true);
    expect(
      render(state, source).getBytes(),
      img.copyFlip(before, direction: img.FlipDirection.horizontal).getBytes(),
    );
    state
      ..mirror(horizontal: true)
      ..mirror(horizontal: false);
    expect(
      render(state, source).getBytes(),
      img.copyFlip(before, direction: img.FlipDirection.vertical).getBytes(),
    );
  });

  test('placed edits move with the photo and return when rotation is cleared',
      () {
    final state = cropped()
      ..selectiveActive = true
      ..selectiveX = 0.2
      ..selectiveY = 0.1
      ..flipV = false;
    state.turnQuarter(clockwise: true);
    expect(Offset(state.selectiveX, state.selectiveY), const Offset(0.9, 0.2));
    state
      ..mirror(horizontal: true)
      ..straighten(8);
    expect(EditorGeometry.straighten(state.rotation), closeTo(8, 1e-9));

    state.clearRotation();
    expect(state.rotation, 0);
    expect(state.flipH || state.flipV, isFalse);
    expect(state.selectiveX, closeTo(0.2, 1e-9));
    expect(state.selectiveY, closeTo(0.1, 1e-9));
    expect(state.cropLeft, closeTo(0.25, 1e-9));
    expect(state.cropBottom, closeTo(0.6, 1e-9));
  });

  test('a filter replaces only values that came from the previous filter', () {
    FilterPreset preset(AdjustParams params) =>
        BuiltinPresets.fujiProvia.copyWith(params: params);
    const warm = AdjustParams(temperature: 10);
    const cool = AdjustParams(temperature: -10);

    expect(
      paramsAfterPresetChange(
        current: warm,
        previous: preset(warm),
        next: preset(cool),
      ).temperature,
      -10,
    );
    expect(
      paramsAfterPresetChange(
        current: const AdjustParams(temperature: 10, exposure: 1),
        previous: preset(warm),
        next: preset(cool),
      ).exposure,
      1,
    );
    expect(
      paramsAfterPresetChange(
        current: const AdjustParams(exposure: 1),
        previous: null,
        next: null,
      ).exposure,
      1,
    );
  });

  test('live rotation keeps the same framing as the saved photo', () {
    const crop = CropState(
      rotation: 97,
      cropLeft: 0.1,
      cropRight: 0.9,
      cropTop: 0.2,
      cropBottom: 0.8,
    );
    final size = SpatialPreviewPainter.outputSize(const Size(400, 300), crop);
    expect(size.width / size.height, closeTo(300 * 0.8 / (400 * 0.6), 1e-9));
  });
}
