import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/achievements.dart';
import '../../data/app_store.dart';

class AchievementsScreen extends StatelessWidget {
  const AchievementsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final u = store.currentUser;
    if (u == null) return const Scaffold();
    final list = achievementsFor(store, u)
      ..sort((a, b) {
        if (a.earned != b.earned) return a.earned ? -1 : 1;
        return b.progress.compareTo(a.progress);
      });
    final earned = list.where((a) => a.earned).length;

    return Scaffold(
      appBar: AppBar(),
      body: CustomScrollView(slivers: [
        SliverToBoxAdapter(
          child: PageHeader(
              eyebrow: '$earned of ${list.length} earned', light: 'Your\n', bold: 'achievements'),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
            child: AnimatedBar(value: earned / list.length, color: AppColors.navy),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 32 + MediaQuery.paddingOf(context).bottom),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 220, mainAxisExtent: 196, mainAxisSpacing: 12, crossAxisSpacing: 12),
            itemCount: list.length,
            itemBuilder: (_, i) => Reveal(index: i, child: _Badge(list[i])),
          ),
        ),
      ]),
    );
  }
}

class _Badge extends StatelessWidget {
  final Achievement a;
  const _Badge(this.a);

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        label: '${a.title}. ${a.hint}. '
            '${a.earned ? 'Earned' : '${a.have} of ${a.need}'}',
        excludeSemantics: true,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
              color: a.earned ? a.bg : AppColors.surface, borderRadius: BorderRadius.circular(22)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                    color: a.earned ? AppColors.surface.withValues(alpha: 0.7) : AppColors.sunken,
                    shape: BoxShape.circle),
                child: Icon(a.earned ? a.icon : Icons.lock_outline_rounded,
                    color: a.earned ? a.ink : AppColors.subtle, size: a.earned ? 26 : 20),
              ),
              const Spacer(),
              if (a.earned) Icon(Icons.check_circle_rounded, color: a.ink, size: 20),
            ]),
            const Spacer(),
            Text(a.title, style: AppText.heading, maxLines: 1, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 2),
            Text(a.hint,
                style: AppText.small.copyWith(fontSize: 12, color: a.earned ? a.ink : AppColors.muted),
                maxLines: 2,
                overflow: TextOverflow.ellipsis),
            if (!a.earned) ...[
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: AnimatedBar(value: a.progress, color: a.ink, height: 6)),
                const SizedBox(width: 8),
                Text('${a.have}/${a.need}', style: AppText.small.copyWith(fontSize: 11.5)),
              ]),
            ],
          ]),
        ),
      );
}
