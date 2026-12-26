import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'image_operation.dart';

/// 편집 화면이 보여 주는 사진의 긴 변. 흐림 반지름은 모두 이 크기를 기준으로 한다.
const int kBlurReferenceEdge = 720;

/// 사진이 기준 크기의 몇 배인지.
///
/// 기준보다 작은 사진은 편집 화면에서도 키우지 않고 그대로 보여 주므로 1이다.
double blurScaleFor(int width, int height) =>
    math.max(1.0, math.max(width, height) / kBlurReferenceEdge);

/// 좁은 사진에서 흐림이 짧은 변의 1/8을 넘지 않게 하는, 기준 크기에서의 반지름.
int maxReferenceRadius(int width, int height) => math.max(
      1,
      math.min(width, height) / blurScaleFor(width, height) ~/ 8,
    );

/// 줄인 사진에서 흐릴 때 쓰는 가장 작은 반지름. 이보다 작으면 다시 키울 때
/// 생기는 부드러움이 원하던 흐림보다 눈에 띈다.
const int _minWorkingRadius = 6;

/// 사진의 크기와 상관없이 같은 느낌으로 흐린다.
///
/// 반지름을 픽셀 수 그대로 쓰면 화면(긴 변 720)에서 본 흐림이 12MP로 저장할 때는
/// 다섯 배쯤 좁아져 약하게 보인다. 그래서 기준 크기에서의 [radius]를 받아 사진
/// 크기에 맞춰 넓힌다. 넓은 흐림을 원본 크기에서 그대로 계산하면 수십 초가 걸리므로,
/// 줄인 사진에서 흐린 뒤 다시 키운다. 넓게 흐린 사진에는 가는 무늬가 남지 않아
/// 결과가 거의 같다.
///
/// [operation]을 계산한 뒤 [result]를 읽는다. 줄이지 않을 때는 [ImageOperation.blur]처럼
/// 입력 사진을 제자리에서 바꾼다.
class ReferenceBlur {
  final ImageOperation operation;
  final int _width;
  final int _height;
  final bool _reduced;

  ReferenceBlur._(this.operation, img.Image source, this._reduced)
      : _width = source.width,
        _height = source.height;

  factory ReferenceBlur(img.Image source, int radius) {
    final wide = radius * blurScaleFor(source.width, source.height);
    final working = math.max(radius, _minWorkingRadius);
    final factor = wide / working;
    if (factor < 1.5 || !hasPlainBytes(source)) {
      return ReferenceBlur._(
        ImageOperation.blur(source, wide.round()),
        source,
        false,
      );
    }
    return ReferenceBlur._(
      ImageOperation.blur(reduceByArea(source, factor), working),
      source,
      true,
    );
  }

  img.Image get result {
    final blurred = operation.result!;
    return _reduced ? enlargeSmoothly(blurred, _width, _height) : blurred;
  }
}

/// [reduceByArea]와 [enlargeSmoothly]가 바이트를 바로 읽을 수 있는 사진인지.
bool hasPlainBytes(img.Image image) =>
    image.format == img.Format.uint8 &&
    !image.hasPalette &&
    (image.numChannels == 3 || image.numChannels == 4);

