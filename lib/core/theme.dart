import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Shown in the app. Keep in step with `version:` in pubspec.yaml.
/// Grows a fixed height with the reader's text size, so large text still fits.
double withText(BuildContext context, double height) {
  final f = MediaQuery.textScalerOf(context).scale(100) / 100;
  return f <= 1 ? height : height * f;
}

const appVersion = '1.5.4';

/// LoopAir design tokens, in a light and a dark version.
///
/// Direction: calm canvas, borderless cards with generous radii, a deep navy
/// for hero surfaces and active states, and soft pastel tiles that give each
/// section its own identity. Flat colour only, no gradients.
///
/// Every token is a getter that follows [AppColors.dark], so the whole app
/// switches when the appearance changes (see `ThemeController`). Pair a
/// background token with its own text token (`sage` with `sageInk`, `navy`
/// with `onNavy`) and both modes stay readable; `test/contrast_test.dart`
/// checks every screen.
class AppColors {
  AppColors._();

  /// True while the dark palette is in use.
  static bool dark = false;

  static Color _c(int light, int dark) => Color(AppColors.dark ? dark : light);

  /// Logo blue: links, accents, fills with white text.
  static Color get brand => _c(0xFF0066D6, 0xFF4A94F2);
  static Color get brandDark => _c(0xFF004C9F, 0xFF3D8AF0);
  static Color get brandTint => _c(0xFFE1EEFC, 0xFF15294A);
  /// Hero surfaces, active pill, primary buttons (white text on top).
  static Color get navy => _c(0xFF02224E, 0xFF1C4282);
  static Color get navySoft => _c(0xFF123463, 0xFF2A5196);
  /// Main text.
  static Color get ink => _c(0xFF111622, 0xFFF1F3F7);
  /// Paragraph text.
  static Color get body => _c(0xFF3B4253, 0xFFC9CED8);
  /// Secondary text.
  static Color get muted => _c(0xFF565D6C, 0xFFA0A7B5);
  /// Hints and captions.
  static Color get subtle => _c(0xFF656C7C, 0xFF8C93A1);
  static Color get line => _c(0xFFE9EAEE, 0xFF272C37);
  static Color get lineStrong => _c(0xFFD6D9E0, 0xFF3A404D);
  /// Page background.
  static Color get canvas => _c(0xFFF4F4F6, 0xFF0C0F14);
  /// Cards.
  static Color get surface => _c(0xFFFFFFFF, 0xFF171B24);
  /// Wells inside cards.
  static Color get sunken => _c(0xFFF0F1F4, 0xFF1E232D);
  static Color get lavender => _c(0xFFDDDAF8, 0xFF27243F);
  static Color get lavenderInk => _c(0xFF4B3FA8, 0xFFC9C2FF);
  static Color get butter => _c(0xFFF6E8B1, 0xFF332B14);
  static Color get butterInk => _c(0xFF6B5000, 0xFFF0D47A);
  static Color get sage => _c(0xFFD3E8DC, 0xFF19302A);
  static Color get sageInk => _c(0xFF225A40, 0xFF9FDABA);
  static Color get blush => _c(0xFFF5E1D8, 0xFF36231D);
  static Color get blushInk => _c(0xFF8C3F22, 0xFFF4B9A0);
  static Color get sky => _c(0xFFD9E7F7, 0xFF182A40);
  static Color get skyInk => _c(0xFF1F4F8A, 0xFFA9CBF2);
  static Color get success => _c(0xFF117742, 0xFF55C98C);
  static Color get successTint => _c(0xFFE3F3EA, 0xFF142A1F);
  static Color get warning => _c(0xFF9A5508, 0xFFF2A852);
  static Color get warningTint => _c(0xFFFCF0DD, 0xFF33250F);
  static Color get danger => _c(0xFFC0362C, 0xFFFF7D72);
  static Color get dangerTint => _c(0xFFFBE7E5, 0xFF3A1D1B);
  static Color get info => _c(0xFF2756C5, 0xFF8AABFF);
  static Color get infoTint => _c(0xFFE6EDFC, 0xFF18233F);
  static Color get live => _c(0xFFB0461A, 0xFFFF8F5C);
  static Color get liveTint => _c(0xFFFDEDE4, 0xFF3A2216);
  /// Text on navy and other solid brand fills.
  /// Solid fills behind white text: buttons, badges, banners, carousel
  /// slides. In light mode they equal the plain tokens; in dark mode the plain
  /// tokens are bright (for text on dark cards), so these stay deep enough
  /// for white text.
  static Color get brandSolid => _c(0xFF0066D6, 0xFF2F6FD6);
  static Color get liveSolid => _c(0xFFB0461A, 0xFF9E3F1E);
  static Color get successSolid => _c(0xFF117742, 0xFF1F7A4D);
  static Color get warningSolid => _c(0xFF9A5508, 0xFFA65C0A);
  static Color get dangerSolid => _c(0xFFC0362C, 0xFFB8432F);

