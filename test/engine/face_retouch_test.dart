import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:memoria/engine/face_retouch.dart';

/// 예시 사진(실제 인물이 아닌 만들어 낸 얼굴)과, 거기서 찾은 얼굴 점.
final _photo = img
    .decodeImage(File('test/fixtures/people_face.jpg').readAsBytesSync())!
    .convert(numChannels: 4);
final _points = Float32List.fromList([
  for (final value
      in jsonDecode(File('test/fixtures/people_face.json').readAsStringSync())
          as List)
    (value as num).toDouble(),
]);

math.Point<double> _at(int index) => math.Point(
    _points[index * 2] * _photo.width, _points[index * 2 + 1] * _photo.height);

math.Point<double> _between(int a, int b, double t) =>
    _at(a) + (_at(b) - _at(a)) * t;

final _width = _at(234).distanceTo(_at(454));

img.Image _apply(FaceRetouch retouch, [img.Image? photo]) =>
    retouchFaces(photo ?? _photo, [_points], retouch);

double _difference(
    img.Image a, img.Image b, math.Point<double> center, double radius) {
  var sum = 0.0, count = 0;
  for (var y = (center.y - radius).round(); y <= center.y + radius; y++) {
    for (var x = (center.x - radius).round(); x <= center.x + radius; x++) {
      final p = a.getPixel(x, y), q = b.getPixel(x, y);
      sum += (p.r - q.r).abs() + (p.g - q.g).abs() + (p.b - q.b).abs();
      count += 3;
    }
  }
  return sum / count;
}

/// 양옆의 평균과 다른 정도. 얼굴의 완만한 명암은 빼고 피부결만 잰다.
double _roughness(img.Image image, math.Point<double> center, double radius) {
  var sum = 0.0, count = 0;
  for (var y = (center.y - radius).round(); y <= center.y + radius; y++) {
    for (var x = (center.x - radius).round(); x <= center.x + radius; x++) {
      sum += (image.getPixel(x, y).g * 2 -
              image.getPixel(x - 3, y).g -
              image.getPixel(x + 3, y).g)
          .abs();
      count++;
    }
  }
  return sum / count;
}

