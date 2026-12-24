import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../data/cloud_sync.dart';
import '../../data/models.dart';
import '../../services/security.dart';
import '../profile/privacy_screen.dart';
import '../shell/home_shell.dart';

final departments = [
  'BS Computer Science',
  'BS Software Engineering',
  'BS Artificial Intelligence',
  'BS Cyber Security',
  'BS Data Science',
  'BE Electrical Engineering',
  'BE Mechatronics',
  'BE Mechanical Engineering',
  'BBA',
  'BS Accounting & Finance',
  'BS Psychology',
  'BS English',
  'Other',
];

class RegisterScreen extends StatefulWidget {
  final UserRole role;
  const RegisterScreen({super.key, this.role = UserRole.student});
  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _reg = TextEditingController();
  final _pw = TextEditingController();
  final _pw2 = TextEditingController();
  final _key = TextEditingController();
  final _facDept = TextEditingController();
  late UserRole _role = widget.role;
  bool get _student => _role == UserRole.student;

  /// Where the typed key leads, or why it does not work.
  KeyInfo? _keyInfo;
  String? _keyError;
  bool _checking = false;
  String _dept = departments.first;
  bool _agree = false;
  bool _obscure = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _pw.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    for (final c in [_name, _email, _reg, _pw, _pw2, _key, _facDept]) {
      c.dispose();
    }
    super.dispose();
  }

  bool _busy = false;

  Future<void> _checkKey(String v) async {
    final code = GuardianKey.clean(v);
    setState(() {
      _keyInfo = null;
      _keyError = null;
    });
    if (code.length != 8) return;
    setState(() => _checking = true);
    KeyInfo? info;
    String? err;
    try {
      info = await context.read<AppStore>().checkGuardianKey(code);
      if (info == null) err = 'This key is wrong, used or expired. Ask for a new one.';
    } on PermissionDenied catch (e) {
      err = e.message;
    }
    // ignore the answer if the key was edited meanwhile
    if (!mounted || GuardianKey.clean(_key.text) != code) return;
    setState(() {
      _checking = false;
      _keyInfo = info;
      _keyError = err;
      if (info != null) _role = info.role; // the key decides
    });
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!_student && _keyInfo == null) {
      setState(() => _keyError ??= 'Enter the 8-character key first');
      return;
    }
    if (!_form.currentState!.validate()) return;
    if (!_agree) {
      setState(() => _error = 'Please accept the privacy policy to continue');
      return;
    }
    setState(() => _busy = true);
    final err = await context.read<AppStore>().register(
      name: _role == UserRole.society ? _keyInfo!.society : _name.text,
      email: _email.text,
      regNo: _reg.text,
      department: _student ? _dept : _facDept.text.trim(),
      password: _pw.text,
      guardianKey: _student ? null : GuardianKey.clean(_key.text),
    );
    if (!mounted) return;
    if (err != null) {
      if (err.startsWith('CONFIRM_EMAIL:')) {
        setState(() => _busy = false);
        await showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text('Confirm your email'),
            content: Text(err.substring('CONFIRM_EMAIL:'.length)),
            actions: [FilledButton(onPressed: () => Navigator.pop(c), child: Text('OK'))],
          ),
        );
        if (mounted) Navigator.pop(context);
        return;
      }
      setState(() {
        _error = err;
        _busy = false;
      });
      return;
    }
    Navigator.of(context)
        .pushAndRemoveUntil(MaterialPageRoute(builder: (_) => HomeShell()), (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        top: false,
        child: Form(
          key: _form,
          child: ListView(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 32),
            children: [
              Headline('Create your\n', switch (_role) {
                UserRole.faculty => 'focal person account',
                UserRole.society => 'society account',
                _ => 'student account',
              }, size: 28),
              SizedBox(height: 18),
              SegmentedTabs<UserRole>(
                segments: {
                  UserRole.student: 'Student',
                  UserRole.faculty: 'Focal person',
                  UserRole.society: 'Society',
                },
                value: _role,
                onChanged: (r) => setState(() {
                  _role = r;
                  _error = null;
                  // a key fits one kind of account only
                  if (_keyInfo != null && _keyInfo!.role != r) {
                    _keyInfo = null;
                    _key.clear();
                  }
                }),
              ),
              if (!_student) ...[
                FieldLabel(
                  'Guardian key',
                  hint: _role == UserRole.faculty ? 'from your society\'s account' : 'from the administrator',
                ),
                TextField(
                  controller: _key,
                  onChanged: _checkKey,
                  autocorrect: false,
                  enableSuggestions: false,
                  textCapitalization: TextCapitalization.characters,
                  style: AppText.mono.copyWith(fontSize: 20, letterSpacing: 3),
                  decoration: InputDecoration(
                    hintText: 'XXXX-XXXX',
                    errorText: _keyError,
                    errorMaxLines: 3,
                    prefixIcon: Icon(Icons.key_rounded, size: 20),
                    suffixIcon: _checking
                        ? Padding(
                            padding: EdgeInsets.all(14),
                            child: SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : _keyInfo != null
                        ? Icon(Icons.check_circle_rounded, color: AppColors.success)
                        : null,
                  ),
                ),
                SizedBox(height: 8),
                Text(
                  _keyInfo != null
                      ? 'This account will belong to ${_keyInfo!.society}.'
                      : 'A key works once and changes every 24 hours.',
                  style: AppText.small.copyWith(
                    color: _keyInfo != null ? AppColors.success : AppColors.muted,
                  ),
                ),
              ],
              // a society account is named after its society
              if (_role != UserRole.society) FieldLabel('Full name'),
              if (_role != UserRole.society)
                TextFormField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    hintText: switch (_role) {
                      UserRole.faculty => 'e.g. Dr. Ayesha Khan',
                      _ => 'As on your student card',
                    },
                  ),
                  maxLength: 60,
                  buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
                  validator: (v) =>
                      (v == null ||
                          !RegExp(r"^[\p{L}][\p{L}\p{M} .'-]{2,}$", unicode: true).hasMatch(v.trim()))
                      ? 'Enter your full name, letters only'
                      : null,
                ),
              FieldLabel('University email'),
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(
                  hintText: switch (_role) {
                    UserRole.student => 'regno@students.au.edu.pk',
                    UserRole.society => 'society@au.edu.pk',
                    _ => 'name@au.edu.pk',
                  },
                ),
                validator: (v) {
                  if (v == null || !EmailRules.valid(v)) return 'Enter a valid email address';
                  if (!EmailRules.isUniversity(v)) {
                    return 'Use your @au.edu.pk email';
                  }
                  return null;
                },
              ),
              if (_role == UserRole.faculty) ...[
                FieldLabel('Department'),
                TextFormField(
                  controller: _facDept,
                  decoration: InputDecoration(hintText: 'e.g. Computer Science'),
                  validator: (v) => (v ?? '').trim().length < 2 ? 'Enter your department' : null,
                ),
              ],
              if (_student) ...[
                FieldLabel('Registration number'),
                TextFormField(
                  controller: _reg,
                  keyboardType: TextInputType.number,
                  inputFormatters: RegNo.formatters,
                  decoration: InputDecoration(hintText: '6 or 7 digits, e.g. 221034'),
                  validator: RegNo.validate,
                ),
                FieldLabel('Programme'),
                DropdownButtonFormField<String>(
                  initialValue: _dept,
                  isExpanded: true,
                  borderRadius: BorderRadius.circular(16),
                  items: [for (final d in departments) DropdownMenuItem(value: d, child: Text(d))],
                  onChanged: (v) => setState(() => _dept = v!),
                ),
              ],
              FieldLabel('Password'),
              TextFormField(
                controller: _pw,
                obscureText: _obscure,
                decoration: InputDecoration(
                  hintText: 'Create a password',
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                      size: 20,
                    ),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  ),
                ),
                validator: PasswordPolicy.validate,
              ),
              SizedBox(height: 10),
              PasswordChecklist(_pw.text),
              FieldLabel('Confirm password'),
              TextFormField(
                controller: _pw2,
                obscureText: true,
                decoration: InputDecoration(hintText: 'Re-enter password'),
                validator: (v) => v != _pw.text ? 'Passwords do not match' : null,
              ),
              SizedBox(height: 16),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => setState(() => _agree = !_agree),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Checkbox(
                      value: _agree,
                      onChanged: (v) => setState(() => _agree = v ?? false),
                      activeColor: AppColors.navy,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
                    ),
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(top: 12),
                        child: Wrap(
                          children: [
                            Text(
                              'I agree that LoopAir stores my check-in time and location stamps. ',
                              style: AppText.small,
                            ),
                            GestureDetector(
                              onTap: () => push(context, PrivacyScreen()),
                              child: Text(
                                'Read the privacy policy',
                                style: AppText.small.copyWith(
                                  color: AppColors.brand,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              ErrorPanel(_error),
              const SizedBox(height: 20),
              BusyButton(busy: _busy, label: 'Create account', onPressed: _submit),
            ],
          ),
        ),
      ),
    );
  }
}

class PasswordChecklist extends StatelessWidget {
  final String value;
  const PasswordChecklist(this.value, {super.key});
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final r in PasswordPolicy.rules)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                child: Icon(
                  r.$2(value) ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
                  key: ValueKey(r.$2(value)),
                  size: 16,
                  color: r.$2(value) ? AppColors.success : AppColors.subtle,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  r.$1,
                  style: AppText.small.copyWith(color: r.$2(value) ? AppColors.success : AppColors.muted),
                ),
              ),
            ],
          ),
        ),
    ],
  );
}
