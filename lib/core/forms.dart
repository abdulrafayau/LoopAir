import 'package:flutter/material.dart';

import 'motion.dart';
import 'theme.dart';

/// Primary button that swaps its label for a spinner while working.
class BusyButton extends StatelessWidget {
  final bool busy;
  final String label;
  final VoidCallback? onPressed;
  const BusyButton({super.key, required this.busy, required this.label, this.onPressed});

  @override
  Widget build(BuildContext context) => Pressable(
        enabled: !busy,
        child: FilledButton(
          style: FilledButton.styleFrom(
              minimumSize: const Size(double.infinity, 54),
              disabledBackgroundColor: busy ? AppColors.navySoft : null),
          onPressed: busy ? null : onPressed,
          child: AnimatedSwitcher(
            duration: Motion.fast,
            child: busy
                ? const SizedBox(
                    key: ValueKey('busy'),
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                : Text(label, key: const ValueKey('label')),
          ),
        ),
      );
}

/// Inline message that slides open under a form.
class ErrorPanel extends StatelessWidget {
  final String? message;
  final bool info;
  const ErrorPanel(this.message, {super.key, this.info = false});

  @override
  Widget build(BuildContext context) {
    final fg = info ? AppColors.info : AppColors.danger;
    return AnimatedSize(
      duration: Motion.medium,
      curve: Motion.ease,
      alignment: Alignment.topCenter,
      child: message == null
          ? const SizedBox(width: double.infinity)
          : Semantics(
              liveRegion: true,
              child: Container(
                width: double.infinity,
                margin: const EdgeInsets.only(top: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                    color: info ? AppColors.infoTint : AppColors.dangerTint,
                    borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  Icon(info ? Icons.info_outline_rounded : Icons.error_outline, color: fg, size: 18),
                  const SizedBox(width: 8),
                  Expanded(child: Text(message!, style: AppText.small.copyWith(color: fg))),
                ]),
              ),
            ),
    );
  }
}

/// Progress bar that grows to its value.
class AnimatedBar extends StatelessWidget {
  final double value;
  final Color color;
  final Color track;
  final double height;
  AnimatedBar(
      {super.key,
      required this.value,
      Color? color,
      Color? track,
      this.height = 10})
      : color = color ?? AppColors.navy,
        track = track ?? AppColors.line;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: value.clamp(0.0, 1.0)),
        duration: Motion.reduced(context) ? Duration.zero : const Duration(milliseconds: 900),
        curve: Motion.ease,
        builder: (_, v, _) => ClipRRect(
          borderRadius: BorderRadius.circular(height),
          child: LinearProgressIndicator(
              value: v, minHeight: height, backgroundColor: track, color: color),
        ),
      );
}
