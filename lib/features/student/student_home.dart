import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme_toggle.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/achievements.dart';
import '../../data/app_store.dart';
import '../../data/models.dart';
import '../announcements/announcements_screen.dart';
import '../attendance/check_in_flow.dart';
import '../attendance/my_attendance_screen.dart';
import '../attendance/slip_screen.dart';
import '../events/event_detail_screen.dart';
import '../lost_found/lost_found_screen.dart';
import '../notifications/notifications_screen.dart';
import '../shell/home_shell.dart';
import '../search/search_screen.dart';
import '../societies/society_request_screen.dart';
import 'achievements_screen.dart';

class StudentHome extends StatefulWidget {
  const StudentHome({super.key});
  @override
  State<StudentHome> createState() => _StudentHomeState();
}

class _StudentHomeState extends State<StudentHome> {
  late final Timer _tick;
  @override
  void initState() {
    super.initState();
    // refresh the "inside for N min" counter
    _tick = Timer.periodic(Duration(seconds: 30), (_) => mounted ? setState(() {}) : null);
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  String _greeting() {
    final h = DateTime.now().hour;
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final u = store.currentUser!;
    final now = DateTime.now();
    final open = store.openRecordFor(u.id);
    final openEvent = open == null ? null : store.eventById(open.eventId);
    final mySocs = store.societies.where((s) => s.memberIds.contains(u.id)).map((s) => s.id).toSet();
    final live = store.visibleEvents
        .where((e) => e.isLive(now) && (e.mode == AttendanceMode.checkInOut || mySocs.contains(e.societyId)))
        .toList();
    final upcoming = store.visibleEvents
        .where((e) => e.isUpcoming(now) && (e.registeredIds.contains(u.id) || mySocs.contains(e.societyId)))
        .take(3)
        .toList();
    final notes = store.announcementsFor(u).take(2).toList();
    final records = store.recordsForUser(u.id);
    final pending = records.where((r) => r.status == AttendanceStatus.pending).length;
    final myLost = store.lostItems.where((i) => i.status == LostStatus.open).length;

    return SafeArea(
      bottom: false,
      child: RevealList(
        onRefresh: () => refreshAll(context),
        padding: EdgeInsets.only(bottom: kNavClearance),
        children: [
          // ---- top bar
          Padding(
            padding: EdgeInsets.fromLTRB(20, 12, 16, 0),
            child: Row(
              children: [
                CircleIconButton(
                  Icons.menu_rounded,
                  tooltip: 'Menu',
                  onTap: () => HomeShell.openDrawer(context),
                ),
                SizedBox(width: 10),
                // three buttons leave no room for the name on narrow phones
                if (MediaQuery.sizeOf(context).width >= 420) ...[UserAvatar(u, size: 46), SizedBox(width: 12)],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(u.name, style: AppText.heading, maxLines: 1, overflow: TextOverflow.ellipsis),
                      Text(u.department, style: AppText.small, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
                CircleIconButton(
                  Icons.search_rounded,
                  tooltip: 'Search',
                  onTap: () => push(context, SearchScreen()),
                ),
                SizedBox(width: 8),
                const ThemeToggleButton(),
                SizedBox(width: 8),
                CircleIconButton(
                  Icons.notifications_none_rounded,
                  tooltip: 'Notifications',
                  badgeCount: store.unreadCount,
                  onTap: () => push(context, NotificationsScreen()),
                ),
              ],
            ),
          ),
          SizedBox(height: 26),
          Padding(
            padding: AppSpace.page,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_greeting(), style: AppText.small),
                SizedBox(height: 6),
                openEvent != null
                    ? Headline('You\'re checked in.\n', 'Don\'t forget to leave.')
                    : live.isNotEmpty
                    ? Headline(
                        '${live.length} session${live.length == 1 ? ' is' : 's are'}\n',
                        'live right now',
                      )
                    : Headline('Nothing live.\n', 'Plan your week.'),
              ],
            ),
          ),
          SizedBox(height: 20),

          // ---- promo carousel
          if (_slides(context, store, u, live, upcoming).isNotEmpty) ...[
            PromoCarousel(slides: _slides(context, store, u, live, upcoming)),
            SizedBox(height: 18),
          ],

          // ---- active session
          if (open != null && openEvent != null)
            Padding(
              padding: AppSpace.page,
              child: _ActiveSessionCard(record: open, event: openEvent),
            ),

          // ---- live now
          if (live.where((e) => e.id != openEvent?.id).isNotEmpty) ...[
            SectionHeader('Live now', actionLabel: 'All events', onAction: () => HomeShell.goTo(context, 1)),
            SizedBox(
              height: withText(context, 200),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: AppSpace.page,
                itemCount: live.where((e) => e.id != openEvent?.id).length,
                separatorBuilder: (_, _) => SizedBox(width: 12),
                itemBuilder: (_, i) => _LiveCard(event: live.where((e) => e.id != openEvent?.id).toList()[i]),
              ),
            ),
          ],

          // ---- progress
          SizedBox(height: 14),
          Padding(
            padding: AppSpace.page,
            child: _ProgressCard(user: u),
          ),

          // ---- quick actions
          SectionHeader('Quick actions'),
          Padding(
            padding: AppSpace.page,
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: PastelTile(
                        title: 'My attendance',
                        caption: Fmt.count(records.length, 'session'),
                        badge: pending > 0 ? '$pending pending' : null,
                        icon: Icons.insights_rounded,
                        color: AppColors.lavender,
                        ink: AppColors.lavenderInk,
                        onTap: () => push(context, MyAttendanceScreen()),
                      ),
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: PastelTile(
                        title: 'Lost & found',
                        caption: '$myLost open posts',
                        icon: Icons.travel_explore_rounded,
                        color: AppColors.butter,
                        ink: AppColors.butterInk,
                        onTap: () => push(context, LostFoundScreen()),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: PastelTile(
                        title: 'Notice board',
                        caption: '${store.announcementsFor(u).length} notices',
                        icon: Icons.campaign_outlined,
                        color: AppColors.sage,
                        ink: AppColors.sageInk,
                        onTap: () => push(context, AnnouncementsScreen()),
                      ),
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: PastelTile(
                        title: 'Start a society',
                        caption: 'Send a proposal',
                        icon: Icons.add_business_outlined,
                        color: AppColors.blush,
                        ink: AppColors.blushInk,
                        onTap: () => push(context, SocietyRequestScreen()),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // ---- notices
          if (notes.isNotEmpty) ...[
            SectionHeader(
              'Notice board',
              actionLabel: 'See all',
              onAction: () => push(context, AnnouncementsScreen()),
            ),
            for (final n in notes)
              Padding(padding: EdgeInsets.fromLTRB(20, 0, 20, 10), child: AnnouncementCard(n)),
          ],

          // ---- upcoming
          SectionHeader(
            'Coming up for you',
            actionLabel: 'Calendar',
            onAction: () => HomeShell.goTo(context, 1),
          ),
          if (upcoming.isEmpty)
            Padding(
              padding: AppSpace.page,
              child: AppCard(
                child: EmptyState(
                  icon: Icons.event_note_outlined,
                  title: 'No upcoming events',
                  message: 'Join a society or register for an event to see it here.',
                ),
              ),
            ),
          for (final e in upcoming)
            Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: EventTile(e, onTap: () => push(context, EventDetailScreen(eventId: e.id))),
            ),
        ],
      ),
    );
  }
}

