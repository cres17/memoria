import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'system_bars.dart';

/// 글자는 기기의 기본 글꼴을 쓴다. 크기는 13, 15, 17, 22, 32 다섯 가지를 중심으로 하고
/// 13보다 작게 쓰지 않는다.
class AppTheme {
  /// 홈, 필터, 설정처럼 고르고 정하는 화면.
  static ThemeData get light => _build(
        brightness: Brightness.light,
        accent: AppColors.oceanFoam,
        button: AppColors.ink,
        onAccent: AppColors.cloudWhite,
        background: AppColors.cloudPure,
        control: AppColors.mintSoft,
        line: AppColors.oceanNavy,
        text: AppColors.textPrimary,
        textDim: AppColors.textSecondary,
      );

  /// 사진을 편집하는 화면.
  static ThemeData get dark => _build(
        brightness: Brightness.dark,
        accent: EditorColors.accent,
        button: EditorColors.accent,
        onAccent: EditorColors.onAccent,
        background: EditorColors.panel,
        control: EditorColors.control,
        line: EditorColors.line,
        text: EditorColors.text,
        textDim: EditorColors.textDim,
      );

  static ThemeData _build({
    required Brightness brightness,
    required Color accent,

    /// 화면마다 하나뿐인 주된 단추의 바탕.
    required Color button,
    required Color onAccent,
    required Color background,
    required Color control,
    required Color line,
    required Color text,
    required Color textDim,
  }) {
    final dark = brightness == Brightness.dark;
    // 여기서 정한 글자 모양은 기본값과 합쳐지지 않는다. 기기의 글꼴 이름을 함께 적는다.
    final family = Typography.material2021(platform: defaultTargetPlatform)
        .black
        .bodyMedium!
        .fontFamily;
    final buttonText = TextStyle(
      fontFamily: family,
      fontSize: 17,
      fontWeight: FontWeight.w600,
    );
    const buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(14)),
    );
    const buttonPadding = EdgeInsets.symmetric(horizontal: 20, vertical: 12);
    final scheme = ColorScheme(
      brightness: brightness,
      primary: accent,
      onPrimary: onAccent,
      secondary: accent,
      onSecondary: onAccent,
      surface: background,
      onSurface: text,
      onSurfaceVariant: textDim,
      outline: line,
      outlineVariant: line,
      error: AppColors.accentError,
      onError: AppColors.cloudWhite,
    );
    OutlineInputBorder field(Color color, double width) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: color, width: width),
        );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      textTheme: const TextTheme(
        bodyLarge: TextStyle(fontSize: 17, height: 1.4),
        bodyMedium: TextStyle(fontSize: 16, height: 1.4),
        bodySmall: TextStyle(fontSize: 15, height: 1.4),
        titleMedium: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        titleLarge: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
        labelLarge: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
      ).apply(bodyColor: text, displayColor: text),
      iconTheme: IconThemeData(color: text, size: 26),
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        systemOverlayStyle: dark ? systemBarsOnPhoto : systemBarsOnLight,
        iconTheme: IconThemeData(color: text, size: 26),
        titleTextStyle: TextStyle(
          fontFamily: family,
          fontSize: 17,
          fontWeight: FontWeight.w600,
          color: text,
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: accent,
        inactiveTrackColor: line,
        thumbColor: AppColors.cloudWhite,
        overlayColor: accent.withValues(alpha: 0.12),
        trackHeight: 5,
        thumbShape: const RoundSliderThumbShape(
          enabledThumbRadius: 13,
          elevation: 3,
        ),
      ),
      dividerTheme: DividerThemeData(color: line, thickness: 1, space: 1),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: button,
          foregroundColor: onAccent,
          minimumSize: const Size(64, 54),
          padding: buttonPadding,
          shape: buttonShape,
          iconSize: 22,
          textStyle: buttonText,
        ),
      ),
      // 덜 중요한 단추도 테두리만 두지 않고 회색으로 채워, 눌리는 곳임을 보인다.
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          backgroundColor: control,
          foregroundColor: text,
          side: BorderSide.none,
          minimumSize: const Size(64, 54),
          padding: buttonPadding,
          shape: buttonShape,
          iconSize: 22,
          textStyle: buttonText,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: accent,
          minimumSize: const Size(48, 48),
          textStyle: buttonText,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: dark ? control : AppColors.cloudWhite,
        border: field(line, 1),
        enabledBorder: field(line, 1),
        focusedBorder: field(accent, 2),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        labelStyle: TextStyle(color: textDim),
        hintStyle: TextStyle(color: textDim),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: text,
        textColor: text,
        minTileHeight: 56,
        titleTextStyle:
            TextStyle(fontFamily: family, fontSize: 17, color: text),
        subtitleTextStyle: TextStyle(
          fontFamily: family,
          fontSize: 15,
          height: 1.35,
          color: textDim,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: background,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: EditorColors.control,
        contentTextStyle: TextStyle(
          fontFamily: family,
          fontSize: 16,
          color: AppColors.cloudWhite,
        ),
        actionTextColor: AppColors.accentOnDark,
        behavior: SnackBarBehavior.floating,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: accent,
        linearTrackColor: control,
      ),
    );
  }
}
