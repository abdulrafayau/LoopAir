import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../data/cloud_sync.dart';
import '../../data/models.dart';
import '../../services/security.dart';

/// Shows the key someone needs to become the focal person (or the society
/// account) of [society]. It works once, for 24 hours, then changes by itself.
class GuardianKeyCard extends StatefulWidget {
  final Society society;
  final UserRole kind;
  const GuardianKeyCard({super.key, required this.society, required this.kind});
  @override
  State<GuardianKeyCard> createState() => _GuardianKeyCardState();
}

class _GuardianKeyCardState extends State<GuardianKeyCard> {
  GuardianKey? _key;
  String? _error;
  Timer? _tick;
  late String? _holderId = _holder;

  String? get _holder =>
      widget.kind == UserRole.faculty ? widget.society.focalFacultyId : widget.society.accountUserId;
  String get _post => widget.kind == UserRole.faculty ? 'focal person' : 'society account';

  @override
  void initState() {
    super.initState();
    _load();
    _tick = Timer.periodic(const Duration(seconds: 20), (_) {
      final until = _key?.expiresAt;
      if (until != null && !until.isAfter(DateTime.now())) {
        _load();
      } else if (mounted && _key?.code != null) {
        setState(() {}); // time left
      }
    });
  }

  @override
  void didUpdateWidget(GuardianKeyCard old) {
    super.didUpdateWidget(old);
    if (_holder != _holderId || old.society.id != widget.society.id) {
      _holderId = _holder;
      _load();
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final k = await context.read<AppStore>().guardianKey(widget.society, widget.kind);
      if (mounted) {
        setState(() {
          _key = k;
          _error = null;
        });
      }
    } on PermissionDenied catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  static String _left(Duration d) =>
      d.inHours > 0 ? '${d.inHours} h ${d.inMinutes % 60} min' : '${d.inMinutes.clamp(1, 59)} min';

  @override
  Widget build(BuildContext context) {
    final k = _key;
    if (_error != null || k == null || k.holder != null) {
      return AppCard(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            IconBadge(
              k?.holder != null ? Icons.verified_user_outlined : Icons.key_rounded,
              bg: AppColors.sage,
              fg: AppColors.sageInk,
              size: 42,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _error == null && k?.holder != null ? k!.holder! : 'Guardian key',
                    style: AppText.bodyStrong,
                  ),
                  Text(
                    _error ??
                        (k == null
                            ? 'Getting today\'s key…'
                            : Perm.isAdmin(context.read<AppStore>().currentUser)
                            ? 'Current $_post'
                            : 'Current $_post. Only the administrator can change this.'),
                    style: AppText.small,
                  ),
                ],
              ),
            ),
            if (_error != null)
              IconButton(tooltip: 'Try again', onPressed: _load, icon: const Icon(Icons.refresh_rounded)),
          ],
        ),
      );
    }

    final left = k.expiresAt!.difference(DateTime.now());
    final code = GuardianKey.pretty(k.code!);
    return AppCard(
      color: AppColors.navy,
      padding: const EdgeInsets.fromLTRB(20, 16, 12, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.key_rounded, color: Colors.white70, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Guardian key for the $_post',
                  style: AppText.small.copyWith(color: Colors.white70, fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                tooltip: 'Copy key',
                icon: const Icon(Icons.copy_rounded, color: Colors.white, size: 20),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: code));
                  toast(context, 'Key copied');
                },
              ),
            ],
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Semantics(
              label: 'Key ${k.code!.split('').join(' ')}',
              excludeSemantics: true,
              child: Text(
                code,
                style: AppText.mono.copyWith(
                  color: Colors.white,
                  fontSize: 32,
                  letterSpacing: 4,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: (left.inSeconds / GuardianKey.life.inSeconds).clamp(0.0, 1.0),
                minHeight: 6,
                backgroundColor: Colors.white12,
                color: AppColors.onNavyMuted,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Changes in ${_left(left)}. Works once: they choose '
            '"Create an account", then "${widget.kind == UserRole.faculty ? 'Focal person' : 'Society'}".',
            style: AppText.small.copyWith(color: Colors.white70),
          ),
        ],
      ),
    );
  }
}

/// For someone who signed up first and got their key later.
Future<void> showUseKeyDialog(BuildContext context) => showDialog<void>(
  context: context,
  builder: (_) => const _UseKeyDialog(),
);

class _UseKeyDialog extends StatefulWidget {
  const _UseKeyDialog();
  @override
  State<_UseKeyDialog> createState() => _UseKeyDialogState();
}

class _UseKeyDialogState extends State<_UseKeyDialog> {
  final _c = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _use() async {
    if (GuardianKey.clean(_c.text).length != 8) {
      setState(() => _error = 'A key has 8 characters');
      return;
    }
    setState(() => _busy = true);
    try {
      await context.read<AppStore>().claimGuardianKey(_c.text);
      if (!mounted) return;
      Navigator.pop(context);
    } on PermissionDenied catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Enter your guardian key'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'This turns your account into the focal person or society account of one society.',
          style: AppText.body,
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _c,
          autofocus: true,
          autocorrect: false,
          enableSuggestions: false,
          textCapitalization: TextCapitalization.characters,
          style: AppText.mono.copyWith(fontSize: 18, letterSpacing: 2),
          decoration: InputDecoration(hintText: 'XXXX-XXXX', errorText: _error, errorMaxLines: 3),
        ),
      ],
    ),
    actions: [
      TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: _busy ? null : _use, child: Text(_busy ? 'Checking…' : 'Use key')),
    ],
  );
}
