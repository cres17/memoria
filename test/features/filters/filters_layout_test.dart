import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memoria/core/l10n/app_locale.dart';
import 'package:memoria/features/filters/filters_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/editor_tabs.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
  late Directory tempDirectory;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    localeNotifier.value = const Locale('ko');
    tempDirectory =
        await Directory.systemTemp.createTemp('memoria-filters-layout-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, (call) async {
      if (call.method == 'getApplicationDocumentsDirectory') {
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

  Future<void> open(WidgetTester tester, {double textScale = 1}) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(const MaterialApp(home: FiltersPage()));
    // 저장한 필터를 파일에서 읽는 동안은 실제 시간이 흘러야 한다.
    for (var i = 0; i < 30 && find.text('기본').evaluate().isEmpty; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump();
    }
  }

  testWidgets('처음에는 네 묶음만 보이고, 누르면 오른쪽으로 펼쳐진다', (tester) async {
    await open(tester);

    // 사진으로 만드는 칸과 코드로 받는 칸이 한 줄을 반씩 채운다.
    final tone = find.byKey(const ValueKey('create-filter-plus'));
    final paste = find.byKey(const ValueKey('filter-import'));
    expect(tester.getSize(paste), tester.getSize(tone));
    expect(tester.getTopLeft(paste).dy, tester.getTopLeft(tone).dy);
    expect(tester.getTopRight(paste).dx, 430 - 20);

    final tops = [
      for (final name in ['커스텀', '기본', '후지필름', '라이카'])
        tester.getTopLeft(find.text(name)).dy,
    ];
    expect(tops, [...tops]..sort());
    expect(find.text('즐겨찾기'), findsNothing);
    expect(find.text('Provia'), findsNothing);

    final handle = find.byKey(const ValueKey('shelf-fujifilm'));
    final wide = tester.getSize(handle).width;
    await openShelf(tester, 'fujifilm');
    await tester.pumpAndSettle();
    expect(tester.getSize(handle).width, lessThan(wide / 3));
    expect(tester.getTopLeft(find.text('Provia')).dx,
        greaterThanOrEqualTo(tester.getTopRight(handle).dx));

    // 다른 묶음을 펼치면 앞의 것은 접힌다.
    await openShelf(tester, 'leica');
    await tester.pumpAndSettle();
    expect(find.text('M8'), findsOneWidget);
    expect(find.text('Provia'), findsNothing);
  });

  testWidgets('하트를 누르면 즐겨찾기 묶음에 모이고, 다시 열어도 남는다', (tester) async {
    await open(tester);
    await openShelf(tester, 'basic');
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
      of: find.byKey(const ValueKey('filter-basic_clear')),
      matching: find.byTooltip('즐겨찾기에 넣기'),
    ));
    await tester.pumpAndSettle();
    expect(find.text('즐겨찾기'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await open(tester);
    await openShelf(tester, 'favorites');
    await tester.pumpAndSettle();
    expect(find.text('맑음'), findsOneWidget);
    await tester.tap(find.byTooltip('즐겨찾기에서 빼기'));
    await tester.pumpAndSettle();
    expect(find.text('즐겨찾기'), findsNothing);
  });

  testWidgets('글자를 두 배로 키워도 넘치지 않는다', (tester) async {
    await open(tester, textScale: 2);
    await openShelf(tester, 'basic');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
