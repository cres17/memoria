import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// 몇 가지 가운데 하나를 고르는 스위치. 고른 쪽만 흰 단추로 떠 보인다.
class SegmentBar<T> extends StatelessWidget {
  final T value;
  final List<(T, String)> items;
  final ValueChanged<T> onChanged;

  const SegmentBar({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.mintSoft,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          for (final (item, label) in items)
            Expanded(child: _segment(item, label)),
        ],
      ),
    );
  }

  Widget _segment(T item, String label) {
    final selected = item == value;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: selected ? AppColors.cloudWhite : Colors.transparent,
        elevation: selected ? 1 : 0,
        shadowColor: const Color(0x40000000),
        borderRadius: BorderRadius.circular(11),
        child: InkWell(
          onTap: () => onChanged(item),
          borderRadius: BorderRadius.circular(11),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w400,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
