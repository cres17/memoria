import 'dart:convert';
import 'dart:io' show ZLibCodec;
import 'dart:math' as math;
import 'dart:typed_data';

import 'camera_texture.dart';
import 'custom_lut_core.dart';

// 내가 만든 필터를 글자로 바꿔 주고받는다. 65칸 색 표를 성긴 표로 줄이고, 원래 색에서 달라진
// 만큼만 이웃과의 차이로 적어 압축한다. 받는 쪽은 부드러운 곡선으로 다시 채운다. 참조 사진이나
// 견본 그림은 넣지 않는다.

const String _prefix = 'MEMORIA1:';
final _pattern = RegExp('$_prefix([A-Za-z0-9_\\-\\s]+);');

/// 이보다 긴 글은 필터 코드로 보지 않는다.
const int _maxCode = 24000;

/// 색 표를 적는 간격. 1/128이면 눈으로 구분되지 않는다.
const int _steps = 128;

/// 성긴 표의 칸 수. 작은 것부터 시험해 원래 필터와 충분히 가까운 첫 번째를 쓴다.
const List<int> _sizes = [9, 13, 17];

/// 받아들일 차이(0~255 기준): 모든 색의 평균과, 차이가 큰 쪽 1%의 경계.
const double _meanLimit = 1.2, _tailLimit = 9;

const int _flagTexture = 1, _flagMono = 2;
const int _nodes = customLutDim * customLutDim * customLutDim;
const int _lutLength = _nodes * 6;

/// 코드에서 읽은 필터.
class SharedFilter {
  final String name;
  final double intensity;

  /// 바로 저장해 쓸 수 있는 필터 파일의 내용.
  final Uint8List lut;

  const SharedFilter({
    required this.name,
    required this.intensity,
    required this.lut,
  });
}

/// 필터를 코드로 바꾼다. 읽을 수 없는 필터 파일이면 null이다.
String? encodeFilterCode({
  required String name,
  required double intensity,
  required Uint8List lut,
  bool monochrome = false,
}) {
  if (lut.length < _lutLength) return null;
  final full = _readLut(lut);
  if (full.any((value) => !value.isFinite)) return null;

  late Int32List steps;
  late int size;
  for (size in _sizes) {
    steps = _sample(full, size);
    if (size == _sizes.last || _isClose(full, _fill(steps, size))) break;
  }

  final texture = CameraTexture.attachedTo(lut);
  final title = utf8.encode(name.trim());
  final body = BytesBuilder()
    ..addByte(
        (texture == null ? 0 : _flagTexture) | (monochrome ? _flagMono : 0))
    ..addByte(size)
    ..addByte((intensity.clamp(0.0, 1.0) * 200).round())
    ..addByte(math.min(title.length, 255))
    ..add(title.take(255).toList());
  if (texture case (final look, final amount)?) {
    final values = [amount, ...look.toValues()];
    final data = ByteData(values.length * 4);
    for (final (i, value) in values.indexed) {
      data.setFloat32(i * 4, value, Endian.little);
    }
    body.add(data.buffer.asUint8List());
  }
  _writeSteps(body, steps, size);
  final bytes = body.takeBytes();
  final checked = BytesBuilder()
    ..add(_checksum(bytes))
    ..add(bytes);
  final packed = ZLibCodec(level: 9, raw: true).encode(checked.takeBytes());
  return '$_prefix${base64Url.encode(packed).replaceAll('=', '')};';
}

