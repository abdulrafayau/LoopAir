import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../data/models.dart';
import '../attendance/slip_screen.dart';
import '../events/event_detail_screen.dart';
import '../societies/society_detail_screen.dart';

class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key});

  static (IconData, Color, Color) _style(NoticeKind k) => switch (k) {
        NoticeKind.attendance => (Icons.fact_check_outlined, AppColors.sage, AppColors.sageInk),
        NoticeKind.membership => (Icons.group_add_outlined, AppColors.sky, AppColors.skyInk),
        NoticeKind.society => (Icons.account_balance_outlined, AppColors.lavender, AppColors.lavenderInk),
        NoticeKind.event => (Icons.event_outlined, AppColors.butter, AppColors.butterInk),
        NoticeKind.system => (Icons.info_outline_rounded, AppColors.blush, AppColors.blushInk),
      };

  /// Opens whatever the notification is about, if it still exists.
  static void _open(BuildContext context, AppStore store, AppNotification n) {
    store.markRead(n);
    final ref = n.refId;
    if (ref == null) return;
    switch (n.kind) {
      case NoticeKind.event:
        if (store.eventById(ref) != null) push(context, EventDetailScreen(eventId: ref));
      case NoticeKind.attendance:
        if (store.recordById(ref) != null) push(context, SlipScreen(recordId: ref));
      case NoticeKind.membership:
        if (store.societyById(ref) != null) push(context, SocietyDetailScreen(societyId: ref));
      case NoticeKind.society:
      case NoticeKind.system:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final list = store.myNotifications();
    return Scaffold(
      appBar: AppBar(actions: [
        if (store.unreadCount > 0)
          TextButton(onPressed: store.markAllRead, child: const Text('Mark all read')),
        if (list.isNotEmpty)
          IconButton(
            tooltip: 'More',
            icon: const Icon(Icons.more_horiz_rounded),
            onPressed: () => showActionSheet(context,
                title: 'Notifications',
                message: '${list.length} total · ${store.unreadCount} unread',
                actions: [
                  SheetAction('Mark all as read', store.markAllRead),
                  SheetAction('Clear all', () async {
                    if (await confirmDelete(context,
                        title: 'Clear all notifications?',
                        message: 'This removes every notification from this device.')) {
                      store.clearNotifications();
                    }
                  }, destructive: true),
                ]),
          ),
      ]),
      body: ListView(padding: const EdgeInsets.only(bottom: 40), children: [
        const PageHeader(light: 'Your\n', bold: 'notifications'),
        const SizedBox(height: 16),
        if (list.isEmpty)
          const EmptyState(
              icon: Icons.notifications_off_outlined,
              title: 'You\'re all caught up',
              message: 'Verifications, membership replies and event updates show up here.'),
        for (final n in list)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: SwipeToDelete(
              itemKey: ValueKey(n.id),
              confirmTitle: 'Delete notification?',
              confirmMessage: n.title,
              onDeleted: () => store.deleteNotification(n),
              child: AppCard(
                color: n.read ? AppColors.surface : AppColors.brandTint,
                onTap: () => _open(context, store, n),
                padding: const EdgeInsets.all(14),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  IconBadge(_style(n.kind).$1, bg: _style(n.kind).$2, fg: _style(n.kind).$3),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(child: Text(n.title, style: AppText.bodyStrong)),
                        Text(Fmt.ago(n.createdAt), style: AppText.small.copyWith(fontSize: 11.5)),
                      ]),
                      const SizedBox(height: 3),
                      Text(n.body, style: AppText.small.copyWith(color: AppColors.body)),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        if (list.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
            child: Text('Swipe a notification left to delete it. Tap to open.',
                style: AppText.small, textAlign: TextAlign.center),
          ),
      ]),
    );
  }
}
