import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../error/error_handler.dart';
import '../theme/app_colors.dart';
import '../theme/app_motion.dart';
import 'pressable.dart';

/// 사진이 비치는 유리 단추.
///
/// 함께 받은 사진의 아래쪽이 비치고 둘레에서 굴절된다. 사진이 있어야 유리로 보이므로 사진 위나 바로
/// 아래에 두고, 화면에서 가장 중요한 단추 하나에만 쓴다. 대비를 높인 설정에서는 비치지 않는 단추로 바꾼다.
class GlassButton extends StatefulWidget {
  final String label;
  final VoidCallback onTap;

  /// 비칠 사진. [after]가 아래에서부터 [risen]만큼 [before]를 덮는다.
  final ImageProvider before;
  final ImageProvider after;
  final Animation<double> risen;

  /// 사진 칸의 크기와, 사진의 왼쪽·아래 끝에서 단추까지의 거리.
  final Size photo;
  final double inset;

  const GlassButton({
    super.key,
    required this.label,
    required this.onTap,
    required this.before,
    required this.after,
    required this.risen,
    required this.photo,
    required this.inset,
  });

  @override
  State<GlassButton> createState() => _GlassButtonState();
}

class _GlassButtonState extends State<GlassButton>
    with TickerProviderStateMixin {
  static Future<ui.FragmentProgram>? _program;

  late final _drift = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 9),
    value: 0.12,
  );
  late final _gather = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
    reverseDuration: const Duration(milliseconds: 700),
  );
  final _finger = ValueNotifier(Offset.zero);
  final _pictures = <ImageProvider, _Picture>{};
  final _loading = <ImageProvider>{};
  ui.FragmentShader? _shader;

  @override
  void initState() {
    super.initState();
    unawaited(_loadShader());
  }

  Future<void> _loadShader() async {
    try {
      final program = await (_program ??=
          ui.FragmentProgram.fromAsset('assets/shaders/glass.frag'));
      if (mounted) setState(() => _shader = program.fragmentShader());
    } catch (error, stackTrace) {
      // 유리를 그리지 못하는 기기에서는 주황 단추를 그대로 쓴다.
      _program = null;
      ErrorLogger.log(
          'Glass shader unavailable', error.runtimeType, stackTrace);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (AppMotion.reduced(context)) {
      _drift.stop();
    } else if (!_drift.isAnimating) {
      unawaited(_drift.repeat());
    }
    _loadPictures();
  }

  @override
  void didUpdateWidget(GlassButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    _loadPictures();
  }

  void _loadPictures() {
    for (final provider in {widget.before, widget.after}) {
      if (!_loading.add(provider)) continue;
      final stream = provider.resolve(createLocalImageConfiguration(context));
      late final ImageStreamListener listener;
      listener = ImageStreamListener((info, _) {
        stream.removeListener(listener);
        unawaited(_keep(provider, info.image));
      }, onError: (_, __) => stream.removeListener(listener));
      stream.addListener(listener);
    }
  }

  Future<void> _keep(ImageProvider provider, ui.Image sharp) async {
    final soft = await _soften(sharp, widget.photo);
    if (mounted) {
      setState(() => _pictures[provider] = _Picture(sharp, soft));
    } else {
      sharp.dispose();
      soft.dispose();
    }
  }

  /// 유리 너머로 비칠 만큼 사진을 흐린다. 움직이는 동안 다시 흐리지 않도록 한 번만 만든다.
  static Future<ui.Image> _soften(ui.Image image, Size photo) async {
    final sigma = 9 * image.width / photo.width;
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImage(
      image,
      Offset.zero,
      Paint()
        ..imageFilter = ui.ImageFilter.blur(
            sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.clamp),
    );
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(image.width, image.height);
    } finally {
      picture.dispose();
    }
  }

  @override
  void dispose() {
    _drift.dispose();
    _gather.dispose();
    _finger.dispose();
    _shader?.dispose();
    for (final picture in _pictures.values) {
      picture.dispose();
    }
    super.dispose();
  }

  void _press(PointerDownEvent event) {
    _finger.value = event.localPosition;
    if (!AppMotion.reduced(context)) unawaited(_gather.forward());
  }

  void _release(PointerEvent _) => unawaited(_gather.reverse());

  @override
  Widget build(BuildContext context) {
    final shader = _shader;
    final after = _pictures[widget.after];
    final before = _pictures[widget.before] ?? after;
    final clear = shader != null &&
        after != null &&
        before != null &&
        !MediaQuery.highContrastOf(context);
    return Listener(
      onPointerDown: _press,
      onPointerMove: (event) => _finger.value = event.localPosition,
      onPointerUp: _release,
      onPointerCancel: _release,
      child: Pressable(
        onTap: widget.onTap,
        pressedScale: 1.03,
        // 쉬지 않고 움직이므로 이 단추만 따로 다시 그리게 한다.
        child: RepaintBoundary(
          child: DecoratedBox(
            decoration: const ShapeDecoration(
              shape: StadiumBorder(),
              shadows: [
                BoxShadow(
                  color: Color(0x40000000),
                  blurRadius: 14,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: CustomPaint(
              painter: clear
                  ? _Glass(
                      shader: shader,
                      before: before,
                      after: after,
                      risen: widget.risen,
                      drift: _drift,
                      gather: _gather,
                      finger: _finger,
                      photo: widget.photo,
                      inset: widget.inset,
                    )
                  : const _Solid(),
              child: Container(
                constraints: const BoxConstraints(minHeight: 56),
                alignment: Alignment.center,
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                child: Text(
                  widget.label,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 19,
                    height: 1.3,
                    fontWeight: FontWeight.w800,
                    color: EditorColors.onAccent,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Picture {
  final ui.Image sharp;
  final ui.Image soft;

  const _Picture(this.sharp, this.soft);

  void dispose() {
    sharp.dispose();
    soft.dispose();
  }
}

class _Glass extends CustomPainter {
  /// 유리에 섞는 로고의 주황. 글자가 읽히는 만큼만 섞는다.
  static const _tint = [1.0, 0.64, 0.30, 0.56];

  final ui.FragmentShader shader;
  final _Picture before;
  final _Picture after;
  final Animation<double> risen;
  final Animation<double> drift;
  final Animation<double> gather;
  final ValueNotifier<Offset> finger;
  final Size photo;
  final double inset;

  _Glass({
    required this.shader,
    required this.before,
    required this.after,
    required this.risen,
    required this.drift,
    required this.gather,
    required this.finger,
    required this.photo,
    required this.inset,
  }) : super(repaint: Listenable.merge([risen, drift, gather, finger]));

  @override
  void paint(Canvas canvas, Size size) {
    final values = [
      size.width,
      size.height,
      photo.width,
      photo.height,
      inset,
      photo.height - inset - size.height,
      after.sharp.width.toDouble(),
      after.sharp.height.toDouble(),
      risen.value,
      drift.value * 2 * math.pi,
      finger.value.dx,
      finger.value.dy,
      AppMotion.easeOut.transform(gather.value),
      ..._tint,
    ];
    for (final (i, value) in values.indexed) {
      shader.setFloat(i, value);
    }
    shader
      ..setImageSampler(0, before.sharp)
      ..setImageSampler(1, after.sharp)
      ..setImageSampler(2, before.soft)
      ..setImageSampler(3, after.soft);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_Glass old) =>
      old.before != before || old.after != after || old.photo != photo;
}

class _Solid extends CustomPainter {
  const _Solid();

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRRect(
        RRect.fromRectAndRadius(
            Offset.zero & size, Radius.circular(size.height / 2)),
        Paint()..color = AppColors.accentOnDark,
      );

  @override
  bool shouldRepaint(_Solid old) => false;
}
