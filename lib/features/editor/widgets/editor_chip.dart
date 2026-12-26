import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/platform_utils.dart';

/// 편집 도구가 함께 쓰는 선택 칩. 눌리는 높이는 44, 보이는 높이는 34다.
class EditorChip extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool selected;

  /// 이 항목의 값이 바뀌어 있으면 작은 점을 붙인다.
  final bool changed;
  final VoidCallback onTap;

  const EditorChip({
    super.key,
    required this.label,
    this.icon,
    required this.selected,
    this.changed = false,
    required this.onTap,
  });

  static const double height = 44;

  @override
  Widget build(BuildContext context) {
    final foreground = selected ? Colors.white : AppColors.textPrimary;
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
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 5),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(horizontal: 13),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? AppColors.oceanTeal : Colors.white,
              borderRadius: BorderRadius.circular(17),
              border: Border.all(
                color: selected ? AppColors.oceanTeal : AppColors.oceanNavy,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 16, color: foreground),
                  const SizedBox(width: 5),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'NotoSerif',
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: foreground,
                  ),
                ),
                if (changed) ...[
                  const SizedBox(width: 5),
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: selected
                          ? const Color(0xFFFFC400)
                          : const Color(0xFFE5484D),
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
