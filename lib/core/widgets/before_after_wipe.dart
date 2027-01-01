import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_motion.dart';

/// 경계선이 좌우로 오가며 보정 전과 후를 보여 주는 사진. 왼쪽이 보정 후다.
///
/// 기능이 무엇을 하는지 글 대신 보여 주는 데만 쓴다. '동작 줄이기'가 켜져 있으면
/// 가운데에 멈춰 있다.
class BeforeAfterWipe extends StatefulWidget {
  final ImageProvider before;
  final ImageProvider after;

  /// 여러 장이 한꺼번에 움직이지 않게 처음에 기다리는 시간.
  final Duration delay;

  const BeforeAfterWipe({
    super.key,
    required this.before,
    required this.after,
    this.delay = Duration.zero,
  });

  @override
  State<BeforeAfterWipe> createState() => _BeforeAfterWipeState();
}

class _BeforeAfterWipeState extends State<BeforeAfterWipe>
    with SingleTickerProviderStateMixin {
  static const _hold = Duration(milliseconds: 1500);

  late final _split = AnimationController(
    vsync: this,
    value: 0.5,
    lowerBound: 0.04,
    upperBound: 0.96,
  );
  Timer? _next;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = AppMotion.reduced(context);
    if (still) {
      _next?.cancel();
      _split.value = 0.5;
      _started = false;
    } else if (!_started) {
      _started = true;
      _schedule(widget.delay);
    }
  }

  @override
  void dispose() {
    _next?.cancel();
    _split.dispose();
    super.dispose();
  }

  void _schedule(Duration wait) {
    _next?.cancel();
    _next = Timer(wait, () async {
      final target = _split.value < 0.5 ? _split.upperBound : _split.lowerBound;
      try {
        await _split
            .animateTo(target,
                duration: AppMotion.wipe, curve: Curves.easeInOutCubic)
            .orCancel;
      } on TickerCanceled {
        return;
      }
      if (mounted && _started) _schedule(_hold);
    });
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: LayoutBuilder(
          builder: (context, constraints) => AnimatedBuilder(
            animation: _split,
            builder: (context, _) {
              final x = constraints.maxWidth * _split.value;
              return Stack(
                fit: StackFit.expand,
                children: [
                  _image(widget.before),
                  ClipRect(
                    clipper: _LeftOf(_split.value),
                    child: _image(widget.after),
                  ),
                  Positioned(
                    left: x - 1,
                    top: 0,
                    bottom: 0,
                    width: 2,
                    child: const ColoredBox(color: AppColors.cloudWhite),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _image(ImageProvider image) => Image(
        image: image,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) =>
            const ColoredBox(color: AppColors.cloudVeil),
      );
}

/// 왼쪽 [fraction]만큼만 보이게 자른다.
class _LeftOf extends CustomClipper<Rect> {
  final double fraction;

  const _LeftOf(this.fraction);

  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(0, 0, size.width * fraction, size.height);

  @override
  bool shouldReclip(_LeftOf oldClipper) => oldClipper.fraction != fraction;
}
