import 'package:flutter/material.dart';
import '../../../core/l10n/strings.dart';
import '../../../domain/models/adjust_params.dart';
import 'editor_slider.dart';

class GlowPanel extends StatelessWidget {
  final AdjustParams params;
  final ValueChanged<AdjustParams> onChanged;
  final ValueChanged<AdjustParams>? onChangeEnd;

  const GlowPanel({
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
            label: S.get('glow.strength'),
            icon: Icons.wb_twilight_outlined,
            value: params.glowStrength,
            min: 0,
            max: 100,
            onChanged: (v) => onChanged(params.copyWith(glowStrength: v)),
            onChangeEnd: (v) =>
                onChangeEnd?.call(params.copyWith(glowStrength: v)),
          ),
          EditorSlider(
            label: S.get('glow.saturation'),
            icon: Icons.palette_outlined,
            value: params.glowSaturation,
            min: -100,
            max: 100,
            onChanged: (v) => onChanged(params.copyWith(glowSaturation: v)),
            onChangeEnd: (v) =>
                onChangeEnd?.call(params.copyWith(glowSaturation: v)),
          ),
          EditorSlider(
            label: S.get('glow.warmth'),
            icon: Icons.thermostat_outlined,
            value: params.glowWarmth,
            min: -100,
            max: 100,
            onChanged: (v) => onChanged(params.copyWith(glowWarmth: v)),
            onChangeEnd: (v) =>
                onChangeEnd?.call(params.copyWith(glowWarmth: v)),
          ),
        ],
      ),
    );
  }
}
