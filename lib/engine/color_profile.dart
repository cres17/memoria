import 'dart:io' show zlib;
import 'dart:math' as math;
import 'dart:typed_data';

/// 사진에 적힌 색 공간(ICC 프로필). 화소를 앱이 쓰는 sRGB로 바꾼다.
///
/// 카메라와 화면 프로필은 거의 모두 행렬과 톤 곡선으로 적혀 있어 그 꼴만 읽는다.
class ColorProfile {
  /// 채널 값 0~255를 선형 빛의 세기로 바꾼 표.
  final List<Float64List> _curves;

  /// 선형 RGB에서 선형 sRGB로 가는 3x3 행렬.
  final List<double> _matrix;

  const ColorProfile._(this._curves, this._matrix);

  /// ICC의 기준 공간(XYZ, D50)에서 선형 sRGB로 가는 행렬.
  static const _fromXyz = [
    [3.1338561, -1.6168667, -0.4906146],
    [-0.9787684, 1.9161415, 0.0334540],
    [0.0719453, -0.2289914, 1.4052427],
  ];

  static final Uint8List _encoded = _buildEncoded();

  /// 읽을 수 없는 프로필이면 null이다.
  static ColorProfile? parse(Uint8List bytes) {
    // image 패키지가 JPEG에서 읽어 준 프로필 앞에는 조각 번호 두 바이트가 남아 있다.
    for (final start in const [0, 2]) {
      if (bytes.length < start + 132) return null;
      final data = ByteData.sublistView(bytes, start);
      if (_tag(data, 36) != 'acsp') continue;
      if (_tag(data, 16) != 'RGB ' || _tag(data, 20) != 'XYZ ') return null;
      try {
        return _read(data);
      } on RangeError {
        return null; // 잘린 프로필
      }
    }
    return null;
  }

  /// JPEG, PNG, HEIC 파일에서 프로필을 떼어 낸다. (프로필, 프로필을 뺀 파일)을 돌려준다.
  ///
  /// 기기의 디코더는 프로필을 반영할 때도 있고 무시할 때도 있다. 떼어 내고 열면 어디서나 파일에 적힌
  /// 화소 그대로 나오므로, 색은 [convert]로 한 번만 바꾸면 된다. 여기서 읽지 못하는 프로필이면 파일을
  /// 그대로 두고 디코더에 맡긴다.
  static (ColorProfile?, Uint8List) detach(Uint8List file) {
    if (file.length < 12) return (null, file);
    final (bytes, rest) = switch (file) {
      [0xFF, 0xD8, ...] => _detachJpeg(file),
      [0x89, 0x50, ...] => _detachPng(file),
      _ when String.fromCharCodes(file, 4, 8) == 'ftyp' => _detachHeic(file),
      _ => (null, file),
    };
    final profile = bytes == null ? null : parse(bytes);
    return profile == null ? (null, file) : (profile, rest);
  }

  /// sRGB와 눈에 띄는 차이가 없는 프로필. 바꿔도 달라지는 화소가 없다.
  bool get isSrgb {
    for (var i = 0; i < 9; i++) {
      if ((_matrix[i] - (i % 4 == 0 ? 1 : 0)).abs() > 0.004) return false;
    }
    for (final curve in _curves) {
      for (var i = 0; i < 256; i += 15) {
        if ((_encode(curve[i]) - i).abs() > 1) return false;
      }
    }
    return true;
  }

  /// [pixels]를 sRGB로 바꿔 쓴다. 화소마다 앞의 세 값이 R, G, B다.
  void convert(Uint8List pixels, {required int channels}) {
    final [r, g, b] = _curves;
    final [rr, rg, rb, gr, gg, gb, br, bg, bb] = _matrix;
    for (var i = 0; i + channels <= pixels.length; i += channels) {
      final x = r[pixels[i]], y = g[pixels[i + 1]], z = b[pixels[i + 2]];
      pixels[i] = _encode(rr * x + rg * y + rb * z);
      pixels[i + 1] = _encode(gr * x + gg * y + gb * z);
      pixels[i + 2] = _encode(br * x + bg * y + bb * z);
    }
  }

