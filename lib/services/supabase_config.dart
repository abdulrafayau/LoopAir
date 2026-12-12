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

  static bool _ready = false;

  /// True once [init] has completed. Unit tests that do not initialize
  /// Supabase run against the local SharedPreferences fallback instead.
  static bool get isReady => _ready;

  static SupabaseClient get client => Supabase.instance.client;

  static Future<void> init() async {
    if (_ready) return;
    await Supabase.initialize(
      url: url,
      publishableKey: publishableKey,
    );
    _ready = true;
  }
}
