import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../core/l10n/strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_motion.dart';
import '../../core/utils/platform_utils.dart';

/// 고른 사진의 색이 점으로 나와 떠다니며 흑백 견본을 물들이는 그림.
///
/// 문지르면 점이 손가락을 따라오고 지나간 자리에 색이 잠시 남는다. [result]가 생기면 점이
/// 모인 자리에서부터 진짜 결과가 퍼져 나오고, 그 뒤에는 누르고 있는 동안 원본을 보여 준다.
/// 만드는 동안의 물든 색은 고른 사진에서 뽑은 색일 뿐 결과가 아니다.
class ToneBloom extends StatefulWidget {
  /// 만드는 동안 물들일 사진.
  final ImageProvider sample;
  final List<String> photoPaths;
  final List<Color> colors;

  /// 만든 정도. 클수록 색이 넓게 번진다.
  final double Function() progress;

  /// 필터를 입히기 전과 입힌 뒤의 사진. 아직 만드는 중이면 null이다.
  final ({String source, String preview})? result;

  const ToneBloom({
    super.key,
    required this.sample,
    required this.photoPaths,
    required this.colors,
    required this.progress,
    required this.result,
  });

  /// 저장한 결과 사진. 화면에 다 쓰면 [ImageProvider.evict]로 비운다.
  static ImageProvider picture(String path) =>
      ResizeImage.resizeIfNeeded(1280, null, FileImage(File(path)));

  @override
  State<ToneBloom> createState() => _ToneBloomState();
}

class _ToneBloomState extends State<ToneBloom> with TickerProviderStateMixin {
  /// 사진에서 뽑은 색이 없을 때(받은 코드를 열 때) 쓰는 로고의 색.
  static const _ownColors = [
    AppColors.accentOnDark,
    AppColors.oceanFoam,
    AppColors.accentGlow,
    AppColors.oceanSky,
    AppColors.accentSecondary,
  ];

  /// 흑백으로 바꾸고 조금 밝혀, 물드는 색이 잘 보이게 한다.
  static const _grey = ColorFilter.matrix([
    0.19, 0.64, 0.07, 0, 42, //
    0.19, 0.64, 0.07, 0, 42, //
    0.19, 0.64, 0.07, 0, 42, //
    0, 0, 0, 1, 0, //
  ]);

