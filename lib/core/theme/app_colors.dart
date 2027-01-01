import 'package:flutter/material.dart';

/// 밝은 화면의 색. 로고의 먹색 필름과 주황빛에서 가져왔다. 바탕은 흰색이다.
///
/// 편집 화면은 [EditorColors]를 쓴다. ocean, cloud로 시작하는 이름은 예전 화면에서
/// 쓰던 것을 그대로 두었다.
///
/// 화면의 강조색은 주황 하나다. 사진의 색을 나타내는 표시(HSL 색 띠, 커브의
/// 빨강·초록·파랑, 색상환, 글자색)만 예외이고, `ui_color_unity_test.dart`가
/// 이 파일 밖에서 다른 색상을 쓰지 않는지 확인한다.
abstract class AppColors {
  static const Color oceanAbyss = Color(0xFF121316);
  static const Color oceanDeep = Color(0xFFFFFFFF);
  static const Color oceanMid = Color(0xFFFFFFFF);
  static const Color oceanNavy = Color(0xFFDFDCD9);
  static const Color oceanBlue = Color(0xFFFBE2D0);
  static const Color oceanTeal = Color(0xFF8F2F08);
  static const Color oceanSky = Color(0xFFF4B183);
  static const Color oceanFoam = Color(0xFFC2410C);
  static const Color oceanMist = Color(0xFF625C57);

  /// 로고의 필름 색. 화면마다 하나뿐인 주된 단추와 홈의 큰 칸을 채운다.
  static const Color ink = Color(0xFF1F1C1A);

  static const Color cloudWhite = Color(0xFFFFFFFF);
  static const Color cloudPure = Color(0xFFFFFFFF);
  static const Color cloudSilk = Color(0xFFF6F5F4);
  static const Color cloudVeil = Color(0xFFEBE9E7);
  static const Color cloudMist = Color(0xFFC9C5C1);
  static const Color cloudShadow = Color(0xFF746E69);

  /// 편집하는 사진 둘레. 사진의 밝기를 잘못 느끼지 않도록 색이 거의 없는 검정이다.
  static const Color editorBackground = Color(0xFF121110);

  static const Color accentPrimary = Color(0xFFC2410C);
  static const Color accentSecondary = Color(0xFF8F2F08);
  static const Color accentGlow = Color(0xFFFFD9B5);
  static const Color accentSuccess = Color(0xFF8F2F08);

  /// 어두운 바탕이나 사진 위에서 켜진 상태를 알리는 주황.
  static const Color accentOnDark = Color(0xFFFF9A3C);

  /// 밝은 바탕의 작은 표시: 값을 바꾼 도구의 점, 끝난 일의 체크.
  static const Color accentMark = Color(0xFFC2410C);

  /// 붓이 지나간 곳이나 하늘로 찾은 곳을 사진 위에 덧칠하는 주황.
  static const Color maskTint = Color(0xFFFF6A1F);

  /// 화면 바탕과, 눌리는 회색 단추의 바탕.
  static const Color mintMist = Color(0xFFFFFFFF);
  static const Color mintSoft = Color(0xFFF0EEEC);

  /// 하나뿐인 붉은색. 되돌릴 수 없이 지우거나 실패했을 때만 쓴다.
  static const Color accentError = Color(0xFFB3152A);

  static const Color textPrimary = Color(0xFF1F1C1A);
  static const Color textSecondary = Color(0xFF4A4541);
  static const Color textTertiary = Color(0xFF746E69);
  static const Color textOnDark = Color(0xFF1F1C1A);
  static const Color textOnDarkSub = Color(0xFF4A4541);
  static const Color textOnDarkTert = Color(0xFF746E69);

  static const Color overlay20 = Color(0x331F1C1A);
  static const Color overlay40 = Color(0x661F1C1A);
  static const Color overlayLight = Color(0x1AFFFFFF);
}

/// 편집 화면의 색. 사진만 밝게 보이도록 둘레와 판을 모두 어둡게 둔다.
///
/// 밝은 화면의 단추와 헷갈리지 않게, 어두운 바탕에서 쓰는 색은 모두 여기에 있다.
abstract class EditorColors {
  static const Color panel = Color(0xFF1C1A19);

  /// 눌리는 둥근 단추의 바탕.
  static const Color control = Color(0xFF343130);
  static const Color line = Color(0xFF4A4643);
  static const Color text = Color(0xFFFFFFFF);
  static const Color textDim = Color(0xFFBDB7B2);

  /// 고른 것과 마무리 단추. 그 위의 그림과 글자는 [onAccent]다.
  static const Color accent = AppColors.accentOnDark;
  static const Color onAccent = Color(0xFF2A1200);
}
