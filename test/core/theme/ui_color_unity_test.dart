import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memoria/core/theme/app_colors.dart';
import 'package:memoria/core/theme/app_theme.dart';
import 'package:memoria/core/widgets/app_dialog.dart';
import 'package:memoria/features/editor/widgets/editor_chip.dart';

/// 화면이 아니라 사진의 색을 나타내는 곳. 여기만 다른 색상을 쓴다.
const _photoColors = {
  'lib/features/editor/widgets/hsl_panel.dart',
  'lib/features/editor/widgets/curve_editor.dart',
  'lib/features/editor/utils/text_rasterizer.dart',
  'lib/features/home/home_tone_card.dart',
  'lib/features/filters/filter_start_cards.dart',
};

final _literal = RegExp(r'Color\(\s*0x([0-9A-Fa-f]{8})');
final _named = RegExp(
  r'\bColors\.(red|pink|orange|amber|yellow|lime|green|lightGreen|teal|cyan|'
  r'lightBlue|blue|blueGrey|indigo|purple|brown|grey|deep[A-Z]\w*|\w+Accent)\b',
);

bool _isOrangeOrNeutral(Color color) {
  final hsv = HSVColor.fromColor(color.withValues(alpha: 1));
  return hsv.saturation <= 0.12 || (hsv.hue >= 8 && hsv.hue <= 42);
}

Iterable<String> _offColors(String path, String source) sync* {
  final lines = source.split('\n');
  for (var i = 0; i < lines.length; i++) {
    for (final match in _named.allMatches(lines[i])) {
      yield '$path:${i + 1} ${match[0]}';
    }
    for (final match in _literal.allMatches(lines[i])) {
      final color = Color(int.parse(match[1]!, radix: 16));
      if (!_isOrangeOrNeutral(color)) yield '$path:${i + 1} 0x${match[1]}';
    }
  }
}

void main() {
  test('화면은 주황과 무채색만 쓴다', () {
    final off = <String>[];
    for (final folder in ['lib/features', 'lib/core', 'lib/monetization']) {
      for (final file in Directory(folder).listSync(recursive: true)) {
        if (file is! File || !file.path.endsWith('.dart')) continue;
        final path = file.path.replaceAll(r'\', '/');
        if (_photoColors.contains(path)) continue;
        if (path == 'lib/core/theme/app_colors.dart') continue;
        off.addAll(_offColors(path, file.readAsStringSync()));
      }
    }
    off.addAll(
        _offColors('lib/main.dart', File('lib/main.dart').readAsStringSync()));
    expect(off, isEmpty,
        reason: '강조색은 AppColors의 주황을, 삭제와 실패에는 accentError를 쓴다');
  });

  test('색 이름표에서도 벗어나는 것은 로고 바탕과 붉은색뿐이다', () {
    final source = File('lib/core/theme/app_colors.dart').readAsStringSync();
    expect(
      _offColors('app_colors', source).map((line) => line.split(' ').last),
      ['0xFF121316', '0xFFB3152A'],
    );
  });

  test('검사는 예전의 분홍, 노랑, 초록을 잡아낸다', () {
    const old = '''
      const Color(0xFFFFB4AB),
      color: const Color(0xFFFFC400),
      color: Colors.amber,
      color: const Color(0xFF092717),
    ''';
    expect(_offColors('old', old), hasLength(4));
  });

  Future<bool?> ask(
    WidgetTester tester, {
    required bool destructive,
    required String press,
  }) async {
    bool? answer;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => answer = await showAppConfirm(
            context,
            title: '저장하지 않고 나갈까요?',
            body: '편집한 내용은 남아 있어요.',
            cancelLabel: '계속 편집',
            confirmLabel: '나가기',
            destructive: destructive,
          ),
          child: const Text('열기'),
        ),
      ),
    ));
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    final confirm = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '나가기'),
    );
    expect(
      confirm.style!.backgroundColor!.resolve({}),
      destructive ? AppColors.accentError : AppColors.ink,
    );
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    await tester.tap(find.text(press));
    await tester.pumpAndSettle();
    expect(find.byType(AppDialog), findsNothing);
    return answer;
  }

  testWidgets('확인 창은 먹색 단추로 묻고 고른 답을 돌려준다', (tester) async {
    expect(await ask(tester, destructive: false, press: '나가기'), isTrue);
    expect(await ask(tester, destructive: false, press: '계속 편집'), isFalse);
  });

  testWidgets('지우는 창만 붉은 단추를 쓴다', (tester) async {
    expect(await ask(tester, destructive: true, press: '나가기'), isTrue);
  });

  testWidgets('확인 창은 바깥을 누르면 취소로 본다', (tester) async {
    bool? answer;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => answer = await showAppConfirm(
            context,
            title: '중단할까요?',
            body: '저장한 사진은 남아요.',
            cancelLabel: '계속',
            confirmLabel: '중단',
          ),
          child: const Text('열기'),
        ),
      ),
    ));
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(answer, isFalse);
  });

  testWidgets('긴 단추 이름과 큰 글자에서도 확인 창이 넘치지 않는다', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: MediaQuery(
        data: const MediaQueryData(
          size: Size(320, 568),
          textScaler: TextScaler.linear(2),
        ),
        child: Scaffold(
          body: AppDialog(
            title: 'Delete the original too?',
            body: 'This deletes both the current data and the stored original. '
                'It cannot be undone.',
            cancelLabel: 'Cancel',
            confirmLabel: 'Delete original and reset',
            destructive: true,
            onCancel: () {},
            onConfirm: () {},
          ),
        ),
      ),
    ));
    expect(tester.takeException(), isNull);
  });

  testWidgets('색을 고르는 칩은 점에만 그 색을 쓴다', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Row(children: [
        EditorChip(
          label: '빨강',
          swatch: const Color(0xFFFF5252),
          selected: true,
          onTap: () {},
        ),
      ]),
    ));
    final box =
        tester.widget<AnimatedContainer>(find.byType(AnimatedContainer));
    expect((box.decoration! as BoxDecoration).color, EditorColors.accent);
  });
}
