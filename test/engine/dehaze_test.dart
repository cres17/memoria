import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:memoria/engine/dehaze.dart';

/// 왼쪽은 어두운 건물, 오른쪽은 밝은 벽. [haze]만큼 회색 안개가 낀다.
img.Image _scene(double haze, {int width = 120, int height = 80}) {
  final image = img.Image(width: width, height: height, numChannels: 4);
  for (final pixel in image) {
    final dark = (pixel.x * 12 ~/ width).isEven;
    final sky = pixel.y < height / 4;
    final color = sky
        ? const [200, 212, 226]
        : dark
            ? const [30, 46, 28]
            : const [170, 96, 60];
    final t = sky ? 0.1 : 1 - haze;
    num mix(int c) => color[c] * t + 222 * (1 - t);
    pixel.setRgba(mix(0), mix(1), mix(2), 255);
  }
  return image;
}

double _error(img.Image a, img.Image b) {
  var sum = 0.0;
  for (final pixel in a) {
    if (pixel.y < a.height / 3) continue;
    final other = b.getPixel(pixel.x, pixel.y);
    sum += (pixel.r - other.r).abs() +
        (pixel.g - other.g).abs() +
        (pixel.b - other.b).abs();
  }
  return sum / (a.width * a.height * 2);
}

void main() {
  test('안개 낀 사진을 맑은 사진에 가깝게 되돌린다', () {
    final clear = _scene(0), hazy = _scene(0.55);
    final cleaned = applyDehaze(hazy, 100);
    expect(_error(cleaned, clear), lessThan(_error(hazy, clear) * 0.6));
  });

  test('0이면 그대로이고, 값을 올릴수록 더 걷힌다', () {
    final clear = _scene(0), hazy = _scene(0.55);
    expect(identical(applyDehaze(hazy, 0), hazy), isTrue);
    final errors = [
      for (final amount in [0.0, 40.0, 100.0])
        _error(applyDehaze(hazy, amount), clear),
    ];
    expect(errors[1], lessThan(errors[0]));
    expect(errors[2], lessThan(errors[1]));
  });

  test('큰 사진도 미리보기와 같은 만큼 걷는다', () {
    final small = applyDehaze(_scene(0.5, width: 240, height: 160), 80);
    final large = applyDehaze(_scene(0.5, width: 960, height: 640), 80);
    var worst = 0.0;
    for (final (x, y) in const [(0.3, 0.6), (0.62, 0.8), (0.8, 0.5)]) {
      final a = small.getPixel((240 * x).round(), (160 * y).round());
      final b = large.getPixel((960 * x).round(), (640 * y).round());
      worst = math.max(worst, (a.g - b.g).abs().toDouble());
    }
    expect(worst, lessThan(6));
  });

  test('투명한 곳과 아주 작은 사진도 다룬다', () {
    final tiny = img.Image(width: 2, height: 1, numChannels: 4)
      ..setPixelRgba(0, 0, 200, 200, 210, 0)
      ..setPixelRgba(1, 0, 20, 30, 10, 255);
    final out = applyDehaze(tiny, 100);
    expect(out.getPixel(0, 0).a, 0);
    expect(out.getPixel(1, 0).a, 255);
  });
}
