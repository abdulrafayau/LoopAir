import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../data/models.dart';
import '../announcements/announcements_screen.dart';
import '../attendance/my_attendance_screen.dart';
import '../lost_found/lost_found_screen.dart';
import '../notifications/notifications_screen.dart';
import '../playground/gestures_screen.dart';
import '../playground/headcount_screen.dart';
import '../playground/web_view_screen.dart';
import '../verify/verify_slip_screen.dart';

class DrawerTab {
  final IconData icon;
  final String label;
  const DrawerTab(this.icon, this.label);
}

/// Side menu (MC Lab "QuickShop" drawer) with grouped sections.
class AppDrawer extends StatelessWidget {
  final List<DrawerTab> tabs;
  final int selected;
  final ValueChanged<int> onSelectTab;
  const AppDrawer({super.key, required this.tabs, required this.selected, required this.onSelectTab});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final u = store.currentUser;
    void open(Widget page) {
      Navigator.pop(context);
      push(context, page);
    }

    return Drawer(
      backgroundColor: AppColors.canvas,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.horizontal(right: Radius.circular(28))),
      child: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 24), children: [
          Row(children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: AppColors.navy,
                borderRadius: BorderRadius.circular(16),
              ),
              clipBehavior: Clip.antiAlias,
              child: Image.asset('assets/images/app_icon.png', fit: BoxFit.cover),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('LoopAir', style: AppText.title.copyWith(fontSize: 22)),
                Text(u == null ? 'Campus attendance' : '${u.name} · ${u.role.label}',
                    style: AppText.small, maxLines: 1, overflow: TextOverflow.ellipsis),
              ]),
            ),
          ]),
          const _Section('Navigate'),
          _Group(children: [
            for (var i = 0; i < tabs.length; i++)
              _Item(
                icon: tabs[i].icon,
                label: tabs[i].label,
                selected: i == selected,
                onTap: () {
                  Navigator.pop(context);
                  onSelectTab(i);
                },
              ),
          ]),
          const _Section('Campus'),
          _Group(children: [
            _Item(
              icon: Icons.notifications_none_rounded,
              label: 'Notifications',
              badge: store.unreadCount,
              onTap: () => open(const NotificationsScreen()),
            ),
            _Item(
                icon: Icons.campaign_outlined,
                label: 'Notice board',
                onTap: () => open(const AnnouncementsScreen())),
            _Item(
                icon: Icons.travel_explore_rounded,
                label: 'Lost & found',
                onTap: () => open(const LostFoundScreen())),
            if (u?.role == UserRole.student)
              _Item(
                  icon: Icons.insights_rounded,
                  label: 'My attendance',
                  onTap: () => open(const MyAttendanceScreen())),
            _Item(
                icon: Icons.verified_outlined,
                label: 'Verify a slip',
                onTap: () => open(const VerifySlipScreen())),
          ]),
          const _Section('Playground'),
          _Group(children: [
            _Item(
                icon: Icons.back_hand_outlined,
                label: 'Gestures & Animation',
                onTap: () => open(const GesturesScreen())),
            _Item(
                icon: Icons.exposure_plus_1_rounded,
                label: 'Headcount counter',
                onTap: () => open(const HeadcountScreen())),
          ]),
          const _Section('Web'),
          _Group(children: [
            for (final (title, url, icon) in WebViewScreen.links)
              _Item(icon: icon, label: title, onTap: () => open(WebViewScreen(title: title, url: url))),
          ]),
          const SizedBox(height: 18),
          Text('LoopAir 1.0 · Flutter & Dart',
              style: AppText.small.copyWith(color: AppColors.subtle), textAlign: TextAlign.center),
        ]),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String text;
  const _Section(this.text);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(6, 24, 0, 8),
        child: Text(text.toUpperCase(), style: AppText.label.copyWith(fontSize: 11)),
      );
}

class _Group extends StatelessWidget {
  final List<Widget> children;
  const _Group({required this.children});
  @override
  Widget build(BuildContext context) {
    final items = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      items.add(children[i]);
      if (i < children.length - 1) items.add(const Divider(height: 1, indent: 52));
    }
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: Column(children: items),
    );
  }
}

class _Item extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool selected;
  final int badge;
  const _Item(
      {required this.icon, required this.label, required this.onTap, this.selected = false, this.badge = 0});
  @override
  Widget build(BuildContext context) => Material(
        color: selected ? AppColors.brandTint : Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            child: Row(children: [
              Icon(icon, color: AppColors.brand, size: 22),
              const SizedBox(width: 16),
              Expanded(
                  child: Text(label,
                      style: AppText.bodyStrong.copyWith(
                          fontSize: 15.5, fontWeight: selected ? FontWeight.w700 : FontWeight.w500))),
              if (badge > 0) ...[
                Pill('$badge', tone: Tone.live),
                const SizedBox(width: 6),
              ],
              const Icon(Icons.chevron_right_rounded, color: AppColors.subtle, size: 20),
            ]),
          ),
        ),
      );
}
