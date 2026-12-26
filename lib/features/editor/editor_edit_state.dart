import 'dart:ui' show Offset, Rect;

import 'package:memoria/domain/models/adjust_params.dart';
import 'package:memoria/domain/models/crop_ratio_preset.dart';
import 'package:memoria/domain/models/curve_data.dart';
import 'package:memoria/domain/models/edit_operation.dart';
import 'package:memoria/domain/models/editor_look.dart';
import 'package:memoria/domain/models/filter_preset.dart';
import 'package:memoria/engine/artistic_effects.dart';
import 'package:memoria/engine/blend_modes.dart' as bm;
import 'package:memoria/engine/local_adjust.dart';
import 'package:memoria/engine/portrait_engine.dart';
import 'package:memoria/features/editor/editor_geometry.dart';
import 'package:memoria/features/editor/editor_state_adapter.dart';

/// 필터를 바꾸거나 뺄 때 남길 보정값.
///
/// 사용자가 직접 맞춘 보정은 지킨다. 이전 필터가 함께 넣은 값 그대로일 때만
/// 새 필터가 가진 값으로 바꾼다.
AdjustParams paramsAfterPresetChange({
  required AdjustParams current,
  required FilterPreset? previous,
  required FilterPreset? next,
}) {
  final inherited = previous?.params ?? AdjustParams.zero;
  final untouched = current.toJsonString() == inherited.toJsonString();
  return untouched ? next?.params ?? AdjustParams.zero : current;
}

/// Mutable owner of every user-editable value on [EditorPage].
///
/// Loaded resources, rendering caches, asynchronous progress, and screen
/// navigation deliberately stay outside this type. Snapshot conversion lives
/// here so a new edit field cannot acquire separate history/draft/render
/// mappings inside the page.
class EditorEditState {
  AdjustParams params = AdjustParams.zero;
  FilterPreset? selectedPreset;
  double intensity = 1;
  final Map<CurveChannel, CurveData> curves = {};

  ArtisticEffect effect = ArtisticEffect.none;
  double effectStrength = 1;
  int grainVariant = 3;

  CropRatioPreset cropRatio = CropRatioPreset.free;
  double cropCenterX = 0.5;
  double cropCenterY = 0.5;
  double cropLeft = 0;
  double cropTop = 0;
  double cropRight = 1;
  double cropBottom = 1;
  double rotation = 0;
  bool flipH = false;
  bool flipV = false;
  double perspectiveH = 0;
  double perspectiveV = 0;
  double expandTop = 0;
  double expandBottom = 0;
  double expandLeft = 0;
  double expandRight = 0;
  String expandMode = 'black';

  double portraitSmooth = 0;
  double portraitSpotlight = 0;
  SkinTone skinTone = SkinTone.none;
  double skinToneStrength = 50;
  double portraitBokeh = 0;
  double headYaw = 0;
  double headPitch = 0;

  String? blendImagePath;
  bm.BlendMode blendMode = bm.BlendMode.lighten;
  double blendOpacity = 0.5;
  int frameIndex = -1;
  String overlayText = '';
  double textSize = 32;
  int textColorValue = 0xFFFFFFFF;
  String textFontFamily = 'Montserrat';
  double textX = 0.5;
  double textY = 0.82;
  double textRotation = 0;

  bool selectiveActive = false;
  double selectiveX = 0.5;
  double selectiveY = 0.5;
  double selectiveBrightness = 0;
  double selectiveContrast = 0;
  double selectiveSaturation = 0;
  double selectiveRadius = 0.3;
  final List<SelectivePointState> selectiveExtras = [];
  final List<HealHistoryStroke> healStrokes = [];
  double skyBrightness = 0;
  double skySaturation = 0;
  double skyWarmth = 0;

  bool dodgeBurnActive = false;
  String brushMode = 'dodge';
  double dodgeY = 0.25;
  double dodgeRadius = 0.25;
  double dodgeStrength = 0.3;
  double burnY = 0.75;
  double burnRadius = 0.25;
  double burnStrength = 0.3;
  final List<DodgeBurnStroke> brushStrokes = [];

  bool tiltActive = false;
  double tiltFocusCenter = 0.5;
  double tiltBandWidth = 0.3;
  double tiltMaxBlur = 8;
  bool lensActive = false;
  double lensFocusDepth = 0;
  double lensMaxRadius = 8;

