import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/logo.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../services/exports.dart';

/// Adds the official societies and makes a login for each one that has none.
class SocietySetupScreen extends StatefulWidget {
  const SocietySetupScreen({super.key});
  @override
  State<SocietySetupScreen> createState() => _SocietySetupScreenState();
}

class _SocietySetupScreenState extends State<SocietySetupScreen> {
  final _made = <NewLogin>[];
  bool _busy = false;
  bool _saved = false;
  int _done = 0, _total = 0;
  String? _error;

  Future<void> _run(Future<void> Function(AppStore s) job) async {
    setState(() {
      _busy = true;
      _error = null;
      _done = _total = 0;
    });
    try {
      await job(context.read<AppStore>());
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _busy = false);
  }

  void _add() => _run((s) async {
    final n = await s.addCatalogSocieties();
    if (mounted) toast(context, n == 1 ? '1 society added' : '$n societies added');
  });

  void _accounts() => _run(
    (s) => s.createSocietyLogins(
      onEach: (login, done, total) {
        if (!mounted) return;
        setState(() {
          _made.add(login);
          _saved = false;
          _done = done;
          _total = total;
        });
      },
    ),
  );

  Future<void> _share() async {
    String q(String v) => '"${v.replaceAll('"', '""')}"';
    final csv = [
      'Society,Email,Password',
      for (final l in _made) '${q(l.society)},${q(l.email)},${q(l.password)}',
    ].join('\r\n');
    await Exports.shareCsv(context, csv, 'loopair-society-logins.csv');
    if (mounted) setState(() => _saved = true);
  }

  Future<void> _leave() async {
    if (_busy) {
      toast(context, 'Please wait, accounts are still being made', error: true);
      return;
    }
    final ok = await confirm(
      context,
      title: 'Leave without the passwords?',
      message:
          'They are not shown again. You can still set a new password for any account under Accounts.',
      confirmLabel: 'Leave',
      destructive: true,
    );
    if (ok && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final missing = store.missingCatalogSocieties.length;
    final noLogin = store.societiesWithoutAccount.length;
    return PopScope(
      canPop: !_busy && (_made.isEmpty || _saved),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Set up societies')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
          children: [
            _Step(
              number: 1,
              done: missing == 0,
              title: missing == 0 ? 'All official societies are added' : 'Add $missing official societies',
              text: 'From the Directorate of Student Affairs list. Societies you already have stay as they are.',
              action: 'Add societies',
              onTap: _busy || missing == 0 ? null : _add,
            ),
            const SizedBox(height: 12),
            _Step(
              number: 2,
              done: missing == 0 && noLogin == 0,
              title: noLogin == 0 ? 'Every society has an account' : 'Make accounts for $noLogin societies',
              text:
                  'Each gets its own email and a strong password. The email is only a login name; you can '
                  'change it to a real address under Accounts.',
              action: 'Make accounts',
              onTap: _busy || noLogin == 0 ? null : _accounts,
            ),
            if (_busy) ...[
              const SizedBox(height: 28),
              const Center(child: LoopSpinner(width: 84)),
              const SizedBox(height: 14),
              Text(
                _total == 0 ? 'Working…' : '$_done of $_total accounts made. Keep this page open.',
                textAlign: TextAlign.center,
                style: AppText.body,
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 16),
              ErrorPanel('$_error\nWhat was finished is kept. Tap again to continue.'),
            ],
            if (_made.isNotEmpty) ...[
              const SizedBox(height: 26),
              Text('${_made.length} new logins', style: AppText.title),
              const SizedBox(height: 4),
              Text('Save this list now. Passwords cannot be shown again later.', style: AppText.body),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: _busy ? null : _share,
                icon: const Icon(Icons.ios_share_rounded, size: 18),
                label: const Text('Save or share the list'),
              ),
              const SizedBox(height: 14),
              GroupCard(
                children: [
                  for (final l in _made)
                    ListRow(
                      title: l.society,
                      subtitle: '${l.email}\n${l.password}',
                      trailing: IconButton(
                        tooltip: 'Copy this login',
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        onPressed: () {
                          Clipboard.setData(
                            ClipboardData(
                              text:
                                  'LoopAir sign-in for ${l.society}\nEmail: ${l.email}\nPassword: ${l.password}',
                            ),
                          );
                          toast(context, 'Copied');
                        },
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Step extends StatelessWidget {
  final int number;
  final bool done;
  final String title, text, action;
  final VoidCallback? onTap;
  const _Step({
    required this.number,
    required this.done,
    required this.title,
    required this.text,
    required this.action,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: done ? AppColors.successTint : AppColors.brandTint,
                shape: BoxShape.circle,
              ),
              child: done
                  ? Icon(Icons.check_rounded, color: AppColors.success, size: 20)
                  : Text('$number', style: AppText.bodyStrong.copyWith(color: AppColors.brand)),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(title, style: AppText.heading)),
          ],
        ),
        const SizedBox(height: 10),
        Text(text, style: AppText.body),
        if (!done) ...[
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton(onPressed: onTap, child: Text(action)),
          ),
        ],
      ],
    ),
  );
}
