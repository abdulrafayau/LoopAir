import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/back.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../data/models.dart';
import 'ad_card.dart';

/// The admin's ad portal: every ad with its state, and "Post an ad".
class AdminAdsScreen extends StatefulWidget {
  const AdminAdsScreen({super.key});
  @override
  State<AdminAdsScreen> createState() => _AdminAdsScreenState();
}

class _AdminAdsScreenState extends State<AdminAdsScreen> {
  String _filter = 'All';

  static Tone _tone(String state) => switch (state) {
        'Running' => Tone.success,
        'Scheduled' => Tone.info,
        'Paused' => Tone.warning,
        _ => Tone.neutral,
      };

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final now = DateTime.now();
    final all = [...store.ads]..sort((a, b) => b.startAt.compareTo(a.startAt));
    final list = _filter == 'All' ? all : all.where((a) => a.stateAt(now) == _filter).toList();
    final running = all.where((a) => a.runningAt(now)).length;

    return Scaffold(
      appBar: AppBar(),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.navy,
        foregroundColor: Colors.white,
        elevation: 0,
        onPressed: () => push(context, const AdFormScreen()),
        icon: Icon(Icons.add_rounded),
        label: Text('Post an ad'),
      ),
      body: RevealList(padding: EdgeInsets.only(bottom: 100), children: [
        const PageHeader(light: 'Ads\n', bold: 'portal'),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 12),
          child: Text(
              running == 0
                  ? 'No ad is running. Users see a running ad as a small card on their home screen that they can close or open.'
                  : '$running running now. Users see it as a small card on their home screen that they can close or open.',
              style: AppText.body),
        ),
        FilterChips<String>(
          values: const ['All', 'Running', 'Scheduled', 'Paused', 'Ended'],
          selected: _filter,
          label: (v) => v,
          onSelected: (v) => setState(() => _filter = v),
        ),
        const SizedBox(height: 12),
        if (list.isEmpty)
          EmptyState(
              icon: Icons.campaign_outlined, title: 'No ads here', message: 'Tap "Post an ad" to run one.'),
        for (final a in list)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: AppCard(
              onTap: () => push(context, AdFormScreen(existing: a)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(a.title, style: AppText.bodyStrong, maxLines: 1, overflow: TextOverflow.ellipsis)),
                  Pill(a.stateAt(now), tone: _tone(a.stateAt(now))),
                ]),
                const SizedBox(height: 4),
                Text('${Fmt.full(a.startAt)} → ${Fmt.full(a.endAt)}', style: AppText.small),
                Text('${a.audience.label} · ${_length(a)}', style: AppText.small),
                const SizedBox(height: 8),
                Row(children: [
                  if (a.stateAt(now) != 'Ended')
                    TextButton.icon(
                      onPressed: () {
                        final copy = Ad.fromJson(a.toJson())..paused = !a.paused;
                        guarded(context, () => store.saveAd(copy), success: copy.paused ? 'Ad paused' : 'Ad resumed');
                      },
                      icon: Icon(a.paused ? Icons.play_arrow_rounded : Icons.pause_rounded, size: 18),
                      label: Text(a.paused ? 'Resume' : 'Pause'),
                    ),
                  if (a.stateAt(now) == 'Running')
                    TextButton.icon(
                      onPressed: () {
                        final copy = Ad.fromJson(a.toJson())..endAt = DateTime.now();
                        guarded(context, () => store.saveAd(copy), success: 'Ad ended');
                      },
                      icon: const Icon(Icons.stop_rounded, size: 18),
                      label: const Text('End now'),
                    ),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Delete ad',
                    icon: Icon(Icons.delete_outline_rounded, color: AppColors.danger),
                    onPressed: () async {
                      final ok = await confirm(context,
                          title: 'Delete this ad?',
                          message: '"${a.title}" will disappear for everyone.',
                          confirmLabel: 'Delete',
                          destructive: true);
                      if (ok && context.mounted) guarded(context, () => store.deleteAd(a), success: 'Ad deleted');
                    },
                  ),
                ]),
              ]),
            ),
          ),
      ]),
    );
  }

  static String _length(Ad a) {
    final d = a.endAt.difference(a.startAt);
    if (d.inDays >= 1) return '${d.inDays} day${d.inDays == 1 ? '' : 's'}${d.inHours % 24 == 0 ? '' : ' ${d.inHours % 24} h'}';
    return '${d.inHours} h';
  }
}

/// Post or edit an ad: words, where Open goes, who sees it, and from when to when.
class AdFormScreen extends StatefulWidget {
  final Ad? existing;
  const AdFormScreen({super.key, this.existing});
  @override
  State<AdFormScreen> createState() => _AdFormScreenState();
}

class _AdFormScreenState extends State<AdFormScreen> {
  final _form = GlobalKey<FormState>();
  late final Ad? _ex = widget.existing;
  late final _title = TextEditingController(text: _ex?.title);
  late final _body = TextEditingController(text: _ex?.body);
  late final _link = TextEditingController(text: _ex?.link);
  late final _cta = TextEditingController(text: _ex?.cta ?? 'Open');
  late final _image = TextEditingController(text: _ex?.imageUrl);
  late AdAudience _audience = _ex?.audience ?? AdAudience.everyone;
  late DateTime _start = _ex?.startAt ?? _roundUp(DateTime.now());
  late DateTime _end = _ex?.endAt ?? _start.add(const Duration(days: 7));

  static const _lengths = [1, 3, 7, 14, 30];

  /// Now, to the minute: a new ad starts straight away unless moved.
  static DateTime _roundUp(DateTime t) => DateTime(t.year, t.month, t.day, t.hour, t.minute);

