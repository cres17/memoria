import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 휴대폰의 상태 표시줄과 아래 이동 막대. 둘 다 비워서 앱의 바탕이 화면 끝까지 이어진다.
///
/// 플러터의 기본값은 안드로이드의 아래 막대를 검게 칠해, 밝은 화면 아래에 검은 띠가 남는다.
const systemBarsOnLight = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.dark,
  statusBarBrightness: Brightness.light,
  systemNavigationBarColor: Colors.transparent,
  systemNavigationBarDividerColor: Colors.transparent,
  systemNavigationBarIconBrightness: Brightness.dark,
  systemNavigationBarContrastEnforced: false,
);

/// 편집 화면처럼 위는 어둡고 아래 판은 밝은 화면.
const systemBarsOnPhoto = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.light,
  statusBarBrightness: Brightness.dark,
  systemNavigationBarColor: Colors.transparent,
  systemNavigationBarDividerColor: Colors.transparent,
  systemNavigationBarIconBrightness: Brightness.dark,
  systemNavigationBarContrastEnforced: false,
);
