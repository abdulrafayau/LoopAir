import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../data/models.dart';
import '../../services/exports.dart';
import '../../services/security.dart';
import '../attendance/my_attendance_screen.dart';
import '../attendance/slip_screen.dart';

class AttendeesScreen extends StatefulWidget {
  final String eventId;
  const AttendeesScreen({super.key, required this.eventId});
  @override
  State<AttendeesScreen> createState() => _AttendeesScreenState();
}

class _AttendeesScreenState extends State<AttendeesScreen> {
  String _filter = 'All';

  void _export(BuildContext anchor, AppStore store, CampusEvent e, List<AttendanceRecord> recs) {
    showActionSheet(context, title: 'Export ${Fmt.count(recs.length, 'record')}', message: e.title, actions: [
      SheetAction(
          'PDF attendance sheet',
          () => guardedAsync(
              anchor,
              () => Exports.sharePdf(anchor, Exports.attendanceSheet(store, e),
                  Exports.fileName('attendance ${e.title}', 'pdf')))),
      SheetAction(
          'CSV for Excel or Sheets',
          () => guardedAsync(
              anchor,
              () => Exports.shareCsv(anchor, Exports.attendanceCsv(store, recs),
                  Exports.fileName('attendance ${e.title}', 'csv')))),
    ]);
  }

  Future<void> _reject(AppStore store, AttendanceRecord r) async {
    final c = TextEditingController();
    final note = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('Reject attendance'),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Reason (shown to the student)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.dangerSolid),
            onPressed: () => Navigator.pop(d, c.text.trim()),
            child: const Text('Reject'),
          ),
        ],
      ),
    );
    if (note == null || !mounted) return;
    guarded(context, () => store.review(r, false, note: note.isEmpty ? 'Not present at roll call' : note),
        success: 'Marked as not present');
  }

  Future<void> _addManual(AppStore store, CampusEvent e) async {
    final students = store.users
        .where((u) => u.role == UserRole.student && store.recordFor(e.id, u.id) == null)
        .toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    final picked = await showModalBottomSheet<AppUser>(
      context: context,
      isScrollControlled: true,
      builder: (c) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        builder: (_, sc) => ListView(controller: sc, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text('Add a student manually', style: AppText.title),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Text('For students without a phone. Recorded as "Added by staff" and verified.',
                style: AppText.small),
          ),
          for (final u in students)
            ListRow(
              leading: UserAvatar(u, size: 38),
              title: u.name,
              subtitle: '${u.regNo} · ${u.department}',
              onTap: () => Navigator.pop(c, u),
            ),
        ]),
      ),
    );
    if (picked == null || !mounted) return;
    guarded(context, () => store.addManualAttendance(e, picked), success: '${picked.name} added');
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final e = store.eventById(widget.eventId);
    if (e == null) return Scaffold(body: Center(child: Text('Event removed')));
    final u = store.currentUser!;
    final canVerify = Perm.verifyAttendance(u, e);
    final all = store.recordsForEvent(e.id);
    bool toDecide(AttendanceRecord r) => r.toDecide(e);
    final pending = all.where(toDecide).toList();
    final clean = pending.where((r) => r.status == AttendanceStatus.pending && r.flags.isEmpty).toList();
    final list = all.where((r) => switch (_filter) {
          'Pending' => toDecide(r),
          'Inside' => r.insideAt(e),
          'No leave' => r.missedLeave(e),
          'Flagged' => r.flags.isNotEmpty,
          'Verified' => r.status == AttendanceStatus.verified,
          _ => true,
        }).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text('Attendees'),
        actions: [
          Builder(
            builder: (c) => IconButton(
              tooltip: 'Export',
              icon: const Icon(Icons.ios_share_rounded),
              onPressed: all.isEmpty ? null : () => _export(c, store, e, all),
            ),
          ),
          if (canVerify)
            IconButton(
              tooltip: 'Add manually',
              icon: const Icon(Icons.person_add_alt_1_outlined),
              onPressed: () => _addManual(store, e),
            ),
        ],
      ),
      body: RevealList(padding: EdgeInsets.only(bottom: 40), children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
          child: Text(e.title, style: AppText.title),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          child: Text('${Fmt.range(e.startAt, e.endAt)} · ${e.venue}', style: AppText.small),
        ),
        Padding(
          padding: AppSpace.page,
          child: Row(children: [
            Expanded(child: StatTile(label: 'Total', value: '${all.length}')),
            const SizedBox(width: 10),
            Expanded(
                child: StatTile(
                    label: 'Pending',
                    value: '${pending.length}',
                    tone: pending.isEmpty ? Tone.neutral : Tone.warning)),
            const SizedBox(width: 10),
            Expanded(
                child: StatTile(
                    label: 'Flagged',
                    value: '${all.where((r) => r.flags.isNotEmpty).length}',
                    tone: Tone.danger)),
          ]),
        ),
        if (canVerify && clean.length > 1) ...[
          const SizedBox(height: 12),
          Padding(
            padding: AppSpace.page,
            child: OutlinedButton.icon(
              onPressed: () async {
                final ok = await confirm(context,
                    title: 'Verify ${clean.length} unflagged?',
                    message: 'Flagged records are left for you to check one by one.',
                    confirmLabel: 'Verify');
                if (!ok || !context.mounted) return;
                guarded(context, () {
                  for (final r in clean) {
                    store.review(r, true);
                  }
                }, success: '${clean.length} verified');
              },
              icon: const Icon(Icons.done_all_rounded, size: 20),
              label: const Text('Verify all unflagged'),
            ),
          ),
        ],
        const SizedBox(height: 16),
        FilterChips<String>(
          values: e.isMeeting
              ? const ['All', 'Pending', 'Verified', 'Flagged']
              : e.isPast(DateTime.now())
              ? const ['All', 'No leave', 'Flagged', 'Verified', 'Pending']
              : const ['All', 'Inside', 'Flagged', 'Verified', 'Pending'],
          selected: _filter,
          label: (v) => v,
          onSelected: (v) => setState(() => _filter = v),
        ),
        const SizedBox(height: 12),
        if (list.isEmpty)
          EmptyState(
              icon: Icons.people_outline, title: 'No one here', message: 'Nothing matches this filter.'),
        for (final r in list)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: Column(children: [
              RecordCard(
                record: r,
                showUser: true,
                onTap: () => push(context, SlipScreen(recordId: r.id)),
              ),
              if (canVerify && toDecide(r))
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 44), foregroundColor: AppColors.danger),
                        onPressed: () => _reject(store, r),
                        icon: const Icon(Icons.close_rounded, size: 18),
                        label: const Text('Not present'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 44), backgroundColor: AppColors.successSolid),
                        onPressed: () =>
                            guarded(context, () => store.review(r, true), success: 'Verified'),
                        icon: const Icon(Icons.check_rounded, size: 18),
                        label: const Text('Present'),
                      ),
                    ),
                  ]),
                ),
            ]),
          ),
      ]),
    );
  }
}