  @override
  void initState() {
    super.initState();
    for (final c in [_title, _body, _cta, _image]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in [_title, _body, _link, _cta, _image]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<DateTime?> _pick(DateTime initial) async {
    final now = DateTime.now();
    final first = initial.isBefore(now) ? initial : now;
    final d = await showDatePicker(
        context: context,
        initialDate: initial,
        firstDate: DateTime(first.year, first.month, first.day),
        lastDate: now.add(const Duration(days: 400)));
    if (d == null || !mounted) return null;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(initial));
    if (t == null) return null;
    return DateTime(d.year, d.month, d.day, t.hour, t.minute);
  }

  Future<void> _pickStart() async {
    final v = await _pick(_start);
    if (v == null) return;
    final len = _end.difference(_start);
    setState(() {
      _start = v;
      _end = v.add(len);
    });
  }

  Future<void> _pickEnd() async {
    final v = await _pick(_end);
    if (v == null) return;
    if (!v.isAfter(_start)) {
      if (mounted) toast(context, 'The end must be after the start', error: true);
      return;
    }
    setState(() => _end = v);
  }

  String? _url(String? v) {
    final s = (v ?? '').trim();
    if (s.isEmpty) return null;
    final u = Uri.tryParse(s);
    return (u == null || !u.isScheme('https') || u.host.isEmpty) ? 'Use a full https:// link' : null;
  }

  Ad _draft() => Ad(
        id: _ex?.id ?? context.read<AppStore>().newId('ad'),
        title: _title.text.trim(),
        body: _body.text.trim(),
        link: _link.text.trim(),
        cta: _cta.text.trim().isEmpty ? 'Open' : _cta.text.trim(),
        imageUrl: _image.text.trim(),
        audience: _audience,
        startAt: _start,
        endAt: _end,
        paused: _ex?.paused ?? false,
        createdBy: _ex?.createdBy ?? context.read<AppStore>().currentUser!.id,
        createdAt: _ex?.createdAt ?? DateTime.now(),
      );

  void _save() {
    if (!_form.currentState!.validate()) {
      toast(context, 'Please fix the highlighted fields', error: true);
      return;
    }
    if (!_end.isAfter(DateTime.now())) {
      toast(context, 'This ad would already be over. Pick a later end.', error: true);
      return;
    }
    final store = context.read<AppStore>();
    if (guarded(context, () => store.saveAd(_draft()), success: _ex == null ? 'Ad posted' : 'Ad updated')) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final days = _end.difference(_start);
    final picked = days.inMinutes % (24 * 60) == 0 ? days.inDays : -1;
    return Scaffold(
      appBar: AppBar(title: Text(_ex == null ? 'Post an ad' : 'Edit ad')),
      body: GuardedForm(
        formKey: _form,
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
          Text('Preview', style: AppText.small.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          IgnorePointer(child: AdCard(_draft())),
          const FieldLabel('Title'),
          TextFormField(
            controller: _title,
            maxLength: 60,
            decoration: const InputDecoration(hintText: 'e.g. AU Job Fair 2026'),
            validator: (v) => (v ?? '').trim().length < 3 ? 'Give the ad a title' : null,
          ),
          const FieldLabel('Message'),
          TextFormField(
            controller: _body,
            maxLength: 220,
            maxLines: 3,
            decoration: const InputDecoration(hintText: 'One or two lines'),
          ),
          const FieldLabel('Link for "Open" (optional)'),
          TextFormField(
            controller: _link,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(hintText: 'https://…  Empty: Open shows the full ad'),
            validator: _url,
          ),
          const FieldLabel('Button text'),
          TextFormField(controller: _cta, maxLength: 20, decoration: const InputDecoration(hintText: 'Open')),
          const FieldLabel('Picture link (optional)'),
          TextFormField(
            controller: _image,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(hintText: 'https://…/poster.jpg'),
            validator: _url,
          ),
          const FieldLabel('Show to'),
          FilterChips<AdAudience>(
            padding: EdgeInsets.zero,
            values: AdAudience.values,
            selected: _audience,
            label: (v) => v.label,
            onSelected: (v) => setState(() => _audience = v),
          ),
          const FieldLabel('Run for'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final d in _lengths)
              ChoiceChip(
                showCheckmark: false,
                label: Text('$d day${d == 1 ? '' : 's'}',
                    style: AppText.small.copyWith(
                        fontWeight: FontWeight.w700, color: picked == d ? Colors.white : AppColors.ink)),
                selected: picked == d,
                onSelected: (_) => setState(() => _end = _start.add(Duration(days: d))),
              ),
          ]),
          const SizedBox(height: 12),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(children: [
              ListTile(
                leading: const Icon(Icons.play_circle_outline_rounded),
                title: const Text('Starts'),
                subtitle: Text(Fmt.full(_start)),
                trailing: const Icon(Icons.edit_calendar_outlined),
                onTap: _pickStart,
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.stop_circle_outlined),
                title: const Text('Ends'),
                subtitle: Text(Fmt.full(_end)),
                trailing: const Icon(Icons.edit_calendar_outlined),
                onTap: _pickEnd,
              ),
            ]),
          ),
          const SizedBox(height: 8),
          Text(
              'Runs ${days.inDays >= 1 ? '${days.inDays} day${days.inDays == 1 ? '' : 's'}' : '${days.inHours} hours'}'
              '${days.inDays >= 1 && days.inHours % 24 != 0 ? ' ${days.inHours % 24} h' : ''}. '
              'It appears and disappears on its own.',
              style: AppText.small),
          const SizedBox(height: 24),
          FilledButton(onPressed: _save, child: Text(_ex == null ? 'Post ad' : 'Save changes')),
        ]),
      ),
    );
  }
}
