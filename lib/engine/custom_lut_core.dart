import 'dart:math' as math;
import 'dart:typed_data';

import 'color_utils.dart';

const int customLutDim = 65;

/// Lightweight checks that catch the most destructive LUT failures before a
/// generated filter is persisted. The thresholds intentionally allow a stylized
/// look; they only reject discontinuities, collapse, and broad hard clipping.
class LutSafetyReport {
  final bool validEncoding;
  final bool hasNonFiniteValues;
  final double interiorClipRatio;
  final double maxAdjacentDelta;
  final double neutralLuminanceRange;
  final int neutralInversions;
  final double primaryMinChroma;

  /// 일부러 흑백·단색조로 만든 LUT. 원색의 채도가 사라지는 것을 오류로 보지 않는다.
  final bool monochrome;

  const LutSafetyReport({
    required this.validEncoding,
    required this.hasNonFiniteValues,
    required this.interiorClipRatio,
    required this.maxAdjacentDelta,
    required this.neutralLuminanceRange,
    required this.neutralInversions,
    required this.primaryMinChroma,
    this.monochrome = false,
  });

  const LutSafetyReport.invalid()
      : validEncoding = false,
        hasNonFiniteValues = true,
        interiorClipRatio = 1.0,
        maxAdjacentDelta = double.infinity,
        neutralLuminanceRange = 0.0,
        neutralInversions = 1,
        primaryMinChroma = 0.0,
        monochrome = false;

  bool get isSafe =>
      validEncoding &&
      !hasNonFiniteValues &&
      interiorClipRatio <= 0.08 &&
      maxAdjacentDelta <= 0.35 &&
      neutralInversions == 0 &&
      neutralLuminanceRange >= 0.55 &&
      (monochrome || primaryMinChroma >= 0.05);

  Map<String, dynamic> toJson() => {
        'validEncoding': validEncoding,
        'hasNonFiniteValues': hasNonFiniteValues,
        'interiorClipRatio': interiorClipRatio,
        'maxAdjacentDelta': maxAdjacentDelta,
        'neutralLuminanceRange': neutralLuminanceRange,
        'neutralInversions': neutralInversions,
        'primaryMinChroma': primaryMinChroma,
        if (monochrome) 'monochrome': true,
        'isSafe': isSafe,
      };
}

/// A persisted LUT must always be safe to apply. When a candidate is too
/// aggressive, we blend it back toward identity in deterministic steps.
class ConstrainedLutResult {
  final Uint8List bytes;
  final double appliedStrength;
  final LutSafetyReport report;
  final String? fallbackReason;

  const ConstrainedLutResult({
    required this.bytes,
    required this.appliedStrength,
    required this.report,
    this.fallbackReason,
  });
}

Uint8List buildIdentityCustomLut({int dim = customLutDim}) {
  final values = Uint16List(dim * dim * dim * 3);
  final maxIndex = (dim - 1).toDouble();
  var i = 0;
  for (var b = 0; b < dim; b++) {
    for (var g = 0; g < dim; g++) {
      for (var r = 0; r < dim; r++) {
        values[i++] = floatToHalf(r / maxIndex);
        values[i++] = floatToHalf(g / maxIndex);
        values[i++] = floatToHalf(b / maxIndex);
      }
    }
  }
  return values.buffer.asUint8List();
}

