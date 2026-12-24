import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme_toggle.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../data/models.dart';
import '../events/attendees_screen.dart';
import '../events/event_detail_screen.dart';
import '../notifications/notifications_screen.dart';
import '../shell/home_shell.dart';
import '../societies/society_detail_screen.dart';
import '../society/guardian_key_card.dart';
import '../verify/verify_slip_screen.dart';

class FacultyHome extends StatelessWidget {
  const FacultyHome({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final u = store.currentUser!;
    final s = store.societyById(u.societyId);
    final now = DateTime.now();
    final events = s == null ? <CampusEvent>[] : store.eventsForSociety(s.id);
    final recs = store.attendance.where((r) => events.any((e) => e.id == r.eventId)).toList();
    final pending = recs.where((r) => r.toDecide(store.eventById(r.eventId))).length;
    final reviewed = recs.where((r) => r.status == AttendanceStatus.verified || r.status == AttendanceStatus.rejected).length;
    final verifiable = reviewed + pending;
    if (s == null) return _InstructorHome();
    final today = events.where((e) => e.isLive(now) || (e.isUpcoming(now) && e.startAt.difference(now).inDays < 7)).toList()
      ..sort((a, b) => a.startAt.compareTo(b.startAt));

    return SafeArea(
      bottom: false,
      child: RevealList(onRefresh: () => refreshAll(context), padding: EdgeInsets.only(bottom: kNavClearance), children: [
        Padding(
          padding: EdgeInsets.fromLTRB(20, 12, 16, 0),
          child: Row(children: [
            CircleIconButton(Icons.menu_rounded, tooltip: 'Menu', onTap: () => HomeShell.openDrawer(context)),
            SizedBox(width: 10),
            if (MediaQuery.sizeOf(context).width >= 420) ...[UserAvatar(u, size: 46), SizedBox(width: 12)],
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(u.name, style: AppText.heading, maxLines: 1, overflow: TextOverflow.ellipsis),
                Text('Focal person · ${s.shortName}', style: AppText.small, maxLines: 1, overflow: TextOverflow.ellipsis),
              ]),
            ),
            const ThemeToggleButton(),
            SizedBox(width: 8),
            CircleIconButton(Icons.notifications_none_rounded,
                badgeCount: store.unreadCount, onTap: () => push(context, NotificationsScreen())),
          ]),
        ),
        SizedBox(height: 26),
        Padding(
          padding: AppSpace.page,
          child: pending > 0
              ? Headline('$pending student${pending == 1 ? '' : 's'}\n', 'waiting on you')
              : Headline('All caught up.\n', 'Nothing to verify.'),
        ),
        SizedBox(height: 20),
        Padding(
          padding: AppSpace.page,
          child: AppCard(
            padding: EdgeInsets.fromLTRB(16, 20, 16, 16),
            child: Column(children: [
              ArcGauge(
                value: verifiable == 0 ? 1 : reviewed / verifiable,
                center: verifiable == 0 ? '—' : '${(reviewed / verifiable * 100).round()}%',
                caption: 'of marks and flags reviewed',
                size: 210,
                color: AppColors.sageInk,
              ),
              SizedBox(height: 14),
              FilledButton.icon(
                onPressed: () => HomeShell.goTo(context, 1),
                icon: const Icon(Icons.fact_check_outlined),
                label: Text(pending > 0 ? 'Review $pending pending' : 'Open verification queue'),
              ),
            ]),
          ),
        ),
        ...[
          SectionHeader('Your society'),
          Padding(
            padding: AppSpace.page,
            child: AppCard(
              onTap: () => push(context, SocietyDetailScreen(societyId: s.id)),
              child: Row(children: [
                SocietyAvatar(s, size: 48),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s.name, style: AppText.bodyStrong, maxLines: 2),
                    const SizedBox(height: 2),
                    Text('${Fmt.count(s.memberIds.length, 'member')} · ${Fmt.count(events.length, 'event')}', style: AppText.small),
                  ]),
                ),
                ArrowDot(color: AppColors.sunken),
              ]),
            ),
          ),
        ],
        SectionHeader('This week'),
        if (today.isEmpty)
          Padding(
            padding: AppSpace.page,
            child: AppCard(
              child: EmptyState(
                  icon: Icons.event_available_outlined,
                  title: 'No sessions this week',
                  message: 'Meetings created by your society appear here.'),
            ),
          ),
        for (final e in today)
          Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: EventTile(
              e,
              onTap: () => push(context,
                  e.isMeeting ? AttendeesScreen(eventId: e.id) : EventDetailScreen(eventId: e.id)),
            ),
          ),
      ]),
    );
  }
}

