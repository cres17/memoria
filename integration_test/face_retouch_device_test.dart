import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:integration_test/integration_test.dart';
import 'package:memoria/ai/models/face_finder.dart';
import 'package:memoria/engine/face_retouch.dart';

// 앱에 든 얼굴 모델을 기기에서 실제로 돌린다.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<img.Image> photo(String asset) async =>
      img.decodeImage(Uint8List.sublistView(await rootBundle.load(asset)))!;

  testWidgets('사람 사진에서 얼굴을 찾아 다듬고, 얼굴이 없는 사진에서는 찾지 않는다', (tester) async {
    final people = await photo('assets/examples/people.jpg');
    final finding = Stopwatch()..start();
    final faces = await FaceFinder.find(people);
    _report('face_find', finding);
    expect(faces, hasLength(1));
    // 코끝과 턱 끝. 사진의 얼굴 자리를 눈으로 확인한 값이다.
    final points = faces.single;
    expect((points[2], points[3]), _near(0.501, 0.644));
    expect((points[304], points[305]), _near(0.498, 0.885));

    final large = img.copyResize(people, width: 3600);
    final retouching = Stopwatch()..start();
    final out = retouchFaces(
      large,
      faces,
      const FaceRetouch(
          smooth: 0.5, blemish: 1, brighten: 0.3, slim: 0.5, eyes: 0.3),
    );
    _report('face_retouch_13mp', retouching);
    expect((out.width, out.height), (large.width, large.height));

    expect(
        await FaceFinder.find(await photo('assets/images/summer_sapporo.jpg')),
        isEmpty);
  }, timeout: const Timeout(Duration(minutes: 5)));
}

Matcher _near(double x, double y) => predicate<(double, double)>(
      (at) => (at.$1 - x).abs() < 0.03 && (at.$2 - y).abs() < 0.03,
      '($x, $y) 근처',
    );

void _report(String name, Stopwatch watch) {
  // ignore: avoid_print
  print('DEVICE_PERF $name=${watch.elapsedMilliseconds}');
}
