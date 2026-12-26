import 'package:flutter/material.dart';
import '../../../core/l10n/strings.dart';
import '../../../domain/models/adjust_params.dart';
import 'editor_slider.dart';

class DetailsPanel extends StatelessWidget {
  final AdjustParams params;
  final ValueChanged<AdjustParams> onChanged;
  final ValueChanged<AdjustParams>? onChangeEnd;

  const DetailsPanel({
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
            label: S.get('details.structure'),
            icon: Icons.grid_on_outlined,
            value: params.structure,
            min: -100,
            max: 100,
            onChanged: (v) => onChanged(params.copyWith(structure: v)),
            onChangeEnd: (v) =>
                onChangeEnd?.call(params.copyWith(structure: v)),
          ),
          EditorSlider(
            label: S.get('details.clarity'),
            icon: Icons.details_outlined,
            value: params.clarity,
            min: -100,
            max: 100,
            onChanged: (v) => onChanged(params.copyWith(clarity: v)),
            onChangeEnd: (v) => onChangeEnd?.call(params.copyWith(clarity: v)),
          ),
          EditorSlider(
            label: S.get('details.sharpen'),
            icon: Icons.filter_center_focus_outlined,
            value: params.sharpen,
            min: 0,
            max: 100,
            onChanged: (v) => onChanged(params.copyWith(sharpen: v)),
            onChangeEnd: (v) => onChangeEnd?.call(params.copyWith(sharpen: v)),
          ),
        ],
      ),
    );
  }
}
