import 'gpu_ops.dart';
import 'reference_blur.dart';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:image/image.dart' as img;

// ─────────────────────────────────────────────────────────
//  아티스틱 이펙트 정의
// ─────────────────────────────────────────────────────────

enum ArtisticEffect {
  none,
  dramaDark1,
  dramaDark2,
  dramaBright1,
  dramaBright2,
  drama1,
  drama2,
  hdrFine,
  hdrNature,
  hdrPeople,
  hdrStrong,
}

extension ArtisticEffectX on ArtisticEffect {
  String get l10nKey {
    switch (this) {
      case ArtisticEffect.none:
        return 'effect.none';
      case ArtisticEffect.drama1:
        return 'effect.drama_1';
      case ArtisticEffect.drama2:
        return 'effect.drama_2';
      case ArtisticEffect.dramaBright1:
        return 'effect.drama_bright_1';
      case ArtisticEffect.dramaBright2:
        return 'effect.drama_bright_2';
      case ArtisticEffect.dramaDark1:
        return 'effect.drama_dark_1';
      case ArtisticEffect.dramaDark2:
        return 'effect.drama_dark_2';
      case ArtisticEffect.hdrFine:
        return 'effect.hdr_fine';
      case ArtisticEffect.hdrNature:
        return 'effect.hdr_nature';
      case ArtisticEffect.hdrPeople:
        return 'effect.hdr_people';
      case ArtisticEffect.hdrStrong:
        return 'effect.hdr_strong';
    }
  }
}

// ─────────────────────────────────────────────────────────
//  메인 적용 함수
// ─────────────────────────────────────────────────────────

/// 아티스틱 이펙트를 이미지에 적용합니다. [strength] 0.0~1.0
Future<img.Image> applyArtisticEffect(
  img.Image image,
  ArtisticEffect effect, {
  GpuOps gpu = const GpuOps(),
  double strength = 1.0,
}) async {
  if (effect == ArtisticEffect.none || strength <= 0) return image;

  switch (effect) {
    case ArtisticEffect.drama1:
      return _applyDrama(image, strength,
          contrast: 60, clarity: 40, saturation: -10, gpu: gpu);
    case ArtisticEffect.drama2:
      return _applyDrama(image, strength,
          contrast: 80, clarity: 60, saturation: -25, gpu: gpu);
    case ArtisticEffect.dramaBright1:
      return _applyDrama(image, strength,
          contrast: 25, exposure: 0.3, clarity: 30, gpu: gpu);
    case ArtisticEffect.dramaBright2:
      return _applyDrama(image, strength,
          contrast: 30, exposure: 0.5, clarity: 50, gpu: gpu);
    case ArtisticEffect.dramaDark1:
      return _applyDrama(image, strength,
          contrast: 50, exposure: -0.3, shadows: -30, gpu: gpu);
    case ArtisticEffect.dramaDark2:
      return _applyDrama(image, strength,
          contrast: 70, exposure: -0.5, shadows: -50, vignette: 0.4, gpu: gpu);
    case ArtisticEffect.hdrFine:
      return _applyHdr(image, strength,
          compression: 0.7, detailBoost: 1.2, gpu: gpu);
    case ArtisticEffect.hdrNature:
      return _applyHdr(image, strength,
          compression: 0.8, detailBoost: 1.5, satBoost: 15, gpu: gpu);
    case ArtisticEffect.hdrPeople:
      return _applyHdr(image, strength,
          compression: 0.75, detailBoost: 1.0, gpu: gpu);
    case ArtisticEffect.hdrStrong:
      return _applyHdr(image, strength,
          compression: 0.5, detailBoost: 2.0, gpu: gpu);
    default:
      return image;
  }
}

// ─────────────────────────────────────────────────────────
//  개별 이펙트 구현
// ─────────────────────────────────────────────────────────

