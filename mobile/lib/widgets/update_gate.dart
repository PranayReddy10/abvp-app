import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/api_client.dart';
import '../l10n.dart';
import '../theme.dart';

/// Compares two versions like "1.2.0" and "1.10" number by number.
/// Anything after "+" (the build number) is ignored. Returns <0, 0 or >0.
int compareVersions(String a, String b) {
  List<int> parts(String v) => v
      .split('+')
      .first
      .trim()
      .split('.')
      .map((p) => int.tryParse(p.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
      .toList();
  final x = parts(a), y = parts(b);
  for (var i = 0; i < 4; i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d;
  }
  return 0;
}

/// Asks the server which app versions are allowed (admin → Settings → App updates)
/// when the app starts and each time it comes back to the front.
///  - Older than the minimum: the whole app is replaced by an "Update required" screen.
///  - Older than the latest: a "New version available" box, shown once per version.
class UpdateGate extends StatefulWidget {
  const UpdateGate({
    super.key,
    required this.api,
    required this.navigatorKey,
    required this.child,
    this.version,
    this.platform,
  });

  final ApiClient api;
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  /// For tests: the installed version and 'android'/'ios'.
  final String? version;
  final String? platform;

  @override
  State<UpdateGate> createState() => _UpdateGateState();
}

class _UpdateGateState extends State<UpdateGate> with WidgetsBindingObserver {
  String? _version;
  String? _forceUrl;
  String? _message;
  bool _forced = false;
  bool _allowSkip = true;

  /// "Not now" on the Update required screen: let them in until the app is opened again.
  bool _skippedForce = false;
  bool _prompting = false;

  String? get _os {
    if (widget.platform != null) return widget.platform;
    if (kIsWeb) return null;
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => 'android',
      TargetPlatform.iOS => 'ios',
      _ => null,
    };
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    final os = _os;
    if (os == null) return;
    try {
      _version ??= widget.version ?? (await PackageInfo.fromPlatform()).version;
      final data = await widget.api.get('/app/version');
      if (data is! Map || !mounted) return;
      final p = data[os];
      if (p is! Map) return;
      final min = (p['min'] ?? '').toString();
      final latest = (p['latest'] ?? '').toString();
      final url = (p['url'] ?? '').toString();
      final message = (data['message'] ?? '').toString().trim();
      final forced =
          !_skippedForce &&
          min.isNotEmpty &&
          compareVersions(_version!, min) < 0;
      setState(() {
        _forced = forced;
        _allowSkip = data['allow_skip'] != false;
        _forceUrl = url.isEmpty ? null : url;
        _message = message.isEmpty ? null : message;
      });
      if (!forced &&
          latest.isNotEmpty &&
          compareVersions(_version!, latest) < 0) {
        _offer(latest, url.isEmpty ? null : url);
      }
    } catch (_) {
      // No network or an older server: never block the app for that.
    }
  }

  Future<void> _offer(String latest, String? url) async {
    if (_prompting) return;
    final key = 'update.skipped';
    if (await widget.api.readCache(key) == latest) return;
    // Wait for the first screen to be on, then ask once.
    await Future<void>.delayed(const Duration(milliseconds: 800));
    final ctx = widget.navigatorKey.currentContext;
    if (ctx == null || !ctx.mounted || !mounted || _forced) return;
    _prompting = true;
    final update = await showDialog<bool>(
      context: ctx,
      builder: (c) => AlertDialog(
        icon: const Icon(
          Icons.system_update_rounded,
          color: AppColors.saffron,
          size: 36,
        ),
        title: Text(t('New version available')),
        content: Text(
          _message ??
              t(
                'Version {v} of ABVP Connect is out with new features and fixes.',
                {'v': latest},
              ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(t('Later')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(t('Update')),
          ),
        ],
      ),
    );
    _prompting = false;
    if (update == true && url != null) {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } else {
      await widget.api.writeCache(key, latest);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_forced) return widget.child;
    return ForceUpdateScreen(
      url: _forceUrl,
      message: _message,
      onCancel: !_allowSkip
          ? null
          : () => setState(() {
              _skippedForce = true;
              _forced = false;
            }),
    );
  }
}

/// Covers the whole app until the person installs the new version.
class ForceUpdateScreen extends StatelessWidget {
  const ForceUpdateScreen({super.key, this.url, this.message, this.onCancel});

  final String? url;
  final String? message;

  /// Closes the screen for now; it comes back the next time the app is opened.
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: AppColors.ground,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Image.asset(
                    'assets/brand/emblem.png',
                    width: 110,
                    height: 110,
                  ),
                  const SizedBox(height: 26),
                  Text(
                    t('Update required'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    message ??
                        t(
                          'This version of ABVP Connect is no longer supported. Please update to keep using the app.',
                        ),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 15.5,
                      height: 1.45,
                      color: AppColors.muted,
                    ),
                  ),
                  const SizedBox(height: 28),
                  if (url != null)
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: () => launchUrl(
                          Uri.parse(url!),
                          mode: LaunchMode.externalApplication,
                        ),
                        icon: const Icon(Icons.system_update_rounded),
                        label: Text(t('Update now')),
                      ),
                    )
                  else
                    Text(
                      t(
                        'Open the Play Store or App Store and update ABVP Connect.',
                      ),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AppColors.inkSoft),
                    ),
                  if (onCancel != null) ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: TextButton(
                        onPressed: onCancel,
                        child: Text(t('Not now')),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
