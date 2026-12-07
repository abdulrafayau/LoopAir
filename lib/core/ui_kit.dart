import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

// ======================================================================
// UI elements taken from the MC Lab handout (iOS-style controls), styled
// with LoopAir's tokens so they sit naturally next to the existing UI.
// ======================================================================

// ------------------------------------------------------------ top banner
OverlayEntry? _bannerEntry;
Timer? _bannerTimer;

/// Floating pill that drops in from the top ("Added 1 × … to your bag").
void showTopBanner(BuildContext context, String message,
    {IconData icon = Icons.check_circle_rounded, Color color = AppColors.success}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  _bannerTimer?.cancel();
  _bannerEntry?.remove();
  final entry = OverlayEntry(
    builder: (c) => _TopBanner(message: message, icon: icon, color: color),
  );
  _bannerEntry = entry;
  overlay.insert(entry);
  _bannerTimer = Timer(const Duration(milliseconds: 2600), () {
    if (_bannerEntry == entry) {
      entry.remove();
      _bannerEntry = null;
    }
  });
}

class _TopBanner extends StatelessWidget {
  final String message;
  final IconData icon;
  final Color color;
  const _TopBanner({required this.message, required this.icon, required this.color});

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top + 8;
    return Positioned(
      top: top,
      left: 0,
      right: 0,
      child: IgnorePointer(
        child: Center(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeOutBack,
            builder: (_, v, child) => Opacity(
              opacity: v.clamp(0.0, 1.0),
              child: Transform.translate(offset: Offset(0, -24 * (1 - v)), child: child),
            ),
            child: Material(
              color: Colors.transparent,
              child: Container(
                constraints: const BoxConstraints(maxWidth: 420),
                margin: const EdgeInsets.symmetric(horizontal: 16),
                padding: const EdgeInsets.fromLTRB(12, 10, 18, 10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(100),
                  boxShadow: [
                    BoxShadow(
                        color: Colors.black.withValues(alpha: 0.12),
                        blurRadius: 24,
                        offset: const Offset(0, 8)),
                  ],
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(icon, color: color, size: 24),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(message,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.bodyStrong.copyWith(fontSize: 14)),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ carousel
class PromoSlide {
  final String eyebrow;
  final String title;
  final String subtitle;
  final Color color;
  final Color? fg;
  final VoidCallback? onTap;
  const PromoSlide(
      {required this.eyebrow,
      required this.title,
      required this.subtitle,
      required this.color,
      this.fg,
      this.onTap});
}

/// Auto-advancing banner carousel with page dots.
class PromoCarousel extends StatefulWidget {
  final List<PromoSlide> slides;
  final double height;
  const PromoCarousel({super.key, required this.slides, this.height = 150});
  @override
  State<PromoCarousel> createState() => _PromoCarouselState();
}

class _PromoCarouselState extends State<PromoCarousel> {
  final _pc = PageController(viewportFraction: 0.9);
  int _page = 0;
  Timer? _auto;

  @override
  void initState() {
    super.initState();
    _auto = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted || !_pc.hasClients || widget.slides.length < 2) return;
      final next = (_page + 1) % widget.slides.length;
      _pc.animateToPage(next, duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic);
    });
  }

  @override
  void dispose() {
    _auto?.cancel();
    _pc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final slides = widget.slides;
    if (slides.isEmpty) return const SizedBox.shrink();
    return Column(children: [
      SizedBox(
        height: widget.height,
        child: PageView.builder(
          controller: _pc,
          itemCount: slides.length,
          onPageChanged: (i) => setState(() => _page = i),
          itemBuilder: (_, i) {
            final s = slides[i];
            final fg = s.fg ?? Colors.white;
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5),
              child: Material(
                color: s.color,
                borderRadius: BorderRadius.circular(24),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: s.onTap,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 14, 18),
                    child: Row(children: [
                      Expanded(
                        child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(s.eyebrow.toUpperCase(),
                                  style: AppText.label
                                      .copyWith(color: fg.withValues(alpha: 0.75), fontSize: 10.5)),
                              const SizedBox(height: 6),
                              Text(s.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppText.title.copyWith(color: fg, fontSize: 21)),
                              const SizedBox(height: 4),
                              Text(s.subtitle,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppText.small.copyWith(color: fg.withValues(alpha: 0.85))),
                            ]),
                      ),
                      if (s.onTap != null) Icon(Icons.chevron_right_rounded, color: fg, size: 26),
                    ]),
                  ),
                ),
              ),
            );
          },
        ),
      ),
      const SizedBox(height: 10),
      PageDots(count: slides.length, index: _page),
    ]);
  }
}

class PageDots extends StatelessWidget {
  final int count;
  final int index;
  final Color color;
  const PageDots({super.key, required this.count, required this.index, this.color = AppColors.ink});
  @override
  Widget build(BuildContext context) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (var i = 0; i < count; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            margin: const EdgeInsets.symmetric(horizontal: 3),
            width: i == index ? 20 : 6,
            height: 6,
            decoration: BoxDecoration(
              color: i == index ? color : AppColors.lineStrong,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
      ]);
}

