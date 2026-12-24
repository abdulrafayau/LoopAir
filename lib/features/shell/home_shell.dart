import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../ads/ad_card.dart';
import '../../core/back.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../data/models.dart';
import '../../services/reminders.dart';
import '../admin/admin_dashboard.dart';
import '../admin/admin_manage_screen.dart';
import '../admin/admin_requests_screen.dart';
import '../attendance/scan_screen.dart';
import '../auth/login_screen.dart';
import '../events/events_screen.dart';
import '../faculty/faculty_home.dart';
import '../faculty/verify_queue_screen.dart';
import '../profile/profile_screen.dart';
import '../societies/societies_screen.dart';
import '../society/members_screen.dart';
import '../society/society_home.dart';
import '../student/student_home.dart';
import 'app_drawer.dart';

/// Space screens leave at the bottom so content clears the floating nav.
final kNavClearance = 112.0;

class _Tab {
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final Widget page;
  _Tab(this.icon, this.activeIcon, this.label, this.page);
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  /// Lets nested screens switch tabs (e.g. "See all events").
  static void goTo(BuildContext context, int index) =>
      context.findAncestorStateOfType<_HomeShellState>()?._select(index);

  /// Opens the side menu from any tab's top bar.
  static void openDrawer(BuildContext context) =>
      context.findAncestorStateOfType<_HomeShellState>()?._scaffold.currentState?.openDrawer();
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _index = 0;

  /// Tabs visited before this one, for the back button.
  final _trail = <int>[];
  final _scaffold = GlobalKey<ScaffoldState>();

