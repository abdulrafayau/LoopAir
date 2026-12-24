import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Central Supabase client configuration and lifecycle helper.
class SupabaseConfig {
  SupabaseConfig._();

  static const url = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://yhbonzrmybrqyxethoaa.supabase.co',
  );

  static const publishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
    defaultValue: 'sb_publishable_x2jPMmkEixRky2DcYpGZBg_USqJWTkh',
  );

  /// `--dart-define=LOOPAIR_DEMO=true` builds a self-contained demo: seeded
  /// data on the device, demo sign-in buttons, no network.
  static const demo = bool.fromEnvironment('LOOPAIR_DEMO');

  /// Where the password-reset email sends the user back to.
  static const resetRedirect = 'loopair://reset';

  /// Where the sign-up activation email sends the user back to.
  static const confirmRedirect = 'loopair://confirm';

  static bool _ready = false;

  /// True once [init] has completed. Unit tests that do not initialize
  /// Supabase run against the local SharedPreferences fallback instead.
  static bool get isReady => _ready;

  static SupabaseClient? _override;
  static SupabaseClient get client => _override ?? Supabase.instance.client;

  /// Points the app at another client (integration tests).
  @visibleForTesting
  static void useClient(SupabaseClient? c) {
    _override = c;
    _ready = c != null;
  }

  static Future<void> init() async {
    if (_ready || demo) return;
    await Supabase.initialize(url: url, publishableKey: publishableKey);
    _ready = true;
  }
}