  Rect get cropRect => Rect.fromLTRB(cropLeft, cropTop, cropRight, cropBottom);

  set cropRect(Rect rect) {
    cropLeft = rect.left.clamp(0.0, 1.0);
    cropTop = rect.top.clamp(0.0, 1.0);
    cropRight = rect.right.clamp(0.0, 1.0);
    cropBottom = rect.bottom.clamp(0.0, 1.0);
    cropCenterX = (cropLeft + cropRight) / 2;
    cropCenterY = (cropTop + cropBottom) / 2;
  }

  /// 보이는 그대로 90도 돌린다. 자른 자리와 사진 위에 찍어 둔 보정도 함께 돈다.
  void turnQuarter({required bool clockwise}) {
    rotation = EditorGeometry.normalizeRotation(
      rotation + (clockwise ? 90 : -90),
    );
    cropRect = EditorGeometry.rotateRect(cropRect, clockwise: clockwise);
    // 3:4로 자른 사진은 돌리면 4:3이 된다. 비율 이름만 남아 다시 잘리지 않게 한다.
    if (cropRatio != CropRatioPreset.r1x1) cropRatio = CropRatioPreset.free;
    final horizontal = perspectiveH;
    perspectiveH = _negate(perspectiveV);
    perspectiveV = _negate(horizontal);
    _movePlacedEdits(
      (point) => EditorGeometry.rotatePoint(point, clockwise: clockwise),
    );
  }

  /// 보이는 그대로 좌우([horizontal]) 또는 상하로 뒤집는다.
  void mirror({required bool horizontal}) {
    if (horizontal) {
      flipH = !flipH;
    } else {
      flipV = !flipV;
      tiltFocusCenter = 1 - tiltFocusCenter;
    }
    rotation = EditorGeometry.normalizeRotation(_negate(rotation));
    perspectiveH = _negate(perspectiveH);
    perspectiveV = _negate(perspectiveV);
    cropRect = EditorGeometry.mirrorRect(cropRect, horizontal: horizontal);
    _movePlacedEdits(
      (point) => horizontal
          ? Offset(1 - point.dx, point.dy)
          : Offset(point.dx, 1 - point.dy),
    );
  }

  /// 90도 단위로 돌린 것은 두고 기울기만 정한다.
  void straighten(double degrees) {
    rotation = EditorGeometry.normalizeRotation(
      (rotation / 90).round() * 90.0 + degrees.clamp(-44.9, 44.9),
    );
  }

  /// 돌리고 뒤집은 것을 하나씩 되돌려, 자른 자리와 찍어 둔 보정도 제자리로 보낸다.
  void clearRotation() {
    while (EditorGeometry.quarterTurns(rotation) != 0) {
      turnQuarter(clockwise: false);
    }
    if (flipH) mirror(horizontal: true);
    if (flipV) mirror(horizontal: false);
    rotation = 0;
  }

  static double _negate(double value) => value == 0 ? 0 : -value;

  void _movePlacedEdits(Offset Function(Offset point) move) {
    final selective = move(Offset(selectiveX, selectiveY));
    selectiveX = selective.dx;
    selectiveY = selective.dy;
    for (var i = 0; i < selectiveExtras.length; i++) {
      final point = selectiveExtras[i];
      final moved = move(Offset(point.x, point.y));
      selectiveExtras[i] = SelectivePointState(
        x: moved.dx,
        y: moved.dy,
        brightness: point.brightness,
        contrast: point.contrast,
        saturation: point.saturation,
        radius: point.radius,
      );
    }
    for (var i = 0; i < brushStrokes.length; i++) {
      final stroke = brushStrokes[i];
      final moved = move(Offset(stroke.x, stroke.y));
      brushStrokes[i] = DodgeBurnStroke(
        x: moved.dx,
        y: moved.dy,
        radius: stroke.radius,
        strength: stroke.strength,
        isDodge: stroke.isDodge,
      );
    }
  }

