import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:integration_test/integration_test.dart';
import 'package:memoria/core/l10n/app_locale.dart';
import 'package:memoria/core/l10n/strings.dart';
import 'package:memoria/data/repositories/filter_repository_impl.dart';
import 'package:memoria/domain/models/filter_preset.dart';
import 'package:memoria/domain/repositories/filter_repository.dart';
import 'package:memoria/features/create_filter/create_filter_page.dart';
import 'package:memoria/features/create_filter/create_filter_services.dart';
import 'package:path_provider/path_provider.dart';

const _deviceName = String.fromEnvironment(
  'MEMORIA_PERF_DEVICE_NAME',
  defaultValue: 'unknown device',
);
const _isPhysicalDevice = bool.fromEnvironment(
  'MEMORIA_PHYSICAL_DEVICE',
  defaultValue: false,
);

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'physical black-box creates from one narrow photo and one photograph',
    (tester) async {
      expect(_isPhysicalDevice, isTrue,
          reason: 'This evidence must come from a physical device.');
      localeNotifier.value = const Locale('ko');

      final temp = await getTemporaryDirectory();
      final narrow = File('${temp.path}/blackbox_single_color.png');
      final photograph = File('${temp.path}/blackbox_photograph.jpg');
      await narrow.writeAsBytes(img.encodePng(_singleColorFixture()));
      await _copyAsset('assets/images/summer_sapporo.jpg', photograph);

      final repository = _RecordingRepository(FilterRepositoryImpl());
      final rssBaseline = ProcessInfo.currentRss;
      final results = <Map<String, Object>>[];

      try {
        for (final (index, name) in ['실기기 한 가지 색', '실기기 풍경'].indexed) {
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey(index),
              home: CreateFilterPage(
                recentPhotoSource:
                    _FixtureRecentPhotoSource([narrow, photograph]),
                repository: repository,
                loadAdServices: false,
              ),
            ),
          );
          await _pumpUntil(
            tester,
            find.byKey(const ValueKey('recent-photo-1')),
            timeout: const Duration(seconds: 10),
          );
          await _selectRecent(tester, index);
          final studioWatch = Stopwatch()..start();
          await _tapButton(tester, S.get('tone.open'));
          await _pumpUntil(
            tester,
            find.byKey(const ValueKey('tone-slider-light')),
            timeout: const Duration(seconds: 20),
          );
          studioWatch.stop();

          final createWatch = Stopwatch()..start();
          await _tapButton(tester, S.get('create.btn_make'));
          await _pumpUntil(
            tester,
            find.text(S.get('create.made')),
            timeout: const Duration(minutes: 1),
          );
          createWatch.stop();
          await _enterName(tester, name);
          await _tapButton(tester, S.get('common.save'));
          await tester.pump(const Duration(seconds: 2));

          expect(repository.saved, hasLength(index + 1));
          final preset = repository.saved.last;
          expect(await File(preset.lutPath).exists(), isTrue);
          expect(await File(preset.thumbnailPath).exists(), isTrue);
          results.add(<String, Object>{
            'name': preset.name,
            'openStudioMs': studioWatch.elapsedMicroseconds / 1000,
            'createMs': createWatch.elapsedMicroseconds / 1000,
          });
        }

        final rssAfter = ProcessInfo.currentRss;
        final report = <String, Object>{
          'schemaVersion': 2,
          'scope': 'physical-device/create-filter-ui-black-box',
          'device': <String, String>{
            'name': _deviceName,
            'os': Platform.operatingSystem,
            'osVersion': Platform.operatingSystemVersion,
          },
          'created': results,
          'rssBytes': <String, int>{
            'baseline': rssBaseline,
            'after': rssAfter,
            'delta': rssAfter - rssBaseline,
          },
          'limitations': <String>[
            'The photo-source boundary is replaced with deterministic fixtures.',
            'The production page, worker, preview, and repository transaction are used.',
            'System photo-picker interaction and photo permissions are outside this test.',
          ],
        };
        binding.reportData = <String, Object>{
          'createFilterBlackBox': report,
        };
        // ignore: avoid_print
        print('CREATE_FILTER_BLACKBOX_RESULT=${jsonEncode(report)}');
      } finally {
        for (final preset in repository.saved.reversed) {
          await repository.deletePreset(preset.id);
        }
        if (await narrow.exists()) await narrow.delete();
        if (await photograph.exists()) await photograph.delete();
      }
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}

img.Image _singleColorFixture() {
  final image = img.Image(width: 256, height: 256);
  for (var y = 0; y < image.height; y++) {
    for (var x = 0; x < image.width; x++) {
      image.setPixelRgb(x, y, 200, 80, 40);
    }
  }
  return image;
}

Future<void> _copyAsset(String path, File destination) async {
  final data = await rootBundle.load(path);
  await destination.writeAsBytes(
    data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    flush: true,
  );
}

Future<void> _selectRecent(WidgetTester tester, int index) async {
  final finder = find.byKey(ValueKey('recent-photo-$index'));
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pump(const Duration(milliseconds: 200));
}

Future<void> _enterName(WidgetTester tester, String name) async {
  final field = find.byType(TextField);
  expect(field, findsOneWidget);
  await tester.enterText(field, name);
  tester.testTextInput.hide();
  await tester.pump(const Duration(milliseconds: 500));
}

Future<void> _tapButton(WidgetTester tester, String label) async {
  final button = find.widgetWithText(FilledButton, label);
  expect(button, findsOneWidget);
  await tester.ensureVisible(button);
  await tester.pump(const Duration(milliseconds: 100));
  final semanticsButton = find.semantics.byLabel(label);
  expect(semanticsButton, findsOneWidget);
  tester.semantics.tap(semanticsButton);
  await tester.pump();
}

Future<void> _pumpUntil(
  WidgetTester tester,
  Finder finder, {
  required Duration timeout,
}) async {
  final watch = Stopwatch()..start();
  while (finder.evaluate().isEmpty && watch.elapsed < timeout) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(finder, findsWidgets);
}

class _FixtureRecentPhotoSource implements RecentPhotoSource {
  final List<File> files;

  const _FixtureRecentPhotoSource(this.files);

  @override
  Future<RecentPhotoPage> loadRecent({int page = 0, int size = 30}) async {
    return RecentPhotoPage(
      state: RecentPhotoLoadState.ready,
      items: [
        for (final file in files)
          RecentPhotoItem(
            assetId: file.path,
            thumbnailBytes: await file.readAsBytes(),
          ),
      ],
      page: page,
    );
  }

  @override
  Future<String?> resolveOriginalPath(String assetId) async => assetId;
}

class _RecordingRepository implements FilterRepository {
  final FilterRepository delegate;
  final List<FilterPreset> saved = [];

  _RecordingRepository(this.delegate);

  @override
  Future<void> deletePreset(String id) => delegate.deletePreset(id);

  @override
  Future<List<FilterPreset>> getCustomPresets() => delegate.getCustomPresets();

  @override
  Future<FilterPreset?> getPresetById(String id) => delegate.getPresetById(id);

  @override
  Future<void> savePreset(FilterPreset preset) async {
    await delegate.savePreset(preset);
    saved.add(preset);
  }

  @override
  Future<void> updatePreset(FilterPreset preset) =>
      delegate.updatePreset(preset);
}
