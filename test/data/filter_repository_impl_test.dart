import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memoria/data/repositories/filter_repository_impl.dart';
import 'package:memoria/domain/models/adjust_params.dart';
import 'package:memoria/domain/models/filter_preset.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('memoria_filters_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, (call) async {
      if (call.method == 'getApplicationDocumentsDirectory') {
        return tempDir.path;
      }
      return null;
    });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, null);
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('renaming a custom preset preserves its id and index entry', () async {
    final repo = FilterRepositoryImpl();
    final createdAt = DateTime(2026, 6, 4);
    final preset = FilterPreset(
      id: 'custom_stable_id',
      name: 'Warm Walk',
      type: FilterPresetType.custom,
      lutPath: '${tempDir.path}/filters/custom_stable_id/lut.bin',
      params: const AdjustParams(exposure: 0.1),
      defaultIntensity: 0.8,
      thumbnailPath: '${tempDir.path}/filters/custom_stable_id/thumb.jpg',
      createdAt: createdAt,
      updatedAt: createdAt,
    );

    await repo.savePreset(preset);
    await repo.updatePreset(preset.copyWith(name: 'Golden Walk'));

    final renamed = await repo.getPresetById('custom_stable_id');
    expect(renamed, isNotNull);
    expect(renamed!.id, equals('custom_stable_id'));
    expect(renamed.name, equals('Golden Walk'));

    final filtersDir = Directory('${tempDir.path}/filters');
    final metaFile = File('${filtersDir.path}/custom_stable_id/meta.json');
    final indexFile = File('${filtersDir.path}/filters_index.json');
    final metaJson = jsonDecode(await metaFile.readAsString()) as Map;
    final indexJson = jsonDecode(await indexFile.readAsString()) as List;

    expect(metaJson['id'], equals('custom_stable_id'));
    expect(indexJson, equals(['custom_stable_id']));
    expect(Directory('${filtersDir.path}/Golden Walk').existsSync(), isFalse);
  });

  test('앱이 업데이트되어 문서 폴더가 옮겨져도 필터 파일을 찾는다', () async {
    final createdAt = DateTime.utc(2026, 12, 25);
    const old = '/var/mobile/Containers/Data/Application/OLD-ID/Documents';
    await FilterRepositoryImpl().savePreset(FilterPreset(
      id: 'moved',
      name: '노을',
      type: FilterPresetType.custom,
      lutPath: '$old/filters/moved/lut.bin',
      params: AdjustParams.zero,
      defaultIntensity: 1,
      thumbnailPath: '$old/filters/moved/thumbnail.jpg',
      createdAt: createdAt,
      updatedAt: createdAt,
    ));

    final found = (await FilterRepositoryImpl().getCustomPresets()).single;
    expect(found.lutPath, '${tempDir.path}/filters/moved/lut.bin');
    expect(found.thumbnailPath, '${tempDir.path}/filters/moved/thumbnail.jpg');
  });

  test('corrupt index is quarantined and rebuilt from orphan metadata',
      () async {
    final repo = FilterRepositoryImpl();
    final createdAt = DateTime.utc(2026, 8, 25);
    final preset = FilterPreset(
      id: 'orphaned_preset',
      name: 'Recovered',
      type: FilterPresetType.custom,
      lutPath: '',
      params: AdjustParams.zero,
      defaultIntensity: 1,
      thumbnailPath: '',
      createdAt: createdAt,
      updatedAt: createdAt,
    );
    final filtersDir = Directory('${tempDir.path}/filters');
    await Directory('${filtersDir.path}/${preset.id}').create(recursive: true);
    await File('${filtersDir.path}/${preset.id}/meta.json')
        .writeAsString(preset.toJsonString());
    await File('${filtersDir.path}/filters_index.json')
        .writeAsString('{broken');

    final presets = await repo.getCustomPresets();

    expect(presets.single.id, preset.id);
    expect(
      await File('${filtersDir.path}/filters_index.json').readAsString(),
      '["orphaned_preset"]',
    );
    expect(
      filtersDir.listSync().whereType<File>().any(
            (file) => file.path.contains('filters_index.json.corrupt.'),
          ),
      isTrue,
    );
  });

  test('an unreadable preset stays indexed while a deleted one is dropped',
      () async {
    final repo = FilterRepositoryImpl();
    final createdAt = DateTime.utc(2026, 12, 1);
    FilterPreset preset(String id) => FilterPreset(
          id: id,
          name: id,
          type: FilterPresetType.custom,
          lutPath: '',
          params: AdjustParams.zero,
          defaultIntensity: 1,
          thumbnailPath: '',
          createdAt: createdAt,
          updatedAt: createdAt,
        );
    for (final id in ['good', 'unreadable', 'deleted']) {
      await repo.savePreset(preset(id));
    }
    final filters = '${tempDir.path}/filters';
    final meta = File('$filters/unreadable/meta.json');
    final original = await meta.readAsString();
    await meta.writeAsString('{broken');
    await Directory('$filters/deleted').delete(recursive: true);

    expect((await repo.getCustomPresets()).map((p) => p.id), ['good']);
    expect(
      jsonDecode(await File('$filters/filters_index.json').readAsString()),
      ['good', 'unreadable'],
    );

    // Once the file can be read again the filter comes back by itself.
    await meta.writeAsString(original);
    expect(
      (await repo.getCustomPresets()).map((p) => p.id),
      ['good', 'unreadable'],
    );
  });
}
