import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/back.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../data/models.dart';
import '../auth/register_screen.dart';

/// Name and department. Email, role and roll number belong to the admin, so
/// they are shown but locked.
class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key});
  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  final _form = GlobalKey<FormState>();
  late final AppUser _u = context.read<AppStore>().currentUser!;
  late final _name = TextEditingController(text: _u.name);
  late final _dept = TextEditingController(text: _u.department);
  late String? _program = departments.contains(_u.department) ? _u.department : null;
  String? _error;
  bool _busy = false;

  bool get _student => _u.role == UserRole.student;

  @override
  void dispose() {
    _name.dispose();
    _dept.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate() || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final err = await context.read<AppStore>().updateMyProfile(
          name: _name.text,
          department: _student ? (_program ?? _dept.text) : _dept.text,
        );
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _error = err;
        _busy = false;
      });
      return;
    }
    toast(context, 'Profile updated');
    Navigator.pop(context);
  }

  Widget _locked(String label, String value) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FieldLabel(label),
          TextFormField(
            initialValue: value,
            enabled: false,
            decoration: InputDecoration(suffixIcon: Icon(Icons.lock_outline_rounded, size: 18)),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: GuardedForm(
        formKey: _form,
        child: ListView(padding: EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
          Headline('Edit\n', 'profile', size: 28),
          const SizedBox(height: 8),
          Text('This is how you appear on attendance sheets and slips.', style: AppText.body),
          const FieldLabel('Full name'),
          TextFormField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            maxLength: 60,
            buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
            validator: (v) =>
                (v == null || !RegExp(r"^[\p{L}][\p{L}\p{M} .'-]{2,}$", unicode: true).hasMatch(v.trim()))
                    ? 'Enter your full name, letters only'
                    : null,
          ),
          if (_student && _program != null) ...[
            const FieldLabel('Program'),
            DropdownButtonFormField<String>(
              initialValue: _program,
              isExpanded: true,
              items: [for (final d in departments) DropdownMenuItem(value: d, child: Text(d))],
              onChanged: (v) => setState(() => _program = v),
            ),
          ] else ...[
            FieldLabel(_student ? 'Program' : 'Department'),
            TextFormField(
              controller: _dept,
              maxLength: 60,
              buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
              validator: (v) => (v ?? '').trim().length < 2 ? 'Enter your department' : null,
            ),
          ],
          _locked('University email', _u.email),
          if (_u.regNo != null && _u.regNo!.isNotEmpty) _locked('Roll number', _u.regNo!),
          const SizedBox(height: 8),
          Text('To change your email or roll number, contact the LoopAir admin.', style: AppText.small),
          ErrorPanel(_error),
          const SizedBox(height: 24),
          BusyButton(busy: _busy, label: 'Save changes', onPressed: _save),
        ]),
      ),
    );
  }
}
