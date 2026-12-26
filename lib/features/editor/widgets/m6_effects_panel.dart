import 'package:flutter/material.dart';
import '../../../core/l10n/strings.dart';
import '../../../domain/models/adjust_params.dart';
import 'editor_slider.dart';

class LightLeakPanel extends StatelessWidget {
  final AdjustParams params;
  final ValueChanged<AdjustParams> onChanged;
  final ValueChanged<AdjustParams>? onChangeEnd;

  const LightLeakPanel({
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
          EditorSlider(
            label: S.get('light_leak.strength'),
            icon: Icons.flare_rounded,
            value: params.lightLeakStrength,
            min: 0,
            max: 100,
            onChanged: (v) => onChanged(params.copyWith(lightLeakStrength: v)),
            onChangeEnd: (v) =>
                onChangeEnd?.call(params.copyWith(lightLeakStrength: v)),
          ),
          EditorSlider(
            label: S.get('light_leak.angle'),
            icon: Icons.rotate_right_rounded,
            value: params.lightLeakAngle,
            min: 0,
            max: 360,
            neutral: 35,
            format: (v) => '${v.round()}°',
            onChanged: (v) => onChanged(params.copyWith(lightLeakAngle: v)),
            onChangeEnd: (v) =>
                onChangeEnd?.call(params.copyWith(lightLeakAngle: v)),
          ),
          EditorSlider(
            label: S.get('light_leak.warmth'),
            icon: Icons.thermostat_rounded,
            value: params.lightLeakWarmth,
            min: -100,
            max: 100,
            onChanged: (v) => onChanged(params.copyWith(lightLeakWarmth: v)),
            onChangeEnd: (v) =>
                onChangeEnd?.call(params.copyWith(lightLeakWarmth: v)),
          ),
        ],
      ),
    );
  }
}

class HalationPanel extends StatelessWidget {
  final AdjustParams params;
  final ValueChanged<AdjustParams> onChanged;
  final ValueChanged<AdjustParams>? onChangeEnd;

  const HalationPanel({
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
          EditorSlider(
            label: S.get('halation.strength'),
            icon: Icons.wb_incandescent_rounded,
            value: params.halationStrength,
            min: 0,
            max: 100,
            onChanged: (v) => onChanged(params.copyWith(halationStrength: v)),
            onChangeEnd: (v) =>
                onChangeEnd?.call(params.copyWith(halationStrength: v)),
          ),
          EditorSlider(
            label: S.get('halation.threshold'),
            icon: Icons.tonality_rounded,
            value: params.halationThreshold,
            min: 25,
            max: 95,
            neutral: 70,
            onChanged: (v) => onChanged(params.copyWith(halationThreshold: v)),
            onChangeEnd: (v) =>
                onChangeEnd?.call(params.copyWith(halationThreshold: v)),
          ),
          EditorSlider(
            label: S.get('halation.warmth'),
            icon: Icons.local_fire_department_rounded,
            value: params.halationWarmth,
            min: -100,
            max: 100,
            onChanged: (v) => onChanged(params.copyWith(halationWarmth: v)),
            onChangeEnd: (v) =>
                onChangeEnd?.call(params.copyWith(halationWarmth: v)),
          ),
        ],
      ),
    );
  }
}
