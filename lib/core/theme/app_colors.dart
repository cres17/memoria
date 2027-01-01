import 'package:flutter/material.dart';

/// Evergreen Heritage palette.
///
/// The legacy ocean/cloud token names are preserved so the existing screens can
/// adopt the new example UI direction without a broad rename pass.
///
/// 화면의 강조색은 초록 하나다. 사진의 색을 나타내는 표시(HSL 색 띠, 커브의
/// 빨강·초록·파랑, 색상환, 글자색)만 예외이고, `ui_color_unity_test.dart`가
/// 이 파일 밖에서 다른 색상을 쓰지 않는지 확인한다.
abstract class AppColors {
  static const Color oceanAbyss = Color(0xFF032111);
  static const Color oceanDeep = Color(0xFFFAF9F7);
  static const Color oceanMid = Color(0xFFFFFFFF);
  static const Color oceanNavy = Color(0xFFE3E2E0);
  static const Color oceanBlue = Color(0xFFD8E6DA);
  static const Color oceanTeal = Color(0xFF203D2B);
  static const Color oceanSky = Color(0xFFADCFB6);
  static const Color oceanFoam = Color(0xFF092717);
  static const Color oceanMist = Color(0xFF556158);

  static const Color cloudWhite = Color(0xFFFFFFFF);
  static const Color cloudPure = Color(0xFFFAF9F7);
  static const Color cloudSilk = Color(0xFFF4F4F1);
  static const Color cloudVeil = Color(0xFFEEEEEB);
  static const Color cloudMist = Color(0xFFC2C8C1);
  static const Color cloudShadow = Color(0xFF727972);

  /// 편집하는 사진 둘레. 사진의 밝기를 잘못 느끼지 않도록 색이 거의 없는 검정이다.
  static const Color editorBackground = Color(0xFF111411);

  static const Color accentPrimary = Color(0xFF092717);
  static const Color accentSecondary = Color(0xFF203D2B);
  static const Color accentGlow = Color(0xFFC9EBD2);
  static const Color accentSuccess = Color(0xFF476551);

  /// 어두운 바탕이나 사진 위에서 켜진 상태를 알리는 초록.
  static const Color accentOnDark = Color(0xFF8FDDA8);

  /// 밝은 바탕의 작은 표시: 값을 바꾼 도구의 점, 끝난 일의 체크.
  static const Color accentMark = Color(0xFF2F8F57);

  /// 붓이 지나간 곳이나 하늘로 찾은 곳을 사진 위에 덧칠하는 초록.
  static const Color maskTint = Color(0xFF35C77F);

  /// 옅은 초록 바탕. 화면 전체와 안내 상자·단추에 쓴다.
  static const Color mintMist = Color(0xFFF4FAF5);
  static const Color mintSoft = Color(0xFFE8F3EB);

  /// 하나뿐인 붉은색. 되돌릴 수 없이 지우거나 실패했을 때만 쓴다.
  static const Color accentError = Color(0xFFBA1A1A);

  static const Color textPrimary = Color(0xFF1A1C1B);
  static const Color textSecondary = Color(0xFF424843);
  static const Color textTertiary = Color(0xFF727972);
  static const Color textOnDark = Color(0xFF1A1C1B);
  static const Color textOnDarkSub = Color(0xFF424843);
  static const Color textOnDarkTert = Color(0xFF727972);

  static const LinearGradient oceanGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [cloudPure, cloudVeil],
  );

  static const LinearGradient depthGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [cloudPure, cloudSilk],
  );

  static const LinearGradient foamGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [oceanFoam, oceanTeal],
  );

  static const LinearGradient cloudGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [cloudPure, cloudSilk],
  );

  static const Color overlay20 = Color(0x33032111);
  static const Color overlay40 = Color(0x66032111);
  static const Color overlayLight = Color(0x1AFFFFFF);
}
