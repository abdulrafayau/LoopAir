import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../ads/admin_ads_screen.dart';
import '../../core/logo.dart';
import '../../core/appearance.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../data/models.dart';
import '../admin/admin_anomalies_screen.dart';
import '../admin/admin_attendance_screen.dart';
import '../admin/admin_events_screen.dart';
import '../admin/admin_societies_screen.dart';
import '../admin/admin_users_screen.dart';
import '../admin/audit_log_screen.dart';
import '../announcements/announcements_screen.dart';
import '../attendance/my_attendance_screen.dart';
import '../attendance/scan_screen.dart';
import '../events/event_form_screen.dart';
import '../lost_found/lost_found_screen.dart';
import '../notifications/notifications_screen.dart';
import '../profile/about_screen.dart';
import '../profile/profile_screen.dart';
import '../search/search_screen.dart';
import '../societies/society_request_screen.dart';
import '../student/achievements_screen.dart';
import '../verify/verify_slip_screen.dart';
import '../web/web_view_screen.dart';

class DrawerTab {
  final IconData icon;
  final String label;
  DrawerTab(this.icon, this.label);
}

/// Side menu: who is signed in, three shortcuts, then what this role can open.
class AppDrawer extends StatelessWidget {
  final List<DrawerTab> tabs;
  final int selected;
  final ValueChanged<int> onSelectTab;
  const AppDrawer({super.key, required this.tabs, required this.selected, required this.onSelectTab});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final u = store.currentUser;
    if (u == null) return SizedBox.shrink();
    void open(Widget page) {
      Navigator.pop(context);
      push(context, page);
    }

    void tab(int i) {
      HapticFeedback.selectionClick();
      Navigator.pop(context);
      onSelectTab(i);
    }

    final verify = _Item(
      icon: Icons.verified_outlined,
      label: 'Verify a slip',
      tint: AppColors.sage,
      ink: AppColors.sageInk,
      onTap: () => open(VerifySlipScreen()),
    );
    final campus = [
      _Item(
        icon: Icons.campaign_outlined,
        label: 'Notice board',
        tint: AppColors.butter,
        ink: AppColors.butterInk,
        onTap: () => open(AnnouncementsScreen()),
      ),
      _Item(
        icon: Icons.travel_explore_rounded,
        label: 'Lost & found',
        tint: AppColors.blush,
        ink: AppColors.blushInk,
        onTap: () => open(LostFoundScreen()),
      ),
    ];
    _Item accounts(UserRole r, IconData i, Color tint, Color ink) => _Item(
      icon: i,
      label: r.plural,
      tint: tint,
      ink: ink,
      count: store.users.where((x) => x.role == r).length,
      onTap: () => open(AdminUsersScreen(role: r)),
    );

    final (IconData, String, VoidCallback)? third = switch (u.role) {
      UserRole.student => (Icons.qr_code_scanner_rounded, 'Scan', () => open(ScanScreen())),
      UserRole.faculty => (Icons.verified_outlined, 'Check slip', () => open(VerifySlipScreen())),
      UserRole.society =>
        store.societyById(u.societyId) == null
            ? null
            : (Icons.add_rounded, 'New event', () => open(EventFormScreen(societyId: u.societyId!))),
      UserRole.admin => (
        Icons.person_add_alt_1_outlined,
        'Add account',
        () => open(UserFormScreen(role: UserRole.faculty)),
      ),
    };