LutSafetyReport inspectCustomLutSafety(
  Uint8List lutBytes, {
  int dim = customLutDim,
  bool monochrome = false,
}) {
  if (dim < 2 || lutBytes.offsetInBytes.isOdd) {
    return const LutSafetyReport.invalid();
  }

  final expectedBytes = dim * dim * dim * 3 * 2;
  if (lutBytes.lengthInBytes < expectedBytes) {
    return const LutSafetyReport.invalid();
  }

  final values = lutBytes.buffer.asUint16List(
    lutBytes.offsetInBytes,
    expectedBytes ~/ 2,
  );
  var hasNonFiniteValues = false;

  int indexOf(int r, int g, int b) => (r + g * dim + b * dim * dim) * 3;

  double valueAt(int r, int g, int b, int c) {
    final value = halfToFloat(values[indexOf(r, g, b) + c]);
    if (!value.isFinite) {
      hasNonFiniteValues = true;
      return 0.0;
    }
    return value;
  }

  var interiorCount = 0;
  var interiorClipped = 0;
  var maxAdjacentDelta = 0.0;

  void compareNeighbors(
    int r1,
    int g1,
    int b1,
    int r2,
    int g2,
    int b2,
  ) {
    final dr = valueAt(r1, g1, b1, 0) - valueAt(r2, g2, b2, 0);
    final dg = valueAt(r1, g1, b1, 1) - valueAt(r2, g2, b2, 1);
    final db = valueAt(r1, g1, b1, 2) - valueAt(r2, g2, b2, 2);
    final delta = math.sqrt(dr * dr + dg * dg + db * db);
    if (delta > maxAdjacentDelta) maxAdjacentDelta = delta;
  }

  for (var b = 0; b < dim; b++) {
    for (var g = 0; g < dim; g++) {
      for (var r = 0; r < dim; r++) {
        final isInterior = r > 0 &&
            r < dim - 1 &&
            g > 0 &&
            g < dim - 1 &&
            b > 0 &&
            b < dim - 1;
        for (var c = 0; c < 3; c++) {
          final value = valueAt(r, g, b, c);
          if (isInterior) {
            interiorCount++;
            if (value <= 0.0001 || value >= 0.9999) interiorClipped++;
          }
        }
        if (r + 1 < dim) compareNeighbors(r, g, b, r + 1, g, b);
        if (g + 1 < dim) compareNeighbors(r, g, b, r, g + 1, b);
        if (b + 1 < dim) compareNeighbors(r, g, b, r, g, b + 1);
      }
    }
  }

  var previousLuminance = double.negativeInfinity;
  var firstNeutralLuminance = 0.0;
  var lastNeutralLuminance = 0.0;
  var neutralInversions = 0;
  for (var i = 0; i < dim; i++) {
    final r = valueAt(i, i, i, 0);
    final g = valueAt(i, i, i, 1);
    final b = valueAt(i, i, i, 2);
    final luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b;
    if (i == 0) firstNeutralLuminance = luminance;
    if (luminance + 0.001 < previousLuminance) neutralInversions++;
    previousLuminance = luminance;
    lastNeutralLuminance = luminance;
  }

  double chromaAt(int r, int g, int b) {
    final cr = valueAt(r, g, b, 0);
    final cg = valueAt(r, g, b, 1);
    final cb = valueAt(r, g, b, 2);
    return math.max(cr, math.max(cg, cb)) - math.min(cr, math.min(cg, cb));
  }

  final primaryMinChroma = math.min(
    chromaAt(dim - 1, 0, 0),
    math.min(chromaAt(0, dim - 1, 0), chromaAt(0, 0, dim - 1)),
  );

  return LutSafetyReport(
    validEncoding: true,
    hasNonFiniteValues: hasNonFiniteValues,
    interiorClipRatio:
        interiorCount == 0 ? 1.0 : interiorClipped / interiorCount,
    maxAdjacentDelta: maxAdjacentDelta,
    neutralLuminanceRange: lastNeutralLuminance - firstNeutralLuminance,
    neutralInversions: neutralInversions,
    primaryMinChroma: primaryMinChroma,
    monochrome: monochrome,
  );
}

