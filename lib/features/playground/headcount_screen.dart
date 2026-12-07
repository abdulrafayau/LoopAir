import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../data/models.dart';

/// Gate headcount clicker (the lab's Counter): organisers tally people at
/// the door and compare with the app's check-ins to spot proxies or people
/// who walked in without checking in.
class HeadcountScreen extends StatefulWidget {
  final String? eventId;
  const HeadcountScreen({super.key, this.eventId});
  @override
  State<HeadcountScreen> createState() => _HeadcountScreenState();
}

class _HeadcountScreenState extends State<HeadcountScreen> {
  int _count = 0;
  int _step = 1;

  void _change(int delta) {
    HapticFeedback.selectionClick();
    setState(() => _count = (_count + delta).clamp(0, 99999));
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final e = widget.eventId == null ? null : store.eventById(widget.eventId);
    final inApp = e == null ? null : store.recordsForEvent(e.id).where((r) => r.isOpen || e.isMeeting).length;
    final ringColor = _count == 0 ? AppColors.subtle : AppColors.brand;
    final gap = inApp == null ? null : _count - inApp;

    return Scaffold(
      appBar: AppBar(
        title: Text('Headcount', style: AppText.heading),
        actions: [
          TextButton(
            onPressed: _count == 0 ? null : () => setState(() => _count = 0),
            child: const Text('Reset'),
          ),
        ],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 12, 20, 32), children: [
        if (e != null) ...[
          Text(e.title, style: AppText.heading, textAlign: TextAlign.center),
          const SizedBox(height: 4),
          Text(e.venue, style: AppText.small, textAlign: TextAlign.center),
          const SizedBox(height: 18),
        ],
        Text('CURRENT COUNT', style: AppText.label, textAlign: TextAlign.center),
        const SizedBox(height: 14),
        Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            width: 220,
            height: 220,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: ringColor, width: 8),
              boxShadow: [
                if (_count > 0)
                  BoxShadow(color: AppColors.brand.withValues(alpha: 0.25), blurRadius: 30, spreadRadius: 2),
              ],
            ),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
              child: Text('$_count',
                  key: ValueKey(_count),
                  style: AppText.number.copyWith(fontSize: _count > 999 ? 56 : 76)),
            ),
          ),
        ),
        const SizedBox(height: 30),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          _RoundBtn(
              icon: Icons.remove_rounded,
              label: 'Decrement',
              color: AppColors.danger,
              onTap: _count == 0 ? null : () => _change(-_step)),
          const SizedBox(width: 48),
          _RoundBtn(
              icon: Icons.add_rounded, label: 'Increment', color: AppColors.success, onTap: () => _change(_step)),
        ]),
        const SizedBox(height: 28),
        Text('STEP', style: AppText.label, textAlign: TextAlign.center),
        const SizedBox(height: 8),
        Center(
          child: SizedBox(
            width: 240,
            child: SegmentedTabs<int>(
              segments: const {1: '1', 5: '5', 10: '10'},
              value: _step,
              onChanged: (v) => setState(() => _step = v),
            ),
          ),
        ),
        if (e != null && inApp != null) ...[
          const SizedBox(height: 28),
          AppCard(
            child: Column(children: [
              Row(children: [
                Expanded(child: Text('Counted at the door', style: AppText.body)),
                Text('$_count', style: AppText.bodyStrong),
              ]),
              const Divider(height: 22),
              Row(children: [
                Expanded(
                    child: Text(e.mode == AttendanceMode.checkInOut ? 'Inside per the app' : 'Marked in the app',
                        style: AppText.body)),
                Text('$inApp', style: AppText.bodyStrong),
              ]),
              const Divider(height: 22),
              Row(children: [
                Expanded(child: Text('Difference', style: AppText.bodyStrong)),
                Pill(
                  gap == 0 ? 'Matches' : (gap! > 0 ? '+$gap not checked in' : '${-gap} possible proxies'),
                  tone: gap == 0 ? Tone.success : Tone.warning,
                ),
              ]),
            ]),
          ),
        ],
        const SizedBox(height: 26),
        Text('Each tap updates the count instantly (setState). Use it at the door, then compare with the app.',
            style: AppText.small, textAlign: TextAlign.center),
      ]),
    );
  }
}

class _RoundBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;
  const _RoundBtn({required this.icon, required this.label, required this.color, this.onTap});
  @override
  Widget build(BuildContext context) => Column(children: [
        Material(
          color: onTap == null ? AppColors.lineStrong : color,
          shape: const CircleBorder(),
          elevation: onTap == null ? 0 : 4,
          shadowColor: color.withValues(alpha: 0.5),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(width: 76, height: 76, child: Icon(icon, color: Colors.white, size: 34)),
          ),
        ),
        const SizedBox(height: 8),
        Text(label, style: AppText.small),
      ]);
}