    final rows = <Widget>[
      Row(
        children: [
          Expanded(
            child: _Shortcut(
              Icons.search_rounded,
              'Search',
              AppColors.sky,
              AppColors.skyInk,
              () => open(SearchScreen()),
            ),
          ),
          SizedBox(width: 10),
          Expanded(
            child: _Shortcut(
              Icons.notifications_none_rounded,
              'Alerts',
              AppColors.butter,
              AppColors.butterInk,
              () => open(NotificationsScreen()),
              badge: store.unreadCount,
            ),
          ),
          if (third != null) ...[
            SizedBox(width: 10),
            Expanded(child: _Shortcut(third.$1, third.$2, AppColors.sage, AppColors.sageInk, third.$3)),
          ],
        ],
      ),
      SizedBox(height: 14),
      for (var i = 0; i < tabs.length; i++)
        _Item(icon: tabs[i].icon, label: tabs[i].label, selected: i == selected, onTap: () => tab(i)),
      ...switch (u.role) {
        UserRole.student => [
          _Section('My campus'),
          _Item(
            icon: Icons.insights_rounded,
            label: 'My attendance',
            tint: AppColors.sky,
            ink: AppColors.skyInk,
            count: store.recordsForUser(u.id).length,
            onTap: () => open(MyAttendanceScreen()),
          ),
          _Item(
            icon: Icons.workspace_premium_outlined,
            label: 'Achievements',
            tint: AppColors.lavender,
            ink: AppColors.lavenderInk,
            onTap: () => open(AchievementsScreen()),
          ),
          ...campus,
          _Item(
            icon: Icons.add_business_outlined,
            label: 'Propose a society',
            tint: AppColors.sage,
            ink: AppColors.sageInk,
            onTap: () => open(SocietyRequestScreen()),
          ),
          verify,
        ],
        UserRole.faculty => [_Section('Campus'), ...campus, verify],
        UserRole.society => [_Section('Campus'), ...campus, verify],
        UserRole.admin => [
          _Section('Accounts'),
          accounts(UserRole.faculty, Icons.co_present_outlined, AppColors.sage, AppColors.sageInk),
          accounts(UserRole.society, Icons.groups_outlined, AppColors.lavender, AppColors.lavenderInk),
          accounts(UserRole.student, Icons.school_outlined, AppColors.sky, AppColors.skyInk),
          accounts(UserRole.admin, Icons.shield_outlined, AppColors.butter, AppColors.butterInk),
          _Section('Records'),
          _Item(
            icon: Icons.hub_outlined,
            label: 'Societies',
            tint: AppColors.lavender,
            ink: AppColors.lavenderInk,
            count: store.societies.length,
            onTap: () => open(AdminSocietiesScreen()),
          ),
          _Item(
            icon: Icons.event_outlined,
            label: 'Events',
            tint: AppColors.sky,
            ink: AppColors.skyInk,
            count: store.events.length,
            onTap: () => open(AdminEventsScreen()),
          ),
          _Item(
            icon: Icons.fact_check_outlined,
            label: 'Attendance',
            tint: AppColors.sage,
            ink: AppColors.sageInk,
            count: store.attendance.length,
            onTap: () => open(AdminAttendanceScreen()),
          ),
          _Item(
            icon: Icons.report_gmailerrorred_rounded,
            label: 'Anomalies',
            tint: AppColors.blush,
            ink: AppColors.blushInk,
            alert: store.anomalies.length,
            onTap: () => open(AdminAnomaliesScreen()),
          ),
          _Item(
            icon: Icons.history_rounded,
            label: 'Audit log',
            tint: AppColors.butter,
            ink: AppColors.butterInk,
            onTap: () => open(AuditLogScreen()),
          ),
          _Item(
            icon: Icons.campaign_outlined,
            label: 'Ads portal',
            tint: AppColors.blush,
            ink: AppColors.blushInk,
            count: store.ads.where((a) => a.runningAt(DateTime.now())).length,
            onTap: () => open(AdminAdsScreen()),
          ),
          _Section('Campus'),
          ...campus,
          verify,
        ],
      },
      _Section('Air University'),
      Row(
        children: [
          for (final (i, (title, url, icon)) in WebViewScreen.links.indexed) ...[
            if (i > 0) SizedBox(width: 10),
            Expanded(
              child: _Shortcut(
                icon,
                switch (title) {
                  'Air University' => 'Website',
                  'Student portal' => 'Portal',
                  _ => title,
                },
                AppColors.surface,
                AppColors.brand,
                () => open(WebViewScreen(title: title, url: url)),
              ),
            ),
          ],
        ],
      ),
    ];

    final now = DateTime.now();
    final soc = store.societyById(u.societyId);
    final stats = switch (u.role) {
      UserRole.student => [
        ('${store.recordsForUser(u.id).length}', 'Sessions'),
        ('${store.activityHours(u.id).inHours}h', 'Activity'),
        ('${store.societies.where((s) => s.memberIds.contains(u.id)).length}', 'Societies'),
      ],
      UserRole.admin => [
        ('${store.users.length}', 'Accounts'),
        ('${store.societies.length}', 'Societies'),
        ('${store.visibleEvents.where((e) => e.isLive(now)).length}', 'Live now'),
      ],
      _ when soc != null => [
        ('${soc.memberIds.length}', 'Members'),
        ('${store.eventsForSociety(soc.id).length}', 'Events'),
        (
          '${store.attendance.where((r) => r.toDecide(store.eventById(r.eventId)) && store.eventById(r.eventId)?.societyId == soc.id).length}',
          'To verify',
        ),
      ],
      _ => <(String, String)>[],
    };

