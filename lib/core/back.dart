import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';
import 'widgets.dart';

/// Wraps a screen that sits at the bottom of the stack. Back first goes to
/// [onBack] (close a menu, previous tab); when there is nothing left to go
/// back to, it takes two presses to close the app.
class ExitGuard extends StatefulWidget {
  final Widget child;

  /// Returns true when it used the press.
  final bool Function()? onBack;
  const ExitGuard({super.key, required this.child, this.onBack});

  static const window = Duration(seconds: 2);
  @override
  State<ExitGuard> createState() => _ExitGuardState();
}

class _ExitGuardState extends State<ExitGuard> {
  DateTime? _last;

  void _back() {
    if (widget.onBack?.call() ?? false) {
      _last = null;
      return;
    }
    final now = DateTime.now();
    if (_last != null && now.difference(_last!) < ExitGuard.window) {
      _last = null;
      SystemNavigator.pop();
      return;
    }
    _last = now;
    showTopBanner(
      context,
      'Press back again to close LoopAir',
      icon: Icons.logout_rounded,
      color: AppColors.navy,
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    // Pushed on top of another screen it is an ordinary page.
    canPop: !(ModalRoute.of(context)?.isFirst ?? true),
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _back();
    },
    child: widget.child,
  );
}

/// A [Form] that asks before back throws away what was typed.
class GuardedForm extends StatefulWidget {
  final GlobalKey<FormState> formKey;
  final Widget child;
  const GuardedForm({super.key, required this.formKey, required this.child});
  @override
  State<GuardedForm> createState() => _GuardedFormState();
}

class _GuardedFormState extends State<GuardedForm> {
  bool _dirty = false;

  Future<void> _ask() async {
    final leave = await confirm(
      context,
      title: 'Leave without saving?',
      message: 'What you entered here will be lost.',
      confirmLabel: 'Leave',
      destructive: true,
    );
    if (leave && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_dirty,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _ask();
    },
    child: Form(
      key: widget.formKey,
      onChanged: () {
        if (!_dirty && mounted) setState(() => _dirty = true);
      },
      child: widget.child,
    ),
  );
}
