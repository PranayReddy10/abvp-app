import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../brand.dart';
import '../l10n.dart';
import '../models.dart';
import '../state/session.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/empty_state.dart';
import '../widgets/motion.dart';
import 'qr_screen.dart';

/// The digital membership card: photo, member number, prant, vibhag, blood group
/// and a QR code that opens the profile. Saved or shared as a picture, so it can be printed.
class MemberCardScreen extends StatefulWidget {
  const MemberCardScreen({super.key, required this.session});
  final Session session;

  @override
  State<MemberCardScreen> createState() => _MemberCardScreenState();
}

class _MemberCardScreenState extends State<MemberCardScreen> {
  final _card = GlobalKey();
  bool _busy = false;

  /// The card as a sharp picture, four times its on-screen size.
  Future<Uint8List> _picture() async {
    final boundary =
        _card.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 4);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  }

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      if (!await Gal.hasAccess() && !await Gal.requestAccess()) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(t('Allow access to Photos to save the card.')),
          ),
        );
        return;
      }
      await Gal.putImageBytes(
        await _picture(),
        name: 'abvp-card-${DateTime.now().millisecondsSinceEpoch}',
      );
      messenger.showSnackBar(
        SnackBar(content: Text(t('Card saved to your photos.'))),
      );
    } catch (_) {
      messenger.showSnackBar(
        SnackBar(content: Text(t('Could not save the card. Try again.'))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _share() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/abvp-membership-card.png');
      await file.writeAsBytes(await _picture(), flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'image/png')],
          text: t('My ABVP membership card'),
        ),
      );
    } catch (_) {
      messenger.showSnackBar(
        SnackBar(content: Text(t('Could not share the card. Try again.'))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.session.me?.profile;
    final text = Theme.of(context).textTheme;
    final ready = p != null && p.memberId != null && p.status == 'approved';
    return Scaffold(
      appBar: AppBar(title: Text(t('Membership card'))),
      body: SafeArea(
        child: !ready
            ? EmptyState(
                icon: Icons.badge_outlined,
                title: t('Membership card'),
                message: t(
                  'Your membership card appears here once your membership is approved.',
                ),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
                children: [
                  Center(
                    child: FittedBox(
                      child: RepaintBoundary(
                        key: _card,
                        child: MemberCard(profile: p),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _busy ? null : _share,
                          icon: const Icon(Icons.ios_share_rounded),
                          label: Text(t('Share')),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _busy ? null : _save,
                          icon: const Icon(Icons.download_rounded),
                          label: Text(t('Save to photos')),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    t(
                      'To print it, share the card and choose Print, or print the saved photo.',
                    ),
                    textAlign: TextAlign.center,
                    style: text.bodySmall?.copyWith(color: AppColors.muted),
                  ),
                ],
              ),
      ),
    );
  }
}

/// The card itself. Always drawn light, like a printed card, whatever the app theme.
class MemberCard extends StatelessWidget {
  const MemberCard({super.key, required this.profile});
  final Profile profile;

  static const _ink = Color(0xFF2B1710);
  static const _muted = Color(0xFF7A6255);
  static const _paper = Color(0xFFFFFBF5);
  static const _rule = Color(0xFFEBDCCB);
  static const _cream = Color(0xFFFFF6EC);
  static const _creamSoft = Color(0xFFF3CFC2);

  String? _area(String key, int index) {
    final unit = profile.json['org_unit'] as Map<String, dynamic>?;
    final named = unit?[key] as String?;
    if (named != null && named.isNotEmpty) return named;
    final parts = (unit?['label'] as String? ?? '').split(' › ');
    return parts.length > index && parts[index].trim().isNotEmpty
        ? parts[index].trim()
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final p = profile;
    final since = DateTime.tryParse(p.json['approved_at'] as String? ?? '');
    final blood = p.json['blood_group'] as String?;
    final url = profileUrl(username: p.username, memberId: p.memberId);
    final facts = <(String, String)>[
      (t('Member ID'), p.memberId ?? '–'),
      (t('Blood group'), (blood == null || blood.isEmpty) ? '–' : blood),
      (t('Prant'), _area('prant_name', 0) ?? '–'),
      (t('Vibhag'), _area('vibhag_name', 1) ?? '–'),
    ];
    return Container(
      width: 320,
      decoration: BoxDecoration(
        color: _paper,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _rule),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Maroon head with the emblem; the photo overlaps its lower edge.
          SizedBox(
            height: 168,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  height: 116,
                  color: AppColors.maroon,
                  child: Stack(
                    children: [
                      Positioned(
                        right: -48,
                        top: -56,
                        child: Container(
                          width: 180,
                          height: 180,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: AppColors.maroonDark.withValues(alpha: .5),
                              width: 24,
                            ),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              padding: const EdgeInsets.all(2),
                              decoration: const BoxDecoration(
                                color: Colors.white,
                                shape: BoxShape.circle,
                              ),
                              child: ClipOval(
                                child: Image(image: brandLogoImage()),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'ABVP Connect',
                                    style: TextStyle(
                                      fontFamily: 'Anek',
                                      fontWeight: FontWeight.w700,
                                      fontSize: 18,
                                      height: 1.1,
                                      color: _cream,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    t('Membership card'),
                                    style: const TextStyle(
                                      fontFamily: 'Mukta',
                                      fontSize: 12.5,
                                      color: _creamSoft,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: 64,
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: const BoxDecoration(
                        color: _paper,
                        shape: BoxShape.circle,
                      ),
                      child: Initials(
                        p.fullName,
                        size: 96,
                        photoUrl: p.photoUrl,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              children: [
                NameWithBadge(
                  p.fullName,
                  verified: p.verified,
                  badgeSize: 18,
                  style: const TextStyle(
                    fontFamily: 'Anek',
                    fontWeight: FontWeight.w700,
                    fontSize: 22,
                    height: 1.15,
                    color: _ink,
                  ),
                ),
                if (p.username != null && p.username!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      '@${p.username}',
                      style: const TextStyle(
                        fontFamily: 'Mukta',
                        fontSize: 13.5,
                        color: _muted,
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                Container(width: 40, height: 3, color: AppColors.gold),
                const SizedBox(height: 16),
                // Two columns of facts.
                for (var r = 0; r < facts.length; r += 2)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final f in facts.sublist(r, r + 2))
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  f.$1,
                                  style: const TextStyle(
                                    fontFamily: 'Mukta',
                                    fontSize: 11.5,
                                    color: _muted,
                                  ),
                                ),
                                Text(
                                  f.$2,
                                  maxLines: f.$1 == t('Member ID') ? 1 : 2,
                                  softWrap: f.$1 != t('Member ID'),
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: 'Mukta',
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                    height: 1.2,
                                    color: _ink,
                                    fontFeatures: [
                                      ui.FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          Container(height: 1, color: _rule),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
            child: Row(
              children: [
                Container(
                  width: 88,
                  height: 88,
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: _rule),
                  ),
                  child: QrImageView(
                    data: url,
                    errorCorrectionLevel: QrErrorCorrectLevel.M,
                    padding: EdgeInsets.zero,
                    eyeStyle: const QrEyeStyle(
                      eyeShape: QrEyeShape.square,
                      color: _ink,
                    ),
                    dataModuleStyle: const QrDataModuleStyle(
                      dataModuleShape: QrDataModuleShape.square,
                      color: _ink,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (since != null) ...[
                        Text(
                          t('Member since'),
                          style: const TextStyle(
                            fontFamily: 'Mukta',
                            fontSize: 11.5,
                            color: _muted,
                          ),
                        ),
                        Text(
                          '${_month(since.month)} ${since.year}',
                          style: const TextStyle(
                            fontFamily: 'Mukta',
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            color: _ink,
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      Text(
                        t('Scan to open my profile'),
                        style: const TextStyle(
                          fontFamily: 'Mukta',
                          fontSize: 12,
                          height: 1.25,
                          color: _muted,
                        ),
                      ),
                      const Text(
                        'abvpconnect.org',
                        style: TextStyle(
                          fontFamily: 'Mukta',
                          fontWeight: FontWeight.w700,
                          fontSize: 12.5,
                          color: AppColors.maroon,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Container(height: 6, color: AppColors.gold),
        ],
      ),
    );
  }

  static String _month(int m) => const [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ][m - 1];
}
