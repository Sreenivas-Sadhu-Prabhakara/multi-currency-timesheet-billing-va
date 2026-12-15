import 'package:flutter/material.dart';

/// The look of the app, built for one situation: a VA or an agency owner at a
/// desk, checking a figure that is about to go to a client or into a return.
///
/// That drives the choices here - tabular figures that line up in a column,
/// generous tap targets for the phone, strong contrast, and no decoration
/// that costs legibility. No font is downloaded; the app uses whatever the
/// platform supplies, so it works with no network and loads instantly.
class AppTheme {
  AppTheme._();

  /// The one brand colour.
  static const Color accent = Color(0xFF4F46E5);

  /// Money out - fees, adverse variance, what is still owed.
  static const Color debitInk = Color(0xFFB42318);

  /// Money in - received, settled.
  static const Color creditInk = Color(0xFF15803D);

  /// Something the app worked out rather than copied off a statement.
  static const Color estimateInk = Color(0xFF9A6700);

  /// Nothing smaller than this is ever tapped.
  static const double tapTarget = 52;

  /// The widest a column of figures gets before it starts to centre itself.
  static const double contentWidth = 720;

  static ThemeData light() => _build(Brightness.light);

  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: brightness,
    );
    final base = ThemeData(colorScheme: scheme, useMaterial3: true);

    return base.copyWith(
      scaffoldBackgroundColor: scheme.surface,
      textTheme: base.textTheme.copyWith(
        headlineSmall: base.textTheme.headlineSmall?.copyWith(
          fontSize: 24,
          fontWeight: FontWeight.w700,
        ),
        titleLarge: base.textTheme.titleLarge?.copyWith(
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
        titleMedium: base.textTheme.titleMedium?.copyWith(
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
        bodyLarge: base.textTheme.bodyLarge?.copyWith(fontSize: 16),
        bodyMedium: base.textTheme.bodyMedium?.copyWith(fontSize: 15),
        labelLarge: base.textTheme.labelLarge?.copyWith(fontSize: 15),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: base.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
          color: scheme.onSurface,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(tapTarget),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(12)),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(tapTarget),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(12)),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 44),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHighest,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 16,
        ),
        border: const OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(12)),
          borderSide: BorderSide.none,
        ),
        labelStyle: TextStyle(fontSize: 15, color: scheme.onSurfaceVariant),
      ),
      listTileTheme: const ListTileThemeData(
        minVerticalPadding: 12,
        horizontalTitleGap: 12,
      ),
      dividerTheme: const DividerThemeData(space: 1, thickness: 1),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surfaceContainerLow,
        margin: EdgeInsets.zero,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
        ),
      ),
    );
  }

  /// Figures in a column must line up, or they cannot be compared at a glance.
  static const TextStyle figures = TextStyle(
    fontFeatures: [FontFeature.tabularFigures()],
    fontWeight: FontWeight.w600,
  );

  /// The colour an amount should be shown in.
  static Color amountInk(int minor, ColorScheme scheme) {
    if (minor > 0) {
      return scheme.brightness == Brightness.dark
          ? const Color(0xFF7BDCA0)
          : creditInk;
    }
    if (minor < 0) {
      return scheme.brightness == Brightness.dark
          ? const Color(0xFFFF8A80)
          : debitInk;
    }
    return scheme.onSurfaceVariant;
  }
}
