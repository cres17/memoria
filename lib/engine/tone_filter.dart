import 'dart:io';
import 'dart:typed_data';

import 'package:uuid/uuid.dart';

import '../domain/models/adjust_params.dart';
import '../domain/models/filter_preset.dart';
import '../domain/models/filter_recipe.dart';
import 'custom_lut_core.dart';
import 'reference_tone.dart';

// 톤을 필터 파일로 저장하고, 저장한 필터를 다시 연다.

const String _generatorType = 'reference_tone';
const String _toneFile = 'tone.bin';

/// 필터 하나를 만들 재료. 사진이나 경로는 들어 있지 않다.
class ToneFilterRequest {
  final ReferenceTone tone;
  final ToneMix mix;

  /// 사진마다 고른 쓰임. 순서는 [ReferenceTone.weights]와 같다.
  final List<ReferenceRole> roles;

  /// 목록에 보일 작은 그림(JPEG).
  final Uint8List thumbnail;

  /// 열지 못해 빠진 참조 사진의 수.
  final int skippedReferences;

  const ToneFilterRequest({
    required this.tone,
    required this.thumbnail,
    this.mix = const ToneMix(),
    this.roles = const [],
    this.skippedReferences = 0,
  });
}

/// [request]의 톤을 새 필터로 저장한다.
///
/// 필터 옆에 읽은 톤도 남겨, 나중에 참조 사진 없이 [openSavedTone]으로 다시 조절할 수 있다.
Map<String, dynamic> createToneFilter(
  ToneFilterRequest request, {
  required String basePath,
  void Function(String stage, double progress)? onProgress,
}) {
  onProgress?.call('lut_build', 0.3);
  final id = const Uuid().v4();
  final directory = Directory('$basePath/filters/$id')
    ..createSync(recursive: true);
  final lutPath = '${directory.path}/lut.bin';
  final recipe = _bake(request.tone, request.mix, lutPath, {
    ...request.tone.toJson(),
    'roles': [for (final role in request.roles) role.name],
  });
  File('${directory.path}/$_toneFile')
      .writeAsBytesSync(request.tone.toBytes(), flush: true);

  onProgress?.call('thumbnail', 0.9);
  final thumbnailPath = '${directory.path}/thumbnail.jpg';
  File(thumbnailPath).writeAsBytesSync(request.thumbnail, flush: true);

  onProgress?.call('saving', 0.96);
  return {
    'presetId': id,
    'lutPath': lutPath,
    'thumbnailPath': thumbnailPath,
    // 입자와 선명한 정도는 사용자가 만지는 보정값과 섞이지 않게 필터 파일에 담는다.
    'defaultParams': AdjustParams.zero.toJson(),
    'defaultIntensity': 1.0,
    'generatorType': recipe.generatorType,
    'lutStrength': recipe.lutStrength,
    'safetyMetrics': recipe.safetyMetrics,
    'fallbackReason': recipe.fallbackReason,
    'skippedReferenceCount': request.skippedReferences,
    'referenceFusion': recipe.referenceFusion,
    'filterRecipe': recipe.toJson(),
  };
}

/// 사진으로 만든 필터면 저장해 둔 톤과 담은 정도를 돌려준다. 다시 조절할 수 없으면 null이다.
Future<(ReferenceTone, ToneMix)?> openSavedTone(FilterPreset preset) async {
  final file = _toneFileOf(preset);
  if (file == null || !await file.exists()) return null;
  final tone = ReferenceTone.fromBytes(await file.readAsBytes());
  if (tone == null) return null;
  final mix = preset.effectiveRecipe.referenceFusion?['mix'];
  return (
    tone,
    mix is Map
        ? ToneMix.fromJson(Map<String, dynamic>.from(mix))
        : const ToneMix(),
  );
}

/// 다시 조절할 수 있는 필터인지. 파일을 열어 보지 않고 기록만으로 답한다.
bool canReopenTone(FilterPreset preset) => _toneFileOf(preset) != null;

/// 저장한 필터를 [mix]로 다시 굽는다. 이름과 그림은 그대로 둔다.
FilterPreset updateToneFilter(
  FilterPreset preset,
  ReferenceTone tone,
  ToneMix mix,
) {
  final fusion = {...?preset.effectiveRecipe.referenceFusion}..remove('mix');
  return preset.copyWith(
    recipe: _bake(tone, mix, preset.lutPath, fusion,
        references: preset.effectiveRecipe.referenceCount),
    updatedAt: DateTime.now(),
  );
}

FilterRecipe _bake(
  ReferenceTone tone,
  ToneMix mix,
  String lutPath,
  Map<String, dynamic> fusion, {
  int? references,
}) {
  final look = tone.look(mix);
  final lut = constrainCustomLut(
    look.buildLut(),
    monochrome: look.monochrome >= 0.5,
  );
  final texture = tone.texture;
  final bytes = texture == null || mix.texture == 0
      ? lut.bytes
      : texture.attachTo(lut.bytes, mix.texture);
  // 쓰는 도중에 앱이 꺼져도 반쯤 써진 필터가 남지 않게 한다.
  File('$lutPath.tmp')
    ..writeAsBytesSync(bytes, flush: true)
    ..renameSync(lutPath);
  return FilterRecipe(
    lutDimension: customLutDim,
    engineVersion: 'on_device_lut_engine_v4',
    generatorType: _generatorType,
    lutStrength: lut.appliedStrength,
    referenceCount: references ?? tone.weights.length,
    safetyMetrics: lut.report.toJson(),
    referenceFusion: {...fusion, 'mix': mix.toJson()},
    fallbackReason: lut.fallbackReason,
  );
}

File? _toneFileOf(FilterPreset preset) =>
    preset.isCustom && preset.effectiveRecipe.generatorType == _generatorType
        ? File('${File(preset.lutPath).parent.path}/$_toneFile')
        : null;