void main() {
  // 눈 아래 볼. 잡티가 없는 평평한 피부다.
  final cheeks = [_between(205, 50, 0.5), _between(425, 280, 0.5)];

  test('세기가 0이거나 얼굴이 없으면 사진을 그대로 돌려준다', () {
    expect(_apply(const FaceRetouch()), same(_photo));
    expect(retouchFaces(_photo, const [], const FaceRetouch(slim: 1)),
        same(_photo));
  });

  test('잡티 자리는 깨끗한 피부로 돌아오고 둘레는 그대로다', () {
    final spotted = _photo.clone();
    final radius = (_width * 0.012).round();
    for (final cheek in cheeks) {
      img.fillCircle(spotted,
          x: cheek.x.round(),
          y: cheek.y.round(),
          radius: radius,
          color: img.ColorRgba8(150, 62, 55, 255),
          antialias: true);
    }
    final healed = _apply(const FaceRetouch(blemish: 1), spotted);
    for (final cheek in cheeks) {
      final before = _difference(spotted, _photo, cheek, radius.toDouble());
      final after = _difference(healed, _photo, cheek, radius.toDouble());
      expect(before, greaterThan(20));
      expect(after, lessThan(before * 0.15));
    }
  });

  test('피부결은 고르게 하되 눈과 입술은 건드리지 않는다', () {
    final out = _apply(
        const FaceRetouch(smooth: 1, blemish: 1, brighten: 0.5, glow: 0.5));
    final forehead = _at(151);
    final before = _roughness(_photo, forehead, _width * 0.06);
    final after = _roughness(out, forehead, _width * 0.06);
    expect(after, lessThan(before * 0.85));
    // 결이 모두 사라지면 인형처럼 보인다.
    expect(after, greaterThan(before * 0.2));
    for (final feature in [
      _between(33, 133, 0.5),
      _between(263, 362, 0.5),
      _between(13, 17, 0.6),
    ]) {
      expect(_difference(out, _photo, feature, _width * 0.02), lessThan(1.5));
    }
  });

  test('갸름하게는 턱선만 안쪽으로 옮기고 눈과 코는 제자리에 둔다', () {
    final out = _apply(const FaceRetouch(slim: 1));
    // 턱선을 가로지르는 줄에서 얼굴과 머리카락이 만나는 자리를 견준다.
    final jaw = _at(172), middle = _at(152);
    final inward = (middle.x - jaw.x).sign;
    double matchedShift() {
      var best = double.infinity, bestShift = 0;
      for (var shift = 0; shift < _width * 0.12; shift++) {
        var sum = 0.0;
        for (var dy = -6; dy <= 6; dy++) {
          for (var dx = -10; dx <= 10; dx++) {
            final y = jaw.y.round() + dy, x = jaw.x.round() + dx;
            sum += (_photo.getPixel(x, y).r -
                    out.getPixel(x + (shift * inward).round(), y).r)
                .abs();
          }
        }
        if (sum < best) (best, bestShift) = (sum, shift);
      }
      return bestShift / _width;
    }

    expect(matchedShift(), inInclusiveRange(0.02, 0.08));
    for (final still in [_at(1), _between(33, 133, 0.5), _at(10)]) {
      // 눈동자처럼 또렷한 곳은 반 점만 움직여도 값이 조금 달라진다.
      expect(_difference(out, _photo, still, _width * 0.02), lessThan(6));
    }
  });

  test('눈 크게는 눈 둘레만 바꾼다', () {
    final out = _apply(const FaceRetouch(eyes: 1));
    expect(_difference(out, _photo, _at(33), _width * 0.03), greaterThan(2));
    for (final still in [_at(1), _at(152), cheeks.first]) {
      expect(_difference(out, _photo, still, _width * 0.02), lessThan(0.5));
    }
  });

  test('얼굴에서 먼 배경은 한 점도 바뀌지 않는다', () {
    final out = _apply(const FaceRetouch(
        smooth: 1, blemish: 1, brighten: 1, slim: 1, eyes: 1, glow: 1));
    expect(out.getPixel(3, 3), _photo.getPixel(3, 3));
    expect((out.width, out.height), (_photo.width, _photo.height));
  });

  test('큰 사진으로 저장해도 화면에서 본 것과 같다', () {
    const retouch =
        FaceRetouch(smooth: 0.8, blemish: 1, brighten: 0.5, slim: 0.8);
    final large = img.copyResize(_photo,
        width: _photo.width * 2, interpolation: img.Interpolation.linear);
    final saved = img.copyResize(_apply(retouch, large),
        width: _photo.width, interpolation: img.Interpolation.average);
    final shown = _apply(retouch);
    for (final place in [...cheeks, _at(152), _at(172), _at(1)]) {
      expect(_difference(saved, shown, place, _width * 0.05), lessThan(3));
    }
  });

  test('사진 끝에 걸린 얼굴과 아주 작은 얼굴에서도 멈추지 않는다', () {
    const all = FaceRetouch(
        smooth: 1, blemish: 1, brighten: 1, slim: 1, eyes: 1, glow: -1);
    final edge = Float32List.fromList([
      for (var i = 0; i < _points.length; i++)
        i.isEven ? _points[i] - 0.45 : _points[i] + 0.4,
    ]);
    retouchFaces(_photo, [edge], all);
    for (final size in [12, 40, 90]) {
      final small = img.copyResize(_photo, width: size);
      final out = retouchFaces(small, [_points], all);
      expect((out.width, out.height), (small.width, small.height));
    }
    retouchFaces(_photo, [Float32List(936)], all);
  });
}
