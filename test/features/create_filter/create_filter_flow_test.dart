import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:memoria/domain/models/filter_preset.dart';
import 'package:memoria/domain/repositories/filter_repository.dart';
import 'package:memoria/features/create_filter/create_filter_page.dart';
import 'package:memoria/features/create_filter/create_filter_reference_analyzer.dart';
import 'package:memoria/features/create_filter/create_filter_services.dart';
import 'package:memoria/engine/reference_coverage_router.dart';
import 'package:memoria/engine/reference_tone_summary.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
  late Directory tempDirectory;
  late File sourceImage;
  late File secondSourceImage;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDirectory =
        await Directory.systemTemp.createTemp('memoria-create-filter-flow-');
    sourceImage = File('${tempDirectory.path}/source.png');
    final image = img.Image(width: 32, height: 24);
    for (var y = 0; y < image.height; y++) {
      for (var x = 0; x < image.width; x++) {
        image.setPixelRgb(x, y, x * 7, y * 9, 120);
      }
    }
    await sourceImage.writeAsBytes(img.encodePng(image));
    secondSourceImage = File('${tempDirectory.path}/second.png');
    await secondSourceImage.writeAsBytes(img.encodePng(image));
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

  Future<void> pumpPage(
    WidgetTester tester, {
    required CreateFilterGenerator generator,
    required FilterRepository repository,
    required CreateFilterPreviewRenderer previewRenderer,
    CreateFilterReferenceAnalyzer? referenceAnalyzer,
    List<String>? recentPaths,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: CreateFilterPage(
          generator: generator,
          repository: repository,
          previewRenderer: previewRenderer,
          referenceAnalyzer: referenceAnalyzer,
          loadAdServices: false,
          recentPhotoSource:
              _FixedRecentPhotoSource(recentPaths ?? [sourceImage.path]),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final recentImage = find.byKey(const ValueKey('recent-photo-0'));
    expect(recentImage, findsOneWidget);
    await tester.ensureVisible(recentImage);
    await tester.pump();
    await tester.tap(recentImage);
    await tester.pump();

    final nameField = find.byType(TextField);
    expect(nameField, findsOneWidget);
    await tester.enterText(nameField, '화이트박스 필터');
    await tester.pump();
  }

  Future<void> startGeneration(WidgetTester tester) async {
    final generate = find.text('필터 생성');
    await tester.ensureVisible(generate);
    await tester.tap(generate);
    await tester.pump();
  }

  testWidgets('CF-14 user cancel returns to idle without saving a preset',
      (tester) async {
    final generator = _PendingGenerator();
    final repository = _MemoryRepository();
    await pumpPage(
      tester,
      generator: generator,
      repository: repository,
      previewRenderer: const _NullPreviewRenderer(),
    );

    await startGeneration(tester);
    expect(find.text('취소'), findsOneWidget);

    await tester.tap(find.text('취소'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(generator.cancelCount, 1);
    expect(repository.savedIds, isEmpty);
    expect(find.text('필터 생성을 취소했어요.'), findsOneWidget);
    expect(find.text('필터 생성'), findsOneWidget);
  });

  testWidgets('low coverage explains the block and offers another photo',
      (tester) async {
    final repository = _MemoryRepository();
    await pumpPage(
      tester,
      generator: const _LowCoverageGenerator(),
      repository: repository,
      previewRenderer: const _NullPreviewRenderer(),
    );

    await startGeneration(tester);
    await tester.pump(const Duration(milliseconds: 50));

    expect(
      find.text(
        '이 사진은 색상 정보가 부족해 필터를 정확하게 만들기 어려워요. 여러 색상과 밝기가 포함된 사진을 선택해 주세요.',
      ),
      findsOneWidget,
    );
    expect(find.text('다른 사진 선택'), findsOneWidget);
    expect(find.text('필터 생성'), findsOneWidget);
    expect(repository.savedIds, isEmpty);
  });

  testWidgets('a stale reference analysis cannot replace the latest result',
      (tester) async {
    final analyzer = _ControlledReferenceAnalyzer();
    await pumpPage(
      tester,
      generator: _PendingGenerator(),
      repository: _MemoryRepository(),
      previewRenderer: const _NullPreviewRenderer(),
      referenceAnalyzer: analyzer,
      recentPaths: [sourceImage.path, secondSourceImage.path],
    );
    expect(analyzer.calls, hasLength(1));

    final secondRecent = find.byKey(const ValueKey('recent-photo-1'));
    await tester.ensureVisible(secondRecent);
    await tester.tap(secondRecent);
    await tester.pump();
    expect(analyzer.calls, hasLength(2));

    analyzer.complete(
      1,
      const CreateFilterReferenceAnalysis(
        palette: [Colors.blue],
        tags: [ToneTag.cool],
      ),
    );
    await tester.pump();
    expect(find.text('차갑게'), findsOneWidget);

    analyzer.complete(
      0,
      const CreateFilterReferenceAnalysis(
        palette: [Colors.orange],
        tags: [ToneTag.warm],
      ),
    );
    await tester.pump();

    expect(find.text('차갑게'), findsOneWidget);
    expect(find.text('따뜻하게'), findsNothing);
  });

  testWidgets('직접 지은 이름은 두고 제안한 이름만 톤을 따라 바뀐다', (tester) async {
    final analyzer = _ControlledReferenceAnalyzer();
    await pumpPage(
      tester,
      generator: _PendingGenerator(),
      repository: _MemoryRepository(),
      previewRenderer: const _NullPreviewRenderer(),
      referenceAnalyzer: analyzer,
      recentPaths: [sourceImage.path, secondSourceImage.path],
    );
    String name() =>
        tester.widget<TextField>(find.byType(TextField)).controller!.text;
    CreateFilterReferenceAnalysis tone(ToneTag tag) =>
        CreateFilterReferenceAnalysis(
          palette: const [Colors.blue],
          tags: [tag],
          outlierPaths: [secondSourceImage.path],
        );

    analyzer.complete(0, tone(ToneTag.cool));
    await tester.pump();
    expect(name(), '화이트박스 필터');
    expect(find.text('사진 1장은 톤이 달라 적게 반영해요.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '');
    final second = find.byKey(const ValueKey('recent-photo-1'));
    await tester.ensureVisible(second);
    await tester.tap(second);
    await tester.pump();
    analyzer.complete(1, tone(ToneTag.warm));
    await tester.pump();
    expect(name(), '웜 필름');

    await tester.ensureVisible(second);
    await tester.pump();
    await tester.tap(second);
    await tester.pump();
    analyzer.complete(2, tone(ToneTag.mono));
    await tester.pump();
    expect(name(), '모노 필름');
  });
}

class _FixedRecentPhotoSource implements RecentPhotoSource {
  final List<String> paths;

  const _FixedRecentPhotoSource(this.paths);

  @override
  Future<RecentPhotoPage> loadRecent({int page = 0, int size = 30}) async {
    final items = <RecentPhotoItem>[];
    for (final path in paths) {
      items.add(
        RecentPhotoItem(
          assetId: path,
          thumbnailBytes: File(path).readAsBytesSync(),
        ),
      );
    }
    return RecentPhotoPage(
      state: items.isEmpty
          ? RecentPhotoLoadState.empty
          : RecentPhotoLoadState.ready,
      items: items,
      page: page,
    );
  }

  @override
  Future<String?> resolveOriginalPath(String assetId) async => assetId;
}

class _PendingGenerator implements CreateFilterGenerator {
  Completer<Map<String, dynamic>>? _completer;
  int cancelCount = 0;

  @override
  Future<Map<String, dynamic>> generateStyle(
    List<String> styleImagePaths, {
    required String basePath,
    required CreateFilterProgressCallback onProgress,
  }) {
    onProgress('style_analyze', 0.2);
    _completer = Completer<Map<String, dynamic>>();
    return _completer!.future;
  }

  @override
  Future<Map<String, dynamic>> generatePair(
    String beforePath,
    String afterPath, {
    required String basePath,
    required CreateFilterProgressCallback onProgress,
  }) =>
      throw UnimplementedError();

  @override
  Future<void> cancel() async {
    cancelCount++;
    final completer = _completer;
    if (completer != null && !completer.isCompleted) {
      completer.completeError(const CreateFilterCancelledException());
    }
  }
}

class _LowCoverageGenerator implements CreateFilterGenerator {
  const _LowCoverageGenerator();

  @override
  Future<Map<String, dynamic>> generateStyle(
    List<String> styleImagePaths, {
    required String basePath,
    required CreateFilterProgressCallback onProgress,
  }) =>
      Future<Map<String, dynamic>>.error(
        const LowReferenceCoverageException(0.01),
      );

  @override
  Future<Map<String, dynamic>> generatePair(
    String beforePath,
    String afterPath, {
    required String basePath,
    required CreateFilterProgressCallback onProgress,
  }) =>
      throw UnimplementedError();

  @override
  Future<void> cancel() async {}
}

class _NullPreviewRenderer implements CreateFilterPreviewRenderer {
  const _NullPreviewRenderer();

  @override
  Future<String?> render(FilterPreset preset, String? sourcePath) async => null;
}

class _ControlledReferenceAnalyzer implements CreateFilterReferenceAnalyzer {
  final calls = <List<String>>[];
  final _completers = <Completer<CreateFilterReferenceAnalysis>>[];

  @override
  Future<CreateFilterReferenceAnalysis> analyze(List<String> paths) {
    calls.add(paths);
    final completer = Completer<CreateFilterReferenceAnalysis>();
    _completers.add(completer);
    return completer.future;
  }

  void complete(int index, CreateFilterReferenceAnalysis result) {
    _completers[index].complete(result);
  }
}

class _MemoryRepository implements FilterRepository {
  final List<String> savedIds = [];

  @override
  Future<void> savePreset(FilterPreset preset) async {
    savedIds.add(preset.id);
  }

  @override
  Future<void> deletePreset(String id) async {
    savedIds.remove(id);
  }

  @override
  Future<List<FilterPreset>> getCustomPresets() async => const [];

  @override
  Future<FilterPreset?> getPresetById(String id) async => null;

  @override
  Future<void> updatePreset(FilterPreset preset) async {}
}
