import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'custom_lut_core.dart';
import 'reference_blur.dart';
import 'texture_meter.dart';
import 'tone_math.dart';

// 사진들에서 읽은 질감(입자, 색 노이즈, 선명한 정도, 가장자리 어두워짐)을 필터에 담고 다른 사진에
// 입힌다. 입힐 사진도 재서 모자란 만큼만 더한다. 기준 구현은 ml_pipeline/camera_texture.py다.

final int _count = kTextureSizes.length;

/// 장면의 무늬로 보이면 그만큼 자신 없다고 본다.
const double _sceneDoubt = 1.0;

/// 자신 없는 만큼 입자를 적게 본다. 없는 입자를 뿌리는 쪽이 더 눈에 띈다.
const double _doubt = 0.35;

/// 아주 확실하다는 사진 한 장이 답을 독차지하지 않게 한다.
const double _trustFloor = 0.02;

/// 이보다 옅은 입자는 더하지 않는다.
const double _visible = 0.35 / 255;

/// 선명한 정도를 이보다 많이 바꾸지 않는다.
const double _edgeLow = 0.4, _edgeHigh = 2.0;

/// 한 크기의 무늬를 이보다 많이 빼거나 더하지 않는다.
const double _bandLow = -0.85, _bandHigh = 1.5;

/// 선명한 정도가 이만큼(로그)까지 다르면 같다고 본다.
const double _sameEdge = 0.05;

/// 화소 1, 2, 4배 크기의 무늬를 하나씩 더했을 때(열) 경계가 크기마다(행) 얼마나 또렷해지는지.
///
/// 크기마다 따로 움직이지 않아서, 원하는 결과가 나오도록 이 표를 거꾸로 푼다.
const _sharpens = [
  [0.49, 0.25, 0.14],
  [0.26, 0.29, 0.24],
  [0.10, 0.19, 0.30],
];
const double _bandRidge = 0.01;

/// 입자의 세기를 밝기 세 곳에서 정하고 사이를 잇는다.
const _lightKnots = [0.15, 0.46, 0.80];

/// 가장자리 어두워짐은 사진이 이보다 적으면 장면 탓인지 알 수 없다. 어두워지지 않은 사진도
/// [_falloffFloor]만큼은 어두워졌다고 답하곤 한다.
const int _falloffPhotos = 3;
const double _falloffFloor = 0.18;

/// 사진들에서 읽은 질감. 목록의 순서는 [kTextureSizes]와 같다.
class CameraTexture {
  final List<double> grain;

  /// 크기마다 어두운, 중간, 밝은 곳에서의 입자 비율.
  final List<List<double>> byLight;
  final List<double> color;

  /// 사진에 없는 크기는 null이다. 그 크기는 손대지 않는다.
  final List<double?> edge;
  final double falloff;

  const CameraTexture({
    required this.grain,
    required this.byLight,
    required this.color,
    required this.edge,
    this.falloff = 0,
  });

