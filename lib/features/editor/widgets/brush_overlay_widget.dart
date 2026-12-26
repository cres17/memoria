import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../engine/local_adjust.dart';

/// 밝게·어둡게 칠하는 붓. 사진이 그려진 자리와 똑같은 크기로 놓고 쓴다.
class BrushOverlayWidget extends StatefulWidget {
  final List<DodgeBurnStroke> strokes;

  /// 화면에서의 붓 지름.
  final double brushSize;

  /// 크기를 조절하는 동안 가운데에 붓 크기를 보여 준다.
  final bool previewSize;
  final ValueChanged<DodgeBurnStroke> onStroke;
  final VoidCallback? onStrokeEnd;

  const BrushOverlayWidget({
    super.key,
    required this.strokes,
    required this.brushSize,
    this.previewSize = false,
    required this.onStroke,
    this.onStrokeEnd,
  });

  @override
  State<BrushOverlayWidget> createState() => _BrushOverlayWidgetState();
}

class _BrushOverlayWidgetState extends State<BrushOverlayWidget> {
  Offset? _last;

  void _paintAt(Offset position, Size size) {
    if (size.isEmpty || !(Offset.zero & size).contains(position)) return;
    widget.onStroke(
      DodgeBurnStroke(
        x: position.dx / size.width,
        y: position.dy / size.height,
        radius: (widget.brushSize / 2 / size.shortestSide).clamp(0.001, 0.5),
        strength: 1,
        isDodge: true,
      ),
    );
  }

  void _finish() {
    _last = null;
    widget.onStrokeEnd?.call();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          // 처음 닿은 자리부터 칠해지게 한다.
          dragStartBehavior: DragStartBehavior.down,
          onPanStart: (details) {
            _last = details.localPosition;
            _paintAt(details.localPosition, size);
          },
          onPanUpdate: (details) {
            final last = _last ?? details.localPosition;
            final current = details.localPosition;
            // 큰 붓은 드문드문, 확대해서 가는 붓은 끊기지 않게 촘촘히 찍는다.
            final step = math.max(
              math.min(6.0, widget.brushSize / 2),
              widget.brushSize / 4,
            );
            final count =
                math.max(1, ((current - last).distance / step).ceil());
            for (var i = 1; i <= count; i++) {
              _paintAt(Offset.lerp(last, current, i / count)!, size);
            }
            _last = current;
          },
          onPanEnd: (_) => _finish(),
          onPanCancel: _finish,
          child: CustomPaint(
            size: size,
            painter: _BrushOverlayPainter(
              strokes: widget.strokes,
              count: widget.strokes.length,
              previewRadius: widget.previewSize ? widget.brushSize / 2 : null,
            ),
          ),
        );
      },
    );
  }
}

class _BrushOverlayPainter extends CustomPainter {
  final List<DodgeBurnStroke> strokes;

  /// 같은 목록에 획이 더해지므로 개수로 바뀐 것을 알아본다.
  final int count;
  final double? previewRadius;

  const _BrushOverlayPainter({
    required this.strokes,
    required this.count,
    required this.previewRadius,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final mask = Paint()..color = AppColors.maskTint.withValues(alpha: 0.28);
    for (final stroke in strokes) {
      canvas.drawCircle(
        Offset(stroke.x * size.width, stroke.y * size.height),
        stroke.radius * size.shortestSide,
        mask,
      );
    }
    final radius = previewRadius;
    if (radius != null) {
      paintSizePreview(canvas, size.center(Offset.zero), radius);
    }
  }

  @override
  bool shouldRepaint(covariant _BrushOverlayPainter oldDelegate) =>
      oldDelegate.strokes != strokes ||
      oldDelegate.count != count ||
      oldDelegate.previewRadius != previewRadius;
}

/// 붓이나 지우개의 크기를 어떤 사진 위에서도 보이는 두 겹 원으로 그린다.
void paintSizePreview(Canvas canvas, Offset center, double radius) {
  canvas
    ..drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = const Color(0x99000000),
    )
    ..drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Colors.white,
    );
}
