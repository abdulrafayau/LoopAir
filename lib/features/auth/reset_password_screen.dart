import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../services/security.dart';
import 'login_screen.dart';
import 'register_screen.dart' show PasswordChecklist;

/// Two steps: ask for the email, then set a new password using either the
/// code from that email or its link ([fromLink], opened through
/// `loopair://reset`).
class ResetPasswordScreen extends StatefulWidget {
  final String email;
  final bool fromLink;
  const ResetPasswordScreen({super.key, this.email = '', this.fromLink = false});
  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  late final _email = TextEditingController(text: widget.email);
  final _code = TextEditingController();
  final _pw = TextEditingController();
  final _pw2 = TextEditingController();
  late bool _sent = widget.fromLink;
  bool _busy = false;
  bool _obscure = true;
  String? _error;
  int _wait = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _pw.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _timer?.cancel();
    for (final c in [_email, _code, _pw, _pw2]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _run(Future<String?> Function() job, VoidCallback onOk) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    final err = await job();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = err;
    });
    if (err == null) onOk();
  }

  void _send() => _run(() => context.read<AppStore>().requestPasswordReset(_email.text), () {
    setState(() {
      _sent = true;
      _wait = 60;
    });
    _timer?.cancel();
    _timer = Timer.periodic(Duration(seconds: 1), (t) {
      if (!mounted || _wait <= 1) t.cancel();
      if (mounted) setState(() => _wait--);
    });
  });

  void _save() {
    String? problem;
    if (!widget.fromLink && !RegExp(r'^\d{6,10}$').hasMatch(_code.text.trim())) {
      problem = 'Enter the code from the email';
    } else if (!PasswordPolicy.ok(_pw.text)) {
      problem = 'Password does not meet the requirements';
    } else if (_pw.text != _pw2.text) {
      problem = 'The two passwords do not match';
    }
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    _run(
      () => context.read<AppStore>().completePasswordReset(
        email: widget.fromLink ? null : _email.text,
        code: widget.fromLink ? null : _code.text,
        password: _pw.text,
      ),
      () {
        toast(context, 'Password changed. Sign in with the new one.');
        Navigator.of(context)
            .pushAndRemoveUntil(MaterialPageRoute(builder: (_) => LoginScreen()), (_) => false);
      },
    );
  }

  /// Opened by the email link there is no page below, and the link has signed
  /// this phone in: leave that state on the way back to the login screen.
  Future<void> _cancel() async {
    await context.read<AppStore>().logout();
    if (!mounted) return;
    Navigator.of(context)
        .pushAndRemoveUntil(MaterialPageRoute(builder: (_) => LoginScreen()), (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    final root = ModalRoute.of(context)?.isFirst ?? false;
    return PopScope(
      canPop: !root,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancel();
      },
      child: Scaffold(
        appBar: AppBar(leading: root ? BackButton(onPressed: _cancel) : null),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                Headline(_sent ? 'Choose a new\n' : 'Reset your\n', 'password', size: 28),
                const SizedBox(height: 10),
                Text(
                  widget.fromLink
                      ? 'Your link worked. Set a new password to finish.'
                      : _sent
                      ? 'If ${_email.text.trim()} has an account, an email is on its way. Open its link '
                            'on this phone, or type the code here if the email shows one.'
                      : 'Enter your university email and we will send you a reset email.',
                  style: AppText.body,
                ),
                const SizedBox(height: 20),
                if (!_sent)
                  TextField(
                    controller: _email,
                    autofocus: widget.email.isEmpty,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    onSubmitted: (_) => _busy ? null : _send(),
                    decoration: const InputDecoration(
                      hintText: 'University email',
                      prefixIcon: Icon(Icons.alternate_email_rounded, size: 20),
                    ),
                  )
                else ...[
                  if (!widget.fromLink) ...[
                    TextField(
                      controller: _code,
                      keyboardType: TextInputType.number,
                      maxLength: 10,
                      textAlign: TextAlign.center,
                      autofillHints: const [AutofillHints.oneTimeCode],
                      style: AppText.mono.copyWith(fontSize: 24, letterSpacing: 8),
                      decoration: const InputDecoration(counterText: '', hintText: 'Code'),
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextField(
                    controller: _pw,
                    obscureText: _obscure,
                    autofillHints: const [AutofillHints.newPassword],
                    decoration: InputDecoration(
                      hintText: 'New password',
                      prefixIcon: const Icon(Icons.lock_outline_rounded, size: 20),
                      suffixIcon: IconButton(
                        tooltip: _obscure ? 'Show password' : 'Hide password',
                        icon: Icon(
                          _obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                          size: 20,
                        ),
                        onPressed: () => setState(() => _obscure = !_obscure),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _pw2,
                    obscureText: _obscure,
                    decoration: const InputDecoration(
                      hintText: 'Repeat new password',
                      prefixIcon: Icon(Icons.lock_outline_rounded, size: 20),
                    ),
                  ),
                  const SizedBox(height: 12),
                  PasswordChecklist(_pw.text),
                ],
                ErrorPanel(_error),
                const SizedBox(height: 20),
                BusyButton(
                  busy: _busy,
                  label: _sent ? 'Save new password' : 'Send reset email',
                  onPressed: _sent ? _save : _send,
                ),
                if (_sent && !widget.fromLink)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: TextButton(
                      onPressed: _busy || _wait > 0 ? null : _send,
                      child: Text(_wait > 0 ? 'Send again in ${_wait}s' : 'Send the email again'),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
