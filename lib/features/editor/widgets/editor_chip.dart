import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_motion.dart';
import '../../../core/utils/platform_utils.dart';

/// 편집 도구가 함께 쓰는 선택 칩. 눌리는 높이는 52, 보이는 높이는 40이다.
class EditorChip extends StatelessWidget {
  final String label;
  final IconData? icon;

  /// 이 항목이 나타내는 사진의 색. 이름 앞에 점으로 보여 준다.
  final Color? swatch;
  final bool selected;

  /// 이 항목의 값이 바뀌어 있으면 작은 점을 붙인다.
  final bool changed;
  final VoidCallback onTap;

  const EditorChip({
    super.key,
    required this.label,
    this.icon,
    this.swatch,
    required this.selected,
    this.changed = false,
    required this.onTap,
  });

  static const double height = 52;

  @override
  Widget build(BuildContext context) {
    final foreground = selected ? EditorColors.onAccent : EditorColors.text;
    void press() {
      hapticLight();
      onTap();
    }

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: press,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: press,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: AnimatedContainer(
            duration: AppMotion.duration(context, AppMotion.panel),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? EditorColors.accent : EditorColors.control,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 20, color: foreground),
                  const SizedBox(width: 5),
                ],
                if (swatch != null) ...[
                  Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: swatch,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: foreground,
                  ),
                ),
                if (changed) ...[
                  const SizedBox(width: 5),
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: selected
                          ? EditorColors.onAccent
                          : EditorColors.accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
