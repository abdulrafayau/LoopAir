import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/back.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../data/models.dart';
import '../../services/security.dart';
import '../auth/register_screen.dart';
import 'admin_societies_screen.dart';

class AdminUsersScreen extends StatefulWidget {
  /// Opens the list already filtered.
  final UserRole? role;
  const AdminUsersScreen({super.key, this.role});
  @override
  State<AdminUsersScreen> createState() => _AdminUsersScreenState();
}

class _AdminUsersScreenState extends State<AdminUsersScreen> {
  late UserRole? _role = widget.role;
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final q = _q.text.trim().toLowerCase();
    final list = store.users
        .where((u) => _role == null || u.role == _role)
        .where((u) =>
            q.isEmpty ||
            u.name.toLowerCase().contains(q) ||
            u.email.toLowerCase().contains(q) ||
            (u.regNo ?? '').contains(q))
        .toList()
      ..sort((a, b) => a.name.compareTo(b.name));

    return Scaffold(
      appBar: AppBar(title: Text('Accounts')),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.navy,
        foregroundColor: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        onPressed: () => push(context, UserFormScreen(role: _role ?? UserRole.faculty)),
        icon: Icon(Icons.person_add_alt_1_outlined),
        label: Text(switch (_role) {
          null => 'New account',
          UserRole.faculty => 'New focal person',
          _ => 'New ${_role!.label.toLowerCase()}',
        }),
      ),
      body: ListView(padding: EdgeInsets.only(bottom: 100), children: [
        Padding(
          padding: AppSpace.page,
          child: TextField(
            controller: _q,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
                hintText: 'Search name, email or reg. no.', prefixIcon: Icon(Icons.search_rounded, size: 20)),
          ),
        ),
        SizedBox(height: 12),
        FilterChips<UserRole?>(
          values: [null, ...UserRole.values],
          selected: _role,
          label: (r) => r == null
              ? 'All (${store.users.length})'
              : '${r.plural} (${store.users.where((u) => u.role == r).length})',
          onSelected: (r) => setState(() => _role = r),
        ),
        SizedBox(height: 12),
        if (_role == UserRole.faculty || _role == UserRole.society)
          Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: AppCard(
              color: AppColors.butter,
              onTap: () => push(context, AdminSocietiesScreen()),
              child: Row(children: [
                Icon(Icons.key_rounded, color: AppColors.butterInk),
                SizedBox(width: 14),
                Expanded(
                  child: Text('They can also make their own account with a guardian key. Open the society to see it.',
                      style: AppText.small.copyWith(color: AppColors.ink)),
                ),
                SizedBox(width: 8),
                ArrowDot(size: 30),
              ]),
            ),
          ),
        if (list.isEmpty)
          EmptyState(icon: Icons.person_search_outlined, title: 'No accounts', message: 'Nobody here matches. Add one with the button below.'),
        if (list.isNotEmpty)
          Padding(
            padding: AppSpace.page,
            child: GroupCard(children: [
              for (final u in list)
                ListRow(
                  leading: Opacity(opacity: u.active ? 1 : 0.4, child: UserAvatar(u, size: 40)),
                  title: u.name,
                  subtitle: '${u.email}\n${u.role.label}${u.societyId != null ? ' · ${store.societyById(u.societyId)?.shortName ?? ''}' : ''}',
                  trailing: u.active ? null : Pill('Inactive', tone: Tone.danger),
                  showChevron: u.active,
                  onTap: () => push(context, UserFormScreen(existing: u)),
                ),
            ]),
          ),
      ]),
    );
  }
}

class UserFormScreen extends StatefulWidget {
  final AppUser? existing;

  /// Starting values for a new account.
  final UserRole? role;
  final String? societyId;
  const UserFormScreen({super.key, this.existing, this.role, this.societyId});
  @override
  State<UserFormScreen> createState() => _UserFormScreenState();
}