  static ColorProfile? _read(ByteData data) {
    final offsets = <String, int>{
      for (var i = 0; i < data.getUint32(128); i++)
        _tag(data, 132 + i * 12): data.getUint32(136 + i * 12),
    };
    final curves = <Float64List>[];
    final columns = <List<double>>[];
    for (final channel in const ['r', 'g', 'b']) {
      final color = offsets['${channel}XYZ'], tone = offsets['${channel}TRC'];
      if (color == null || tone == null) return null;
      final curve = _curve(data, tone);
      if (curve == null) return null;
      curves.add(curve);
      columns
          .add([for (var i = 0; i < 3; i++) _fixed(data, color + 8 + i * 4)]);
    }
    return ColorProfile._(curves, [
      for (final row in _fromXyz)
        for (final column in columns)
          row[0] * column[0] + row[1] * column[1] + row[2] * column[2],
    ]);
  }

  static int _encode(double linear) => _encoded[linear <= 0
      ? 0
      : linear >= 1
          ? _encoded.length - 1
          : (linear * (_encoded.length - 1) + 0.5).toInt()];

  static Uint8List _buildEncoded() {
    const steps = 16384;
    final out = Uint8List(steps);
    for (var i = 0; i < steps; i++) {
      final linear = i / (steps - 1);
      final value = linear <= 0.0031308
          ? 12.92 * linear
          : 1.055 * math.pow(linear, 1 / 2.4) - 0.055;
      out[i] = (value * 255).round();
    }
    return out;
  }

  static Float64List? _curve(ByteData data, int offset) {
    double Function(double) tone;
    switch (_tag(data, offset)) {
      case 'curv':
        final count = data.getUint32(offset + 8);
        if (count == 0) {
          tone = (x) => x;
        } else if (count == 1) {
          final gamma = data.getUint16(offset + 12) / 256;
          tone = (x) => math.pow(x, gamma).toDouble();
        } else {
          double at(int i) => data.getUint16(offset + 12 + i * 2) / 65535;
          tone = (x) {
            final position = x * (count - 1);
            final low = math.min(position.floor(), count - 2);
            return at(low) + (at(low + 1) - at(low)) * (position - low);
          };
        }
      case 'para':
        final kind = data.getUint16(offset + 8);
        if (kind > 4) return null;
        tone = _parametric(kind, [
          for (var i = 0; i < const [1, 3, 4, 5, 7][kind]; i++)
            _fixed(data, offset + 12 + i * 4),
        ]);
      default:
        return null;
    }
    return Float64List.fromList(
        [for (var i = 0; i < 256; i++) tone(i / 255).clamp(0.0, 1.0)]);
  }

  /// ICC 규격의 매개변수 곡선. 값은 g, a, b, c, d, e, f 순서다.
  static double Function(double) _parametric(int kind, List<double> v) {
    double power(double x) => math.pow(math.max(x, 0), v[0]).toDouble();
    return switch (kind) {
      0 => power,
      1 => (x) => x >= -v[2] / v[1] ? power(v[1] * x + v[2]) : 0,
      2 => (x) => x >= -v[2] / v[1] ? power(v[1] * x + v[2]) + v[3] : v[3],
      3 => (x) => x >= v[4] ? power(v[1] * x + v[2]) : v[3] * x,
      _ => (x) => x >= v[4] ? power(v[1] * x + v[2]) + v[5] : v[3] * x + v[6],
    };
  }

