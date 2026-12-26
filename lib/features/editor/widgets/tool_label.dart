import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';

/// 도구 아이콘 아래의 이름. 두 줄이 될 때는 띄어 쓴 곳에서 나눈다.
///
/// 한글은 낱말 중간에서도 줄이 바뀌어 '원형 초점 흐 / 림'처럼 보인다.
class ToolLabel extends StatelessWidget {
  final String label;

  const ToolLabel(this.label, {super.key});

  static const _style = TextStyle(
    fontFamily: 'NotoSerif',
    fontSize: 12,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
  );

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final style = DefaultTextStyle.of(context).style.merge(_style);
    return LayoutBuilder(
      builder: (context, box) => Text(
        _splitAtSpace(label, style, scaler, box.maxWidth),
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: _style,
      ),
    );
  }

  static String _splitAtSpace(
    String label,
    TextStyle style,
    TextScaler scaler,
    double width,
  ) {
    if (!label.contains(' ')) return label;
    final painter = TextPainter(
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    );
    bool fits(String text) {
      painter
        ..text = TextSpan(text: text, style: style)
        ..layout();
      return painter.width <= width;
    }

    try {
      if (fits(label)) return label;
      // 첫 줄에 낱말을 들어가는 만큼 담고 나머지를 다음 줄로 보낸다.
      for (var at = label.lastIndexOf(' ');
          at > 0;
          at = label.lastIndexOf(' ', at - 1)) {
        if (fits(label.substring(0, at))) {
          return label.replaceRange(at, at + 1, '\n');
        }
      }
      return label;
    } finally {
      painter.dispose();
    }
  }
}
