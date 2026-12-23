import 'package:flutter/material.dart';

import 'data/ledger.dart';
import 'flows/category_guess.dart';

/// The app's own colours, taken from rupee notes: the ₹200's marigold for
/// what matters today, with ink for the rest.
@immutable
class Look extends ThemeExtension<Look> {
  const Look({
    required this.hero,
    required this.onHero,
    required this.spent,
    required this.ahead,
    required this.picked,
    required this.get,
    required this.owe,
    required this.track,
  });

  static const light = Look(
    hero: Color(0xFFFFC83D),
    onHero: Color(0xFF1C1A33),
    spent: Color(0xFF1C1A33),
    ahead: Color(0xFFFFF1C7),
    picked: Color(0xFFFFFFFF),
    get: Color(0xFF0B6E8C),
    owe: Color(0xFFA8326E),
    track: Color(0xFFDAD7E8),
  );
  static const dark = Look(
    hero: Color(0xFF2A264C),
    onHero: Color(0xFFFFD978),
    spent: Color(0xFFFFC83D),
    ahead: Color(0xFF3D3868),
    picked: Color(0xFF4A447A),
    get: Color(0xFF6CC9E4),
    owe: Color(0xFFF093BF),
    track: Color(0xFF3B3760),
  );

  /// Behind the month, and what is drawn on it.
  final Color hero;
  final Color onHero;

  /// A day's bar: what it took, and what it can still take.
  final Color spent;
  final Color ahead;

  /// Behind the day being looked at.
  final Color picked;

  /// Money coming back to you, and money you owe. Neither is an error, so
  /// neither is ever red.
  final Color get;
  final Color owe;

  /// Behind a bar.
  final Color track;

  static Look of(BuildContext context) => Theme.of(context).extension<Look>()!;

  @override
  Look copyWith() => this;

  @override
  Look lerp(Look? other, double t) {
    if (other == null) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return Look(
      hero: mix(hero, other.hero),
      onHero: mix(onHero, other.onHero),
      spent: mix(spent, other.spent),
      ahead: mix(ahead, other.ahead),
      picked: mix(picked, other.picked),
      get: mix(get, other.get),
      owe: mix(owe, other.owe),
      track: mix(track, other.track),
    );
  }
}

ThemeData buildTheme(Brightness brightness) {
  final light = brightness == Brightness.light;
  final scheme = ColorScheme(
    brightness: brightness,
    primary: light ? const Color(0xFF1C1A33) : const Color(0xFFFFC83D),
    onPrimary: light ? Colors.white : const Color(0xFF1C1A33),
    secondary: light ? const Color(0xFF5F5C78) : const Color(0xFFB1ADCC),
    onSecondary: light ? Colors.white : const Color(0xFF15142A),
    secondaryContainer: light
        ? const Color(0xFFFFE08F)
        : const Color(0xFF4A447A),
    onSecondaryContainer: light
        ? const Color(0xFF1C1A33)
        : const Color(0xFFFFE9B3),
    error: light ? const Color(0xFFB3261E) : const Color(0xFFFFB4AB),
    onError: light ? Colors.white : const Color(0xFF690005),
    surface: light ? const Color(0xFFF6F5FA) : const Color(0xFF15142A),
    onSurface: light ? const Color(0xFF1C1A33) : const Color(0xFFF1EFFA),
    onSurfaceVariant: light ? const Color(0xFF5F5C78) : const Color(0xFFB1ADCC),
    surfaceContainerLowest: light ? Colors.white : const Color(0xFF100F22),
    surfaceContainerLow: light ? Colors.white : const Color(0xFF221F3D),
    surfaceContainer: light ? Colors.white : const Color(0xFF221F3D),
    surfaceContainerHigh: light
        ? const Color(0xFFECEAF4)
        : const Color(0xFF2C2850),
    surfaceContainerHighest: light
        ? const Color(0xFFDAD7E8)
        : const Color(0xFF3B3760),
    outline: light ? const Color(0xFF8B87A3) : const Color(0xFF8E89B0),
    outlineVariant: light ? const Color(0xFFDAD7E8) : const Color(0xFF3B3760),
    inverseSurface: light ? const Color(0xFF1C1A33) : const Color(0xFFF1EFFA),
    onInverseSurface: light ? Colors.white : const Color(0xFF15142A),
    inversePrimary: light ? const Color(0xFFFFC83D) : const Color(0xFF1C1A33),
  );
  final text = _text(scheme.onSurface);
  final base = ThemeData(
    colorScheme: scheme,
    fontFamily: _family,
    textTheme: text,
    extensions: [if (light) Look.light else Look.dark],
  );
  RoundedRectangleBorder rounded(double radius) =>
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));
  return base.copyWith(
    appBarTheme: AppBarTheme(
      centerTitle: false,
      backgroundColor: scheme.surface,
      titleTextStyle: text.titleLarge,
      scrolledUnderElevation: 0,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerLow,
      hintStyle: TextStyle(color: scheme.onSurfaceVariant),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: scheme.outlineVariant, width: 2),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: scheme.outlineVariant, width: 2),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: scheme.onSurface, width: 2),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        textStyle: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        shape: rounded(18),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: scheme.onSurface,
        minimumSize: const Size(48, 48),
        textStyle: text.labelLarge,
        shape: rounded(14),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: scheme.onSurface,
        minimumSize: const Size.fromHeight(52),
        textStyle: text.labelLarge,
        side: BorderSide(color: scheme.outlineVariant, width: 2),
        shape: rounded(18),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      selectedColor: scheme.primary,
      checkmarkColor: scheme.onPrimary,
      labelStyle: text.labelLarge,
      secondaryLabelStyle: text.labelLarge?.copyWith(color: scheme.onPrimary),
      side: BorderSide(color: scheme.outlineVariant, width: 2),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
      shape: rounded(14),
      showCheckmark: false,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      minVerticalPadding: 10,
      titleTextStyle: text.titleMedium,
      subtitleTextStyle: text.bodySmall?.copyWith(
        color: scheme.onSurfaceVariant,
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      contentTextStyle: text.bodyMedium?.copyWith(
        color: scheme.onInverseSurface,
      ),
      actionTextColor: scheme.inversePrimary,
      shape: rounded(16),
    ),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant, space: 1),
  );
}

