import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:memoria/core/l10n/strings.dart';
import 'package:memoria/core/l10n/keep_words.dart';
import 'package:memoria/core/theme/app_colors.dart';
import 'package:memoria/core/widgets/app_dialog.dart';
import 'package:memoria/features/editor/editor_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/editor_tabs.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late File imageFile;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    final image = img.Image(width: 24, height: 16);
    for (var y = 0; y < image.height; y++) {
      for (var x = 0; x < image.width; x++) {
        image.setPixelRgb(x, y, x * 10, y * 12, 120);
      }
    }
    imageFile = File(
      '${Directory.systemTemp.path}/memoria_editor_route_contract.png',
    )..writeAsBytesSync(img.encodePng(image));
  });

  tearDown(() {
    if (imageFile.existsSync()) imageFile.deleteSync();
  });

  Future<void> pumpEditor(WidgetTester tester) async {
    withoutMotion(tester);
    await tester.pumpWidget(
      MaterialApp(home: EditorPage(imagePath: imageFile.path)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await openTools(tester);
  }

  testWidgets('active tool exposes cancel, reset and apply actions',
      (tester) async {
    await pumpEditor(tester);

    await tester.tap(find.text('조절').first);
    await tester.pump();

    expect(find.byTooltip('적용'), findsOneWidget);
    expect(find.byTooltip('초기화'), findsOneWidget);
    expect(find.byTooltip('취소'), findsOneWidget);
    expect(find.byTooltip('뒤로 가기'), findsNothing);
    expect(find.text('조절'), findsAtLeastNWidgets(1));

    await tester.tap(find.byTooltip('적용'));
    await tester.pump();
    expect(find.byTooltip('적용'), findsNothing);
    expect(find.byTooltip('초기화'), findsNothing);
  });

  testWidgets('leaving asks only when an applied edit is not saved',
      (tester) async {
    await pumpEditor(tester);

    await tester.tap(find.text('조절').first);
    await tester.pump();
    expect(find.byTooltip('적용'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byTooltip('적용'), findsNothing);
    expect(find.text('저장하지 않고 나갈까요?'), findsNothing);

    // 바꾼 것이 없으면 묻지 않는다.
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('저장하지 않고 나갈까요?'), findsNothing);

    await tester.tap(find.text('조절').first);
    await tester.pump();
    tester.widget<Slider>(find.byType(Slider).first).onChanged!(1);
    await tester.pump();
    await tester.tap(find.byTooltip('적용'));
    await tester.pump();

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('저장하지 않고 나갈까요?'), findsOneWidget);
    expect(find.text('계속 편집'), findsOneWidget);
    expect(find.text('나가기'), findsOneWidget);
    expect(find.text(keepWords(S.get('editor.discard_body'))), findsOneWidget);
    // 다른 확인 창과 같은 틀, 같은 먹색 단추를 쓴다.
    expect(find.byType(AppDialog), findsOneWidget);
    final leave = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '나가기'),
    );
    expect(leave.style!.backgroundColor!.resolve({}), AppColors.ink);
  });

  testWidgets('reset restores the active adjustment to its neutral value',
      (tester) async {
    await pumpEditor(tester);

    await tester.tap(find.text('조절').first);
    await tester.pump();

    final exposure = find.byType(Slider).first;
    final initialSlider = tester.widget<Slider>(exposure);
    expect(initialSlider.value, 0);

    initialSlider.onChanged!(initialSlider.max);
    await tester.pump();
    expect(tester.widget<Slider>(exposure).value, initialSlider.max);

    await tester.tap(find.byTooltip('초기화'));
    await tester.pump();
    expect(tester.widget<Slider>(exposure).value, 0);
  });

  testWidgets('lens blur state follows production apply, undo, and redo path',
      (tester) async {
    await pumpEditor(tester);

    await tester.tap(find.text('조절').first);
    await tester.pump();
    final exposure = find.byType(Slider).first;
    final exposureWidget = tester.widget<Slider>(exposure);
    exposureWidget.onChanged!(exposureWidget.max);
    await tester.pump();
    await tester.tap(find.byTooltip('적용'));
    await tester.pump();

    await tester.tap(find.text('도구'));
    await tester.pump();
    final toolsGrid = find.byKey(const ValueKey('editor-tools-grid'));
    final toolsScrollable =
        find.descendant(of: toolsGrid, matching: find.byType(Scrollable)).first;
    final lensTool = find.text('원형 흐림');
    await tester.scrollUntilVisible(
      lensTool,
      180,
      scrollable: toolsScrollable,
    );
    final lensGesture = find.ancestor(
      of: lensTool,
      matching: find.byType(GestureDetector),
    );
    final openLens = tester.widget<GestureDetector>(lensGesture.first).onTap!;
    openLens();
    await tester.pump();
    final lensRadius = find.byType(Slider).at(1);
    tester.widget<Slider>(lensRadius).onChanged!(14);
    await tester.pump();
    expect(tester.widget<Slider>(lensRadius).value, 14);
    await tester.tap(find.byTooltip('적용'));
    await tester.pump(const Duration(milliseconds: 700));

    final preferences = await SharedPreferences.getInstance();
    final draftKey = preferences
        .getKeys()
        .singleWhere((key) => key.startsWith('editor.draft.'));
    final draft =
        jsonDecode(preferences.getString(draftKey)!) as Map<String, dynamic>;
    expect(draft['version'], 3);
    final snapshot = draft['snapshot'] as Map<String, dynamic>;
    final effects = snapshot['effects'] as Map<String, dynamic>;
    expect(effects['lensActive'], isTrue);
    expect(effects['lensMaxRadius'], 14);
    expect(effects['brushStrokes'], isA<List<dynamic>>());
    final persistedSession = draft['editSession'] as Map<String, dynamic>;
    final persistedOps = persistedSession['ops'] as List<dynamic>;
    expect(persistedOps, hasLength(2));
    expect(
      (persistedOps.last as Map<String, dynamic>)['effects'],
      isA<Map<String, dynamic>>(),
    );

    await tester.tap(find.byTooltip('실행 취소'));
    await tester.pump();
    openLens();
    await tester.pump();
    expect(tester.widget<Slider>(find.byType(Slider).at(1)).value, 8);
    await tester.binding.handlePopRoute();
    await tester.pump();

    await tester.tap(find.byTooltip('다시 실행'));
    await tester.pump();
    openLens();
    await tester.pump();
    expect(tester.widget<Slider>(find.byType(Slider).at(1)).value, 14);
  });
}
