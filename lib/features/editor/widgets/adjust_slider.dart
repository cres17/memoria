import 'package:flutter/material.dart';
import 'editor_slider.dart';
import 'round_icon_button.dart';

class AdjustSliderItem {
  final String label;
  final IconData? icon;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double>? onChangeStart;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;

  /// 두 번 탭했을 때 돌아갈 값. 기본은 0(범위 밖이면 가장 가까운 값).
  final double? neutral;
  final String Function(double value)? format;

  const AdjustSliderItem({
    required this.label,
    this.icon,
    required this.value,
    required this.min,
    required this.max,
    this.onChangeStart,
    required this.onChanged,
    this.onChangeEnd,
    this.neutral,
    this.format,
  });

  bool get isChanged {
    final base = (neutral ?? 0).clamp(min, max);
    return (value - base).abs() > (max - min) * 0.001;
  }
}

class AdjustSlider extends StatelessWidget {
  final AdjustSliderItem item;
  final bool showLabel;

  const AdjustSlider({super.key, required this.item, this.showLabel = true});

  @override
  Widget build(BuildContext context) {
    return EditorSlider(
      label: item.label,
      icon: item.icon,
      value: item.value,
      min: item.min,
      max: item.max,
      neutral: item.neutral,
      format: item.format,
      showLabel: showLabel,
      onChangeStart: item.onChangeStart,
      onChanged: item.onChanged,
      onChangeEnd: item.onChangeEnd,
    );
  }
}

/// 조절할 항목을 그림 단추로 고르고, 고른 항목 하나만 슬라이더로 보여 준다.
///
/// 비슷한 그림이 많아 이름을 함께 적는다. 값을 바꾼 항목에는 점이 붙는다.
class AdjustParamsPanel extends StatelessWidget {
  final List<AdjustSliderItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelectIndex;

  /// 단추 줄 끝에 이어 붙는, 켜고 끄는 항목(예: 흑백).
  final List<Widget> toggles;

  /// 단추 줄 오른쪽에 고정되는 단추(예: 조정 저장).
  final List<Widget> trailing;

  const AdjustParamsPanel({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelectIndex,
    this.toggles = const [],
    this.trailing = const [],
  });

  @override
  Widget build(BuildContext context) {
    final index = selectedIndex.clamp(0, items.length - 1);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: SizedBox(
                height: RoundIconButton.heightWithCaption(context),
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  children: [
                    for (var i = 0; i < items.length; i++)
                      RoundIconButton(
                        icon: Icon(items[i].icon ?? Icons.tune_rounded),
                        label: items[i].label,
                        caption: true,
                        selected: i == index,
                        changed: items[i].isChanged,
                        onTap: () => onSelectIndex(i),
                      ),
                    ...toggles,
                  ],
                ),
              ),
            ),
            ...trailing,
            if (trailing.isNotEmpty) const SizedBox(width: 4),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: AdjustSlider(item: items[index], showLabel: false),
        ),
      ],
    );
  }
}
