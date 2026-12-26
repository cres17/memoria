import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:memoria/core/utils/photo_pixels.dart';
import 'package:memoria/engine/color_profile.dart';
import 'package:memoria/engine/photo_decode.dart';

import '../../integration_test/support/heic_fixture.dart';

// 여섯 칸에 같은 색을 칠하고 Display P3와 Adobe RGB로 저장한 사진이다.
const _colors = [
  (200, 40, 40),
  (40, 160, 60),
  (40, 70, 200),
  (230, 180, 60),
  (128, 128, 128),
  (214, 160, 130),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Uint8List read(String name) =>
      File('test/fixtures/color_profile/$name').readAsBytesSync();

  void expectColors(int Function(int x, int y, int channel) at) {
    for (final (index, (r, g, b)) in _colors.indexed) {
      final x = index % 3 * 32 + 16, y = index ~/ 3 * 32 + 16;
      for (final (channel, value) in [r, g, b].indexed) {
        expect(at(x, y, channel), closeTo(value, 5),
            reason: '$index번 색의 $channel번 채널');
      }
    }
  }

  for (final name in ['display_p3.jpg', 'adobe_rgb.png']) {
    test('$name: 색 프로필을 반영해 원래 색으로 연다', () {
      final photo = decodePhoto(read(name))!;
      expect(photo.iccProfile, isNull);
      expectColors((x, y, c) => photo.getPixel(x, y)[c].toInt());
    });

    test('$name: 기기 디코더로 열어도 같은 색이다', () async {
      final photo = await PhotoPixels.decode(read(name), longestSide: 200);
      expect((photo.width, photo.height), (96, 64));
      expectColors((x, y, c) => photo.rgba[(y * photo.width + x) * 4 + c]);
    });
  }

  test('파일에서 프로필만 떼어 내고 나머지는 그대로 둔다', () {
    for (final name in ['display_p3.jpg', 'adobe_rgb.png']) {
      final file = read(name);
      final (profile, rest) = ColorProfile.detach(file);
      expect(profile!.isSrgb, isFalse);
      expect(rest.length, lessThan(file.length));

      final before = img.decodeImage(file)!, after = img.decodeImage(rest)!;
      expect(after.iccProfile, isNull);
      expect(after.toUint8List(), before.toUint8List());
      final (none, same) = ColorProfile.detach(rest);
      expect(none, isNull);
      expect(same, rest);
    }
    final other = Uint8List.fromList(List.generate(64, (i) => i));
    expect(ColorProfile.detach(other), (null, other));
    // 중간에 잘린 파일에서도 멈추거나 예외를 던지지 않는다.
    for (final file in [
      read('display_p3.jpg'),
      read('adobe_rgb.png'),
      buildP3Heic(),
    ]) {
      for (var length = 0; length < file.length; length += 7) {
        ColorProfile.detach(Uint8List.sublistView(file, 0, length));
      }
    }
  });

  test('HEIC는 상자의 자리를 지키며 프로필만 가린다', () {
    final file = buildP3Heic();
    final (profile, rest) = ColorProfile.detach(file);
    expect(profile!.isSrgb, isFalse);
    expect(rest, hasLength(file.length));
    final changed = [
      for (var i = 0; i < file.length; i++)
        if (file[i] != rest[i]) i,
    ];
    final name = String.fromCharCodes(file).indexOf('colr');
    expect(changed, everyElement(inInclusiveRange(name, name + 3)));
    expect(String.fromCharCodes(rest, name, name + 4), 'free');
    expect(ColorProfile.detach(rest).$1, isNull);
  });

  test('읽지 못하는 프로필은 떼지 않고 디코더에 맡긴다', () {
    final file = buildP3Heic();
    file[String.fromCharCodes(file).indexOf('acsp')] = 0;
    final (profile, rest) = ColorProfile.detach(file);
    expect(profile, isNull);
    expect(rest, same(file));
  });

  test('프로필이 없거나 읽을 수 없으면 화소를 건드리지 않는다', () {
    final plain = img.Image(width: 2, height: 1)
      ..setPixelRgb(0, 0, 200, 40, 40);
    expect(convertToSrgb(plain), same(plain));

    final broken = img.Image.from(plain)
      ..iccProfile = img.IccProfile(
          'broken', img.IccProfileCompression.none, Uint8List(200));
    expect(convertToSrgb(broken).getPixel(0, 0).r, 200);

    // 태그가 가리키는 곳이 잘려 나간 프로필
    final cut = img.decodeImage(read('display_p3.jpg'))!;
    cut.iccProfile = img.IccProfile('cut', img.IccProfileCompression.none,
        cut.iccProfile!.decompressed().sublist(0, 260));
    final before = cut.getPixel(16, 16).r;
    expect(convertToSrgb(cut).getPixel(16, 16).r, before);
  });

  test('큰 사진은 비율을 지키며 줄여서 연다', () async {
    final bytes = img.encodeJpg(img.Image(width: 300, height: 120));
    final photo = await PhotoPixels.decode(bytes, longestSide: 100);
    expect((photo.width, photo.height), (100, 40));
    await expectLater(
      PhotoPixels.decode(Uint8List.fromList([1, 2, 3]), longestSide: 100),
      throwsA(anything),
    );
  });
}