  /// 여러 사진에서 잰 값을 확실한 만큼 크게 섞는다. [weights]가 0인 사진은 쓰지 않는다.
  ///
  /// 쓸 수 있는 사진이 없으면 null이다.
  static CameraTexture? blend(
    List<TextureReading> photos, [
    List<double>? weights,
  ]) {
    // 너무 작아 아무것도 잴 수 없던 사진은 세지 않는다.
    final used = [
      for (var i = 0; i < photos.length; i++)
        if ((weights == null || weights[i] > 0) &&
            photos[i].sizes.any((size) => size != null))
          (photos[i], weights?[i] ?? 1.0, photos[i].grainShare),
    ];
    if (used.isEmpty) {
      return null;
    }

    double? mix(
      int size,
      double Function(TextureAtSize) value,
      double Function(TextureAtSize) doubt, {
      bool isGrain = false,
    }) {
      // 입자만 장면의 무늬와 헷갈린다. 헷갈리는 사진은 입자를 깎고, 다른 사진보다 덜 믿는다.
      final offset = isGrain ? kTextureOffset : 0.0;
      final careful = isGrain ? _doubt : 0.0;
      var total = 0.0, guess = 0.0, unsure = 0.0;
      for (final (photo, weight, share) in used) {
        final at = photo.sizes[size];
        if (at == null) continue;
        final q = doubt(at) + (isGrain ? _sceneDoubt * (1 - share) : 0);
        final w = weight / (_trustFloor + q * q);
        total += w;
        guess += w * math.log(value(at) * (isGrain ? share : 1) + offset);
        unsure += w * q;
      }
      return total == 0
          ? null
          : math.exp((guess - careful * unsure) / total) - offset;
    }

    double amount(
      int size,
      double Function(TextureAtSize) value,
      double Function(TextureAtSize) doubt,
    ) =>
        math.max(
          0,
          mix(size, value, doubt, isGrain: true) ?? 0,
        );

    final dark = [for (final (photo, _, _) in used) photo.falloff]..sort();
    final falloff = toneQuantile(dark, 0.5);
    return CameraTexture(
      grain: [
        for (var i = 0; i < _count; i++)
          amount(i, (at) => at.grain, (at) => at.grainDoubt),
      ],
      byLight: [
        for (var i = 0; i < _count; i++)
          [
            for (var k = 0; k < 3; k++)
              mix(i, (at) => at.byLight[k], (at) => at.grainDoubt) ?? 1,
          ],
      ],
      color: [
        for (var i = 0; i < _count; i++)
          amount(i, (at) => at.color, (at) => at.colorDoubt),
      ],
      edge: [
        for (var i = 0; i < _count; i++)
          mix(i, (at) => at.edge, (at) => at.edgeDoubt),
      ],
      falloff: used.length >= _falloffPhotos && falloff >= _falloffFloor
          ? falloff
          : 0,
    );
  }

  /// [toValues]가 돌려주는 값의 수.
  static const int valueCount = 25;

  /// 저장할 때 쓰는 값들. 사진에 없던 크기의 선명한 정도는 -1로 적는다.
  List<double> toValues() => [
        ...grain,
        for (final light in byLight) ...light,
        ...color,
        for (final value in edge) value ?? -1,
        falloff,
      ];

  /// [toValues]로 저장한 값을 읽는다.
  factory CameraTexture.fromValues(List<double> values) => CameraTexture(
        grain: values.sublist(0, 4),
        byLight: [
          for (var i = 0; i < 4; i++) values.sublist(4 + i * 3, 7 + i * 3),
        ],
        color: values.sublist(16, 20),
        edge: [
          for (final value in values.sublist(20, 24)) value < 0 ? null : value,
        ],
        falloff: values[24],
      );

  static const _mark = [0x4D, 0x54, 0x58, 0x31]; // MTX1
  static const int _values = 1 + valueCount;
  static const int _lutLength = customLutDim * customLutDim * customLutDim * 6;

  /// 색 표 [lut] 뒤에 질감과 담을 정도를 붙인다. 색만 읽는 곳은 뒤를 보지 않는다.
  Uint8List attachTo(Uint8List lut, double amount) {
    final tail = ByteData(_values * 4);
    final values = [amount, ...toValues()];
    for (var i = 0; i < _values; i++) {
      tail.setFloat32(i * 4, values[i], Endian.little);
    }
    return (BytesBuilder(copy: false)
          ..add(Uint8List.sublistView(lut, 0, _lutLength))
          ..add(_mark)
          ..add(tail.buffer.asUint8List()))
        .takeBytes();
  }

  /// 필터 파일에 붙어 있는 질감과 담을 정도. 색만 있는 필터면 null이다.
  static (CameraTexture, double)? attachedTo(Uint8List? filter) {
    const start = _lutLength + 4;
    if (filter == null || filter.length != start + _values * 4) return null;
    for (var i = 0; i < 4; i++) {
      if (filter[_lutLength + i] != _mark[i]) return null;
    }
    final data = ByteData.sublistView(filter, start);
    final values = [
      for (var i = 0; i < _values; i++) data.getFloat32(i * 4, Endian.little),
    ];
    if (values.any((value) => !value.isFinite)) return null;
    return (CameraTexture.fromValues(values.sublist(1)), values[0]);
  }
}

