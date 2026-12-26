import 'gpu_ops.dart';
import 'image_operation.dart';
import 'reference_blur.dart';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:image/image.dart' as img;

// ─────────────────────────────────────────────────────────
//  기본 블러 함수들
// ─────────────────────────────────────────────────────────

/// 가우시안 블러. [radius]는 긴 변 [kBlurReferenceEdge]인 사진에서의 픽셀 수다.
img.Image gaussianBlur(img.Image image, int radius) {
  final state = ImagePipelineResult();
  for (final op in _gaussianBlurSteps(image, radius, state)) {
    op.resolveCpu();
  }
  return state.image;
}

Future<img.Image> gaussianBlurAsync(img.Image image, int radius,
    {GpuOps gpu = const GpuOps()}) async {
  final state = ImagePipelineResult();
  for (final op in _gaussianBlurSteps(image, radius, state)) {
    await gpu.resolve(op);
  }
  return state.image;
}

Iterable<ImageOperation> _gaussianBlurSteps(
    img.Image image, int radius, ImagePipelineResult state) sync* {
  if (radius <= 0 || image.width <= 1 || image.height <= 1) {
    state.image = image;
    return;
  }
  final rgb =
      img.Image(width: image.width, height: image.height, numChannels: 3);
  for (var y = 0; y < image.height; y++) {
    for (var x = 0; x < image.width; x++) {
      final pixel = image.getPixel(x, y);
      rgb.setPixelRgb(x, y, pixel.r.toInt(), pixel.g.toInt(), pixel.b.toInt());
    }
  }
  final safeRadius = math.min(
    radius.clamp(1, 30),
    maxReferenceRadius(image.width, image.height),
  );
  final blur = ReferenceBlur(rgb, safeRadius);
  yield blur.operation;
  final blurred = blur.result;
  final result =
      img.Image(width: image.width, height: image.height, numChannels: 4);
  for (var y = 0; y < image.height; y++) {
    for (var x = 0; x < image.width; x++) {
      final pixel = blurred.getPixel(x, y);
      final alpha = image.getPixel(x, y).a.toInt();
      result.setPixelRgba(
          x, y, pixel.r.toInt(), pixel.g.toInt(), pixel.b.toInt(), alpha);
    }
  }
  {
    state.image = result;
    return;
  }
}

/// 마스크 기반 블렌딩: mask=0 → original, mask=1 → blurred
img.Image applyBlurWithMask(
  img.Image original,
  img.Image blurred,
  Float32List mask,
) {
  assert(mask.length == original.width * original.height);
  final result =
      img.Image(width: original.width, height: original.height, numChannels: 4);

  for (int y = 0; y < original.height; y++) {
    for (int x = 0; x < original.width; x++) {
      final idx = y * original.width + x;
      final t = mask[idx].clamp(0.0, 1.0);
      final o = original.getPixel(x, y);
      final b = blurred.getPixel(x, y);
      final r = o.rNormalized + (b.rNormalized - o.rNormalized) * t;
      final g = o.gNormalized + (b.gNormalized - o.gNormalized) * t;
      final bv = o.bNormalized + (b.bNormalized - o.bNormalized) * t;
      result.setPixelRgba(
        x,
        y,
        (r.clamp(0.0, 1.0) * 255).round(),
        (g.clamp(0.0, 1.0) * 255).round(),
        (bv.clamp(0.0, 1.0) * 255).round(),
        o.a.toInt(),
      );
    }
  }
  return result;
}

// ─────────────────────────────────────────────────────────
//  Tilt-Shift
// ─────────────────────────────────────────────────────────

/// Linear Tilt-Shift: 포커스 밴드 내부는 선명, 외부는 블러
/// [focusCenter] 0.0~1.0 (상단~하단 비율)
/// [focusBandWidth] 0.0~1.0 (포커스 밴드 폭)
/// [maxBlur] 최대 블러 반경. 편집 화면 크기를 기준으로 하며 저장할 때도 같은 느낌이 난다.
img.Image applyLinearTiltShift({
  required img.Image image,
  required double focusCenter,
  required double focusBandWidth,
  required double maxBlur,
}) {
  final state = ImagePipelineResult();
  for (final op in _applyLinearTiltShiftSteps(
      image: image,
      focusCenter: focusCenter,
      focusBandWidth: focusBandWidth,
      maxBlur: maxBlur,
      state: state)) {
    op.resolveCpu();
  }
  return state.image;
}

