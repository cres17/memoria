import 'package:flutter/material.dart';

import '../theme/app_motion.dart';

/// 손가락이 닿는 순간 살짝 눌리는 단추 틀.
///
/// 손을 뗀 뒤에야 반응하면 짧은 탭에서는 눌렸는지 알 수 없다. 그래서 닿는 즉시
/// 줄이고, 목록을 밀기 시작하면 바로 되돌린다.
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// 화면 낭독기가 읽을 이름. 주면 안쪽 글자 대신 이 이름만 읽는다.
  final String? label;
  final String? value;
  final bool? selected;

  /// 누르는 동안의 크기. 유리 단추는 줄지 않고 살짝 부풀어 오른다.
  final double pressedScale;

  const Pressable({
    super.key,
    required this.child,
    required this.onTap,
    this.onLongPress,
    this.label,
    this.value,
    this.selected,
    this.pressedScale = AppMotion.pressedScale,
  });

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  static const _moveTolerance = 10.0;

  Offset? _pressedAt;

  void _release() {
    if (_pressedAt != null) setState(() => _pressedAt = null);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    final pressed = _pressedAt != null && !AppMotion.reduced(context);
    return Semantics(
      container: true,
      button: true,
      enabled: enabled,
      label: widget.label,
      value: widget.value,
      selected: widget.selected,
      excludeSemantics: widget.label != null,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: Listener(
        onPointerDown: enabled
            ? (event) => setState(() => _pressedAt = event.position)
            : null,
        onPointerMove: (event) {
          final start = _pressedAt;
          if (start != null &&
              (event.position - start).distance > _moveTolerance) {
            _release();
          }
        },
        onPointerUp: (_) => _release(),
        onPointerCancel: (_) => _release(),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          child: AnimatedScale(
            scale: pressed ? widget.pressedScale : 1,
            duration: AppMotion.press,
            curve: AppMotion.easeOut,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}
