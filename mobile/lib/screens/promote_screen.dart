import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../l10n.dart';
import '../theme.dart';

/// ads.abvpconnect.org inside the app (Android). Payment apps (UPI, Google
/// Pay, PhonePe, Paytm) open on their own and come back here.
class PromoteScreen extends StatefulWidget {
  const PromoteScreen({super.key, required this.url});
  final String url;

  @override
  State<PromoteScreen> createState() => _PromoteScreenState();
}

class _PromoteScreenState extends State<PromoteScreen> {
  late final WebViewController _web;
  int _progress = 0;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFFFAF8F6))
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) => mounted ? setState(() => _progress = p) : null,
          onPageStarted: (_) =>
              mounted ? setState(() => _failed = false) : null,
          onWebResourceError: (e) {
            if (e.isForMainFrame == true && mounted) {
              setState(() => _failed = true);
            }
          },
          onNavigationRequest: _route,
        ),
      )
      ..loadRequest(Uri.parse(widget.url));

    final platform = _web.platform;
    if (platform is AndroidWebViewController) {
      // Photo or video for the promotion.
      platform.setOnShowFileSelector(_pickFile);
      platform.setMediaPlaybackRequiresUserGesture(false);
    }
  }

  /// Web pages stay here; payment apps and anything else open outside.
  Future<NavigationDecision> _route(NavigationRequest r) async {
    final uri = Uri.tryParse(r.url);
    if (uri == null) return NavigationDecision.prevent;
    if (uri.scheme == 'http' ||
        uri.scheme == 'https' ||
        uri.scheme == 'about' ||
        uri.scheme == 'data' ||
        uri.scheme == 'blob') {
      return NavigationDecision.navigate;
    }
    await _openOutside(r.url);
    return NavigationDecision.prevent;
  }

  Future<void> _openOutside(String raw) async {
    var target = raw;
    String? fallback;
    // intent://pay?pa=…#Intent;scheme=upi;package=…;S.browser_fallback_url=…;end
    if (raw.startsWith('intent:')) {
      final hash = raw.indexOf('#Intent;');
      final body = raw.substring(
        'intent:'.length,
        hash < 0 ? raw.length : hash,
      );
      final parts = hash < 0 ? <String>[] : raw.substring(hash + 8).split(';');
      String? scheme;
      for (final p in parts) {
        if (p.startsWith('scheme=')) scheme = p.substring(7);
        if (p.startsWith('S.browser_fallback_url=')) {
          fallback = Uri.decodeComponent(p.substring(23));
        }
      }
      target =
          '${scheme ?? 'https'}:${body.startsWith('//') ? body : '//$body'}';
    }
    var ok = false;
    try {
      ok = await launchUrl(
        Uri.parse(target),
        mode: LaunchMode.externalNonBrowserApplication,
      );
    } catch (_) {}
    if (!ok) {
      try {
        ok = await launchUrl(
          Uri.parse(target),
          mode: LaunchMode.externalApplication,
        );
      } catch (_) {}
    }
    if (!ok && fallback != null) {
      await _web.loadRequest(Uri.parse(fallback));
      return;
    }
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            t('That payment app is not installed. Choose another way to pay.'),
          ),
        ),
      );
    }
  }

  Future<List<String>> _pickFile(FileSelectorParams params) async {
    final types = params.acceptTypes.join(',').toLowerCase();
    final wantsVideo = types.contains('video');
    final wantsImage =
        types.isEmpty || types.contains('image') || types == '*/*';
    final picker = ImagePicker();
    XFile? file;
    if (wantsImage && wantsVideo) {
      file = await picker.pickMedia();
    } else if (wantsVideo) {
      file = await picker.pickVideo(source: ImageSource.gallery);
    } else {
      file = await picker.pickImage(source: ImageSource.gallery);
    }
    if (file == null) return [];
    return [Uri.file(file.path).toString()];
  }

  Future<void> _back() async {
    if (await _web.canGoBack()) {
      await _web.goBack();
    } else if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(t('Promote')),
          leading: IconButton(
            icon: const Icon(Icons.close_rounded),
            tooltip: t('Close'),
            onPressed: () => Navigator.of(context).pop(),
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              tooltip: t('Refresh'),
              onPressed: () => _web.reload(),
            ),
          ],
          bottom: _progress < 100
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(2),
                  child: LinearProgressIndicator(
                    value: _progress / 100,
                    minHeight: 2,
                    color: AppColors.saffron,
                    backgroundColor: Colors.transparent,
                  ),
                )
              : null,
        ),
        body: _failed
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.wifi_off_rounded,
                        size: 40,
                        color: AppColors.muted,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        t('Could not open ABVP Connect Ads.'),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 14),
                      FilledButton(
                        onPressed: () => _web.reload(),
                        child: Text(t('Try again')),
                      ),
                    ],
                  ),
                ),
              )
            : WebViewWidget(controller: _web),
      ),
    );
  }
}
