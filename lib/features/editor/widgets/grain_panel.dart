import 'package:flutter/material.dart';
import '../../../core/l10n/strings.dart';
import '../../../domain/models/adjust_params.dart';
import 'editor_slider.dart';

class GrainPanel extends StatelessWidget {
  final AdjustParams params;
  final ValueChanged<AdjustParams> onChanged;
  final ValueChanged<AdjustParams>? onChangeEnd;

  const GrainPanel({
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
            label: S.get('grain.strength'),
            icon: Icons.grain_rounded,
            value: params.grainStrength,
            min: 0,
            max: 100,
            onChanged: (v) => onChanged(params.copyWith(grainStrength: v)),
            onChangeEnd: (v) =>
                onChangeEnd?.call(params.copyWith(grainStrength: v)),
          ),
          EditorSlider(
            label: S.get('grain.size'),
            icon: Icons.texture_rounded,
            value: params.grainSize,
            min: 0.5,
            max: 3.0,
            neutral: 1,
            onChanged: (v) => onChanged(params.copyWith(grainSize: v)),
            onChangeEnd: (v) =>
                onChangeEnd?.call(params.copyWith(grainSize: v)),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => onChanged(
                params.copyWith(
                  grainSeed: DateTime.now().millisecondsSinceEpoch & 0xFFFF,
                ),
              ),
              icon: const Icon(Icons.shuffle_rounded, size: 18),
              label: Text(S.get('grain.randomize')),
            ),
          ),
        ],
      ),
    );
  }
}
