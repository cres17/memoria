import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// 사진을 얼마나 확대해 어디를 보고 있는지.
///
/// 가운데 보이는 자리를 사진 기준 0~1로 기억하므로, 아래 조절 칸이 열리고
/// 닫혀 사진 크기가 달라져도 보던 곳이 그대로 유지된다.
class PhotoZoomController extends ChangeNotifier {
  static const double maxScale = 6;

  double _scale = 1;
  Offset _center = const Offset(0.5, 0.5);

  double get scale => _scale;
  bool get isZoomed => _scale > 1.01;

  void reset() {
    if (_scale == 1 && _center == const Offset(0.5, 0.5)) return;
    _scale = 1;
    _center = const Offset(0.5, 0.5);
    notifyListeners();
  }

  /// 확대하지 않은 화면의 [scenePoint]가 화면의 [position]에 오도록 맞춘다.
  void focus({
    required double scale,
    required Offset scenePoint,
    required Offset position,
    required Size viewport,
    required Rect photo,
  }) {
    if (photo.isEmpty) return;
    _scale = scale.clamp(1.0, maxScale);
    final translation = _clamp(
      position - scenePoint * _scale,
      viewport,
      photo,
    );
    final middle =
        (viewport.center(Offset.zero) - translation) / _scale - photo.topLeft;
    _center = Offset(middle.dx / photo.width, middle.dy / photo.height);
    notifyListeners();
  }

  Offset translation(Size viewport, Rect photo) {
    final middle = photo.topLeft +
        Offset(_center.dx * photo.width, _center.dy * photo.height);
    return _clamp(
      viewport.center(Offset.zero) - middle * _scale,
      viewport,
      photo,
    );
  }

  /// 사진 바깥의 빈 곳이 화면 안으로 끌려 들어오지 않게 막는다.
  Offset _clamp(Offset value, Size viewport, Rect photo) {
    double axis(double t, double view, double start, double end) {
      final length = (end - start) * _scale;
      if (length <= view) return (view - length) / 2 - start * _scale;
      return t.clamp(view - end * _scale, -start * _scale);
    }

    return Offset(
      axis(value.dx, viewport.width, photo.left, photo.right),
      axis(value.dy, viewport.height, photo.top, photo.bottom),
    );
  }
}

/// 두 손가락 확대·이동, 길게 눌러 원본 보기를 사진과 그 위 표시에 함께 적용한다.
class PhotoZoomArea extends StatefulWidget {
  final PhotoZoomController controller;

  /// 확대하지 않았을 때 사진이 놓인 자리.
  final Rect photo;
  final bool zoomEnabled;

  /// 두 번 눌러 확대. 사진을 눌러 쓰는 도구에서는 반응이 늦어지므로 끈다.
  final bool doubleTapEnabled;

  /// 한 손가락으로 길게 누르고 있는 동안 원본을 보여 준다.
  final ValueChanged<bool>? onHoldOriginal;
  final VoidCallback? onZoomEnd;
  final Widget child;

  const PhotoZoomArea({
    super.key,
    required this.controller,
    required this.photo,
    this.zoomEnabled = true,
    this.doubleTapEnabled = true,
    this.onHoldOriginal,
    this.onZoomEnd,
    required this.child,
  });

  @override
  State<PhotoZoomArea> createState() => _PhotoZoomAreaState();
}

class _PhotoZoomAreaState extends State<PhotoZoomArea> {
  Size _viewport = Size.zero;
  double _startScale = 1;
  Offset _startScenePoint = Offset.zero;
  Offset _doubleTapPosition = Offset.zero;
  bool _holding = false;

  Offset _toScene(Offset position) =>
      (position - widget.controller.translation(_viewport, widget.photo)) /
      widget.controller.scale;

  void _onStart(ScaleStartDetails details) {
    _startScale = widget.controller.scale;
    _startScenePoint = _toScene(details.localFocalPoint);
  }

  void _onUpdate(ScaleUpdateDetails details) {
    if (details.pointerCount < 2 && !widget.controller.isZoomed) return;
    widget.controller.focus(
      scale: _startScale * details.scale,
      scenePoint: _startScenePoint,
      position: details.localFocalPoint,
      viewport: _viewport,
      photo: widget.photo,
    );
  }

  void _onEnd(ScaleEndDetails details) {
    if (widget.controller.scale < 1.05) widget.controller.reset();
    widget.onZoomEnd?.call();
  }

  void _setHolding(bool holding) {
    if (_holding == holding) return;
    _holding = holding;
    widget.onHoldOriginal?.call(holding);
  }

  void _onDoubleTap() {
    if (widget.controller.isZoomed) {
      widget.controller.reset();
    } else {
      widget.controller.focus(
        scale: 2.5,
        scenePoint: _toScene(_doubleTapPosition),
        position: _doubleTapPosition,
        viewport: _viewport,
        photo: widget.photo,
      );
    }
    widget.onZoomEnd?.call();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _viewport = constraints.biggest;
        return RawGestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          gestures: {
            if (widget.zoomEnabled)
              _PinchGestureRecognizer:
                  GestureRecognizerFactoryWithHandlers<_PinchGestureRecognizer>(
                _PinchGestureRecognizer.new,
                (recognizer) => recognizer
                  ..onStart = _onStart
                  ..onUpdate = _onUpdate
                  ..onEnd = _onEnd,
              ),
            if (widget.zoomEnabled && widget.doubleTapEnabled)
              DoubleTapGestureRecognizer: GestureRecognizerFactoryWithHandlers<
                  DoubleTapGestureRecognizer>(
                DoubleTapGestureRecognizer.new,
                (recognizer) => recognizer
                  ..onDoubleTapDown =
                      ((details) => _doubleTapPosition = details.localPosition)
                  ..onDoubleTap = _onDoubleTap,
              ),
            if (widget.onHoldOriginal != null)
              LongPressGestureRecognizer: GestureRecognizerFactoryWithHandlers<
                  LongPressGestureRecognizer>(
                () => LongPressGestureRecognizer(
                  duration: const Duration(milliseconds: 250),
                ),
                (recognizer) => recognizer
                  ..onLongPressStart = ((_) => _setHolding(true))
                  ..onLongPressEnd = ((_) => _setHolding(false))
                  ..onLongPressCancel = (() => _setHolding(false)),
              ),
          },
          child: ClipRect(
            child: AnimatedBuilder(
              animation: widget.controller,
              child: widget.child,
              builder: (context, child) {
                final scale = widget.controller.scale;
                final offset =
                    widget.controller.translation(_viewport, widget.photo);
                return Transform(
                  transform: Matrix4.identity()
                    ..setEntry(0, 0, scale)
                    ..setEntry(1, 1, scale)
                    ..setEntry(0, 3, scale == 1 ? 0 : offset.dx)
                    ..setEntry(1, 3, scale == 1 ? 0 : offset.dy),
                  child: child,
                );
              },
            ),
          ),
        );
      },
    );
  }
}

/// 두 번째 손가락이 닿는 순간 확대로 정해, 지우개·브러시가 잘못 찍히지 않게 한다.
class _PinchGestureRecognizer extends ScaleGestureRecognizer {
  @override
  void handleEvent(PointerEvent event) {
    super.handleEvent(event);
    if (event is PointerDownEvent && pointerCount >= 2) {
      resolve(GestureDisposition.accepted);
    }
  }
}