  EditorStateSnapshot toSnapshot({required String localSubTabName}) =>
      EditorStateSnapshot(
        adjustParams: params,
        curves: curves,
        presetId: selectedPreset?.id,
        lutPath: selectedPreset?.lutPath,
        intensity: intensity,
        crop: CropState(
          ratio: cropRatio,
          centerX: cropCenterX,
          centerY: cropCenterY,
          cropLeft: cropLeft,
          cropTop: cropTop,
          cropRight: cropRight,
          cropBottom: cropBottom,
          rotation: rotation,
          flipH: flipH,
          flipV: flipV,
          perspH: perspectiveH,
          perspV: perspectiveV,
          expandTop: expandTop,
          expandBottom: expandBottom,
          expandLeft: expandLeft,
          expandRight: expandRight,
          expandMode: expandMode,
        ),
        portrait: PortraitParams(
          smooth: portraitSmooth,
          spotlight: portraitSpotlight,
          skinTone: skinTone,
          skinToneStrength: skinToneStrength,
          bokeh: portraitBokeh,
          headYaw: headYaw,
          headPitch: headPitch,
        ),
        creative: CreativeParams(
          blendImagePath: blendImagePath,
          blendMode: blendMode,
          blendOpacity: blendOpacity,
          frameIndex: frameIndex,
          overlayText: overlayText,
          textSize: textSize,
          textColorValue: textColorValue,
          textX: textX,
          textY: textY,
          textRotation: textRotation,
          fontFamily: textFontFamily,
        ),
        effects: EditorEffectState(
          artisticEffect: effect.name,
          effectStrength: effectStrength,
          grainVariant: grainVariant,
          selectiveActive: selectiveActive,
          selectiveX: selectiveX,
          selectiveY: selectiveY,
          selectiveBrightness: selectiveBrightness,
          selectiveContrast: selectiveContrast,
          selectiveSaturation: selectiveSaturation,
          selectiveRadius: selectiveRadius,
          selectiveExtras: List.unmodifiable(selectiveExtras),
          healStrokes: List.unmodifiable(healStrokes),
          skyBrightness: skyBrightness,
          skySaturation: skySaturation,
          skyWarmth: skyWarmth,
          dodgeBurnActive: dodgeBurnActive,
          brushMode: brushMode,
          dodgeY: dodgeY,
          dodgeRadius: dodgeRadius,
          dodgeStrength: dodgeStrength,
          burnY: burnY,
          burnRadius: burnRadius,
          burnStrength: burnStrength,
          brushStrokes: brushStrokes
              .map(
                (stroke) => DodgeBurnHistoryStroke(
                  x: stroke.x,
                  y: stroke.y,
                  radius: stroke.radius,
                  strength: stroke.strength,
                  isDodge: stroke.isDodge,
                ),
              )
              .toList(growable: false),
          tiltActive: tiltActive,
          tiltFocusCenter: tiltFocusCenter,
          tiltBandWidth: tiltBandWidth,
          tiltMaxBlur: tiltMaxBlur,
          lensActive: lensActive,
          lensFocusDepth: lensFocusDepth,
          lensMaxRadius: lensMaxRadius,
        ),
        localSubTabName: localSubTabName,
      );