// ------------------------------------------------------------ segmented
/// iOS-style segmented control (A–Z | Lowest | Highest).
class SegmentedTabs<T extends Object> extends StatelessWidget {
  final Map<T, String> segments;
  final T value;
  final ValueChanged<T> onChanged;
  const SegmentedTabs({super.key, required this.segments, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: CupertinoSlidingSegmentedControl<T>(
        groupValue: value,
        backgroundColor: AppColors.sunken,
        thumbColor: Colors.white,
        padding: const EdgeInsets.all(3),
        children: {
          for (final e in segments.entries)
            e.key: Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Text(e.value,
                  style: AppText.small.copyWith(
                      color: AppColors.ink,
                      fontWeight: e.key == value ? FontWeight.w700 : FontWeight.w500)),
            ),
        },
        onValueChanged: (v) {
          if (v != null) onChanged(v);
        },
      ),
    );
  }
}

// ------------------------------------------------------------ switch row
class SwitchRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final bool value;
  final ValueChanged<bool> onChanged;
  const SwitchRow(
      {super.key, required this.icon, required this.title, required this.value, required this.onChanged});
  @override
  Widget build(BuildContext context) => Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 10, 6),
          child: Row(children: [
            Icon(icon, color: AppColors.brand, size: 22),
            const SizedBox(width: 12),
            Expanded(child: Text(title, style: AppText.bodyStrong)),
            CupertinoSwitch(
                value: value, activeTrackColor: AppColors.success, onChanged: onChanged),
          ]),
        ),
      );
}

// ------------------------------------------------------------ stepper
/// − 1 + quantity stepper.
class QuantityStepper extends StatelessWidget {
  final int value;
  final int min;
  final int max;
  final int step;
  final ValueChanged<int> onChanged;
  final String Function(int)? format;
  const QuantityStepper(
      {super.key,
      required this.value,
      required this.onChanged,
      this.min = 0,
      this.max = 9999,
      this.step = 1,
      this.format});

  @override
  Widget build(BuildContext context) {
    Widget btn(IconData i, bool enabled, int delta) => IconButton(
          visualDensity: VisualDensity.compact,
          onPressed: enabled
              ? () {
                  HapticFeedback.selectionClick();
                  onChanged((value + delta).clamp(min, max));
                }
              : null,
          icon: Icon(i, size: 20, color: enabled ? AppColors.brand : AppColors.subtle),
        );
    return Container(
      decoration: BoxDecoration(color: AppColors.sunken, borderRadius: BorderRadius.circular(12)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        btn(Icons.remove_rounded, value > min, -step),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
          child: SizedBox(
            key: ValueKey(value),
            width: 52,
            child: Text(format?.call(value) ?? '$value',
                textAlign: TextAlign.center, style: AppText.bodyStrong.copyWith(fontSize: 16)),
          ),
        ),
        btn(Icons.add_rounded, value < max, step),
      ]),
    );
  }
}

// ------------------------------------------------------------ action sheet
class SheetAction {
  final String label;
  final VoidCallback onPressed;
  final bool destructive;
  const SheetAction(this.label, this.onPressed, {this.destructive = false});
}

/// Cupertino action sheet (View details / Add to bag / Delete … / Cancel).
Future<void> showActionSheet(BuildContext context,
    {required String title, String? message, required List<SheetAction> actions}) {
  HapticFeedback.mediumImpact();
  return showCupertinoModalPopup<void>(
    context: context,
    builder: (c) => CupertinoActionSheet(
      title: Text(title),
      message: message == null ? null : Text(message),
      actions: [
        for (final a in actions)
          CupertinoActionSheetAction(
            isDestructiveAction: a.destructive,
            onPressed: () {
              Navigator.pop(c);
              a.onPressed();
            },
            child: Text(a.label),
          ),
      ],
      cancelButton: CupertinoActionSheetAction(
        isDefaultAction: true,
        onPressed: () => Navigator.pop(c),
        child: const Text('Cancel'),
      ),
    ),
  );
}

/// Cupertino alert used before a destructive swipe ("Delete Aura Speaker?").
Future<bool> confirmDelete(BuildContext context, {required String title, required String message}) async {
  final r = await showCupertinoDialog<bool>(
    context: context,
    builder: (c) => CupertinoAlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        CupertinoDialogAction(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        CupertinoDialogAction(
            isDestructiveAction: true, onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
      ],
    ),
  );
  return r ?? false;
}

// ------------------------------------------------------------ swipe to delete
/// Swipe left to reveal a red "Delete" background, then confirm.
class SwipeToDelete extends StatelessWidget {
  final Key itemKey;
  final Widget child;
  final String confirmTitle;
  final String confirmMessage;
  final VoidCallback onDeleted;
  final String label;
  final BorderRadius radius;
  const SwipeToDelete({
    super.key,
    required this.itemKey,
    required this.child,
    required this.confirmTitle,
    required this.confirmMessage,
    required this.onDeleted,
    this.label = 'Delete',
    this.radius = const BorderRadius.all(Radius.circular(AppRadius.md)),
  });

