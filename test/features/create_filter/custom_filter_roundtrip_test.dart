import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:memoria/data/repositories/filter_repository_impl.dart';
import 'package:memoria/domain/models/adjust_params.dart';
import 'package:memoria/domain/models/filter_preset.dart';
import 'package:memoria/domain/models/filter_recipe.dart';
import 'package:memoria/engine/lut_engine.dart';
import 'package:memoria/engine/photo_decode.dart';
import 'package:memoria/engine/reference_tone.dart';
import 'package:memoria/engine/tone_filter.dart';
import 'package:memoria/features/create_filter/create_filter_reference_analyzer.dart';
import 'package:memoria/features/create_filter/create_filter_services.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
  late Directory tempDirectory;

  setUp(() async {
    tempDirectory = await Directory.systemTemp
        .createTemp('memoria-custom-filter-roundtrip-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, (call) async {
      if (call.method == 'getApplicationDocumentsDirectory' ||
          call.method == 'getTemporaryDirectory') {
        return tempDirectory.path;
      }
      return null;
    });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, null);
    if (await tempDirectory.exists()) {
      await tempDirectory.delete(recursive: true);
    }
  });

  test(
    'CF-12 generate save reload and apply are byte-stable',
    () async {
      const sourcePath = 'test/원본_1.jpg';
      final broken = File('${tempDirectory.path}/broken.png');
      await broken.writeAsString('not an image');
      final analysis = await FileCreateFilterReferenceAnalyzer()
          .analyze([broken.path, sourcePath]);
      expect(analysis.readablePaths, [sourcePath]);
      expect(analysis.unreadableCount, 1);
      expect(analysis.tags, isNotEmpty);
      expect(analysis.palette, isNotEmpty);
      final generator = IsolateCreateFilterGenerator(
        timeout: const Duration(seconds: 30),
      );
      final result = await generator.generateStyle(
        ToneFilterRequest(
          tone: analysis.tone!,
          thumbnail: analysis.thumbnail!,
          skippedReferences: analysis.unreadableCount,
        ),
        basePath: tempDirectory.path,
        onProgress: (_, __) {},
      );
      final now = DateTime(2026, 8, 19);
      final preset = FilterPreset(
        id: result['presetId'] as String,
        name: 'Round-trip',
        type: FilterPresetType.custom,
        lutPath: result['lutPath'] as String,
        params: AdjustParams.fromJson(
          Map<String, dynamic>.from(result['defaultParams'] as Map),
        ),
        defaultIntensity: 0.8,
        thumbnailPath: result['thumbnailPath'] as String,
        createdAt: now,
        updatedAt: now,
        recipe: FilterRecipe.fromJson(
          Map<String, dynamic>.from(result['filterRecipe'] as Map),
        ),
      );
      final repository = FilterRepositoryImpl();
      final transaction = CreateFilterCommitTransaction(
        repository: repository,
        previewRenderer: FileCreateFilterPreviewRenderer(),
      );
      final previewPath = await transaction.preview(
        preset: preset,
        sourcePath: sourcePath,
      );
      await transaction.save(preset, previewPath: previewPath);

      final reloaded = await FilterRepositoryImpl().getPresetById(preset.id);
      expect(reloaded, isNotNull);
      expect(reloaded!.effectiveRecipe.generatorType, 'reference_tone');
      expect(reloaded.effectiveRecipe.referenceFusion?['mix'],
          const ToneMix().toJson());
      expect(result['skippedReferenceCount'], 1);
      final preview = img.decodeJpg(await File(previewPath).readAsBytes())!;
      expect(math.max(preview.width, preview.height), 1280);
      final thumbnail =
          img.decodeJpg(await File(preset.thumbnailPath).readAsBytes())!;
      expect((thumbnail.width, thumbnail.height), (480, 480));

      final source = decodePhoto(await File(sourcePath).readAsBytes())!;
      final beforeReload = applyImagePipeline(
        image: source,
        params: preset.params,
        lutBytes: await loadLutBytes(preset.lutPath),
        intensity: preset.defaultIntensity,
      );
      final afterReload = applyImagePipeline(
        image: source,
        params: reloaded.params,
        lutBytes: await loadLutBytes(reloaded.lutPath),
        intensity: reloaded.defaultIntensity,
      );
      final beforeHash = sha256.convert(img.encodePng(beforeReload)).toString();
      final afterHash = sha256.convert(img.encodePng(afterReload)).toString();

      expect(afterHash, beforeHash);
      expect(await repository.getCustomPresets(), hasLength(1));
    },
    // Full-resolution rendering is slow on CI hosts.
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