  void restore(
    EditorStateSnapshot state, {
    required FilterPreset? resolvedPreset,
  }) {
    params = state.adjustParams;
    syncCurvesFromParams();
    if (state.curves.isNotEmpty) {
      curves
        ..clear()
        ..addAll(state.curves);
    }
    selectedPreset = resolvedPreset;
    intensity = state.intensity;

    final crop = state.crop;
    cropRatio = crop.ratio;
    cropCenterX = crop.centerX;
    cropCenterY = crop.centerY;
    cropLeft = crop.cropLeft;
    cropTop = crop.cropTop;
    cropRight = crop.cropRight;
    cropBottom = crop.cropBottom;
    rotation = crop.rotation;
    flipH = crop.flipH;
    flipV = crop.flipV;
    perspectiveH = crop.perspH;
    perspectiveV = crop.perspV;
    expandTop = crop.expandTop;
    expandBottom = crop.expandBottom;
    expandLeft = crop.expandLeft;
    expandRight = crop.expandRight;
    expandMode = crop.expandMode;

    final portrait = state.portrait;
    portraitSmooth = portrait.smooth;
    portraitSpotlight = portrait.spotlight;
    skinTone = portrait.skinTone;
    skinToneStrength = portrait.skinToneStrength;
    portraitBokeh = portrait.bokeh;
    headYaw = portrait.headYaw;
    headPitch = portrait.headPitch;

    final creative = state.creative;
    blendImagePath = creative.blendImagePath;
    blendMode = creative.blendMode;
    blendOpacity = creative.blendOpacity;
    frameIndex = creative.frameIndex;
    overlayText = creative.overlayText;
    textSize = creative.textSize;
    textColorValue = creative.textColorValue;
    textX = creative.textX;
    textY = creative.textY;
    textRotation = creative.textRotation;
    textFontFamily = creative.fontFamily;

    final effects = state.effects;
    effect = ArtisticEffect.values.firstWhere(
      (value) => value.name == effects.artisticEffect,
      orElse: () => ArtisticEffect.none,
    );
    effectStrength = effects.effectStrength;
    grainVariant = effects.grainVariant;
    selectiveActive = effects.selectiveActive;
    selectiveX = effects.selectiveX;
    selectiveY = effects.selectiveY;
    selectiveBrightness = effects.selectiveBrightness;
    selectiveContrast = effects.selectiveContrast;
    selectiveSaturation = effects.selectiveSaturation;
    selectiveRadius = effects.selectiveRadius;
    selectiveExtras
      ..clear()
      ..addAll(effects.selectiveExtras);
    healStrokes
      ..clear()
      ..addAll(effects.healStrokes);
    skyBrightness = effects.skyBrightness;
    skySaturation = effects.skySaturation;
    skyWarmth = effects.skyWarmth;
    dodgeBurnActive = effects.dodgeBurnActive;
    brushMode = effects.brushMode;
    dodgeY = effects.dodgeY;
    dodgeRadius = effects.dodgeRadius;
    dodgeStrength = effects.dodgeStrength;
    burnY = effects.burnY;
    burnRadius = effects.burnRadius;
    burnStrength = effects.burnStrength;
    brushStrokes
      ..clear()
      ..addAll(
        effects.brushStrokes.map(
          (stroke) => DodgeBurnStroke(
            x: stroke.x,
            y: stroke.y,
            radius: stroke.radius,
            strength: stroke.strength,
            isDodge: stroke.isDodge,
          ),
        ),
      );
    tiltActive = effects.tiltActive;
    tiltFocusCenter = effects.tiltFocusCenter;
    tiltBandWidth = effects.tiltBandWidth;
    tiltMaxBlur = effects.tiltMaxBlur;
    lensActive = effects.lensActive;
    lensFocusDepth = effects.lensFocusDepth;
    lensMaxRadius = effects.lensMaxRadius;
  }

  /// 사진마다 달라지는 값을 뺀 보정 룩을 복사한다.
  EditorLook captureLook() => EditorLook(
        params: params,
        presetId: selectedPreset?.id,
        intensity: intensity,
        artisticEffect: effect.name,
        effectStrength: effectStrength,
        grainVariant: grainVariant,
        portrait: PortraitParams(
          smooth: portraitSmooth,
          spotlight: portraitSpotlight,
          skinTone: skinTone,
          skinToneStrength: skinToneStrength,
          bokeh: portraitBokeh,
          headYaw: headYaw,
          headPitch: headPitch,
        ),
      );

  /// [captureLook]으로 만든 룩을 붙여넣는다. 크롭·부분 보정·텍스트 등은 건드리지 않는다.
  void applyLook(EditorLook look, {required FilterPreset? resolvedPreset}) {
    params = look.params;
    syncCurvesFromParams();
    selectedPreset = resolvedPreset;
    intensity = look.intensity;
    effect = ArtisticEffect.values.firstWhere(
      (value) => value.name == look.artisticEffect,
      orElse: () => ArtisticEffect.none,
    );
    effectStrength = look.effectStrength;
    grainVariant = look.grainVariant;
    portraitSmooth = look.portrait.smooth;
    portraitSpotlight = look.portrait.spotlight;
    skinTone = look.portrait.skinTone;
    skinToneStrength = look.portrait.skinToneStrength;
    portraitBokeh = look.portrait.bokeh;
    headYaw = look.portrait.headYaw;
    headPitch = look.portrait.headPitch;
  }

  void syncCurvesFromParams() {
    curves
      ..clear()
      ..addEntries([
        if (params.luminanceCurve != null)
          MapEntry(CurveChannel.luminance, params.luminanceCurve!),
        if (params.rgbCurve != null)
          MapEntry(CurveChannel.rgb, params.rgbCurve!),
        if (params.redCurve != null)
          MapEntry(CurveChannel.red, params.redCurve!),
        if (params.greenCurve != null)
          MapEntry(CurveChannel.green, params.greenCurve!),
        if (params.blueCurve != null)
          MapEntry(CurveChannel.blue, params.blueCurve!),
      ]);
  }
}