List<PromoSlide> _slides(
  BuildContext context,
  AppStore store,
  AppUser u,
  List<CampusEvent> live,
  List<CampusEvent> upcoming,
) {
  final out = <PromoSlide>[];
  for (final e in live.take(2)) {
    out.add(
      PromoSlide(
        eyebrow: 'Live now · ${store.societyById(e.societyId)?.shortName ?? ''}',
        title: e.title,
        subtitle: '${e.venue} · until ${Fmt.time(e.endAt)}',
        color: AppColors.liveSolid,
        onTap: () => push(context, EventDetailScreen(eventId: e.id)),
      ),
    );
  }
  final pinned = store.announcementsFor(u).where((a) => a.pinned).firstOrNull;
  if (pinned != null) {
    out.add(
      PromoSlide(
        eyebrow: 'Pinned notice',
        title: pinned.title,
        subtitle: pinned.body,
        color: AppColors.navy,
        onTap: () => push(context, AnnouncementsScreen()),
      ),
    );
  }
  if (upcoming.isNotEmpty) {
    final e = upcoming.first;
    out.add(
      PromoSlide(
        eyebrow: 'Coming up',
        title: e.title,
        subtitle: '${Fmt.day(e.startAt)} · ${Fmt.time(e.startAt)} · ${e.venue}',
        color: AppColors.brandSolid,
        onTap: () => push(context, EventDetailScreen(eventId: e.id)),
      ),
    );
  }
  out.add(
    PromoSlide(
      eyebrow: 'Got an idea?',
      title: 'Start a society',
      subtitle: 'Send a proposal to the Office of Student Affairs',
      color: AppColors.successSolid,
      onTap: () => push(context, SocietyRequestScreen()),
    ),
  );
  return out;
}

/// Streak, hours and badges at a glance. Opens the achievements.
class _ProgressCard extends StatelessWidget {
  final AppUser user;
  const _ProgressCard({required this.user});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final badges = achievementsFor(store, user);
    final earned = badges.where((b) => b.earned).length;
    final recs = store.recordsForUser(user.id).where((r) => r.status != AttendanceStatus.rejected).toList();
    final streak = weekStreak(recs, DateTime.now());
    final thisWeek = weekOf(DateTime.now());
    final days = {
      for (final r in recs)
        if (!r.checkInAt.isBefore(thisWeek)) r.checkInAt.weekday,
    };
    final today = DateTime.now().weekday;

