import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memoria/features/create_filter/create_filter_services.dart';
import 'package:photo_manager/photo_manager.dart';

void main() {
  late Directory folder;
  late File jpeg, heic, saved;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('recent_photo');
    File write(String name, List<int> bytes) =>
        File('${folder.path}/$name')..writeAsBytesSync(bytes);
    jpeg = write('original.jpg', const [0xFF, 0xD8, 0xFF, 0xE1]);
    heic = write('original.heic', const [0, 0, 0, 24, 0x66, 0x74]);
    saved = write('saved_again.jpg', const [0xFF, 0xD8, 0xFF, 0xE0]);
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    folder.deleteSync(recursive: true);
  });

  test('iOS에서 JPEG 사진은 촬영 기록이 남은 원본을 받는다', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(await openableFile(_Photo('image/jpeg', jpeg, saved)), jpeg);
  });

  test('iOS에서 HEIC와 RAW는 앱이 열 수 있게 다시 저장한 사진을 받는다', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(await openableFile(_Photo('image/heic', heic, saved)), saved);
    expect(await openableFile(_Photo('image/x-adobe-dng', heic, saved)), saved);
  });

  test('사진 앱에서 편집해 형식이 바뀐 사진과 받지 못한 원본도 열 수 있다', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(await openableFile(_Photo('image/jpeg', heic, saved)), saved);
    expect(await openableFile(_Photo('image/jpeg', null, saved)), saved);
  });

  test('Android가 주는 파일은 이미 원본이라 그대로 쓴다', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(await openableFile(_Photo('image/jpeg', jpeg, saved)), saved);
  });
}

class _Photo extends AssetEntity {
  final String mime;
  final File? original;
  final File savedAgain;

  _Photo(this.mime, this.original, this.savedAgain)
      : super(id: 'photo', typeInt: 1, width: 4, height: 3);

  @override
  Future<String?> get mimeTypeAsync async => mime;

  @override
  Future<File?> get originFile async => original;

  @override
  Future<File?> get file async => savedAgain;
}
