import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:integration_test/integration_test.dart';
import 'package:memoria/core/l10n/app_locale.dart';
import 'package:memoria/core/l10n/strings.dart';
import 'package:memoria/core/utils/photo_pixels.dart';
import 'package:memoria/data/repositories/filter_repository_impl.dart';
import 'package:memoria/domain/models/filter_preset.dart';
import 'package:memoria/engine/filter_code.dart';
import 'package:memoria/engine/reference_tone.dart';
import 'package:memoria/engine/tone_filter.dart';
import 'package:memoria/features/create_filter/create_filter_page.dart';
import 'package:memoria/features/create_filter/create_filter_services.dart';
import 'package:path_provider/path_provider.dart';

import 'support/heic_fixture.dart';

// 에뮬레이터와 시뮬레이터에서 사람 없이 도는 검사다. 사진 고르는 창과 권한은 다루지 않는다.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('기기 디코더가 Display P3 HEIC 사진을 원래 색으로 연다', (tester) async {
    final photo = await PhotoPixels.decode(buildP3Heic(), longestSide: 640);
    expect((photo.width, photo.height), (96, 64));
    for (final (index, (r, g, b)) in p3HeicColors.indexed) {
      final x = index % 3 * 32 + 16, y = index ~/ 3 * 32 + 16;
      for (final (channel, value) in [r, g, b].indexed) {
        expect(
            photo.rgba[(y * photo.width + x) * 4 + channel], closeTo(value, 10),
            reason: '$index번 색의 $channel번 채널');
      }
    }
  });

  testWidgets('큰 사진 두 장의 톤으로 필터를 만들고 다시 조절한다', (tester) async {
    localeNotifier.value = const Locale('ko');
    final temp = await getTemporaryDirectory();
    final photos = [
      for (final name in ['light', 'color'])
        File('${temp.path}/tone_$name.jpg'),
    ];
    final asset = await rootBundle.load('assets/images/summer_sapporo.jpg');
    final large = img.encodeJpg(
      img.copyResize(img.decodeJpg(asset.buffer.asUint8List())!,
          width: 4032, height: 3024),
      quality: 92,
    );
    for (final photo in photos) {
      await photo.writeAsBytes(large);
    }
    addTearDown(() async {
      for (final photo in photos) {
        if (await photo.exists()) await photo.delete();
      }
    });
    final repository = FilterRepositoryImpl();
    final existing = {
      for (final preset in await repository.getCustomPresets()) preset.id,
    };

    FilterPreset? returned;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async =>
              returned = await Navigator.of(context).push<FilterPreset>(
            MaterialPageRoute(
              builder: (_) => CreateFilterPage(
                recentPhotoSource: _Photos(photos),
                repository: repository,
                loadAdServices: false,
              ),
            ),
          ),
          child: const Text('열기'),
        ),
      ),
    ));
    await tester.tap(find.text('열기'));
    await _waitFor(tester, find.byKey(const ValueKey('recent-photo-1')));
    for (var i = 0; i < photos.length; i++) {
      final tile = find.byKey(ValueKey('recent-photo-$i'));
      await tester.ensureVisible(tile);
      await tester.pump();
      await tester.tap(tile);
      await tester.pump(const Duration(milliseconds: 200));
    }

    final opening = Stopwatch()..start();
    await tester.ensureVisible(find.text(S.get('tone.open')));
    await tester.tap(find.text(S.get('tone.open')));
    await _waitFor(tester, find.byKey(const ValueKey('tone-photo-1')));
    _report('tone_open_2x12mp', opening);

    tester
        .widget<Slider>(find.byKey(const ValueKey('tone-slider-level')))
        .onChanged!(2);
    await tester.tap(find.text(S.get('tone.tab_photos')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey('tone-reference-1')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text(S.get('tone.role_color')).last);
    await tester.pump(const Duration(milliseconds: 300));

    final saving = Stopwatch()..start();
    await tester.tap(find.text(S.get('create.btn_make')).last);
    await _waitFor(tester, find.text(S.get('create.made')));
    _report('tone_save', saving);
    await tester.enterText(find.byKey(const ValueKey('filter-name')), '기기 시험');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.byKey(const ValueKey('filter-save')));
    await _waitFor(tester, find.text('열기'));
    expect(returned?.name, '기기 시험');

    final saved = (await repository.getCustomPresets())
        .singleWhere((preset) => !existing.contains(preset.id));
    addTearDown(() => repository.deletePreset(saved.id));
    expect(saved.effectiveRecipe.generatorType, 'reference_tone');
    expect(saved.effectiveRecipe.lutStrength, 1);
    expect(
        saved.effectiveRecipe.referenceFusion?['roles'], ['even', 'colorOnly']);
    final (tone, mix) = (await openSavedTone(saved))!;
    expect(mix, const ToneMix(light: 2, color: 2, saturation: 2));

    final before = await File(saved.lutPath).readAsBytes();
    final sharing = Stopwatch()..start();
    final code = encodeFilterCode(
        name: saved.name, intensity: saved.defaultIntensity, lut: before)!;
    _report('filter_code_write', sharing);
    sharing.reset();
    final shared = decodeFilterCode('이 필터 써 봐\n$code')!;
    _report('filter_code_read', sharing);
    expect(shared.name, '기기 시험');
    expect(shared.lut.length, before.length);

    final updating = Stopwatch()..start();
    final updated =
        updateToneFilter(saved, tone, const ToneMix(light: 0.5, warmth: 1));
    _report('tone_update', updating);
    await repository.savePreset(updated);
    final again = (await repository.getPresetById(saved.id))!;
    expect(
        (await openSavedTone(again))!.$2, const ToneMix(light: 0.5, warmth: 1));
    expect(await File(again.lutPath).readAsBytes(), isNot(before));
  }, timeout: const Timeout(Duration(minutes: 5)));
}

void _report(String name, Stopwatch watch) {
  // ignore: avoid_print
  print('DEVICE_PERF $name=${watch.elapsedMilliseconds}');
}

Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  final deadline = DateTime.now().add(const Duration(minutes: 1));
  while (finder.evaluate().isEmpty) {
    if (DateTime.now().isAfter(deadline)) fail('기다리던 화면이 없다: $finder');
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pump(const Duration(milliseconds: 500));
}

class _Photos implements RecentPhotoSource {
  final List<File> files;

  const _Photos(this.files);

  @override
  Future<RecentPhotoPage> loadRecent({int page = 0, int size = 30}) async {
    final thumbnail = Uint8List.fromList(
        img.encodeJpg(img.Image(width: 64, height: 64)..clear(_green)));
    return RecentPhotoPage(
      state: RecentPhotoLoadState.ready,
      items: [
        for (final file in files)
          RecentPhotoItem(assetId: file.path, thumbnailBytes: thumbnail),
      ],
    );
  }

  static final _green = img.ColorRgb8(90, 150, 110);

  @override
  Future<String?> resolveOriginalPath(String assetId) async => assetId;
}
