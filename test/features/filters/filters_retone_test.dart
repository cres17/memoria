import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memoria/core/l10n/app_locale.dart';
import 'package:memoria/data/repositories/filter_repository_impl.dart';
import 'package:memoria/domain/models/adjust_params.dart';
import 'package:memoria/domain/models/filter_preset.dart';
import 'package:memoria/domain/models/filter_recipe.dart';
import 'package:memoria/engine/tone_filter.dart';
import 'package:memoria/features/create_filter/tone_studio_page.dart';
import 'package:memoria/features/filters/filters_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/tone_fixtures.dart';

import '../../support/editor_tabs.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
  late Directory directory;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    localeNotifier.value = const Locale('ko');
    directory = await Directory.systemTemp.createTemp('memoria-retone-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            pathProviderChannel, (call) async => directory.path);

    final result = createToneFilter(
        toneRequest([toneScene(1, grade: warmGrade)]),
        basePath: directory.path);
    final now = DateTime(2026, 12, 25);
    await FilterRepositoryImpl().savePreset(FilterPreset(
      id: result['presetId'] as String,
      name: '노을',
      type: FilterPresetType.custom,
      lutPath: result['lutPath'] as String,
      params: AdjustParams.zero,
      defaultIntensity: 1,
      thumbnailPath: result['thumbnailPath'] as String,
      createdAt: now,
      updatedAt: now,
      recipe: FilterRecipe.fromJson(
          Map<String, dynamic>.from(result['filterRecipe'] as Map)),
    ));
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, null);
    await directory.delete(recursive: true);
  });

  testWidgets('만든 필터를 다시 열어 바꾸면 필터 파일과 기록이 함께 바뀐다', (tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Future<void> waitFor(bool Function() done) async {
      for (var i = 0; i < 100 && !done(); i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(done(), isTrue);
    }

    await tester.pumpWidget(const MaterialApp(home: FiltersPage()));
    await waitFor(() => find.text('커스텀').evaluate().isNotEmpty);
    await openShelf(tester, 'custom');
    await tester.pumpAndSettle();
    final before = (await tester
            .runAsync(() => FilterRepositoryImpl().getCustomPresets()))!
        .single;
    final lut = File(before.lutPath).readAsBytesSync();

    await tester.tap(find.byTooltip('필터 관리'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('톤 다시 맞추기'));
    await tester.pumpAndSettle();
    await waitFor(() => find.byType(ToneStudioPage).evaluate().isNotEmpty);
    await tester.pump(const Duration(milliseconds: 400));
    tester
        .widget<Slider>(find.byKey(const ValueKey('tone-slider-level')))
        .onChanged!(2);
    await tester.pump();
    await tester.tap(find.text('바꾼 톤 저장'));
    await waitFor(() => find.text('필터의 톤을 바꿨어요.').evaluate().isNotEmpty);

    final after = (await tester
            .runAsync(() => FilterRepositoryImpl().getCustomPresets()))!
        .single;
    expect(after.id, before.id);
    expect(after.effectiveRecipe.referenceFusion?['mix'],
        containsPair('light', 2));
    expect(File(after.lutPath).readAsBytesSync(), isNot(lut));
  });
}