/// 글 안에서 필터 코드를 찾아 읽는다. 코드가 없거나 잘렸거나 망가졌으면 null이다.
SharedFilter? decodeFilterCode(String text) {
  final code = _pattern.firstMatch(text)?.group(1);
  if (code == null || code.length > _maxCode) return null;
  try {
    final compact = code.replaceAll(RegExp(r'\s'), '');
    final bytes = Uint8List.fromList(ZLibCodec(raw: true)
        .decode(base64Url.decode(base64Url.normalize(compact))));
    final body = Uint8List.sublistView(bytes, 4);
    final sum = _checksum(body);
    for (var i = 0; i < 4; i++) {
      if (bytes[i] != sum[i]) return null;
    }

    final flags = body[0], size = body[1], title = body[3];
    if (!_sizes.contains(size)) return null;
    var at = 4 + title;
    final name =
        utf8.decode(Uint8List.sublistView(body, 4, at), allowMalformed: true);
    CameraTexture? texture;
    var amount = 0.0;
    if (flags & _flagTexture != 0) {
      const length = (1 + CameraTexture.valueCount) * 4;
      final data = ByteData.sublistView(body, at, at + length);
      final values = [
        for (var i = 0; i < length; i += 4) data.getFloat32(i, Endian.little),
      ];
      if (values.any((value) => !value.isFinite || value.abs() > 1000)) {
        return null;
      }
      amount = values.first.clamp(0.0, 2.0);
      texture = CameraTexture.fromValues(values.sublist(1));
      at += length;
    }
    // 남이 준 값이므로 앱에서 만든 필터와 같은 안전 검사를 거친다.
    final checked = constrainCustomLut(
      _writeLut(_fill(_readSteps(body, at, size), size)),
      monochrome: flags & _flagMono != 0,
    );
    if (checked.appliedStrength == 0) return null;
    return SharedFilter(
      name: name,
      intensity: (body[2] / 200).clamp(0.0, 1.0),
      lut: texture == null
          ? checked.bytes
          : texture.attachTo(checked.bytes, amount),
    );
  } on Object {
    return null;
  }
}

Float64List _readLut(Uint8List lut) {
  final data = ByteData.sublistView(lut, 0, _lutLength);
  return Float64List.fromList([
    for (var i = 0; i < _nodes * 3; i++)
      halfToFloat(data.getUint16(i * 2, Endian.little)),
  ]);
}

Uint8List _writeLut(Float64List values) {
  final data = ByteData(_lutLength);
  for (final (i, value) in values.indexed) {
    data.setUint16(i * 2, floatToHalf(value), Endian.little);
  }
  return data.buffer.asUint8List();
}

/// 성긴 표. 색마다 (초록, 빨강-초록, 파랑-초록)으로 바꿔 서로 닮은 값을 덜어 낸다.
Int32List _sample(Float64List full, int size) {
  final out = Int32List(size * size * size * 3);
  final jump = (customLutDim - 1) ~/ (size - 1);
  var to = 0;
  for (var b = 0; b < size; b++) {
    for (var g = 0; g < size; g++) {
      for (var r = 0; r < size; r++) {
        final from = ((b * customLutDim + g) * customLutDim + r) * jump * 3;
        int step(int channel, int own) =>
            ((full[from + channel] - own / (size - 1)) * _steps).round();
        final green = step(1, g);
        out[to++] = green;
        out[to++] = step(0, r) - green;
        out[to++] = step(2, b) - green;
      }
    }
  }
  return out;
}

/// 성긴 표를 캣멀롬 곡선으로 65칸까지 채운다.
Float64List _fill(Int32List steps, int size) {
  var values = Float64List(steps.length);
  for (var i = 0; i < steps.length; i += 3) {
    final green = steps[i];
    values[i] = (steps[i + 1] + green) / _steps;
    values[i + 1] = green / _steps;
    values[i + 2] = (steps[i + 2] + green) / _steps;
  }
  final weights = _curve(size);
  // 축을 하나씩 늘린다. 매번 가장 안쪽 축을 늘려 바깥으로 돌린다.
  var dims = [size, size, size];
  for (var axis = 0; axis < 3; axis++) {
    final [outer, middle, inner] = dims;
    final next = Float64List(outer * middle * customLutDim * 3);
    for (var o = 0; o < outer; o++) {
      for (var m = 0; m < middle; m++) {
        final row = (o * middle + m) * inner * 3;
        for (var i = 0; i < customLutDim; i++) {
          final to = ((i * outer + o) * middle + m) * 3;
          final (first, four) = weights[i];
          for (var k = 0; k < four.length; k++) {
            final from = row + (first + k) * 3;
            next[to] += four[k] * values[from];
            next[to + 1] += four[k] * values[from + 1];
            next[to + 2] += four[k] * values[from + 2];
          }
        }
      }
    }
    values = next;
    dims = [customLutDim, outer, middle];
  }
  var at = 0;
  const last = customLutDim - 1;
  for (var b = 0; b <= last; b++) {
    for (var g = 0; g <= last; g++) {
      for (var r = 0; r <= last; r++) {
        for (final own in [r, g, b]) {
          values[at] = (values[at] + own / last).clamp(0.0, 1.0);
          at++;
        }
      }
    }
  }
  return values;
}

