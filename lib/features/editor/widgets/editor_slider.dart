import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/platform_utils.dart';

/// 편집 도구가 함께 쓰는 한 줄짜리 슬라이더: 이름, 막대, 값.
///
/// 0을 기준으로 양쪽으로 움직이는 값은 막대도 0에서 뻗어 나가 얼마나
/// 바꿨는지 바로 보인다. 이름이나 값을 두 번 누르면 기준값으로 돌아간다.
class EditorSlider extends StatelessWidget {
  final String label;
  final IconData? icon;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeStart;
  final ValueChanged<double>? onChangeEnd;

  /// 두 번 눌렀을 때 돌아갈 값. 기본은 0(범위 밖이면 가장 가까운 값).
  final double? neutral;
  final String Function(double value)? format;
  final Color? color;

  /// 고른 항목의 이름을 위쪽 칩이 이미 보여 주고 있으면 끈다.
  final bool showLabel;

  const EditorSlider({
    super.key,
    required this.label,
    this.icon,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.onChangeStart,
    this.onChangeEnd,
    this.neutral,
    this.format,
    this.color,
    this.showLabel = true,
  });

  static const double height = 40;

  static String percent(double value) => '${(value * 100).round()}%';

  static String degrees(double value) {
    final rounded = (value * 10).round() / 10;
    return rounded == 0
        ? '0°'
        : '${rounded > 0 ? '+' : ''}${rounded.toStringAsFixed(1)}°';
  }

  double get _neutral => (neutral ?? 0).clamp(min, max).toDouble();

  /// 0을 사이에 두고 양쪽으로 움직이는 값인지.
  bool get _twoSided => min < 0 && max > 0;

  String get _text {
    final custom = format;
    if (custom != null) return custom(value);
    final fine = max - min <= 10;
    final text = fine ? value.toStringAsFixed(1) : value.round().toString();
    if (double.parse(text) == 0) return '0';
    return min < 0 && value > 0 ? '+$text' : text;
  }

  /// 양쪽으로 움직이는 값은 기준값 근처에서 살짝 붙어 0으로 맞추기 쉽다.
  double _snap(double next) {
    final target = _neutral;
    if (!_twoSided) return next;
    return (next - target).abs() < (max - min) * 0.012 ? target : next;
  }

  void _change(double raw) {
    final next = _snap(raw);
    if (next == _neutral && value != next) hapticLight();
    onChanged(next);
  }

  void _reset() {
    final target = _neutral;
    if (value == target) return;
    hapticLight();
    onChangeStart?.call(value);
    onChanged(target);
    onChangeEnd?.call(target);
  }

  @override
  Widget build(BuildContext context) {
    final active = color ?? AppColors.oceanFoam;
    final changed = (value - _neutral).abs() > (max - min) * 0.001;
    final span = max - min;
    // 이름·막대·값을 하나로 묶어 화면 낭독기가 "노출, +0.5, 슬라이더"로 읽는다.
    return MergeSemantics(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: height),
        child: Row(
          children: [
            if (showLabel)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onDoubleTap: _reset,
                child: SizedBox(
                  width: icon == null ? 76 : 96,
                  child: Row(
                    children: [
                      if (icon != null) ...[
                        Icon(icon, size: 18, color: AppColors.textSecondary),
                        const SizedBox(width: 6),
                      ],
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'NotoSerif',
                            fontSize: 13,
                            height: 1.2,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            Expanded(
              child: SizedBox(
                height: height,
                child: SliderTheme(
                  data: SliderThemeData(
                    trackHeight: 3,
                    activeTrackColor: active,
                    inactiveTrackColor: AppColors.cloudMist,
                    thumbColor: active,
                    overlayColor: active.withValues(alpha: 0.12),
                    thumbShape:
                        const RoundSliderThumbShape(enabledThumbRadius: 9),
                    overlayShape:
                        const RoundSliderOverlayShape(overlayRadius: 16),
                    trackShape: _OriginTrackShape(
                      _twoSided ? (_neutral - min) / span : 0,
                    ),
                  ),
                  child: Slider(
                    value: value.clamp(min, max).toDouble(),
                    min: min,
                    max: max,
                    semanticFormatterCallback: (_) => _text,
                    onChangeStart: onChangeStart,
                    onChanged: _change,
                    onChangeEnd: onChangeEnd == null
                        ? null
                        : (next) => onChangeEnd!(_snap(next)),
                  ),
                ),
              ),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onDoubleTap: _reset,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minWidth: 44,
                  minHeight: height,
                ),
                child: Align(
                  alignment: Alignment.centerRight,
                  widthFactor: 1,
                  child: Text(
                    _text,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontFamily: 'NotoSerif',
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: changed
                          ? AppColors.textPrimary
                          : AppColors.textTertiary,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 기준값에서 손잡이까지만 색을 채우는 막대.
class _OriginTrackShape extends SliderTrackShape with BaseSliderTrackShape {
  final double origin;

  const _OriginTrackShape(this.origin);

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
  }) {
    final track = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    final radius = Radius.circular(track.height / 2);
    final canvas = context.canvas;
    final inactive = Paint()
      ..color = sliderTheme.inactiveTrackColor ?? const Color(0x33000000);
    final active = Paint()
      ..color = sliderTheme.activeTrackColor ?? const Color(0xFF000000);
    canvas.drawRRect(RRect.fromRectAndRadius(track, radius), inactive);

    final fraction = textDirection == TextDirection.rtl ? 1 - origin : origin;
    final start = track.left + track.width * fraction;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(
          start < thumbCenter.dx ? start : thumbCenter.dx,
          track.top,
          start < thumbCenter.dx ? thumbCenter.dx : start,
          track.bottom,
        ),
        radius,
      ),
      active,
    );
    if (origin > 0 && origin < 1) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(start, track.center.dy),
            width: 2,
            height: 9,
          ),
          const Radius.circular(1),
        ),
        active,
      );
    }
  }

  @override
  bool operator ==(Object other) =>
      other is _OriginTrackShape && other.origin == origin;

  @override
  int get hashCode => origin.hashCode;
}
