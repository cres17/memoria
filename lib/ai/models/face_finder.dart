import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_litert/native.dart';
import 'package:image/image.dart' as img;

/// 사진에서 얼굴을 찾아 얼굴마다 468개의 점을 돌려준다.
///
/// 점은 사진의 가로와 세로를 1로 본 값이고, x와 y가 번갈아 놓인다. 두 모델 모두 앱에 들어
/// 있어(합쳐서 약 1.5MB) 사진이 기기 밖으로 나가지 않는다.
/// 출처: google/mediapipe v0.8.9, Apache 2.0 (assets/models/MEDIAPIPE-LICENSE.txt)
class FaceFinder {
  static const pointCount = 468;
  static const _detectorAsset =
      'assets/models/face_detection_short_range.tflite';
  static const _meshAsset = 'assets/models/face_landmark.tflite';

  static Future<List<Float32List>> find(img.Image image) async {
    final models = [
      for (final asset in const [_detectorAsset, _meshAsset])
        Uint8List.sublistView(await rootBundle.load(asset)),
    ];
    final rgb = image.getBytes(order: img.ChannelOrder.rgb);
    final width = image.width, height = image.height;
    return Isolate.run(() => findIn(models[0], models[1], rgb, width, height));
  }

  @visibleForTesting
  static List<Float32List> findIn(
    Uint8List detectorModel,
    Uint8List meshModel,
    Uint8List rgb,
    int width,
    int height,
  ) {
    final detector = Interpreter.fromBuffer(detectorModel);
    try {
      final mesh = Interpreter.fromBuffer(meshModel);
      try {
        detector.allocateTensors();
        mesh.allocateTensors();
        final photo = _Photo(rgb, width, height);
        return _detect(detector, photo)
            .map((face) => _points(mesh, photo, face))
            .whereType<Float32List>()
            .toList();
      } finally {
        mesh.close();
      }
    } finally {
      detector.close();
    }
  }

  /// 얼굴이 크게 나온 사진은 통째로, 작게 나온 사진은 겹치는 조각으로 나눠 찾는다.
  static List<_Box> _detect(Interpreter detector, _Photo photo) {
    final long = math.max(photo.width, photo.height).toDouble();
    final found =
        _detectIn(detector, photo, photo.width / 2, photo.height / 2, long);
    for (final parts in const [2, 3]) {
      final side = long / parts * 1.25;
      final across = parts * 2 - 1;
      for (var row = 0; row < across; row++) {
        for (var column = 0; column < across; column++) {
          final x = (column + 1) / (across + 1) * photo.width;
          final y = (row + 1) / (across + 1) * photo.height;
          found.addAll(
            _detectIn(detector, photo, x, y, side).where((box) =>
                // 조각 끝에서 잘린 얼굴은 다른 조각에서 온전히 찾는다.
                (box.x - x).abs() + box.width / 2 < side * 0.49 &&
                (box.y - y).abs() + box.height / 2 < side * 0.49),
          );
        }
      }
    }
    found.sort((a, b) => b.score.compareTo(a.score));
    final kept = <_Box>[];
    for (final box in found) {
      if (kept.every((other) => !box.overlaps(other))) kept.add(box);
    }
    return kept;
  }

  static List<_Box> _detectIn(
    Interpreter detector,
    _Photo photo,
    double x,
    double y,
    double side,
  ) {
    const size = 128;
    final input = photo.sample(x, y, side, size, 0);
    for (var i = 0; i < input.length; i++) {
      input[i] = input[i] / 127.5 - 1;
    }
    detector.getInputTensor(0).data = Uint8List.sublistView(input);
    detector.invoke();
    var boxes = _floats(detector.getOutputTensor(0));
    var scores = _floats(detector.getOutputTensor(1));
    if (boxes.length < scores.length) (boxes, scores) = (scores, boxes);

    final found = <_Box>[];
    var i = 0;
    for (final (cells, anchors) in const [(16, 2), (8, 6)]) {
      for (var cell = 0; cell < cells * cells; cell++) {
        for (var k = 0; k < anchors; k++, i++) {
          final score = 1 / (1 + math.exp(-scores[i].clamp(-80.0, 80.0)));
          if (score <= 0.5) continue;
          double value(int at) => boxes[i * 16 + at] / size;
          final ax = (cell % cells + 0.5) / cells;
          final ay = (cell ~/ cells + 0.5) / cells;
          double px(int at) => x + (ax + value(at) - 0.5) * side;
          double py(int at) => y + (ay + value(at) - 0.5) * side;
          found.add(_Box(
            score,
            px(0),
            py(1),
            value(2) * side,
            value(3) * side,
            math.atan2(py(7) - py(5), px(6) - px(4)),
          ));
        }
      }
    }
    return found;
  }