Future<img.Image> applyLinearTiltShiftAsync({
  required img.Image image,
  required double focusCenter,
  required double focusBandWidth,
  required double maxBlur,
  GpuOps gpu = const GpuOps(),
}) async {
  final state = ImagePipelineResult();
  for (final op in _applyLinearTiltShiftSteps(
      image: image,
      focusCenter: focusCenter,
      focusBandWidth: focusBandWidth,
      maxBlur: maxBlur,
      state: state)) {
    await gpu.resolve(op);
  }
  return state.image;
}

Iterable<ImageOperation> _applyLinearTiltShiftSteps({
  required img.Image image,
  required double focusCenter,
  required double focusBandWidth,
  required double maxBlur,
  required ImagePipelineResult state,
}) sync* {
  if (maxBlur <= 0 || image.width <= 1 || image.height <= 1) {
    state.image = image;
    return;
  }
  yield* _gaussianBlurSteps(image, maxBlur.round().clamp(1, 20), state);
  final blurred = state.image;
  final mask = Float32List(image.width * image.height);
  final H = image.height.toDouble();
  final bandHalf = focusBandWidth.clamp(0.02, 1.0) / 2.0;
  final transition = math.min(0.1, math.max(0.01, bandHalf * 0.5));

  for (int y = 0; y < image.height; y++) {
    final yNorm = y / H;
    final dist = (yNorm - focusCenter).abs();
    double t;
    if (dist <= bandHalf - transition) {
      t = 0.0;
    } else if (dist >= bandHalf + transition) {
      t = 1.0;
    } else {
      t = ((dist - (bandHalf - transition)) / (2 * transition)).clamp(0.0, 1.0);
    }
    for (int x = 0; x < image.width; x++) {
      mask[y * image.width + x] = t.toDouble();
    }
  }
  state.image = applyBlurWithMask(image, blurred, mask);
  return;
}

/// Elliptical Tilt-Shift: 타원 포커스 영역
/// [centerX/Y] 0.0~1.0, [radiusX/Y] 0.0~1.0
img.Image applyEllipticalTiltShift({
  required img.Image image,
  required double centerX,
  required double centerY,
  required double radiusX,
  required double radiusY,
  required double maxBlur,
}) {
  final state = ImagePipelineResult();
  for (final op in _applyEllipticalTiltShiftSteps(
      image: image,
      centerX: centerX,
      centerY: centerY,
      radiusX: radiusX,
      radiusY: radiusY,
      maxBlur: maxBlur,
      state: state)) {
    op.resolveCpu();
  }
  return state.image;
}

Future<img.Image> applyEllipticalTiltShiftAsync({
  required img.Image image,
  required double centerX,
  required double centerY,
  required double radiusX,
  required double radiusY,
  required double maxBlur,
  GpuOps gpu = const GpuOps(),
}) async {
  final state = ImagePipelineResult();
  for (final op in _applyEllipticalTiltShiftSteps(
      image: image,
      centerX: centerX,
      centerY: centerY,
      radiusX: radiusX,
      radiusY: radiusY,
      maxBlur: maxBlur,
      state: state)) {
    await gpu.resolve(op);
  }
  return state.image;
}

Iterable<ImageOperation> _applyEllipticalTiltShiftSteps({
  required img.Image image,
  required double centerX,
  required double centerY,
  required double radiusX,
  required double radiusY,
  required double maxBlur,
  required ImagePipelineResult state,
}) sync* {
  if (maxBlur <= 0 ||
      radiusX <= 0 ||
      radiusY <= 0 ||
      image.width <= 1 ||
      image.height <= 1) {
    {
      state.image = image;
      return;
    }
  }
  yield* _gaussianBlurSteps(image, maxBlur.round().clamp(1, 20), state);
  final blurred = state.image;
  final mask = Float32List(image.width * image.height);
  final W = image.width.toDouble();
  final H = image.height.toDouble();
  const transition = 0.15;

  for (int y = 0; y < image.height; y++) {
    for (int x = 0; x < image.width; x++) {
      final nx = x / W - centerX;
      final ny = y / H - centerY;
      final ellDist = math.sqrt(
          (nx / radiusX) * (nx / radiusX) + (ny / radiusY) * (ny / radiusY));
      double t;
      if (ellDist <= 1.0 - transition) {
        t = 0.0;
      } else if (ellDist >= 1.0 + transition) {
        t = 1.0;
      } else {
        t = ((ellDist - (1.0 - transition)) / (2 * transition)).clamp(0.0, 1.0);
      }
      mask[y * image.width + x] = t.toDouble();
    }
  }
  state.image = applyBlurWithMask(image, blurred, mask);
  return;
}

