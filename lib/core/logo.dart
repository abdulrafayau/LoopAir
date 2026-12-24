import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:flutter/material.dart';

import 'motion.dart';

/// The LoopAir logo, drawn as strokes so it stays sharp at every size and each
/// letter can move by itself. Coordinates are those of the original artwork.
class LogoArt {
  LogoArt._();
  static const navy = Color(0xFF02224E);
  static const blue = Color(0xFF0070E7);

  /// The wordmark without its margins, and the "oo" on its own.
  static const bounds = Rect.fromLTRB(199, 165, 1803, 531);
  static const loopBounds = Rect.fromLTRB(430, 223, 978, 460);

  static const dot = Offset(1567, 200);
  static const dotRadius = 34.0;

  static final Path l = Path()
    ..moveTo(236, 219)
    ..lineTo(236, 372)
    ..quadraticBezierTo(236, 423, 287, 423)
    ..lineTo(397, 423);

  /// Starts at the far left, runs along the bottom, up through the middle and
  /// round the right side, then back underneath.
  static final Path loop = Path()
    ..moveTo(463, 342)
    ..cubicTo(463, 390, 507, 429, 561, 429)
    ..cubicTo(616, 429, 650, 388, 703, 342)
    ..cubicTo(756, 296, 790, 255, 845, 255)
    ..cubicTo(901, 255, 945, 294, 945, 342)
    ..cubicTo(945, 390, 901, 429, 845, 429)
    ..cubicTo(790, 429, 756, 388, 703, 342)
    ..cubicTo(650, 296, 616, 255, 561, 255)
    ..cubicTo(507, 255, 463, 294, 463, 342);

  static final PathMetric loopMetric = loop.computeMetrics().first;
  static final PathMetric lMetric = l.computeMetrics().first;

  /// Where the two bands cross: the rising one lies on top.
  static final Path _over = loopMetric.extractPath(loopMetric.length * 0.175, loopMetric.length * 0.325);

  // a little longer, so no seam shows where it joins
  static final Path _overWide = loopMetric.extractPath(loopMetric.length * 0.16, loopMetric.length * 0.34);

  static Paint _pen(Color c, double w, [StrokeCap cap = StrokeCap.round]) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = cap
    ..strokeJoin = StrokeJoin.round;

  static void drawL(Canvas c, Color col, [double t = 1]) {
    if (t <= 0) return;
    c.drawPath(t >= 1 ? l : lMetric.extractPath(0, lMetric.length * t), _pen(col, 70));
  }

  /// [t] is how much of the loop is drawn.
  static void drawLoop(Canvas c, Color col, [double t = 1]) {
    if (t <= 0) return;
    c.saveLayer(loopBounds.inflate(30), Paint());
    c.drawPath(t >= 1 ? loop : loopMetric.extractPath(0, loopMetric.length * t), _pen(col, 63));
    if (t > 0.7) {
      c.drawPath(_over, _pen(col, 90, StrokeCap.butt)..blendMode = BlendMode.clear);
      c.drawPath(_overWide, _pen(col, 63, StrokeCap.butt));
    }
    c.restore();
  }

  static void drawP(Canvas c, Color col) {
    c.drawOval(Rect.fromCenter(center: const Offset(1117, 342), width: 187, height: 176), _pen(col, 64));
    c.drawLine(const Offset(1023, 345), const Offset(1023, 497), _pen(col, 66));
  }

  static void drawA(Canvas c, Color col) {
    c.drawPath(
      Path()
        ..moveTo(1280, 429)
        ..lineTo(1369, 225)
        ..moveTo(1483, 429)
        ..lineTo(1395, 225),
      _pen(col, 70),
    );
    c.drawCircle(const Offset(1382, 231), 49, Paint()..color = col);
    c.drawLine(const Offset(1318, 374), const Offset(1446, 374), _pen(col, 62, StrokeCap.butt));
  }

  static void drawI(Canvas c, Color col) =>
      c.drawLine(const Offset(1567.5, 287), const Offset(1567.5, 430), _pen(col, 67));

  static void drawDot(Canvas c, Color col) => c.drawCircle(dot, dotRadius, Paint()..color = col);

