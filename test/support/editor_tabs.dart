import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 판의 높이가 바뀌는 움직임을 기다리지 않도록 '동작 줄이기'를 켠 기기로 본다.
void withoutMotion(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

/// 편집 화면은 필터 탭으로 열린다. 조절과 자르기가 아닌 도구는 도구 탭에 있다.
Future<void> openTools(WidgetTester tester) async {
  await tester.tap(find.text('도구'));
  await tester.pump();
}

/// 묶음을 펼친다. 이미 펼쳐져 있으면 그대로 둔다.
Future<void> openShelf(WidgetTester tester, String shelf) async {
  final handle = find.byKey(ValueKey('shelf-$shelf'));
  final semantics = tester.widget<Semantics>(
      find.ancestor(of: handle, matching: find.byType(Semantics)).first);
  if (semantics.properties.expanded ?? false) return;
  await tester.ensureVisible(handle);
  await tester.pump();
  await tester.tap(handle);
  await tester.pump();
  // 펼쳐지는 도중에 넘치는 칸이 없는지도 함께 본다.
  await tester.pump(const Duration(milliseconds: 40));
  await tester.pump(const Duration(milliseconds: 400));
}

/// [shelf] 묶음을 펼치고 이름이 [name]인 필터를 누른다.
Future<void> tapFilter(WidgetTester tester, String shelf, String name) async {
  await openShelf(tester, shelf);
  await tester.ensureVisible(find.text(name));
  await tester.pump(const Duration(milliseconds: 400));
  await tester.tap(find.text(name));
  await tester.pump();
}