/// 65칸의 각 자리가 성긴 칸 어디부터 네 개를 얼마씩 섞는지.
List<(int, List<double>)> _curve(int size) => [
      for (var i = 0; i < customLutDim; i++)
        () {
          final x = i * (size - 1) / (customLutDim - 1);
          final cell = math.min(x.floor(), size - 2);
          final t = x - cell;
          final w = [
            -0.5 * t + t * t - 0.5 * t * t * t,
            1 - 2.5 * t * t + 1.5 * t * t * t,
            0.5 * t + 2 * t * t - 1.5 * t * t * t,
            -0.5 * t * t + 0.5 * t * t * t,
          ];
          // 표 밖의 칸은 끝의 기울기를 그대로 이어 본다.
          if (cell == 0) {
            return (0, [w[1] + 2 * w[0], w[2] - w[0], w[3]]);
          }
          if (cell == size - 2) {
            return (cell - 1, [w[0], w[1] - w[3], w[2] + 2 * w[3]]);
          }
          return (cell - 1, w);
        }(),
    ];

bool _isClose(Float64List a, Float64List b) {
  // 차이를 0.25 간격으로 세어 큰 쪽 1%의 경계를 찾는다.
  final counts = Int32List(1021);
  var sum = 0.0;
  for (var i = 0; i < a.length; i++) {
    final gap = (a[i].clamp(0.0, 1.0) - b[i]).abs() * 255;
    sum += gap;
    counts[math.min((gap * 4).round(), 1020)]++;
  }
  if (sum / a.length > _meanLimit) return false;
  var over = 0;
  for (var i = counts.length - 1; i > _tailLimit * 4; i--) {
    over += counts[i];
  }
  return over <= a.length * 0.01;
}

/// 앞에 적은 이웃 일곱 개로 짐작한 값과의 차이.
int _guess(Int32List steps, int size, int c, int b, int g, int r) {
  int at(int b, int g, int r) =>
      b < 0 || g < 0 || r < 0 ? 0 : steps[((b * size + g) * size + r) * 3 + c];
  return at(b, g, r - 1) +
      at(b, g - 1, r) +
      at(b - 1, g, r) -
      at(b, g - 1, r - 1) -
      at(b - 1, g, r - 1) -
      at(b - 1, g - 1, r) +
      at(b - 1, g - 1, r - 1);
}

void _writeSteps(BytesBuilder out, Int32List steps, int size) {
  for (var c = 0; c < 3; c++) {
    for (var b = 0; b < size; b++) {
      for (var g = 0; g < size; g++) {
        for (var r = 0; r < size; r++) {
          final gap = steps[((b * size + g) * size + r) * 3 + c] -
              _guess(steps, size, c, b, g, r);
          final value = gap >= 0 ? gap * 2 : -gap * 2 - 1;
          if (value < 255) {
            out.addByte(value);
          } else {
            out
              ..addByte(255)
              ..addByte(value & 255)
              ..addByte(value >> 8);
          }
        }
      }
    }
  }
}

Int32List _readSteps(Uint8List bytes, int start, int size) {
  final steps = Int32List(size * size * size * 3);
  var at = start;
  for (var c = 0; c < 3; c++) {
    for (var b = 0; b < size; b++) {
      for (var g = 0; g < size; g++) {
        for (var r = 0; r < size; r++) {
          var value = bytes[at++];
          if (value == 255) {
            value = bytes[at] | bytes[at + 1] << 8;
            at += 2;
          }
          final gap = value.isEven ? value ~/ 2 : -(value + 1) ~/ 2;
          steps[((b * size + g) * size + r) * 3 + c] =
              _guess(steps, size, c, b, g, r) + gap;
        }
      }
    }
  }
  return steps;
}

/// FNV-1a. 옮기다 글자가 바뀌거나 빠진 것을 알아낸다.
Uint8List _checksum(Uint8List bytes) {
  var hash = 0x811C9DC5;
  for (final byte in bytes) {
    hash = ((hash ^ byte) * 0x01000193) & 0xFFFFFFFF;
  }
  return (ByteData(4)..setUint32(0, hash, Endian.little)).buffer.asUint8List();
}
