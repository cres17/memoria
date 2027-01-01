import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:memoria/engine/camera_texture.dart';
import 'package:memoria/engine/custom_lut_core.dart';
import 'package:memoria/engine/filter_code.dart';
import 'package:memoria/engine/reference_tone.dart';

import 'support/tone_fixtures.dart';

List<double> _values(Uint8List lut) {
  final data = ByteData.sublistView(lut);
  return [
    for (var i = 0; i < customLutDim * customLutDim * customLutDim * 3; i++)
      halfToFloat(data.getUint16(i * 2, Endian.little)).clamp(0.0, 1.0),
  ];
}

/// 평균 차이와, 차이가 큰 쪽 1%의 경계(0~255 기준).
(double, double) _gap(Uint8List a, Uint8List b) {
  final x = _values(a), y = _values(b);
  final gaps = [for (var i = 0; i < x.length; i++) (x[i] - y[i]).abs() * 255];
  final mean = gaps.reduce((a, b) => a + b) / gaps.length;
  gaps.sort();
  return (mean, gaps[(gaps.length * 0.99).floor()]);
}

Uint8List _tone(List<ReferenceToneSample> samples) => constrainCustomLut(
        ReferenceTone.estimate(samples).look(const ToneMix()).buildLut())
    .bytes;

void main() {
  test('사진으로 만든 필터를 글자로 보냈다 받아도 눈에 띄는 차이가 없다', () {
    final lut = _tone([toneSample(1, grade: warmGrade)]);
    final code = encodeFilterCode(name: '저녁 산책', intensity: 0.85, lut: lut)!;
    final shared = decodeFilterCode(code)!;
    final (mean, tail) = _gap(lut, shared.lut);
    // ignore: avoid_print
    print('FILTER_CODE tone ${code.length}자 평균 $mean 상위1% $tail');
    expect(shared.name, '저녁 산책');
    expect(shared.intensity, closeTo(0.85, 0.005));
    expect(mean, lessThan(1.5));
    expect(tail, lessThan(10));
    expect(code.length, lessThan(9000));
  });

  test('들어 있는 필터처럼 굴곡이 많아도 옮길 수 있다', () {
    for (final name in ['fuji_velvia', 'fuji_classic_chrome', 'leica_m8']) {
      // 앱이 만드는 필터처럼 안전 검사를 거친 것으로 견준다.
      final lut =
          constrainCustomLut(File('assets/luts/$name.bin').readAsBytesSync())
              .bytes;
      final code = encodeFilterCode(name: name, intensity: 1, lut: lut)!;
      final (mean, tail) = _gap(lut, decodeFilterCode(code)!.lut);
      // ignore: avoid_print
      print('FILTER_CODE $name ${code.length}자 평균 $mean 상위1% $tail');
      expect(mean, lessThan(1.5), reason: name);
      expect(code.length, lessThan(14000), reason: name);
    }
  });

  test('질감도 함께 옮긴다', () {
    final texture = CameraTexture.fromValues(
        [for (var i = 0; i < CameraTexture.valueCount; i++) i / 50]);
    final lut = texture.attachTo(buildIdentityCustomLut(), 1.3);
    final code = encodeFilterCode(name: 'a', intensity: 1, lut: lut)!;
    final (look, amount) =
        CameraTexture.attachedTo(decodeFilterCode(code)!.lut)!;
    expect(amount, closeTo(1.3, 1e-6));
    for (final (i, value) in look.toValues().indexed) {
      expect(value, closeTo(texture.toValues()[i], 1e-6));
    }
  });

  test('흑백 필터는 안전 검사에서 옅어지지 않는다', () {
    final tone = ReferenceTone.estimate([toneSample(1, grade: greyGrade)]);
    final lut = constrainCustomLut(tone.look(const ToneMix()).buildLut(),
            monochrome: true)
        .bytes;
    final code =
        encodeFilterCode(name: '흑백', intensity: 1, lut: lut, monochrome: true)!;
    expect(_gap(lut, decodeFilterCode(code)!.lut).$1, lessThan(1.5));
  });

  test('앞뒤에 다른 글이 있거나 줄이 바뀌어도 코드를 찾는다', () {
    final code = encodeFilterCode(
        name: '바다', intensity: 1, lut: buildIdentityCustomLut())!;
    final broken = code.replaceAllMapped(
        RegExp('(MEMORIA1:.{10})'), (match) => '${match[1]}\n ');
    expect(decodeFilterCode('이 필터 써 봐!\n$broken\n어때?')!.name, '바다');
  });

  test('잘리거나 바뀐 코드, 아무 글이나 받으면 필터로 읽지 않는다', () {
    final code = encodeFilterCode(
        name: '바다', intensity: 1, lut: buildIdentityCustomLut())!;
    final middle = code.length ~/ 2;
    for (final text in [
      '',
      '안녕하세요',
      'MEMORIA1:;',
      'MEMORIA1:abcd;',
      code.substring(0, middle),
      '${code.substring(0, middle)};',
      '${code.substring(0, 20)}${code[20] == 'A' ? 'B' : 'A'}${code.substring(21)}',
      'MEMORIA1:${'A' * 30000};',
    ]) {
      expect(decodeFilterCode(text), isNull,
          reason: text.substring(0, math.min(text.length, 30)));
    }
  });
}
