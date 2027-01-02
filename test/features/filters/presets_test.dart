import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memoria/core/router/app_router.dart';
import 'package:memoria/core/widgets/filter_shelf.dart';
import 'package:memoria/core/l10n/app_locale.dart';
import 'package:memoria/core/l10n/keep_words.dart';
import 'package:memoria/core/l10n/strings.dart';
import 'package:memoria/core/theme/app_theme.dart';
import 'package:memoria/data/repositories/custom_adjustment_repository.dart';
import 'package:memoria/data/repositories/filter_repository_impl.dart';
import 'package:memoria/domain/models/adjust_params.dart';
import 'package:memoria/domain/models/custom_adjustment.dart';
import 'package:memoria/domain/models/editor_look.dart';
import 'package:memoria/domain/models/filter_preset.dart';
import 'package:memoria/engine/custom_lut_core.dart';
import 'package:memoria/engine/filter_code.dart';
import 'package:memoria/features/batch/batch_apply_page.dart';
import 'package:memoria/features/editor/widgets/after_save_sheet.dart';
import 'package:memoria/features/filters/filters_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/editor_tabs.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory directory;

  const look = EditorLook(
    params: AdjustParams(exposure: 0.4),
    presetId: 'mine',
    intensity: 0.7,
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    localeNotifier.value = const Locale('ko');
    directory = await Directory.systemTemp.createTemp('memoria-presets-');
    messenger.setMockMethodCallHandler(
        pathProvider, (call) async => directory.path);
    await CustomAdjustmentRepository().save(CustomAdjustment(
      id: 'a',
      name: '바다',
      params: look.params,
      createdAt: DateTime(2027),
      look: look,
    ));
    await FilterRepositoryImpl().savePreset(FilterPreset(
      id: 'mine',
      name: '노을',
      type: FilterPresetType.custom,
      lutPath: '${directory.path}/filters/mine/lut.bin',
      params: AdjustParams.zero,
      defaultIntensity: 1,
      thumbnailPath: '',
      createdAt: DateTime(2027),
      updatedAt: DateTime(2027),
    ));
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(pathProvider, null);
    await directory.delete(recursive: true);
  });

  Future<void> waitFor(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 100 && !done(); i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(done(), isTrue);
  }

  bool shows(String text) => find.text(text).evaluate().isNotEmpty;

  Future<void> openFilters(WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: FiltersPage()));
    await waitFor(tester, () => shows('커스텀'));
    await openShelf(tester, 'custom');
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String item) async {
    await tester.tap(find.byTooltip('필터 관리'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(item));
    await tester.pumpAndSettle();
  }

  testWidgets('홈에서 만들고 오면 커스텀 묶음이 펼쳐져 방금 만든 필터가 보인다', (tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp.router(routerConfig: appRouter));
    appRouter.goNamed('filters', extra: FilterShelf.custom);
    await waitFor(tester, () => find.byTooltip('필터 관리').evaluate().isNotEmpty);
    expect(find.text('노을'), findsOneWidget);
  });

  testWidgets('필터 탭에서 내 필터의 이름을 바꾼다', (tester) async {
    await openFilters(tester);
    await choose(tester, '이름 바꾸기');
    await tester.enterText(find.byType(TextField), ' 저녁 노을 ');
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    await waitFor(tester, () => shows('저녁 노을'));
    final saved = (await tester
            .runAsync(() => FilterRepositoryImpl().getCustomPresets()))!
        .single;
    expect((saved.id, saved.name), ('mine', '저녁 노을'));
  });

  testWidgets('필터 코드를 복사해 붙여 넣으면 내 필터가 하나 더 생긴다', (tester) async {
    String? clipboard;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard = (call.arguments as Map)['text'] as String;
      }
      return call.method == 'Clipboard.getData' ? {'text': clipboard} : null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    Directory('${directory.path}/filters/mine').createSync(recursive: true);
    File('${directory.path}/filters/mine/lut.bin')
        .writeAsBytesSync(buildIdentityCustomLut());

    await openFilters(tester);
    await choose(tester, '공유하기');
    await waitFor(tester, () => shows('코드 복사'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('코드 복사'));
    await waitFor(tester, () => clipboard != null);
    await tester.pumpAndSettle();
    expect(clipboard, contains('메모리아 필터 ‘노을’'));
    expect(decodeFilterCode(clipboard!)!.name, '노을');

    await tester.tap(find.byKey(const ValueKey('filter-import')));
    await waitFor(tester, () => shows('이런 필터예요'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.enterText(find.byKey(const ValueKey('filter-name')), '받은 노을');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('filter-save')));
    await waitFor(tester, () => !shows('이런 필터예요') && shows('받은 노을'));
    await tester.pumpAndSettle();
    final all = (await tester
        .runAsync(() => FilterRepositoryImpl().getCustomPresets()))!;
    expect([for (final preset in all) preset.name], ['노을', '받은 노을']);
    expect(File(all.last.thumbnailPath).existsSync(), isTrue);
  });

  testWidgets('복사한 코드가 없으면 붙여 넣을 칸을 열고, 잘린 코드는 알려 준다', (tester) async {
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      return call.method == 'Clipboard.getData' ? {'text': '안녕'} : null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await openFilters(tester);
    await tester.tap(find.byKey(const ValueKey('filter-import')));
    await waitFor(tester, () => shows('필터 열기'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('filter-code')), 'MEMORIA1:abcd');
    await tester.tap(find.text('필터 열기'));
    await waitFor(tester,
        () => find.textContaining('필터 코드를 찾지 못했어요').evaluate().isNotEmpty);
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('filter-code')), findsNothing);
  });

  testWidgets('프리셋이 쓰는 필터를 지울 때는 알려 준다', (tester) async {
    await openFilters(tester);
    await choose(tester, '삭제');
    expect(find.bySemanticsLabel(RegExp('이 필터를 쓰는 프리셋이 1개')), findsOneWidget);
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(find.text('노을'), findsOneWidget);
  });

  testWidgets('프리셋도 같은 탭에서 이름을 바꾸고 지운다', (tester) async {
    await openFilters(tester);
    await tester.tap(find.text('프리셋'));
    await tester.pumpAndSettle();
    expect(find.text('바다'), findsOneWidget);
    expect(find.text('후지필름'), findsNothing);

    await choose(tester, '이름 바꾸기');
    await tester.enterText(find.byType(TextField), '겨울 바다');
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    await waitFor(tester, () => shows('겨울 바다'));
    final kept = (await CustomAdjustmentRepository().getAll()).single;
    expect(kept.id, 'a');
    expect(kept.effectiveLook.toJson(), look.toJson(), reason: '보정은 그대로다');

    await choose(tester, '삭제');
    await tester.tap(find.text('삭제').last);
    await waitFor(tester, () => shows(keepWords(S.get('preset.empty'))));
    expect(await CustomAdjustmentRepository().getAll(), isEmpty);
  });

  testWidgets('저장한 뒤 이름을 지으면 프리셋으로 남긴다', (tester) async {
    String? saved;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.dark,
      home: Scaffold(
        body: AfterSaveSheet(
          canApplyToMore: true,
          onSavePreset: (name) async => saved = name,
        ),
      ),
    ));
    await tester.tap(find.text('프리셋 저장'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(saved, isNull, reason: '이름 없이는 저장하지 않는다');

    await tester.tap(find.text('프리셋 저장'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '여행');
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(saved, '여행');
    expect(find.text('‘여행’ 프리셋을 저장했어요'), findsOneWidget);
    expect(find.text('프리셋 저장'), findsNothing);
  });

  testWidgets('남길 보정이 없으면 프리셋을 묻지 않는다', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: AfterSaveSheet(canApplyToMore: true)),
    ));
    expect(find.byKey(const ValueKey('after-save-preset')), findsNothing);
  });

  testWidgets('들고 온 보정은 이미 골라져 있어 사진만 고르면 된다', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: BatchApplyPage(
        openPicker: true,
        given: const BatchLook(
            EditorLook(params: AdjustParams(exposure: 0.5)), '방금 저장한 사진의 보정'),
        pickPhotos: () async => ['/tmp/a.jpg', '/tmp/b.jpg'],
        loadCustomPresets: () async => const [],
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('방금 저장한 사진의 보정'), findsOneWidget);
    expect(find.text('후지필름'), findsNothing, reason: '필터를 다시 고르게 하지 않는다');
    expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('batch-start')))
            .onPressed,
        isNotNull);

    await tester.tap(find.text('바꾸기'));
    await tester.pumpAndSettle();
    expect(find.text('후지필름'), findsOneWidget);
  });
}