  late final _pigments = _Pigments(
    widget.colors.isEmpty ? _ownColors : widget.colors.take(5).toList(),
    widget.progress,
  );
  late final Ticker _ticker = createTicker(_pigments.tick);
  late final _reveal =
      AnimationController(vsync: this, duration: AppMotion.reveal)
        ..addStatusListener((status) {
          if (status != AnimationStatus.completed) return;
          _ticker.stop();
          setState(() => _settled = true);
        });
  bool _settled = false;
  bool _showOriginal = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (AppMotion.reduced(context)) {
      _ticker.stop();
    } else if (!_settled && !_ticker.isActive) {
      _ticker.start();
    }
  }

  @override
  void didUpdateWidget(ToneBloom oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.result != null || widget.result == null) return;
    _pigments.gather();
    if (AppMotion.reduced(context)) {
      _settled = true;
    } else {
      _reveal.forward();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _reveal.dispose();
    _pigments.dispose();
    super.dispose();
  }

  void _down(PointerDownEvent event) {
    if (widget.result != null) {
      setState(() => _showOriginal = true);
    } else if (_ticker.isActive) {
      hapticLight();
      _pigments.touch(event.localPosition / context.size!.width);
    }
  }

  void _move(PointerMoveEvent event) {
    if (widget.result == null && _ticker.isActive) {
      _pigments.touch(event.localPosition / context.size!.width);
    }
  }

  void _up(PointerEvent _) {
    _pigments.letGo();
    if (_showOriginal) setState(() => _showOriginal = false);
  }

  @override
  Widget build(BuildContext context) {
    final result = widget.result;
    final reduced = AppMotion.reduced(context);
    return Semantics(
      image: true,
      label: result == null ? null : S.get('tone.preview'),
      hint: result == null ? null : S.get('tone.hold'),
      excludeSemantics: true,
      child: RawGestureDetector(
        // 만드는 동안에는 문지르는 손길에 화면이 밀리지 않게 한다.
        gestures: {
          if (result == null)
            EagerGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
                    EagerGestureRecognizer.new, (_) {}),
        },
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _down,
          onPointerMove: _move,
          onPointerUp: _up,
          onPointerCancel: _up,
          child: AspectRatio(
            aspectRatio: 1,
            child: RepaintBoundary(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (!_settled) ...[
                      ColorFiltered(
                        colorFilter: _grey,
                        child: _picture(widget.sample),
                      ),
                      CustomPaint(painter: _Dye(_pigments)),
                    ],
                    if (result != null) _result(result),
                    if (!_settled && !reduced)
                      CustomPaint(painter: _Dots(_pigments, _reveal)),
                    Positioned(left: 12, top: 12, child: _photos()),
                    if (result != null || !reduced)
                      Positioned(
                        left: 12,
                        bottom: 12,
                        child: _tag(S.get(result == null
                            ? 'create.rub'
                            : _showOriginal
                                ? 'tone.original'
                                : 'tone.hold')),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _picture(ImageProvider image) => Image(
        image: image,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) =>
            const ColoredBox(color: AppColors.mintSoft),
      );

  Widget _result(({String source, String preview}) result) {
    final pictures = Stack(
      fit: StackFit.expand,
      children: [
        _picture(ToneBloom.picture(result.source)),
        if (!_showOriginal) _picture(ToneBloom.picture(result.preview)),
      ],
    );
    return _settled
        ? pictures
        : ClipPath(
            clipper: _Opening(_reveal, _pigments.center),
            child: pictures,
          );
  }

  /// 색이 나오는 사진. 다 만들면 비켜 준다.
  Widget _photos() {
    const size = 64.0, step = 36.0;
    final paths = widget.photoPaths.take(3).toList();
    if (paths.isEmpty) return const SizedBox.shrink();
    return AnimatedOpacity(
      opacity: widget.result == null ? 1 : 0,
      duration: AppMotion.duration(context, AppMotion.panel),
      child: SizedBox(
        width: size + step * (paths.length - 1),
        height: size,
        child: Stack(
          children: [
            for (final (i, path) in paths.indexed)
              Positioned(
                left: step * i,
                width: size,
                height: size,
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    border: Border.all(color: AppColors.cloudPure, width: 3),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: _picture(ResizeImage.resizeIfNeeded(
                        240, null, FileImage(File(path)))),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _tag(String text) => DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Text(
            text,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      );
}

/// 떠다니는 색 점들과 손가락이 남긴 자국. 자리는 그림 한 변을 1로 본 값이다.
class _Pigments extends ChangeNotifier {
  /// 자국이 남아 있는 시간(초).
  static const _markLife = 3.5;

  final double Function() progress;
  final List<_Dot> dots;
  final List<_Mark> marks = [];

  double _time = 0;
  Offset? _hand;
  Offset center = const Offset(0.5, 0.5);
  bool _gathering = false;

  _Pigments(List<Color> colors, this.progress)
      : dots = [
          for (final (i, color) in colors.indexed)
            _Dot(color, Offset(0.1 + i * 0.035, 0.12)),
        ];

  /// 점마다 번지는 색의 반지름.
  double get spread => (0.16 + 0.3 * progress()) * math.min(1, _time / 1.1);

  double age(_Mark mark) => _time - mark.born;

  double strength(_Mark mark) => (1 - age(mark) / _markLife).clamp(0.0, 1.0);

  void touch(Offset at) {
    _hand = at;
    if (marks.isNotEmpty &&
        age(marks.last) < 1 &&
        (marks.last.at - at).distance < 0.07) {
      return;
    }
    marks.add(_Mark(dots[marks.length % dots.length].color, at, _time));
    if (marks.length > 30) marks.removeAt(0);
  }

  void letGo() => _hand = null;

  /// 손가락이 있던 곳이나 한가운데로 모인다.
  void gather() {
    center = _hand ?? center;
    _hand = null;
    _gathering = true;
  }

  void tick(Duration elapsed) {
    final now = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    // 화면이 잠시 멈췄다 이어져도 점이 튀지 않게 한다.
    final dt = (now - _time).clamp(0.0, 0.032);
    _time = now;
    final hand = _hand;
    for (final (i, dot) in dots.indexed) {
      // 사진에서 하나씩 차례로 나온다.
      if (now < i * 0.14) continue;
      final around =
          now * (hand == null ? 0.55 : 1.65) + i * 2 * math.pi / dots.length;
      final away = _gathering
          ? 0.0
          : hand != null
              ? 0.085
              : 0.3 + 0.05 * math.sin(now * 0.9 + i * 2);
      final goal = (hand ?? center) + Offset.fromDirection(around, away);
      final (pull, drag) = hand == null ? (9.0, 4.2) : (70.0, 11.0);
      dot
        ..speed += ((goal - dot.at) * pull - dot.speed * drag) * dt
        ..at += dot.speed * dt;
    }
    marks.removeWhere((mark) => age(mark) > _markLife);
    notifyListeners();
  }
}

class _Dot {
  final Color color;
  Offset at;
  Offset speed = Offset.zero;

  _Dot(this.color, this.at);
}

class _Mark {
  final Color color;
  final Offset at;
  final double born;

  const _Mark(this.color, this.at, this.born);
}

/// 흑백 견본에 번지는 색. 사진의 밝기는 두고 색만 입힌 뒤 같은 색을 옅게 덧칠한다.
class _Dye extends CustomPainter {
  static const _layers = [(BlendMode.color, 1.0), (BlendMode.srcOver, 0.3)];

  final _Pigments pigments;

  _Dye(this.pigments) : super(repaint: pigments);

  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size;
    // 색끼리 먼저 모아 사진과는 한 번만 섞는다. 점마다 사진과 섞으면 그때마다 화면을 다시
    // 읽느라, 그 사이에 도는 필터 계산까지 느려진다.
    for (final (blend, alpha) in _layers) {
      canvas.saveLayer(
        area,
        Paint()
          ..blendMode = blend
          ..color = Color.fromRGBO(0, 0, 0, alpha),
      );
      for (final dot in pigments.dots) {
        _glow(canvas, area, dot.color, dot.at, pigments.spread, 1);
      }
      for (final mark in pigments.marks) {
        final grown = Curves.easeOutCubic
            .transform((pigments.age(mark) / 0.6).clamp(0.0, 1.0));
        _glow(canvas, area, mark.color, mark.at, 0.2 * grown,
            pigments.strength(mark));
      }
      canvas.restore();
    }
  }

  void _glow(Canvas canvas, Rect area, Color color, Offset at, double radius,
      double alpha) {
    if (radius <= 0 || alpha <= 0) return;
    final side = area.width;
    final circle = Rect.fromCircle(center: at * side, radius: radius * side);
    canvas.drawRect(
      circle.intersect(area),
      Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: alpha),
            color.withValues(alpha: alpha * 0.75),
            color.withValues(alpha: 0),
          ],
          stops: const [0, 0.5, 1],
        ).createShader(circle),
    );
  }

  @override
  bool shouldRepaint(_Dye old) => old.pigments != pigments;
}

/// 흰 테를 두른 색 점과, 결과가 퍼져 나가는 테두리.
class _Dots extends CustomPainter {
  final _Pigments pigments;
  final Animation<double> reveal;

  _Dots(this.pigments, this.reveal)
      : super(repaint: Listenable.merge([pigments, reveal]));

  @override
  void paint(Canvas canvas, Size size) {
    final ring = Paint()..color = AppColors.cloudPure;
    final radius = 9.5 * (1 - reveal.value * 2.5).clamp(0.0, 1.0);
    if (radius > 0) {
      for (final dot in pigments.dots) {
        final at = dot.at * size.width;
        canvas
          ..drawCircle(at, radius + 2, ring)
          ..drawCircle(at, radius, Paint()..color = dot.color);
      }
    }
    final opened = Curves.easeInOutCubic.transform(reveal.value);
    if (opened > 0 && opened < 1) {
      canvas.drawCircle(
        pigments.center * size.width,
        _Opening.reach * opened * size.width,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = AppColors.cloudPure.withValues(alpha: 1 - opened),
      );
    }
  }

  @override
  bool shouldRepaint(_Dots old) =>
      old.pigments != pigments || old.reveal != reveal;
}

/// [center]에서 퍼져 나가는 원.
class _Opening extends CustomClipper<Path> {
  /// 구석에서 시작해도 반대편 구석까지 닿는 반지름.
  static const reach = 1.45;

  final Animation<double> reveal;
  final Offset center;

  _Opening(this.reveal, this.center) : super(reclip: reveal);

  @override
  Path getClip(Size size) => Path()
    ..addOval(Rect.fromCircle(
      center: center * size.width,
      radius:
          reach * Curves.easeInOutCubic.transform(reveal.value) * size.width,
    ));

  @override
  bool shouldReclip(_Opening old) =>
      old.reveal != reveal || old.center != center;
}
