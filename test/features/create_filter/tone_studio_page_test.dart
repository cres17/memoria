import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:memoria/core/l10n/app_locale.dart';
import 'package:memoria/engine/reference_tone.dart';
import 'package:memoria/features/create_filter/create_filter_services.dart';
import 'package:memoria/features/create_filter/tone_studio_page.dart';

import '../../support/tone_fixtures.dart';

void main() {
  late Directory directory;
  late List<String> paths;

  setUp(() async {
    localeNotifier.value = const Locale('ko');
    directory = await Directory.systemTemp.createTemp('memoria-studio-');
    paths = [for (var i = 0; i < 3; i++) '${directory.path}/$i.png'];
    for (final path in paths) {
      await File(path).writeAsBytes(img.encodePng(toneScene(1, size: 48)));
    }
  });
  tearDown(() => directory.delete(recursive: true));

  Future<ToneStudioResult? Function()> open(
    WidgetTester tester,
    List<ReferenceToneSample> samples, {
    ToneStudioPage? page,
  }) async {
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
                builder: (_) =>
                    page ??
                    ToneStudioPage(
                      tone: ReferenceTone.estimate(samples),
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

  /// 사진 디코딩과 계산은 다른 스레드에서 하므로 실제 시간이 흘러야 끝난다.
  Future<void> waitFor(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 100 && !done(); i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump();
    }
    expect(done(), isTrue);
  }

  Slider slider(WidgetTester tester, String id) =>
      tester.widget<Slider>(find.byKey(ValueKey('tone-slider-$id')));

  List<ReferenceToneSample> warm(int count) =>
      [for (var i = 1; i <= count; i++) toneSample(i, grade: warmGrade)];

  testWidgets('톤 세기는 세 항목을 함께, 나머지 막대는 하나만 바꾼다', (tester) async {
    final result = await open(tester, warm(1));

    slider(tester, 'level').onChanged!(1.5);
    await tester.pump();
    for (final id in ['level', 'light', 'color', 'saturation']) {
      expect(slider(tester, id).value, 1.5);
    }

    slider(tester, 'color').onChanged!(0.3);
    await tester.pump();
    expect(slider(tester, 'light').value, 1.5);
    expect(slider(tester, 'color').value, 0.3);
    expect(slider(tester, 'level').value, closeTo(1.1, 1e-9));

    await tester.tap(find.text('필터 저장'));
    await tester.pumpAndSettle();
    expect(
        result()!.mix, const ToneMix(light: 1.5, color: 0.3, saturation: 1.5));
    expect(result()!.roles, [ReferenceRole.even]);
    expect(result()!.previewPath, isNull);
  });

  testWidgets('막대는 잰 그대로인 100%에 붙는다', (tester) async {
    await open(tester, warm(1));
    slider(tester, 'level').onChanged!(1.03);
    await tester.pump();
    expect(slider(tester, 'level').value, 1);
  });

  testWidgets('톤만 담기를 켜면 장면의 색을 뺀 톤으로 만든다', (tester) async {
    final result = await open(tester, warm(1));
    expect(find.text('장면의 색은 빼고 담아요.'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('tone-only')));
    await tester.pump();
    slider(tester, 'level').onChanged!(1.4);
    await tester.pump();

    await tester.tap(find.text('필터 저장'));
    await tester.pumpAndSettle();
    expect(result()!.mix,
        const ToneMix(light: 1.4, color: 1.4, saturation: 1.4, toneOnly: true));
  });

  testWidgets('원본에 카메라 톤이 적혀 있으면 그 이름으로 설명한다', (tester) async {
    await open(tester, [recordedSample(CameraLook.velvia)]);
    expect(find.text('원본에 적힌 Velvia 톤만 담아요.'), findsOneWidget);
  });

  testWidgets('표준 톤으로 찍은 사진은 톤만 담아도 색이 그대로라고 알려 준다', (tester) async {
    await open(tester, [recordedSample(CameraLook.standard)]);
    expect(find.text('Provia는 표준 톤이라 색이 거의 그대로예요.'), findsOneWidget);
  });

  testWidgets('사진마다 쓰임을 고르면 반영 비율이 바뀐다', (tester) async {
    final result = await open(tester, warm(3));
    await tester.tap(find.text('사진 쓰임'));
    await tester.pump();
    expect(find.text('33%'), findsNWidgets(3));

    await tester.tap(find.byKey(const ValueKey('tone-reference-1')));
    await tester.pump();
    await tester.tap(find.text('중심으로'));
    await waitFor(tester, () => find.text('60%').evaluate().length == 1);
    expect(find.text('20%'), findsNWidgets(2));

    // 중심은 한 장뿐이라 다른 사진을 고르면 옮겨 간다.
    await tester.tap(find.byKey(const ValueKey('tone-reference-2')));
    await tester.pump();
    await tester.tap(find.text('중심으로'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('tone-reference-0')));
    await tester.pump();
    await tester.tap(find.text('빼기'));
    await waitFor(tester, () => find.text('75%').evaluate().length == 1);

    await tester.tap(find.text('필터 저장'));
    // 바꾼 쓰임의 계산이 끝나야 닫힌다.
    await waitFor(tester, () => result() != null);
    await tester.pumpAndSettle();
    expect(result()!.roles,
        [ReferenceRole.off, ReferenceRole.even, ReferenceRole.lead]);
    expect(result()!.tone.weights, [0, 0.25, 0.75]);
  });

  testWidgets('마지막 한 장은 뺄 수 없다', (tester) async {
    await open(tester, warm(2));
    await tester.tap(find.text('사진 쓰임'));
    await tester.pump();
    await tester.tap(find.text('빼기'));
    await waitFor(tester, () => find.text('100%').evaluate().length == 1);
    await tester.tap(find.byKey(const ValueKey('tone-reference-1')));
    await tester.pump();

    final last = find
        .ancestor(of: find.text('빼기').last, matching: find.byType(InkWell))
        .first;
    expect(tester.widget<InkWell>(last).onTap, isNull);
  });

  testWidgets('사진이 한 장이면 쓰임을 고르는 자리가 없다', (tester) async {
    await open(tester, warm(1));
    expect(find.text('사진 쓰임'), findsNothing);
  });

  testWidgets('직접 조절은 가운데에서 시작하고 한 번에 되돌린다', (tester) async {
    final result = await open(tester, warm(1));
    await tester.tap(find.text('직접 조절'));
    await tester.pump();
    expect(find.text('0'), findsNWidgets(3));

    slider(tester, 'warmth').onChanged!(-0.4);
    await tester.pump();
    slider(tester, 'brightness').onChanged!(0.03);
    await tester.pump();
    expect(find.text('-40'), findsOneWidget);
    expect(slider(tester, 'brightness').value, 0, reason: '가운데 근처는 0에 붙는다');

    await tester.tap(find.text('되돌리기'));
    await tester.pump();
    expect(find.text('0'), findsNWidgets(3));

    slider(tester, 'contrast').onChanged!(0.5);
    await tester.pump();
    expect(find.text('+50'), findsOneWidget);
    await tester.tap(find.text('필터 저장'));
    await tester.pumpAndSettle();
    expect(result()!.mix, const ToneMix(contrast: 0.5));
  });

  testWidgets('흑백 사진이면 색감 대신 흑백 정도만 고른다', (tester) async {
    await open(tester, [toneSample(1, grade: greyGrade)]);

    expect(find.text('흑백'), findsOneWidget);
    expect(find.byKey(const ValueKey('tone-slider-color')), findsNothing);
    expect(slider(tester, 'saturation').max, 1);
  });

  testWidgets('저장한 필터를 다시 열면 담았던 정도에서 이어진다', (tester) async {
    const mix = ToneMix(light: 0.6, color: 1.2, warmth: 0.3);
    final tone =
        ReferenceTone.fromBytes(ReferenceTone.estimate(warm(3)).toBytes())!;
    final result = await open(tester, const [],
        page: ToneStudioPage(tone: tone, mix: mix, saveLabel: '바꾼 톤 저장'));

    expect(find.text('사진 쓰임'), findsNothing);
    expect(slider(tester, 'light').value, 0.6);
    expect(slider(tester, 'color').value, 1.2);
    await tester.tap(find.text('바꾼 톤 저장'));
    await tester.pumpAndSettle();
    expect(result()!.mix, mix);
  });

  ui.Image? shownIn(WidgetTester tester, Finder area) {
    final found = find.descendant(of: area, matching: find.byType(RawImage));
    return found.evaluate().isEmpty
        ? null
        : tester.widget<RawImage>(found.first).image;
  }

  Future<double> warmth(WidgetTester tester, ui.Image image) async {
    final data = await tester
        .runAsync(() => image.toByteData(format: ui.ImageByteFormat.rawRgba));
    final pixels = data!.buffer.asUint8List();
    var sum = 0;
    for (var i = 0; i < pixels.length; i += 4) {
      sum += pixels[i] - pixels[i + 2];
    }
    return sum / (pixels.length / 4);
  }

  testWidgets('미리보기는 톤을 입혀 보여 주고 누르는 동안 원본으로 돌아간다', (tester) async {
    await open(tester, warm(1));
    slider(tester, 'level').onChanged!(2);
    final sample = find.byKey(const ValueKey('tone-photo-0'));
    await waitFor(tester, () => shownIn(tester, sample) != null);
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }

    final page = find.byType(ToneStudioPage);
    final filtered = await warmth(tester, shownIn(tester, page)!);
    final small = await warmth(tester, shownIn(tester, sample)!);
    final gesture = await tester.startGesture(const Offset(195, 200));
    await tester.pump();
    expect(find.text('원본'), findsOneWidget);
    final original = await warmth(tester, shownIn(tester, page)!);
    await gesture.up();
    await tester.pump();
    expect(find.text('누르고 있으면 원본'), findsOneWidget);

    expect(filtered, greaterThan(original + 5));
    expect(small, closeTo(filtered, 6), reason: '띠의 사진에도 같은 톤이 입혀진다');
  });

  testWidgets('최근 사진을 누르면 그 사진을 크게 보고 결과에도 쓴다', (tester) async {
    final asked = <String>[];
    final samples = warm(1);
    final result = await open(
      tester,
      samples,
      page: ToneStudioPage(
        tone: ReferenceTone.estimate(samples),
        referencePaths: paths.take(1).toList(),
        samples: samples,
        recentPhotos: [
          for (final id in ['a', 'gone'])
            RecentPhotoItem(
              assetId: id,
              thumbnailBytes:
                  Uint8List.fromList(img.encodePng(toneScene(2, size: 24))),
            ),
        ],
        resolvePhoto: (id) async {
          asked.add(id);
          return id == 'gone' ? null : paths[2];
        },
      ),
    );
    final recent = find.byKey(const ValueKey('tone-photo-1'));
    final gone = find.byKey(const ValueKey('tone-photo-2'));
    await waitFor(tester, () => gone.evaluate().isNotEmpty);

    await tester.tap(gone);
    await waitFor(tester,
        () => find.text('이 사진을 열지 못했어요. 다른 사진을 골라 주세요.').evaluate().isNotEmpty);

    await tester.tap(recent);
    await waitFor(tester, () {
      final image = shownIn(tester, find.byType(ToneStudioPage));
      return image != null && image.width == 48;
    });
    expect(asked, ['gone', 'a']);

    await tester.tap(find.text('필터 저장'));
    await tester.pumpAndSettle();
    expect(result()!.previewPath, paths[2]);
  });
}