  static (Uint8List?, Uint8List) _detachJpeg(Uint8List file) {
    const signature = 'ICC_PROFILE\u0000';
    final parts = <int, Uint8List>{};
    final rest = BytesBuilder(copy: false)
      ..add(Uint8List.sublistView(file, 0, 2));
    var at = 2;
    while (at + 4 <= file.length && file[at] == 0xFF) {
      final marker = file[at + 1];
      if (marker == 0xDA) break; // 여기부터는 화소다.
      final end = at + 2 + (file[at + 2] << 8 | file[at + 3]);
      if (end > file.length || end < at + 4) break;
      final isProfile = marker == 0xE2 &&
          end - at > 18 &&
          String.fromCharCodes(file, at + 4, at + 16) == signature;
      if (isProfile) {
        parts[file[at + 16]] = Uint8List.sublistView(file, at + 18, end);
      } else {
        rest.add(Uint8List.sublistView(file, at, end));
      }
      at = end;
    }
    if (parts.isEmpty) return (null, file);
    rest.add(Uint8List.sublistView(file, at));
    final profile = BytesBuilder(copy: false);
    for (final order in parts.keys.toList()..sort()) {
      profile.add(parts[order]!);
    }
    return (profile.takeBytes(), rest.takeBytes());
  }

  static (Uint8List?, Uint8List) _detachPng(Uint8List file) {
    final data = ByteData.sublistView(file);
    var at = 8;
    while (at + 12 <= file.length) {
      final end = at + 12 + data.getUint32(at);
      if (end > file.length) break;
      final type = _tag(data, at + 4);
      if (type == 'IDAT') break; // 프로필은 화소보다 앞에 온다.
      if (type != 'iCCP') {
        at = end;
        continue;
      }
      // 이름, 0, 압축 방식 한 바이트 뒤에 zlib로 묶인 프로필이 온다.
      final name = file.indexOf(0, at + 8);
      if (name < 0 || name + 2 > end - 4) break;
      try {
        final profile = Uint8List.fromList(
            zlib.decode(Uint8List.sublistView(file, name + 2, end - 4)));
        final rest = BytesBuilder(copy: false)
          ..add(Uint8List.sublistView(file, 0, at))
          ..add(Uint8List.sublistView(file, end));
        return (profile, rest.takeBytes());
      } on FormatException {
        break;
      }
    }
    return (null, file);
  }

  /// HEIC는 상자를 겹쳐 담은 꼴이고 프로필은 meta/iprp/ipco/colr 상자에 있다.
  ///
  /// 상자들이 파일 안의 위치와 순서로 서로를 가리키므로, 빼지 않고 이름만 빈 자리(free)로 바꾼다.
  static (Uint8List?, Uint8List) _detachHeic(Uint8List file) {
    final data = ByteData.sublistView(file);
    final rest = Uint8List.fromList(file);
    final numbers = <int>[]; // 색 공간을 번호로 적은 상자의 위치
    Uint8List? profile;

    void walk(int at, int limit) {
      while (at + 8 <= limit) {
        var size = data.getUint32(at), head = 8;
        if (size == 1 && at + 16 <= limit) {
          size = data.getUint32(at + 12); // 64비트 크기. 앞쪽 절반은 늘 0이다.
          head = 16;
        }
        final end = size == 0 ? limit : at + size;
        if (end < at + head || end > limit) return;
        switch (_tag(data, at + 4)) {
          case 'meta':
            walk(at + head + 4, end);
          case 'iprp' || 'ipco':
            walk(at + head, end);
          case 'colr' when end >= at + head + 8:
            final kind = _tag(data, at + head);
            if (kind == 'prof' || kind == 'rICC') {
              profile ??= Uint8List.sublistView(file, at + head + 4, end);
              rest.setAll(at + 4, 'free'.codeUnits);
            } else if (kind == 'nclx') {
              numbers.add(at + head + 4);
            }
        }
        at = end;
      }
    }

    walk(0, file.length);
    // 프로필이 없어지면 디코더가 번호를 보고 바꿀 수 있다. Display P3(12)를 sRGB(1)로 고쳐 막는다.
    for (final at in numbers) {
      if (data.getUint16(at) == 12) rest.setAll(at, const [0, 1]);
    }
    return (profile, rest);
  }

  static String _tag(ByteData data, int offset) => String.fromCharCodes(
      [for (var i = 0; i < 4; i++) data.getUint8(offset + i)]);

  static double _fixed(ByteData data, int offset) =>
      data.getInt32(offset) / 65536;
}