/// [own]을 가진 사진에 질감을 [amount]만큼 입힐 때 할 일. 목록의 순서는 [kTextureSizes]와 같다.
class TextureRecipe {
  /// 크기마다 무늬를 얼마나 더하거나(또렷하게) 뺄지(부드럽게). 0이면 그대로 둔다.
  final List<double> bands;

  /// 더할 밝기 입자와 색 입자의 양.
  final List<double> grain, color;
  final List<List<double>> byLight;
  final double falloff;

  const TextureRecipe._(
      this.bands, this.grain, this.color, this.byLight, this.falloff);

  factory TextureRecipe(
    CameraTexture target,
    TextureReading own,
    double pixel,
    double amount,
  ) {
    final use = [
      for (var i = 0; i < _count; i++)
        if (own.sizes[i] != null) i,
    ];
    double wanted(int i) {
      final edge = target.edge[i], have = own.sizes[i]!;
      if (edge == null) return 1;
      final gap = math.log(edge / have.edge);
      final over = math.max(0.0, gap.abs() - _sameEdge) * gap.sign;
      return math
          .exp(over / (1 + have.edgeDoubt) * amount)
          .clamp(_edgeLow, _edgeHigh);
    }

    final bands = List.filled(_count, 0.0), kept = List.filled(_count, 1.0);
    // 가장 큰 무늬는 카메라보다 장면을 더 따른다.
    final sharp = [
      for (final i in use)
        if (i < _count - 1) i,
    ];
    final want = [for (final i in sharp) wanted(i)];
    if (want.any((value) => value != 1)) {
      final (add, made) = _solveBands(want, [
        for (final i in sharp) math.log(kTextureSizes[i] / pixel) / math.ln2,
      ]);
      for (var k = 0; k < sharp.length; k++) {
        bands[sharp[k]] = add[k];
        kept[sharp[k]] = made[k];
      }
    }

    final grain = List.filled(_count, 0.0), color = List.filled(_count, 0.0);
    for (final i in use) {
      final have = own.sizes[i]!;
      double lacking(double want, double has) {
        final more = math.sqrt(math.max(0, want * want - has * has)) * amount;
        return more < _visible ? 0 : more;
      }

      grain[i] = lacking(target.grain[i], have.grain * kept[i]);
      color[i] = lacking(target.color[i], have.color);
    }
    final shows = _showsAs(pixel);
    return TextureRecipe._(
      bands,
      _amounts(grain, use, shows),
      _amounts(color, use, shows),
      target.byLight,
      target.falloff * amount,
    );
  }

  bool get isEmpty =>
      falloff == 0 &&
      bands.every((value) => value == 0) &&
      grain.every((value) => value == 0) &&
      color.every((value) => value == 0);
}

/// [_sharpens]를 그 사이의 크기에서도 읽는다. 둘 다 화소의 몇 배인지를 2를 밑으로 한 로그로 준다.
double _sharpensAt(double edge, double band) {
  // 충분히 크면 둘의 비율만 중요하다.
  final shift = math.max(0.0, math.min(edge, band) - 1);
  const at = [0.0, 1.0, 2.0];
  return toneLerp(
    at,
    [for (final row in _sharpens) toneLerp(at, row, band - shift)],
    edge - shift,
  );
}

/// 경계를 [want]배로 만들려면 크기마다 무늬를 얼마나 더할지와, 그때 실제로 몇 배가 되는지.
(List<double>, List<double>) _solveBands(
  List<double> want,
  List<double> sizes,
) {
  final n = sizes.length;
  final table = [
    for (final edge in sizes)
      [for (final band in sizes) _sharpensAt(edge, band)],
  ];
  final add = List.filled(n, 0.0);
  double made(int j) {
    var sum = 1.0;
    for (var k = 0; k < n; k++) {
      sum += table[j][k] * add[k];
    }
    return sum;
  }

  for (var round = 0; round < 60; round++) {
    for (var k = 0; k < n; k++) {
      var pull = 0.0, power = _bandRidge;
      for (var j = 0; j < n; j++) {
        pull += table[j][k] * (want[j] - made(j) + table[j][k] * add[k]);
        power += table[j][k] * table[j][k];
      }
      add[k] = (pull / power).clamp(_bandLow, _bandHigh);
    }
  }
  return (add, [for (var j = 0; j < n; j++) made(j)]);
}

