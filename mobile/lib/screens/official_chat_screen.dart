import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../api/api_client.dart';
import '../l10n.dart';
import '../links.dart';
import '../rate_app.dart';
import '../state/session.dart';
import '../theme.dart';
import '../util/open_link.dart';
import '../widgets/loader.dart';
import '../widgets/net_image.dart';
import 'feed_screen.dart' show openPhoto;
import 'chats_screen.dart';

typedef Json = Map<String, dynamic>;

/// The official ABVP Connect chat: updates sent to every member from the admin panel
/// (new app versions, circulars, events). One way only, like WhatsApp's update messages:
/// members can read and open links but there is no reply box.
class OfficialChatScreen extends StatefulWidget {
  const OfficialChatScreen({super.key, required this.session});
  final Session session;

  @override
  State<OfficialChatScreen> createState() => _OfficialChatScreenState();
}

class _OfficialChatScreenState extends State<OfficialChatScreen> {
  List<Json>? _messages;
  String? _error;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final res = await widget.session.api.get('/chats/official') as Json;
      final list = (res['messages'] as List).cast<Json>();
      if (!mounted) return;
      setState(() {
        _messages = list;
        _error = null;
      });
      if (list.isNotEmpty) {
        final d = await widget.session.api.post('/chats/official/read', {
          'id': list.last['id'],
        });
        if (d is Map) ChatBadge.set(d.cast<String, dynamic>());
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = t('Could not load. Pull down to try again.'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final msgs = _messages;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.ground,
        appBar: PreferredSize(
          preferredSize: const Size.fromHeight(kToolbarHeight + 8),
          child: DecoratedBox(
            decoration: const BoxDecoration(gradient: AppColors.heroGradient),
            child: SafeArea(
              bottom: false,
              child: SizedBox(
                height: kToolbarHeight + 8,
                child: Row(
                  children: [
                    const BackButton(color: Colors.white),
                    const OfficialAvatar(size: 40),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Flexible(
                                child: Text(
                                  'ABVP Connect',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'Anek',
                                    fontWeight: FontWeight.w800,
                                    fontSize: AppText.title,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(
                                Icons.verified_rounded,
                                size: 17,
                                color: Colors.white,
                                semanticLabel: t('Official'),
                              ),
                            ],
                          ),
                          Text(
                            t('Official updates'),
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: AppText.label,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                ),
              ),
            ),
          ),
        ),
        body: Column(
          children: [
            Expanded(
              child: RefreshIndicator(
                onRefresh: _load,
                child: msgs == null && _error == null
                    ? const Center(child: CircularProgressIndicator())
                    : ListView(
                        controller: _scroll,
                        reverse: true,
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(12, 16, 12, 16),
                        children: [
                          if (_error != null)
                            EmptyNote(_error!)
                          else if (msgs!.isEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 80),
                              child: Text(
                                t(
                                  'Updates from ABVP Connect will appear here.',
                                ),
                                textAlign: TextAlign.center,
                                style: TextStyle(color: AppColors.muted),
                              ),
                            )
                          else
                            for (final (i, m) in msgs.reversed.indexed) ...[
                              _OfficialBubble(
                                message: m,
                                session: widget.session,
                              ),
                              if (_dayChanges(msgs.reversed.toList(), i))
                                _DayLabel(m['at'] as String?),
                            ],
                        ],
                      ),
              ),
            ),
            // One way: no reply box, like WhatsApp's update messages.
            SafeArea(
              top: false,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  border: Border(top: BorderSide(color: AppColors.cardLine)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.lock_outline_rounded,
                      size: 16,
                      color: AppColors.muted,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        t('Only ABVP Connect can send messages here'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: AppColors.muted,
                          fontSize: AppText.label,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// In a reversed list a day label sits after the oldest message of that day.
  static bool _dayChanges(List<Json> newestFirst, int i) {
    if (i == newestFirst.length - 1) return true;
    final a = _day(newestFirst[i]['at'] as String?);
    final b = _day(newestFirst[i + 1]['at'] as String?);
    return a != b;
  }

  static DateTime? _day(String? iso) {
    if (iso == null) return null;
    final d = DateTime.parse(iso).toLocal();
    return DateTime(d.year, d.month, d.day);
  }
}

class _DayLabel extends StatelessWidget {
  const _DayLabel(this.iso);
  final String? iso;

  @override
  Widget build(BuildContext context) {
    if (iso == null) return const SizedBox.shrink();
    final d = DateTime.parse(iso!).toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final that = DateTime(d.year, d.month, d.day);
    final label = that == today
        ? t('Today')
        : that == today.subtract(const Duration(days: 1))
        ? t('Yesterday')
        : DateFormat('d MMMM y').format(d);
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 12),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.cardLine),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: AppText.xs,
            fontWeight: FontWeight.w700,
            color: AppColors.muted,
          ),
        ),
      ),
    );
  }
}

/// A button in an update: "Update now" opens the store, abvpconnect.org pages open the
/// matching screen in the app, anything else opens as a web link.
Future<void> openUpdateLink(
  BuildContext context,
  Session session,
  String url,
) async {
  final uri = Uri.tryParse(url.trim());
  if (uri == null) return;
  final ours =
      uri.host == 'abvpconnect.org' || uri.host == 'www.abvpconnect.org';
  final path = uri.path.replaceAll(RegExp(r'/+$'), '');
  if (ours && (path == '/app' || path == '/download')) {
    await RateApp.openStore(session);
    return;
  }
  final screen = ours ? AbvpLinks.screenFor(session, uri) : null;
  if (screen != null) {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    return;
  }
  await openLink(url);
}

class _OfficialBubble extends StatelessWidget {
  const _OfficialBubble({required this.message, required this.session});
  final Json message;
  final Session session;

  @override
  Widget build(BuildContext context) {
    final link = message['link_url'] as String?;
    final image = message['image_url'] as String?;
    final at = message['at'] as String?;
    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.84,
        ),
        child: Container(
          margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(4),
              topRight: Radius.circular(18),
              bottomLeft: Radius.circular(18),
              bottomRight: Radius.circular(18),
            ),
            border: Border.all(color: AppColors.cardLine),
            boxShadow: AppShadow.card,
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (image != null && image.isNotEmpty)
                GestureDetector(
                  onTap: () => openPhoto(context, image),
                  child: Semantics(
                    image: true,
                    label: t('Picture'),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 360),
                      child: NetImage(
                        image,
                        fit: BoxFit.cover,
                        width: double.infinity,
                        placeholder: AspectRatio(
                          aspectRatio: 4 / 3,
                          child: ColoredBox(color: AppColors.cardLine),
                        ),
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                child: SelectableText(
                  message['body'] as String? ?? '',
                  style: TextStyle(
                    fontSize: AppText.body,
                    height: 1.4,
                    color: AppColors.ink,
                  ),
                ),
              ),
              if (at != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                  child: Text(
                    DateFormat('h:mm a').format(DateTime.parse(at).toLocal()),
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: AppText.xs,
                      color: AppColors.muted,
                    ),
                  ),
                ),
              if (link != null && link.isNotEmpty) ...[
                Divider(height: 1, color: AppColors.cardLine),
                InkWell(
                  onTap: () => openUpdateLink(context, session, link),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.open_in_new_rounded,
                          size: 18,
                          color: AppColors.saffronInk,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            (message['link_label'] as String?) ??
                                t('Open link'),
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppColors.saffronInk,
                              fontWeight: FontWeight.w700,
                              fontSize: AppText.body,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The round ABVP Connect picture used for the official chat.
class OfficialAvatar extends StatelessWidget {
  const OfficialAvatar({super.key, this.size = 52});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    padding: EdgeInsets.all(size * 0.12),
    decoration: const BoxDecoration(
      shape: BoxShape.circle,
      color: Colors.white,
    ),
    child: Image.asset('assets/brand/emblem.png', fit: BoxFit.contain),
  );
}
