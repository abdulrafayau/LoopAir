import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';

/// Gestures & animation lab: every GestureDetector callback and the
/// implicit animation widgets, each with live feedback and an event log.
class GesturesScreen extends StatefulWidget {
  const GesturesScreen({super.key});
  @override
  State<GesturesScreen> createState() => _GesturesScreenState();
}

enum _G { tap, doubleTap, longPress, hDrag, vDrag }

class _GesturesScreenState extends State<GesturesScreen> {
  final _done = <_G>{};
  final _log = <(DateTime, String)>[];

  // pad
  String _padText = 'Tap, double-tap or long-press';
  Color _padColor = AppColors.brand;
  IconData _padIcon = Icons.touch_app_rounded;
  bool _heart = false;

  // drags
  String _swipeText = 'Waiting for a swipe…';
  double _brightness = 0.5;

  // animated widgets
  bool _shape = false;
  bool _visible = true;
  bool _playing = false;

  static const _meta = {
    _G.tap: ('onTap', 'Tap the pad', Icons.touch_app_outlined),
    _G.doubleTap: ('onDoubleTap', 'Double-tap the pad', Icons.favorite_rounded),
    _G.longPress: ('onLongPress', 'Press and hold the pad', Icons.timer_outlined),
    _G.hDrag: ('onHorizontalDrag', 'Slide the knob to the right', Icons.swap_horiz_rounded),
    _G.vDrag: ('onVerticalDrag', 'Drag the brightness slider', Icons.swap_vert_rounded),
  };

  void _hit(_G g, String msg) {
    setState(() {
      _done.add(g);
      _log.insert(0, (DateTime.now(), '${_meta[g]!.$1} — $msg'));
      if (_log.length > 20) _log.removeLast();
    });
  }

  void _reset() => setState(() {
        _done.clear();
        _log.clear();
        _padText = 'Tap, double-tap or long-press';
        _padColor = AppColors.brand;
        _padIcon = Icons.touch_app_rounded;
        _swipeText = 'Waiting for a swipe…';
        _brightness = 0.5;
        _shape = false;
        _visible = true;
        _playing = false;
      });

