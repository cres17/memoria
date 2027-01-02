import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/l10n/strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_motion.dart';
import '../../core/widgets/pressable.dart';

/// 내 필터를 들여오는 두 길. 아직 필터가 없을 때도 이 두 칸이 안내를 맡는다.
///
/// 하는 일을 그림으로 보여 준다. 하나는 사진에서 색이 나오고, 하나는 글자로 받은 코드에서
/// 필터를 입힌 사진이 나온다.
class FilterStartCards extends StatelessWidget {
  /// 없으면 사진으로 만드는 칸을 숨긴다.
  final VoidCallback? onTone;
  final VoidCallback onPaste;

  const FilterStartCards({
    super.key,
    required this.onTone,
    required this.onPaste,
  });

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (onTone case final onTone?) ...[
            Expanded(
              child: _StartCard(
                key: const ValueKey('create-filter-plus'),
                label: S.get('home.tone'),
                background: AppColors.ink,
                foreground: AppColors.cloudWhite,
                picture: _tone,
                onTap: onTone,
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: _StartCard(
              key: const ValueKey('filter-import'),
              label: S.get('share.paste'),
              background: AppColors.accentGlow,
              foreground: EditorColors.onAccent,
              picture: _code,
              onTap: onPaste,
            ),
          ),
        ],
      ),
    );
  }

  /// 사진에서 뽑은 색이 차례로 굴러 나온다.
  /// 점의 색은 예시 사진에서 뽑은 것이다.
  static List<Widget> _tone(double t) {
    const from = Offset(96, 50);
    const dots = [
      (Color(0xFFA44C1E), Offset(64, 24), 11.0),
      (Color(0xFFD88758), Offset(40, 41), 9.0),
      (Color(0xFFEEC3A1), Offset(24, 63), 7.0),
      (Color(0xFF606203), Offset(18, 86), 5.0),
    ];
    return [
      const _Print('assets/home/tone_ref_2.jpg',
          at: Offset(66, 16), angle: 0.12),
      for (final (i, (color, to, radius)) in dots.indexed)
        () {
          final out = AppMotion.easeOut
              .transform(((t - i * 0.1) / 0.7).clamp(0.0, 1.0));
          final at = Offset.lerp(from, to, out)!;
          return Positioned(
            left: at.dx - radius - 2,
            top: at.dy - radius - 2,
            child: Transform.scale(
              scale: out,
              child: Container(
                width: radius * 2 + 4,
                height: radius * 2 + 4,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.cloudWhite, width: 2.5),
                ),
              ),
            ),
          );
        }(),
    ];
  }

  /// 글줄처럼 적힌 코드에서 필터를 입힌 사진이 나온다.
  static List<Widget> _code(double t) {
    const lines = [28, 16, 12, 18, 38, 34, 22, 12, 26, 14, 30];
    final out = AppMotion.easeOut.transform(t);
    return [
      Positioned(
        left: 13,
        top: 16,
        child: Transform.rotate(
          angle: -0.12,
          child: Container(
            width: 86,
            height: 112,
            padding: const EdgeInsets.fromLTRB(11, 13, 11, 0),
            decoration: const BoxDecoration(
              color: AppColors.cloudWhite,
              borderRadius: BorderRadius.all(Radius.circular(10)),
              boxShadow: [_Print.shadow],
            ),
            child: Wrap(
              spacing: 5,
              runSpacing: 7,
              children: [
                for (final (i, width) in lines.indexed)
                  Container(
                    width: width.toDouble(),
                    height: 7,
                    decoration: BoxDecoration(
                      color: i % 4 == 1
                          ? AppColors.accentOnDark
                          : AppColors.oceanNavy,
                      borderRadius: BorderRadius.circular(9),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      Opacity(
        opacity: out,
        child: Stack(
          children: [
            _Print('assets/home/tone_ref_0.jpg',
                at: Offset(26 + 40 * out, 26), angle: 0.1 - 0.2 * (1 - out)),
          ],
        ),
      ),
    ];
  }
}

/// 흰 테를 두른 사진 한 장.
class _Print extends StatelessWidget {
  static const shadow =
      BoxShadow(color: Color(0x33000000), blurRadius: 12, offset: Offset(0, 4));

  final String asset;
  final Offset at;
  final double angle;

  const _Print(this.asset, {required this.at, required this.angle});

  @override
  Widget build(BuildContext context) => Positioned(
        left: at.dx,
        top: at.dy,
        child: Transform.rotate(
          angle: angle,
          child: Container(
            width: 84,
            height: 84,
            padding: const EdgeInsets.all(4),
            decoration: const BoxDecoration(
              color: AppColors.cloudWhite,
              borderRadius: BorderRadius.all(Radius.circular(12)),
              boxShadow: [shadow],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.asset(asset, fit: BoxFit.cover),
            ),
          ),
        ),
      );
}

class _StartCard extends StatefulWidget {
  /// 그림을 그리는 바탕의 크기. 좁은 칸에서는 줄여서 담는다.
  static const _art = Size(158, 120);

  final String label;
  final Color background;
  final Color foreground;

  /// 그림을 이루는 조각들. 0에서 1로 가며 안에 있던 것이 밖으로 나온다.
  final List<Widget> Function(double t) picture;
  final VoidCallback onTap;

  const _StartCard({
    super.key,
    required this.label,
    required this.background,
    required this.foreground,
    required this.picture,
    required this.onTap,
  });

  @override
  State<_StartCard> createState() => _StartCardState();
}

class _StartCardState extends State<_StartCard>
    with SingleTickerProviderStateMixin {
  late final _out = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
  );
  bool _shown = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_shown) return;
    _shown = true;
    _play();
  }

  @override
  void dispose() {
    _out.dispose();
    super.dispose();
  }

  void _play() {
    if (AppMotion.reduced(context)) {
      _out.value = 1;
    } else {
      unawaited(_out.forward(from: 0));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      // 누르면 그림이 다시 움직여 무엇을 하는 칸인지 한 번 더 보여 준다.
      onPointerDown: (_) => _play(),
      child: Pressable(
        label: widget.label,
        onTap: widget.onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: ColoredBox(
            color: widget.background,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 12, 0),
                  child: Text(
                    widget.label,
                    style: TextStyle(
                      fontSize: 17,
                      height: 1.3,
                      fontWeight: FontWeight.w800,
                      color: widget.foreground,
                    ),
                  ),
                ),
                SizedBox(
                  height: _StartCard._art.height,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.bottomCenter,
                    child: SizedBox.fromSize(
                      size: _StartCard._art,
                      child: AnimatedBuilder(
                        animation: _out,
                        builder: (_, __) => Stack(
                          clipBehavior: Clip.none,
                          children: widget.picture(_out.value),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
