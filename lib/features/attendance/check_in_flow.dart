import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../data/models.dart';
import '../../services/clock.dart';
import '../../services/location_service.dart';
import 'slip_screen.dart';

/// Check in to [e]: shows a "stamping" sheet while location is captured,
/// then a result sheet with the stored time and location.
Future<void> performCheckIn(BuildContext context, CampusEvent e, CheckMethod method, {String? token}) async {
  final store = context.read<AppStore>();
  final nav = Navigator.of(context);
  final at = Clock.now();
  final byCode = method == CheckMethod.qr || method == CheckMethod.code;
  final loc = await _locate(
    nav,
    e.isMeeting ? 'Marking you present' : 'Checking you in',
    without: byCode
        ? 'You can continue without it. Your check-in is saved, but flagged for the organiser to look at.'
        : 'You can continue without it, but the organiser will then have to verify you by hand.',
  );
  if (loc == null) return;
  final res = await _confirmed(store, store.checkIn(e, method, loc.stamp, locError: loc.error, token: token, at: at));
  nav.pop();
  if (!nav.mounted) return;
  await _showResult(nav.context, res, e, arriving: true);
}

/// [confirmFirst] is false when the user already confirmed by sliding.
Future<void> performCheckOut(BuildContext context, AttendanceRecord r, {bool confirmFirst = true}) async {
  final store = context.read<AppStore>();
  final e = store.eventById(r.eventId);
  if (e == null) {
    toast(context, 'This event was removed by the organiser', error: true);
    return;
  }
  if (confirmFirst) {
    final ok = await confirm(
      context,
      title: 'Leave ${e.title}?',
      message:
          'Your departure time and location will be stamped. You cannot check in again '
          'to this event afterwards.',
      confirmLabel: 'Leave now',
    );
    if (!ok || !context.mounted) return;
  }
  final nav = Navigator.of(context);
  final loc = await _locate(
    nav,
    'Stamping your departure',
    without: 'You can continue without it. Your record is then flagged for the organiser to look at.',
  );
  if (loc == null) return;
  final res = await _confirmed(store, store.checkOut(r, loc.stamp, locError: loc.error));
  nav.pop();
  if (!nav.mounted) return;
  await _showResult(nav.context, res, e, arriving: false);
}

/// Finds the location behind the "stamping" dialog, which stays open for the
/// caller to close. Without a location it asks first instead of quietly saving
/// a record that needs checking by hand. Null when the student backed out.
Future<LocationResult?> _locate(NavigatorState nav, String title, {required String without}) async {
  while (nav.mounted) {
    _showStamping(nav.context, title);
    final loc = await LocationService.capture();
    if (loc.error == null || !nav.mounted) return loc;
    nav.pop();
    final choice = await showDialog<_NoLocation>(
      context: nav.context,
      builder: (c) => AlertDialog(
        title: Text('No location yet'),
        content: Text('${loc.error}\n\n$without'),
        actionsOverflowButtonSpacing: 8,
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, _NoLocation.skip), child: Text('Continue without')),
          if (loc.openSettings != null) TextButton(onPressed: () => loc.openSettings!(), child: Text('Open settings')),
          FilledButton(onPressed: () => Navigator.pop(c, _NoLocation.retry), child: Text('Try again')),
        ],
      ),
    );
    if (!nav.mounted || choice == null) return null;
    if (choice == _NoLocation.skip) {
      _showStamping(nav.context, title);
      return loc;
    }
  }
  return null;
}

enum _NoLocation { retry, skip }

/// Attendance is only "done" once the server accepted it, so wait for the
/// answer instead of celebrating a change that is about to be refused.
Future<ActionResult> _confirmed(AppStore store, ActionResult res) async {
  if (!res.ok) return res;
  final refused = await store.confirmSaved();
  if (refused != null) {
    await store.refresh();
    return ActionResult(false, refused);
  }
  if (store.pendingWrites > 0) {
    return ActionResult(
      true,
      'Saved on this phone. You are offline, so it will be sent when you are back online. '
      'Do not sign out before then.',
      res.record,
    );
  }
  return res;
}

