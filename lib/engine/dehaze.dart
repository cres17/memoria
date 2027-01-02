import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// 뿌연 안개나 미세먼지를 걷어 낸다. [amount]는 0~100.
///
/// 맑은 곳은 세 색 가운데 하나가 아주 어둡고, 안개가 낀 곳은 셋 다 밝다. 그 차이로 자리마다
/// 안개가 얼마나 꼈는지 어림하고, 안개의 색을 그만큼 덜어 낸다. 어림은 줄인 사진에서 하고
/// 밝기 윤곽을 따라 펴서, 건물과 하늘 사이에 번진 테가 생기지 않는다.
img.Image applyDehaze(img.Image image, double amount) {
  final strength = (amount / 100).clamp(0.0, 1.0);
  if (strength == 0) return image;
  final width = image.width, height = image.height;
  final source = image.getBytes(order: img.ChannelOrder.rgba);

  final scale = math.min(1.0, _smallEdge / math.max(width, height));
  final w = math.max(1, (width * scale).round());
  final h = math.max(1, (height * scale).round());
  final small = _shrink(source, width, height, w, h);
  final count = w * h;
  final reach = math.max(1, (math.max(w, h) / 45).round());

  // 안개의 색. 세 색이 모두 가장 밝은 자리에서 고른다.
  final darkest = Float32List(count);
  for (var i = 0; i < count; i++) {
    darkest[i] =
        math.min(small[i * 3], math.min(small[i * 3 + 1], small[i * 3 + 2]));
  }
  final dark = _lowest(darkest, w, h, reach);
  final order = List<int>.generate(count, (i) => i)
    ..sort((a, b) => dark[b].compareTo(dark[a]));
  final brightest = math.max(1, count ~/ 100);
  final air = Float64List(3);
  for (final i in order.take(brightest)) {
    for (var c = 0; c < 3; c++) {
      air[c] += small[i * 3 + c] / brightest;
    }
  }
  for (var c = 0; c < 3; c++) {
    air[c] = air[c].clamp(0.55, 1.0);
  }

  // 자리마다 남은 빛의 비율. 1이면 안개가 없다.
  for (var i = 0; i < count; i++) {
    darkest[i] = math.min(small[i * 3] / air[0],
        math.min(small[i * 3 + 1] / air[1], small[i * 3 + 2] / air[2]));
  }
  final clear = _lowest(darkest, w, h, reach);
  final guide = Float32List(count);
  for (var i = 0; i < count; i++) {
    clear[i] = 1 - 0.92 * strength * clear[i].clamp(0.0, 1.0);
    guide[i] = _luminance(small[i * 3], small[i * 3 + 1], small[i * 3 + 2]);
  }
  final (slope, base) = _followEdges(clear, guide, w, h, reach * 4);

  // 걷어 내면 사진이 어두워진다. 평균 밝기의 절반쯤을 되돌린다.
  var before = 0.0, after = 0.0;
  for (var i = 0; i < count; i++) {
    final t = (slope[i] * guide[i] + base[i]).clamp(_leastClear, 1.0);
    final airLight = _luminance(air[0], air[1], air[2]);
    before += guide[i];
    after += ((guide[i] - airLight) / t + airLight).clamp(0.0, 1.0);
  }
  final lift = after <= 0 || before <= after
      ? 1.0
      : math
          .pow(
              math.log((after / count).clamp(0.05, 0.95)) /
                  math.log((before / count).clamp(0.05, 0.95)),
              -0.55)
          .toDouble()
          .clamp(0.6, 1.0);
  final curve = Uint8List.fromList([
    for (var i = 0; i < 1024; i++)
      (math.pow(i / 1023, lift) * 255).round().clamp(0, 255),
  ]);

  final out = Uint8List(source.length);
  final stepX = w / width, stepY = h / height;
  for (var y = 0, at = 0; y < height; y++) {
    final v = ((y + 0.5) * stepY - 0.5).clamp(0.0, h - 1.0);
    final y0 = v.toInt(), y1 = math.min(y0 + 1, h - 1);
    final ty = v - y0;
    for (var x = 0; x < width; x++, at += 4) {
      final u = ((x + 0.5) * stepX - 0.5).clamp(0.0, w - 1.0);
      final x0 = u.toInt(), x1 = math.min(x0 + 1, w - 1);
      final tx = u - x0;
      final a = y0 * w + x0, b = y0 * w + x1;
      final c = y1 * w + x0, d = y1 * w + x1;
      final k = (1 - ty) * (slope[a] + (slope[b] - slope[a]) * tx) +
          ty * (slope[c] + (slope[d] - slope[c]) * tx);
      final m = (1 - ty) * (base[a] + (base[b] - base[a]) * tx) +
          ty * (base[c] + (base[d] - base[c]) * tx);
      final r = source[at] / 255, g = source[at + 1] / 255;
      final bl = source[at + 2] / 255;
      final t = (k * _luminance(r, g, bl) + m).clamp(_leastClear, 1.0);
      out[at] = _tone(curve, (r - air[0]) / t + air[0]);
      out[at + 1] = _tone(curve, (g - air[1]) / t + air[1]);
      out[at + 2] = _tone(curve, (bl - air[2]) / t + air[2]);
      out[at + 3] = source[at + 3];
    }
  }
  return img.Image.fromBytes(
    width: width,
    height: height,
    bytes: out.buffer,
    numChannels: 4,
  );
}