    return AppCard(
      onTap: () => push(context, AchievementsScreen()),
      padding: EdgeInsets.all(18),
      child: Column(
        children: [
          Row(
            children: [
              IconBadge(
                Icons.local_fire_department_rounded,
                bg: AppColors.liveTint,
                fg: AppColors.live,
                size: 46,
              ),
              SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      streak == 0 ? 'Start a streak this week' : '$streak week streak',
                      style: AppText.heading,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$earned of ${badges.length} badges · ${store.activityHours(user.id).inHours} h of activity',
                      style: AppText.small,
                    ),
                  ],
                ),
              ),
              ArrowDot(color: AppColors.sunken),
            ],
          ),
          SizedBox(height: 16),
          Row(
            children: [
              for (var d = 1; d <= 7; d++)
                Expanded(
                  child: Column(
                    children: [
                      AnimatedContainer(
                        duration: Motion.slow,
                        width: 30,
                        height: 30,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: days.contains(d) ? AppColors.liveSolid : AppColors.sunken,
                          shape: BoxShape.circle,
                          border: d == today ? Border.all(color: AppColors.live, width: 1.6) : null,
                        ),
                        child: days.contains(d)
                            ? const Icon(Icons.check_rounded, size: 17, color: Colors.white)
                            : null,
                      ),
                      const SizedBox(height: 5),
                      Text(
                        'MTWTFSS'[d - 1],
                        style: AppText.small.copyWith(
                          fontSize: 11,
                          color: d == today ? AppColors.ink : AppColors.muted,
                          fontWeight: d == today ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ActiveSessionCard extends StatelessWidget {
  final AttendanceRecord record;
  final CampusEvent event;
  const _ActiveSessionCard({required this.record, required this.event});

  @override
  Widget build(BuildContext context) {
    final inside = DateTime.now().difference(record.checkInAt);
    final progress =
        (DateTime.now().difference(event.startAt).inSeconds / event.endAt.difference(event.startAt).inSeconds)
            .clamp(0.0, 1.0);
    return Container(
      padding: EdgeInsets.all(20),
      decoration: BoxDecoration(color: AppColors.navy, borderRadius: BorderRadius.circular(26)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              LiveDot(color: Color(0xFF6EE7A8)),
              SizedBox(width: 6),
              Text(
                'Inside for ${Fmt.duration(inside)}',
                style: AppText.small.copyWith(color: const Color(0xFF6EE7A8), fontWeight: FontWeight.w700),
              ),
              Spacer(),
              Text(
                'In at ${Fmt.time(record.checkInAt)}',
                style: AppText.small.copyWith(color: Colors.white54),
              ),
            ],
          ),
          SizedBox(height: 14),
          Text(event.title, style: AppText.title.copyWith(color: Colors.white)),
          SizedBox(height: 4),
          Text(
            '${event.venue} · ends ${Fmt.time(event.endAt)}',
            style: AppText.small.copyWith(color: Colors.white60),
          ),
          SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              backgroundColor: AppColors.navySoft,
              color: AppColors.onNavyMuted,
            ),
          ),
          SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: SlideToConfirm(
                  label: 'slide to leave',
                  height: 52,
                  knobColor: AppColors.live,
                  trackColor: AppColors.navySoft,
                  labelColor: Colors.white70,
                  onConfirmed: () => performCheckOut(context, record, confirmFirst: false),
                ),
              ),
              SizedBox(width: 10),
              Material(
                color: AppColors.navySoft,
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => push(context, SlipScreen(recordId: record.id)),
                  child: const SizedBox(
                    width: 50,
                    height: 50,
                    child: Icon(Icons.receipt_long_outlined, color: Colors.white),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LiveCard extends StatelessWidget {
  final CampusEvent event;
  const _LiveCard({required this.event});
  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final s = store.societyById(event.societyId);
    final mine = store.recordFor(event.id, store.currentUser!.id);
    return SizedBox(
      width: withText(context, 270).clamp(0, MediaQuery.sizeOf(context).width - 56),
      child: AppCard(
        onTap: () => push(context, EventDetailScreen(eventId: event.id)),
        padding: EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SocietyAvatar(s, size: 34),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(s?.shortName ?? '', style: AppText.small.copyWith(fontWeight: FontWeight.w700)),
                ),
                Pill('Live', tone: Tone.live, dot: true),
              ],
            ),
            const SizedBox(height: 12),
            Text(event.title, style: AppText.heading, maxLines: 2, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 4),
            Text(event.venue, style: AppText.small, maxLines: 1, overflow: TextOverflow.ellipsis),
            const Spacer(),
            SizedBox(
              width: double.infinity,
              child: mine != null
                  ? Align(
                      alignment: Alignment.centerLeft,
                      child: Pill(
                        mine.insideAt(event) ? 'You\'re inside' : 'Attended · ${mine.status.label}',
                        tone: mine.insideAt(event) ? Tone.live : toneForStatus(mine.status),
                        icon: Icons.check_rounded,
                      ),
                    )
                  : FilledButton(
                      style: FilledButton.styleFrom(minimumSize: const Size(0, 42)),
                      onPressed: !event.checkInOpen
                          ? null
                          : () => performCheckIn(
                              context,
                              event,
                              event.isMeeting ? CheckMethod.marked : CheckMethod.app,
                            ),
                      child: Text(
                        !event.checkInOpen
                            ? 'Check-in not open'
                            : event.isMeeting
                            ? 'Mark present'
                            : 'Check in',
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
