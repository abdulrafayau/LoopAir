import 'package:flutter/material.dart';

import '../core/theme.dart';
import 'app_store.dart';
import 'models.dart';

class Achievement {
  final String title;
  final String hint;
  final IconData icon;
  final Color bg;
  final Color ink;
  final int have;
  final int need;
  const Achievement(this.title, this.hint, this.icon, this.bg, this.ink, this.have, this.need);

  bool get earned => have >= need;
  double get progress => (have / need).clamp(0.0, 1.0);
}

/// Monday of the week [d] falls in.
DateTime weekOf(DateTime d) => DateTime(d.year, d.month, d.day - (d.weekday - 1));

/// Weeks in a row with at least one session. The current week only counts
/// once attended, but does not break the streak while it is still running.
int weekStreak(Iterable<AttendanceRecord> records, DateTime now) {
  final weeks = {for (final r in records) weekOf(r.checkInAt)};
  var w = weekOf(now);
  if (!weeks.contains(w)) w = DateTime(w.year, w.month, w.day - 7);
  var n = 0;
  while (weeks.contains(w)) {
    n++;
    w = DateTime(w.year, w.month, w.day - 7);
  }
  return n;
}

/// Badges worked out from the attendance record, so nothing extra is stored
/// and a rejected record can never earn one.
List<Achievement> achievementsFor(AppStore store, AppUser u, {DateTime? now}) {
  final recs =
      store.recordsForUser(u.id).where((r) => r.status != AttendanceStatus.rejected).toList();
  final hours = store.activityHours(u.id).inHours;
  final societies = {for (final r in recs) store.eventById(r.eventId)?.societyId}..remove(null);
  final onTime = recs.where((r) {
    final e = store.eventById(r.eventId);
    return e != null && !r.checkInAt.isAfter(e.startAt.add(const Duration(minutes: 5)));
  }).length;
  final complete = recs.where((r) => r.checkOutAt != null && r.flags.isEmpty).length;
  final joined = store.societies.where((s) => s.memberIds.contains(u.id)).length;
  final reviews = store.feedback.where((f) => f.userId == u.id).length;
  final streak = weekStreak(recs, now ?? DateTime.now());

  return [
    Achievement('First step', 'Check in to your first event', Icons.flag_rounded, AppColors.sky,
        AppColors.skyInk, recs.length, 1),
    Achievement('Regular', 'Attend 5 sessions', Icons.local_fire_department_rounded,
        AppColors.blush, AppColors.blushInk, recs.length, 5),
    Achievement('Campus legend', 'Attend 20 sessions', Icons.workspace_premium_rounded,
        AppColors.butter, AppColors.butterInk, recs.length, 20),
    Achievement('Ten hours in', 'Collect 10 hours of activity', Icons.timelapse_rounded,
        AppColors.lavender, AppColors.lavenderInk, hours, 10),
    Achievement('On the dot', 'Arrive on time 5 times', Icons.alarm_on_rounded, AppColors.sage,
        AppColors.sageInk, onTime, 5),
    Achievement('Clean slip', 'Finish 3 sessions with no flags', Icons.verified_rounded,
        AppColors.sky, AppColors.skyInk, complete, 3),
    Achievement('Explorer', 'Attend events from 3 societies', Icons.explore_rounded,
        AppColors.butter, AppColors.butterInk, societies.length, 3),
    Achievement('Team player', 'Join 2 societies', Icons.groups_rounded, AppColors.sage,
        AppColors.sageInk, joined, 2),
    Achievement('Good critic', 'Rate 3 events you attended', Icons.star_rounded,
        AppColors.lavender, AppColors.lavenderInk, reviews, 3),
    Achievement('On a roll', 'Attend something 3 weeks in a row', Icons.bolt_rounded,
        AppColors.blush, AppColors.blushInk, streak, 3),
  ];
}