  @override
  Widget build(BuildContext context) {
    final n = _done.length;
    return Scaffold(
      appBar: AppBar(
        title: Text('Gestures & Animation', style: AppText.heading),
        actions: [TextButton(onPressed: _reset, child: const Text('Reset'))],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 40), children: [
        // ---- checklist
        Row(children: [
          Expanded(child: Text('$n of 5 gestures detected', style: AppText.heading)),
          SizedBox(
            width: 90,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: n / 5),
                duration: const Duration(milliseconds: 400),
                builder: (_, v, _) => LinearProgressIndicator(
                  value: v,
                  minHeight: 5,
                  backgroundColor: AppColors.sunken,
                  color: n == 5 ? AppColors.success : AppColors.brand,
                ),
              ),
            ),
          ),
        ]),
        const SizedBox(height: 10),
        GroupCard(children: [
          for (final g in _G.values)
            ListRow(
              leading: Icon(_meta[g]!.$3, color: AppColors.brand),
              title: _meta[g]!.$1,
              subtitle: _meta[g]!.$2,
              trailing: AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                child: _done.contains(g)
                    ? const Icon(Icons.check_circle_rounded, key: ValueKey(1), color: AppColors.success)
                    : const Icon(Icons.radio_button_unchecked, key: ValueKey(0), color: AppColors.lineStrong),
              ),
            ),
        ]),

        // ---- tap / double tap / long press
        const _H('Tap · Double-tap · Long-press'),
        GestureDetector(
          onTap: () {
            setState(() {
              _padText = 'Tapped!';
              _padColor = AppColors.brand;
              _padIcon = Icons.touch_app_rounded;
            });
            _hit(_G.tap, 'pad tapped');
          },
          onDoubleTap: () {
            setState(() {
              _padText = 'Double-tapped — favourite!';
              _padColor = const Color(0xFFFF2D55);
              _padIcon = Icons.favorite_rounded;
              _heart = true;
            });
            Future.delayed(const Duration(milliseconds: 700), () {
              if (mounted) setState(() => _heart = false);
            });
            _hit(_G.doubleTap, 'favourite toggled');
          },
          onLongPress: () {
            setState(() {
              _padText = 'Long-pressed';
              _padColor = const Color(0xFFFF9500);
              _padIcon = Icons.back_hand_rounded;
            });
            _hit(_G.longPress, 'options shown');
            showActionSheet(context,
                title: 'Long press detected',
                message: 'This is the extra option menu.',
                actions: [
                  SheetAction('Share', () => toast(context, 'Share tapped', icon: Icons.ios_share_rounded)),
                  SheetAction('Copy', () => toast(context, 'Copied', icon: Icons.copy_rounded)),
                ]);
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            height: 150,
            decoration: BoxDecoration(
              color: _padColor,
              borderRadius: BorderRadius.circular(24),
              boxShadow: [BoxShadow(color: _padColor.withValues(alpha: 0.35), blurRadius: 18, offset: const Offset(0, 8))],
            ),
            child: Stack(alignment: Alignment.center, children: [
              Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(_padIcon, color: Colors.white, size: 34),
                const SizedBox(height: 10),
                Text(_padText, style: AppText.bodyStrong.copyWith(color: Colors.white, fontSize: 16)),
              ]),
              AnimatedScale(
                scale: _heart ? 1 : 0,
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOutBack,
                child: const Icon(Icons.favorite_rounded, color: Colors.white, size: 96),
              ),
            ]),
          ),
        ),

        // ---- horizontal drag
        const _H('Horizontal drag'),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SlideToConfirm(
              label: 'slide to unlock',
              onConfirmed: () {
                setState(() => _swipeText = 'Unlocked! Swiped all the way right.');
                _hit(_G.hDrag, 'slid to unlock');
                toast(context, 'Unlocked with a swipe', icon: Icons.lock_open_rounded);
              },
            ),
            const SizedBox(height: 10),
            Text(_swipeText, style: AppText.small),
          ]),
        ),

        // ---- vertical drag
        const _H('Vertical drag'),
        AppCard(
          child: Row(children: [
            VerticalDragSlider(
              value: _brightness,
              height: 180,
              onChanged: (v) => setState(() => _brightness = v),
              onChangeEnd: () => _hit(_G.vDrag, 'brightness set to ${(_brightness * 100).round()}%'),
            ),
            const SizedBox(width: 20),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Brightness', style: AppText.small),
                Text('${(_brightness * 100).round()}%', style: AppText.number.copyWith(fontSize: 36)),
                const SizedBox(height: 10),
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color.lerp(AppColors.sunken, const Color(0xFFFFD43B), _brightness),
                    boxShadow: [
                      BoxShadow(
                          color: const Color(0xFFFFD43B).withValues(alpha: _brightness * 0.8),
                          blurRadius: 30 * _brightness,
                          spreadRadius: 6 * _brightness),
                    ],
                  ),
                  child: Icon(Icons.lightbulb_rounded,
                      color: Color.lerp(AppColors.subtle, const Color(0xFFB07A00), _brightness)),
                ),
                const SizedBox(height: 10),
                Text('Drag up or down on the slider, like Control Center.', style: AppText.small),
              ]),
            ),
          ]),
        ),

        // ---- animated widgets
        const _H('Animated widgets'),
        AppCard(
          child: Column(children: [
            Row(children: [
              Expanded(child: Text('AnimatedContainer', style: AppText.bodyStrong)),
              Text('Tap the shape', style: AppText.small),
            ]),
            const SizedBox(height: 16),
            GestureDetector(
              onTap: () => setState(() => _shape = !_shape),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 450),
                curve: Curves.easeInOutBack,
                width: _shape ? 130 : 92,
                height: _shape ? 130 : 92,
                decoration: BoxDecoration(
                  color: _shape ? const Color(0xFFFF2D55) : AppColors.brand,
                  borderRadius: BorderRadius.circular(_shape ? 65 : 20),
                ),
                child: const Icon(Icons.touch_app_rounded, color: Colors.white, size: 30),
              ),
            ),
            const SizedBox(height: 6),
          ]),
        ),
        const SizedBox(height: 12),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('AnimatedOpacity', style: AppText.bodyStrong)),
              CupertinoSwitch(
                  value: _visible,
                  activeTrackColor: AppColors.success,
                  onChanged: (v) => setState(() => _visible = v)),
            ]),
            const SizedBox(height: 8),
            AnimatedOpacity(
              opacity: _visible ? 1 : 0,
              duration: const Duration(milliseconds: 500),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: AppColors.brandTint, borderRadius: BorderRadius.circular(14)),
                child: Text('Welcome to LoopAir! Flip the switch to fade me.', style: AppText.body),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        AppCard(
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('AnimatedSwitcher', style: AppText.bodyStrong),
                const SizedBox(height: 2),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: Text(_playing ? 'Now playing…' : 'Paused', key: ValueKey(_playing), style: AppText.small),
                ),
              ]),
            ),
            Material(
              color: AppColors.brand,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => setState(() => _playing = !_playing),
                child: SizedBox(
                  width: 56,
                  height: 56,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    transitionBuilder: (c, a) => RotationTransition(turns: a, child: ScaleTransition(scale: a, child: c)),
                    child: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                        key: ValueKey(_playing), color: Colors.white, size: 30),
                  ),
                ),
              ),
            ),
          ]),
        ),

        // ---- log
        const _H('Event log'),
        AppCard(
          child: _log.isEmpty
              ? Text('Gestures you perform will be listed here.', style: AppText.small)
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (final (t, m) in _log)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Text('${DateFormat.Hm().format(t)}   $m', style: AppText.small),
                    ),
                ]),
        ),
      ]),
    );
  }
}

class _H extends StatelessWidget {
  final String text;
  const _H(this.text);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 26, bottom: 12),
        child: Text(text, style: AppText.title.copyWith(fontSize: 20)),
      );
}