ConstrainedLutResult constrainCustomLut(
  Uint8List lutBytes, {
  int dim = customLutDim,
  List<double> strengthSteps = const [1.0, 0.75, 0.5, 0.25],
  bool monochrome = false,
}) {
  final originalReport =
      inspectCustomLutSafety(lutBytes, dim: dim, monochrome: monochrome);
  if (!originalReport.validEncoding || originalReport.hasNonFiniteValues) {
    final identity = buildIdentityCustomLut(dim: dim);
    return ConstrainedLutResult(
      bytes: identity,
      appliedStrength: 0.0,
      report: inspectCustomLutSafety(identity, dim: dim),
      fallbackReason: 'lut_safety_identity_fallback',
    );
  }

  for (final strength in strengthSteps) {
    final candidate = strength == 1.0
        ? Uint8List.fromList(lutBytes)
        : _blendLutWithIdentity(lutBytes, strength, dim: dim);
    final report =
        inspectCustomLutSafety(candidate, dim: dim, monochrome: monochrome);
    if (report.isSafe) {
      return ConstrainedLutResult(
        bytes: candidate,
        appliedStrength: strength,
        report: report,
        fallbackReason: strength == 1.0 ? null : 'lut_safety_strength_reduced',
      );
    }
  }

  final identity = buildIdentityCustomLut(dim: dim);
  return ConstrainedLutResult(
    bytes: identity,
    appliedStrength: 0.0,
    report: inspectCustomLutSafety(identity, dim: dim),
    fallbackReason: 'lut_safety_identity_fallback',
  );
}

Uint8List _blendLutWithIdentity(
  Uint8List lutBytes,
  double strength, {
  required int dim,
}) {
  final expectedBytes = dim * dim * dim * 3 * 2;
  if (lutBytes.offsetInBytes.isOdd || lutBytes.lengthInBytes < expectedBytes) {
    return buildIdentityCustomLut(dim: dim);
  }

  final source = lutBytes.buffer.asUint16List(
    lutBytes.offsetInBytes,
    expectedBytes ~/ 2,
  );
  final output = Uint16List(source.length);
  final maxIndex = (dim - 1).toDouble();
  var i = 0;
  for (var b = 0; b < dim; b++) {
    for (var g = 0; g < dim; g++) {
      for (var r = 0; r < dim; r++) {
        final identity = [r / maxIndex, g / maxIndex, b / maxIndex];
        for (var c = 0; c < 3; c++) {
          final value = halfToFloat(source[i]);
          final safeValue = value.isFinite ? value : identity[c];
          output[i] = floatToHalf(
            identity[c] + (safeValue - identity[c]) * strength,
          );
          i++;
        }
      }
    }
  }
  return output.buffer.asUint8List();
}

RgbColor applyCustomLut(Uint8List lutBytes, RgbColor rgb,
    {int dim = customLutDim}) {
  final lut = lutBytes.buffer.asUint16List();
  final maxIdx = (dim - 1).toDouble();

  final ri = rgb.r * maxIdx;
  final gi = rgb.g * maxIdx;
  final bi = rgb.b * maxIdx;

  final r0 = ri.floor().clamp(0, dim - 2);
  final r1 = (r0 + 1).clamp(0, dim - 1);
  final g0 = gi.floor().clamp(0, dim - 2);
  final g1 = (g0 + 1).clamp(0, dim - 1);
  final b0 = bi.floor().clamp(0, dim - 2);
  final b1 = (b0 + 1).clamp(0, dim - 1);

  final rf = ri - r0;
  final gf = gi - g0;
  final bf = bi - b0;

  RgbColor sample(int r, int g, int b) {
    final i = (r + g * dim + b * dim * dim) * 3;
    return RgbColor(
      halfToFloat(lut[i]),
      halfToFloat(lut[i + 1]),
      halfToFloat(lut[i + 2]),
    );
  }

  RgbColor lerp(RgbColor a, RgbColor b, double t) => RgbColor(
        a.r + (b.r - a.r) * t,
        a.g + (b.g - a.g) * t,
        a.b + (b.b - a.b) * t,
      );

  final c000 = sample(r0, g0, b0);
  final c100 = sample(r1, g0, b0);
  final c010 = sample(r0, g1, b0);
  final c110 = sample(r1, g1, b0);
  final c001 = sample(r0, g0, b1);
  final c101 = sample(r1, g0, b1);
  final c011 = sample(r0, g1, b1);
  final c111 = sample(r1, g1, b1);

  final c00 = lerp(c000, c100, rf);
  final c10 = lerp(c010, c110, rf);
  final c01 = lerp(c001, c101, rf);
  final c11 = lerp(c011, c111, rf);

  final c0 = lerp(c00, c10, gf);
  final c1 = lerp(c01, c11, gf);

  return lerp(c0, c1, bf).clamp01();
}

