import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'custom_lut_core.dart';

/// `.cube` 파일의 글을 앱의 필터 파일(65칸 half float)로 바꾼다. 읽을 수 없으면 null이다.
///
/// 3차원 표는 사이를 이어 65칸으로 맞추고, 1차원 표는 세 색에 따로 입힌다.
Uint8List? cubeToFilter(Uint8List file) {
  final table = _CubeTable.parse(file);
  if (table == null) return null;
  final out = Uint16List(customLutDim * customLutDim * customLutDim * 3);
  const last = customLutDim - 1;
  var at = 0;
  for (var b = 0; b <= last; b++) {
    for (var g = 0; g <= last; g++) {
      for (var r = 0; r <= last; r++) {
        for (final value in table.lookup(r / last, g / last, b / last)) {
          out[at++] = floatToHalf(value.clamp(0.0, 1.0));
        }
      }
    }
  }
  return out.buffer.asUint8List();
}

class _CubeTable {
  static const _largest = 129, _longest = 65536;

  final int size;
  final bool solid;
  final List<double> low;
  final List<double> high;
  final Float64List values;

  const _CubeTable(this.size, this.solid, this.low, this.high, this.values);

  static _CubeTable? parse(Uint8List file) {
    var size = 0;
    var solid = true;
    var low = const [0.0, 0.0, 0.0];
    var high = const [1.0, 1.0, 1.0];
    Float64List? values;
    var count = 0;
    // 이름에 어떤 글자가 들어 있어도 숫자는 읽을 수 있게 한다.
    final text = utf8.decode(file, allowMalformed: true);
    for (final raw in const LineSplitter().convert(text)) {
      final line = raw.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      final words = line.split(RegExp(r'\s+'));
      switch (words.first.toUpperCase()) {
        case 'TITLE' || 'LUT_IN_VIDEO_RANGE' || 'LUT_OUT_VIDEO_RANGE':
          continue;
        case 'LUT_3D_SIZE' || 'LUT_1D_SIZE':
          if (values != null || words.length < 2) return null;
          solid = words.first.toUpperCase() == 'LUT_3D_SIZE';
          size = int.tryParse(words[1]) ?? 0;
          if (size < 2 || size > (solid ? _largest : _longest)) return null;
          values = Float64List((solid ? size * size * size : size) * 3);
        case 'DOMAIN_MIN':
          low = _numbers(words.skip(1)) ?? low;
        case 'DOMAIN_MAX':
          high = _numbers(words.skip(1)) ?? high;
        case 'LUT_3D_INPUT_RANGE' || 'LUT_1D_INPUT_RANGE':
          final a = double.tryParse(words.elementAtOrNull(1) ?? '');
          final b = double.tryParse(words.elementAtOrNull(2) ?? '');
          if (a == null || b == null) return null;
          low = [a, a, a];
          high = [b, b, b];
        default:
          final rgb = _numbers(words);
          if (rgb == null || values == null || count + 3 > values.length) {
            return null;
          }
          values.setAll(count, rgb);
          count += 3;
      }
    }
    if (values == null || count != values.length) return null;
    for (var c = 0; c < 3; c++) {
      if (high[c] <= low[c]) return null;
    }
    return _CubeTable(size, solid, low, high, values);
  }

  static List<double>? _numbers(Iterable<String> words) {
    final found = [for (final word in words) double.tryParse(word)];
    if (found.length < 3) return null;
    final three = found.take(3).toList();
    return three.every((value) => value != null && value.isFinite)
        ? [for (final value in three) value!]
        : null;
  }

  List<double> lookup(double r, double g, double b) {
    final at = [
      for (final (c, value) in [r, g, b].indexed)
        ((value - low[c]) / (high[c] - low[c])).clamp(0.0, 1.0) * (size - 1),
    ];
    if (!solid) {
      return [
        for (var c = 0; c < 3; c++)
          () {
            final i = math.min(at[c].toInt(), size - 2);
            final t = at[c] - i;
            return values[i * 3 + c] * (1 - t) + values[i * 3 + 3 + c] * t;
          }(),
      ];
    }
    final cell = [for (final v in at) math.min(v.toInt(), size - 2)];
    final out = [0.0, 0.0, 0.0];
    for (var corner = 0; corner < 8; corner++) {
      var weight = 1.0;
      var index = 0;
      // 빨강이 가장 빨리 변한다.
      for (var axis = 2; axis >= 0; axis--) {
        final up = (corner >> axis) & 1;
        final t = at[axis] - cell[axis];
        weight *= up == 1 ? t : 1 - t;
        index = index * size + cell[axis] + up;
      }
      if (weight == 0) continue;
      for (var c = 0; c < 3; c++) {
        out[c] += values[index * 3 + c] * weight;
      }
    }
    return out;
  }
}
