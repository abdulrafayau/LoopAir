import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../data/cloud_sync.dart';
import '../../data/models.dart';
import 'scan_slip_screen.dart';

/// Public page for class instructors: paste a slip code, see if it's real.
/// Solves "the student says they were at a society event during my class".
class VerifySlipScreen extends StatefulWidget {
  const VerifySlipScreen({super.key});
  @override
  State<VerifySlipScreen> createState() => _VerifySlipScreenState();
}

class _VerifySlipScreenState extends State<VerifySlipScreen> {
  final _ctl = TextEditingController();
  SlipVerification? _found;
  bool _searched = false;
  bool _busy = false;

  String? _error;

  Future<void> _scan() async {
    final code = await push<String>(context, ScanSlipScreen());
    if (code == null || !mounted) return;
    _ctl.text = code;
    await _check();
  }

  Future<void> _check() async {
    FocusScope.of(context).unfocus();
    if (_ctl.text.trim().isEmpty) {
      setState(() => _error = 'Enter a slip code first');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _searched = false;
      _found = null;
    });
    final SlipVerification? res;
    try {
      res = await context.read<AppStore>().lookupSlip(_ctl.text);
    } catch (_) {
      // Never report a genuine slip as fake because the network is down.
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not reach the server, so this slip was not checked. Try again.';
        });
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _searched = true;
      _found = res;
    });
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = _found;
    final r = v?.record;
    final valid = r != null &&
        r.status != AttendanceStatus.rejected &&
        (r.status == AttendanceStatus.verified || (!r.isOpen && r.flags.isEmpty));

    return Scaffold(
      appBar: AppBar(),
      body: ListView(padding: EdgeInsets.fromLTRB(20, 0, 20, 32), children: [
        Headline('Verify an\n', 'attendance slip', size: 28),
        const SizedBox(height: 8),
        Text('Students attending society events during class can share a slip code. '
            'Enter it to confirm they were actually there.', style: AppText.body),
        const SizedBox(height: 20),
        TextField(
          controller: _ctl,
          textCapitalization: TextCapitalization.characters,
          style: AppText.mono.copyWith(fontSize: 18, letterSpacing: 2),
          decoration: const InputDecoration(
              hintText: 'LA-XXXX-XXXX', prefixIcon: Icon(Icons.confirmation_number_outlined)),
          maxLength: 14,
          buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
          onSubmitted: (_) => _check(),
        ),
        const SizedBox(height: 12),
        BusyButton(busy: _busy, label: 'Check slip', onPressed: _check),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _busy ? null : _scan,
          icon: const Icon(Icons.qr_code_scanner_rounded, size: 20),
          label: const Text('Scan the slip QR'),
        ),
        ErrorPanel(_error),
        const SizedBox(height: 24),
        if (_searched && v == null)
          AppCard(
            color: AppColors.dangerTint,
            child: Row(children: [
              Icon(Icons.gpp_bad_outlined, color: AppColors.danger),
              const SizedBox(width: 12),
              Expanded(
                child: Text('No slip matches this code. It may be mistyped or not genuine.',
                    style: AppText.body.copyWith(color: AppColors.danger)),
              ),
            ]),
          ),
        if (v != null && r != null)
          AppCard(
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                IconBadge(valid ? Icons.verified_rounded : Icons.report_gmailerrorred_rounded,
                    bg: valid ? AppColors.successTint : AppColors.warningTint,
                    fg: valid ? AppColors.success : AppColors.warning),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(valid ? 'Genuine and valid' : 'Genuine, but not valid for class',
                      style: AppText.heading),
                ),
              ]),
              const SizedBox(height: 12),
              InfoRow(
                  icon: Icons.person_outline,
                  label: 'Student',
                  value: v.studentRegNo == null ? v.studentName : '${v.studentName} · ${v.studentRegNo}'),
              InfoRow(icon: Icons.event_outlined, label: 'Event', value: v.eventTitle),
              InfoRow(
                  icon: Icons.schedule_rounded,
                  label: 'Scheduled',
                  value: Fmt.range(v.eventStartAt, v.eventEndAt)),
              InfoRow(
                  icon: Icons.login_rounded,
                  label: 'Present',
                  value: '${Fmt.time(r.checkInAt)} – ${r.checkOutAt == null ? 'no check-out' : Fmt.time(r.checkOutAt!)}'),
              InfoRow(icon: Icons.info_outline_rounded, label: 'Status', value: r.status.label),
              if (r.flags.isNotEmpty)
                InfoRow(icon: Icons.flag_outlined, label: 'Flags', value: r.flags.join(', ')),
            ]),
          ),
      ]),
    );
  }
}
