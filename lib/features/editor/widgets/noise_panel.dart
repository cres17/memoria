import 'package:flutter/material.dart';
import '../../../core/l10n/strings.dart';
import '../../../domain/models/adjust_params.dart';
import 'editor_slider.dart';

class NoisePanel extends StatelessWidget {
  final AdjustParams params;
  final ValueChanged<AdjustParams> onChanged;
  final ValueChanged<AdjustParams>? onChangeEnd;

  const NoisePanel({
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
            label: S.get('noise.luminance'),
            icon: Icons.blur_on_rounded,
            value: params.luminanceNR,
            min: 0,
            max: 100,
            onChanged: (v) => onChanged(params.copyWith(luminanceNR: v)),
            onChangeEnd: (v) =>
                onChangeEnd?.call(params.copyWith(luminanceNR: v)),
          ),
          EditorSlider(
            label: S.get('noise.colour'),
            icon: Icons.color_lens_outlined,
            value: params.colourNR,
            min: 0,
            max: 100,
            onChanged: (v) => onChanged(params.copyWith(colourNR: v)),
            onChangeEnd: (v) => onChangeEnd?.call(params.copyWith(colourNR: v)),
          ),
          EditorSlider(
            label: S.get('noise.detail'),
            icon: Icons.details_rounded,
            value: params.nrDetail,
            min: 0,
            max: 100,
            onChanged: (v) => onChanged(params.copyWith(nrDetail: v)),
            onChangeEnd: (v) => onChangeEnd?.call(params.copyWith(nrDetail: v)),
          ),
        ],
      ),
    );
  }
}
