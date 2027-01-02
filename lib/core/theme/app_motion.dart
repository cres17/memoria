import 'package:flutter/widgets.dart';

/// 화면의 움직임 값. 이 밖의 길이와 곡선은 쓰지 않는다.
///
/// 편집하는 동안 수십 번 되풀이되는 동작이라 짧게 두고, 처음에 빠르고 끝에서
/// 가라앉는 곡선 하나만 쓴다. 기기의 '동작 줄이기'가 켜져 있으면 움직이지 않는다.
abstract class AppMotion {
  /// 누르는 순간의 반응.
  static const Duration press = Duration(milliseconds: 120);

  /// 아래 판이 바뀌거나 고른 것이 옮겨 갈 때.
  static const Duration panel = Duration(milliseconds: 180);

  /// 홈에서 보정 전후의 경계선이 한쪽 끝에서 다른 쪽 끝까지 가는 시간.
  static const Duration wipe = Duration(milliseconds: 1800);

  /// 다 만든 필터의 결과가 견본 위로 퍼져 나가는 시간.
  static const Duration reveal = Duration(milliseconds: 950);

  static const Curve easeOut = Cubic(0.23, 1, 0.32, 1);

  /// 눌린 단추의 크기.
  static const double pressedScale = 0.97;

  static bool reduced(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context);

  static Duration duration(BuildContext context, Duration value) =>
      reduced(context) ? Duration.zero : value;
}
