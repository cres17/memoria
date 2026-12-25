import 'dart:typed_data';

import 'reference_tone.dart';

const int _gridDim = 33;

/// 화면에 보일 RGBA 화소들에 같은 톤을 입힌다.
///
/// 저장할 필터와 같은 계산을 33칸 LUT로 줄여, 슬라이더를 움직이는 동안 바로 따라오게 한다.
List<Uint8List> applyToneToAll(ToneLook look, List<Uint8List> photos) {
  final grid = look.sampleGrid(_gridDim);
  return [for (final rgba in photos) _applyGrid(grid, rgba)];
}

Uint8List _applyGrid(Float32List grid, Uint8List rgba) {
  final out = Uint8List(rgba.length);
  const last = _gridDim - 1;
  const stepG = _gridDim * 3, stepB = _gridDim * _gridDim * 3;

  // 채널 값마다 아래 칸 번호와 남는 비율을 미리 구해 둔다.
  final cell = Uint8List(256);
  final part = Float64List(256);
  for (var value = 0; value < 256; value++) {
    final position = value / 255 * last;
    cell[value] = position.floor().clamp(0, last - 1);
    part[value] = position - cell[value];
  }

  for (var i = 0; i < rgba.length; i += 4) {
    final r = rgba[i], g = rgba[i + 1], b = rgba[i + 2];
    final base = cell[r] * 3 + cell[g] * stepG + cell[b] * stepB;
    final fr = part[r], fg = part[g], fb = part[b];
    for (var c = 0; c < 3; c++) {
      final at = base + c;
      double edge(int from) => grid[from] + (grid[from + 3] - grid[from]) * fr;
      final near = edge(at) + (edge(at + stepG) - edge(at)) * fg;
      final far =
          edge(at + stepB) + (edge(at + stepB + stepG) - edge(at + stepB)) * fg;
      out[i + c] =
          ((near + (far - near) * fb) * 255).round().clamp(0, 255).toInt();
    }
    out[i + 3] = rgba[i + 3];
  }
  return out;
}
