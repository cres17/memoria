import 'package:flutter/material.dart';
import '../../../core/l10n/strings.dart';
import '../../../domain/models/adjust_params.dart';
import 'editor_slider.dart';

class VignettePanel extends StatelessWidget {
  final AdjustParams params;
  final ValueChanged<AdjustParams> onChanged;
  final ValueChanged<AdjustParams>? onChangeEnd;

  const VignettePanel({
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
            label: S.get('vignette.strength'),
            icon: Icons.blur_circular_outlined,
            value: params.vignette,
            min: 0,
            max: 100,
            onChanged: (v) => onChanged(params.copyWith(vignette: v)),
            onChangeEnd: (v) => onChangeEnd?.call(params.copyWith(vignette: v)),
          ),
        ],
      ),
    );
  }
}
