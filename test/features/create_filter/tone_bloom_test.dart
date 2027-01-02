import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:memoria/core/l10n/strings.dart';
import 'package:memoria/features/create_filter/tone_bloom.dart';

void main() {
  late Directory folder;
  late String source, preview;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('memoria-bloom-');
    String save(String name, int red) {
      final file = File('${folder.path}/$name.png')
        ..writeAsBytesSync(img.encodePng(
            img.Image(width: 8, height: 8)..clear(img.ColorRgb8(red, 90, 60))));
      return file.path;
    }

    source = save('source', 40);
    preview = save('preview', 220);
  });
  tearDown(() => folder.deleteSync(recursive: true));

  Future<void> show(
    WidgetTester tester, {
    required bool made,
    bool still = false,
    ScrollController? scroll,
  }) {
    return tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: still),
        child: Scaffold(
          body: SingleChildScrollView(
            controller: scroll,
            child: Column(children: [
              ToneBloom(
                sample: FileImage(File(source)),
                photoPaths: [source, preview],
                colors: const [Colors.red, Colors.blue, Colors.green],
                progress: () => 0.5,
                result: made ? (source: source, preview: preview) : null,
              ),
              const SizedBox(height: 900),
            ]),
          ),
        ),
      ),
    ));
  }

  Finder shown(String path) => find.byWidgetPredicate(
      (widget) => widget is Image && widget.image == ToneBloom.picture(path));

  testWidgets('만드는 동안 문질러도 화면이 밀리지 않고, 다 만들면 결과로 이어진다', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await show(tester, made: false, scroll: scroll);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(S.get('create.rub')), findsOneWidget);

    final hand =
        await tester.startGesture(tester.getCenter(find.byType(ToneBloom)));
    for (var i = 0; i < 12; i++) {
      await hand.moveBy(const Offset(6, -14));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(scroll.offset, 0);
    expect(tester.takeException(), isNull);

    // 손가락을 댄 채로 끝나도 결과가 나오고, 움직임은 멈춘다.
    await show(tester, made: true, scroll: scroll);
    await hand.up();
    await tester.pumpAndSettle();
    expect(shown(preview), findsOneWidget);
    expect(find.text(S.get('tone.hold')), findsOneWidget);

    final hold =
        await tester.startGesture(tester.getCenter(find.byType(ToneBloom)));
    await tester.pump();
    expect(shown(preview), findsNothing);
    expect(find.text(S.get('tone.original')), findsOneWidget);
    await hold.up();
    await tester.pump();
    expect(shown(preview), findsOneWidget);
  });

  testWidgets('동작 줄이기에서는 움직이지 않고 결과만 바꿔 보여 준다', (tester) async {
    await show(tester, made: false, still: true);
    await tester.pumpAndSettle();
    expect(find.text(S.get('create.rub')), findsNothing);

    await show(tester, made: true, still: true);
    await tester.pump();
    expect(shown(preview), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
