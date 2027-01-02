import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// 사진에 두르는 테. 그림 파일을 늘려 붙이지 않고 사진의 크기와 비율에 맞춰 그린다.
///
/// 순서가 저장된 편집의 번호이므로 새 테는 맨 뒤에 넣는다.
enum PhotoFrame {
  thinWhite,
  wideWhite,
  black,
  instant,
  rounded,
  line,
  mat,
  film,
  cinema,
  darkroom,
  card,
  stamp,
  oldPaper;

  static PhotoFrame? at(int index) =>
      index >= 0 && index < values.length ? values[index] : null;
}

typedef _Rgb = (double, double, double);

const _Rgb _white = (255, 255, 255);

/// [photo]를 [frame]에 넣은 그림. 크기는 그대로이고, 사진이 가려지지 않도록 안쪽에 맞춰
/// 줄인다. 길이는 모두 짧은 변에 대한 비율이라 미리보기와 저장한 사진이 같다.
img.Image applyPhotoFrame(img.Image photo, PhotoFrame frame) =>
    _FramePainter(photo, frame).paint();

class _FramePainter {
  final img.Image photo;
  final PhotoFrame frame;
  final int width;
  final int height;

  /// 짧은 변. 모든 길이의 단위다.
  final double unit;

  late final Uint8List _from = photo.getBytes(order: img.ChannelOrder.rgba);

  // 사진이 들어가는 자리
  late double _left, _top, _right, _bottom, _corner;
  // 그 자리를 채우도록 사진을 줄이는 정도
  late double _scale, _offsetX, _offsetY;

  _FramePainter(this.photo, this.frame)
      : width = photo.width,
        height = photo.height,
        unit = math.min(photo.width, photo.height).toDouble();

  img.Image paint() {
    final sides = switch (frame) {
      PhotoFrame.thinWhite || PhotoFrame.black => 0.035,
      PhotoFrame.wideWhite => 0.09,
      PhotoFrame.instant => 0.055,
      PhotoFrame.rounded => 0.04,
      PhotoFrame.line || PhotoFrame.cinema => 0.0,
      PhotoFrame.mat => 0.1,
      PhotoFrame.film => 0.02,
      PhotoFrame.darkroom => 0.05,
      PhotoFrame.card => 0.07,
      PhotoFrame.stamp => 0.085,
      PhotoFrame.oldPaper => 0.065,
    };
    final wide = width >= height;
    final strip = frame == PhotoFrame.film ? 0.12 : sides;
    _left = (wide ? sides : strip) * unit;
    _top = (wide ? strip : sides) * unit;
    _right = width - _left;
    _bottom = height - (frame == PhotoFrame.instant ? 0.2 * unit : _top);
    _corner = frame == PhotoFrame.rounded ? 0.06 * unit : 0;
    final innerWidth = _right - _left, innerHeight = _bottom - _top;
    _scale = math.max(innerWidth / width, innerHeight / height);
    _offsetX = _left + (innerWidth - width * _scale) / 2;
    _offsetY = _top + (innerHeight - height * _scale) / 2;

    final out = Uint8List(width * height * 4);
    final full = _scale == 1;
    for (var y = 0, at = 0; y < height; y++) {
      for (var x = 0; x < width; x++, at += 4) {
        final px = x + 0.5, py = y + 0.5;
        final cover = _photoCover(px, py);
        var r = 0.0, g = 0.0, b = 0.0, a = 255.0;
        if (cover > 0) {
          if (full) {
            r = _from[at].toDouble();
            g = _from[at + 1].toDouble();
            b = _from[at + 2].toDouble();
            a = _from[at + 3].toDouble();
          } else {
            (r, g, b, a) = _sample(px, py);
          }
        }
        if (cover < 1) {
          final (fr, fg, fb) = _paper(px, py);
          r = fr + (r - fr) * cover;
          g = fg + (g - fg) * cover;
          b = fb + (b - fb) * cover;
          a = 255 + (a - 255) * cover;
        }
        final ink = frame == PhotoFrame.line ? _innerLine(px, py) : 0.0;
        if (ink > 0) {
          r += (255 - r) * ink;
          g += (255 - g) * ink;
          b += (255 - b) * ink;
        }
        out[at] = _byte(r);
        out[at + 1] = _byte(g);
        out[at + 2] = _byte(b);
        out[at + 3] = _byte(a);
      }
    }
    return img.Image.fromBytes(
      width: width,
      height: height,
      bytes: out.buffer,
      numChannels: 4,
    );
  }

