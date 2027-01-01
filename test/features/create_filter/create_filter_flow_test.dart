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
import 'package:memoria/features/create_filter/tone_studio_page.dart';
import 'package:memoria/engine/reference_tone.dart';
import 'package:memoria/engine/reference_tone_summary.dart';
import 'package:memoria/engine/tone_filter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/tone_fixtures.dart';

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
          referenceAnalyzer: referenceAnalyzer ?? const _SampleAnalyzer(),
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

  Future<void> openStudio(WidgetTester tester) async {
    final open = find.text('톤 맞추기');
    await tester.ensureVisible(open);
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(find.byType(ToneStudioPage), findsOneWidget);
  }

  Future<void> startGeneration(WidgetTester tester) async {
    await openStudio(tester);
    final generate = find.text('필터 저장');
    await tester.ensureVisible(generate);
    await tester.tap(generate);
    await tester.pumpAndSettle();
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
    expect(find.text('톤 맞추기'), findsOneWidget);
  });

  testWidgets('사진을 여러 번에 나누어 모으고 한 장씩 뺄 수 있다', (tester) async {
    const picker = MethodChannel('plugins.flutter.io/image_picker');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        picker, (call) async => [sourceImage.path, secondSourceImage.path]);
    addTearDown(() => messenger.setMockMethodCallHandler(picker, null));
    await pumpPage(
      tester,
      generator: _PendingGenerator(),
      repository: _MemoryRepository(),
      previewRenderer: const _NullPreviewRenderer(),
    );
    expect(find.text('1/10'), findsOneWidget);

    // 이미 고른 사진은 그대로 있고, 겹치는 사진은 한 번만 들어간다.
    await tester.tap(find.text('사진 추가'));
    await tester.pumpAndSettle();
    expect(find.text('2/10'), findsOneWidget);

    final remove = find.descendant(
      of: find.byKey(ValueKey('style-photo-${sourceImage.path}')),
      matching: find.byTooltip('이 사진 빼기'),
    );
    await tester.ensureVisible(remove);
    await tester.pumpAndSettle();
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(find.text('1/10'), findsOneWidget);
    expect(find.byKey(ValueKey('style-photo-${secondSourceImage.path}')),
        findsOneWidget);
  });

  testWidgets('톤 맞추기에서 정한 값으로 필터를 만든다', (tester) async {
    final generator = _PendingGenerator();
    await pumpPage(
      tester,
      generator: generator,
      repository: _MemoryRepository(),
      previewRenderer: const _NullPreviewRenderer(),
      recentPaths: [sourceImage.path, secondSourceImage.path],
    );
    final second = find.byKey(const ValueKey('recent-photo-1'));
    await tester.ensureVisible(second);
    await tester.pump();
    await tester.tap(second);
    await tester.pump();

    await openStudio(tester);
    tester
        .widget<Slider>(find.byKey(const ValueKey('tone-slider-level')))
        .onChanged!(2);
    await tester.tap(find.text('사진 쓰임'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('tone-reference-1')));
    await tester.pump();
    await tester.tap(find.text('빛만'));
    // 톤을 다시 읽는 일은 다른 isolate에서 하므로 실제 시간이 흘러야 끝난다.
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 800)));
    await tester.pump();
    await tester.tap(find.text('필터 저장'));
    await tester.pumpAndSettle();

    final request = generator.request!;
    expect(request.mix, const ToneMix(light: 2, color: 2, saturation: 2));
    expect(request.roles, [ReferenceRole.even, ReferenceRole.lightOnly]);
    expect(request.tone.weights, [0.75, 0.25]);
    await generator.cancel();
    await tester.pump();
  });

  testWidgets('참조로 고른 사진은 입혀 볼 사진에서 뺀다', (tester) async {
    await pumpPage(
      tester,
      generator: _PendingGenerator(),
      repository: _MemoryRepository(),
      previewRenderer: const _NullPreviewRenderer(),
      recentPaths: [sourceImage.path, secondSourceImage.path],
    );
    await openStudio(tester);
    final studio = tester.widget<ToneStudioPage>(find.byType(ToneStudioPage));
    expect(studio.referencePaths, [sourceImage.path]);
    expect([for (final photo in studio.recentPhotos) photo.assetId],
        [secondSourceImage.path]);
  });

  testWidgets('톤 맞추기에서 돌아오면 필터를 만들지 않는다', (tester) async {
    final generator = _PendingGenerator();
    await pumpPage(
      tester,
      generator: generator,
      repository: _MemoryRepository(),
      previewRenderer: const _NullPreviewRenderer(),
    );
    await openStudio(tester);
    await tester.tap(find.byTooltip('돌아가기'));
    await tester.pumpAndSettle();

    expect(generator.request, isNull);
    expect(find.text('톤 맞추기'), findsOneWidget);
  });

  testWidgets('사진을 읽지 못하면 다른 사진을 고르라고 알린다', (tester) async {
    await pumpPage(
      tester,
      generator: _PendingGenerator(),
      repository: _MemoryRepository(),
      previewRenderer: const _NullPreviewRenderer(),
      referenceAnalyzer: const _SampleAnalyzer(readable: false),
    );
    expect(find.text('사진을 읽지 못했어요. 다른 사진을 골라 주세요.'), findsOneWidget);
    await tester.tap(find.text('톤 맞추기'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byType(ToneStudioPage), findsNothing);
    expect(find.byType(SnackBar), findsOneWidget);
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

  testWidgets('사진을 더 고르는 동안 앞의 분석 결과가 자리를 지킨다', (tester) async {
    final analyzer = _ControlledReferenceAnalyzer();
    await pumpPage(
      tester,
      generator: _PendingGenerator(),
      repository: _MemoryRepository(),
      previewRenderer: const _NullPreviewRenderer(),
      referenceAnalyzer: analyzer,
      recentPaths: [sourceImage.path, secondSourceImage.path],
    );
    Future<void> tapPhoto(int index) async {
      final photo = find.byKey(ValueKey('recent-photo-$index'));
      await tester.ensureVisible(photo);
      await tester.pump();
      await tester.tap(photo);
      await tester.pump();
    }

    const card = ValueKey('create-filter-analysis-summary');
    expect(find.text('분석 중'), findsOneWidget);
    analyzer.complete(
      0,
      const CreateFilterReferenceAnalysis(
        palette: [Colors.blue],
        tags: [ToneTag.cool],
      ),
    );
    await tester.pump();
    expect(find.text('분석 완료'), findsOneWidget);
    final height = tester.getSize(find.byKey(card)).height;

    await tapPhoto(1);
    expect(find.text('분석 중'), findsOneWidget);
    expect(find.text('차갑게'), findsOneWidget);
    expect(tester.getSize(find.byKey(card)).height, height);
    analyzer.complete(
      1,
      const CreateFilterReferenceAnalysis(
        palette: [Colors.orange],
        tags: [ToneTag.warm],
        unreadableCount: 1,
      ),
    );
    await tester.pump();
    expect(find.text('따뜻하게'), findsOneWidget);
    expect(find.text('사진 1장은 열지 못해 빼고 읽었어요.'), findsOneWidget);

    // 모두 빼면 늦게 끝난 분석도 보이지 않는다.
    await tapPhoto(1);
    await tapPhoto(0);
    analyzer.complete(
      2,
      const CreateFilterReferenceAnalysis(
        palette: [Colors.blue],
        tags: [ToneTag.cool],
      ),
    );
    await tester.pump();
    expect(find.byKey(card), findsNothing);
  });

  testWidgets('원본에 적힌 카메라 톤을 보여 주고 이름으로 권한다', (tester) async {
    final analyzer = _ControlledReferenceAnalyzer();
    await pumpPage(
      tester,
      generator: _PendingGenerator(),
      repository: _MemoryRepository(),
      previewRenderer: const _NullPreviewRenderer(),
      referenceAnalyzer: analyzer,
      recentPaths: [sourceImage.path],
    );
    await tester.enterText(find.byType(TextField), '');
    analyzer.complete(
      0,
      CreateFilterReferenceAnalysis(
        palette: const [Colors.blue],
        tags: const [ToneTag.cool],
        tone:
            ReferenceTone.estimate([recordedSample(CameraLook.classicChrome)]),
      ),
    );
    await tester.pump();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('create-filter-camera')),
        matching: find.text('Classic Chrome'),
      ),
      findsOneWidget,
    );
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Classic Chrome');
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
          tone: _outlierTone,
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
  ToneFilterRequest? request;

  @override
  Future<Map<String, dynamic>> generateStyle(
    ToneFilterRequest request, {
    required String basePath,
    required CreateFilterProgressCallback onProgress,
  }) {
    this.request = request;
    onProgress('lut_build', 0.2);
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

/// 다섯 장 가운데 한 장만 톤이 다른 경우.
final _outlierTone = ReferenceTone.estimate([
  for (var i = 1; i <= 4; i++) toneSample(i),
  toneSample(9, grade: (r, g, b) => [r * 0.10, g * 0.22, 0.25 + b * 0.75]),
]);

/// 고른 사진 수만큼 작은 장면을 만들어 돌려준다.
class _SampleAnalyzer implements CreateFilterReferenceAnalyzer {
  final bool readable;

  const _SampleAnalyzer({this.readable = true});

  @override
  Future<CreateFilterReferenceAnalysis> analyze(List<String> paths) async {
    if (!readable) {
      return CreateFilterReferenceAnalysis(
        palette: const [],
        tags: const [],
        unreadableCount: paths.length,
      );
    }
    final samples = [
      for (var i = 0; i < paths.length; i++) toneSample(i + 1),
    ];
    return CreateFilterReferenceAnalysis(
      palette: const [Colors.teal],
      tags: const [ToneTag.warm],
      readablePaths: paths,
      samples: samples,
      tone: ReferenceTone.estimate(samples),
      thumbnail: img.encodeJpg(toneScene(1)),
    );
  }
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
