import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:memoria/engine/camera_look.dart';
import 'package:memoria/features/create_filter/create_filter_reference_analyzer.dart';

import '../../support/tone_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;
  String at(String name) => '${directory.path}/$name.jpg';
  Future<void> write(String name, int seed) =>
      File(at(name)).writeAsBytes(img.encodeJpg(toneScene(seed)));

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('memoria-analyzer-');
    await write('first', 1);
    await write('second', 2);
  });
  tearDown(() => directory.delete(recursive: true));

  test('사진을 더 골라도 앞에서 읽은 사진은 다시 열지 않는다', () async {
    final analyzer = FileCreateFilterReferenceAnalyzer();
    final one = await analyzer.analyze([at('first')]);
    await File(at('first')).delete();
    final two = await analyzer.analyze([at('first'), at('second')]);

    expect(two.readablePaths, [at('first'), at('second')]);
    expect(two.samples.first, same(one.samples.single));
    expect(two.thumbnail, same(one.thumbnail));
    expect(two.tone!.weights, [0.5, 0.5]);
    expect(two.unreadableCount, 0);
  });

  test('뺀 사진은 잊고, 열지 못한 사진은 다시 열어 본다', () async {
    final analyzer = FileCreateFilterReferenceAnalyzer();
    await analyzer.analyze([at('first')]);
    await analyzer.analyze([at('second')]);
    await File(at('first')).delete();

    final missing = await analyzer.analyze([at('first'), at('second')]);
    expect(missing.readablePaths, [at('second')]);
    expect(missing.unreadableCount, 1);

    await write('first', 3);
    final again = await analyzer.analyze([at('first'), at('second')]);
    expect(again.readablePaths, [at('first'), at('second')]);
    expect(again.unreadableCount, 0);
  });

  test('원본에 적힌 카메라 톤은 사진 절반 넘게 같을 때만 알려 준다', () async {
    for (final (name, look, film) in [
      ('chrome1', CameraLook.classicChrome, 0x600),
      ('chrome2', CameraLook.classicChrome, 0x600),
      ('velvia', CameraLook.velvia, 0x400),
    ]) {
      await File(at(name))
          .writeAsBytes(fujifilmJpeg(photoShotWith(look), film: film));
    }
    await File(at('plain'))
        .writeAsBytes(img.encodeJpg(photoShotWith(CameraLook.standard)));

    final analyzer = FileCreateFilterReferenceAnalyzer();
    Future<CameraLook?> look(List<String> names) async =>
        (await analyzer.analyze([for (final name in names) at(name)]))
            .cameraLook;
    expect(await look(['chrome1']), CameraLook.classicChrome);
    expect(
        await look(['chrome1', 'chrome2', 'plain']), CameraLook.classicChrome);
    expect(
        await look(['chrome1', 'chrome2', 'velvia']), CameraLook.classicChrome);
    expect(await look(['chrome1', 'velvia']), isNull);
    expect(await look(['chrome1', 'plain']), isNull);
    expect(await look(['plain']), isNull);
  });
}
