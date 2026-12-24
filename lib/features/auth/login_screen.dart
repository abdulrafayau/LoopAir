import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/back.dart';
import '../../core/logo.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../data/models.dart';
import '../profile/about_screen.dart';
import '../shell/home_shell.dart';
import '../verify/verify_slip_screen.dart';
import 'register_screen.dart';
import 'reset_password_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _email = TextEditingController();
  final _pw = TextEditingController();
  final _form = GlobalKey<FormState>();
  bool _obscure = true;
  bool _busy = false;
  String? _error;

  /// Only offered by the offline demo build: these accounts exist in its
  /// seed data. A build connected to the real database never shows them.
  // A closure, not a list: the colours are read again in each mode.
  // ignore: prefer_function_declarations_over_variables
  static final _demo = () => [
    (
      UserRole.student,
      'Student',
      'student@au.edu.pk',
      'student123',
      Icons.school_outlined,
      AppColors.sky,
      AppColors.skyInk,
    ),
    (
      UserRole.faculty,
      'Faculty',
      'faculty@au.edu.pk',
      'faculty123',
      Icons.verified_user_outlined,
      AppColors.sage,
      AppColors.sageInk,
    ),
    (
      UserRole.society,
      'Society',
      'seerah@au.edu.pk',
      'society123',
      Icons.groups_outlined,
      AppColors.butter,
      AppColors.butterInk,
    ),
    (
      UserRole.admin,
      'Admin',
      'dev@loopair.app',
      'admin123',
      Icons.admin_panel_settings_outlined,
      AppColors.lavender,
      AppColors.lavenderInk,
    ),
  ];

  @override
  void dispose() {
    _email.dispose();
    _pw.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    // let the spinner paint before the hash check
    await Future.delayed(Duration(milliseconds: 60));
    if (!mounted) return;
    final err = await context.read<AppStore>().login(_email.text, _pw.text);
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _busy = false;
        _error = err;
      });
      return;
    }
    Navigator.of(context)
        .pushAndRemoveUntil(MaterialPageRoute(builder: (_) => HomeShell()), (_) => false);
  }

  Future<void> _resend() async {
    final err = await context.read<AppStore>().resendConfirmation(_email.text);
    if (mounted) toast(context, err ?? 'Confirmation email sent', error: err != null);
  }

  void _fill(String e, String p) => setState(() {
    _email.text = e;
    _pw.text = p;
    _error = null;
  });

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final store = context.read<AppStore>();
    return ExitGuard(
      child: Scaffold(
        body: AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light,
          child: SingleChildScrollView(
            child: Column(
              children: [
                // ---- hero
                Container(
                  color: AppColors.navy,
                  padding: EdgeInsets.fromLTRB(24, top + 16, 16, 36),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          LoopAirLogo(width: 148, dark: true),
                          Spacer(),
                          TextButton(
                            onPressed: () => push(context, AboutScreen()),
                            style: TextButton.styleFrom(foregroundColor: Colors.white70),
                            child: Text('About'),
                          ),
                        ],
                      ),
                      SizedBox(height: 36),
                      Headline('Welcome\n', 'back', color: Colors.white, size: 32),
                      SizedBox(height: 10),
                      Text(
                        'Check in to seminars, get meetings verified and keep every attendance record in one place.',
                        style: AppText.body.copyWith(color: Colors.white60),
                      ),
                    ],
                  ),
                ),
                // ---- sheet
                ColoredBox(
                  color: AppColors.navy,
                  child: Container(
                    height: 32,
                    decoration: BoxDecoration(
                      color: AppColors.canvas,
                      borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
                    ),
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: 460),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(20, 4, 20, 28),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Form(
                              key: _form,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  TextFormField(
                                    controller: _email,
                                    keyboardType: TextInputType.emailAddress,
                                    autofillHints: const [AutofillHints.email],
                                    textInputAction: TextInputAction.next,
                                    decoration: const InputDecoration(
                                      hintText: 'University email',
                                      prefixIcon: Icon(Icons.alternate_email_rounded, size: 20),
                                    ),
                                    validator: (v) => (v == null || !v.contains('@'))
                                        ? 'Enter a valid email address'
                                        : null,
                                  ),
                                  SizedBox(height: 12),
                                  TextFormField(
                                    controller: _pw,
                                    obscureText: _obscure,
                                    autofillHints: const [AutofillHints.password],
                                    onFieldSubmitted: (_) => _submit(),
                                    decoration: InputDecoration(
                                      hintText: 'Password',
                                      prefixIcon: const Icon(Icons.lock_outline_rounded, size: 20),
                                      suffixIcon: IconButton(
                                        tooltip: _obscure ? 'Show password' : 'Hide password',
                                        icon: Icon(
                                          _obscure
                                              ? Icons.visibility_outlined
                                              : Icons.visibility_off_outlined,
                                          size: 20,
                                        ),
                                        onPressed: () => setState(() => _obscure = !_obscure),
                                      ),
                                    ),
                                    validator: (v) => (v == null || v.isEmpty) ? 'Enter your password' : null,
                                  ),
                                  Align(
                                    alignment: Alignment.centerRight,
                                    child: TextButton(
                                      onPressed: () =>
                                          push(context, ResetPasswordScreen(email: _email.text.trim())),
                                      child: Text(
                                        'Forgot password?',
                                        style: AppText.small.copyWith(color: AppColors.brand),
                                      ),
                                    ),
                                  ),
                                  ErrorPanel(_error ?? store.signedOutReason),
                                  if (_error?.contains('confirm your email') ?? false)
                                    TextButton(
                                      onPressed: _resend,
                                      child: const Text('Send the confirmation email again'),
                                    ),
                                  SizedBox(height: 10),
                                  BusyButton(busy: _busy, label: 'Sign in', onPressed: _submit),
                                ],
                              ),
                            ),
                            SizedBox(height: 14),
                            Wrap(
                              alignment: WrapAlignment.center,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text('New here?', style: AppText.body),
                                TextButton(
                                  onPressed: () => push(context, RegisterScreen()),
                                  child: const Text('Create an account'),
                                ),
                              ],
                            ),
                            SizedBox(height: 8),
                            AppCard(
                              onTap: () => push(context, VerifySlipScreen()),
                              child: Row(
                                children: [
                                  IconBadge(
                                    Icons.fact_check_outlined,
                                    bg: AppColors.blush,
                                    fg: AppColors.blushInk,
                                  ),
                                  SizedBox(width: 14),
                                  Expanded(
                                    child: _TwoLine(
                                      'Are you an instructor?',
                                      'Verify a student\'s attendance slip',
                                    ),
                                  ),
                                  ArrowDot(color: AppColors.sunken),
                                ],
                              ),
                            ),
                            if (!store.isCloud) ...[
                              const SizedBox(height: 28),
                              Text('Try a demo account', style: AppText.heading),
                              const SizedBox(height: 4),
                              Text('Tap a role to fill the form.', style: AppText.small),
                              const SizedBox(height: 12),
                              GridView.count(
                                padding: EdgeInsets.zero,
                                crossAxisCount: 2,
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                mainAxisSpacing: 10,
                                crossAxisSpacing: 10,
                                childAspectRatio: 2.3,
                                children: [
                                  for (final d in _demo())
                                    Material(
                                      color: d.$6,
                                      borderRadius: BorderRadius.circular(18),
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(18),
                                        onTap: () => _fill(d.$3, d.$4),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(horizontal: 14),
                                          child: Row(
                                            children: [
                                              Icon(d.$5, color: d.$7, size: 22),
                                              const SizedBox(width: 10),
                                              Expanded(
                                                child: Text(
                                                  d.$2,
                                                  style: AppText.bodyStrong.copyWith(color: AppColors.ink),
                                                ),
                                              ),
                                              Icon(Icons.north_east_rounded, size: 16, color: d.$7),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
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

class _TwoLine extends StatelessWidget {
  final String a, b;
  const _TwoLine(this.a, this.b);
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(a, style: AppText.bodyStrong),
      Text(b, style: AppText.small),
    ],
  );
}
