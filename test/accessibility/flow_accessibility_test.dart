import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:memoria/core/l10n/app_locale.dart';
import 'package:memoria/core/shell/main_shell.dart';
import 'package:memoria/core/theme/app_colors.dart';
import 'package:memoria/core/theme/app_theme.dart';
import 'package:memoria/core/widgets/pressable.dart';
import 'package:memoria/features/batch/batch_apply_page.dart';
import 'package:memoria/features/editor/editor_page.dart';
import 'package:memoria/features/editor/widgets/after_save_sheet.dart';
import 'package:memoria/features/filters/filters_page.dart';
import 'package:memoria/features/home/home_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/editor_tabs.dart';

/// 자주 지나는 화면의 단추가 충분히 크고, 이름이 있고, 글자가 잘 보이는지.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  const pathProvider = MethodChannel('plugins.flutter.io/path_provider');

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    localeNotifier.value = const Locale('ko');
    directory = await Directory.systemTemp.createTemp('memoria-a11y-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProvider, (_) async => directory.path);
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProvider, null);
    await directory.delete(recursive: true);
  });

  Future<void> check(WidgetTester tester, Widget page) async {
    final semantics = tester.ensureSemantics();
    withoutMotion(tester);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light, home: page));
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pump(const Duration(milliseconds: 200));
    }
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    semantics.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  }

  testWidgets('홈', (tester) => check(tester, const HomePage()));

  testWidgets('필터 목록', (tester) => check(tester, const FiltersPage()));

  testWidgets('여러 장에 적용', (tester) async {
    await check(
      tester,
      BatchApplyPage(
        openPicker: true,
        pickPhotos: () async => ['/tmp/a.jpg', '/tmp/b.jpg'],
        loadCustomPresets: () async => const [],
      ),
    );
  });

  testWidgets(
    '아래 메뉴와 저장한 뒤의 화면',
    (tester) => check(
      tester,
      Scaffold(
        // 편집 화면은 이 판을 어두운 바탕 위에 올린다.
        body: ColoredBox(
          color: EditorColors.panel,
          child: AfterSaveSheet(
            canApplyToMore: true,
            onSavePreset: (_) async {},
          ),
        ),
        bottomNavigationBar: MainBottomBar(
          inFilters: false,
          onHome: () {},
          onFilters: () {},
          onEdit: () {},
        ),
      ),
    ),
  );

  testWidgets('편집 첫 화면', (tester) async {
    final photo = File('${directory.path}/photo.png')
      ..writeAsBytesSync(img.encodePng(img.Image(width: 48, height: 32)));
    await check(tester, EditorPage(imagePath: photo.path));
  });

  testWidgets('단추는 닿는 순간 눌리고, 밀기 시작하면 되돌아온다', (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: Pressable(
          onTap: () => taps++,
          child: const SizedBox(width: 100, height: 100),
        ),
      ),
    ));
    double scale() =>
        tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale;

    final gesture =
        await tester.startGesture(tester.getCenter(find.byType(Pressable)));
    await tester.pump();
    expect(scale(), lessThan(1));
    await gesture.up();
    await tester.pump();
    expect(scale(), 1);
    expect(taps, 1);

    final drag =
        await tester.startGesture(tester.getCenter(find.byType(Pressable)));
    await tester.pump();
    await drag.moveBy(const Offset(40, 0));
    await tester.pump();
    expect(scale(), 1);
    await drag.up();
    await tester.pumpAndSettle();

    withoutMotion(tester);
    await tester.pump();
    final still =
        await tester.startGesture(tester.getCenter(find.byType(Pressable)));
    await tester.pump();
    expect(scale(), 1);
    await still.up();
    await tester.pump();
  });
}