  static int _byte(double value) => (value + 0.5).clamp(0.0, 255.0).toInt();

  /// 사진이 놓인 자리에서의 거리. 안쪽이 음수다.
  double _distance(double x, double y, [double grow = 0]) {
    final cx = (_left + _right) / 2, cy = (_top + _bottom) / 2;
    final qx = (x - cx).abs() - ((_right - _left) / 2 + grow - _corner);
    final qy = (y - cy).abs() - ((_bottom - _top) / 2 + grow - _corner);
    final ox = math.max(qx, 0.0), oy = math.max(qy, 0.0);
    return math.sqrt(ox * ox + oy * oy) +
        math.min(math.max(qx, qy), 0.0) -
        _corner;
  }

  double _photoCover(double x, double y) => switch (frame) {
        PhotoFrame.line => 1,
        PhotoFrame.cinema => _outsideBars(x, y),
        // 인화지와 바랜 종이는 가장자리가 반듯하지 않다.
        PhotoFrame.oldPaper => _step(
            -_distance(x, y) - (_wave(x, y, 0.02) + 0.5) * 0.006 * unit,
            0.004 * unit),
        _ => _step(-_distance(x, y), 1),
      };

  static double _step(double inside, double soft) =>
      (inside / soft + 0.5).clamp(0.0, 1.0);

  double _outsideBars(double x, double y) {
    // 가로 사진은 2.35:1, 세로 사진은 위아래를 조금 가린다.
    final wanted =
        width >= height ? (height - width / 2.35) / 2 : height * 0.08;
    final bar = wanted.clamp(0.06 * height, 0.15 * height);
    return _step(math.min(y, height - y) - bar, 1);
  }

  double _innerLine(double x, double y) {
    final edge = math.min(math.min(x, width - x), math.min(y, height - y));
    final half = math.max(0.0022 * unit, 0.5);
    return _step(half - (edge - 0.045 * unit).abs(), 1) * 0.95;
  }

  _Rgb _paper(double x, double y) {
    final d = _distance(x, y) / unit;
    switch (frame) {
      case PhotoFrame.black:
        return (17, 16, 15);
      case PhotoFrame.cinema:
        return (0, 0, 0);
      case PhotoFrame.instant:
        // 사진이 종이보다 조금 들어가 있어 안쪽 둘레가 살짝 어둡다.
        final shade = 1 - 0.16 * math.exp(-d / 0.0035);
        final tone = (_wave(x, y, 0.004) * 2.2 + 245) * shade;
        return (tone + 2, tone, tone - 5);
      case PhotoFrame.mat:
        final line = _step(0.0016 * unit - (d * unit - 0.018 * unit).abs(), 1);
        return _mix(_white, (43, 38, 35), line);
      case PhotoFrame.film:
        return _filmStrip(x, y);
      case PhotoFrame.darkroom:
        // 필름 가장자리까지 인화하면 사진 둘레에 거친 검은 테가 남는다.
        final rough = _wave(x, y, 0.016) * 0.005 + _wave(x, y, 0.004) * 0.0016;
        final black = _step((0.016 + rough - d) * unit, 0.0022 * unit);
        return _mix((250, 249, 246), (20, 18, 17), black);
      case PhotoFrame.card:
        final shadow =
            math.max(_distance(x, y - 0.012 * unit) / unit, 0.0) / 0.024;
        final dark = 0.42 * math.exp(-shadow * shadow);
        return _mix((234, 231, 226), (52, 45, 40), dark);
      case PhotoFrame.stamp:
        return _stamp(x, y);
      case PhotoFrame.oldPaper:
        final edge =
            math.min(math.min(x, width - x), math.min(y, height - y)) / unit;
        final worn = math.exp(-edge / 0.02) * (0.28 + 0.22 * _wave(x, y, 0.05));
        final grain = _wave(x, y, 0.003) * 5 + _wave(x, y, 0.03) * 5;
        return _mix(
          (238 + grain, 225 + grain, 198 + grain),
          (150, 112, 70),
          worn.clamp(0.0, 1.0),
        );
      case PhotoFrame.thinWhite ||
            PhotoFrame.wideWhite ||
            PhotoFrame.rounded ||
            PhotoFrame.line:
        return _white;
    }
  }