int floatToHalf(double value) {
  final f32 = Float32List(1)..[0] = value.clamp(0.0, 1.0);
  final bits = f32.buffer.asUint32List()[0];
  final sign = (bits >> 31) & 0x1;
  var exp = ((bits >> 23) & 0xFF) - 127 + 15;
  var mantissa = (bits >> 13) & 0x3FF;
  if (exp <= 0) {
    exp = 0;
    mantissa = 0;
  }
  if (exp >= 31) {
    exp = 31;
    mantissa = 0;
  }
  return (sign << 15) | (exp << 10) | mantissa;
}

double halfToFloat(int half) {
  final sign = (half >> 15) & 0x1;
  final exp = (half >> 10) & 0x1F;
  final mantissa = half & 0x3FF;
  if (exp == 0) return 0.0;
  if (exp == 31) return sign == 0 ? double.infinity : double.negativeInfinity;
  final e = exp - 15;
  final m = 1.0 + mantissa / 1024.0;
  return (sign == 0 ? 1.0 : -1.0) * m * math.pow(2.0, e);
}

class DecodedLut {
  final Float32List values;
  final int dim;

  DecodedLut(this.values, this.dim);
}

final Expando<DecodedLut> _lutCache = Expando<DecodedLut>();

DecodedLut decodeCustomLut(Uint8List bytes) {
  final cached = _lutCache[bytes];
  if (cached != null) return cached;

  const dim = customLutDim; // 65
  const numElements = dim * dim * dim * 3;

  final halfList =
      bytes.buffer.asUint16List(bytes.offsetInBytes, bytes.lengthInBytes ~/ 2);
  final values = Float32List(numElements);

  for (int i = 0; i < numElements; i++) {
    values[i] = halfToFloat(halfList[i]);
  }

  final decoded = DecodedLut(values, dim);
  _lutCache[bytes] = decoded;
  return decoded;
}

DecodedLut? tryDecodeCustomLut(Uint8List? bytes) {
  if (bytes == null ||
      bytes.length < customLutDim * customLutDim * customLutDim * 3 * 2) {
    return null;
  }
  try {
    return decodeCustomLut(bytes);
  } on Object {
    // Invalid optional LUT data disables the LUT; the base adjustments remain.
    return null;
  }
}

RgbColor applyDecodedCustomLut(DecodedLut decoded, RgbColor rgb) {
  final values = decoded.values;
  final dim = decoded.dim;
  final maxIdx = (dim - 1).toDouble();

  final ri = rgb.r * maxIdx;
  final gi = rgb.g * maxIdx;
  final bi = rgb.b * maxIdx;

  final r0 = ri.floor().clamp(0, dim - 2);
  final r1 = (r0 + 1).clamp(0, dim - 1);
  final g0 = gi.floor().clamp(0, dim - 2);
  final g1 = (g0 + 1).clamp(0, dim - 1);
  final b0 = bi.floor().clamp(0, dim - 2);
  final b1 = (b0 + 1).clamp(0, dim - 1);

  final rf = ri - r0;
  final gf = gi - g0;
  final bf = bi - b0;

  RgbColor sample(int r, int g, int b) {
    final i = (r + g * dim + b * dim * dim) * 3;
    return RgbColor(
      values[i],
      values[i + 1],
      values[i + 2],
    );
  }

  RgbColor lerp(RgbColor a, RgbColor b, double t) => RgbColor(
        a.r + (b.r - a.r) * t,
        a.g + (b.g - a.g) * t,
        a.b + (b.b - a.b) * t,
      );

  final c000 = sample(r0, g0, b0);
  final c100 = sample(r1, g0, b0);
  final c010 = sample(r0, g1, b0);
  final c110 = sample(r1, g1, b0);
  final c001 = sample(r0, g0, b1);
  final c101 = sample(r1, g0, b1);
  final c011 = sample(r0, g1, b1);
  final c111 = sample(r1, g1, b1);

  final c00 = lerp(c000, c100, rf);
  final c10 = lerp(c010, c110, rf);
  final c01 = lerp(c001, c101, rf);
  final c11 = lerp(c011, c111, rf);

  final c0 = lerp(c00, c10, gf);
  final c1 = lerp(c01, c11, gf);

  return lerp(c0, c1, bf).clamp01();
}

