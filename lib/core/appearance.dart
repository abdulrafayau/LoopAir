import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'theme.dart';

/// What the person picked under Profile > Appearance.
enum Appearance {
  system('Match phone', Icons.brightness_auto_rounded),
  light('Light', Icons.light_mode_rounded),
  dark('Dark', Icons.dark_mode_rounded);

  final String label;
  final IconData icon;
  const Appearance(this.label, this.icon);
}

/// Light or dark mode for the whole app.
///
/// Colours come from [AppColors], whose tokens follow [AppColors.dark]. When
/// the mode changes this flips that flag, then rebuilds every widget on
/// screen so nothing keeps an old colour (const widgets included).
class ThemeController extends ChangeNotifier with WidgetsBindingObserver {
  ThemeController._();
  static final instance = ThemeController._();

  static const _key = 'loopair_appearance';

  Appearance _mode = Appearance.system;
  Appearance get mode => _mode;

  /// Whether the dark palette is showing now.
  bool get isDark => AppColors.dark;

  bool _started = false;

  /// Reads the saved choice. Call once before the first frame.
  Future<void> load() async {
    if (!_started) {
      _started = true;
      WidgetsBinding.instance.addObserver(this);
    }
    try {
      final p = await SharedPreferences.getInstance();
      _mode = Appearance.values.asNameMap()[p.getString(_key)] ?? Appearance.system;
    } catch (_) {
      _mode = Appearance.system;
    }
    _apply(rebuild: false);
  }

  Future<void> set(Appearance m) async {
    if (m == _mode) return;
    _mode = m;
    _apply();
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_key, m.name);
    } catch (_) {
      // Not saved: the choice still holds until the app closes.
    }
  }

  @override
  void didChangePlatformBrightness() => _apply();

  static bool _phoneIsDark() =>
      WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark;

  void _apply({bool rebuild = true}) {
    final dark = switch (_mode) {
      Appearance.light => false,
      Appearance.dark => true,
      Appearance.system => _phoneIsDark(),
    };
    final changed = dark != AppColors.dark;
    AppColors.dark = dark;
    SystemChrome.setSystemUIOverlayStyle(overlay);
    if (!changed) return;
    notifyListeners();
    if (rebuild) rebuildAll();
  }

  /// Status and navigation bar icons that suit the current mode.
  static SystemUiOverlayStyle get overlay => SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: AppColors.dark ? Brightness.light : Brightness.dark,
        statusBarBrightness: AppColors.dark ? Brightness.dark : Brightness.light,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: AppColors.dark ? Brightness.light : Brightness.dark,
      );

  /// Marks every element for rebuilding, so each `AppColors` read runs again.
  static void rebuildAll() {
    final root = WidgetsBinding.instance.rootElement;
    if (root == null) return;
    void visit(Element e) {
      e.markNeedsBuild();
      e.visitChildren(visit);
    }

    root.visitChildren(visit);
  }

  /// Test helper: switch the palette without saving anything.
  @visibleForTesting
  static void debugSet(bool dark) => AppColors.dark = dark;
}
