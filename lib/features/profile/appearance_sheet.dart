import 'package:flutter/material.dart';

import '../../core/appearance.dart';
import '../../core/theme.dart';

/// Bottom sheet to choose light mode, dark mode, or whatever the phone uses.
Future<void> showAppearanceSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (c) => ListenableBuilder(
      listenable: ThemeController.instance,
      builder: (c, _) {
        final t = ThemeController.instance;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Appearance', style: AppText.title),
              const SizedBox(height: 4),
              Text('Dark mode is easier on the eyes at night and saves battery on most phones.',
                  style: AppText.small),
              const SizedBox(height: 16),
              Row(children: [
                for (final m in Appearance.values) ...[
                  if (m != Appearance.values.first) const SizedBox(width: 10),
                  Expanded(child: _Choice(mode: m, selected: t.mode == m, onTap: () => t.set(m))),
                ],
              ]),
            ]),
          ),
        );
      },
    ),
  );
}

class _Choice extends StatelessWidget {
  final Appearance mode;
  final bool selected;
  final VoidCallback onTap;
  const _Choice({required this.mode, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: mode.label,
      child: Material(
        color: selected ? AppColors.navy : AppColors.sunken,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
            child: Column(children: [
              Icon(mode.icon, color: selected ? AppColors.onNavy : AppColors.body, size: 26),
              const SizedBox(height: 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(mode.label,
                    style: AppText.small.copyWith(
                        color: selected ? AppColors.onNavy : AppColors.ink, fontWeight: FontWeight.w700)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
