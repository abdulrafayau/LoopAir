import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../data/models.dart';
import 'event_detail_screen.dart';

/// Double-tap on an event: save / unsave it.
void toggleSaveEvent(BuildContext context, CampusEvent e) {
  final saved = context.read<AppStore>().toggleSaved(e);
  HapticFeedback.lightImpact();
  toast(context, saved ? 'Saved "${e.title}"' : 'Removed "${e.title}" from saved',
      icon: saved ? Icons.favorite_rounded : Icons.favorite_border_rounded);
}

/// Long-press on an event: options menu.
Future<void> showEventActions(BuildContext context, CampusEvent e) {
  final store = context.read<AppStore>();
  final u = store.currentUser!;
  final s = store.societyById(e.societyId);
  final registered = e.registeredIds.contains(u.id);
  final canRegister = u.role == UserRole.student && e.status == EventStatus.published && !e.isPast(DateTime.now());
  final canDelete = u.role == UserRole.admin || (u.role == UserRole.society && u.societyId == e.societyId);
  return showActionSheet(context,
      title: e.title,
      message: '${s?.shortName ?? ''} · ${Fmt.day(e.startAt)} · ${Fmt.time(e.startAt)}',
      actions: [
        SheetAction('View details', () => push(context, EventDetailScreen(eventId: e.id))),
        if (canRegister)
          SheetAction(registered ? 'Cancel registration' : 'Register', () {
            final err = store.toggleRegistration(e);
            toast(context, err ?? (registered ? 'Registration cancelled' : 'You\'re registered'),
                error: err != null, icon: err == null ? Icons.event_available_rounded : null);
          }),
        SheetAction(store.isSaved(e) ? 'Remove from saved' : 'Save event', () => toggleSaveEvent(context, e)),
        SheetAction('Copy details', () {
          Clipboard.setData(ClipboardData(
              text: '${e.title}\n${s?.name ?? ''}\n${Fmt.full(e.startAt)} – ${Fmt.time(e.endAt)}\n${e.venue}'));
          toast(context, 'Event details copied', icon: Icons.copy_rounded);
        }),
        if (canDelete)
          SheetAction('Delete event', () async {
            if (!await confirmDelete(context,
                title: 'Delete ${e.title}?',
                message: 'This removes the event with its attendance records and feedback.')) {
              return;
            }
            if (context.mounted) guarded(context, () => store.deleteEvent(e), success: 'Event deleted');
          }, destructive: true),
      ]);
}

/// "Your bag" style sheet: upcoming events the student registered for.
Future<void> showMyRegistrations(BuildContext context) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (c) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.55,
      maxChildSize: 0.9,
      builder: (c, scroll) => Consumer<AppStore>(builder: (c, store, _) {
        final list = store.myRegistrations;
        return Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 8, 8),
            child: Row(children: [
              Expanded(child: Text('Your registrations', style: AppText.title)),
              TextButton(onPressed: () => Navigator.pop(c), child: const Text('Done')),
            ]),
          ),
          Expanded(
            child: list.isEmpty
                ? const EmptyState(
                    icon: Icons.event_seat_outlined,
                    title: 'Nothing booked yet',
                    message: 'Open an event and tap Register to save a seat.')
                : ListView(controller: scroll, padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
                    for (final e in list)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: SwipeToDelete(
                          itemKey: ValueKey('reg_${e.id}'),
                          label: 'Cancel',
                          confirmTitle: 'Cancel registration?',
                          confirmMessage: 'You will lose your seat for ${e.title}.',
                          onDeleted: () {
                            store.toggleRegistration(e);
                            toast(context, 'Registration cancelled');
                          },
                          child: EventTile(e, onTap: () {
                            Navigator.pop(c);
                            push(context, EventDetailScreen(eventId: e.id));
                          }),
                        ),
                      ),
                    Text('Swipe left on an event to cancel your seat.',
                        style: AppText.small, textAlign: TextAlign.center),
                  ]),
          ),
        ]);
      }),
    ),
  );
}