/// A faculty member who is not a society's focal person: they check students'
/// slips for class and may later take a post with a guardian key.
class _InstructorHome extends StatelessWidget {
  const _InstructorHome();

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final u = store.currentUser!;
    final now = DateTime.now();
    final campus = store.visibleEvents
        .where((e) => e.mode == AttendanceMode.checkInOut && (e.isLive(now) || e.isUpcoming(now)))
        .toList()
      ..sort((a, b) => a.startAt.compareTo(b.startAt));
    return SafeArea(
      bottom: false,
      child: RevealList(onRefresh: () => refreshAll(context), padding: EdgeInsets.only(bottom: kNavClearance), children: [
        Padding(
          padding: EdgeInsets.fromLTRB(20, 12, 16, 0),
          child: Row(children: [
            CircleIconButton(Icons.menu_rounded, tooltip: 'Menu', onTap: () => HomeShell.openDrawer(context)),
            SizedBox(width: 10),
            if (MediaQuery.sizeOf(context).width >= 420) ...[UserAvatar(u, size: 46), SizedBox(width: 12)],
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(u.name, style: AppText.heading, maxLines: 1, overflow: TextOverflow.ellipsis),
                Text('Instructor${u.department.isEmpty ? '' : ' · ${u.department}'}', style: AppText.small, maxLines: 1, overflow: TextOverflow.ellipsis),
              ]),
            ),
            const ThemeToggleButton(),
            SizedBox(width: 8),
            CircleIconButton(Icons.notifications_none_rounded,
                badgeCount: store.unreadCount, onTap: () => push(context, NotificationsScreen())),
          ]),
        ),
        SizedBox(height: 26),
        Padding(padding: AppSpace.page, child: Headline('Check a student\'s\n', 'attendance slip')),
        SizedBox(height: 16),
        Padding(
          padding: AppSpace.page,
          child: AppCard(
            color: AppColors.sage,
            onTap: () => push(context, VerifySlipScreen()),
            child: Row(children: [
              Icon(Icons.qr_code_scanner_rounded, color: AppColors.sageInk, size: 32),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Verify a slip', style: AppText.heading.copyWith(color: AppColors.sageInk)),
                  const SizedBox(height: 2),
                  Text('Scan or type the code a student shows you to excuse a class.',
                      style: AppText.small.copyWith(color: AppColors.sageInk)),
                ]),
              ),
              ArrowDot(),
            ]),
          ),
        ),
        const SizedBox(height: 10),
        Padding(
          padding: AppSpace.page,
          child: AppCard(
            onTap: () => showUseKeyDialog(context),
            child: Row(children: [
              Icon(Icons.key_rounded, color: AppColors.brand),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Focal person of a society?', style: AppText.bodyStrong),
                  Text('Enter the guardian key the admin gave you.', style: AppText.small),
                ]),
              ),
              ArrowDot(color: AppColors.sunken),
            ]),
          ),
        ),
        SectionHeader('On campus'),
        if (campus.isEmpty)
          Padding(
            padding: AppSpace.page,
            child: AppCard(
              child: EmptyState(
                  icon: Icons.event_available_outlined,
                  title: 'Nothing scheduled',
                  message: 'Seminars and workshops on campus appear here.'),
            ),
          ),
        for (final e in campus.take(6))
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: EventTile(e, onTap: () => push(context, EventDetailScreen(eventId: e.id))),
          ),
      ]),
    );
  }
}