/// [photo]에 질감을 입힌다. 넘겨받은 사진은 바꾸지 않는다.
img.Image applyCameraTexture(
  img.Image photo,
  CameraTexture target,
  double amount,
) {
  if (amount <= 0) return photo;
  final source = hasPlainBytes(photo)
      ? photo
      : photo.convert(format: img.Format.uint8, numChannels: 4);
  final width = source.width, height = source.height;
  final channels = source.numChannels;
  final from = source.toUint8List();
  final recipe = TextureRecipe(
    target,
    readTexture(from, width, height, channels, withFalloff: false),
    720 / math.max(width, height),
    amount,
  );
  if (recipe.isEmpty) return photo;
  final out = img.Image(width: width, height: height, numChannels: channels);
  renderTexture(from, out.toUint8List(), width, height, channels, recipe);
  return out;
}

/// 한 번에 계산하는 줄의 수. 큰 사진에서도 중간 계산을 이만큼만 들고 있는다.
const int _strip = 64;

void renderTexture(
  Uint8List from,
  Uint8List to,
  int width,
  int height,
  int channels,
  TextureRecipe recipe,
) {
  final pixel = 720 / math.max(width, height);
  final sharpen = [
    if (recipe.bands.any((value) => value != 0))
      for (var i = 0; i < _count - 1; i++)
        if (kTextureSizes[i] >= pixel * math.sqrt1_2)
          (_kernel(kTextureSizes[i] / pixel), recipe.bands[i]),
  ];
  final margin =
      sharpen.fold(0, (most, one) => math.max(most, one.$1.length ~/ 2));
  final layers = [
    for (var i = 0; i < _count; i++) ...[
      if (recipe.grain[i] > 0) _GrainLayer(0, i, pixel, recipe.grain[i]),
      if (recipe.color[i] > 0) ...[
        _GrainLayer(1, i, pixel, recipe.color[i]),
        _GrainLayer(2, i, pixel, recipe.color[i]),
      ],
    ],
  ];
  // 밝기마다 달라지는 입자의 세기를 미리 펼쳐 둔다.
  final strengths = [
    for (final light in recipe.byLight)
      Float32List.fromList([
        for (var v = 0; v <= 255; v++) toneLerp(_lightKnots, light, v / 255),
      ]),
  ];

  final luma = Float32List((_strip + margin * 2) * width);
  final change = Float32List(_strip * width);
  final before = Float32List(_strip * width);
  final after = Float32List(_strip * width);
  final wide = Float32List(luma.length);

  for (var top = 0; top < height; top += _strip) {
    final rows = math.min(_strip, height - top);
    for (var r = 0; r < rows + margin * 2; r++) {
      var at = (top - margin + r).clamp(0, height - 1) * width * channels;
      final base = r * width;
      for (var x = 0; x < width; x++, at += channels) {
        luma[base + x] = (kLumaR * from[at] +
                kLumaG * from[at + 1] +
                kLumaB * from[at + 2]) /
            255;
      }
    }
    final area = rows * width;
    change.fillRange(0, area, 0);
    if (sharpen.isNotEmpty) {
      before.setRange(0, area, luma, margin * width);
      for (final (kernel, add) in sharpen) {
        _blurRows(luma, wide, after, width, rows, margin, kernel);
        for (var i = 0; i < area; i++) {
          change[i] += add * (before[i] - after[i]);
          before[i] = after[i];
        }
      }
    }

    for (var r = 0; r < rows; r++) {
      final y = top + r;
      final dy = (y + 0.5) / height - 0.5;
      var at = y * width * channels;
      for (final layer in layers) {
        layer.startRow(y);
      }
      for (var x = 0; x < width; x++, at += channels) {
        final i = r * width + x;
        var add = change[i], blue = 0.0, red = 0.0;
        final light =
            ((luma[margin * width + i] + add).clamp(0.0, 1.0) * 255).round();
        for (var k = 0; k < layers.length; k++) {
          final layer = layers[k];
          final value = layer.next() * strengths[layer.size][light];
          if (layer.channel == 0) {
            add += value;
          } else if (layer.channel == 1) {
            blue += value;
          } else {
            red += value;
          }
        }
        final green = -(kLumaR * red + kLumaB * blue) / kLumaG;
        var shade = 1.0;
        if (recipe.falloff > 0) {
          final dx = (x + 0.5) / width - 0.5;
          shade = 1 - recipe.falloff * 2 * (dx * dx + dy * dy);
        }
        to[at] = _byte(from[at] * shade + (add + red) * 255);
        to[at + 1] = _byte(from[at + 1] * shade + (add + green) * 255);
        to[at + 2] = _byte(from[at + 2] * shade + (add + blue) * 255);
        if (channels == 4) to[at + 3] = from[at + 3];
      }
    }
  }
}

