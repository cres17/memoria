import 'package:flutter/material.dart';
import '../../../core/l10n/strings.dart';
import '../../../domain/models/adjust_params.dart';
import 'editor_chip.dart';
import 'editor_slider.dart';

class HslPanel extends StatefulWidget {
  final AdjustParams params;
  final ValueChanged<AdjustParams> onChanged;
  final ValueChanged<AdjustParams>? onChangeEnd;

  const HslPanel({
    super.key,
    required this.params,
    required this.onChanged,
    this.onChangeEnd,
  });

  @override
  State<HslPanel> createState() => _HslPanelState();
}

class _HslPanelState extends State<HslPanel> {
  HslBand _selectedBand = HslBand.red;

  // 고르는 색을 보여 주는 점에만 쓴다. 단추와 슬라이더는 다른 도구와 같은 초록이다.
  static const _kBandColors = <HslBand, Color>{
    HslBand.red: Color(0xFFFF5252),
    HslBand.orange: Color(0xFFFF9800),
    HslBand.yellow: Color(0xFFFFEB3B),
    HslBand.green: Color(0xFF4CAF50),
    HslBand.cyan: Color(0xFF00BCD4),
    HslBand.blue: Color(0xFF2196F3),
    HslBand.purple: Color(0xFF9C27B0),
    HslBand.magenta: Color(0xFFE91E63),
  };

  String _bandLabel(HslBand band) {
    switch (band) {
      case HslBand.red:
        return S.get('hsl.red');
      case HslBand.orange:
        return S.get('hsl.orange');
      case HslBand.yellow:
        return S.get('hsl.yellow');
      case HslBand.green:
        return S.get('hsl.green');
      case HslBand.cyan:
        return S.get('hsl.cyan');
      case HslBand.blue:
        return S.get('hsl.blue');
      case HslBand.purple:
        return S.get('hsl.purple');
      case HslBand.magenta:
        return S.get('hsl.magenta');
    }
  }

  HslBandParams get _currentBand =>
      widget.params.hsl[_selectedBand] ?? HslBandParams.zero;

  void _update(HslBandParams bp) {
    widget.onChanged(widget.params.withHslBand(_selectedBand, bp));
  }

  @override
  Widget build(BuildContext context) {
    final bp = _currentBand;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Band selector chips
          SizedBox(
            height: EditorChip.height,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final band in HslBand.values)
                  EditorChip(
                    label: _bandLabel(band),
                    swatch: _kBandColors[band],
                    selected: band == _selectedBand,
                    changed:
                        !(widget.params.hsl[band] ?? HslBandParams.zero).isZero,
                    onTap: () => setState(() => _selectedBand = band),
                  ),
              ],
            ),
          ),
          // Three sliders: Hue / Saturation / Luminance
          EditorSlider(
            label: S.get('hsl.hue'),
            icon: Icons.colorize_rounded,
            value: bp.hue,
            min: -180,
            max: 180,
            onChanged: (v) => _update(bp.copyWith(hue: v)),
            onChangeEnd: (v) => widget.onChangeEnd?.call(
                widget.params.withHslBand(_selectedBand, bp.copyWith(hue: v))),
          ),
          EditorSlider(
            label: S.get('hsl.saturation'),
            icon: Icons.water_drop_rounded,
            value: bp.saturation,
            min: -100,
            max: 100,
            onChanged: (v) => _update(bp.copyWith(saturation: v)),
            onChangeEnd: (v) => widget.onChangeEnd?.call(widget.params
                .withHslBand(_selectedBand, bp.copyWith(saturation: v))),
          ),
          EditorSlider(
            label: S.get('hsl.luminance'),
            icon: Icons.brightness_6_rounded,
            value: bp.luminance,
            min: -100,
            max: 100,
            onChanged: (v) => _update(bp.copyWith(luminance: v)),
            onChangeEnd: (v) => widget.onChangeEnd?.call(widget.params
                .withHslBand(_selectedBand, bp.copyWith(luminance: v))),
          ),
        ],
      ),
    );
  }
}