// ── Drama ────────────────────────────────────────────────
Future<img.Image> _applyDrama(
  img.Image image,
  double strength, {
  double contrast = 0,
  double clarity = 0,
  double saturation = 0,
  double exposure = 0,
  double shadows = 0,
  double vignette = 0,
  GpuOps gpu = const GpuOps(),
}) async {
  final s = strength.clamp(0.0, 1.0);
  if (s <= 0) return image;
  final blurred =
      clarity == 0 ? null : await _rgbGaussianBlur(image, 7, gpu: gpu);
  final localRanges = blurred == null ? null : _LocalRanges(image);
  final result =
      img.Image(width: image.width, height: image.height, numChannels: 4);
  final contrastAmount = (contrast * s / 100.0).clamp(-0.95, 0.95);
  final exposureEv = exposure * s;
  final exposureFactor = math.pow(2.0, exposureEv).toDouble();
  final highlightLift = exposureEv > 0 ? 1.0 - 1.0 / exposureFactor : 0.0;
  final saturationFactor = 1.0 + saturation * s / 100.0;
  final shadowAdjustment = shadows * s / 100.0 * 0.5;
  final clarityAmount = clarity * s / 100.0 * 0.7;
  final width = image.width.toDouble();
  final height = image.height.toDouble();

  double contrastCurve(double value) =>
      (value + contrastAmount * (value - 0.5) * 4.0 * value * (1.0 - value))
          .clamp(0.0, 1.0);
  double expose(double value) => exposureEv > 0
      ? value + (1.0 - value) * highlightLift
      : (value * exposureFactor).clamp(0.0, 1.0);

  for (var y = 0; y < image.height; y++) {
    for (var x = 0; x < image.width; x++) {
      final source = image.getPixel(x, y);
      var r = expose(contrastCurve(source.rNormalized.toDouble()));
      var g = expose(contrastCurve(source.gNormalized.toDouble()));
      var b = expose(contrastCurve(source.bNormalized.toDouble()));

      var luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b;
      r = luminance + (r - luminance) * saturationFactor;
      g = luminance + (g - luminance) * saturationFactor;
      b = luminance + (b - luminance) * saturationFactor;

      if (shadowAdjustment != 0) {
        final shadowMask = (0.5 - luminance).clamp(0.0, 0.5) * 2.0;
        r += shadowAdjustment * shadowMask;
        g += shadowAdjustment * shadowMask;
        b += shadowAdjustment * shadowMask;
      }

      if (blurred != null && clarityAmount != 0) {
        final low = blurred.getPixel(x, y);
        final lowLum = 0.2126 * low.rNormalized +
            0.7152 * low.gNormalized +
            0.0722 * low.bNormalized;
        final sourceLum = 0.2126 * source.rNormalized +
            0.7152 * source.gNormalized +
            0.0722 * source.bNormalized;
        final detail = sourceLum - lowLum;
        final localRange = localRanges!.at(x, y);
        // Ignore flat sensor noise and hard step edges. Clarity should reveal
        // texture, not create dark/bright outlines around silhouettes.
        final detailGate = _smoothStep(0.008, 0.03, detail.abs()) *
            (1.0 - _smoothStep(0.08, 0.22, detail.abs())) *
            (1.0 - _smoothStep(0.08, 0.18, localRange));
        final clarityDelta = detail * clarityAmount * detailGate;
        r += clarityDelta;
        g += clarityDelta;
        b += clarityDelta;
      }

      if (vignette != 0) {
        final dx = x / width - 0.5;
        final dy = y / height - 0.5;
        final distance = math.sqrt(dx * dx + dy * dy) / 0.707;
        final mask =
            (1.0 - distance * distance * vignette * s * 0.8).clamp(0.0, 1.0);
        r *= mask;
        g *= mask;
        b *= mask;
      }

      result.setPixelRgba(
        x,
        y,
        _quantizeWithoutNewClipping(r, source.r.toInt()),
        _quantizeWithoutNewClipping(g, source.g.toInt()),
        _quantizeWithoutNewClipping(b, source.b.toInt()),
        source.a.toInt(),
      );
    }
  }
  return result;
}

/// 각 자리 둘레(반지름 2픽셀)의 밝기 차이. 선명도가 윤곽선을 건너뛰는 데 쓴다.
///
/// 큰 사진은 편집 화면 크기로 줄여 잰다. 원본 크기에서 재면 윤곽선이 여러 픽셀에
/// 걸쳐 완만해져, 화면에서는 건너뛴 곳을 저장할 때 또렷하게 만든다.
class _LocalRanges {
  static const _radius = 2;

  final img.Image _image;
  LinearSteps? _columns;
  LinearSteps? _rows;
  Float64List? _values;
  int _width = 0;

  _LocalRanges(this._image) {
    final scale = blurScaleFor(_image.width, _image.height);
    if (scale < 1.5 || !hasPlainBytes(_image)) return;
    final small = reduceByArea(_image, scale);
    _width = small.width;
    final values = Float64List(small.width * small.height);
    for (var y = 0, i = 0; y < small.height; y++) {
      for (var x = 0; x < small.width; x++) {
        values[i++] = _localLuminanceRange(small, x, y, _radius);
      }
    }
    _values = values;
    _columns = LinearSteps(small.width, _image.width);
    _rows = LinearSteps(small.height, _image.height);
  }

  double at(int x, int y) {
    final values = _values;
    if (values == null) return _localLuminanceRange(_image, x, y, _radius);
    final columns = _columns!;
    final rows = _rows!;
    final top = rows.low[y] * _width;
    final bottom = rows.high[y] * _width;
    final left = columns.low[x];
    final right = columns.high[x];
    final fx = columns.mix[x];
    final upper =
        values[top + left] + (values[top + right] - values[top + left]) * fx;
    final lower = values[bottom + left] +
        (values[bottom + right] - values[bottom + left]) * fx;
    return upper + (lower - upper) * rows.mix[y];
  }
}

