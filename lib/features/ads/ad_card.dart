import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_store.dart';
import '../../data/models.dart';
import '../web/web_view_screen.dart';

/// Shows the newest running ad as a card that slides up over the bottom of
/// the home screen, a moment after it opens. It is not a dialog: the screen
/// behind stays usable. The cross hides that ad for good; Open follows it.
class AdSlot extends StatefulWidget {
  const AdSlot({super.key});
  @override
  State<AdSlot> createState() => _AdSlotState();
}

class _AdSlotState extends State<AdSlot> {
  bool _due = false;
  /// Closed in this sitting, before the store has saved it.
  final _gone = <String>{};

  @override
  void initState() {
    super.initState();
    // let the home screen settle first
    Future.delayed(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _due = true);
    });
  }

  void _close(Ad a) {
    HapticFeedback.selectionClick();
    setState(() => _gone.add(a.id));
    context.read<AppStore>().hideAd(a);
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final ad = _due ? store.adsFor(store.currentUser).where((a) => !_gone.contains(a.id)).firstOrNull : null;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 420),
      switchInCurve: Curves.easeOutBack,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, a) => SlideTransition(
        position: Tween(begin: const Offset(0, 0.6), end: Offset.zero).animate(a),
        child: FadeTransition(opacity: a, child: child),
      ),
      child: ad == null
          ? const SizedBox.shrink(key: ValueKey('none'))
          : Padding(
              key: ValueKey(ad.id),
              padding: const EdgeInsets.only(bottom: 10),
              child: AdCard(ad, onClose: () => _close(ad)),
            ),
    );
  }
}

/// The ad itself, also used as the live preview in the admin form.
class AdCard extends StatelessWidget {
  final Ad ad;
  final VoidCallback? onClose;
  const AdCard(this.ad, {super.key, this.onClose});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: 'Sponsored: ${ad.title}',
      child: Material(
        color: AppColors.surface,
        elevation: 10,
        shadowColor: const Color(0x33000000),
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openAd(context, ad),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 6, 12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _AdImage(ad, size: 58),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(color: AppColors.butter, borderRadius: BorderRadius.circular(100)),
                      child: Text('Sponsored',
                          style: AppText.small.copyWith(
                              fontSize: 10.5, fontWeight: FontWeight.w700, color: AppColors.butterInk)),
                    ),
                  ]),
                  const SizedBox(height: 5),
                  Text(ad.title.isEmpty ? 'Ad title' : ad.title,
                      style: AppText.bodyStrong, maxLines: 1, overflow: TextOverflow.ellipsis),
                  if (ad.body.isNotEmpty)
                    Text(ad.body, style: AppText.small, maxLines: 2, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 34,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        textStyle: AppText.small.copyWith(fontWeight: FontWeight.w700),
                      ),
                      onPressed: () => openAd(context, ad),
                      child: Text(ad.cta.isEmpty ? 'Open' : ad.cta),
                    ),
                  ),
                ]),
              ),
              IconButton(
                tooltip: 'Close ad',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.close_rounded, size: 20, color: AppColors.muted),
                onPressed: onClose ?? () {},
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _AdImage extends StatelessWidget {
  final Ad ad;
  final double size;
  const _AdImage(this.ad, {required this.size});

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: size,
      height: size,
      color: AppColors.brandTint,
      child: Icon(Icons.campaign_rounded, color: AppColors.brand),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: ad.imageUrl.isEmpty
          ? fallback
          : Image.network(ad.imageUrl,
              width: size, height: size, fit: BoxFit.cover, errorBuilder: (_, _, _) => fallback),
    );
  }
}

/// Open: the ad's web page in the app, or its full text when it has none.
void openAd(BuildContext context, Ad ad) {
  if (ad.link.isNotEmpty) {
    push(context, WebViewScreen(title: ad.title, url: ad.link));
    return;
  }
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (ad.imageUrl.isNotEmpty)
            ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: Image.network(ad.imageUrl,
                  height: 170, width: double.infinity, fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox.shrink()),
            ),
          const SizedBox(height: 14),
          Text(ad.title, style: AppText.title),
          const SizedBox(height: 8),
          Text(ad.body, style: AppText.body),
          const SizedBox(height: 12),
          Text('Until ${Fmt.full(ad.endAt)}', style: AppText.small),
        ]),
      ),
    ),
  );
}
