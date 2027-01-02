import 'dart:typed_data';

import 'package:memoria/domain/models/adjust_params.dart';
import 'package:memoria/domain/models/edit_operation.dart';
import 'package:memoria/engine/artistic_effects.dart';
import 'package:memoria/engine/camera_texture.dart';
import 'package:memoria/engine/inpainting.dart';
import 'package:memoria/engine/local_adjust.dart';
import 'package:memoria/engine/sky_mask.dart';

/// Immutable, transport-safe description of the visual editor state.
///
/// Preview and export must receive the same recipe. Source-specific data
/// (decoded pixels, output path, segmentation and text raster) deliberately
/// lives outside this type so a recipe stays a single source of truth for the
/// user's edit decisions and can cross an isolate boundary unchanged.
class EditorRenderRecipe {
  final AdjustParams adjustParams;
  final Uint8List? lutBytes;
  final double intensity;
  final CropState crop;
  final double? cropAspectRatio;
  final ArtisticEffect effect;
  final double effectStrength;
  final int grainVariant;
  final bool selectiveActive;
  final double selectiveX;
  final double selectiveY;
  final double selectiveBrightness;
  final double selectiveContrast;
  final double selectiveSaturation;
  final double selectiveRadius;
  final List<LocalSelectivePoint> selectiveExtras;
  final List<HealSpot> healStrokes;
  final SkyAdjust sky;

  /// 미리보기에서 하늘로 인식한 영역을 주황으로 덧칠해 보여 줄 때만 true. 내보내기에는 쓰지 않는다.
  final bool skyShowMask;
  final bool dodgeBurnActive;
  final double dodgeStrength;
  final double dodgeY;
  final double dodgeRadius;
  final double burnStrength;
  final double burnY;
  final double burnRadius;
  final bool tiltActive;
  final double tiltFocusCenter;
  final double tiltBandWidth;
  final double tiltMaxBlur;
  final bool lensActive;
  final double lensFocusDepth;
  final double lensMaxRadius;
  final PortraitParams portrait;
  final CreativeParams creative;
  final List<DodgeBurnStroke> brushStrokes;

  EditorRenderRecipe({
    required this.adjustParams,
    required this.lutBytes,
    required this.intensity,
    required this.crop,
    required this.cropAspectRatio,
    required this.effect,
    required this.effectStrength,
    required this.grainVariant,
    required this.selectiveActive,
    required this.selectiveX,
    required this.selectiveY,
    required this.selectiveBrightness,
    required this.selectiveContrast,
    required this.selectiveSaturation,
    required this.selectiveRadius,
    required this.dodgeBurnActive,
    required this.dodgeStrength,
    required this.dodgeY,
    required this.dodgeRadius,
    required this.burnStrength,
    required this.burnY,
    required this.burnRadius,
    required this.tiltActive,
    required this.tiltFocusCenter,
    required this.tiltBandWidth,
    required this.tiltMaxBlur,
    required this.lensActive,
    required this.lensFocusDepth,
    required this.lensMaxRadius,
    required this.portrait,
    required this.creative,
    required List<DodgeBurnStroke> brushStrokes,
    List<LocalSelectivePoint> selectiveExtras = const [],
    List<HealSpot> healStrokes = const [],
    this.sky = const SkyAdjust(),
    this.skyShowMask = false,
  })  : brushStrokes = List.unmodifiable(brushStrokes),
        selectiveExtras = List.unmodifiable(selectiveExtras),
        healStrokes = List.unmodifiable(healStrokes);

  /// 점마다 색만 바꾸는 편집인지. 이때만 `adjust.frag`가 저장할 때와 같은 그림을 그린다.
  /// 이웃한 점을 함께 보거나 색을 바꾼 뒤에 무언가를 더 얹으면 그림을 새로 만들어 보여 준다.
  bool get isColorOnly {
    final p = adjustParams;
    return p.sharpen == 0 &&
        p.structure == 0 &&
        p.clarity == 0 &&
        p.luminanceNR == 0 &&
        p.colourNR == 0 &&
        p.glowStrength == 0 &&
        p.hdrStrength == 0 &&
        p.lightLeakStrength == 0 &&
        p.halationStrength == 0 &&
        p.grainStrength == 0 &&
        (p.luminanceCurve?.isLinear ?? true) &&
        CameraTexture.attachedTo(lutBytes) == null &&
        effect == ArtisticEffect.none &&
        !selectiveActive &&
        selectiveExtras.isEmpty &&
        sky.isNeutral &&
        !skyShowMask &&
        !dodgeBurnActive &&
        !tiltActive &&
        !lensActive &&
        creative.isZero;
  }
}
