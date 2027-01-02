import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n.dart';
import '../links.dart';
import '../state/session.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/motion.dart';
import '../brand.dart';
import 'feed_screen.dart';
import 'member_card_screen.dart';

/// The address a member's QR code holds: their profile on abvpconnect.org.
/// Scanned with any phone camera it opens the profile – in the app when installed, else the website.
String profileUrl({String? username, String? memberId}) =>
    username != null && username.isNotEmpty
    ? 'https://abvpconnect.org/@$username'
    : 'https://abvpconnect.org/people/${Uri.encodeComponent(memberId ?? '')}';

/// My QR code, like WhatsApp: others scan it to open my profile and follow me.
class MyQrScreen extends StatelessWidget {
  const MyQrScreen({super.key, required this.session});
  final Session session;

  @override
  Widget build(BuildContext context) {
    final p = session.me?.profile;
    final username = p?.json['username'] as String?;
    final url = profileUrl(username: username, memberId: p?.memberId);
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(t('My QR code'))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.cardLine),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x14000000),
                    blurRadius: 18,
                    offset: Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                children: [
                  Initials(p?.fullName ?? '', size: 64, photoUrl: p?.photoUrl),
                  const SizedBox(height: 10),
                  NameWithBadge(
                    p?.fullName ?? '',
                    verified: p?.verified ?? false,
                    style: text.titleLarge,
                    badgeSize: 18,
                  ),
                  if (username != null && username.isNotEmpty)
                    Text(
                      '@$username',
                      style: text.bodyMedium?.copyWith(color: AppColors.muted),
                    ),
                  if (p?.memberId != null)
                    Text(
                      p!.memberId!,
                      style: text.bodySmall?.copyWith(
                        fontFamily: 'monospace',
                        color: AppColors.muted,
                      ),
                    ),
                  const SizedBox(height: 16),
                  AspectRatio(
                    aspectRatio: 1,
                    child: QrImageView(
                      data: url,
                      errorCorrectionLevel: QrErrorCorrectLevel.Q,
                      padding: EdgeInsets.zero,
                      eyeStyle: const QrEyeStyle(
                        eyeShape: QrEyeShape.square,
                        color: Color(0xFF13234B),
                      ),
                      dataModuleStyle: const QrDataModuleStyle(
                        dataModuleShape: QrDataModuleShape.square,
                        color: Color(0xFF13234B),
                      ),
                      embeddedImage: brandLogoImage(),
                      embeddedImageStyle: const QrEmbeddedImageStyle(
                        size: Size(56, 56),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Text(
              t(
                'Others can scan this with their phone camera or the ABVP Connect app to open your profile.',
              ),
              textAlign: TextAlign.center,
              style: text.bodyMedium?.copyWith(color: AppColors.muted),
            ),
            const SizedBox(height: 8),
            Center(
              child: TextButton.icon(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => MemberCardScreen(session: session),
                  ),
                ),
                icon: const Icon(Icons.badge_outlined),
                label: Text(t('Membership card')),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => SharePlus.instance.share(
                      ShareParams(uri: Uri.parse(url)),
                    ),
                    icon: const Icon(Icons.ios_share_rounded),
                    label: Text(t('Share')),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => Navigator.pushReplacement(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ScanQrScreen(session: session),
                      ),
                    ),
                    icon: const Icon(Icons.qr_code_scanner_rounded),
                    label: Text(t('Scan')),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Scan a member's QR code (or any ABVP Connect link) to open it in the app.
class ScanQrScreen extends StatefulWidget {
  const ScanQrScreen({super.key, required this.session});
  final Session session;

  @override
  State<ScanQrScreen> createState() => _ScanQrScreenState();
}

class _ScanQrScreenState extends State<ScanQrScreen> {
  final _scanner = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
  );
  bool _done = false;

  @override
  void dispose() {
    _scanner.dispose();
    super.dispose();
  }

  Future<void> _found(BarcodeCapture c) async {
    if (_done) return;
    final raw = c.barcodes
        .map((b) => b.rawValue)
        .whereType<String>()
        .firstOrNull
        ?.trim();
    if (raw == null || raw.isEmpty) return;
    _done = true;
    await _scanner.stop();
    if (!mounted) return;
    final uri = Uri.tryParse(raw);
    final nav = Navigator.of(context);
    // A member's profile, post or event: open it here, in place of the scanner.
    final screen = uri == null
        ? null
        : AbvpLinks.screenFor(widget.session, uri);
    if (screen != null) {
      nav.pushReplacement(MaterialPageRoute(builder: (_) => screen));
      return;
    }
    // An ABVP member number on its own.
    if (RegExp(r'^ABVP-[A-Z0-9-]+$', caseSensitive: false).hasMatch(raw)) {
      nav.pushReplacement(
        MaterialPageRoute(
          builder: (_) => MemberProfileScreen(
            session: widget.session,
            memberId: raw.toUpperCase(),
          ),
        ),
      );
      return;
    }
    // Anything else: show what it says, and let the person choose.
    final isLink =
        uri != null && (uri.scheme == 'https' || uri.scheme == 'http');
    final open = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t('Not an ABVP Connect code')),
        content: SelectableText(raw),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(t('Scan again')),
          ),
          if (isLink)
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(t('Open link')),
            ),
        ],
      ),
    );
    if (open == true && isLink) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
    if (!mounted) return;
    _done = false;
    await _scanner.start();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(t('Scan QR code')),
        actions: [
          IconButton(
            tooltip: t('Torch'),
            icon: const Icon(Icons.flashlight_on_outlined),
            onPressed: () => _scanner.toggleTorch(),
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _scanner,
            onDetect: _found,
            errorBuilder: (context, error) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  error.errorCode == MobileScannerErrorCode.permissionDenied
                      ? t('Allow camera access in Settings to scan QR codes.')
                      : t('The camera could not start.'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            ),
          ),
          // A square guide in the middle.
          IgnorePointer(
            child: Center(
              child: Container(
                width: 250,
                height: 250,
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.white, width: 3),
                  borderRadius: BorderRadius.circular(24),
                ),
              ),
            ),
          ),
          Positioned(
            left: 24,
            right: 24,
            bottom: 40,
            child: Column(
              children: [
                Text(
                  t("Point the camera at a member's QR code"),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: AppText.body,
                  ),
                ),
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white54),
                  ),
                  onPressed: () => Navigator.pushReplacement(
                    context,
                    MaterialPageRoute(
                      builder: (_) => MyQrScreen(session: widget.session),
                    ),
                  ),
                  icon: const Icon(Icons.qr_code_2_rounded),
                  label: Text(t('My QR code')),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
