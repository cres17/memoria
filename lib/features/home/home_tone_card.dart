import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/l10n/keep_words.dart';
import '../../core/l10n/strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_motion.dart';
import '../../core/utils/platform_utils.dart';
import '../../core/widgets/glass_button.dart';
import '../../core/widgets/pressable.dart';

/// 필터 만들기를 홈에서 바로 해 보는 칸.
///
/// 아래의 예시 사진을 누르면 그 사진의 색이 점으로 올라가 위의 사진을 물들인다. 처음에는
/// 저절로 차례차례 바뀌고, 한 번 누른 뒤에는 누른 대로만 바뀐다. 사진은 모두 앱이 실제로
/// 만든 결과다(tool/home_demo_test.dart).
class HomeToneCard extends StatefulWidget {
  final VoidCallback onStart;

  const HomeToneCard({super.key, required this.onStart});

  @override
  State<HomeToneCard> createState() => _HomeToneCardState();
}

class _HomeToneCardState extends State<HomeToneCard>
    with SingleTickerProviderStateMixin {
  /// 예시 사진마다의 대표 색. 사진에서 뽑은 것이다.
  static const _palettes = <List<Color>>[
    [
      Color(0xFF4F311F),
      Color(0xFF745540),
      Color(0xFFA3836F),
      Color(0xFFD3B6A2),
      Color(0xFFFDE7D2)
    ],
    [
      Color(0xFF233A60),
      Color(0xFF4E668E),
      Color(0xFF3469B2),
      Color(0xFF6489B8),
      Color(0xFF84A3CC)
    ],
    [
      Color(0xFF606203),
      Color(0xFFA44C1E),
      Color(0xFFD88758),
      Color(0xFFEEC3A1),
      Color(0xFFEFE8EE)
    ],
    [
      Color(0xFF212121),
      Color(0xFF686868),
      Color(0xFFA2A2A2),
      Color(0xFFCDCDCD),
      Color(0xFFF1F1F1)
    ],
  ];
  static const _hold = Duration(milliseconds: 1900);
  static const _before = AssetImage('assets/home/tone_before.jpg');

  late final _flow = AnimationController(
    vsync: this,
    duration: AppMotion.wipe,
    value: 1,
  );
  late final _risen = CurvedAnimation(
    parent: _flow,
    curve: const Interval(0.3, 1, curve: Curves.easeInOutCubic),
  );
  Timer? _next;
  bool _touched = false;

  /// 지금 입히는 톤과 그 앞에 입혀져 있던 톤. 아직 아무것도 입히지 않았으면 null이다.
  int? _tone;
  int? _last;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    for (var i = 0; i < _palettes.length; i++) {
      unawaited(precacheImage(_result(i), context, onError: (_, __) {}));
    }
    _next?.cancel();
    if (AppMotion.reduced(context)) {
      _tone ??= 0;
      _flow.value = 1;
    } else if (!_touched) {
      _schedule(const Duration(milliseconds: 900));
    }
  }

  @override
  void dispose() {
    _next?.cancel();
    _risen.dispose();
    _flow.dispose();
    super.dispose();
  }

  AssetImage _result(int tone) => AssetImage('assets/home/tone_on_$tone.jpg');

  void _schedule(Duration wait) {
    _next = Timer(wait, () {
      _show(((_tone ?? -1) + 1) % _palettes.length);
      _schedule(AppMotion.wipe + _hold);
    });
  }

  void _show(int tone) {
    if (tone == _tone) return;
    setState(() {
      _last = _tone;
      _tone = tone;
    });
    if (AppMotion.reduced(context)) return;
    unawaited(_flow.forward(from: 0));
  }

  void _tap(int tone) {
    hapticLight();
    _touched = true;
    _next?.cancel();
    _show(tone);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.ink,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            S.get('home.tone_make'),
            style: const TextStyle(
              fontSize: 18,
              height: 1.3,
              fontWeight: FontWeight.w800,
              color: AppColors.cloudWhite,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            keepWords(S.get('home.tone_hint')),
            style: const TextStyle(
              fontSize: 15,
              height: 1.35,
              color: EditorColors.textDim,
            ),
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (_, constraints) {
              // 태블릿에서도 사진과 아래의 단추가 한 화면에 들어오게 한다.
              final width = constraints.maxWidth;
              final photo = Size(width, math.min(width / 1.9, 320.0));
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _demo(photo),
                  const SizedBox(height: 14),
                  // 유리에 비치는 색은 위 사진의 아래쪽에서 가져온다.
                  GlassButton(
                    key: const ValueKey('home-tone'),
                    label: S.get('home.tone'),
                    onTap: widget.onStart,
                    before: _last == null ? _before : _result(_last!),
                    after: _tone == null ? _before : _result(_tone!),
                    risen: _risen,
                    photo: photo,
                    inset: 0,
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _demo(Size size) {
    const gap = 8.0, arrow = 16.0;
    final Size(:width, height: photo) = size;
    final count = _palettes.length;
    final tile = (width - gap * (count - 1)) / count;
    return SizedBox(
      height: photo + arrow + tile,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: photo,
            child: ExcludeSemantics(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: AnimatedBuilder(
                  animation: _flow,
                  builder: (_, __) => _photo(),
                ),
              ),
            ),
          ),
          for (var i = 0; i < count; i++)
            Positioned(
              left: (tile + gap) * i,
              top: photo + arrow,
              width: tile,
              height: tile,
              child: _example(i),
            ),
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _tone == null
                    ? null
                    : _Flow(
                        progress: _flow,
                        colors: _palettes[_tone!],
                        from: Offset(
                            (tile + gap) * _tone! + tile / 2, photo + arrow),
                        photo: Size(width, photo),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _photo() {
    // 점이 사진에 닿은 다음부터 아래에서 위로 물든다.
    final risen = _risen.value;
    Widget image(ImageProvider picture) => Image(
          image: picture,
          fit: BoxFit.cover,
          gaplessPlayback: true,
        );
    return Stack(
      fit: StackFit.expand,
      children: [
        image(_last == null ? _before : _result(_last!)),
        if (_tone != null)
          ClipRect(
            clipper: _BottomPart(risen),
            child: image(_result(_tone!)),
          ),
        if (risen > 0 && risen < 1)
          Align(
            alignment: Alignment(0, 1 - 2 * risen),
            child: const SizedBox(
              width: double.infinity,
              height: 2,
              child: ColoredBox(color: AppColors.cloudWhite),
            ),
          ),
      ],
    );
  }

  Widget _example(int index) {
    final selected = index == _tone;
    return Pressable(
      key: ValueKey('home-tone-example-$index'),
      label: '${S.get('home.tone_example')} ${index + 1}',
      selected: selected,
      onTap: () => _tap(index),
      child: AnimatedContainer(
        duration: AppMotion.duration(context, AppMotion.panel),
        padding: EdgeInsets.all(selected ? 3 : 0),
        decoration: BoxDecoration(
          color: selected ? AppColors.accentOnDark : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(selected ? 11 : 14),
          child: Image.asset(
            'assets/home/tone_ref_$index.jpg',
            fit: BoxFit.cover,
          ),
        ),
      ),
    );
  }
}

/// 고른 사진에서 위의 사진을 가리키는 화살표와, 그 사진의 색이 올라가는 점.
class _Flow extends CustomPainter {
  final Animation<double> progress;
  final List<Color> colors;

  /// 고른 예시 사진의 위쪽 가운데.
  final Offset from;

  /// 물들일 사진의 크기. 왼쪽 위에 놓여 있다.
  final Size photo;

  _Flow({
    required this.progress,
    required this.colors,
    required this.from,
    required this.photo,
  }) : super(repaint: progress);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      Path()
        ..moveTo(from.dx, from.dy - 12)
        ..lineTo(from.dx + 9, from.dy - 1)
        ..lineTo(from.dx - 9, from.dy - 1)
        ..close(),
      Paint()..color = AppColors.accentOnDark,
    );
    for (final (i, color) in colors.indexed) {
      final t = ((progress.value - i * 0.05) / 0.5).clamp(0.0, 1.0);
      if (t == 0 || t == 1) continue;
      final rise = Curves.easeOutCubic.transform(t);
      final target = Offset(
        photo.width * (i + 0.5) / colors.length,
        photo.height * (i.isEven ? 0.28 : 0.46),
      );
      final at = Offset.lerp(from, target, rise)! +
          Offset(0, -14 * math.sin(math.pi * t));
      // 닿는 순간 번지며 사라진다.
      final fade = t < 0.7 ? 1.0 : (1 - t) / 0.3;
      final radius = 9 + 16 * (1 - fade);
      canvas
        ..drawCircle(at, radius + 2,
            Paint()..color = AppColors.cloudWhite.withValues(alpha: fade))
        ..drawCircle(
            at, radius, Paint()..color = color.withValues(alpha: fade));
    }
  }

  @override
  bool shouldRepaint(_Flow old) =>
      old.colors != colors || old.from != from || old.photo != photo;
}

/// 아래에서부터 [fraction]만큼만 보이게 자른다.
class _BottomPart extends CustomClipper<Rect> {
  final double fraction;

  const _BottomPart(this.fraction);

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(0, size.height * (1 - fraction), size.width, size.height);

  @override
  bool shouldReclip(_BottomPart old) => old.fraction != fraction;
}
