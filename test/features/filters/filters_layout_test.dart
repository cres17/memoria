import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memoria/core/l10n/app_locale.dart';
import 'package:memoria/features/filters/filters_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  testWidgets('내 필터의 첫 칸은 톤 가져오기이고, 기본 필터는 상표별로 모인다', (tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: FiltersPage()));
    // 저장한 필터를 파일에서 읽는 동안은 실제 시간이 흘러야 한다.
    for (var i = 0; i < 30 && find.text('Provia').evaluate().isEmpty; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump();
    }

    final tone = find.byKey(const ValueKey('create-filter-plus'));
    expect(tone, findsOneWidget);
    expect(tester.getSize(tone).width, greaterThanOrEqualTo(48));
    expect(tester.getTopLeft(find.text('내가 만든 필터')).dy,
        lessThan(tester.getTopLeft(tone).dy));

    // 사진으로 만드는 칸과 코드로 받는 칸이 한 줄을 반씩 채운다.
    final paste = find.byKey(const ValueKey('filter-import'));
    expect(tester.getSize(paste), tester.getSize(tone));
    expect(tester.getTopLeft(paste).dy, tester.getTopLeft(tone).dy);
    expect(tester.getTopRight(paste).dx, 430 - 20);

    // 상표는 묶음 제목 하나로만 보이고, 칸마다 되풀이하지 않는다.
    expect(find.text('FUJIFILM'), findsOneWidget);
    final provia = find.text('Provia');
    expect(provia, findsOneWidget);
    expect(tester.getTopLeft(find.text('FUJIFILM')).dy,
        lessThan(tester.getTopLeft(provia).dy));

    await tester.scrollUntilVisible(find.text('LEICA'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('LEICA'), findsOneWidget);
  });
}
