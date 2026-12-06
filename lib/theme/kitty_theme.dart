import 'package:flutter/material.dart';

/// Centralized color tokens from Agents.md (Kitty UI/UX Design System).
@immutable
class KittyPalette extends ThemeExtension<KittyPalette> {
  final Color primaryGinger;
  final Color deepGinger;
  final Color softGinger;
  final Color cream;
  final Color warmWhite;
  final Color darkBrown;
  final Color lightBackground;
  final Color secondaryBackground;
  final Color primaryText;
  final Color secondaryText;
  final Color borderColor;
  final Color success;
  final Color error;

  const KittyPalette({
    required this.primaryGinger,
    required this.deepGinger,
    required this.softGinger,
    required this.cream,
    required this.warmWhite,
    required this.darkBrown,
    required this.lightBackground,
    required this.secondaryBackground,
    required this.primaryText,
    required this.secondaryText,
    required this.borderColor,
    required this.success,
    required this.error,
  });

  static const KittyPalette light = KittyPalette(
    primaryGinger: Color(0xFFE99545),
    deepGinger: Color(0xFFC97532),
    softGinger: Color(0xFFF7D7B5),
    cream: Color(0xFFFFF8EF),
    warmWhite: Color(0xFFFFFFFF),
    darkBrown: Color(0xFF49382F),
    lightBackground: Color(0xFFFFFAF4),
    secondaryBackground: Color(0xFFF7F1E9),
    primaryText: Color(0xFF332B27),
    secondaryText: Color(0xFF887B70),
    borderColor: Color(0xFFEDE4DA),
    success: Color(0xFF6FA783),
    error: Color(0xFFD97777),
  );

  static const KittyPalette dark = KittyPalette(
    primaryGinger: Color(0xFFE99545),
    deepGinger: Color(0xFFC97532),
    softGinger: Color(0xFF4B3525),
    cream: Color(0xFF261F1B),
    warmWhite: Color(0xFF2E2621),
    darkBrown: Color(0xFFF3E7DB),
    lightBackground: Color(0xFF1A1512),
    secondaryBackground: Color(0xFF241E1A),
    primaryText: Color(0xFFF5ECE3),
    secondaryText: Color(0xFFB3A497),
    borderColor: Color(0xFF3C312A),
    success: Color(0xFF6FA783),
    error: Color(0xFFD97777),
  );

  static KittyPalette of(BuildContext context) {
    return Theme.of(context).extension<KittyPalette>() ?? light;
  }

  @override
  KittyPalette copyWith({
    Color? primaryGinger,
    Color? deepGinger,
    Color? softGinger,
    Color? cream,
    Color? warmWhite,
    Color? darkBrown,
    Color? lightBackground,
    Color? secondaryBackground,
    Color? primaryText,
    Color? secondaryText,
    Color? borderColor,
    Color? success,
    Color? error,
  }) {
    return KittyPalette(
      primaryGinger: primaryGinger ?? this.primaryGinger,
      deepGinger: deepGinger ?? this.deepGinger,
      softGinger: softGinger ?? this.softGinger,
      cream: cream ?? this.cream,
      warmWhite: warmWhite ?? this.warmWhite,
      darkBrown: darkBrown ?? this.darkBrown,
      lightBackground: lightBackground ?? this.lightBackground,
      secondaryBackground: secondaryBackground ?? this.secondaryBackground,
      primaryText: primaryText ?? this.primaryText,
      secondaryText: secondaryText ?? this.secondaryText,
      borderColor: borderColor ?? this.borderColor,
      success: success ?? this.success,
      error: error ?? this.error,
    );
  }

  @override
  KittyPalette lerp(ThemeExtension<KittyPalette>? other, double t) {
    if (other is! KittyPalette) return this;
    return KittyPalette(
      primaryGinger: Color.lerp(primaryGinger, other.primaryGinger, t)!,
      deepGinger: Color.lerp(deepGinger, other.deepGinger, t)!,
      softGinger: Color.lerp(softGinger, other.softGinger, t)!,
      cream: Color.lerp(cream, other.cream, t)!,
      warmWhite: Color.lerp(warmWhite, other.warmWhite, t)!,
      darkBrown: Color.lerp(darkBrown, other.darkBrown, t)!,
      lightBackground: Color.lerp(lightBackground, other.lightBackground, t)!,
      secondaryBackground:
          Color.lerp(secondaryBackground, other.secondaryBackground, t)!,
      primaryText: Color.lerp(primaryText, other.primaryText, t)!,
      secondaryText: Color.lerp(secondaryText, other.secondaryText, t)!,
      borderColor: Color.lerp(borderColor, other.borderColor, t)!,
      success: Color.lerp(success, other.success, t)!,
      error: Color.lerp(error, other.error, t)!,
    );
  }
}

class KittyTheme {
  KittyTheme._();

