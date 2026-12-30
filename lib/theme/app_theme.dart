import 'package:flutter/material.dart';

/// Netflix 风格暗色主题配色 token。
class TVBoxColors {
  static const background = Color(0xFF0A0A0A);
  static const surface = Color(0xFF161616);
  static const surfaceHigh = Color(0xFF222222);
  static const accent = Color(0xFFE50914); // Netflix 红
  static const textPrimary = Color(0xFFF5F5F5);
  static const textSecondary = Color(0xFF9E9E9E);
  static const focusBorder = Color(0xFFE50914);
  static const divider = Color(0xFF2A2A2A);
}

/// 应用主题构建。
class AppTheme {
  static ThemeData dark() {
    final base = ThemeData.dark(useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: TVBoxColors.background,
      colorScheme: const ColorScheme.dark(
        primary: TVBoxColors.accent,
        secondary: TVBoxColors.accent,
        surface: TVBoxColors.surface,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: TVBoxColors.background,
        elevation: 0,
        centerTitle: false,
      ),
      focusColor: TVBoxColors.accent,
      dividerColor: TVBoxColors.divider,
      textTheme: base.textTheme.apply(
        bodyColor: TVBoxColors.textPrimary,
        displayColor: TVBoxColors.textPrimary,
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: TVBoxColors.surfaceHigh,
        contentTextStyle: TextStyle(color: TVBoxColors.textPrimary),
      ),
    );
  }
}