(double, double, double) applyDecodedCustomLutFlat(
    DecodedLut decoded, double r, double g, double b) {
  final values = decoded.values;
  final dim = decoded.dim;
  final maxIdx = (dim - 1).toDouble();

  final ri = r * maxIdx;
  final gi = g * maxIdx;
  final bi = b * maxIdx;

  final r0 = ri.floor().clamp(0, dim - 2);
  final r1 = (r0 + 1).clamp(0, dim - 1);
  final g0 = gi.floor().clamp(0, dim - 2);
  final g1 = (g0 + 1).clamp(0, dim - 1);
  final b0 = bi.floor().clamp(0, dim - 2);
  final b1 = (b0 + 1).clamp(0, dim - 1);

  final rf = ri - r0;
  final gf = gi - g0;
  final bf = bi - b0;

  final i000 = (r0 + g0 * dim + b0 * dim * dim) * 3;
  final i100 = (r1 + g0 * dim + b0 * dim * dim) * 3;
  final i010 = (r0 + g1 * dim + b0 * dim * dim) * 3;
  final i110 = (r1 + g1 * dim + b0 * dim * dim) * 3;
  final i001 = (r0 + g0 * dim + b1 * dim * dim) * 3;
  final i101 = (r1 + g0 * dim + b1 * dim * dim) * 3;
  final i011 = (r0 + g1 * dim + b1 * dim * dim) * 3;
  final i111 = (r1 + g1 * dim + b1 * dim * dim) * 3;

  final r000 = values[i000];
  final g000 = values[i000 + 1];
  final b000 = values[i000 + 2];
  final r100 = values[i100];
  final g100 = values[i100 + 1];
  final b100 = values[i100 + 2];
  final r010 = values[i010];
  final g010 = values[i010 + 1];
  final b010 = values[i010 + 2];
  final r110 = values[i110];
  final g110 = values[i110 + 1];
  final b110 = values[i110 + 2];
  final r001 = values[i001];
  final g001 = values[i001 + 1];
  final b001 = values[i001 + 2];
  final r101 = values[i101];
  final g101 = values[i101 + 1];
  final b101 = values[i101 + 2];
  final r011 = values[i011];
  final g011 = values[i011 + 1];
  final b011 = values[i011 + 2];
  final r111 = values[i111];
  final g111 = values[i111 + 1];
  final b111 = values[i111 + 2];

  final r00 = r000 + (r100 - r000) * rf;
  final g00 = g000 + (g100 - g000) * rf;
  final b00 = b000 + (b100 - b000) * rf;

  final r10 = r010 + (r110 - r010) * rf;
  final g10 = g010 + (g110 - g010) * rf;
  final b10 = b010 + (b110 - b010) * rf;

  final r01 = r001 + (r101 - r001) * rf;
  final g01 = g001 + (g101 - g001) * rf;
  final b01 = b001 + (b101 - b001) * rf;

  final r11 = r011 + (r111 - r011) * rf;
  final g11 = g011 + (g111 - g011) * rf;
  final b11 = b011 + (b111 - b011) * rf;

  final r0L = r00 + (r10 - r00) * gf;
  final g0L = g00 + (g10 - g00) * gf;
  final b0L = b00 + (b10 - b00) * gf;

  final r1L = r01 + (r11 - r01) * gf;
  final g1L = g01 + (g11 - g01) * gf;
  final b1L = b01 + (b11 - b01) * gf;

  final rFinal = (r0L + (r1L - r0L) * bf).clamp(0.0, 1.0);
  final gFinal = (g0L + (g1L - g0L) * bf).clamp(0.0, 1.0);
  final bFinal = (b0L + (b1L - b0L) * bf).clamp(0.0, 1.0);

  return (rFinal, gFinal, bFinal);
}
