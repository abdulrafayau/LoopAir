import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

// ======================================================================
// Motion system. One easing family and a few building blocks, so every
// screen moves the same way. All of it honours "reduce motion".
// ======================================================================

class Motion {
  Motion._();
  static const fast = Duration(milliseconds: 160);
  static const medium = Duration(milliseconds: 280);
  static const slow = Duration(milliseconds: 460);
  static const ease = Curves.easeOutCubic;

  static bool reduced(BuildContext c) => MediaQuery.maybeDisableAnimationsOf(c) ?? false;
}

/// Fades and lifts its child into place once, when first built.
class Reveal extends StatefulWidget {
  final Widget child;
  final int index;
  final double dy;
  const Reveal({super.key, required this.child, this.index = 0, this.dy = 22});
  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  static const _step = 55, _run = 420;
  late final int _delay = math.min(widget.index, 9) * _step;
  late final _c = AnimationController(vsync: this, duration: Duration(milliseconds: _delay + _run));
  late final _a = CurvedAnimation(
      parent: _c, curve: Interval(_delay / (_delay + _run), 1, curve: Motion.ease));
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // Rows scrolled into view later just appear: replaying would be noise.
    final scope = context.getInheritedWidgetOfExactType<_RevealScope>();
    final late = scope != null && DateTime.now().difference(scope.since).inMilliseconds > 900;
    Motion.reduced(context) || late ? _c.value = 1 : _c.forward();
  }

  @override
  void dispose() {
    _a.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: _a,
        child: AnimatedBuilder(
          animation: _a,
          builder: (_, child) =>
              Transform.translate(offset: Offset(0, widget.dy * (1 - _a.value)), child: child),
          child: widget.child,
        ),
      );
}

class _RevealScope extends InheritedWidget {
  final DateTime since;
  const _RevealScope({required this.since, required super.child});
  @override
  bool updateShouldNotify(_RevealScope old) => false;
}

/// A ListView whose children arrive one after another on first open, with
/// optional pull-to-refresh.
class RevealList extends StatefulWidget {
  final List<Widget> children;
  final EdgeInsetsGeometry? padding;
  final Future<void> Function()? onRefresh;
  const RevealList({super.key, required this.children, this.padding, this.onRefresh});
  @override
  State<RevealList> createState() => _RevealListState();
}

class _RevealListState extends State<RevealList> {
  final _since = DateTime.now();

  @override
  Widget build(BuildContext context) {
    Widget list = ListView.builder(
      padding: widget.padding,
      physics: widget.onRefresh == null
          ? null
          : const AlwaysScrollableScrollPhysics(parent: ClampingScrollPhysics()),
      itemCount: widget.children.length,
      itemBuilder: (_, i) => Reveal(index: i, child: widget.children[i]),
    );
    if (widget.onRefresh != null) {
      list = RefreshIndicator(
          color: AppColors.navy,
          backgroundColor: AppColors.surface,
          onRefresh: widget.onRefresh!,
          child: list);
    }
    return _RevealScope(since: _since, child: list);
  }
}

/// Shrinks a touch while held. Listens to raw pointers, so ink ripples and
/// tap / long-press / double-tap handlers inside keep working.
class Pressable extends StatefulWidget {
  final Widget child;
  final bool enabled;
  final double scale;
  const Pressable({super.key, required this.child, this.enabled = true, this.scale = 0.97});
  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;
  void _set(bool v) {
    if (_down != v && mounted) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _down && !Motion.reduced(context) ? widget.scale : 1,
        duration: _down ? const Duration(milliseconds: 90) : const Duration(milliseconds: 240),
        curve: _down ? Curves.easeOut : Curves.easeOutBack,
        child: widget.child,
      ),
    );
  }
}

/// Rolls a number up to its new value. Accepts "42", "87%", "12h" or "4.5";
/// anything that does not start with a number is shown as it is.
class CountUpText extends StatelessWidget {
  final String value;
  final TextStyle? style;
  final TextAlign? textAlign;
  const CountUpText(this.value, {super.key, this.style, this.textAlign});

