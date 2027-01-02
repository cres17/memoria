import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memoria/domain/models/adjust_params.dart';
import 'package:memoria/domain/models/editor_look.dart';
import 'package:memoria/domain/models/filter_preset.dart';
import 'package:memoria/features/batch/batch_apply_page.dart';
import 'package:memoria/features/batch/batch_apply_service.dart';
import 'package:memoria/features/editor/editor_look_clipboard.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/editor_tabs.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    EditorLookClipboard.value = null;
  });

  VoidCallback? start(WidgetTester tester) => tester
      .widget<FilledButton>(find.byKey(const ValueKey('batch-start')))
      .onPressed;

  testWidgets('복사한 보정이 없어도 이 화면에서 필터를 골라 시작할 수 있다', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: BatchApplyPage(
        pickPhotos: () async => ['/tmp/a.jpg', '/tmp/b.jpg'],
        loadCustomPresets: () async => const [],
      ),
    ));
    await tester.pumpAndSettle();
    expect(start(tester), isNull);

    await tester.tap(find.text('사진 여러 장 고르기'));
    await tester.pump();
    expect(start(tester), isNull, reason: '보정을 아직 고르지 않았다');

    await tapFilter(tester, 'fujifilm', 'Provia');
    await tester.pumpAndSettle();
    expect(start(tester), isNotNull);
    expect(find.text('2장 저장하기'), findsOneWidget);
  });

  testWidgets('고른 필터와 그 기본 강도가 그대로 적용된다', (tester) async {
    final service = _FakeBatchService(
      () async => const [BatchItemResult('/tmp/a.jpg', BatchItemStatus.done)],
    );
    await tester.pumpWidget(MaterialApp(
      home: BatchApplyPage(
        service: service,
        openPicker: true,
        pickPhotos: () async => ['/tmp/a.jpg'],
        loadCustomPresets: () async => const [],
      ),
    ));
    await tester.pumpAndSettle();
    // 홈에서 오면 사진 고르기가 바로 열린다.
    expect(find.text('사진 1장'), findsOneWidget);

    await tapFilter(tester, 'fujifilm', 'Velvia');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('batch-start')));
    await tester.pumpAndSettle();
    expect(service.look!.presetId, 'fuji_velvia');
    expect(service.look!.intensity, BuiltinPresets.fujiVelvia.defaultIntensity);
    expect(service.preset!.id, 'fuji_velvia');

    // 다 저장했으면 같은 사진을 또 저장하는 대신 끝내는 단추가 나온다.
    expect(find.text('완료'), findsOneWidget);
    await tapFilter(tester, 'fujifilm', 'Astia');
    await tester.pumpAndSettle();
    expect(find.text('1장 저장하기'), findsOneWidget);
  });

  testWidgets('복사한 보정과 사진을 고르면 시작할 수 있다', (tester) async {
    EditorLookClipboard.value =
        const EditorLook(params: AdjustParams(exposure: 0.5));
    await tester.pumpWidget(MaterialApp(
      home: BatchApplyPage(
        pickPhotos: () async => ['/tmp/a.jpg', '/tmp/b.jpg'],
      ),
    ));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('방금 복사한 보정'), findsOneWidget);
    await tester.tap(find.text('사진 여러 장 고르기'));
    await tester.pump();

    expect(find.text('사진 2장'), findsOneWidget);
    expect(find.bySemanticsLabel('a.jpg, 대기'), findsOneWidget);
    expect(start(tester), isNotNull);
  });

  Future<void> openAndPick(
      WidgetTester tester, BatchApplyService? service) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => BatchApplyPage(
              service: service,
              pickPhotos: () async => ['/tmp/a.jpg', '/tmp/b.jpg'],
              // 실제 저장소는 파일을 읽으므로 가짜 시계 안에서 끝나지 않는다.
              loadCustomPresets: () async => const [],
            ),
          )),
          child: const Text('열기'),
        ),
      ),
    ));
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('사진 여러 장 고르기'));
    await tester.pump();
  }

  testWidgets('삭제된 필터를 쓴 보정은 이유를 보여 주고 시작할 수 없다', (tester) async {
    EditorLookClipboard.value = const EditorLook(
      params: AdjustParams(exposure: 0.5),
      presetId: 'deleted-filter',
    );
    await openAndPick(tester, null);

    expect(find.textContaining('필터를 찾을 수 없어요'), findsOneWidget);
    expect(start(tester), isNull);
  });

  testWidgets('시작하지 못하면 진행 중에 멈추지 않고 다시 시도할 수 있다', (tester) async {
    EditorLookClipboard.value =
        const EditorLook(params: AdjustParams(exposure: 0.5));
    await openAndPick(
      tester,
      _FakeBatchService(() async => throw const FormatException()),
    );
    await tester.tap(find.byKey(const ValueKey('batch-start')));
    await tester.pumpAndSettle();

    expect(find.textContaining('적용하지 못했어요'), findsOneWidget);
    expect(find.text('중단'), findsNothing);
    expect(start(tester), isNotNull);
  });

  testWidgets('적용 중에 나가려면 확인하고, 나가면 남은 작업을 멈춘다', (tester) async {
    EditorLookClipboard.value =
        const EditorLook(params: AdjustParams(exposure: 0.5));
    final service = _FakeBatchService(
      () => Completer<List<BatchItemResult>>().future,
    );
    await openAndPick(tester, service);
    await tester.tap(find.byKey(const ValueKey('batch-start')));
    await tester.pump();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('계속 적용'));
    await tester.pumpAndSettle();
    expect(find.byType(BatchApplyPage), findsOneWidget);
    expect(service.cancelled, isFalse);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('중단하고 나가기'));
    await tester.pumpAndSettle();
    expect(find.byType(BatchApplyPage), findsNothing);
    expect(service.cancelled, isTrue);
  });
}

class _FakeBatchService extends BatchApplyService {
  _FakeBatchService(this._run);

  final Future<List<BatchItemResult>> Function() _run;
  bool cancelled = false;
  EditorLook? look;
  FilterPreset? preset;

  @override
  Future<void> cancel() async => cancelled = true;

  @override
  Future<List<BatchItemResult>> run({
    required List<String> paths,
    required EditorLook look,
    required FilterPreset? preset,
    required void Function(int index, BatchItemResult result) onItem,
    void Function(int index, double progress)? onProgress,
  }) {
    this.look = look;
    this.preset = preset;
    return _run();
  }
}
