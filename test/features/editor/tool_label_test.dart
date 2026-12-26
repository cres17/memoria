import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memoria/features/editor/widgets/tool_label.dart';

void main() {
  Future<String> shown(WidgetTester tester, String label, double width) async {
    await tester.pumpWidget(MaterialApp(
      home: Center(child: SizedBox(width: width, child: ToolLabel(label))),
    ));
    return tester.widget<Text>(find.byType(Text)).data!;
  }

  // 테스트 글꼴은 글자 하나가 12픽셀이다.
  testWidgets('들어가면 한 줄 그대로 보여 준다', (tester) async {
    expect(await shown(tester, '원형 초점 흐림', 120), '원형 초점 흐림');
    expect(await shown(tester, '커브', 20), '커브');
  });

  testWidgets('두 줄이 되면 낱말 사이에서 나눈다', (tester) async {
    expect(await shown(tester, '원형 초점 흐림', 80), '원형 초점\n흐림');
    expect(await shown(tester, '원형 초점 흐림', 40), '원형\n초점 흐림');
  });

  testWidgets('낱말 하나도 안 들어가면 원래 이름을 맡긴다', (tester) async {
    expect(await shown(tester, '스플릿 톤', 20), '스플릿 톤');
  });
}
