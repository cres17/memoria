import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_motion.dart';
import '../../../core/utils/platform_utils.dart';
import '../../../core/widgets/pressable.dart';

/// 그림이 든 동그란 단추. 바탕을 늘 채워 두어 눌리는 것임을 보인다.
///
/// 그림만으로 뜻이 통하면 [caption]을 비운다. 그때도 [label]은 화면 낭독기가
/// 읽고, 길게 누르면 말풍선으로 보인다.
class RoundIconButton extends StatelessWidget {
  final Widget icon;
  final String label;
  final String? value;
  final bool caption;
  final bool selected;

  /// 이 항목의 값이 바뀌어 있으면 점을 붙인다.
  final bool changed;
  final VoidCallback? onTap;

  const RoundIconButton({
    super.key,
    required this.icon,
    required this.label,
    this.value,
    this.caption = false,
    this.selected = false,
    this.changed = false,
    required this.onTap,
  });

  static const double size = 54;
  static const double _captionSize = 13;
  static const double _width = 74;

  /// 이름까지 넣은 높이. 시스템 글자 크기를 따른다.
  static double heightWithCaption(BuildContext context) =>
      size +
      6 +
      (MediaQuery.textScalerOf(context).scale(_captionSize) * 1.35)
          .ceilToDouble() +
      1;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final button = AnimatedContainer(
      duration: AppMotion.duration(context, AppMotion.panel),
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: selected ? EditorColors.accent : EditorColors.control,
        shape: BoxShape.circle,
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          IconTheme(
            data: IconThemeData(
              size: 26,
              color: selected
                  ? EditorColors.onAccent
                  : enabled
                      ? EditorColors.text
                      : EditorColors.line,
            ),
            child: icon,
          ),
          if (changed)
            Positioned(
              top: 7,
              right: 7,
              child: Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: selected ? EditorColors.onAccent : EditorColors.accent,
                  shape: BoxShape.circle,
                ),
              ),
            ),
        ],
      ),
    );
    final pressable = Pressable(
      label: label,
      value: value,
      selected: selected,
      onTap: enabled
          ? () {
              hapticLight();
              onTap!();
            }
          : null,
      child: caption
          ? SizedBox(
              width: _width,
              child: Column(
                children: [
                  button,
                  const SizedBox(height: 6),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: _captionSize,
                        height: 1.35,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                        color:
                            selected ? EditorColors.accent : EditorColors.text,
                      ),
                    ),
                  ),
                ],
              ),
            )
          : button,
    );
    return caption
        ? pressable
        : Tooltip(
            message: label,
            excludeFromSemantics: true,
            child: pressable,
          );
  }
}