const _family = 'Anek Latin';

/// Headings are set narrower, so a whole sentence fits in two lines.
TextTheme _text(Color ink) {
  TextStyle style(
    double size,
    FontWeight weight,
    double height, {
    bool narrow = false,
  }) => TextStyle(
    fontFamily: _family,
    fontSize: size,
    fontWeight: weight,
    height: height,
    letterSpacing: 0,
    color: ink,
    leadingDistribution: TextLeadingDistribution.even,
    fontVariations: narrow ? const [FontVariation.width(88)] : null,
  );
  final (w4, w5, w6, w7) = (
    FontWeight.w400,
    FontWeight.w500,
    FontWeight.w600,
    FontWeight.w700,
  );
  return TextTheme(
    displayLarge: style(48, w7, 1.08, narrow: true),
    displayMedium: style(40, w7, 1.08, narrow: true),
    displaySmall: style(34, w7, 1.1, narrow: true),
    headlineLarge: style(34, w7, 1.1, narrow: true),
    headlineMedium: style(30, w7, 1.12, narrow: true),
    headlineSmall: style(26, w7, 1.15, narrow: true),
    titleLarge: style(20, w7, 1.25),
    titleMedium: style(17, w6, 1.3),
    titleSmall: style(16, w6, 1.3),
    bodyLarge: style(17, w4, 1.4),
    bodyMedium: style(16, w4, 1.4),
    bodySmall: style(14.5, w4, 1.35),
    labelLarge: style(16, w6, 1.3),
    labelMedium: style(14, w5, 1.3),
    labelSmall: style(13, w5, 1.3),
  );
}

/// Digits that line up in columns, for money.
const tabular = [FontFeature.tabularFigures()];

extension BalanceColors on ColorScheme {
  /// Blue when someone owes you, plum when you owe, muted when even.
  ///
  /// Owing money is not an error, so it never uses the error red.
  Color forSign(int sign) {
    final look = brightness == Brightness.light ? Look.light : Look.dark;
    return switch (sign) {
      > 0 => look.get,
      < 0 => look.owe,
      _ => onSurfaceVariant,
    };
  }
}

/// Dark enough for white icons, and apart enough to tell bars from each
/// other. A category keeps its colour as others come and go after it.
const _categoryColors = [
  Color(0xFFA8623A),
  Color(0xFF177E9E),
  Color(0xFFBC3C80),
  Color(0xFF7866B8),
  Color(0xFF6E7A2A),
  Color(0xFF2F7D5B),
  Color(0xFF9A5B1E),
  Color(0xFF4C6FB3),
];

/// For what stands for several things, or for no category.
const mixedColor = Color(0xFF4B4870);

Color categoryColor(Ledger ledger, String? id) {
  final index = ledger.categories.indexWhere((c) => c.id == id);
  return index < 0
      ? mixedColor
      : _categoryColors[index % _categoryColors.length];
}

IconData categoryIcon(Ledger ledger, String? id) =>
    switch (ledger.category(id)) {
      null => Icons.more_horiz,
      final c => switch (kindOfCategory(c.name)) {
        'Food' => Icons.ramen_dining_outlined,
        'Travel' => Icons.directions_bus_outlined,
        'Fun' => Icons.confirmation_number_outlined,
        'Shopping' => Icons.shopping_bag_outlined,
        'Bills' => Icons.receipt_long_outlined,
        'Health' => Icons.favorite_border,
        _ => Icons.sell_outlined,
      },
    };

extension ChartColors on ColorScheme {
  Color get bar => brightness == Brightness.light
      ? const Color(0xFF177E9E)
      : const Color(0xFF6CC9E4);
}