const _smallEdge = 360;

/// 아주 짙은 곳까지 다 걷으면 노이즈만 남는다.
const _leastClear = 0.22;

double _luminance(double r, double g, double b) =>
    0.2126 * r + 0.7152 * g + 0.0722 * b;

int _tone(Uint8List curve, double value) =>
    curve[(value.clamp(0.0, 1.0) * 1023).round()];

/// 칸마다 평균을 내어 줄인 RGB(0~1).
Float32List _shrink(Uint8List from, int width, int height, int w, int h) {
  final sum = Float64List(w * h * 3);
  final n = Int32List(w * h);
  for (var y = 0, at = 0; y < height; y++) {
    final row = y * h ~/ height * w;
    for (var x = 0; x < width; x++, at += 4) {
      final i = row + x * w ~/ width;
      sum[i * 3] += from[at];
      sum[i * 3 + 1] += from[at + 1];
      sum[i * 3 + 2] += from[at + 2];
      n[i]++;
    }
  }
  final out = Float32List(w * h * 3);
  for (var i = 0; i < n.length; i++) {
    for (var c = 0; c < 3; c++) {
      out[i * 3 + c] = sum[i * 3 + c] / (n[i] * 255);
    }
  }
  return out;
}

/// 둘레 [reach]칸 안의 가장 작은 값.
Float32List _lowest(Float32List from, int w, int h, int reach) {
  final rows = Float32List(from.length), out = Float32List(from.length);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var low = double.infinity;
      for (var k = math.max(0, x - reach);
          k <= math.min(w - 1, x + reach);
          k++) {
        low = math.min(low, from[y * w + k]);
      }
      rows[y * w + x] = low;
    }
  }
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var low = double.infinity;
      for (var k = math.max(0, y - reach);
          k <= math.min(h - 1, y + reach);
          k++) {
        low = math.min(low, rows[k * w + x]);
      }
      out[y * w + x] = low;
    }
  }
  return out;
}

/// [value]를 [guide]의 일차식으로 나타낸 기울기와 절편. 밝기가 갈리는 곳에서만 값이 갈린다.
(Float32List, Float32List) _followEdges(
    Float32List value, Float32List guide, int w, int h, int reach) {
  final n = value.length;
  final cross = Float32List(n), square = Float32List(n);
  for (var i = 0; i < n; i++) {
    cross[i] = value[i] * guide[i];
    square[i] = guide[i] * guide[i];
  }
  final meanValue = _average(value, w, h, reach);
  final meanGuide = _average(guide, w, h, reach);
  final meanCross = _average(cross, w, h, reach);
  final meanSquare = _average(square, w, h, reach);
  final slope = Float32List(n), base = Float32List(n);
  for (var i = 0; i < n; i++) {
    final spread = meanSquare[i] - meanGuide[i] * meanGuide[i];
    slope[i] = (meanCross[i] - meanGuide[i] * meanValue[i]) / (spread + 0.001);
    base[i] = meanValue[i] - slope[i] * meanGuide[i];
  }
  return (_average(slope, w, h, reach), _average(base, w, h, reach));
}

Float32List _average(Float32List from, int w, int h, int reach) {
  // 왼쪽 위부터 더한 표에서 네모 안의 합을 바로 얻는다.
  final table = Float64List((w + 1) * (h + 1));
  for (var y = 0; y < h; y++) {
    var row = 0.0;
    for (var x = 0; x < w; x++) {
      row += from[y * w + x];
      table[(y + 1) * (w + 1) + x + 1] = table[y * (w + 1) + x + 1] + row;
    }
  }
  final out = Float32List(from.length);
  for (var y = 0; y < h; y++) {
    final top = math.max(0, y - reach), low = math.min(h, y + reach + 1);
    for (var x = 0; x < w; x++) {
      final left = math.max(0, x - reach), right = math.min(w, x + reach + 1);
      out[y * w + x] = (table[low * (w + 1) + right] -
              table[top * (w + 1) + right] -
              table[low * (w + 1) + left] +
              table[top * (w + 1) + left]) /
          ((low - top) * (right - left));
    }
  }
  return out;
}