class _UserFormScreenState extends State<UserFormScreen> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.existing?.name);
  late final _email = TextEditingController(text: widget.existing?.email);
  late final _reg = TextEditingController(text: widget.existing?.regNo);
  late final _dept = TextEditingController(text: widget.existing?.department);
  final _pw = TextEditingController();
  late UserRole _role = widget.existing?.role ?? widget.role ?? UserRole.student;
  late String? _soc = widget.existing?.societyId ?? widget.societyId;
  bool _busy = false;
  bool _hide = true;

  @override
  void initState() {
    super.initState();
    _pw.addListener(() => setState(() {}));
    final store = context.read<AppStore>();
    final s = store.societyById(_soc);
    if (widget.existing == null && _role == UserRole.society && s != null) {
      _email.text = store.suggestSocietyEmail(s);
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _email, _reg, _dept, _pw]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate() || _busy) return;
    final store = context.read<AppStore>();
    final ex = widget.existing;
    if (store.emailTaken(_email.text.trim(), exceptId: ex?.id)) {
      toast(context, 'That email is already in use', error: true);
      return;
    }
    setState(() => _busy = true);
    final u = AppUser(
      id: ex?.id ?? store.newId('u'),
      name: _role == UserRole.society ? store.societyById(_soc)!.name : _name.text.trim(),
      email: _email.text.trim().toLowerCase(),
      passwordHash: ex?.passwordHash ?? '',
      role: _role,
      regNo: _reg.text.trim().isEmpty ? null : _reg.text.trim(),
      department: _dept.text.trim(),
      societyId: (_role == UserRole.faculty || _role == UserRole.society) ? _soc : null,
      active: ex?.active ?? true,
      createdAt: ex?.createdAt,
    );
    final ok = await guardedAsync(
        context, () => store.saveUser(u, newPassword: _pw.text.isEmpty ? null : _pw.text),
        success: ex == null ? '${u.role.label} created' : 'Account updated');
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) return;
    if (ex == null) await _handOver(u, _pw.text);
    if (mounted) Navigator.pop(context);
  }

  /// The password is never shown again, so offer it while it is still here.
  Future<void> _handOver(AppUser u, String password) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (c) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, 24, 20, 20),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Give ${u.name} these details', style: AppText.title),
              SizedBox(height: 6),
              Text('They sign in with them in LoopAir and can change the password under Profile.',
                  style: AppText.body),
              SizedBox(height: 16),
              AppCard(
                color: AppColors.sunken,
                child: Column(children: [
                  InfoRow(icon: Icons.alternate_email_rounded, label: 'Email', value: u.email),
                  InfoRow(icon: Icons.key_rounded, label: 'Password', value: password),
                ]),
              ),
              SizedBox(height: 16),
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(
                          text: 'LoopAir sign-in\nEmail: ${u.email}\nPassword: $password'));
                      toast(c, 'Copied');
                    },
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    label: const Text('Copy'),
                  ),
                ),
                SizedBox(width: 10),
                Expanded(child: FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Done'))),
              ]),
            ]),
          ),
        ),
      );

  void _suggestPassword() {
    setState(() => _hide = false);
    _pw.text = PasswordPolicy.suggest();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final ex = widget.existing;
    final isSelf = ex?.id == store.currentUser?.id;
    final soc = store.societyById(_soc);
    final holder = switch (_role) {
      UserRole.faculty => store.userById(soc?.focalFacultyId),
      UserRole.society => store.userById(soc?.accountUserId),
      _ => null,
    };
    final needsSoc = _role == UserRole.faculty || _role == UserRole.society;
    return Scaffold(
      appBar: AppBar(
        title: Text(ex == null ? 'New account' : 'Edit account'),
        actions: [
          if (ex != null && !isSelf)
            IconButton(
              tooltip: 'Delete account',
              icon: Icon(Icons.delete_outline_rounded),
              onPressed: () async {
                final ok = await confirm(context,
                    title: 'Delete ${ex.name}?',
                    message: 'Their attendance records, posts and memberships are removed too. This cannot be undone.',
                    confirmLabel: 'Delete',
                    destructive: true);
                if (ok && context.mounted) {
                  setState(() => _busy = true);
                  final deleted = await guardedAsync(context, () => store.deleteUser(ex),
                      success: 'Account deleted');
                  if (!context.mounted) return;
                  setState(() => _busy = false);
                  if (deleted) Navigator.pop(context);
                }
              },
            ),
        ],
      ),
      body: GuardedForm(
        formKey: _form,
        child: ListView(padding: EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
          FieldLabel('Type of account'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final r in UserRole.values)
              ChoiceChip(
                label: Text(r == UserRole.faculty ? 'Focal person' : r.label),
                selected: _role == r,
                labelStyle: AppText.small.copyWith(
                    color: _role == r ? Colors.white : AppColors.body, fontWeight: FontWeight.w600),
                onSelected: isSelf ? null : (_) => setState(() => _role = r),
              ),
          ]),
          SizedBox(height: 10),
          Text(_role.purpose, style: AppText.small),
          if (_role != UserRole.society) FieldLabel('Full name'),
          if (_role != UserRole.society) TextFormField(controller: _name, validator: (v) => (v ?? '').trim().length < 3 ? 'Required' : null),
          FieldLabel('Email', hint: _role == UserRole.society ? 'any address, it is their login' : null),
          TextFormField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            validator: (v) => EmailRules.valid(v ?? '') ? null : 'Enter a valid email',
          ),
          if (_role == UserRole.student) ...[
            FieldLabel('Registration number'),
            TextFormField(
              controller: _reg,
              keyboardType: TextInputType.number,
              inputFormatters: RegNo.formatters,
              // older accounts may keep what they have
              validator: (v) => (v ?? '').trim().isEmpty || v == ex?.regNo ? null : RegNo.validate(v),
            ),
          ],
          if (_role != UserRole.society) ...[
            FieldLabel('Department / programme'),
            TextFormField(controller: _dept),
          ],
          if (needsSoc && store.societies.isEmpty) ...[
            FieldLabel('Society'),
            AppCard(
              color: AppColors.warningTint,
              onTap: () => push(context, SocietyFormScreen()),
              child: Row(children: [
                Expanded(
                    child: Text('There are no societies yet. Create one first, then come back here.',
                        style: AppText.body)),
                const SizedBox(width: 10),
                ArrowDot(size: 34),
              ]),
            ),
          ] else if (needsSoc) ...[
            const FieldLabel('Society'),
            DropdownButtonFormField<String>(
              initialValue: soc?.id,
              isExpanded: true,
              borderRadius: BorderRadius.circular(16),
              hint: const Text('Choose a society'),
              items: [
                for (final s in store.societies) DropdownMenuItem(value: s.id, child: Text('${s.shortName} · ${s.name}', overflow: TextOverflow.ellipsis)),
              ],
              validator: (v) => v == null ? 'Required for this role' : null,
              onChanged: (v) => setState(() {
                final before = store.societyById(_soc);
                final s = store.societyById(v);
                // suggest a login name, but never overwrite one typed by hand
                if (_role == UserRole.society &&
                    s != null &&
                    (_email.text.trim().isEmpty ||
                        (before != null && _email.text == store.suggestSocietyEmail(before)))) {
                  _email.text = store.suggestSocietyEmail(s);
                }
                _soc = v;
              }),
            ),
            if (holder != null && holder.id != ex?.id)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('${holder.name} holds this now and will be replaced.',
                    style: AppText.small.copyWith(color: AppColors.warning)),
              ),
          ],
          FieldLabel(ex == null ? 'Password' : 'Reset password', hint: ex == null ? null : 'leave blank to keep'),
          TextFormField(
            controller: _pw,
            obscureText: _hide,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              suffixIcon: IconButton(
                tooltip: _hide ? 'Show password' : 'Hide password',
                icon: Icon(_hide ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 20),
                onPressed: () => setState(() => _hide = !_hide),
              ),
            ),
            validator: (v) {
              if (ex != null && (v == null || v.isEmpty)) return null;
              return PasswordPolicy.validate(v);
            },
          ),
          if (ex == null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _suggestPassword,
                icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
                label: const Text('Suggest a strong password'),
              ),
            ),
          if (_pw.text.isNotEmpty || ex == null) ...[const SizedBox(height: 4), PasswordChecklist(_pw.text)],
          if (ex != null && !isSelf) ...[
            const SizedBox(height: 16),
            AppCard(
              padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
              child: SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: ex.active,
                title: Text('Account active', style: AppText.bodyStrong),
                subtitle: Text('Inactive users cannot sign in', style: AppText.small),
                onChanged: _busy
                    ? null
                    : (v) async {
                        setState(() => _busy = true);
                        await guardedAsync(context, () => store.setUserActive(ex, v));
                        if (mounted) setState(() => _busy = false);
                      },
              ),
            ),
          ],
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _busy ? null : _save,
            child: Text(_busy ? 'Saving…' : (ex == null ? 'Create account' : 'Save changes')),
          ),
        ]),
      ),
    );
  }
}
