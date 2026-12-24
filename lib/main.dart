import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthChangeEvent;

import 'core/appearance.dart';
import 'core/theme.dart';
import 'data/app_store.dart';
import 'core/widgets.dart';
import 'features/auth/reset_password_screen.dart';
import 'features/shell/home_shell.dart';
import 'features/splash/splash_screen.dart';
import 'services/supabase_config.dart';

final _nav = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Fonts ship with the app: same look offline, no request to Google.
  GoogleFonts.config.allowRuntimeFetching = false;
  LicenseRegistry.addLicense(() async* {
    for (final f in ['PlusJakartaSans', 'JetBrainsMono']) {
      yield LicenseEntryWithLineBreaks([f], await rootBundle.loadString('assets/google_fonts/$f-OFL.txt'));
    }
  });
  // Light or dark, as saved (or as the phone is set).
  await ThemeController.instance.load();
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  // Never fall through to the demo data when the real backend fails to start.
  while (true) {
    try {
      await SupabaseConfig.init();
      break;
    } catch (e) {
      debugPrint('Supabase failed to start: $e');
      await _waitForRetry();
    }
  }
  if (SupabaseConfig.isReady) _listenForRecovery();
  runApp(ChangeNotifierProvider(create: (_) => AppStore()..load(), child: LoopAirApp()));
}

Future<void> _waitForRetry() {
  final retry = Completer<void>();
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('LoopAir could not start', style: AppText.title),
                const SizedBox(height: 8),
                Text('Check your connection and try again.', style: AppText.body),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: () => retry.isCompleted ? null : retry.complete(),
                  child: const Text('Try again'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  return retry.future;
}

/// The link in a password-reset email opens the app signed in for one step.
void _listenForRecovery() {
  SupabaseConfig.client.auth.onAuthStateChange.listen((state) {
    if (state.event == AuthChangeEvent.signedIn) {
      unawaited(_activated());
      return;
    }
    if (state.event != AuthChangeEvent.passwordRecovery) return;
    _recoveryAt = DateTime.now();
    if (SplashScreen.active) {
      SplashScreen.openReset = true;
    } else {
      _nav.currentState?.push(MaterialPageRoute(builder: (_) => ResetPasswordScreen(fromLink: true)));
    }
  }, onError: (Object e) {
    debugPrint('Auth link problem: $e');
    // An old link, or one opened on another phone. The email may well be
    // confirmed already, so say what to do rather than what went wrong.
    final c = _nav.currentContext;
    if (c != null && c.mounted) {
      toast(c, 'That link has expired or belongs to another phone. If your email is confirmed, just sign in.',
          error: true);
    }
  });
}

/// When a password-reset link last arrived. It signs the phone in too, and
/// that must lead to the reset screen, not into the account.
DateTime? _recoveryAt;

/// The activation email's link opened the app and signed it in.
Future<void> _activated() async {
  // At launch the splash screen loads the session itself.
  if (SplashScreen.active) return;
  await Future<void>.delayed(Duration(milliseconds: 400));
  final r = _recoveryAt;
  if (r != null && DateTime.now().difference(r) < Duration(seconds: 10)) return;
  final c = _nav.currentContext;
  if (c == null || !c.mounted) return;
  final store = c.read<AppStore>();
  if (!await store.adoptSession()) return;
  _nav.currentState?.pushAndRemoveUntil(MaterialPageRoute(builder: (_) => HomeShell()), (_) => false);
  final c2 = _nav.currentContext;
  if (c2 != null && c2.mounted) toast(c2, 'Email confirmed. Welcome to LoopAir!');
}

class LoopAirApp extends StatelessWidget {
  const LoopAirApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(listenable: ThemeController.instance, builder: (context, _) => _app());
  }

  Widget _app() {
    return MaterialApp(
      title: 'LoopAir',
      navigatorKey: _nav,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      themeAnimationDuration: Duration.zero,
      home: SplashScreen(),
      builder: (context, child) {
        // Keep text readable but stop extreme system scaling from breaking layouts.
        final mq = MediaQuery.of(context);
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: ThemeController.overlay,
          child: MediaQuery(
            data: mq.copyWith(textScaler: mq.textScaler.clamp(minScaleFactor: 0.9, maxScaleFactor: 1.3)),
            child: child!,
          ),
        );
      },
    );
  }
}
