import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/appearance.dart';
import '../../core/logo.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../data/app_store.dart';
import '../auth/login_screen.dart';
import '../auth/reset_password_screen.dart';
import '../onboarding/onboarding_screen.dart';
import '../shell/home_shell.dart';

/// Launch animation. The dot of the "i" is the hero:
///   1. it appears on its own where the i will stand, crouches and jumps,
///   2. runs along the L and the infinity loop, which appear behind it,
///   3. hops over p, A and r, each popping up where it lands,
///   4. and settles back on top of the i.
/// A bead circles the small loop at the bottom until the app is ready, then
/// the logo fades away. A tap skips to the end.

/// Splash colours: the white page and navy letters of the logo, or the dark
/// canvas and white letters in dark mode (the Android launch screen matches).
Color get _bg => AppColors.dark ? AppColors.canvas : Colors.white;
Color get _ink => AppColors.dark ? Colors.white : LogoArt.navy;

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  /// True until the launch animation hands over to the first real screen.
  static bool active = true;

  /// A password-reset link opened the app: go there instead of home.
  static bool openReset = false;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with TickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: Duration(milliseconds: 3000));
  late final _exit = AnimationController(vsync: this, duration: Duration(milliseconds: 380));
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (Motion.reduced(context)) {
      _c.value = 1;
      Future.delayed(Duration(milliseconds: 700), _leave);
    } else {
      _c.forward().whenComplete(_leave);
    }
  }

  Future<void> _leave() async {
    if (!mounted) return;
    final store = context.read<AppStore>();
    while (!store.ready) {
      await Future<void>.delayed(Duration(milliseconds: 60));
      if (!mounted) return;
    }
    await _exit.forward();
    if (!mounted) return;
    SplashScreen.active = false;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        transitionDuration: Duration(milliseconds: 420),
        pageBuilder: (_, _, _) => SplashScreen.openReset
            ? ResetPasswordScreen(fromLink: true)
            : store.currentUser != null
            ? HomeShell()
            : (store.onboarded ? LoginScreen() : OnboardingScreen()),
        transitionsBuilder: (_, a, _, child) => FadeTransition(
          opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
          child: child,
        ),
      ),
    );
  }

  void _skip() {
    if (_c.isAnimating && _c.value < 0.9) _c.animateTo(1, duration: const Duration(milliseconds: 350));
  }

  @override
  void dispose() {
    _c.dispose();
    _exit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final out = CurvedAnimation(parent: _exit, curve: Curves.easeIn);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: ThemeController.overlay,
      child: Scaffold(
        backgroundColor: _bg,
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _skip,
          child: Semantics(
            label: 'LoopAir is starting',
            child: FadeTransition(
              opacity: ReverseAnimation(out),
              child: ScaleTransition(
                scale: Tween(begin: 1.0, end: 1.06).animate(out),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CustomPaint(painter: DotPainter(_c)),
                    LayoutBuilder(
                      builder: (_, box) {
                        final g = _Geometry(box.biggest);
                        return Stack(
                          children: [
                            Positioned(
                              left: 24,
                              right: 24,
                              top: g.at(const Offset(0, 531)).dy + 26,
                              child: FadeTransition(
                                opacity: CurvedAnimation(parent: _c, curve: const Interval(0.86, 1)),
                                child: Text(
                                  'Attendance and societies, accounted for.',
                                  textAlign: TextAlign.center,
                                  style: AppText.body.copyWith(color: AppColors.muted, fontSize: 14.5),
                                ),
                              ),
                            ),
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: bottom + 40,
                              child: FadeTransition(
                                opacity: CurvedAnimation(parent: _c, curve: const Interval(0.25, 0.4)),
                                child: const Center(
                                  child: LoopSpinner(width: 58, track: Color(0x260070E7), bead: LogoArt.blue),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Places the artwork on a screen of any size.
class _Geometry {
  final Size size;
  late final double scale = math.min(size.width * 0.80, 460) / LogoArt.bounds.width;
  late final Offset origin = Offset(
    size.width / 2 - LogoArt.bounds.center.dx * scale,
    size.height * 0.42 - LogoArt.bounds.center.dy * scale,
  );
  _Geometry(this.size);

  Offset at(Offset art) => origin + art * scale;
}

class DotPainter extends CustomPainter {
  final Animation<double> show;
  DotPainter(this.show) : super(repaint: show);

  // the beats of the story, as parts of the whole
  static const _appear = 0.08, _crouch = 0.13, _onL = 0.25, _offL = 0.35, _onLoop = 0.40, _offLoop = 0.63;
  static const _onP = 0.70, _onA = 0.77, _onR = 0.84, _home = 0.92;

  static double _part(double t, double a, double b, [Curve c = Curves.linear]) =>
      c.transform(((t - a) / (b - a)).clamp(0.0, 1.0));

  static Offset _hop(Offset a, Offset b, double k, double height) =>
      Offset.lerp(a, b, k)! - Offset(0, math.sin(k * math.pi) * height);

  @override
  void paint(Canvas canvas, Size size) {
    final t = show.value;
    final g = _Geometry(size);
    _logo(canvas, t, g);
    _ball(canvas, t, g);
  }

  void _logo(Canvas canvas, double t, _Geometry g) {
    canvas
      ..save()
      ..translate(g.origin.dx, g.origin.dy)
      ..scale(g.scale);
    LogoArt.drawL(canvas, _ink, _part(t, _onL, _offL, Curves.easeInOut));
    LogoArt.drawLoop(canvas, LogoArt.blue, _part(t, _onLoop, _offLoop, Curves.easeInOutSine));

    // Letters spring up from their feet when the ball touches them.
    void pop(double from, double x, double foot, void Function() draw) {
      final k = _part(t, from, from + 0.09, Curves.easeOutBack);
      if (k <= 0) return;
      canvas
        ..save()
        ..translate(x, foot)
        ..scale(0.7 + 0.3 * k, k)
        ..translate(-x, -foot);
      draw();
      canvas.restore();
    }

    pop(_onP - 0.035, 1117, 531, () => LogoArt.drawP(canvas, _ink));
    pop(_onA - 0.035, 1382, 464, () => LogoArt.drawA(canvas, LogoArt.blue));
    pop(_onR - 0.035, 1700, 464, () => LogoArt.drawR(canvas, _ink));
    pop(_onR, 1567, 464, () => LogoArt.drawI(canvas, _ink));
    canvas.restore();
  }

  /// The travelling dot: position, size, and how far it is stretched.
  void _ball(Canvas canvas, double t, _Geometry g) {
    final home = g.at(LogoArt.dot);
    final s = g.scale;
    final small = LogoArt.dotRadius * s;
    Offset p;
    var r = small;
    var stretch = 0.0; // >0 tall, <0 flat
    var color = _ink;

    if (t < _crouch) {
      // pops in where the i will be, then crouches before the jump
      p = home;
      r = small * 1.6 * _part(t, 0, _appear, Curves.easeOutBack);
      stretch = -0.3 * _part(t, _appear, _crouch, Curves.easeOut);
    } else if (t < _onL) {
      final k = _part(t, _crouch, _onL, Curves.easeInOutSine);
      p = _hop(home, g.at(const Offset(236, 219)), k, g.size.height * 0.12);
      r = small * (1.6 - 0.25 * k);
      stretch = 0.2 * math.sin(k * math.pi);
      color = Color.lerp(_ink, LogoArt.blue, k)!;
    } else if (t < _offL) {
      p = g.at(_along(LogoArt.lMetric, _part(t, _onL, _offL, Curves.easeInOut)));
      r = small * 1.35;
      color = LogoArt.blue;
    } else if (t < _onLoop) {
      p = _hop(
        g.at(const Offset(397, 423)),
        g.at(const Offset(463, 342)),
        _part(t, _offL, _onLoop),
        70 * s,
      );
      r = small * 1.35;
      color = LogoArt.blue;
    } else if (t < _offLoop) {
      p = g.at(_along(LogoArt.loopMetric, _part(t, _onLoop, _offLoop, Curves.easeInOutSine)));
      r = small * 1.45;
      color = _ink;
    } else {
      final stops = [
        (_offLoop, const Offset(463, 342)),
        (_onP, const Offset(1117, 188)),
        (_onA, const Offset(1382, 146)),
        (_onR, const Offset(1735, 208)),
        (_home, LogoArt.dot),
      ];
      final i = stops.lastIndexWhere((e) => t >= e.$1);
      if (i >= stops.length - 1) {
        p = home;
        // a soft landing
        final k = _part(t, _home, 1);
        stretch = -0.35 * math.sin(k * math.pi * 3) * (1 - k);
      } else {
        final k = _part(t, stops[i].$1, stops[i + 1].$1);
        p = _hop(g.at(stops[i].$2), g.at(stops[i + 1].$2), k, (i == 0 ? 230 : 120) * s);
        stretch = 0.18 * math.cos(k * math.pi * 2).abs() - 0.06;
      }
    }
    if (r <= 0) return;

    // inside a stroke of its own colour the ball needs a thin edge
    final edge = t >= _onL && t < _offLoop;
    canvas
      ..save()
      ..translate(p.dx, p.dy + (stretch < 0 ? r * -stretch : 0))
      ..scale(1 - stretch * 0.7, 1 + stretch);
    if (edge) canvas.drawCircle(Offset.zero, r * 1.22, Paint()..color = _bg);
    canvas.drawCircle(Offset.zero, r, Paint()..color = color);
    canvas.restore();
  }

  static Offset _along(PathMetric m, double k) => m.getTangentForOffset(m.length * k)!.position;

  @override
  bool shouldRepaint(DotPainter old) => false;
}