void _showStamping(BuildContext context, String title) {
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: Dialog(
        child: Padding(
          padding: EdgeInsets.fromLTRB(24, 28, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              PulseRings(icon: Icons.my_location_rounded),
              const SizedBox(height: 18),
              Text(title, style: AppText.heading),
              const SizedBox(height: 6),
              Text('Getting the time and your location fix…', style: AppText.small, textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    ),
  );
}

Future<void> _showResult(BuildContext context, ActionResult res, CampusEvent e, {required bool arriving}) {
  // Capture now: the widget that started this flow may unmount once the
  // record changes (e.g. the active-session card disappears after Leave).
  final nav = Navigator.of(context);
  final r = res.record;
  final stamp = arriving ? r?.checkInLoc : r?.checkOutLoc;
  final at = arriving ? r?.checkInAt : r?.checkOutAt;
  final flags = r?.flags ?? const <String>[];
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(child: ResultBurst(ok: res.ok, size: 132)),
            const SizedBox(height: 16),
            Text(
              res.ok
                  ? (arriving ? (e.isMeeting ? 'Marked present' : 'You\'re checked in') : 'You\'ve left')
                  : 'Couldn\'t complete that',
              style: AppText.title,
            ),
            const SizedBox(height: 6),
            Text(res.message, style: AppText.body),
            if (res.ok && r != null) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                decoration: BoxDecoration(color: AppColors.sunken, borderRadius: BorderRadius.circular(16)),
                child: Column(
                  children: [
                    InfoRow(icon: Icons.schedule_rounded, label: 'Time stamp', value: Fmt.full(at!)),
                    InfoRow(
                      icon: Icons.place_outlined,
                      label: 'Location stamp',
                      value: stamp?.known == true
                          ? '${Fmt.coord(stamp!.lat, stamp.lng)}  ±${stamp.accuracy?.round() ?? '?'} m'
                          : 'Not available',
                    ),
                    InfoRow(icon: Icons.meeting_room_outlined, label: 'Venue', value: e.venue),
                  ],
                ),
              ),
              if (flags.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: AppColors.warningTint, borderRadius: BorderRadius.circular(14)),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.info_outline_rounded, color: AppColors.warning, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Saved, but flagged for review: ${flags.join(' · ')}. '
                          'If this is wrong, talk to the organiser at the desk.',
                          style: AppText.small.copyWith(color: AppColors.warning),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
            const SizedBox(height: 20),
            Row(
              children: [
                if (res.ok && r != null && !arriving)
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        Navigator.pop(c);
                        nav.push(MaterialPageRoute(builder: (_) => SlipScreen(recordId: r.id)));
                      },
                      child: const Text('View slip'),
                    ),
                  ),
                if (res.ok && r != null && !arriving) const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Done')),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

/// Bottom sheet to type the 6-digit code shown under the organiser's QR.
Future<void> enterCodeSheet(BuildContext context, CampusEvent e) async {
  final ctl = TextEditingController();
  String? error;
  final code = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) {
        void submit() =>
            ctl.text.trim().length == 6 ? Navigator.pop(c, ctl.text) : setState(() => error = 'The code has 6 digits');
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(c).bottom + 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Enter session code', style: AppText.title),
              const SizedBox(height: 6),
              Text(
                'The 6-digit code under the QR on the organiser\'s screen. It changes every 20 seconds.',
                style: AppText.body,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: ctl,
                autofocus: true,
                keyboardType: TextInputType.number,
                maxLength: 6,
                textAlign: TextAlign.center,
                style: AppText.mono.copyWith(fontSize: 28, letterSpacing: 10),
                decoration: InputDecoration(counterText: '', hintText: '000000', errorText: error),
                onSubmitted: (_) => submit(),
              ),
              const SizedBox(height: 14),
              FilledButton(onPressed: submit, child: const Text('Check in')),
            ],
          ),
        );
      },
    ),
  );
  if (code == null || code.trim().length != 6 || !context.mounted) return;
  await performCheckIn(context, e, CheckMethod.code, token: code.trim());
}
