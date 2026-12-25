import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:memoria/core/l10n/app_locale.dart';
import 'package:memoria/engine/reference_tone.dart';
import 'package:memoria/features/create_filter/tone_studio_page.dart';

void main() {
  late Directory directory;
  late List<String> paths;

  setUp(() async {
    localeNotifier.value = const Locale('ko');
    directory = await Directory.systemTemp.createTemp('memoria-studio-');
    paths = [for (var i = 0; i < 3; i++) '${directory.path}/$i.png'];
    for (final path in paths) {
      await File(path).writeAsBytes(img.encodePng(_scene(0, warm: true)));
    }
  });
  tearDown(() => directory.delete(recursive: true));

  Future<ToneStudioResult? Function()> open(
    WidgetTester tester,
    List<ReferenceToneSample> samples,
  ) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    ToneStudioResult? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            result = await Navigator.of(context).push<ToneStudioResult>(
              MaterialPageRoute(
                builder: (_) => ToneStudioPage(
                  referencePaths: paths.take(samples.length).toList(),
                  samples: samples,
                ),
              ),
            );
          },
          child: const Text('열기'),
        ),
      ),
    ));
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    return () => result;
  }

  Slider slider(WidgetTester tester, String id) =>
      tester.widget<Slider>(find.byKey(ValueKey('tone-slider-$id')));

  testWidgets('빠른 선택은 세 항목을 함께, 슬라이더는 하나만 바꾼다', (tester) async {
    final result = await open(tester, [_sample(0, warm: true)]);

    await tester.tap(find.text('진하게'));
    await tester.pump();
    for (final id in ['light', 'color', 'saturation']) {
      expect(slider(tester, id).value, 1.5);
    }

    slider(tester, 'color').onChanged!(0.25);
    await tester.pump();
    expect(find.text('25%'), findsOneWidget);
    expect(find.text('150%'), findsNWidgets(2));

    await tester.tap(find.text('필터 생성'));
    await tester.pumpAndSettle();
    expect(
        result()!.mix, const ToneMix(light: 1.5, color: 0.25, saturation: 1.5));
    expect(result()!.leadPath, isNull);
    expect(result()!.previewPath, isNull);
  });

  testWidgets('참조 사진을 누르면 그 사진을 더 반영하고 다시 누르면 돌아온다', (tester) async {
    final result = await open(
        tester, [for (var i = 0; i < 3; i++) _sample(i, warm: true)]);
    expect(find.text('33%'), findsNWidgets(3));

    final second = find.byKey(const ValueKey('tone-reference-1'));
    await tester.tap(second);
    await tester.pumpAndSettle();
    expect(find.text('60%'), findsOneWidget);
    expect(find.text('20%'), findsNWidgets(2));

    await tester.tap(second);
    await tester.pumpAndSettle();
    expect(find.text('33%'), findsNWidgets(3));

    await tester.tap(second);
    await tester.tap(find.text('필터 생성'));
    await tester.pumpAndSettle();
    expect(result()!.leadPath, paths[1]);
  });

  testWidgets('흑백 사진이면 색감 대신 흑백 정도만 고른다', (tester) async {
    await open(tester, [_sample(0, grey: true)]);

    expect(find.text('흑백'), findsOneWidget);
    expect(find.byKey(const ValueKey('tone-slider-color')), findsNothing);
    expect(slider(tester, 'saturation').max, 1);
  });

  testWidgets('미리보기는 톤을 입혀 보여 주고 누르는 동안 원본으로 돌아간다', (tester) async {
    await open(tester, [_sample(0, warm: true)]);
    await tester.tap(find.text('사진 그대로'));
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }

    Future<Uint8List> shown() async {
      final image = tester
          .widget<RawImage>(find.descendant(
              of: find.byType(ToneStudioPage), matching: find.byType(RawImage)))
          .image!;
      final data = await tester
          .runAsync(() => image.toByteData(format: ui.ImageByteFormat.rawRgba));
      return data!.buffer.asUint8List();
    }

    final filtered = await shown();
    final gesture = await tester.startGesture(const Offset(195, 200));
    await tester.pump();
    expect(find.text('원본'), findsOneWidget);
    final original = await shown();
    await gesture.up();
    await tester.pump();
    expect(find.text('누르고 있으면 원본'), findsOneWidget);

    double warmth(Uint8List pixels) {
      var sum = 0;
      for (var i = 0; i < pixels.length; i += 4) {
        sum += pixels[i] - pixels[i + 2];
      }
      return sum / (pixels.length / 4);
    }

    expect(filtered.length, original.length);
    expect(warmth(filtered), greaterThan(warmth(original) + 5));
  });
}

img.Image _scene(int seed, {bool warm = false, bool grey = false}) {
  final image = img.Image(width: 48, height: 48);
  for (final pixel in image) {
    final light = 0.15 + 0.7 * (pixel.x + pixel.y) / 96;
    final tint = ((pixel.x ~/ 12 + pixel.y ~/ 12 + seed) % 4 - 1.5) * 0.08;
    final value = grey ? 0.0 : tint;
    final r = light + value + (warm ? 0.10 : 0);
    final g = light - value * 0.5 + (warm ? 0.03 : 0);
    final b = light - value - (warm ? 0.10 : 0);
    int to8(double v) => (v * 255).round().clamp(0, 255);
    pixel.setRgb(to8(r), to8(g), to8(b));
  }
  return image;
}

ReferenceToneSample _sample(int seed, {bool warm = false, bool grey = false}) =>
    ReferenceToneSample.fromImage(_scene(seed, warm: warm, grey: grey));
