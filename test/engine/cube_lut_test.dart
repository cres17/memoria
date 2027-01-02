import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:memoria/engine/color_utils.dart';
import 'package:memoria/engine/cube_lut.dart';
import 'package:memoria/engine/custom_lut_core.dart';

Uint8List _file(String text) => Uint8List.fromList(utf8.encode(text));

String _cube(int size, List<double> Function(double, double, double) color) {
  final out = StringBuffer('TITLE "한글 이름"\n# 설명\nLUT_3D_SIZE $size\n');
  double at(int i) => i / (size - 1);
  for (var b = 0; b < size; b++) {
    for (var g = 0; g < size; g++) {
      for (var r = 0; r < size; r++) {
        out.writeln(color(at(r), at(g), at(b)).join(' '));
      }
    }
  }
  return '$out';
}

void main() {
  test('3차원 표의 세 색이 뒤바뀌지 않는다', () {
    // 빨강은 절반으로, 파랑은 뒤집는다.
    final filter =
        cubeToFilter(_file(_cube(9, (r, g, b) => [r / 2, g, 1 - b])))!;
    final out = applyCustomLut(filter, const RgbColor(0.8, 0.3, 0.1));
    expect(out.r, closeTo(0.4, 0.002));
    expect(out.g, closeTo(0.3, 0.002));
    expect(out.b, closeTo(0.9, 0.002));
  });

  test('1차원 표는 세 색에 따로 입힌다', () {
    final filter = cubeToFilter(_file('LUT_1D_SIZE 3\r\n'
        '0 0 1\r\n0.25 0.5 0.5\r\n1 1 0\r\n'))!;
    final out = applyCustomLut(filter, const RgbColor(0.5, 0.5, 0.25));
    expect(out.r, closeTo(0.25, 0.002));
    expect(out.g, closeTo(0.5, 0.002));
    expect(out.b, closeTo(0.75, 0.002));
  });

  test('입력 범위를 따른다', () {
    final text = _cube(2, (r, g, b) => [r, g, b])
        .replaceFirst('LUT_3D_SIZE 2', 'LUT_3D_SIZE 2\nDOMAIN_MAX 2 2 2');
    final out = applyCustomLut(
        cubeToFilter(_file(text))!, const RgbColor(0.5, 0.5, 0.5));
    expect(out.r, closeTo(0.25, 0.002));
  });

  test('모자라거나 깨진 파일은 열지 않는다', () {
    for (final text in [
      '',
      '안녕하세요',
      'LUT_3D_SIZE 2\n0 0 0\n',
      'LUT_3D_SIZE 1\n0 0 0\n',
      'LUT_3D_SIZE 999\n',
      'LUT_1D_SIZE 2\n0 0 0\nNaN 1 1\n',
      '0 0 0\n1 1 1\n',
    ]) {
      expect(cubeToFilter(_file(text)), isNull, reason: text);
    }
  });
}