  /// [c] darkened just enough for white text on it to read (4.5:1). For
  /// colours chosen elsewhere, such as a society's own colour.
  static Color readableFill(Color c) {
    var out = c;
    for (var i = 0; i < 12 && _contrastWithWhite(out) < 4.5; i++) {
      out = Color.lerp(out, const Color(0xFF000000), 0.08)!;
    }
    return out;
  }

  static double _contrastWithWhite(Color c) => 1.05 / (c.computeLuminance() + 0.05);

  /// The floating tab bar: a navy bar with a white pill by day; at night a
  /// raised dark bar with a blue pill, so nothing bright glares.
  static Color get navBar => _c(0xFF02224E, 0xFF1F2430);
  static Color get navPill => _c(0xFFFFFFFF, 0xFF2F6FD6);
  static Color get navOn => _c(0xFF02224E, 0xFFFFFFFF);
  static Color get navOff => _c(0xB3FFFFFF, 0xFFA0A7B5);

  /// A hairline around cards in dark mode, where a shadow cannot show.
  static Color? get cardEdge => dark ? const Color(0xFF262C38) : null;

  static Color get onNavy => _c(0xFFFFFFFF, 0xFFFFFFFF);
  /// Secondary text on navy.
  static Color get onNavyMuted => _c(0xFF9CC3EE, 0xFFB5D3F5);
}

class AppSpace {
  AppSpace._();
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 20.0;
  static const xxl = 24.0;
  static const xxxl = 32.0;
  static const page = EdgeInsets.symmetric(horizontal: 20);
}

class AppRadius {
  AppRadius._();
  static const sm = 12.0;
  static const md = 20.0;
  static const lg = 28.0;
  static final card = BorderRadius.circular(md);
}

class AppText {
  AppText._();

  static TextStyle get _base => GoogleFonts.plusJakartaSans(color: AppColors.ink);

  /// Large editorial headline. Pair with [displayLight] in a Text.rich.
  static TextStyle get display => _base.copyWith(
      fontSize: 30, fontWeight: FontWeight.w700, height: 1.15, letterSpacing: -0.9);
  static TextStyle get displayLight => display.copyWith(fontWeight: FontWeight.w300);
  static TextStyle get title => _base.copyWith(
      fontSize: 21, fontWeight: FontWeight.w700, height: 1.25, letterSpacing: -0.5);
  static TextStyle get heading => _base.copyWith(
      fontSize: 16, fontWeight: FontWeight.w700, height: 1.3, letterSpacing: -0.2);
  static TextStyle get bodyStrong =>
      _base.copyWith(fontSize: 14, fontWeight: FontWeight.w600, height: 1.4);
  static TextStyle get body => _base.copyWith(
      fontSize: 14, fontWeight: FontWeight.w400, height: 1.55, color: AppColors.body);
  static TextStyle get small => _base.copyWith(
      fontSize: 12.5, fontWeight: FontWeight.w500, height: 1.4, color: AppColors.muted);
  static TextStyle get label => _base.copyWith(
      fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.0, color: AppColors.subtle);
  static TextStyle get mono => GoogleFonts.jetBrainsMono(
      fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.ink, letterSpacing: 0.4);
  static TextStyle get number => _base.copyWith(
      fontSize: 28,
      fontWeight: FontWeight.w700,
      letterSpacing: -1.0,
      height: 1.1,
      fontFeatures: const [FontFeature.tabularFigures()]);
}