  late final AppStore _store = context.read<AppStore>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _store.addListener(_onStore);
    _store.syncError.addListener(_onSyncError);
    // something may have gone wrong while signing in, before this screen existed
    WidgetsBinding.instance.addPostFrameCallback((_) => _onSyncError());
    _onStore();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _store.removeListener(_onStore);
    _store.syncError.removeListener(_onSyncError);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_store.resumeSync());
    if (state == AppLifecycleState.paused) _store.pauseSync();
  }

  void _onStore() => unawaited(Reminders.sync(_store));

  void _onSyncError() {
    final msg = _store.syncError.value;
    // Let a flow that is waiting for this answer (check-in) claim it first.
    if (msg == null) return;
    Future.delayed(Duration(milliseconds: 50), () {
      if (!mounted || _store.syncError.value != msg) return;
      _store.syncError.value = null;
      toast(context, msg, error: true);
    });
  }

  void _select(int i) {
    if (i == _index) return;
    setState(() {
      _trail
        ..remove(i)
        ..remove(_index)
        ..add(_index);
      _index = i;
    });
  }

  /// Back closes the menu, then retraces the tabs, then ends on the first one.
  bool _back() {
    final s = _scaffold.currentState;
    if (s?.isDrawerOpen ?? false) {
      s!.closeDrawer();
      return true;
    }
    if (_trail.isEmpty && _index == 0) return false;
    setState(() => _index = _trail.isEmpty ? 0 : _trail.removeLast());
    return true;
  }

  List<_Tab> _tabsFor(AppUser u, bool linked) => switch (u.role) {
    // An instructor without a society has nothing to verify: only slips.
    UserRole.faculty when !linked => [
      _Tab(Icons.home_outlined, Icons.home_rounded, 'Home', FacultyHome()),
      _Tab(Icons.calendar_today_outlined, Icons.calendar_today_rounded, 'Events', EventsScreen()),
      _Tab(Icons.person_outline_rounded, Icons.person_rounded, 'Profile', ProfileScreen()),
    ],
    UserRole.society when !linked => [
      _Tab(Icons.home_outlined, Icons.home_rounded, 'Home', SocietyHome()),
      _Tab(Icons.person_outline_rounded, Icons.person_rounded, 'Profile', ProfileScreen()),
    ],
    UserRole.student => [
      _Tab(Icons.home_outlined, Icons.home_rounded, 'Home', StudentHome()),
      _Tab(Icons.calendar_today_outlined, Icons.calendar_today_rounded, 'Events', EventsScreen()),
      _Tab(Icons.hub_outlined, Icons.hub_rounded, 'Societies', SocietiesScreen()),
      _Tab(Icons.person_outline_rounded, Icons.person_rounded, 'Profile', ProfileScreen()),
    ],
    UserRole.faculty => [
      _Tab(Icons.home_outlined, Icons.home_rounded, 'Home', FacultyHome()),
      _Tab(Icons.fact_check_outlined, Icons.fact_check_rounded, 'Verify', VerifyQueueScreen()),
      _Tab(Icons.calendar_today_outlined, Icons.calendar_today_rounded, 'Events', EventsScreen()),
      _Tab(Icons.person_outline_rounded, Icons.person_rounded, 'Profile', ProfileScreen()),
    ],
    UserRole.society => [
      _Tab(Icons.home_outlined, Icons.home_rounded, 'Home', SocietyHome()),
      _Tab(Icons.calendar_today_outlined, Icons.calendar_today_rounded, 'Events', EventsScreen(mineOnly: true)),
      _Tab(Icons.groups_outlined, Icons.groups_rounded, 'Members', MembersScreen()),
      _Tab(Icons.person_outline_rounded, Icons.person_rounded, 'Profile', ProfileScreen()),
    ],
    UserRole.admin => [
      _Tab(Icons.space_dashboard_outlined, Icons.space_dashboard_rounded, 'Dashboard', AdminDashboard()),
      _Tab(Icons.tune_rounded, Icons.tune_rounded, 'Manage', AdminManageScreen()),
      _Tab(Icons.inbox_outlined, Icons.inbox_rounded, 'Requests', AdminRequestsScreen()),
      _Tab(Icons.person_outline_rounded, Icons.person_rounded, 'Profile', ProfileScreen()),
    ],
  };

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final u = store.currentUser;
    if (u == null) {
      // signed out (or account removed) -> back to login
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => LoginScreen()), (_) => false);
      });
      return Scaffold();
    }
    final tabs = _tabsFor(u, store.societyById(u.societyId) != null);
    if (_index >= tabs.length) _index = 0;
    _trail.removeWhere((i) => i >= tabs.length);
    final isStudent = u.role == UserRole.student;
    final pendingReq = store.requests.where((r) => r.status == RequestStatus.pending).length;

    return ExitGuard(
      onBack: _back,
      child: Scaffold(
        key: _scaffold,
        extendBody: true,
        drawer: AppDrawer(
          tabs: [for (final t in tabs) DrawerTab(t.activeIcon, t.label)],
          selected: _index,
          onSelectTab: _select,
        ),
        body: FadeIndexedStack(index: _index, children: [for (final t in tabs) t.page]),
        bottomNavigationBar: SafeArea(
          minimum: EdgeInsets.fromLTRB(16, 0, 16, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (u.role != UserRole.admin) AdSlot(),
              _SyncPill(),
              Row(
                children: [
                  Expanded(
                    child: _NavBar(
                      tabs: tabs,
                      index: _index,
                      badgeIndex: u.role == UserRole.admin && pendingReq > 0
                          ? 2
                          : u.role == UserRole.society &&
                                (store.societyById(u.societyId)?.pendingMemberIds.isNotEmpty ?? false)
                          ? 2
                          : null,
                      onSelect: _select,
                    ),
                  ),
                  if (isStudent) ...[
                    SizedBox(width: 10),
                    Tooltip(
                      message: 'Scan check-in QR',
                      child: Material(
                        color: AppColors.brandSolid,
                        shape: CircleBorder(),
                        elevation: 0,
                        child: InkWell(
                          customBorder: CircleBorder(),
                          onTap: () => push(context, ScanScreen()),
                          child: const SizedBox(
                            width: 66,
                            height: 66,
                            child: Icon(Icons.qr_code_scanner_rounded, color: Colors.white, size: 26),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Floating navigation: one white pill glides between the tabs.
class _NavBar extends StatelessWidget {
  final List<_Tab> tabs;
  final int index;
  final int? badgeIndex;
  final ValueChanged<int> onSelect;
  const _NavBar({required this.tabs, required this.index, required this.onSelect, this.badgeIndex});

  static const _dur = Duration(milliseconds: 340);

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 66,
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(
        color: AppColors.navBar,
        borderRadius: BorderRadius.circular(100),
        border: AppColors.cardEdge == null ? null : Border.all(color: AppColors.cardEdge!),
        boxShadow: [
          BoxShadow(
            color: (AppColors.dark ? Colors.black : AppColors.navy).withValues(alpha: AppColors.dark ? 0.45 : 0.22),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, c) {
          // The selected tab takes 6 parts, the others 3: room for its label.
          final unit = c.maxWidth / (tabs.length * 3 + 3);
          final wide = unit * 6, slim = unit * 3;
          return Stack(
            children: [
              AnimatedPositioned(
                duration: _dur,
                curve: Curves.easeOutBack,
                left: slim * index,
                width: wide,
                top: 0,
                bottom: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: AppColors.navPill, borderRadius: BorderRadius.circular(100)),
                ),
              ),
              for (var i = 0; i < tabs.length; i++)
                AnimatedPositioned(
                  duration: _dur,
                  curve: Motion.ease,
                  left: i <= index ? slim * i : wide + slim * (i - 1),
                  width: i == index ? wide : slim,
                  top: 0,
                  bottom: 0,
                  child: _NavItem(
                    tab: tabs[i],
                    selected: i == index,
                    badge: i == badgeIndex,
                    onTap: () {
                      if (i != index) HapticFeedback.selectionClick();
                      onSelect(i);
                    },
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final _Tab tab;
  final bool selected;
  final bool badge;
  final VoidCallback onTap;
  const _NavItem({required this.tab, required this.selected, required this.onTap, this.badge = false});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      button: true,
      label: tab.label,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        // inner margin so the label never touches the pill's rounded ends
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: selected ? 14 : 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  AnimatedSwitcher(
                    duration: Motion.fast,
                    child: Icon(
                      selected ? tab.activeIcon : tab.icon,
                      key: ValueKey(selected),
                      size: 22,
                      color: selected ? AppColors.navOn : AppColors.navOff,
                    ),
                  ),
                  if (badge)
                    Positioned(
                      right: -3,
                      top: -2,
                      child: Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(
                          color: AppColors.liveSolid,
                          shape: BoxShape.circle,
                          border: Border.all(color: AppColors.navBar, width: 1.5),
                        ),
                      ),
                    ),
                ],
              ),
              Flexible(
                child: AnimatedSize(
                  duration: Motion.medium,
                  curve: Motion.ease,
                  child: selected
                      ? Padding(
                          padding: const EdgeInsets.only(left: 7),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              tab.label,
                              maxLines: 1,
                              style: AppText.bodyStrong.copyWith(color: AppColors.navOn, fontSize: 13),
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tells people when they are looking at saved data or have unsent changes.
class _SyncPill extends StatelessWidget {
  const _SyncPill();

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final waiting = store.pendingWrites;
    final text = !store.offline
        ? null
        : waiting == 0
        ? 'Offline. Showing saved data'
        : 'Offline. $waiting change${waiting == 1 ? '' : 's'} will be sent later';
    return AnimatedSwitcher(
      duration: Motion.medium,
      transitionBuilder: (c, a) => SizeTransition(
        sizeFactor: a,
        alignment: Alignment.bottomCenter,
        child: FadeTransition(opacity: a, child: c),
      ),
      child: text == null
          ? const SizedBox(width: double.infinity)
          : Padding(
              key: const ValueKey('offline'),
              padding: const EdgeInsets.only(bottom: 10),
              child: Material(
                color: AppColors.warningTint,
                borderRadius: BorderRadius.circular(100),
                child: InkWell(
                  borderRadius: BorderRadius.circular(100),
                  onTap: () => refreshAll(context),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.cloud_off_rounded, size: 16, color: AppColors.warning),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            text,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.small.copyWith(color: AppColors.warning, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}