  static TextTheme _buildTextTheme(TextTheme base, KittyPalette p) {
    return base
        .copyWith(
          headlineLarge: base.headlineLarge?.copyWith(
            fontWeight: FontWeight.w800,
            letterSpacing: -0.3,
            color: p.primaryText,
          ),
          headlineMedium: base.headlineMedium?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: -0.2,
            color: p.primaryText,
          ),
          headlineSmall: base.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: p.primaryText,
          ),
          titleLarge: base.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
            color: p.primaryText,
          ),
          titleMedium: base.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
            color: p.primaryText,
          ),
          titleSmall: base.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
            color: p.primaryText,
          ),
          bodyLarge: base.bodyLarge?.copyWith(
            fontWeight: FontWeight.w400,
            height: 1.45,
            color: p.primaryText,
          ),
          bodyMedium: base.bodyMedium?.copyWith(
            fontWeight: FontWeight.w400,
            height: 1.4,
            color: p.primaryText,
          ),
          bodySmall: base.bodySmall?.copyWith(
            fontWeight: FontWeight.w400,
            color: p.secondaryText,
          ),
          labelLarge: base.labelLarge?.copyWith(
            fontWeight: FontWeight.w600,
            color: p.primaryText,
          ),
        )
        .apply(
          bodyColor: p.primaryText,
          displayColor: p.primaryText,
        );
  }

  static ThemeData light() {
    const p = KittyPalette.light;
    final colorScheme = ColorScheme(
      brightness: Brightness.light,
      primary: p.primaryGinger,
      onPrimary: p.warmWhite,
      primaryContainer: p.softGinger,
      onPrimaryContainer: p.darkBrown,
      secondary: p.deepGinger,
      onSecondary: p.warmWhite,
      secondaryContainer: p.secondaryBackground,
      onSecondaryContainer: p.darkBrown,
      tertiary: p.success,
      onTertiary: p.warmWhite,
      error: p.error,
      onError: p.warmWhite,
      surface: p.warmWhite,
      onSurface: p.primaryText,
      surfaceContainerLowest: p.warmWhite,
      surfaceContainerLow: p.cream,
      surfaceContainer: p.cream,
      surfaceContainerHigh: p.secondaryBackground,
      surfaceContainerHighest: p.secondaryBackground,
      onSurfaceVariant: p.secondaryText,
      outline: p.borderColor,
      outlineVariant: p.borderColor,
    );

    return _buildThemeData(
      brightness: Brightness.light,
      colorScheme: colorScheme,
      palette: p,
    );
  }

  static ThemeData dark() {
    const p = KittyPalette.dark;
    final colorScheme = ColorScheme(
      brightness: Brightness.dark,
      primary: p.primaryGinger,
      onPrimary: const Color(0xFF281A10),
      primaryContainer: p.softGinger,
      onPrimaryContainer: p.darkBrown,
      secondary: p.deepGinger,
      onSecondary: p.warmWhite,
      secondaryContainer: p.secondaryBackground,
      onSecondaryContainer: p.darkBrown,
      tertiary: p.success,
      onTertiary: const Color(0xFF132219),
      error: p.error,
      onError: const Color(0xFF2A1414),
      surface: p.cream,
      onSurface: p.primaryText,
      surfaceContainerLowest: p.lightBackground,
      surfaceContainerLow: p.cream,
      surfaceContainer: p.cream,
      surfaceContainerHigh: p.warmWhite,
      surfaceContainerHighest: p.secondaryBackground,
      onSurfaceVariant: p.secondaryText,
      outline: p.borderColor,
      outlineVariant: p.borderColor,
    );

    return _buildThemeData(
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      palette: p,
    );
  }

  static ThemeData _buildThemeData({
    required Brightness brightness,
    required ColorScheme colorScheme,
    required KittyPalette palette,
  }) {
    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
    );

    return base.copyWith(
      scaffoldBackgroundColor: palette.lightBackground,
      textTheme: _buildTextTheme(base.textTheme, palette),
      extensions: [palette],
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: palette.cream,
        foregroundColor: palette.primaryText,
        surfaceTintColor: Colors.transparent,
        shape: Border(
          bottom: BorderSide(color: palette.borderColor, width: 1),
        ),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: palette.deepGinger,
        unselectedLabelColor: palette.secondaryText,
        indicatorColor: palette.primaryGinger,
        dividerColor: palette.borderColor,
        labelStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: palette.warmWhite,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: palette.borderColor, width: 1),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: palette.cream,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: palette.borderColor, width: 1),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: palette.cream,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: palette.primaryGinger,
          foregroundColor: brightness == Brightness.light
              ? palette.warmWhite
              : const Color(0xFF281A10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: palette.primaryText,
          backgroundColor: palette.secondaryBackground,
          side: BorderSide(color: palette.borderColor),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          textStyle: const TextStyle(fontWeight: FontWeight.w500),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: palette.deepGinger,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: palette.primaryGinger,
        foregroundColor: brightness == Brightness.light
            ? palette.warmWhite
            : const Color(0xFF281A10),
        elevation: 2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: palette.secondaryBackground,
        selectedColor: palette.softGinger,
        side: BorderSide(color: palette.borderColor),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        labelStyle: TextStyle(
          color: palette.primaryText,
          fontWeight: FontWeight.w500,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: palette.secondaryBackground,
        hintStyle: TextStyle(color: palette.secondaryText),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: palette.borderColor),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: palette.borderColor),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: palette.primaryGinger, width: 1.6),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: palette.borderColor,
        thickness: 1,
      ),
      scrollbarTheme: ScrollbarThemeData(
        thickness: const WidgetStatePropertyAll(6.0),
        radius: const Radius.circular(8),
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.dragged)) {
            return palette.deepGinger;
          }
          return palette.primaryGinger.withValues(alpha: 0.72);
        }),
        trackColor: WidgetStatePropertyAll(
          palette.borderColor.withValues(alpha: 0.35),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: palette.darkBrown,
        contentTextStyle: TextStyle(
          color: brightness == Brightness.light
              ? palette.cream
              : const Color(0xFF1A1512),
          fontWeight: FontWeight.w500,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
    );
  }
}
