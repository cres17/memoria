import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:memoria/domain/models/edit_operation.dart';

/// 편집 화면과 렌더러가 함께 쓰는 도형 계산.
///
/// 화면에서 손가락으로 짚은 자리와 저장되는 사진의 자리가 어긋나지 않도록
/// 좌표 계산은 여기 한 곳에만 둔다.
class EditorGeometry {
  const EditorGeometry._();

  /// [viewport] 안에서 사진이 실제로 그려지는 자리(BoxFit.contain).
  static Rect containRect(Size viewport, Size image) {
    if (viewport.isEmpty || image.isEmpty) return Offset.zero & Size.zero;
    final scale = math.min(
      viewport.width / image.width,
      viewport.height / image.height,
    );
    final size = Size(image.width * scale, image.height * scale);
    return Offset(
          (viewport.width - size.width) / 2,
          (viewport.height - size.height) / 2,
        ) &
        size;
  }

  /// 회전 각도에서 90도 단위로 돌린 횟수(0~3).
  static int quarterTurns(double rotation) => (rotation / 90).round() % 4;

  /// 90도 단위를 뺀 나머지 기울기(-45~45).
  static double straighten(double rotation) =>
      rotation - (rotation / 90).round() * 90.0;

  /// 각도를 -180 초과 180 이하로 맞춘다.
  static double normalizeRotation(double rotation) {
    var value = rotation % 360;
    if (value > 180) value -= 360;
    return value;
  }

  /// [degrees]만큼 기울인 사진 안에 빈 모서리 없이 들어가는, 같은 비율의
  /// 가장 큰 사각형의 배율(0~1).
  static double straightenScale(double width, double height, double degrees) {
    if (width <= 0 || height <= 0 || degrees == 0) return 1;
    final radians = degrees.abs() * math.pi / 180;
    final cosine = math.cos(radians);
    final sine = math.sin(radians);
    return math.min(
      width / (width * cosine + height * sine),
      height / (width * sine + height * cosine),
    );
  }

  /// 기울기 보정(원근 도구)으로 생기는 빈 모서리를 가릴 만큼의 확대 배율(1 이상).
  static double perspectiveFill(
    double width,
    double height,
    double horizontalDegrees,
    double verticalDegrees,
  ) {
    if (width <= 0 || height <= 0) return 1;
    final a = math.tan(horizontalDegrees * math.pi / 180).abs();
    final b = math.tan(verticalDegrees * math.pi / 180).abs();
    if (a == 0 && b == 0) return 1;
    final denominator = perspectiveDenominator(
      horizontalDegrees,
      verticalDegrees,
    ).abs();
    return math.max(
      1,
      math.max(
        (1 + b * height / width) / denominator,
        (1 + a * width / height) / denominator,
      ),
    );
  }

  static double perspectiveDenominator(
    double horizontalDegrees,
    double verticalDegrees,
  ) {
    final value = 1 -
        math.tan(horizontalDegrees * math.pi / 180) *
            math.tan(verticalDegrees * math.pi / 180);
    return value.abs() < 0.0001 ? 0.0001 : value;
  }

  /// 0~1 좌표의 점을 시계 방향으로 90도 돌린다.
  static Offset rotatePoint(Offset point, {required bool clockwise}) =>
      clockwise
          ? Offset(1 - point.dy, point.dx)
          : Offset(point.dy, 1 - point.dx);

  /// 0~1 좌표의 사각형을 90도 돌린다.
  static Rect rotateRect(Rect rect, {required bool clockwise}) => clockwise
      ? Rect.fromLTRB(1 - rect.bottom, rect.left, 1 - rect.top, rect.right)
      : Rect.fromLTRB(rect.top, 1 - rect.right, rect.bottom, 1 - rect.left);

  static Rect mirrorRect(Rect rect, {required bool horizontal}) => horizontal
      ? Rect.fromLTRB(1 - rect.right, rect.top, 1 - rect.left, rect.bottom)
      : Rect.fromLTRB(rect.left, 1 - rect.bottom, rect.right, 1 - rect.top);
}

/// 회전·기울기를 조절하는 동안 화면에서 바로 보여 주는 그림.
///
/// 저장할 때 쓰는 `EditorSpatialRenderer`와 같은 순서(반전 → 회전 → 기울기 →
/// 자르기)로 그리므로 손을 떼거나 적용해도 사진이 튀지 않는다.
class SpatialPreviewPainter extends CustomPainter {
  final ui.Image image;
  final CropState crop;

  /// 수평·수직을 맞추기 쉽게 가는 줄을 겹쳐 그린다.
  final bool showGrid;

  const SpatialPreviewPainter({
    required this.image,
    required this.crop,
    this.showGrid = false,
  });

  /// 도형 처리를 마친 사진의 크기. 화면에서 차지할 비율을 정할 때 쓴다.
  static Size outputSize(Size source, CropState crop) {
    final frame = _frame(source, crop);
    final rect = _cropRect(crop);
    return Size(frame.width * rect.width, frame.height * rect.height);
  }

  static Size _frame(Size source, CropState crop) =>
      EditorGeometry.quarterTurns(crop.rotation).isOdd
          ? source.flipped
          : source;

  static Rect _cropRect(CropState crop) => Rect.fromLTRB(
        crop.cropLeft,
        crop.cropTop,
        crop.cropRight,
        crop.cropBottom,
      );

  @override
  void paint(Canvas canvas, Size size) {
    final source = Size(image.width.toDouble(), image.height.toDouble());
    final output = outputSize(source, crop);
    if (output.isEmpty || size.isEmpty) return;
    final target = EditorGeometry.containRect(size, output);
    final frame = _frame(source, crop);
    final rect = _cropRect(crop);
    final straighten = EditorGeometry.straighten(crop.rotation);
    final zoom = 1 /
        EditorGeometry.straightenScale(frame.width, frame.height, straighten);
    final fill = EditorGeometry.perspectiveFill(
      frame.width,
      frame.height,
      crop.perspH,
      crop.perspV,
    );

    canvas
      ..save()
      ..clipRect(target)
      ..translate(target.left, target.top)
      ..scale(target.width / output.width)
      ..translate(
        frame.width / 2 - rect.left * frame.width,
        frame.height / 2 - rect.top * frame.height,
      )
      ..transform(
        (Matrix4.identity()
              ..setEntry(0, 0, fill)
              ..setEntry(1, 1, fill)
              ..setEntry(0, 1, fill * math.tan(crop.perspV * math.pi / 180))
              ..setEntry(1, 0, fill * math.tan(crop.perspH * math.pi / 180)))
            .storage,
      )
      ..scale(zoom)
      ..rotate(crop.rotation * math.pi / 180)
      ..scale(crop.flipH ? -1 : 1, crop.flipV ? -1 : 1)
      ..translate(-source.width / 2, -source.height / 2)
      ..drawImage(
        image,
        Offset.zero,
        Paint()..filterQuality = FilterQuality.medium,
      )
      ..restore();

    if (!showGrid) return;
    final line = Paint()
      ..color = const Color(0x73FFFFFF)
      ..strokeWidth = 0.8;
    for (var i = 1; i < 4; i++) {
      final x = target.left + target.width * i / 4;
      final y = target.top + target.height * i / 4;
      canvas
        ..drawLine(Offset(x, target.top), Offset(x, target.bottom), line)
        ..drawLine(Offset(target.left, y), Offset(target.right, y), line);
    }
  }

  @override
  bool shouldRepaint(SpatialPreviewPainter oldDelegate) => true;
}
