import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../../engine/color_profile.dart';

/// 기기의 디코더로 줄여서 연 사진. 큰 사진도 빨리 열리고 HEIC도 읽는다. 색은 sRGB로 맞춘다.
///
/// `dart:ui`를 쓰므로 화면을 그리는 isolate에서만 부를 수 있다. 실제 디코딩은 엔진의 다른
/// 스레드에서 해 화면이 멈추지 않는다.
class PhotoPixels {
  final Uint8List rgba;
  final int width;
  final int height;

  const PhotoPixels({
    required this.rgba,
    required this.width,
    required this.height,
  });

  /// 긴 변이 [longestSide]를 넘지 않게 연다. 읽을 수 없는 파일이면 예외를 던진다.
  ///
  /// [onlyByHalves]면 2분의 1, 4분의 1처럼 반씩만 줄인다. 다른 비율로 줄이면 이웃한 화소가 섞여
  /// 입자가 실제보다 옅어 보인다.
  static Future<PhotoPixels> decode(
    Uint8List bytes, {
    required int longestSide,
    bool onlyByHalves = false,
  }) async {
    final (profile, file) = ColorProfile.detach(bytes);
    final codec = await ui.instantiateImageCodecWithSize(
      await ui.ImmutableBuffer.fromUint8List(file),
      getTargetSize: (width, height) {
        if (width <= longestSide && height <= longestSide) {
          return ui.TargetImageSize(width: width, height: height);
        }
        if (onlyByHalves) {
          var part = 2;
          while (width > longestSide * part || height > longestSide * part) {
            part *= 2;
          }
          return ui.TargetImageSize(
              width: width ~/ part, height: height ~/ part);
        }
        return width > height
            ? ui.TargetImageSize(width: longestSide)
            : ui.TargetImageSize(height: longestSide);
      },
    );
    try {
      final image = (await codec.getNextFrame()).image;
      try {
        final data =
            await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
        if (data == null) throw StateError('Photo pixels are unavailable.');
        final rgba =
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
        if (profile != null && !profile.isSrgb) {
          profile.convert(rgba, channels: 4);
        }
        return PhotoPixels(
            rgba: rgba, width: image.width, height: image.height);
      } finally {
        image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }

  /// 화면에 그릴 이미지. [pixels]를 주면 크기만 같은 다른 화소로 만든다.
  Future<ui.Image> toImage([Uint8List? pixels]) {
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
        pixels ?? rgba, width, height, ui.PixelFormat.rgba8888, done.complete);
    return done.future;
  }
}
