import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:memoria/domain/models/adjust_params.dart';
import 'package:memoria/domain/models/filter_preset.dart';
import 'package:memoria/domain/models/filter_recipe.dart';
import 'package:memoria/engine/reference_tone.dart';
import 'package:memoria/engine/tone_filter.dart';

import '../support/tone_fixtures.dart';

void main() {
  late Directory directory;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('memoria-tone-filter-');
  });
  tearDown(() => directory.delete(recursive: true));

  FilterPreset save(ToneFilterRequest request) {
    final result = createToneFilter(request, basePath: directory.path);
    final now = DateTime(2026, 12, 25);
    return FilterPreset(
      id: result['presetId'] as String,
      name: '노을',
      type: FilterPresetType.custom,
      lutPath: result['lutPath'] as String,
      params: AdjustParams.zero,
      defaultIntensity: result['defaultIntensity'] as double,
      thumbnailPath: result['thumbnailPath'] as String,
      createdAt: now,
      updatedAt: now,
      recipe: FilterRecipe.fromJson(
          Map<String, dynamic>.from(result['filterRecipe'] as Map)),
    );
  }

  test('필터와 함께 톤, 담은 정도, 쓰임을 남기고 사진 경로는 남기지 않는다', () {
    final images = [
      for (var i = 1; i <= 3; i++) toneScene(i, grade: warmGrade)
    ];
    final request = toneRequest(images, mix: const ToneMix(light: 0.5));
    final preset = save(ToneFilterRequest(
      tone: request.tone,
      mix: request.mix,
      thumbnail: request.thumbnail,
      roles: const [
        ReferenceRole.even,
        ReferenceRole.lightOnly,
        ReferenceRole.colorOnly,
      ],
      skippedReferences: 1,
    ));

    final recipe = preset.effectiveRecipe;
    expect(recipe.generatorType, 'reference_tone');
    expect(recipe.engineVersion, 'on_device_lut_engine_v4');
    expect(recipe.referenceCount, 3);
    expect(recipe.fallbackReason, isNull);
    expect(recipe.referenceFusion?['mix'], request.mix.toJson());
    expect(
        recipe.referenceFusion?['roles'], ['even', 'lightOnly', 'colorOnly']);
    expect(jsonEncode(recipe.toJson()), isNot(contains(directory.path)));
    expect(preset.defaultIntensity, 1);
    final thumbnail =
        img.decodeJpg(File(preset.thumbnailPath).readAsBytesSync());
    expect(thumbnail, isNotNull);
  });

  test('참조 사진 없이 다시 열어 바꾸면 처음부터 그렇게 만든 것과 같다', () async {
    final request = toneRequest([toneScene(1, grade: warmGrade)]);
    final preset = save(request);
    expect(canReopenTone(preset), isTrue);
    final (tone, mix) = (await openSavedTone(preset))!;
    expect(mix, const ToneMix());

    const changed = ToneMix(light: 1.6, saturation: 0.4, warmth: -0.5);
    final updated = updateToneFilter(preset, tone, changed);
    expect(updated.id, preset.id);
    expect(updated.name, '노을');
    expect(updated.lutPath, preset.lutPath);
    expect(updated.updatedAt.isAfter(preset.updatedAt), isTrue);
    expect(updated.effectiveRecipe.referenceCount, 1);
    expect((await openSavedTone(updated))!.$2, changed);

    final direct = save(ToneFilterRequest(
        tone: request.tone, mix: changed, thumbnail: request.thumbnail));
    final a = File(updated.lutPath).readAsBytesSync().buffer.asUint16List();
    final b = File(direct.lutPath).readAsBytesSync().buffer.asUint16List();
    // 반정밀도 한두 단계 안에서만 다르다.
    for (var i = 0; i < a.length; i += 97) {
      expect((a[i] - b[i]).abs(), lessThan(8));
    }
    expect(Directory(File(updated.lutPath).parent.path).listSync().length, 3,
        reason: '쓰다 만 파일이 남지 않는다');
  });

  test('톤이 없는 필터는 다시 열 수 없다고 답한다', () async {
    final preset = save(toneRequest([toneScene(1)]));
    final pair = preset.copyWith(
      recipe: FilterRecipe(
        lutDimension: 65,
        engineVersion: 'v1',
        generatorType: 'personalized_pair_fit',
        lutStrength: 1,
        referenceCount: 0,
      ),
    );
    expect(canReopenTone(pair), isFalse);
    expect(await openSavedTone(pair), isNull);

    File('${File(preset.lutPath).parent.path}/tone.bin')
        .writeAsBytesSync([1, 2]);
    expect(await openSavedTone(preset), isNull);
  });
}
