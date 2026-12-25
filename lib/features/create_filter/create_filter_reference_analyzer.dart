import 'dart:io';
import 'dart:isolate';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import '../../engine/reference_tone.dart';
import '../../engine/reference_tone_summary.dart';

class CreateFilterReferenceAnalysis {
  final List<Color> palette;
  final List<ToneTag> tags;

  /// 다른 사진들과 톤이 달라 적게 반영할 사진의 경로.
  final List<String> outlierPaths;

  /// 읽을 수 있었던 사진과 그 톤 정보. 순서가 같다.
  final List<String> readablePaths;
  final List<ReferenceToneSample> samples;

  const CreateFilterReferenceAnalysis({
    required this.palette,
    required this.tags,
    this.outlierPaths = const [],
    this.readablePaths = const [],
    this.samples = const [],
  });
}

abstract interface class CreateFilterReferenceAnalyzer {
  Future<CreateFilterReferenceAnalysis> analyze(List<String> paths);
}

/// 고른 사진 전체에서 톤을 읽는다. 필터를 만들 때와 같은 추정을 쓰므로 화면에 보이는
/// 설명과 실제 필터가 어긋나지 않는다.
class FileCreateFilterReferenceAnalyzer
    implements CreateFilterReferenceAnalyzer {
  const FileCreateFilterReferenceAnalyzer();

  @override
  Future<CreateFilterReferenceAnalysis> analyze(List<String> paths) async {
    // 큰 사진을 여러 장 여는 일이라 화면이 멈추지 않게 따로 돌린다.
    final result = await Isolate.run(() => _analyzeFiles(paths));
    return CreateFilterReferenceAnalysis(
      palette: [
        for (final (r, g, b) in result.palette) Color.fromARGB(255, r, g, b),
      ],
      tags: result.tags,
      outlierPaths: result.outlierPaths,
      readablePaths: result.readablePaths,
      samples: result.samples,
    );
  }
}

({
  List<(int, int, int)> palette,
  List<ToneTag> tags,
  List<String> outlierPaths,
  List<String> readablePaths,
  List<ReferenceToneSample> samples,
}) _analyzeFiles(List<String> paths) {
  final samples = <ReferenceToneSample>[];
  final readable = <String>[];
  for (final path in paths) {
    final image = img.decodeImage(File(path).readAsBytesSync());
    if (image == null) continue;
    samples.add(ReferenceToneSample.fromImage(img.bakeOrientation(image)));
    readable.add(path);
  }
  if (samples.isEmpty) {
    return (
      palette: [],
      tags: [],
      outlierPaths: [],
      readablePaths: [],
      samples: [],
    );
  }

  final tone = ReferenceTone.estimate(samples);
  int to8(double value) => (value * 255).round().clamp(0, 255);
  return (
    palette: [
      for (final color in extractPalette(samples, tone.weights))
        (to8(color.r), to8(color.g), to8(color.b)),
    ],
    tags: describeTone(tone),
    outlierPaths: [for (final i in tone.outliers) readable[i]],
    readablePaths: readable,
    samples: samples,
  );
}