  /// 긴 변을 따라 구멍이 난 필름.
  _Rgb _filmStrip(double x, double y) {
    final wide = width >= height;
    final along = wide ? x : y;
    final length = wide ? width : height;
    final across = wide ? y : x;
    final depth = math.min(across, (wide ? height : width) - across) / unit;
    // 구멍이 양 끝에서 잘리지 않도록 개수를 맞춘다.
    final count = math.max(1, (length / unit / 0.085).round());
    final pitch = length / unit / count;
    final t = (along / unit) % pitch - pitch / 2;
    const halfAlong = 0.021, halfAcross = 0.027, corner = 0.008;
    final qx = math.max(t.abs() - halfAlong + corner, 0.0);
    final qy = math.max((depth - 0.06).abs() - halfAcross + corner, 0.0);
    final hole = _step((corner - math.sqrt(qx * qx + qy * qy)) * unit, 1);
    return _mix((24, 20, 18), (240, 234, 226), hole);
  }

  /// 둘레를 톱니처럼 뚫은 우표.
  _Rgb _stamp(double x, double y) {
    const ground = (206.0, 200.0, 191.0);
    final inset = 0.03 * unit;
    final w = width - inset * 2, h = height - inset * 2;
    final sx = x - inset, sy = y - inset;
    if (sx < 0 || sy < 0 || sx > w || sy > h) return ground;
    double tooth(double along, double length, double away) {
      final count = math.max(1, (length / (0.042 * unit)).round());
      final pitch = length / count;
      final t = along - (along / pitch).round() * pitch;
      return math.sqrt(t * t + away * away) - 0.0125 * unit;
    }

    final d = math.min(
      math.min(tooth(sx, w, sy), tooth(sx, w, h - sy)),
      math.min(tooth(sy, h, sx), tooth(sy, h, w - sx)),
    );
    return _mix(ground, (252, 251, 248), _step(d, 1));
  }

  static _Rgb _mix(_Rgb a, _Rgb b, double t) => (
        a.$1 + (b.$1 - a.$1) * t,
        a.$2 + (b.$2 - a.$2) * t,
        a.$3 + (b.$3 - a.$3) * t,
      );

  /// -0.5~0.5로 흔들리는 무늬. [cell]은 짧은 변에 대한 무늬 한 칸의 크기다.
  double _wave(double x, double y, double cell) {
    final u = x / unit / cell, v = y / unit / cell;
    final x0 = u.floor(), y0 = v.floor();
    double ease(double t) => t * t * (3 - 2 * t);
    final tx = ease(u - x0), ty = ease(v - y0);
    final top = _noise(x0, y0) + (_noise(x0 + 1, y0) - _noise(x0, y0)) * tx;
    final low =
        _noise(x0, y0 + 1) + (_noise(x0 + 1, y0 + 1) - _noise(x0, y0 + 1)) * tx;
    return top + (low - top) * ty - 0.5;
  }

  static double _noise(int x, int y) {
    var h = (x * 374761393 + y * 668265263) & 0xFFFFFFFF;
    h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF;
    return ((h ^ (h >> 16)) & 0xFFFF) / 0xFFFF;
  }

  (double, double, double, double) _sample(double x, double y) {
    final u = ((x - _offsetX) / _scale - 0.5).clamp(0.0, width - 1.0);
    final v = ((y - _offsetY) / _scale - 0.5).clamp(0.0, height - 1.0);
    final x0 = u.toInt(), y0 = v.toInt();
    final x1 = math.min(x0 + 1, width - 1), y1 = math.min(y0 + 1, height - 1);
    final tx = u - x0, ty = v - y0;
    final a = (y0 * width + x0) * 4, b = (y0 * width + x1) * 4;
    final c = (y1 * width + x0) * 4, d = (y1 * width + x1) * 4;
    double at(int i) {
      final top = _from[a + i] + (_from[b + i] - _from[a + i]) * tx;
      final low = _from[c + i] + (_from[d + i] - _from[c + i]) * tx;
      return top + (low - top) * ty;
    }

    return (at(0), at(1), at(2), at(3));
  }
}
