import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'appearance.dart';
import 'theme.dart';
import 'widgets_extra.dart';

/// Sun / moon button in the top bar of every home screen. One tap switches
/// between light and dark; the choice is saved and kept on the next launch.
class ThemeToggleButton extends StatelessWidget {
  const ThemeToggleButton({super.key});

  @override
  Widget build(BuildContext context) {
    final dark = AppColors.dark;
    return CircleIconButton(
      dark ? Icons.light_mode_rounded : Icons.dark_mode_outlined,
      tooltip: dark ? 'Light mode' : 'Dark mode',
      onTap: () {
        HapticFeedback.selectionClick();
        ThemeController.instance.set(dark ? Appearance.light : Appearance.dark);
      },
    );
  }
}
