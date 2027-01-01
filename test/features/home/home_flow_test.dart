import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:memoria/app.dart';
import 'package:memoria/core/l10n/app_locale.dart';
import 'package:memoria/core/router/app_router.dart';
import 'package:memoria/features/batch/batch_apply_page.dart';
import 'package:memoria/features/create_filter/create_filter_page.dart';
import 'package:memoria/features/editor/editor_page.dart';
import 'package:memoria/features/editor/widgets/after_save_sheet.dart';
import 'package:memoria/features/home/home_page.dart';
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

  testWidgets('할 일 세 가지와 필터가 스크롤 없이 첫 화면에 보인다', (tester) async {
    await openHome(tester);
    final bar = tester.getRect(find.byKey(const ValueKey('nav-pick-photo')));
    for (final name in [
      '사진 편집',
      '톤 가져오기',
      '여러 장 한 번에',
      '필터 먼저 고르기',
      'Provia'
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

  testWidgets('필터를 먼저 고르면 그 필터를 입힌 채로 편집이 열린다', (tester) async {
    await openHome(tester);
    await tester.tap(find.text('Provia'));
    await settle(tester);
    final editor = tester.widget<EditorPage>(find.byType(EditorPage));
    expect(editor.initialPresetId, 'fuji_provia');
    await close(tester);
  });

  testWidgets('여러 장과 톤 가져오기로도 한 번에 간다', (tester) async {
    await openHome(tester);
    await tester.tap(find.text('여러 장 한 번에'));
    await settle(tester);
    expect(find.byType(BatchApplyPage), findsOneWidget);
    expect(photoPicks, 1);
    await close(tester);

    await openHome(tester);
    await tester.tap(find.text('톤 가져오기'));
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
