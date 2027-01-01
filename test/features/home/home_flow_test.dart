import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image/image.dart' as img;
import 'package:memoria/app.dart';
import 'package:memoria/core/l10n/app_locale.dart';
import 'package:memoria/core/router/app_router.dart';
import 'package:memoria/core/widgets/before_after_wipe.dart';
import 'package:memoria/core/widgets/pressable.dart';
import 'package:memoria/features/batch/batch_apply_page.dart';
import 'package:memoria/features/create_filter/create_filter_page.dart';
import 'package:memoria/features/create_filter/create_filter_services.dart';
import 'package:memoria/features/editor/editor_page.dart';
import 'package:memoria/features/editor/editor_tool_catalog.dart';
import 'package:memoria/features/editor/widgets/after_save_sheet.dart';
import 'package:memoria/features/home/home_page.dart';
import 'package:memoria/features/home/home_tone_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/editor_tabs.dart';

/// 홈에서 사진을 고르기까지 몇 번 누르는지, 저장한 뒤 어디로 이어지는지를 지킨다.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;
  late String photo;
  var photoPicks = 0;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    localeNotifier.value = const Locale('ko');
    photoPicks = 0;
    directory = await Directory.systemTemp.createTemp('memoria-home-flow-');
    final image = img.Image(width: 48, height: 32);
    for (final pixel in image) {
      pixel.setRgb(pixel.x * 5, pixel.y * 7, 120);
    }
    photo = '${directory.path}/photo.png';
    File(photo).writeAsBytesSync(img.encodePng(image));

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => directory.path);
    messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/image_picker'), (call) async {
      photoPicks++;
      return call.method == 'pickMultiImage' ? [photo] : photo;
    });
  });

  tearDown(() async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final name in ['path_provider', 'image_picker']) {
      messenger.setMockMethodCallHandler(
          MethodChannel('plugins.flutter.io/$name'), null);
    }
    await directory.delete(recursive: true);
  });

  Future<void> settle(WidgetTester tester, [int times = 4]) async {
    for (var i = 0; i < times; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> openHome(WidgetTester tester, {double textScale = 1}) async {
    withoutMotion(tester);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    appRouter.go('/');
    await tester.pumpWidget(const MemoriaApp());
    await settle(tester);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  }

  testWidgets('할 수 있는 일이 스크롤 없이 첫 화면에 보인다', (tester) async {
    await openHome(tester);
    final bar = tester.getRect(find.byKey(const ValueKey('nav-pick-photo')));
    for (final name in [
      '사진 편집',
      '여러 장 편집',
      '톤 가져오기',
      '내 사진으로 만들기',
    ]) {
      expect(find.text(name), findsOneWidget, reason: name);
      expect(tester.getRect(find.text(name)).bottom, lessThan(bar.top),
          reason: '$name이(가) 아래 단추에 가려진다');
    }
    await close(tester);
  });

  testWidgets('한 번 누르면 사진 고르기가 열리고, 고르면 바로 편집이다', (tester) async {
    await openHome(tester);
    await tester.tap(find.byKey(const ValueKey('home-start')));
    await settle(tester);
    expect(photoPicks, 1);
    expect(find.byType(EditorPage), findsOneWidget);
    await close(tester);

    // 가운데 단추도 빈 편집 화면을 거치지 않는다.
    await openHome(tester);
    await tester.tap(find.byKey(const ValueKey('nav-pick-photo')));
    await settle(tester);
    expect(photoPicks, 2);
    expect(find.byType(EditorPage), findsOneWidget);
    await close(tester);
  });

  testWidgets('이미 허용한 최근 사진은 홈에서 한 번에 연다', (tester) async {
    withoutMotion(tester);
    final router = GoRouter(routes: [
      GoRoute(
        path: '/',
        builder: (_, __) => HomePage(recentPhotoSource: _Recent(photo)),
      ),
      GoRoute(
        path: '/editor',
        name: 'editor',
        builder: (_, state) => Text('열림 ${(state.extra! as Map)['imagePath']}'),
      ),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('home-recent-0')));
    await settle(tester);
    expect(find.text('열림 $photo'), findsOneWidget);
    expect(photoPicks, 0);
    await close(tester);
  });

  testWidgets('최근 사진을 볼 수 없으면 그 줄을 만들지 않는다', (tester) async {
    await openHome(tester);
    expect(find.byKey(const ValueKey('home-recent')), findsNothing);
    await close(tester);
  });

  testWidgets('편집 안의 도구는 홈에 늘어놓지 않는다', (tester) async {
    await openHome(tester);
    for (final tool in editorToolCatalog) {
      expect(find.text(tool.label), findsNothing, reason: tool.label);
    }
    await close(tester);
  });

  testWidgets('예시 사진을 누르면 위 사진이 그 톤으로 바뀐다', (tester) async {
    await openHome(tester);
    Finder photo(int tone) => find.byWidgetPredicate((widget) =>
        widget is Image &&
        widget.image == AssetImage('assets/home/tone_on_$tone.jpg'));
    expect(photo(0), findsOneWidget);
    expect(photo(3), findsNothing);
    await tester.tap(find.byKey(const ValueKey('home-tone-example-3')));
    await tester.pump();
    expect(photo(3), findsOneWidget);
    // 예시를 눌러 보는 동안 다른 화면으로 넘어가지 않는다.
    expect(find.byType(HomePage), findsOneWidget);
    await close(tester);
  });

  testWidgets('누르기 전에는 톤이 저절로 바뀌고, 누르면 고른 톤에 머문다', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ListView(children: [HomeToneCard(onStart: () {})]),
      ),
    ));
    bool selected(int tone) =>
        tester
            .widget<Pressable>(find.byKey(ValueKey('home-tone-example-$tone')))
            .selected ??
        false;
    await tester.pump(const Duration(seconds: 1));
    expect(selected(0), isTrue);
    await tester.pump(const Duration(seconds: 4));
    expect(selected(1), isTrue);
    await tester.tap(find.byKey(const ValueKey('home-tone-example-2')));
    await tester.pump(const Duration(seconds: 10));
    expect(selected(2), isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('동작 줄이기가 켜져 있으면 전후 사진이 멈춰 있다', (tester) async {
    withoutMotion(tester);
    await tester.pumpWidget(const MaterialApp(
      home: BeforeAfterWipe(
        before: AssetImage('assets/home/tone_before.jpg'),
        after: AssetImage('assets/home/tone_on_0.jpg'),
      ),
    ));
    await tester.pump(const Duration(seconds: 5));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('필터를 먼저 고르면 그 필터를 입힌 채로 편집이 열린다', (tester) async {
    await openHome(tester);
    await tester.ensureVisible(find.text('Provia'));
    await tester.pump();
    await tester.tap(find.text('Provia'));
    await settle(tester);
    final editor = tester.widget<EditorPage>(find.byType(EditorPage));
    expect(editor.initialPresetId, 'fuji_provia');
    await close(tester);
  });

  testWidgets('여러 장과 톤 가져오기로도 한 번에 간다', (tester) async {
    await openHome(tester);
    await tester.tap(find.text('여러 장 편집'));
    await settle(tester);
    expect(find.byType(BatchApplyPage), findsOneWidget);
    expect(photoPicks, 1);
    await close(tester);

    await openHome(tester);
    await tester.tap(find.byKey(const ValueKey('home-tone')));
    await settle(tester);
    expect(find.byType(CreateFilterPage), findsOneWidget);
    // 어떤 사진을 골라야 하는지 먼저 알려 준 뒤에 고르게 한다.
    expect(photoPicks, 1);
    await close(tester);
  });

  testWidgets('편집 화면의 톤 가져오기는 만든 필터를 들고 돌아오도록 열린다', (tester) async {
    await openHome(tester);
    await tester.tap(find.byKey(const ValueKey('home-start')));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('filter-import-tone')));
    await settle(tester);
    final page = tester.widget<CreateFilterPage>(find.byType(CreateFilterPage));
    expect(page.returnFilter, isTrue);
    await close(tester);
  });

  testWidgets('글자를 두 배로 키워도 넘치지 않는다', (tester) async {
    await openHome(tester, textScale: 2);
    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.byType(HomePage), findsOneWidget);
    await close(tester);
  });

  testWidgets('저장한 뒤에는 공유, 여러 장, 다른 사진으로 이어진다', (tester) async {
    AfterSaveAction? chosen;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async =>
              chosen = await showModalBottomSheet<AfterSaveAction>(
            context: context,
            builder: (_) => const AfterSaveSheet(canApplyToMore: true),
          ),
          child: const Text('열기'),
        ),
      ),
    ));
    for (final (label, action) in [
      ('공유', AfterSaveAction.share),
      ('여러 장에 적용', AfterSaveAction.applyToMore),
      ('다른 사진 편집', AfterSaveAction.another),
      ('계속 편집', null),
    ]) {
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(chosen, action, reason: label);
    }
  });
}

class _Recent implements RecentPhotoSource {
  final String path;

  _Recent(this.path);

  @override
  Future<RecentPhotoPage> loadRecent({int page = 0, int size = 30}) async =>
      RecentPhotoPage(
        state: RecentPhotoLoadState.ready,
        items: [
          RecentPhotoItem(
            assetId: '1',
            thumbnailBytes: File(path).readAsBytesSync(),
          ),
        ],
      );

  @override
  Future<String?> resolveOriginalPath(String assetId) async => path;
}