int _byte(double value) => value <= 0
    ? 0
    : value >= 255
        ? 255
        : (value + 0.5).toInt();

Float32List _kernel(double sigma) {
  final radius = (3 * sigma).ceil();
  final out = Float32List(radius * 2 + 1);
  var total = 0.0;
  for (var i = 0; i < out.length; i++) {
    final d = i - radius;
    total += out[i] = math.exp(-d * d / (2 * sigma * sigma));
  }
  for (var i = 0; i < out.length; i++) {
    out[i] /= total;
  }
  return out;
}

/// 위아래로 [margin]줄이 더 있는 [luma]를 흐려 가운데 [rows]줄을 [out]에 쓴다.
void _blurRows(
  Float32List luma,
  Float32List wide,
  Float32List out,
  int width,
  int rows,
  int margin,
  Float32List kernel,
) {
  final radius = kernel.length ~/ 2;
  final last = width - 1;
  for (var r = margin - radius; r < margin + rows + radius; r++) {
    final base = r * width;
    for (var x = 0; x < width; x++) {
      var sum = 0.0;
      if (x >= radius && x + radius <= last) {
        final start = base + x - radius;
        for (var k = 0; k < kernel.length; k++) {
          sum += luma[start + k] * kernel[k];
        }
      } else {
        for (var k = 0; k < kernel.length; k++) {
          sum += luma[base + (x - radius + k).clamp(0, last)] * kernel[k];
        }
      }
      wide[base + x] = sum;
    }
  }
  out.fillRange(0, rows * width, 0);
  for (var r = 0; r < rows; r++) {
    final base = r * width;
    for (var k = 0; k < kernel.length; k++) {
      final weight = kernel[k];
      final line = (margin + r - radius + k) * width;
      for (var x = 0; x < width; x++) {
        out[base + x] += wide[line + x] * weight;
      }
    }
  }
}

// ── 입자 ─────────────────────────────────────────────────

const int _tile = 256, _tileMask = _tile - 1;
const int _tileSeed = 20270101;

/// 격자 방향이 보이지 않게 밝기, 파랑, 빨강 입자를 돌려 놓는다.
const _tileAngles = [0.35, 0.95, 0.60];

/// 한 가지 크기의 무늬만 든 타일. 밝기, 파랑, 빨강마다 크기별로 한 장씩이다.
final List<List<Float32List>> _tiles = _makeTiles();

List<List<Float32List>> _makeTiles() {
  var state = _tileSeed;
  double random() {
    state ^= (state << 13) & 0xFFFFFFFF;
    state ^= state >> 17;
    state ^= (state << 5) & 0xFFFFFFFF;
    return state / 4294967296.0;
  }

  return [
    for (final _ in _tileAngles)
      [
        for (var i = 0; i < _count; i++)
          () {
            final tile = Float64List(_tile * _tile);
            for (var k = 0; k < tile.length; k++) {
              tile[k] = random() + random() + random() - 1.5;
            }
            var power = 0.0;
            for (var y = 0; y < _tile; y += 2) {
              for (var x = 0; x < _tile; x += 2) {
                final at = y * _tile + x;
                final four = [at, at + 1, at + _tile, at + _tile + 1];
                final mean = four.fold(0.0, (sum, k) => sum + tile[k]) / 4;
                for (final k in four) {
                  tile[k] -= mean;
                  power += tile[k] * tile[k];
                }
              }
            }
            final scale = 1 / math.sqrt(power / tile.length);
            return Float32List.fromList([for (final v in tile) v * scale]);
          }(),
      ],
  ];
}

