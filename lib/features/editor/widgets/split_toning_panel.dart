import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/platform_utils.dart';
import '../../../domain/models/adjust_params.dart';
import 'editor_slider.dart';

/// 어두운 곳, 중간, 밝은 곳에 저마다 다른 색을 입힌다. 색상환 셋 가운데 만진 것의 진하기를
/// 아래 막대로 맞춘다.
class SplitToningPanel extends StatefulWidget {
  final AdjustParams params;
  final ValueChanged<AdjustParams> onChanged;

  const SplitToningPanel({
    super.key,
    required this.params,
    required this.onChanged,
  });

  @override
  State<SplitToningPanel> createState() => _SplitToningPanelState();
}

enum _Zone { shadows, midtones, highlights }

class _SplitToningPanelState extends State<SplitToningPanel> {
  var _zone = _Zone.shadows;

  (double, double) _toneOf(_Zone zone) {
    final p = widget.params;
    return switch (zone) {
      _Zone.shadows => (p.splitShadowHue, p.splitShadowSat),
      _Zone.midtones => (p.splitMidHue, p.splitMidSat),
      _Zone.highlights => (p.splitHighHue, p.splitHighSat),
    };
  }

  void _change({double? hue, double? saturation}) {
    final p = widget.params;
    widget.onChanged(switch (_zone) {
      _Zone.shadows =>
        p.copyWith(splitShadowHue: hue, splitShadowSat: saturation),
      _Zone.midtones => p.copyWith(splitMidHue: hue, splitMidSat: saturation),
      _Zone.highlights =>
        p.copyWith(splitHighHue: hue, splitHighSat: saturation),
    });
  }

  /// 색을 고르면 바로 보이도록, 아직 진하기가 0이면 조금 올린다.
  void _pickHue(_Zone zone, double hue) {
    setState(() => _zone = zone);
    _change(hue: hue, saturation: _toneOf(zone).$2 == 0 ? 30 : null);
  }

  @override
  Widget build(BuildContext context) {
    final saturation = _toneOf(_zone).$2;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final zone in _Zone.values)
                Expanded(child: _buildWheel(zone)),
            ],
          ),
          const SizedBox(height: 4),
          EditorSlider(
            label: S.get('split.saturation'),
            value: saturation,
            min: 0,
            max: 100,
            onChanged: (v) => _change(saturation: v),
          ),
          EditorSlider(
            label: S.get('split.balance'),
            value: widget.params.splitBalance,
            min: -100,
            max: 100,
            onChanged: (v) =>
                widget.onChanged(widget.params.copyWith(splitBalance: v)),
          ),
        ],
      ),
    );
  }

  Widget _buildWheel(_Zone zone) {
    final (hue, saturation) = _toneOf(zone);
    final selected = zone == _zone;
    return Semantics(
      button: true,
      selected: selected,
      label: S.get('split.${zone.name}'),
      excludeSemantics: true,
      onTap: () => setState(() => _zone = zone),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _zone = zone),
        child: Column(
          children: [
            _HueWheel(
              hue: hue,
              saturation: saturation,
              onChanged: (value) => _pickHue(zone, value),
            ),
            Text(
              S.get('split.${zone.name}'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                height: 1.35,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                color: selected ? EditorColors.accent : EditorColors.text,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HueWheel extends StatelessWidget {
  static const double _size = 76;

  final double hue;
  final double saturation;
  final ValueChanged<double> onChanged;

  const _HueWheel({
    required this.hue,
    required this.saturation,
    required this.onChanged,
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
      child: SizedBox.square(
        dimension: _size,
        child: CustomPaint(
            painter: _HueRingPainter(hue: hue, saturation: saturation)),
      ),
    );
  }
}

class _HueRingPainter extends CustomPainter {
  final double hue;
  final double saturation;

  const _HueRingPainter({required this.hue, required this.saturation});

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

    // 고른 색을 가운데에 진하기만큼 채운다.
    canvas.drawCircle(
      Offset(cx, cy),
      r - strokeW / 2 - 4,
      Paint()
        ..color = Color.lerp(
          EditorColors.control,
          HSVColor.fromAHSV(1, hue, 0.8, 1).toColor(),
          saturation / 100,
        )!,
    );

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
  bool shouldRepaint(_HueRingPainter old) =>
      old.hue != hue || old.saturation != saturation;
}