    final width = MediaQuery.sizeOf(context).width;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Drawer(
        width: width < 380 ? width * 0.86 : 328,
        backgroundColor: AppColors.canvas,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.horizontal(right: Radius.circular(32)),
        ),
        child: Column(
          children: [
            _Header(user: u, society: soc, stats: stats, onTap: () => tab(tabs.length - 1)),
            Expanded(
              child: RevealList(padding: const EdgeInsets.fromLTRB(14, 16, 14, 20), children: rows),
            ),
            _Footer(
              onSignOut: () => ProfileScreen.signOut(context),
              onAbout: () => open(AboutScreen()),
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final AppUser user;
  final Society? society;
  final List<(String, String)> stats;
  final VoidCallback onTap;
  const _Header({required this.user, required this.society, required this.stats, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.navy,
      clipBehavior: Clip.antiAlias,
      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(28)),
      child: InkWell(
        onTap: onTap,
        child: Stack(
          children: [
            // the loop from the logo, oversized, with the bead still running
            Positioned(
              right: -70,
              top: MediaQuery.paddingOf(context).top - 14,
              child: ExcludeSemantics(
                child: LoopSpinner(
                  width: 250,
                  track: AppColors.navySoft,
                  bead: Color(0x66409CFF),
                  period: Duration(milliseconds: 5200),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 18, 20, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const LoopAirLogo(width: 92, dark: true),
                      const Spacer(),
                      // one tap between light and dark (Profile > Appearance has "Match phone")
                      IconButton(
                        tooltip: AppColors.dark ? 'Light mode' : 'Dark mode',
                        onPressed: () => ThemeController.instance.set(
                          AppColors.dark ? Appearance.light : Appearance.dark,
                        ),
                        style: IconButton.styleFrom(backgroundColor: Colors.white.withValues(alpha: 0.12)),
                        icon: Icon(
                          AppColors.dark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(3),
                        decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                        child: society == null
                            ? UserAvatar(user, size: 48)
                            : ClipOval(child: SocietyAvatar(society!, size: 48)),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user.name,
                              style: AppText.heading.copyWith(color: Colors.white, fontSize: 17),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${user.role.label}${society == null ? '' : ' · ${society!.shortName}'}',
                              style: AppText.small.copyWith(color: AppColors.onNavyMuted),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded, color: Colors.white54),
                    ],
                  ),
                  if (stats.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Row(
                        children: [
                          for (final (value, label) in stats)
                            Expanded(
                              child: Column(
                                children: [
                                  CountUpText(
                                    value,
                                    style: AppText.number.copyWith(color: Colors.white, fontSize: 19),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppText.small.copyWith(color: Colors.white70, fontSize: 11.5),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Shortcut extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color, ink;
  final VoidCallback onTap;
  final int badge;
  const _Shortcut(this.icon, this.label, this.color, this.ink, this.onTap, {this.badge = 0});

  @override
  Widget build(BuildContext context) => Pressable(
    child: Material(
      color: color,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 14, 6, 12),
          child: Column(
            children: [
              Badge(
                isLabelVisible: badge > 0,
                backgroundColor: AppColors.liveSolid,
                textColor: Colors.white,
                label: Text(badge > 99 ? '99+' : '$badge'),
                child: Icon(icon, color: ink, size: 24),
              ),
              const SizedBox(height: 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(label, style: AppText.bodyStrong.copyWith(fontSize: 12.5, color: ink)),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _Section extends StatelessWidget {
  final String text;
  const _Section(this.text);
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 20, 0, 6),
    child: Text(
      text,
      style: AppText.small.copyWith(color: AppColors.muted, fontWeight: FontWeight.w700),
    ),
  );
}

class _Item extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool selected;

  /// Quiet total, or [alert] for something that needs attention.
  final int? count;
  final int alert;
  final Color? tint, ink;
  const _Item({
    required this.icon,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.count,
    this.alert = 0,
    this.tint,
    this.ink,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    child: Pressable(
      child: Material(
        color: selected ? AppColors.navy : Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: tint == null ? 14 : 8, vertical: tint == null ? 12 : 7),
            child: Row(
              children: [
                if (tint == null)
                  Icon(icon, color: selected ? Colors.white : AppColors.brand, size: 22)
                else
                  IconBadge(icon, bg: tint!, fg: ink!, size: 36),
                SizedBox(width: tint == null ? 14 : 12),
                Expanded(
                  child: Text(
                    label,
                    style: AppText.bodyStrong.copyWith(
                      fontSize: 15,
                      color: selected ? Colors.white : AppColors.ink,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (alert > 0) Pill('$alert', tone: Tone.live),
                if (count != null) Text('$count', style: AppText.small),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _Footer extends StatelessWidget {
  final VoidCallback onSignOut, onAbout;
  const _Footer({required this.onSignOut, required this.onAbout});
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: AppColors.surface,
      border: Border(top: BorderSide(color: AppColors.line)),
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
        child: Row(
          children: [
            TextButton.icon(
              onPressed: onSignOut,
              style: TextButton.styleFrom(foregroundColor: AppColors.danger),
              icon: const Icon(Icons.logout_rounded, size: 20),
              label: const Text('Sign out'),
            ),
            const Spacer(),
            TextButton(
              onPressed: onAbout,
              style: TextButton.styleFrom(foregroundColor: AppColors.muted),
              child: const Text('v$appVersion'),
            ),
          ],
        ),
      ),
    ),
  );
}
