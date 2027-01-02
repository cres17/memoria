import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memoria/core/l10n/app_locale.dart';
import 'package:memoria/domain/models/filter_preset.dart';
import 'package:memoria/features/editor/widgets/filter_strip.dart';

import '../../support/editor_tabs.dart';

void main() {
  setUp(() => localeNotifier.value = const Locale('ko'));

  Future<void> pump(
    WidgetTester tester, {
    String? selected,
    Set<String> favorites = const {},
    ValueChanged<FilterPreset?>? onSelect,
    ValueChanged<String>? onFavorite,
  }) =>
      tester.pumpWidget(MaterialApp(
        home: Material(
          color: Colors.black,
          child: Center(
            child: SizedBox(
              width: 390,
              child: FilterStrip(
                presets: BuiltinPresets.all,
                selectedId: selected,
                favoriteIds: favorites,
                onSelect: onSelect ?? (_) {},
                onFavoriteToggle: onFavorite ?? (_) {},
                onImportTone: () {},
              ),
            ),
          ),
        ),
      ));

  testWidgets('원본과 네 묶음이 밀지 않아도 한눈에 들어온다', (tester) async {
    await pump(tester);
    await tester.pumpAndSettle();
    final right = tester.getTopRight(find.byType(FilterStrip)).dx;
    for (final name in ['원본', '커스텀', '기본', '후지필름', '라이카']) {
      expect(find.text(name), findsOneWidget);
      expect(tester.getTopRight(find.text(name)).dx, lessThanOrEqualTo(right));
    }
    expect(find.text('Provia'), findsNothing);
    expect(find.text('맑음'), findsNothing);
  });

  testWidgets('누른 묶음이 오른쪽으로 펼쳐지고, 다시 누르면 접힌다', (tester) async {
    await pump(tester);
    await openShelf(tester, 'fujifilm');
    await tester.pumpAndSettle();
    final handle = find.byKey(const ValueKey('shelf-fujifilm'));
    expect(tester.getTopLeft(find.text('Provia')).dx,
        greaterThanOrEqualTo(tester.getTopRight(handle).dx));
    // 누른 묶음이 왼쪽 끝으로 와서 펼친 필터가 많이 보인다.
    expect(tester.getTopLeft(handle).dx,
        closeTo(tester.getTopLeft(find.byType(FilterStrip)).dx + 12, 1));

    await tester.tap(handle);
    await tester.pumpAndSettle();
    expect(find.text('Provia'), findsNothing);
  });

  testWidgets('필터를 누르면 고르고, 고른 것을 다시 누르면 뺀다', (tester) async {
    FilterPreset? chosen;
    await pump(tester, onSelect: (preset) => chosen = preset);
    await tapFilter(tester, 'leica', 'M8');
    expect(chosen!.id, 'leica_m8');
    expect(find.bySemanticsLabel('라이카 M8'), findsOneWidget);

    await pump(tester, selected: 'leica_m8', onSelect: (p) => chosen = p);
    await tester.pumpAndSettle();
    await tester.tap(find.text('M8'));
    expect(chosen, isNull);
  });

  testWidgets('고른 채로 열면 그 묶음이 펼쳐져 있다', (tester) async {
    await pump(tester, selected: 'fuji_sepia');
    await tester.pumpAndSettle();
    final strip = tester.getRect(find.byType(FilterStrip));
    expect(strip.contains(tester.getCenter(find.text('Sepia'))), isTrue);
  });

  testWidgets('즐겨찾기가 있으면 앞에 모으고, 길게 누르면 넣고 뺀다', (tester) async {
    final toggled = <String>[];
    await pump(tester, favorites: {'fuji_velvia'}, onFavorite: toggled.add);
    await openShelf(tester, 'favorites');
    await tester.pumpAndSettle();
    expect(find.text('Velvia'), findsOneWidget);
    await tester.longPress(find.text('Velvia'));
    expect(toggled, ['fuji_velvia']);
  });
}