/// 한 칸에 들어가는 픽셀을 넓이만큼 평균 내어 [factor]배 줄인다.
img.Image reduceByArea(img.Image source, double factor) {
  final width = source.width;
  final height = source.height;
  final nc = source.numChannels;
  final outWidth = math.max(1, (width / factor).round());
  final outHeight = math.max(1, (height / factor).round());
  final columns = _AreaCells(width, outWidth);
  final rows = _AreaCells(height, outHeight);
  final from = source.toUint8List();
  final out = img.Image(width: outWidth, height: outHeight, numChannels: nc);
  final to = out.toUint8List();

  final line = Float64List(outWidth * nc);
  // 원본의 한 줄은 많아야 결과의 두 줄에 걸친다.
  var current = Float64List(outWidth * nc);
  var next = Float64List(outWidth * nc);
  final scale = 1.0 / (columns.size * rows.size);
  var row = 0;

  void finish() {
    final base = row * outWidth * nc;
    for (var i = 0; i < current.length; i++) {
      to[base + i] = (current[i] * scale + 0.5).toInt();
    }
    final done = current;
    current = next;
    next = done..fillRange(0, done.length, 0);
    row++;
  }

  var i = 0;
  for (var y = 0; y < height; y++) {
    line.fillRange(0, line.length, 0);
    for (var x = 0; x < width; x++) {
      final cell = columns.index[x] * nc;
      final w0 = columns.weight[x];
      if (w0 >= 1) {
        for (var c = 0; c < nc; c++) {
          line[cell + c] += from[i++];
        }
      } else {
        final w1 = 1 - w0;
        for (var c = 0; c < nc; c++) {
          final v = from[i++];
          line[cell + c] += v * w0;
          line[cell + nc + c] += v * w1;
        }
      }
    }
    while (rows.index[y] > row) {
      finish();
    }
    final w0 = rows.weight[y];
    for (var k = 0; k < line.length; k++) {
      current[k] += line[k] * w0;
    }
    if (w0 < 1) {
      final w1 = 1 - w0;
      for (var k = 0; k < line.length; k++) {
        next[k] += line[k] * w1;
      }
    }
  }
  while (row < outHeight) {
    finish();
  }
  return out;
}

/// 원본의 각 픽셀이 들어가는 칸과, 그 칸에 들어가는 비율. 나머지는 다음 칸에 들어간다.
class _AreaCells {
  final double size;
  final Int32List index;
  final Float64List weight;

  _AreaCells(int length, int cells)
      : size = length / cells,
        index = Int32List(length),
        weight = Float64List(length) {
    for (var i = 0; i < length; i++) {
      final cell = math.min((i / size).floor(), cells - 1);
      final end = (cell + 1) * size;
      index[i] = cell;
      weight[i] =
          cell == cells - 1 ? 1.0 : (end - i).clamp(0.0, 1.0).toDouble();
    }
  }
}

/// 이웃한 네 픽셀을 섞어 [width]×[height]로 키운다.
img.Image enlargeSmoothly(img.Image source, int width, int height) {
  final nc = source.numChannels;
  final columns = LinearSteps(source.width, width);
  final rows = LinearSteps(source.height, height);
  final from = source.toUint8List();
  final out = img.Image(width: width, height: height, numChannels: nc);
  final to = out.toUint8List();
  final stride = source.width * nc;
  final line = Float64List(stride);

  var o = 0;
  for (var y = 0; y < height; y++) {
    final top = rows.low[y] * stride;
    final bottom = rows.high[y] * stride;
    final fy = rows.mix[y];
    for (var k = 0; k < stride; k++) {
      final a = from[top + k];
      line[k] = a + (from[bottom + k] - a) * fy;
    }
    for (var x = 0; x < width; x++) {
      final left = columns.low[x] * nc;
      final right = columns.high[x] * nc;
      final fx = columns.mix[x];
      for (var c = 0; c < nc; c++) {
        final a = line[left + c];
        to[o++] = (a + (line[right + c] - a) * fx + 0.5).toInt();
      }
    }
  }
  return out;
}

/// 길이 [from]을 [to]로 늘릴 때, 각 자리에서 섞을 두 칸과 비율.
class LinearSteps {
  final Int32List low;
  final Int32List high;
  final Float64List mix;

  LinearSteps(int from, int to)
      : low = Int32List(to),
        high = Int32List(to),
        mix = Float64List(to) {
    for (var i = 0; i < to; i++) {
      final at = ((i + 0.5) * from / to - 0.5).clamp(0.0, from - 1.0);
      final cell = at.floor();
      low[i] = cell;
      high[i] = math.min(cell + 1, from - 1);
      mix[i] = at - cell;
    }
  }
}
