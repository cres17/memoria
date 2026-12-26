import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/platform_utils.dart';
import '../../../domain/models/adjust_params.dart';
import 'editor_slider.dart';

class SplitToningPanel extends StatelessWidget {
  final AdjustParams params;
  final ValueChanged<AdjustParams> onChanged;
  final ValueChanged<AdjustParams>? onChangeEnd;

  const SplitToningPanel({
    super.key,
    required this.params,
    required this.onChanged,
    this.onChangeEnd,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ToneRow(
            label: S.get('split.shadows'),
            hue: params.splitShadowHue,
            saturation: params.splitShadowSat,
            onHue: (v) => onChanged(params.copyWith(splitShadowHue: v)),
            onHueEnd: (v) =>
                onChangeEnd?.call(params.copyWith(splitShadowHue: v)),
            onSaturation: (v) => onChanged(params.copyWith(splitShadowSat: v)),
            onSaturationEnd: (v) =>
                onChangeEnd?.call(params.copyWith(splitShadowSat: v)),
          ),
          _ToneRow(
            label: S.get('split.highlights'),
            hue: params.splitHighHue,
            saturation: params.splitHighSat,
            onHue: (v) => onChanged(params.copyWith(splitHighHue: v)),
            onHueEnd: (v) =>
                onChangeEnd?.call(params.copyWith(splitHighHue: v)),
            onSaturation: (v) => onChanged(params.copyWith(splitHighSat: v)),
            onSaturationEnd: (v) =>
                onChangeEnd?.call(params.copyWith(splitHighSat: v)),
          ),
          EditorSlider(
            label: S.get('split.balance'),
            value: params.splitBalance,
            min: -100,
            max: 100,
            onChanged: (v) => onChanged(params.copyWith(splitBalance: v)),
            onChangeEnd: (v) =>
                onChangeEnd?.call(params.copyWith(splitBalance: v)),
          ),
        ],
      ),
    );
  }
}

/// 색상환에서 색을, 슬라이더에서 진하기를 고른다.
class _ToneRow extends StatelessWidget {
  final String label;
  final double hue;
  final double saturation;
  final ValueChanged<double> onHue;
  final ValueChanged<double> onHueEnd;
  final ValueChanged<double> onSaturation;
  final ValueChanged<double> onSaturationEnd;

  const _ToneRow({
    required this.label,
    required this.hue,
    required this.saturation,
    required this.onHue,
    required this.onHueEnd,
    required this.onSaturation,
    required this.onSaturationEnd,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _HueWheel(hue: hue, onChanged: onHue, onChangeEnd: onHueEnd),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontFamily: 'NotoSerif',
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              EditorSlider(
                label: S.get('split.saturation'),
                value: saturation,
                min: 0,
                max: 100,
                onChanged: onSaturation,
                onChangeEnd: onSaturationEnd,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _HueWheel extends StatelessWidget {
  static const double _size = 76;

  final double hue;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  const _HueWheel({
    required this.hue,
    required this.onChanged,
    required this.onChangeEnd,
  });

  /// 색상환은 빨강(0도)이 맨 위에서 시작한다. 손가락이 닿은 색이 그대로
  /// 골라지도록 같은 기준으로 각도를 잰다.
  double _hueAt(Offset position) {
    final angle = math.atan2(
          position.dy - _size / 2,
          position.dx - _size / 2,
        ) *
        180 /
        math.pi;
    return (angle + 90 + 360) % 360;
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanDown: (details) {
        hapticLight();
        onChanged(_hueAt(details.localPosition));
      },
      onPanUpdate: (details) => onChanged(_hueAt(details.localPosition)),
      onPanEnd: (_) => onChangeEnd(hue),
      child: SizedBox.square(
        dimension: _size,
        child: CustomPaint(painter: _HueRingPainter(hue: hue)),
      ),
    );
  }
}

class _HueRingPainter extends CustomPainter {
  final double hue;
  const _HueRingPainter({required this.hue});

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final r = math.min(cx, cy) - 8;
    const strokeW = 11.0;

    // Spectrum ring
    const steps = 360;
    const sweep = 2 * math.pi / steps;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW;

    for (int i = 0; i < steps; i++) {
      final angle = i * sweep - math.pi / 2;
      paint.color = HSVColor.fromAHSV(1.0, i.toDouble(), 1.0, 1.0).toColor();
      canvas.drawArc(
        Rect.fromCircle(center: Offset(cx, cy), radius: r),
        angle,
        sweep + 0.01,
        false,
        paint,
      );
    }

    // Current hue indicator dot
    final rad = (hue - 90) * math.pi / 180.0;
    final dx = cx + r * math.cos(rad);
    final dy = cy + r * math.sin(rad);
    canvas.drawCircle(
        Offset(dx, dy),
        7,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.fill);
    canvas.drawCircle(
        Offset(dx, dy),
        7,
        Paint()
          ..color = HSVColor.fromAHSV(1.0, hue, 1.0, 1.0).toColor()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(_HueRingPainter old) => old.hue != hue;
}
