import 'package:flutter/material.dart';

/// 필름 모양의 앱 로고. 옆에 앱 이름이 함께 있어 화면 낭독기는 읽지 않는다.
class MemoriaLogo extends StatelessWidget {
  /// 가로 길이.
  final double size;

  const MemoriaLogo({super.key, required this.size});

  @override
  Widget build(BuildContext context) => Image.asset(
        'assets/icons/memoria-logo.png',
        width: size,
        cacheWidth: (size * 3).round(),
        excludeFromSemantics: true,
      );
}
