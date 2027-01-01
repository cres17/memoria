import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memoria/core/theme/app_colors.dart';
import 'package:memoria/core/theme/app_motion.dart';

/// DESIGN.md는 사람과 AI 도구가 함께 보는 기준이다. 앱의 실제 값과 어긋나면
/// 문서를 믿고 만든 화면이 혼자 다른 색이 되므로 여기서 막는다.
void main() {
  final tokens = File('DESIGN.md').readAsStringSync().split('---\n')[1];

  /// 들여쓰지 않은 [name] 아래부터 다음 묶음 앞까지.
  String section(String name) =>
      RegExp('^$name:\n((?:  .*\n)+)', multiLine: true)
          .firstMatch(tokens)!
          .group(1)!;

  test('DESIGN.md의 색은 앱이 쓰는 색과 같다', () {
    final colors = {
      for (final match in RegExp(r'^  ([\w-]+): "(#\w{6})"$', multiLine: true)
          .allMatches(section('colors')))
        match.group(1)!: match.group(2)!,
    };
    final expected = <String, Color>{
      'primary': AppColors.ink,
      'accent': AppColors.oceanFoam,
      'on-primary': AppColors.cloudWhite,
      'primary-container': AppColors.oceanBlue,
      'accent-on-dark': AppColors.accentOnDark,
      'accent-mark': AppColors.accentMark,
      'mask': AppColors.maskTint,
      'surface': AppColors.cloudPure,
      'surface-panel': AppColors.cloudSilk,
      'surface-tint': AppColors.mintSoft,
      'editor-background': AppColors.editorBackground,
      'editor-panel': EditorColors.panel,
      'editor-control': EditorColors.control,
      'on-editor': EditorColors.text,
      'on-accent-dark': EditorColors.onAccent,
      'on-surface': AppColors.textPrimary,
      'on-surface-secondary': AppColors.textSecondary,
      'outline': AppColors.oceanNavy,
      'error': AppColors.accentError,
      'on-error': AppColors.cloudWhite,
    };
    expect(colors.keys.toSet(), expected.keys.toSet());
    for (final entry in expected.entries) {
      final hex = entry.value.toARGB32().toRadixString(16).substring(2);
      expect(colors[entry.key]!.toLowerCase(), '#$hex', reason: entry.key);
    }
  });

  test('DESIGN.md의 움직임은 앱이 쓰는 값과 같다', () {
    final motion = section('motion');
    const curve = AppMotion.easeOut as Cubic;
    String css(double value) =>
        value == value.roundToDouble() ? '${value.round()}' : '$value';
    final timing = 'cubic-bezier(${css(curve.a)}, ${css(curve.b)}, '
        '${css(curve.c)}, ${css(curve.d)})';
    for (final (name, duration) in [
      ('press', AppMotion.press),
      ('panel', AppMotion.panel),
    ]) {
      expect(
        motion,
        contains('  $name:\n'
            '    duration: ${duration.inMilliseconds}ms\n'
            '    timingFunction: $timing\n'),
        reason: name,
      );
    }
  });
}