ThemeData buildTheme() {
  final base = ThemeData(
    useMaterial3: true,
    brightness: AppColors.dark ? Brightness.dark : Brightness.light,
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.brand,
      brightness: AppColors.dark ? Brightness.dark : Brightness.light,
      primary: AppColors.brand,
      onPrimary: AppColors.onNavy,
      surface: AppColors.surface,
      onSurface: AppColors.ink,
      error: AppColors.danger,
    ).copyWith(surfaceTint: Colors.transparent),
    scaffoldBackgroundColor: AppColors.canvas,
  );

  final textTheme = GoogleFonts.plusJakartaSansTextTheme(base.textTheme).apply(
    bodyColor: AppColors.ink,
    displayColor: AppColors.ink,
  );

  OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.sm + 2),
        borderSide: BorderSide(color: c, width: w),
      );

  return base.copyWith(
    textTheme: textTheme,
    appBarTheme: AppBarTheme(
      backgroundColor: AppColors.canvas,
      foregroundColor: AppColors.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      titleTextStyle: AppText.heading,
    ),
    dividerTheme: DividerThemeData(color: AppColors.line, thickness: 1, space: 1),
    cardTheme: CardThemeData(
      color: AppColors.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: AppRadius.card),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      labelStyle: AppText.body.copyWith(color: AppColors.muted),
      hintStyle: AppText.body.copyWith(color: AppColors.subtle),
      prefixIconColor: AppColors.muted,
      suffixIconColor: AppColors.muted,
      border: border(AppColors.line),
      enabledBorder: border(AppColors.line),
      focusedBorder: border(AppColors.navy, 1.4),
      errorBorder: border(AppColors.danger),
      focusedErrorBorder: border(AppColors.danger, 1.4),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.navy,
        foregroundColor: Colors.white,
        disabledBackgroundColor: AppColors.lineStrong,
        disabledForegroundColor: Colors.white,
        minimumSize: const Size(0, 54),
        padding: const EdgeInsets.symmetric(horizontal: 22),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: AppText.bodyStrong.copyWith(fontSize: 15),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.ink,
        backgroundColor: AppColors.surface,
        minimumSize: const Size(0, 54),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        side: BorderSide(color: AppColors.line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: AppText.bodyStrong.copyWith(fontSize: 15),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.brand,
        textStyle: AppText.bodyStrong,
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: AppColors.surface,
      selectedColor: AppColors.navy,
      side: BorderSide.none,
      labelStyle: AppText.small.copyWith(color: AppColors.body, fontWeight: FontWeight.w600),
      // a selected chip is navy: its text must be light in both modes
      secondaryLabelStyle: AppText.small.copyWith(color: AppColors.onNavy, fontWeight: FontWeight.w700),
      checkmarkColor: AppColors.onNavy,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(100)),
      showCheckmark: false,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: AppColors.lineStrong,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.lg)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md + 4)),
      titleTextStyle: AppText.heading.copyWith(fontSize: 18),
      contentTextStyle: AppText.body,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.navy,
      contentTextStyle: AppText.body.copyWith(color: Colors.white),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: AppColors.ink,
      unselectedLabelColor: AppColors.muted,
      labelStyle: AppText.bodyStrong,
      unselectedLabelStyle: AppText.body.copyWith(fontWeight: FontWeight.w500),
      indicatorColor: AppColors.navy,
      indicatorSize: TabBarIndicatorSize.label,
      dividerColor: AppColors.line,
    ),
    switchTheme: SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? AppColors.navy : AppColors.lineStrong),
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
      TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
    }),
  );
}