  static final _re = RegExp(r'^(\d+)(\.\d+)?(\D*)$');

  @override
  Widget build(BuildContext context) {
    final m = _re.firstMatch(value);
    if (m == null || Motion.reduced(context)) {
      return Text(value, style: style, textAlign: textAlign);
    }
    final decimals = m[2] == null ? 0 : m[2]!.length - 1;
    final target = double.parse('${m[1]}${m[2] ?? ''}');
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: target),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOutCubic,
      builder: (_, v, _) => Text(
        '${decimals == 0 ? v.round() : v.toStringAsFixed(decimals)}${m[3]}',
        semanticsLabel: value,
        style: style,
        textAlign: textAlign,
      ),
    );
  }
}

/// Keeps every tab alive and fades the new one in with a slight rise. Tabs
/// are built on first visit, so launch only pays for the one on screen.
class FadeIndexedStack extends StatefulWidget {
  final int index;
  final List<Widget> children;
  const FadeIndexedStack({super.key, required this.index, required this.children});
  @override
  State<FadeIndexedStack> createState() => _FadeIndexedStackState();
}

class _FadeIndexedStackState extends State<FadeIndexedStack> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: Motion.medium, value: 1);
  late final Set<int> _built = {widget.index};

  @override
  void didUpdateWidget(FadeIndexedStack old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) {
      _built.add(widget.index);
      if (!Motion.reduced(context)) _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, child) {
          final t = Motion.ease.transform(_c.value);
          return Opacity(
            opacity: t,
            child: Transform.translate(offset: Offset(0, 14 * (1 - t)), child: child),
          );
        },
        child: IndexedStack(index: widget.index, children: [
          for (var i = 0; i < widget.children.length; i++)
            TickerMode(
              enabled: i == widget.index,
              child: _built.contains(i) ? widget.children[i] : const SizedBox.shrink(),
            ),
        ]),
      );
}

/// Result badge. Success draws a tick inside a filling disc and throws a ring
/// of confetti; failure shakes a cross.
class ResultBurst extends StatefulWidget {
  final bool ok;
  final double size;
  const ResultBurst({super.key, required this.ok, this.size = 92});
  @override
  State<ResultBurst> createState() => _ResultBurstState();
}

class _ResultBurstState extends State<ResultBurst> with SingleTickerProviderStateMixin {
  late final _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));

  @override
  void initState() {
    super.initState();
    widget.ok ? HapticFeedback.mediumImpact() : HapticFeedback.heavyImpact();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c.value == 0) Motion.reduced(context) ? _c.value = 1 : _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        label: widget.ok ? 'Success' : 'Failed',
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, _) {
            final shake =
                widget.ok ? 0.0 : math.sin(_c.value * math.pi * 6) * 9 * (1 - _c.value);
            return Transform.translate(
              offset: Offset(shake, 0),
              child: CustomPaint(
                  size: Size.square(widget.size), painter: _BurstPainter(_c.value, widget.ok)),
            );
          },
        ),
      );
}

class _BurstPainter extends CustomPainter {
  final double t;
  final bool ok;
  _BurstPainter(this.t, this.ok);

  static List<Color> get _confetti => [
    AppColors.brand,
    AppColors.live,
    Color(0xFFE0A100),
    AppColors.success,
    AppColors.lavenderInk,
  ];

  double _iv(double a, double b, [Curve c = Curves.easeOutCubic]) =>
      c.transform(((t - a) / (b - a)).clamp(0.0, 1.0));

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width * 0.34;
    final main = ok ? AppColors.success : AppColors.danger;