/// 시험에서 기준 구현과 견줄 때 쓴다.
Float32List grainTile(int channel, int size) => _tiles[channel][size];

/// 사진 위에 돌려 놓은 타일을 왼쪽부터 한 화소씩 읽는다.
class _GrainLayer {
  /// 0은 밝기, 1은 파랑, 2는 빨강.
  final int channel;
  final int size;

  final Float32List _values;
  final double _cos, _sin, _amount;
  double _u = 0, _v = 0;

  _GrainLayer(this.channel, this.size, double pixel, this._amount)
      : _values = _tiles[channel][size],
        _cos = math.cos(_tileAngles[channel]) * pixel / kTextureSizes[size],
        _sin = math.sin(_tileAngles[channel]) * pixel / kTextureSizes[size];

  void startRow(int y) {
    _u = _sin * y;
    _v = _cos * y;
  }

  double next() {
    final i = _u.floor(), j = _v.floor();
    final a = _u - i, b = _v - j;
    final left = i & _tileMask, right = (i + 1) & _tileMask;
    final top = (j & _tileMask) * _tile, bottom = ((j + 1) & _tileMask) * _tile;
    final upper = _values[top + left] * (1 - a) + _values[top + right] * a;
    final lower =
        _values[bottom + left] * (1 - a) + _values[bottom + right] * a;
    _u += _cos;
    _v -= _sin;
    return (upper * (1 - b) + lower * b) * _amount;
  }
}

const int _mixSide = 384;

/// 크기 i의 입자 1만큼이 크기 j의 무늬로 얼마나 재어지는지(분산). [j][i] 순서다.
List<List<double>> _showsAs(double pixel) {
  final out = [for (var j = 0; j < _count; j++) List.filled(_count, 0.0)];
  for (var i = 0; i < _count; i++) {
    if (kTextureSizes[i] < pixel * math.sqrt1_2) continue;
    final layer = _GrainLayer(0, i, pixel, 1);
    var side = _mixSide;
    var plane = Float64List(side * side);
    for (var y = 0; y < side; y++) {
      layer.startRow(y);
      for (var x = 0; x < side; x++) {
        plane[y * side + x] = layer.next();
      }
    }
    final at = <double>[], found = <double>[];
    for (var k = 0; k < 5; k++) {
      final half = side ~/ 2;
      final next = Float64List(half * half);
      var power = 0.0;
      for (var y = 0; y < half; y++) {
        for (var x = 0; x < half; x++) {
          final p = y * 2 * side + x * 2;
          final a = plane[p], b = plane[p + 1];
          final c = plane[p + side], d = plane[p + side + 1];
          final diagonal = (a - b - c + d) / 2;
          power += diagonal * diagonal;
          next[y * half + x] = (a + b + c + d) / 4;
        }
      }
      at.add(math.log(pixel) / math.ln2 + k);
      found.add(math.log(power / next.length + 1e-9));
      plane = next;
      side = half;
    }
    for (var j = 0; j < _count; j++) {
      out[j][i] =
          math.exp(toneLerp(at, found, math.log(kTextureSizes[j]) / math.ln2));
    }
  }
  return out;
}

/// 더했을 때 크기마다 필요한 세기가 나오는 입자들의 양.
List<double> _amounts(
  List<double> need,
  List<int> use,
  List<List<double>> shows,
) {
  final power = List.filled(_count, 0.0);
  if (need.every((value) => value == 0)) return power;
  for (var round = 0; round < 40; round++) {
    for (final k in use) {
      var other = 0.0;
      for (final i in use) {
        if (i != k) other += shows[k][i] * power[i];
      }
      // 화소보다 가는 무늬는 만들 수 없다.
      power[k] = shows[k][k] == 0
          ? 0
          : math.max(0, (need[k] * need[k] - other) / shows[k][k]);
    }
  }
  return [for (final value in power) math.sqrt(value)];
}