  /// 한 번 찾은 점으로 얼굴을 바르게 세워 한 번 더 찾으면 기울어진 얼굴에서도 정확해진다.
  static Float32List? _points(Interpreter mesh, _Photo photo, _Box face) {
    const size = 192;
    var (x, y, angle) = (face.x, face.y, face.angle);
    var side = math.max(face.width, face.height) * 1.5;
    final at = Float64List(pointCount * 2);
    for (var pass = 0; pass < 2; pass++) {
      final input = photo.sample(x, y, side, size, angle);
      for (var i = 0; i < input.length; i++) {
        input[i] /= 255;
      }
      mesh.getInputTensor(0).data = Uint8List.sublistView(input);
      mesh.invoke();
      var points = _floats(mesh.getOutputTensor(0));
      var score = _floats(mesh.getOutputTensor(1));
      if (points.length < score.length) (points, score) = (score, points);
      // 이 모델의 점수는 시그모이드를 거치기 전 값이라 0이 절반이다.
      if (score[0] <= 0) return null;

      final cosine = math.cos(angle), sine = math.sin(angle);
      for (var i = 0; i < pointCount; i++) {
        final u = (points[i * 3] / size - 0.5) * side;
        final v = (points[i * 3 + 1] / size - 0.5) * side;
        at[i * 2] = x + u * cosine - v * sine;
        at[i * 2 + 1] = y + u * sine + v * cosine;
      }
      const rightEye = 33, leftEye = 263;
      angle = math.atan2(at[leftEye * 2 + 1] - at[rightEye * 2 + 1],
          at[leftEye * 2] - at[rightEye * 2]);
      final c = math.cos(angle), s = math.sin(angle);
      var (left, top) = (double.infinity, double.infinity);
      var (right, bottom) = (double.negativeInfinity, double.negativeInfinity);
      for (var i = 0; i < pointCount; i++) {
        final u = at[i * 2] * c + at[i * 2 + 1] * s;
        final v = -at[i * 2] * s + at[i * 2 + 1] * c;
        left = math.min(left, u);
        right = math.max(right, u);
        top = math.min(top, v);
        bottom = math.max(bottom, v);
      }
      final (u, v) = ((left + right) / 2, (top + bottom) / 2);
      x = u * c - v * s;
      y = u * s + v * c;
      side = math.max(right - left, bottom - top) * 1.5;
    }
    return Float32List.fromList([
      for (var i = 0; i < pointCount; i++) ...[
        at[i * 2] / photo.width,
        at[i * 2 + 1] / photo.height,
      ],
    ]);
  }

  static Float32List _floats(Tensor tensor) {
    final bytes = Uint8List.fromList(tensor.data);
    return bytes.buffer.asFloat32List(0, bytes.length ~/ 4);
  }
}

class _Box {
  final double score;
  final double x;
  final double y;
  final double width;
  final double height;

  /// 두 눈을 이은 선의 기울기.
  final double angle;

  const _Box(this.score, this.x, this.y, this.width, this.height, this.angle);

  bool overlaps(_Box other) {
    double shared(double a, double b, double sizeA, double sizeB) => math.max(
        0,
        math.min(a + sizeA / 2, b + sizeB / 2) -
            math.max(a - sizeA / 2, b - sizeB / 2));
    final area = shared(x, other.x, width, other.width) *
        shared(y, other.y, height, other.height);
    final mine = width * height, others = other.width * other.height;
    return area / (mine + others - area) >= 0.3 ||
        area / math.min(mine, others) >= 0.6;
  }
}

class _Photo {
  final Uint8List rgb;
  final int width;
  final int height;

  const _Photo(this.rgb, this.width, this.height);

  /// ([cx], [cy])를 가운데로 하고 한 변이 [side]인 네모를 [size]칸으로 읽는다. 네모는 [angle]만큼
  /// 기울일 수 있고, 사진 밖은 검게 둔다.
  Float32List sample(
      double cx, double cy, double side, int size, double angle) {
    // 많이 줄일 때는 한 칸을 여러 번 읽어 평균한다. 그러지 않으면 계단이 져 얼굴을 놓친다.
    final steps = (side / size).floor().clamp(1, 8);
    final cosine = math.cos(angle), sine = math.sin(angle);
    final out = Float32List(size * size * 3);
    final share = 1 / (steps * steps);
    final fine = size * steps;
    for (var row = 0; row < fine; row++) {
      final v = ((row + 0.5) / fine - 0.5) * side;
      for (var column = 0; column < fine; column++) {
        final u = ((column + 0.5) / fine - 0.5) * side;
        final x = cx + u * cosine - v * sine;
        final y = cy + u * sine + v * cosine;
        if (x < 0 || y < 0 || x >= width || y >= height) continue;
        final at = ((row ~/ steps) * size + column ~/ steps) * 3;
        final px = (x - 0.5).clamp(0.0, width - 1.0);
        final py = (y - 0.5).clamp(0.0, height - 1.0);
        final x0 = px.floor(), y0 = py.floor();
        final x1 = math.min(x0 + 1, width - 1);
        final y1 = math.min(y0 + 1, height - 1);
        final fx = px - x0, fy = py - y0;
        final a = (y0 * width + x0) * 3, b = (y0 * width + x1) * 3;
        final c = (y1 * width + x0) * 3, d = (y1 * width + x1) * 3;
        for (var k = 0; k < 3; k++) {
          final top = rgb[a + k] * (1 - fx) + rgb[b + k] * fx;
          final bottom = rgb[c + k] * (1 - fx) + rgb[d + k] * fx;
          out[at + k] += (top * (1 - fy) + bottom * fy) * share;
        }
      }
    }
    return out;
  }
}