    if (ok) {
      final fly = _iv(0.22, 1);
      if (fly > 0 && fly < 1) {
        for (var i = 0; i < 14; i++) {
          final a = i / 14 * 2 * math.pi + (i.isEven ? 0.12 : -0.1);
          final reach = r * (i.isEven ? 1.95 : 1.55);
          final d = r + (reach - r) * fly;
          final p = c + Offset(math.cos(a) * d, math.sin(a) * d + 8 * fly * fly);
          final paint = Paint()
            ..color = _confetti[i % _confetti.length].withValues(alpha: 1 - fly);
          final s = (i % 3 + 2.4) * (1 - fly * 0.4);
          if (i % 3 == 0) {
            canvas.save();
            canvas.translate(p.dx, p.dy);
            canvas.rotate(a + fly * 4);
            canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: s * 2, height: s), paint);
            canvas.restore();
          } else {
            canvas.drawCircle(p, s, paint);
          }
        }
      }
    }

    final disc = _iv(0, 0.35, Curves.easeOutBack);
    canvas.drawCircle(
        c, r * 1.22 * disc, Paint()..color = ok ? AppColors.successTint : AppColors.dangerTint);
    canvas.drawCircle(c, r * disc, Paint()..color = main);

    final stroke = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.06
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final draw = _iv(0.25, 0.55);
    if (draw <= 0) return;
    final path = Path();
    if (ok) {
      path
        ..moveTo(c.dx - r * 0.42, c.dy + r * 0.04)
        ..lineTo(c.dx - r * 0.1, c.dy + r * 0.36)
        ..lineTo(c.dx + r * 0.46, c.dy - r * 0.3);
    } else {
      path
        ..moveTo(c.dx - r * 0.34, c.dy - r * 0.34)
        ..lineTo(c.dx + r * 0.34, c.dy + r * 0.34)
        ..moveTo(c.dx + r * 0.34, c.dy - r * 0.34)
        ..lineTo(c.dx - r * 0.34, c.dy + r * 0.34);
    }
    for (final m in path.computeMetrics()) {
      canvas.drawPath(m.extractPath(0, m.length * draw), stroke);
    }
  }

  @override
  bool shouldRepaint(_BurstPainter o) => o.t != t || o.ok != ok;
}

/// Radar rings behind an icon: "working on it" for location fixes.
class PulseRings extends StatefulWidget {
  final IconData icon;
  final Color color;
  final double size;
  PulseRings({super.key, required this.icon, Color? color, this.size = 120})
      : color = color ?? AppColors.brand;
  @override
  State<PulseRings> createState() => _PulseRingsState();
}

class _PulseRingsState extends State<PulseRings> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1900))
    ..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return SizedBox(
      width: s,
      height: s,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, child) => Stack(alignment: Alignment.center, children: [
          for (var i = 0; i < 3; i++)
            Builder(builder: (_) {
              final t = (_c.value + i / 3) % 1;
              return Container(
                width: s * (0.42 + 0.58 * t),
                height: s * (0.42 + 0.58 * t),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.color.withValues(alpha: 0.22 * (1 - t)),
                ),
              );
            }),
          child!,
        ]),
        child: Container(
          width: s * 0.46,
          height: s * 0.46,
          decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
          child: Icon(widget.icon, color: Colors.white, size: s * 0.22),
        ),
      ),
    );
  }
}

/// Gentle endless float, for decorative pieces.
class Floating extends StatefulWidget {
  final Widget child;
  final double distance;
  final int phase;
  const Floating({super.key, required this.child, this.distance = 7, this.phase = 0});
  @override
  State<Floating> createState() => _FloatingState();
}

class _FloatingState extends State<Floating> with SingleTickerProviderStateMixin {
  late final _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 4200))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Motion.reduced(context)
      ? widget.child
      : AnimatedBuilder(
          animation: _c,
          builder: (_, child) => Transform.translate(
            offset: Offset(
                0, math.sin((_c.value + widget.phase / 3) * 2 * math.pi) * widget.distance),
            child: child,
          ),
          child: widget.child,
        );
}
