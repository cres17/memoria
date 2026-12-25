import 'dart:math' as math;

import 'package:image/image.dart' as img;
import 'package:memoria/engine/reference_tone.dart';
import 'package:memoria/engine/tone_filter.dart';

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

ReferenceToneSample toneSample(int seed, {Grade grade = plainGrade}) =>
    ReferenceToneSample.fromImage(toneScene(seed, grade: grade));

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
