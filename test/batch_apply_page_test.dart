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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    EditorLookClipboard.value = null;
  });

  testWidgets('복사한 보정이 없으면 안내를 보여 주고 시작 버튼이 꺼져 있다', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: BatchApplyPage()));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.textContaining('편집 화면에서 보정을 복사하거나'), findsOneWidget);
    final start = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(start.onPressed, isNull);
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
    await tester.tap(find.textContaining('사진 여러 장 고르기'));
    await tester.pump();

    expect(find.textContaining('2장 선택됨'), findsOneWidget);
    expect(find.text('a.jpg'), findsOneWidget);
    final start = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(start.onPressed, isNotNull);
  });

  Future<void> openAndPick(WidgetTester tester, BatchApplyService? service) async {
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
    await tester.tap(find.textContaining('사진 여러 장 고르기'));
    await tester.pump();
  }

  testWidgets('삭제된 필터를 쓴 보정은 이유를 보여 주고 시작할 수 없다', (tester) async {
    EditorLookClipboard.value = const EditorLook(
      params: AdjustParams(exposure: 0.5),
      presetId: 'deleted-filter',
    );
    await openAndPick(tester, null);

    expect(find.textContaining('필터를 찾을 수 없어요'), findsOneWidget);
    final start = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(start.onPressed, isNull);
  });

  testWidgets('시작하지 못하면 진행 중에 멈추지 않고 다시 시도할 수 있다', (tester) async {
    EditorLookClipboard.value =
        const EditorLook(params: AdjustParams(exposure: 0.5));
    await openAndPick(
      tester,
      _FakeBatchService(() async => throw const FormatException()),
    );
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();

    expect(find.textContaining('적용하지 못했어요'), findsOneWidget);
    expect(find.text('중단'), findsNothing);
    final start = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(start.onPressed, isNotNull);
  });

  testWidgets('적용 중에 나가려면 확인하고, 나가면 남은 작업을 멈춘다', (tester) async {
    EditorLookClipboard.value =
        const EditorLook(params: AdjustParams(exposure: 0.5));
    final service = _FakeBatchService(
      () => Completer<List<BatchItemResult>>().future,
    );
    await openAndPick(tester, service);
    await tester.tap(find.byType(FilledButton));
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

  @override
  Future<void> cancel() async => cancelled = true;

  @override
  Future<List<BatchItemResult>> run({
    required List<String> paths,
    required EditorLook look,
    required FilterPreset? preset,
    required void Function(int index, BatchItemResult result) onItem,
    void Function(int index, double progress)? onProgress,
  }) =>
      _run();
}