  @override
  Widget build(BuildContext context) {
    return Dismissible(
      key: itemKey,
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) => confirmDelete(context, title: confirmTitle, message: confirmMessage),
      onDismissed: (_) => onDeleted(),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 22),
        decoration: BoxDecoration(color: AppColors.danger, borderRadius: radius),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.delete_outline_rounded, color: Colors.white),
          const SizedBox(width: 6),
          Text(label, style: AppText.bodyStrong.copyWith(color: Colors.white)),
        ]),
      ),
      child: child,
    );
  }
}

// ------------------------------------------------------------ slide to confirm
/// "slide to unlock" knob. Calls [onConfirmed] when dragged to the end.
class SlideToConfirm extends StatefulWidget {
  final String label;
  final VoidCallback onConfirmed;
  final Color knobColor;
  final Color trackColor;
  final Color labelColor;
  final double height;
  const SlideToConfirm({
    super.key,
    required this.label,
    required this.onConfirmed,
    this.knobColor = AppColors.success,
    this.trackColor = AppColors.sunken,
    this.labelColor = AppColors.muted,
    this.height = 58,
  });
  @override
  State<SlideToConfirm> createState() => _SlideToConfirmState();
}

class _SlideToConfirmState extends State<SlideToConfirm> {
  double _dx = 0;
  bool _done = false;

  @override
  Widget build(BuildContext context) {
    final h = widget.height;
    return LayoutBuilder(builder: (context, c) {
      final maxDx = c.maxWidth - h;
      final t = maxDx <= 0 ? 0.0 : (_dx / maxDx).clamp(0.0, 1.0);
      return Container(
        height: h,
        decoration: BoxDecoration(
          color: Color.lerp(widget.trackColor, widget.knobColor.withValues(alpha: 0.3), t),
          borderRadius: BorderRadius.circular(h),
        ),
        child: Stack(children: [
          Center(
            child: Opacity(
              opacity: 1 - t,
              child: Text('${widget.label}  ›',
                  style: AppText.bodyStrong.copyWith(color: widget.labelColor, fontSize: 15)),
            ),
          ),
          AnimatedPositioned(
            duration: _dragging ? Duration.zero : const Duration(milliseconds: 250),
            curve: Curves.easeOutCubic,
            left: _dx,
            top: 0,
            bottom: 0,
            child: GestureDetector(
              onHorizontalDragStart: (_) => setState(() => _dragging = true),
              onHorizontalDragUpdate: (d) {
                if (_done) return;
                setState(() => _dx = (_dx + d.delta.dx).clamp(0.0, maxDx));
              },
              onHorizontalDragEnd: (_) {
                setState(() => _dragging = false);
                if (_done) return;
                if (_dx >= maxDx * 0.9) {
                  HapticFeedback.heavyImpact();
                  setState(() {
                    _dx = maxDx;
                    _done = true;
                  });
                  widget.onConfirmed();
                  Future.delayed(const Duration(milliseconds: 900), () {
                    if (mounted) {
                      setState(() {
                        _dx = 0;
                        _done = false;
                      });
                    }
                  });
                } else {
                  setState(() => _dx = 0);
                }
              },
              child: Container(
                width: h,
                height: h,
                padding: const EdgeInsets.all(5),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: widget.knobColor,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                          color: widget.knobColor.withValues(alpha: 0.35),
                          blurRadius: 10,
                          offset: const Offset(0, 3)),
                    ],
                  ),
                  child: Icon(_done ? Icons.check_rounded : Icons.keyboard_double_arrow_right_rounded,
                      color: Colors.white),
                ),
              ),
            ),
          ),
        ]),
      );
    });
  }

  bool _dragging = false;
}

// ------------------------------------------------------------ vertical slider
/// Control-Center style vertical slider (drag up/down). Value is 0..1.
class VerticalDragSlider extends StatelessWidget {
  final double value;
  final ValueChanged<double> onChanged;
  final VoidCallback? onChangeEnd;
  final double width;
  final double height;
  final Color fill;
  final IconData icon;
  const VerticalDragSlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.onChangeEnd,
    this.width = 92,
    this.height = 200,
    this.fill = Colors.white,
    this.icon = Icons.wb_sunny_rounded,
  });

  @override
  Widget build(BuildContext context) {
    void update(double localY) => onChanged((1 - localY / height).clamp(0.0, 1.0));
    return GestureDetector(
      onVerticalDragStart: (d) => update(d.localPosition.dy),
      onVerticalDragUpdate: (d) => update(d.localPosition.dy),
      onVerticalDragEnd: (_) => onChangeEnd?.call(),
      onTapDown: (d) => update(d.localPosition.dy),
      onTapUp: (_) => onChangeEnd?.call(),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(26),
        child: Container(
          width: width,
          height: height,
          color: AppColors.lineStrong,
          child: Stack(alignment: Alignment.bottomCenter, children: [
            Container(height: height * value, width: width, color: fill),
            Positioned(
              bottom: 16,
              child: Icon(icon, color: Color.lerp(AppColors.subtle, const Color(0xFFF2A900), value), size: 28),
            ),
          ]),
        ),
      ),
    );
  }
}
