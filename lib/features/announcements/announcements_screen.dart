import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../data/models.dart';
import '../../services/security.dart';
import '../events/event_detail_screen.dart';

class AnnouncementsScreen extends StatefulWidget {
  const AnnouncementsScreen({super.key});
  @override
  State<AnnouncementsScreen> createState() => _AnnouncementsScreenState();
}

class _AnnouncementsScreenState extends State<AnnouncementsScreen> {
  String _filter = 'All';

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final u = store.currentUser!;
    final all = store.announcementsFor(u);
    final list = all
        .where((a) => switch (_filter) {
              'Events' => a.eventId != null,
              'Campus' => a.societyId == null,
              'Societies' => a.societyId != null && a.eventId == null,
              _ => true,
            })
        .toList();
    final canPost = u.role == UserRole.admin || Perm.postAnnouncement(u, u.societyId);
    return Scaffold(
      appBar: AppBar(),
      floatingActionButton: canPost
          ? FloatingActionButton(
              backgroundColor: AppColors.navy,
              foregroundColor: Colors.white,
              elevation: 0,
              tooltip: 'New notice',
              onPressed: () => push(
                  context, AnnouncementFormScreen(societyId: u.role == UserRole.admin ? null : u.societyId)),
              child: Icon(Icons.edit_outlined),
            )
          : null,
      body: RevealList(padding: EdgeInsets.only(bottom: 96), children: [
        PageHeader(light: 'Notice\n', bold: 'board'),
        SizedBox(height: 12),
        FilterChips<String>(
          values: const ['All', 'Events', 'Campus', 'Societies'],
          selected: _filter,
          label: (v) => v,
          onSelected: (v) => setState(() => _filter = v),
        ),
        SizedBox(height: 12),
        if (list.isEmpty)
          EmptyState(
              icon: Icons.campaign_outlined,
              title: _filter == 'Events' ? 'No event news' : 'No notices',
              message: _filter == 'Events'
                  ? 'New events and updates from organisers appear here.'
                  : 'Campus and society notices you follow appear here.'),
        for (final a in list)
          Padding(padding: EdgeInsets.fromLTRB(20, 0, 20, 10), child: AnnouncementCard(a, expanded: true)),
      ]),
    );
  }
}

class AnnouncementCard extends StatelessWidget {
  final Announcement a;
  final bool expanded;
  /// Already on the event's page: no link back to it.
  final bool inEvent;
  const AnnouncementCard(this.a, {super.key, this.expanded = false, this.inEvent = false});
  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final s = store.societyById(a.societyId);
    final event = store.eventById(a.eventId);
    final canEdit = Perm.postAnnouncement(store.currentUser, a.societyId);
    return AppCard(
      color: a.pinned ? AppColors.butter : null,
      padding: EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          if (s != null) SocietyAvatar(s, size: 26) else IconBadge(Icons.account_balance_outlined, size: 26),
          const SizedBox(width: 8),
          Expanded(
            child: Text(s?.shortName ?? 'Student Affairs',
                style: AppText.small.copyWith(fontWeight: FontWeight.w700, color: AppColors.body)),
          ),
          if (a.pinned) Icon(Icons.push_pin_rounded, size: 16, color: AppColors.butterInk),
          const SizedBox(width: 6),
          Text(Fmt.ago(a.createdAt), style: AppText.small.copyWith(fontSize: 11.5)),
          if (canEdit && expanded)
            PopupMenuButton<String>(
              padding: EdgeInsets.zero,
              icon: Icon(Icons.more_horiz_rounded, size: 20, color: AppColors.muted),
              onSelected: (v) async {
                if (v == 'pin') {
                  guarded(context, () {
                    a.pinned = !a.pinned;
                    try {
                      store.saveAnnouncement(a);
                    } catch (_) {
                      a.pinned = !a.pinned;
                      rethrow;
                    }
                  });
                } else {
                  final ok = await confirm(context,
                      title: 'Delete notice?', message: a.title, confirmLabel: 'Delete', destructive: true);
                  if (ok && context.mounted) guarded(context, () => store.deleteAnnouncement(a));
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'pin', child: Text(a.pinned ? 'Unpin' : 'Pin to top')),
                const PopupMenuItem(value: 'del', child: Text('Delete')),
              ],
            ),
        ]),
        const SizedBox(height: 10),
        Text(a.title, style: AppText.heading),
        const SizedBox(height: 4),
        Text(a.body,
            style: AppText.body,
            maxLines: expanded ? null : 2,
            overflow: expanded ? null : TextOverflow.ellipsis),
        if (event != null && !inEvent) ...[
          const SizedBox(height: 10),
          InkWell(
            borderRadius: BorderRadius.circular(100),
            onTap: () => push(context, EventDetailScreen(eventId: event.id)),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(color: AppColors.brandTint, borderRadius: BorderRadius.circular(100)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.event_rounded, size: 16, color: AppColors.brand),
                const SizedBox(width: 6),
                Flexible(
                  child: Text('${event.title} · ${Fmt.day(event.startAt)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.small.copyWith(color: AppColors.brand, fontWeight: FontWeight.w700)),
                ),
                const SizedBox(width: 4),
                Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.brand),
              ]),
            ),
          ),
        ],
      ]),
    );
  }
}

class AnnouncementFormScreen extends StatefulWidget {
  final String? societyId;
  final String? eventId;
  const AnnouncementFormScreen({super.key, this.societyId, this.eventId});
  @override
  State<AnnouncementFormScreen> createState() => _AnnouncementFormScreenState();
}

class _AnnouncementFormScreenState extends State<AnnouncementFormScreen> {
  final _t = TextEditingController();
  final _b = TextEditingController();
  bool _pin = false;

  @override
  void dispose() {
    _t.dispose();
    _b.dispose();
    super.dispose();
  }

  void _post() {
    if (_t.text.trim().length < 4 || _b.text.trim().length < 10) {
      toast(context, 'Add a title and a few lines of detail', error: true);
      return;
    }
    final store = context.read<AppStore>();
    final ok = guarded(
      context,
      () => store.saveAnnouncement(Announcement(
        id: store.newId('n'),
        societyId: widget.societyId,
        eventId: widget.eventId,
        title: _t.text.trim(),
        body: _b.text.trim(),
        authorId: store.currentUser!.id,
        createdAt: DateTime.now(),
        pinned: _pin,
      )),
      success: widget.eventId == null ? 'Notice posted' : 'Update posted',
    );
    if (ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.eventId == null ? 'New notice' : 'Event update')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
        Text(
            widget.eventId != null
                ? 'Shown on "${context.read<AppStore>().eventById(widget.eventId)?.title ?? 'the event'}" and sent to everyone registered.'
                : widget.societyId == null
                    ? 'Visible to everyone on campus.'
                    : 'Visible to your members.',
            style: AppText.body),
        const FieldLabel('Title'),
        TextField(controller: _t, maxLength: 120, decoration: const InputDecoration(hintText: 'Short and specific')),
        const FieldLabel('Details'),
        TextField(controller: _b, maxLines: 6, decoration: const InputDecoration(hintText: 'What, when, where')),
        const SizedBox(height: 10),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _pin,
          onChanged: (v) => setState(() => _pin = v),
          title: Text('Pin to top', style: AppText.bodyStrong),
          subtitle: Text('Use for deadlines and important rules', style: AppText.small),
        ),
        const SizedBox(height: 16),
        FilledButton(onPressed: _post, child: const Text('Post notice')),
      ]),
    );
  }
}