  static void drawR(Canvas c, Color col) {
    c.drawPath(
      Path()
        ..moveTo(1666, 430)
        ..lineTo(1666, 287)
        ..moveTo(1666, 350)
        ..cubicTo(1672, 306, 1708, 280, 1752, 278)
        ..lineTo(1770, 278),
      _pen(col, 67),
    );
  }
}

/// The full wordmark. Pass [dark] on navy surfaces.
class LoopAirLogo extends StatelessWidget {
  final double width;
  final bool dark;
  const LoopAirLogo({super.key, this.width = 150, this.dark = false});

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'LoopAir',
    image: true,
    child: CustomPaint(
      size: Size(width, width * LogoArt.bounds.height / LogoArt.bounds.width),
      painter: _WordmarkPainter(dark),
    ),
  );
}

class _WordmarkPainter extends CustomPainter {
  final bool dark;
  const _WordmarkPainter(this.dark);

  @override
  void paint(Canvas canvas, Size size) {
    final a = dark ? Colors.white : LogoArt.navy;
    final b = dark ? const Color(0xFF5AAEFF) : LogoArt.blue;
    canvas
      ..scale(size.width / LogoArt.bounds.width)
      ..translate(-LogoArt.bounds.left, -LogoArt.bounds.top);
    LogoArt.drawL(canvas, a);
    LogoArt.drawLoop(canvas, b);
    LogoArt.drawP(canvas, a);
    LogoArt.drawA(canvas, b);
    LogoArt.drawI(canvas, a);
    LogoArt.drawDot(canvas, a);
    LogoArt.drawR(canvas, a);
  }

  @override
  bool shouldRepaint(_WordmarkPainter old) => old.dark != dark;
}

/// The "oo" alone, used where the whole name does not fit.
class LoopMark extends StatelessWidget {
  final double width;
  final Color color;
  const LoopMark({super.key, this.width = 40, this.color = LogoArt.blue});
  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(width, width * LogoArt.loopBounds.height / LogoArt.loopBounds.width),
    painter: LoopMarkPainter(color),
  );
}

class LoopMarkPainter extends CustomPainter {
  final Color color;
  const LoopMarkPainter(this.color);
  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..scale(size.width / LogoArt.loopBounds.width)
      ..translate(-LogoArt.loopBounds.left, -LogoArt.loopBounds.top);
    LogoArt.drawLoop(canvas, color);
  }

  @override
  bool shouldRepaint(LoopMarkPainter old) => old.color != color;
}

/// A bead that keeps running round the infinity loop.
class LoopSpinner extends StatefulWidget {
  final double width;
  final Color track, bead;
  final double stroke;
  final Duration period;
  const LoopSpinner({
    super.key,
    this.width = 56,
    this.track = const Color(0x330070E7),
    this.bead = LogoArt.blue,
    this.stroke = 46,
    this.period = const Duration(milliseconds: 1900),
  });
  @override
  State<LoopSpinner> createState() => _LoopSpinnerState();
}

class _LoopSpinnerState extends State<LoopSpinner> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: widget.period);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    Motion.reduced(context) ? _c.stop() : _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size(widget.width, widget.width * LogoArt.loopBounds.height / LogoArt.loopBounds.width),
      painter: _SpinnerPainter(_c, widget.track, widget.bead, widget.stroke),
    ),
  );
}

class _SpinnerPainter extends CustomPainter {
  final Animation<double> t;
  final Color track, bead;
  final double stroke;
  _SpinnerPainter(this.t, this.track, this.bead, this.stroke) : super(repaint: t);

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..scale(size.width / LogoArt.loopBounds.width)
      ..translate(-LogoArt.loopBounds.left, -LogoArt.loopBounds.top);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = track;
    canvas.drawPath(LogoArt.loop, pen);
    final m = LogoArt.loopMetric, len = m.length;
    // Layers that all end at the bead: together they fade out behind it
    // without visible joints.
    const n = 12;
    pen.color = bead.withValues(alpha: 1 - math.pow(1 - bead.a * 0.97, 1 / n).toDouble());
    for (var i = 1; i <= n; i++) {
      final to = t.value * len, from = to - i * 0.022 * len;
      final tail = m.extractPath(math.max(from, 0), to);
      if (from < 0) tail.addPath(m.extractPath(len + from, len), Offset.zero);
      canvas.drawPath(tail, pen);
    }
  }

  @override
  bool shouldRepaint(_SpinnerPainter old) => old.track != track || old.bead != bead;
}