double _localLuminanceRange(
  img.Image image,
  int centerX,
  int centerY,
  int radius,
) {
  var minimum = 1.0;
  var maximum = 0.0;
  final startX = math.max(0, centerX - radius);
  final endX = math.min(image.width - 1, centerX + radius);
  final startY = math.max(0, centerY - radius);
  final endY = math.min(image.height - 1, centerY + radius);
  for (var y = startY; y <= endY; y++) {
    for (var x = startX; x <= endX; x++) {
      final pixel = image.getPixel(x, y);
      final luminance = 0.2126 * pixel.rNormalized +
          0.7152 * pixel.gNormalized +
          0.0722 * pixel.bNormalized;
      minimum = math.min(minimum, luminance);
      maximum = math.max(maximum, luminance);
    }
  }
  return maximum - minimum;
}

int _quantizeWithoutNewClipping(double value, int source) {
  final quantized = (value.clamp(0.0, 1.0) * 255).round();
  if (source < 255 && quantized == 255) return source;
  if (source > 0 && quantized == 0) return source;
  return quantized;
}

// ── HDR Scape: Local Tone Mapping ────────────────────────
Future<img.Image> _applyHdr(
  img.Image image,
  double strength, {
  double compression = 0.7,
  double detailBoost = 1.2,
  double satBoost = 0,
  GpuOps gpu = const GpuOps(),
}) async {
  final blurred = await _rgbGaussianBlur(image, 8, gpu: gpu);
  final result =
      img.Image(width: image.width, height: image.height, numChannels: 4);
  final compressionAmount = (1.0 - compression).clamp(0.0, 1.0);
  // Prevent low-amplitude sensor noise from becoming false local detail.
  final detailAmount = (detailBoost - 1.0).clamp(0.0, 1.2) * 0.65;

  for (int y = 0; y < image.height; y++) {
    for (int x = 0; x < image.width; x++) {
      final o = image.getPixel(x, y);
      final lo = blurred.getPixel(x, y);

      final r = o.rNormalized.toDouble();
      final g = o.gNormalized.toDouble();
      final b = o.bNormalized.toDouble();
      final sourceLum = 0.2126 * r + 0.7152 * g + 0.0722 * b;
      final baseLum = 0.2126 * lo.rNormalized +
          0.7152 * lo.gNormalized +
          0.0722 * lo.bNormalized;
      final detail = sourceLum - baseLum;
      final noiseGate = _smoothStep(0.012, 0.075, detail.abs());

      // A bounded S-shaped luminance curve compresses highlights and lifts
      // shadows without the hue shifts and harsh clipping caused by per-RGB
      // local contrast. Local detail is gated in flat/noisy regions.
      final toneBase = baseLum +
          compressionAmount * 1.4 * baseLum * (1.0 - baseLum) * (0.5 - baseLum);
      final targetLum = (toneBase + detail * (1.0 + detailAmount * noiseGate))
          .clamp(0.0, 1.0);
      final lumaScale = sourceLum > 0.0001 ? targetLum / sourceLum : 0.0;
      var nr = (r * lumaScale).clamp(0.0, 1.0);
      var ng = (g * lumaScale).clamp(0.0, 1.0);
      var nb = (b * lumaScale).clamp(0.0, 1.0);

      if (satBoost != 0) {
        final saturation = 1.0 + satBoost / 100.0;
        nr = (targetLum + (nr - targetLum) * saturation).clamp(0.0, 1.0);
        ng = (targetLum + (ng - targetLum) * saturation).clamp(0.0, 1.0);
        nb = (targetLum + (nb - targetLum) * saturation).clamp(0.0, 1.0);
      }

      final blendR = r + (nr - r) * strength;
      final blendG = g + (ng - g) * strength;
      final blendB = b + (nb - b) * strength;
      result.setPixelRgba(
        x,
        y,
        (blendR.clamp(0.0, 1.0) * 255).round(),
        (blendG.clamp(0.0, 1.0) * 255).round(),
        (blendB.clamp(0.0, 1.0) * 255).round(),
        o.a.toInt(),
      );
    }
  }
  return result;
}

double _smoothStep(double edge0, double edge1, double value) {
  final t = ((value - edge0) / (edge1 - edge0)).clamp(0.0, 1.0);
  return t * t * (3.0 - 2.0 * t);
}

Future<img.Image> _rgbGaussianBlur(img.Image image, int preferredRadius,
    {GpuOps gpu = const GpuOps()}) async {
  // image 4.8's separable Gaussian path assumes RGB storage for some layouts.
  // Use an explicit RGB buffer and keep the radius below the shortest edge.
  final blurInput =
      img.Image(width: image.width, height: image.height, numChannels: 3);
  for (var y = 0; y < image.height; y++) {
    for (var x = 0; x < image.width; x++) {
      final pixel = image.getPixel(x, y);
      blurInput.setPixelRgb(
          x, y, pixel.r.toInt(), pixel.g.toInt(), pixel.b.toInt());
    }
  }
  final radius = math.min(
    preferredRadius,
    maxReferenceRadius(image.width, image.height),
  );
  final blur = ReferenceBlur(blurInput, radius);
  await gpu.resolve(blur.operation);
  return blur.result;
}
