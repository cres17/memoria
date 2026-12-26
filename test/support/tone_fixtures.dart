import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:memoria/engine/color_utils.dart';
import 'package:memoria/engine/reference_tone.dart';
import 'package:memoria/engine/reference_tone_prior.dart';
import 'package:memoria/engine/reference_tone_prior_data.dart';
import 'package:memoria/engine/tone_filter.dart';
import 'package:memoria/engine/tone_transport.dart';

typedef Grade = List<double> Function(double r, double g, double b);

List<double> plainGrade(double r, double g, double b) => [r, g, b];
List<double> warmGrade(double r, double g, double b) =>
    [0.10 + r * 0.9, 0.05 + g * 0.86, b * 0.68];
List<double> greyGrade(double r, double g, double b) =>
    List.filled(3, 0.3 * r + 0.59 * g + 0.11 * b);

/// 여러 색과 밝기가 섞인 장면에 [grade]를 입힌 사진. [seed]가 다르면 다른 장면이다.
img.Image toneScene(int seed, {Grade grade = plainGrade, int size = 96}) {
  final random = math.Random(seed);
  final tints = List.generate(
      16, (_) => List.generate(3, (_) => random.nextDouble() * 0.36 - 0.18));
  final image = img.Image(width: size, height: size);
  int to8(double value) => (value * 255).round().clamp(0, 255);
  for (final pixel in image) {
    final light = 0.1 + 0.8 * (pixel.x + pixel.y) / (2 * size);
    final tint = tints[(pixel.y * 4 ~/ size) * 4 + pixel.x * 4 ~/ size];
    final [r, g, b] = grade(
      (light + tint[0]).clamp(0.0, 1.0),
      (light + tint[1]).clamp(0.0, 1.0),
      (light + tint[2]).clamp(0.0, 1.0),
    );
    pixel.setRgb(to8(r), to8(g), to8(b));
  }
  return image;
}

/// 앱에 들어 있는 실제 사진을 [look]으로 찍은 것처럼 바꾼 것. 합성한 장면은 센 보정을 한 사진처럼
/// 보여서 카메라 톤을 시험할 때는 이 사진을 쓴다.
img.Image photoShotWith(CameraLook look) {
  final image = img.copyResize(
    img.decodeJpg(File('assets/images/summer_sapporo.jpg').readAsBytesSync())!,
    width: 320,
    interpolation: img.Interpolation.average,
  );
  if (look == CameraLook.standard) return image;

  const size = toneNodes * 3;
  final change = Float64List(size);
  for (var i = 0; i < size; i++) {
    change[i] =
        kCameraLookChanges[(look.index - 1) * size + i] * kCameraLookStep;
  }
  int to8(double value) => (value * 255).round().clamp(0, 255);
  for (final pixel in image) {
    final lab =
        rgbToOklab(RgbColor(pixel.r / 255, pixel.g / 255, pixel.b / 255));
    final (dl, da, db) = readToneGrid(change, lab.l, lab.a, lab.b);
    final color = oklabToRgb(OklabColor(lab.l + dl, lab.a + da, lab.b + db));
    pixel.setRgb(to8(color.r), to8(color.g), to8(color.b));
  }
  return image;
}

/// 카메라가 원본에 [look]이라고 적어 둔 사진.
ReferenceToneSample recordedSample(CameraLook look) =>
    ReferenceToneSample.fromImage(photoShotWith(look), recordedLook: look);

ReferenceToneSample toneSample(int seed, {Grade grade = plainGrade}) =>
    ReferenceToneSample.fromImage(toneScene(seed, grade: grade));

/// 후지필름 카메라가 덧붙이는 촬영 정보. [film]은 필름 시뮬레이션, [color]는 색 농도 칸의 값이다.
Uint8List fujifilmNote({int? film, int? color}) {
  final entries = [
    if (color != null) (0x1003, color),
    if (film != null) (0x1401, film),
  ];
  final data = ByteData(12 + 2 + entries.length * 12 + 4);
  for (final (i, unit) in 'FUJIFILM'.codeUnits.indexed) {
    data.setUint8(i, unit);
  }
  data
    ..setUint32(8, 12, Endian.little)
    ..setUint16(12, entries.length, Endian.little);
  for (final (i, (tag, value)) in entries.indexed) {
    final at = 14 + i * 12;
    data
      ..setUint16(at, tag, Endian.little)
      ..setUint16(at + 2, 3, Endian.little)
      ..setUint32(at + 4, 1, Endian.little)
      ..setUint16(at + 8, value, Endian.little);
  }
  return data.buffer.asUint8List();
}

/// 촬영 정보에 [film]이 적힌 후지필름 원본 JPEG.
Uint8List fujifilmJpeg(img.Image image, {required int film}) {
  final jpeg = img.encodeJpg(image);
  final body = [...'Exif'.codeUnits, 0, 0, ...fujifilmNote(film: film)];
  final length = body.length + 2;
  return Uint8List.fromList([
    ...jpeg.take(2),
    0xFF, 0xE1, length >> 8, length & 0xFF, //
    ...body,
    ...jpeg.skip(2),
  ]);
}

ToneFilterRequest toneRequest(
  List<img.Image> images, {
  ToneMix mix = const ToneMix(),
}) =>
    ToneFilterRequest(
      tone: ReferenceTone.estimate([
        for (final image in images) ReferenceToneSample.fromImage(image),
      ]),
      mix: mix,
      thumbnail: img.encodeJpg(images.first),
    );