// ─────────────────────────────────────────────────────────
//  Lens Blur (Depth-Map Guided)
// ─────────────────────────────────────────────────────────

/// Depth map 기반 적응적 블러 (렌즈 블러 효과)
/// [depthMap] 0~1 (0=가까움, 1=멈)
/// [focusDepth] 포커스 거리 0~1
/// [maxBlurRadius] 최대 블러 반경
img.Image applyLensBlur({
  required img.Image image,
  required Float32List depthMap,
  required double focusDepth,
  required double maxBlurRadius,
}) {
  final state = ImagePipelineResult();
  for (final op in _applyLensBlurSteps(
      image: image,
      depthMap: depthMap,
      focusDepth: focusDepth,
      maxBlurRadius: maxBlurRadius,
      state: state)) {
    op.resolveCpu();
  }
  return state.image;
}

Future<img.Image> applyLensBlurAsync({
  required img.Image image,
  required Float32List depthMap,
  required double focusDepth,
  required double maxBlurRadius,
  GpuOps gpu = const GpuOps(),
}) async {
  final state = ImagePipelineResult();
  for (final op in _applyLensBlurSteps(
      image: image,
      depthMap: depthMap,
      focusDepth: focusDepth,
      maxBlurRadius: maxBlurRadius,
      state: state)) {
    await gpu.resolve(op);
  }
  return state.image;
}

Iterable<ImageOperation> _applyLensBlurSteps({
  required img.Image image,
  required Float32List depthMap,
  required double focusDepth,
  required double maxBlurRadius,
  required ImagePipelineResult state,
}) sync* {
  if (maxBlurRadius <= 0 ||
      depthMap.length != image.width * image.height ||
      image.width <= 1 ||
      image.height <= 1) {
    {
      state.image = image;
      return;
    }
  }
  // 다단계 블러: 여러 반경으로 블러를 미리 계산하고 가중치 합성
  const int levels = 5;
  // Level zero must be the untouched source. The old implementation started
  // at a 1px blur, so even the exact focus plane was visibly softened.
  final blurredLevels = <img.Image>[image];
  for (int i = 1; i <= levels; i++) {
    final radius = (i * maxBlurRadius / levels).round().clamp(1, 25);
    yield* _gaussianBlurSteps(image, radius, state);
    blurredLevels.add(state.image);
  }

  final result =
      img.Image(width: image.width, height: image.height, numChannels: 4);
  final W = image.width;

  for (int y = 0; y < image.height; y++) {
    for (int x = 0; x < image.width; x++) {
      final depth = depthMap[y * W + x].clamp(0.0, 1.0);
      final depthDiff = (depth - focusDepth).abs();
      final scaledLevel = (depthDiff * levels).clamp(0.0, levels.toDouble());
      final lowLevel = scaledLevel.floor();
      final highLevel = scaledLevel.ceil().clamp(0, levels);
      final mix = scaledLevel - lowLevel;
      final low = blurredLevels[lowLevel].getPixel(x, y);
      final high = blurredLevels[highLevel].getPixel(x, y);
      final r = low.rNormalized + (high.rNormalized - low.rNormalized) * mix;
      final g = low.gNormalized + (high.gNormalized - low.gNormalized) * mix;
      final b = low.bNormalized + (high.bNormalized - low.bNormalized) * mix;
      final source = image.getPixel(x, y);
      result.setPixelRgba(
        x,
        y,
        (r * 255).round(),
        (g * 255).round(),
        (b * 255).round(),
        source.a.toInt(),
      );
    }
  }
  {
    state.image = result;
    return;
  }
}
