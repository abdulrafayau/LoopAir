import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../data/models.dart';
import '../announcements/announcements_screen.dart';
import '../events/event_detail_screen.dart';
import '../lost_found/lost_found_screen.dart';
import '../societies/society_detail_screen.dart';

/// One search box for everything the signed-in person can see.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  void _use(String s) => setState(() {
        _q.text = s;
        _q.selection = TextSelection.collapsed(offset: s.length);
      });

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final u = store.currentUser;
    if (u == null) return Scaffold();

    // Every word has to appear somewhere, so "seerah auditorium" works.
    final words = _q.text.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    bool hit(List<String?> fields) {
      final hay = fields.whereType<String>().join(' ').toLowerCase();
      return words.every(hay.contains);
    }

    final events = words.isEmpty
        ? <CampusEvent>[]
        : store.visibleEvents
            .where((e) => hit([
                  e.title,
                  e.venue,
                  e.kind.label,
                  store.societyById(e.societyId)?.name,
                  store.societyById(e.societyId)?.shortName
                ]))
            .toList()
      ..sort((a, b) => b.startAt.compareTo(a.startAt));
    final socs = words.isEmpty
        ? <Society>[]
        : store.activeSocieties.where((s) => hit([s.name, s.shortName, s.category])).toList();
    final notes = words.isEmpty
        ? <Announcement>[]
        : store.announcementsFor(u).where((a) => hit([a.title, a.body])).toList();
    final lost = words.isEmpty
        ? <LostItem>[]
        : store.lostItems
            .where((i) =>
                i.status == LostStatus.open && hit([i.title, i.description, i.location, i.category]))
            .toList();
    final total = events.length + socs.length + notes.length + lost.length;

    List<Widget> group(String title, List<Widget> rows) => rows.isEmpty
        ? []
        : [
            SectionHeader('$title · ${rows.length}', padding: EdgeInsets.fromLTRB(20, 18, 20, 10)),
            Padding(padding: AppSpace.page, child: GroupCard(children: rows.take(6).toList())),
          ];

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Padding(
          padding: EdgeInsets.only(right: 16),
          child: TextField(
            controller: _q,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Events, societies, notices, lost items',
              contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 11),
              suffixIcon: _q.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear',
                      icon: Icon(Icons.close_rounded, size: 20),
                      onPressed: () => _use('')),
            ),
          ),
        ),
        toolbarHeight: 68,
      ),
      body: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.only(bottom: 32),
          children: [
            if (words.isEmpty) ...[
              SectionHeader('Try', padding: EdgeInsets.fromLTRB(20, 18, 20, 10)),
              Padding(
                padding: AppSpace.page,
                child: Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final s in [
                    'Seminar',
                    'Workshop',
                    ...store.activeSocieties.take(3).map((s) => s.shortName),
                    ...campusVenues.take(2).map((v) => v.name),
                  ])
                    ActionChip(label: Text(s), onPressed: () => _use(s)),
                ]),
              ),
            ] else if (total == 0)
              EmptyState(
                  icon: Icons.search_off_rounded,
                  title: 'Nothing for "${_q.text.trim()}"',
                  message: 'Check the spelling, or try a venue or a society name.'),
            ...group('Events', [
              for (final e in events)
                ListRow(
                    leading: SocietyAvatar(store.societyById(e.societyId), size: 40),
                    title: e.title,
                    subtitle: '${Fmt.day(e.startAt)} · ${e.venue}',
                    showChevron: true,
                    onTap: () => push(context, EventDetailScreen(eventId: e.id))),
            ]),
            ...group('Societies', [
              for (final s in socs)
                ListRow(
                    leading: SocietyAvatar(s, size: 40),
                    title: s.shortName,
                    subtitle: s.name,
                    showChevron: true,
                    onTap: () => push(context, SocietyDetailScreen(societyId: s.id))),
            ]),
            ...group('Notices', [
              for (final a in notes)
                ListRow(
                    leading: IconBadge(Icons.campaign_outlined,
                        bg: AppColors.sage, fg: AppColors.sageInk, size: 40),
                    title: a.title,
                    subtitle: a.body,
                    showChevron: true,
                    onTap: () => push(context, AnnouncementsScreen())),
            ]),
            ...group('Lost & found', [
              for (final i in lost)
                ListRow(
                    leading: IconBadge(LostItem.iconFor(i.category),
                        bg: AppColors.butter, fg: AppColors.butterInk, size: 40),
                    title: i.title,
                    subtitle: '${i.type == LostType.lost ? 'Lost' : 'Found'} · ${i.location}',
                    showChevron: true,
                    onTap: () => push(context, LostFoundScreen())),
            ]),
          ]),
    );
  }
}
