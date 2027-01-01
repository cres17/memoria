import 'package:flutter_test/flutter_test.dart';

/// 판의 높이가 바뀌는 움직임을 기다리지 않도록 '동작 줄이기'를 켠 기기로 본다.
void withoutMotion(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

/// 편집 화면은 필터 탭으로 열린다. 자주 쓰는 도구는 한 번 눌러 넘어간다.
Future<void> openFaves(WidgetTester tester) async {
  await tester.tap(find.text('자주 쓰는'));
  await tester.pump();
}
