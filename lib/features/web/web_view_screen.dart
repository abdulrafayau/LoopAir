import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';

/// In-app browser for university pages (portal, website, LMS).
class WebViewScreen extends StatefulWidget {
  final String title;
  final String url;
  const WebViewScreen({super.key, required this.title, required this.url});

  /// Common Air University links shown in the drawer's Web section.
  static const links = <(String, String, IconData)>[
    ('Air University', 'https://au.edu.pk', Icons.account_balance_outlined),
    ('Student portal', 'https://portals.au.edu.pk/students/', Icons.badge_outlined),
    ('LMS', 'https://lms.au.edu.pk', Icons.menu_book_outlined),
  ];

  @override
  State<WebViewScreen> createState() => _WebViewScreenState();
}

class _WebViewScreenState extends State<WebViewScreen> {
  WebViewController? _c;
  int _progress = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (!kIsWeb) {
      _c = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setNavigationDelegate(
          NavigationDelegate(
            // Stay on encrypted pages; a page must not launch other apps.
            onNavigationRequest: (r) => r.url.startsWith('https://') || r.url == 'about:blank'
                ? NavigationDecision.navigate
                : NavigationDecision.prevent,
            onProgress: (p) => mounted ? setState(() => _progress = p) : null,
            onPageStarted: (_) => mounted ? setState(() => _error = null) : null,
            onWebResourceError: (e) {
              if (e.isForMainFrame ?? true) {
                if (mounted) setState(() => _error = e.description);
              }
            },
          ),
        )
        ..loadRequest(Uri.parse(widget.url));
    }
  }

  Future<void> _openExternal() async {
    final ok = await launchUrl(Uri.parse(widget.url), mode: LaunchMode.externalApplication);
    if (!ok && mounted) toast(context, 'Could not open the link', error: true);
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    return PopScope(
      canPop: c == null,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || c == null) return;
        // The phone's back button walks back through the web pages first.
        if (await c.canGoBack()) {
          await c.goBack();
        } else if (context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: CloseButton(onPressed: () => Navigator.of(context).pop()),
          title: Text(widget.title, style: AppText.heading),
          actions: [
            if (c != null) ...[
              IconButton(tooltip: 'Reload', icon: const Icon(Icons.refresh_rounded), onPressed: c.reload),
            ],
            IconButton(
              tooltip: 'Open in browser',
              icon: const Icon(Icons.open_in_new_rounded),
              onPressed: _openExternal,
            ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(3),
            child: AnimatedOpacity(
              opacity: c != null && _progress < 100 ? 1 : 0,
              duration: const Duration(milliseconds: 250),
              child: LinearProgressIndicator(
                value: _progress / 100,
                minHeight: 3,
                color: AppColors.brandSolid,
                backgroundColor: Colors.transparent,
              ),
            ),
          ),
        ),
        body: c == null
            // Browsers block embedding most sites, so the web build opens a new tab.
            ? EmptyState(
                icon: Icons.public_rounded,
                title: widget.title,
                message: '${widget.url}\n\nThe web version opens university pages in a new browser tab.',
                action: FilledButton.icon(
                  onPressed: _openExternal,
                  icon: const Icon(Icons.open_in_new_rounded, size: 18),
                  label: const Text('Open page'),
                ),
              )
            : _error != null
            ? EmptyState(
                icon: Icons.wifi_off_rounded,
                title: 'Page didn\'t load',
                message: _error!,
                action: FilledButton(onPressed: c.reload, child: const Text('Try again')),
              )
            : WebViewWidget(controller: c),
      ),
    );
  }
}
