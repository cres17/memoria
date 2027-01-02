import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:memoria/engine/gpu_image_view.dart';
import 'package:memoria/features/editor/editor_geometry.dart';
import 'package:memoria/features/editor/editor_page.dart';
import 'package:memoria/features/editor/widgets/filter_strip.dart';
import 'package:memoria/features/editor/widgets/photo_zoom_area.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/editor_tabs.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late File imageFile;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    final image = img.Image(width: 48, height: 32);
    for (var y = 0; y < image.height; y++) {
      for (var x = 0; x < image.width; x++) {
        image.setPixelRgb(x, y, x * 5, y * 7, 120);
      }
    }
    imageFile = File(
      '${Directory.systemTemp.path}/memoria_editor_usability_flow.png',
    )..writeAsBytesSync(img.encodePng(image));
  });

  tearDown(() {
    if (imageFile.existsSync()) imageFile.deleteSync();
  });

  Future<void> pumpEditor(WidgetTester tester) async {
    withoutMotion(tester);
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: EditorPage(imagePath: imageFile.path)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
  }

  /// 사진을 읽고 그리는 일은 실제 시간이 걸린다.
  Future<void> settle(WidgetTester tester, [int times = 5]) async {
    for (var i = 0; i < times; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// 첫 미리보기가 화면에 올라올 때까지 기다린다.
  Future<void> waitForPhoto(WidgetTester tester) async {
    final photo = find.byWidgetPredicate(
      (widget) =>
          widget is Image &&
          widget.image is MemoryImage &&
          widget.fit == BoxFit.contain,
    );
    for (var i = 0; i < 40 && photo.evaluate().isEmpty; i++) {
      await settle(tester, 1);
    }
    expect(photo, findsOneWidget);
  }

  /// 화면에서 사진이 실제로 보이는 자리. 48×32 사진이라 위아래에 여백이 있다.
  Rect photoRect(WidgetTester tester) {
    final area = tester.getRect(find.byType(PhotoZoomArea));
    return EditorGeometry.containRect(area.size, const Size(48, 32))
        .shift(area.topLeft);
  }

  Offset onPhoto(WidgetTester tester, double x, double y) {
    final rect = photoRect(tester);
    return Offset(rect.left + x * rect.width, rect.top + y * rect.height);
  }

  Future<Map<String, dynamic>> savedEffects(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 700));
    final preferences = await SharedPreferences.getInstance();
    final key = preferences
        .getKeys()
        .singleWhere((name) => name.startsWith('editor.draft.'));
    final draft =
        jsonDecode(preferences.getString(key)!) as Map<String, dynamic>;
    final snapshot = draft['snapshot'] as Map<String, dynamic>;
    return snapshot['effects'] as Map<String, dynamic>;
  }

  Future<void> openToolsTab(WidgetTester tester) async {
    await tester.tap(find.text('도구'));
    await tester.pump();
  }

  Future<void> openTool(WidgetTester tester, String label) async {
    final grid = find.byKey(const ValueKey('editor-tools-grid'));
    final scrollable =
        find.descendant(of: grid, matching: find.byType(Scrollable)).first;
    await tester.drag(grid, const Offset(0, 3000));
    await tester.pump();
    await tester.scrollUntilVisible(
      find.text(label),
      120,
      scrollable: scrollable,
    );
    final gesture = find.ancestor(
      of: find.text(label),
      matching: find.byType(GestureDetector),
    );
    tester.widget<GestureDetector>(gesture.first).onTap!();
    await tester.pump();
  }

  testWidgets('보정 복사 메뉴에서 복사하면 붙여넣기가 켜진다', (tester) async {
    await pumpEditor(tester);

    await tester.tap(find.byTooltip('더보기'));
    await tester.pumpAndSettle();
    expect(find.text('보정 붙여넣기'), findsOneWidget);
    expect(find.text('먼저 보정을 복사하세요'), findsOneWidget);

    await tester.tap(find.text('보정 복사'));
    await tester.pumpAndSettle();
    expect(find.textContaining('보정을 복사했어요'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await tester.tap(find.byTooltip('더보기'));
    await tester.pumpAndSettle();
    expect(find.text('복사한 보정을 이 사진에 적용'), findsOneWidget);
  });

  testWidgets('막대를 끄는 동안 사진을 바로 그리고, 놓으면 저장할 그림으로 바꾼다', (tester) async {
    await pumpEditor(tester);
    await waitForPhoto(tester);
    await tester.tap(find.text('조절').first);
    await settle(tester);

    final finger =
        await tester.startGesture(tester.getCenter(find.byType(Slider).first));
    for (var i = 0;
        i < 40 && find.byType(GpuImageView).evaluate().isEmpty;
        i++) {
      await finger.moveBy(const Offset(1, 0));
      await settle(tester, 1);
    }
    expect(find.byType(GpuImageView), findsOneWidget);

    await finger.up();
    await settle(tester);
    expect(find.byType(GpuImageView), findsNothing);
    await waitForPhoto(tester);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('키보드나 화면 낭독기로 값을 바꿔도 미리보기가 멈추지 않는다', (tester) async {
    await pumpEditor(tester);
    await waitForPhoto(tester);
    await tester.tap(find.text('조절').first);
    await settle(tester);

    // 끄는 동작의 시작과 끝 없이 값만 바뀐다.
    tester.widget<Slider>(find.byType(Slider).first).onChanged!(1);
    await settle(tester, 12);
    expect(find.byType(GpuImageView), findsNothing);
    await waitForPhoto(tester);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('분할 비교를 켜면 원본·보정 후 라벨이 보이고 끌 수 있다', (tester) async {
    await pumpEditor(tester);
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 600));
    });
    await tester.pump();

    await tester.tap(find.byTooltip('더보기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('원본과 분할 비교'));
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      await tester.pump();
    }

    expect(find.text('보정 후'), findsOneWidget);

    await tester.tap(find.byTooltip('더보기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('분할 비교 끄기'));
    await tester.pump();
    expect(find.text('보정 후'), findsNothing);
  });

  testWidgets('도구 탭에 지우개와 5개 묶음 제목이 보인다', (tester) async {
    await pumpEditor(tester);
    await openToolsTab(tester);

    for (final group in ['보정', '구성', '부분·인물', '효과', '합성']) {
      final grid = find.byKey(const ValueKey('editor-tools-grid'));
      final scrollable =
          find.descendant(of: grid, matching: find.byType(Scrollable)).first;
      await tester.scrollUntilVisible(find.text(group), 120,
          scrollable: scrollable);
      await tester.pump();
      expect(find.text(group), findsWidgets);
    }
    await openTool(tester, '지우개');
    expect(find.textContaining('지울 잡티나 작은 물체'), findsOneWidget);
  });

  testWidgets('부분 보정은 누른 자리에 지점을 만들고 지점 수를 보여 준다', (tester) async {
    await pumpEditor(tester);
    await waitForPhoto(tester);
    await openToolsTab(tester);
    await openTool(tester, '부분 보정');

    expect(find.text('지점 0/8'), findsOneWidget);

    await tester.tapAt(onPhoto(tester, 0.25, 0.2));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('지점 1/8'), findsOneWidget);
    var effects = await savedEffects(tester);
    expect(effects['selectiveX'], closeTo(0.25, 0.01));
    expect(effects['selectiveY'], closeTo(0.2, 0.01));

    // 핀을 잡고 끌면 새 지점이 생기지 않고 그 지점이 따라온다.
    await tester.dragFrom(onPhoto(tester, 0.25, 0.2), const Offset(60, 40));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('지점 1/8'), findsOneWidget);
    effects = await savedEffects(tester);
    expect(effects['selectiveX'], greaterThan(0.35));

    await tester.tapAt(onPhoto(tester, 0.8, 0.8));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('지점 2/8'), findsOneWidget);

    // 사진 바깥의 검은 여백은 눌러도 아무 일이 없다.
    final area = tester.getRect(find.byType(PhotoZoomArea));
    await tester.tapAt(area.topCenter + const Offset(0, 4));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('지점 2/8'), findsOneWidget);

    await tester.tap(find.byTooltip('이 지점 삭제'));
    await tester.pump();
    expect(find.text('지점 1/8'), findsOneWidget);
  });

  testWidgets('지우개는 누른 자리를 지우고 되돌릴 수 있다', (tester) async {
    await pumpEditor(tester);
    await waitForPhoto(tester);
    await openToolsTab(tester);
    await openTool(tester, '지우개');
    await settle(tester);

    await tester.tapAt(onPhoto(tester, 0.5, 0.15));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('지운 곳 1개'), findsOneWidget);
    final spots = (await savedEffects(tester))['healStrokes'] as List<dynamic>;
    final spot = spots.single as Map<String, dynamic>;
    expect(spot['x'], closeTo(0.5, 0.01));
    expect(spot['y'], closeTo(0.15, 0.01));

    await tester.tap(find.byTooltip('마지막 지우기 취소'));
    await tester.pump();
    expect(find.textContaining('지울 잡티나 작은 물체'), findsOneWidget);
  });

  Future<Map<String, dynamic>> savedDraft(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 700));
    final preferences = await SharedPreferences.getInstance();
    final key = preferences
        .getKeys()
        .singleWhere((name) => name.startsWith('editor.draft.'));
    return jsonDecode(preferences.getString(key)!) as Map<String, dynamic>;
  }

  List<dynamic> operations(Map<String, dynamic> draft) =>
      (draft['editSession'] as Map<String, dynamic>)['ops'] as List<dynamic>;

  String? presetOf(Map<String, dynamic> draft) =>
      (draft['snapshot'] as Map<String, dynamic>)['presetId'] as String?;

  bool canUndo(WidgetTester tester) =>
      tester
          .widgetList<IconButton>(find.byType(IconButton))
          .singleWhere((button) => button.tooltip == '실행 취소')
          .onPressed !=
      null;

  testWidgets('필터를 골라도 먼저 맞춘 노출이 남고, 필터를 빼도 그대로다', (tester) async {
    await pumpEditor(tester);
    await openTools(tester);
    await tester.tap(find.text('조절').first);
    await tester.pump();
    tester.widget<Slider>(find.byType(Slider).first).onChanged!(1);
    await tester.pump();
    await tester.tap(find.byTooltip('적용'));
    await tester.pump();

    await tester.tap(find.text('필터'));
    await tester.pump();
    await tester.tap(find.text('Provia'));
    await tester.pump();
    await tester.tap(find.text('원본'));
    await tester.pump();

    await openTools(tester);
    await tester.tap(find.text('조절').first);
    await tester.pump();
    expect(tester.widget<Slider>(find.byType(Slider).first).value, 1);
  });

  testWidgets('편집은 필터 탭으로 열리고, 필터는 누르는 즉시 적용된다', (tester) async {
    await pumpEditor(tester);
    expect(find.text('Provia'), findsOneWidget);
    expect(find.byTooltip('사진 앱에 저장'), findsOneWidget);
    expect(canUndo(tester), isFalse);

    await tester.tap(find.text('Provia'));
    await tester.pump();

    // 확인을 따로 누르지 않아도 저장 단추가 그대로 있고 되돌릴 수 있다.
    expect(find.byTooltip('적용'), findsNothing);
    expect(find.byTooltip('사진 앱에 저장'), findsOneWidget);
    expect(canUndo(tester), isTrue);
    expect(presetOf(await savedDraft(tester)), 'fuji_provia');
  });

  testWidgets('필터를 여러 개 눌러 봐도 실행 취소 한 번이면 처음으로 돌아간다', (tester) async {
    await pumpEditor(tester);
    for (final name in ['Provia', 'Velvia', 'Astia']) {
      await tester.scrollUntilVisible(find.text(name), 90,
          scrollable: find.descendant(
              of: find.byType(FilterStrip), matching: find.byType(Scrollable)));
      await tester.tap(find.text(name));
      await tester.pump();
    }
    var draft = await savedDraft(tester);
    expect(presetOf(draft), 'fuji_astia');
    expect(operations(draft), hasLength(1));

    await tester.tap(find.byTooltip('실행 취소'));
    await tester.pump();
    expect(canUndo(tester), isFalse);
    draft = await savedDraft(tester);
    expect(presetOf(draft), isNull);

    // 골랐다가 원본으로 되돌리면 한 일이 없으므로 나갈 때 묻지 않는다.
    await tester.drag(find.byType(FilterStrip), const Offset(600, 0));
    await tester.pump();
    await tester.tap(find.text('Provia'));
    await tester.pump();
    await tester.tap(find.text('원본'));
    await tester.pump();
    expect(canUndo(tester), isFalse);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('저장하지 않고 나갈까요?'), findsNothing);
  });

  testWidgets('필터를 먼저 고르고 들어오면 입혀진 채로 열리고 원본까지 되돌릴 수 있다', (tester) async {
    withoutMotion(tester);
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      home: EditorPage(
        imagePath: imageFile.path,
        initialPresetId: 'leica_chocolate',
      ),
    ));
    for (var i = 0; i < 40 && find.text('Chocolate').evaluate().isEmpty; i++) {
      await settle(tester, 1);
    }

    // 목록 끝에 있는 필터도 고른 채로 화면 안에 들어와 있다.
    final tile = tester.getRect(find.text('Chocolate'));
    expect(tile.left, greaterThanOrEqualTo(0));
    expect(tile.right, lessThanOrEqualTo(390));
    expect(canUndo(tester), isTrue);

    await tester.tap(find.byTooltip('실행 취소'));
    await tester.pump();
    expect(presetOf(await savedDraft(tester)), isNull);
  });

  testWidgets('90도로 돌리고 뒤집은 것이 저장된다', (tester) async {
    await pumpEditor(tester);
    await openTools(tester);
    await tester.tap(find.text('회전').first);
    await tester.pump();
    await tester.tap(find.byTooltip('오른쪽 90°'));
    await tester.tap(find.byTooltip('좌우 반전'));
    await tester.pump();
    await tester.tap(find.byTooltip('적용'));
    await tester.pump(const Duration(milliseconds: 700));

    final preferences = await SharedPreferences.getInstance();
    final key = preferences
        .getKeys()
        .singleWhere((name) => name.startsWith('editor.draft.'));
    final draft =
        jsonDecode(preferences.getString(key)!) as Map<String, dynamic>;
    final crop = (draft['snapshot'] as Map<String, dynamic>)['crop']
        as Map<String, dynamic>;
    expect(crop['rotation'], -90);
    expect(crop['flipH'], isTrue);
  });

  testWidgets('두 손가락으로 확대하고, 길게 누르면 원본이 보인다', (tester) async {
    await pumpEditor(tester);
    await openTools(tester);
    await waitForPhoto(tester);
    final center = photoRect(tester).center;

    final hold = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 400));
    await settle(tester, 2);
    expect(find.text('원본'), findsOneWidget);
    await hold.up();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('원본'), findsNothing);

    final left = await tester.startGesture(center - const Offset(20, 0));
    final right = await tester.startGesture(center + const Offset(20, 0));
    await left.moveBy(const Offset(-40, 0));
    await right.moveBy(const Offset(40, 0));
    await tester.pump();
    await left.up();
    await right.up();
    await tester.pump(const Duration(milliseconds: 400));
    final zoom = tester.widget<PhotoZoomArea>(find.byType(PhotoZoomArea));
    expect(zoom.controller.scale, closeTo(3, 0.2));

    await openToolsTab(tester);
    await openTool(tester, '자르기');
    expect(zoom.controller.scale, 1);
    await settle(tester, 2);
  });

  testWidgets('하늘 도구는 안내문과 조절 항목 3개를 보여 준다', (tester) async {
    await pumpEditor(tester);
    await openToolsTab(tester);
    await openTool(tester, '하늘');

    expect(find.textContaining('주황으로 덮인 부분'), findsOneWidget);
    expect(find.text('밝기'), findsOneWidget);
    expect(find.text('채도'), findsOneWidget);
    expect(find.textContaining('색감'), findsOneWidget);
  });

  for (final scale in [1.0, 1.3]) {
    testWidgets('좁은 화면(320dp, 글자 ${scale}배)에서 도구 타일이 넘치지 않는다', (tester) async {
      withoutMotion(tester);
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: EditorPage(imagePath: imageFile.path),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await openToolsTab(tester);

      final grid = find.byKey(const ValueKey('editor-tools-grid'));
      for (var i = 0; i < 12; i++) {
        await tester.drag(grid, const Offset(0, -120));
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
    });
  }

  testWidgets('도구 타일과 하단 탭이 화면 낭독기용 이름·상태를 가진다', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpEditor(tester);

    expect(find.bySemanticsLabel('도구'), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('도구')),
      matchesSemantics(
        label: '도구',
        isButton: true,
        hasTapAction: true,
        hasEnabledState: true,
        isEnabled: true,
        hasSelectedState: true,
        isSelected: false,
      ),
    );
    await openToolsTab(tester);
    expect(
      tester.getSemantics(find.bySemanticsLabel('도구')),
      matchesSemantics(
        label: '도구',
        isButton: true,
        hasTapAction: true,
        hasEnabledState: true,
        isEnabled: true,
        hasSelectedState: true,
        isSelected: true,
      ),
    );
    final grid = find.byKey(const ValueKey('editor-tools-grid'));
    final scrollable =
        find.descendant(of: grid, matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.bySemanticsLabel('하늘'), 120,
        scrollable: scrollable);
    expect(find.bySemanticsLabel('하늘'), findsOneWidget);
    semantics.dispose();
  });
}
