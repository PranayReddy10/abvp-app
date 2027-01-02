import 'dart:ui' as ui;
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../api/api_client.dart';
import '../l10n.dart';
import '../state/session.dart';
import '../theme.dart';
import '../widgets/blocking.dart';
import '../widgets/common.dart';
import '../widgets/kit.dart';
import '../widgets/loader.dart';
import '../widgets/motion.dart';
import '../util/haptics.dart';
import 'feed_screen.dart';
import 'official_chat_screen.dart';
import '../widgets/empty_state.dart';

typedef Json = Map<String, dynamic>;

/// Unread chats + waiting requests, for the chat icon badge. `enabled` turns false when
/// admins switch chat off (the icon then hides).
class ChatBadge {
  static final counts = ValueNotifier<(int, int)>((0, 0));
  static final enabled = ValueNotifier<bool>(true);

  /// The official ABVP Connect chat: unread updates and the newest one (for the pinned row).
  static final official = ValueNotifier<(int, Map<String, dynamic>?)>((
    0,
    null,
  ));

  static int get total => counts.value.$1 + counts.value.$2 + official.value.$1;

  static Future<void> refresh(Session session) async {
    try {
      final d = await session.api.get('/chats/unread') as Map<String, dynamic>;
      enabled.value = true;
      set(d);
    } on ApiException catch (e) {
      if (e.code == 'CHAT_OFF' || e.code == 'PROFILE_REQUIRED') {
        enabled.value = false;
      }
    } catch (_) {}
  }

  static void set(Map<String, dynamic> d) {
    if (d.containsKey('official_unread')) {
      official.value = (
        (d['official_unread'] as num?)?.toInt() ?? 0,
        d.containsKey('official_last')
            ? (d['official_last'] as Map?)?.cast<String, dynamic>()
            : official.value.$2,
      );
    }
    counts.value = (
      (d['unread_chats'] as num?)?.toInt() ?? counts.value.$1,
      (d['requests'] as num?)?.toInt() ?? counts.value.$2,
    );
  }
}

/// The chat-bubble icon in the top bar, with the unread count; hidden when chat is off.
class ChatIconButton extends StatefulWidget {
  const ChatIconButton({super.key, required this.session, this.light = false});
  final Session session;
  final bool light;

  @override
  State<ChatIconButton> createState() => _ChatIconButtonState();
}

class _ChatIconButtonState extends State<ChatIconButton> {
  @override
  void initState() {
    super.initState();
    ChatBadge.refresh(widget.session);
  }

  Future<void> _open() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ChatsScreen(session: widget.session)),
    );
    ChatBadge.refresh(widget.session);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: ChatBadge.enabled,
    builder: (_, on, _) => !on
        ? const SizedBox.shrink()
        : ListenableBuilder(
            listenable: Listenable.merge([
              ChatBadge.counts,
              ChatBadge.official,
            ]),
            builder: (_, _) {
              final n = ChatBadge.total;
              if (!widget.light) {
                return CircleIconButton(
                  icon: Icons.chat_bubble_outline_rounded,
                  tooltip: t('Messages'),
                  badge: n > 0 ? n : null,
                  onTap: _open,
                );
              }
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Material(
                    color: Colors.white.withValues(alpha: 0.18),
                    shape: const CircleBorder(),
                    child: IconButton(
                      tooltip: t('Messages'),
                      icon: const Icon(
                        Icons.chat_bubble_outline_rounded,
                        color: Colors.white,
                      ),
                      onPressed: _open,
                    ),
                  ),
                  if (n > 0)
                    Positioned(
                      right: -2,
                      top: -2,
                      child: Container(
                        constraints: const BoxConstraints(minWidth: 18),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.bad,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.white, width: 1.5),
                        ),
                        child: Text(
                          n > 99 ? '99+' : '$n',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: AppText.xs,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
  );
}

/// Opens (or starts) the chat with a member, e.g. from the Message button on a profile.
Future<void> openChatWith(
  BuildContext context,
  Session session,
  String memberId,
) async {
  try {
    final c = await session.api.post('/chats', {'member_id': memberId}) as Json;
    if (!context.mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            DirectChatScreen(session: session, chatId: c['id'] as int, chat: c),
      ),
    );
  } on ApiException catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }
}

/// "Send in chat": pick people to send a post to (recent chats first, or search).
Future<void> sendPostInChat(
  BuildContext context,
  Session session,
  int postId,
) async {
  final sent = await showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _SendSheet(session: session, postId: postId),
  );
  if (sent != null && sent > 0 && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(sent == 1 ? t('Sent') : t('Sent to {n}', {'n': '$sent'})),
      ),
    );
  }
}

class ChatsScreen extends StatefulWidget {
  const ChatsScreen({super.key, required this.session, this.requests = false});
  final Session session;
  final bool requests;

  @override
  State<ChatsScreen> createState() => _ChatsScreenState();
}

class _ChatsScreenState extends State<ChatsScreen> {
  late bool _requests = widget.requests;
  bool _unreadOnly = false;
  bool _searching = false;
  final _query = TextEditingController();
  List<Json>? _chats;
  String? _error;
  Timer? _poll;

  ApiClient get api => widget.session.api;

  @override
  void initState() {
    super.initState();
    _load();
    // New messages show up while the list is open.
    _poll = Timer.periodic(
      const Duration(seconds: 10),
      (_) => _load(quiet: true),
    );
  }

  @override
  void dispose() {
    _poll?.cancel();
    _query.dispose();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    try {
      final res = await api.getWithMeta(
        '/chats${_requests ? '?box=requests' : ''}',
      );
      ChatBadge.set((res['meta'] as Map?)?.cast<String, dynamic>() ?? {});
      if (!mounted) return;
      setState(() {
        _chats = (res['data'] as List).cast<Json>();
        _error = null;
      });
    } on ApiException catch (e) {
      if (!quiet && mounted) setState(() => _error = e.message);
    } catch (_) {
      if (!quiet && mounted) {
        setState(() => _error = t('Could not load. Pull down to try again.'));
      }
    }
  }

  void _switch(bool requests, {bool unread = false}) {
    if (requests == _requests) {
      setState(() => _unreadOnly = unread);
      return;
    }
    setState(() {
      _requests = requests;
      _unreadOnly = unread;
      _chats = null;
    });
    _load();
  }

  List<Json> _shown(List<Json> all) {
    final q = _query.text.trim().toLowerCase();
    return [
      for (final c in all)
        if ((!_unreadOnly || ((c['unread'] as num?) ?? 0) > 0) &&
            (q.isEmpty ||
                '${c['with']?['name'] ?? ''} ${c['with']?['username'] ?? ''}'
                    .toLowerCase()
                    .contains(q)))
          c,
    ];
  }

  Future<void> _open(Json c) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => DirectChatScreen(
          session: widget.session,
          chatId: c['id'] as int,
          chat: c,
        ),
      ),
    );
    _load(quiet: true);
  }

  Future<void> _openOfficial() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => OfficialChatScreen(session: widget.session),
      ),
    );
    _load(quiet: true);
  }

  Future<void> _delete(Json c) async {
    final name = (c['with']?['name'] as String?) ?? '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t('Delete chat?')),
        content: Text(
          t(
            'Messages with {name} are removed for you only. They keep their copy.',
            {'name': name},
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(t('Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(t('Delete'), style: TextStyle(color: AppColors.bad)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final d = await api.delete('/chats/${c['id']}') as Map<String, dynamic>;
      ChatBadge.set(d);
      _load(quiet: true);
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  Future<void> _newMessage() async {
    final person = await showModalBottomSheet<Json>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _PeoplePicker(session: widget.session),
    );
    if (person == null || !mounted) return;
    await openChatWith(context, widget.session, person['member_id'] as String);
    _load(quiet: true);
  }

  @override
  Widget build(BuildContext context) {
    final chats = _chats == null ? null : _shown(_chats!);
    final top = MediaQuery.paddingOf(context).top;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.ground,
        body: Stack(
          children: [
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: top + 260,
              child: const _HeaderArt(),
            ),
            Column(
              children: [
                _ChatsHeader(
                  searching: _searching,
                  query: _query,
                  onQuery: () => setState(() {}),
                  onSearch: () => setState(() {
                    _searching = !_searching;
                    if (!_searching) _query.clear();
                  }),
                  onNew: _newMessage,
                ),
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: AppColors.ground,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(26),
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        ValueListenableBuilder<(int, int)>(
                          valueListenable: ChatBadge.counts,
                          builder: (_, n, _) => SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                            child: Row(
                              children: [
                                _Tab(
                                  label: t('All'),
                                  icon: Icons.forum_outlined,
                                  count: 0,
                                  selected: !_requests && !_unreadOnly,
                                  onTap: () => _switch(false),
                                ),
                                const SizedBox(width: 8),
                                _Tab(
                                  label: t('Unread'),
                                  icon: Icons.mark_chat_unread_outlined,
                                  count: n.$1,
                                  selected: !_requests && _unreadOnly,
                                  onTap: () => _switch(false, unread: true),
                                ),
                                const SizedBox(width: 8),
                                _Tab(
                                  label: t('Requests'),
                                  icon: Icons.person_add_alt_1_outlined,
                                  count: n.$2,
                                  selected: _requests,
                                  onTap: () => _switch(true),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Expanded(
                          child: RefreshIndicator(
                            onRefresh: _load,
                            child: chats == null && _error == null
                                ? const SkeletonList(
                                    rows: 7,
                                    kind: SkeletonKind.chatList,
                                  )
                                : ListView(
                                    physics:
                                        const AlwaysScrollableScrollPhysics(),
                                    padding: const EdgeInsets.only(bottom: 90),
                                    children: [
                                      if (!_requests &&
                                          _query.text.trim().isEmpty)
                                        ValueListenableBuilder(
                                          valueListenable: ChatBadge.official,
                                          builder: (_, o, _) =>
                                              o.$2 == null ||
                                                  (_unreadOnly && o.$1 == 0)
                                              ? const SizedBox.shrink()
                                              : Column(
                                                  children: [
                                                    _OfficialTile(
                                                      last: o.$2!,
                                                      unread: o.$1,
                                                      onTap: _openOfficial,
                                                    ),
                                                    Divider(
                                                      height: 1,
                                                      indent: 84,
                                                      endIndent: 16,
                                                      color: AppColors.cardLine,
                                                    ),
                                                  ],
                                                ),
                                        ),
                                      if (_error != null)
                                        EmptyNote(_error!)
                                      else if (chats!.isEmpty)
                                        _query.text.trim().isNotEmpty ||
                                                _unreadOnly
                                            ? EmptyState(
                                                top: 24,
                                                icon: _unreadOnly
                                                    ? Icons.done_all_rounded
                                                    : Icons.search_off_rounded,
                                                title: _unreadOnly
                                                    ? t('All caught up')
                                                    : t('No chats found'),
                                                message: _unreadOnly
                                                    ? t(
                                                        'You have read every message.',
                                                      )
                                                    : t(
                                                        'Try another name or username.',
                                                      ),
                                              )
                                            : _Empty(
                                                requests: _requests,
                                                onNew: _newMessage,
                                              )
                                      else ...[
                                        if (_requests)
                                          Padding(
                                            padding: const EdgeInsets.fromLTRB(
                                              20,
                                              0,
                                              20,
                                              8,
                                            ),
                                            child: Text(
                                              t(
                                                'Messages from people you don\'t follow. They won\'t know you\'ve seen them until you reply or accept.',
                                              ),
                                              style: TextStyle(
                                                color: AppColors.muted,
                                                fontSize: AppText.label,
                                              ),
                                            ),
                                          ),
                                        for (final (i, c) in chats.indexed) ...[
                                          if (i > 0)
                                            Divider(
                                              height: 1,
                                              indent: 84,
                                              endIndent: 16,
                                              color: AppColors.cardLine,
                                            ),
                                          _ChatTile(
                                            chat: c,
                                            onTap: () => _open(c),
                                            onLongPress: () => _delete(c),
                                          ),
                                        ],
                                      ],
                                    ],
                                  ),
                          ),
                        ),
                      ],
                    ),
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

/// Maroon to saffron, like the Home greeting card (Bharat look).
const _chatGradient = AppColors.heroGradient;

/// Maroon-to-saffron header with rangoli-like rings.
class _HeaderArt extends StatelessWidget {
  const _HeaderArt();

  @override
  Widget build(BuildContext context) {
    Widget ring(double size, double a) => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: Colors.white.withValues(alpha: a),
          width: size / 9,
        ),
      ),
    );
    return DecoratedBox(
      decoration: const BoxDecoration(gradient: _chatGradient),
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          Positioned(right: -40, top: -30, child: ring(170, 0.08)),
          Positioned(right: 70, top: 60, child: ring(60, 0.07)),
          Positioned(left: -30, bottom: 10, child: ring(120, 0.05)),
        ],
      ),
    );
  }
}

class _ChatsHeader extends StatelessWidget {
  const _ChatsHeader({
    required this.searching,
    required this.query,
    required this.onQuery,
    required this.onSearch,
    required this.onNew,
  });
  final bool searching;
  final TextEditingController query;
  final VoidCallback onQuery;
  final VoidCallback onSearch;
  final VoidCallback onNew;

  @override
  Widget build(BuildContext context) {
    final canPop = Navigator.of(context).canPop();
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(canPop ? 4 : 20, 6, 10, 16),
        child: Column(
          children: [
            Row(
              children: [
                if (canPop)
                  const BackButton(color: Colors.white)
                else
                  const SizedBox.shrink(),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'ABVP Connect',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.85),
                          fontSize: AppText.label,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.3,
                        ),
                      ),
                      Text(
                        t('Chats'),
                        style: const TextStyle(
                          fontFamily: 'Anek',
                          color: Colors.white,
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          height: 1.1,
                        ),
                      ),
                    ],
                  ),
                ),
                _HeaderButton(
                  icon: searching ? Icons.close_rounded : Icons.search_rounded,
                  tooltip: searching ? t('Close') : t('Search chats'),
                  onTap: onSearch,
                ),
                const SizedBox(width: 8),
                _HeaderButton(
                  icon: Icons.edit_square,
                  tooltip: t('New message'),
                  onTap: onNew,
                  filled: true,
                ),
              ],
            ),
            if (searching)
              Padding(
                padding: EdgeInsets.only(top: 12, left: canPop ? 12 : 0),
                child: TextField(
                  controller: query,
                  autofocus: true,
                  onChanged: (_) => onQuery(),
                  textInputAction: TextInputAction.search,
                  style: const TextStyle(color: Colors.white),
                  cursorColor: Colors.white,
                  decoration: InputDecoration(
                    hintText: t('Search chats'),
                    hintStyle: TextStyle(
                      color: Colors.white.withValues(alpha: 0.8),
                    ),
                    prefixIcon: const Icon(
                      Icons.search_rounded,
                      color: Colors.white,
                    ),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.18),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                      borderSide: BorderSide.none,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                      borderSide: const BorderSide(color: Colors.white),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _HeaderButton extends StatelessWidget {
  const _HeaderButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.filled = false,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Material(
      color: filled
          ? Colors.white.withValues(alpha: 0.95)
          : Colors.white.withValues(alpha: 0.16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Icon(
            icon,
            size: 22,
            color: filled ? AppColors.saffron : Colors.white,
          ),
        ),
      ),
    ),
  );
}

class _Tab extends StatelessWidget {
  const _Tab({
    required this.label,
    required this.icon,
    required this.count,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final IconData icon;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: selected ? AppColors.inkFill : AppColors.surface,
    elevation: selected ? 2 : 0,
    shadowColor: AppColors.maroon.withValues(alpha: 0.4),
    shape: StadiumBorder(
      side: BorderSide(
        color: selected ? AppColors.inkFill : AppColors.cardLine,
      ),
    ),
    child: InkWell(
      customBorder: const StadiumBorder(),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 17,
              color: selected ? Colors.white : AppColors.muted,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: selected ? Colors.white : AppColors.ink,
              ),
            ),
            if (count > 0) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: selected ? Colors.white : AppColors.maroon,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$count',
                  style: TextStyle(
                    color: selected ? AppColors.maroon : Colors.white,
                    fontSize: AppText.xs,
                    fontWeight: FontWeight.w800,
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

class _Empty extends StatelessWidget {
  const _Empty({required this.requests, required this.onNew});
  final bool requests;
  final VoidCallback onNew;

  @override
  Widget build(BuildContext context) => requests
      ? EmptyState(
          icon: Icons.mark_chat_unread_outlined,
          title: t('No message requests'),
          message: t(
            'Messages from people you don\'t follow will appear here.',
          ),
        )
      : EmptyState(
          icon: Icons.forum_outlined,
          title: t('Your messages'),
          message: t('Send a message or share a post with another karyakarta.'),
          actionLabel: t('New message'),
          actionIcon: Icons.edit_square,
          onAction: onNew,
        );
}

class _ChatTile extends StatelessWidget {
  const _ChatTile({
    required this.chat,
    required this.onTap,
    required this.onLongPress,
  });
  final Json chat;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final w = (chat['with'] as Map?)?.cast<String, dynamic>() ?? {};
    final last = (chat['last'] as Map?)?.cast<String, dynamic>();
    final unread = (chat['unread'] as num?)?.toInt() ?? 0;
    final name = (w['name'] as String?) ?? t('Member');
    final mine = last?['mine'] == true;
    final seen = last?['seen'] == true;
    var preview = last == null
        ? ''
        : _previewText(last['text'] as String? ?? '');
    if (mine) preview = '${t('You')}: $preview';
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 11, 16, 11),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: unread > 0 ? _chatGradient : null,
              ),
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.ground,
                ),
                child: Initials(
                  name,
                  photoUrl: w['photo_url'] as String?,
                  size: 52,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: NameWithBadge(
                          name,
                          verified: w['verified'] == true,
                          badgeSize: 15,
                          style: TextStyle(
                            fontSize: AppText.body,
                            fontWeight: unread > 0
                                ? FontWeight.w800
                                : FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                      ),
                      if (last?['at'] != null)
                        Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: Text(
                            _short(last!['at'] as String),
                            style: TextStyle(
                              fontSize: AppText.label,
                              color: unread > 0
                                  ? AppColors.saffronInk
                                  : AppColors.muted,
                              fontWeight: unread > 0
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      if (mine) ...[
                        Icon(
                          seen ? Icons.done_all_rounded : Icons.done_rounded,
                          size: 16,
                          color: seen ? AppColors.saffron : AppColors.muted,
                          semanticLabel: seen ? t('Seen') : null,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text(
                          preview,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: AppText.small,
                            color: unread > 0 ? AppColors.ink : AppColors.muted,
                            fontWeight: unread > 0
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                        ),
                      ),
                      if (chat['muted'] == true)
                        Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: Icon(
                            Icons.notifications_off_outlined,
                            size: 16,
                            color: AppColors.muted,
                          ),
                        ),
                      if (unread > 0)
                        Container(
                          margin: const EdgeInsets.only(left: 8),
                          constraints: const BoxConstraints(
                            minWidth: 22,
                            minHeight: 22,
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            gradient: _chatGradient,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            unread > 99 ? '99+' : '$unread',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: AppText.xs,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The pinned ABVP Connect row at the top of the chat list.
class _OfficialTile extends StatelessWidget {
  const _OfficialTile({
    required this.last,
    required this.unread,
    required this.onTap,
  });
  final Json last;
  final int unread;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final at = last['at'] as String?;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 11, 16, 11),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(2),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: _chatGradient,
              ),
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.ground,
                ),
                child: const OfficialAvatar(size: 52),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          'ABVP Connect',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: AppText.body,
                            fontWeight: unread > 0
                                ? FontWeight.w800
                                : FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.verified_rounded,
                        size: 15,
                        color: AppColors.saffron,
                        semanticLabel: t('Official'),
                      ),
                      const Spacer(),
                      Icon(
                        Icons.push_pin_rounded,
                        size: 14,
                        color: AppColors.muted,
                        semanticLabel: t('Pinned'),
                      ),
                      if (at != null)
                        Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: Text(
                            _short(at),
                            style: TextStyle(
                              fontSize: AppText.label,
                              color: unread > 0
                                  ? AppColors.saffronInk
                                  : AppColors.muted,
                              fontWeight: unread > 0
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      if ((last['image_url'] as String?)?.isNotEmpty == true)
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: Icon(
                            Icons.image_outlined,
                            size: 16,
                            color: AppColors.muted,
                            semanticLabel: t('Picture'),
                          ),
                        ),
                      Expanded(
                        child: Text(
                          (last['body'] as String? ?? '').replaceAll('\n', ' '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: AppText.small,
                            color: unread > 0 ? AppColors.ink : AppColors.muted,
                            fontWeight: unread > 0
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                        ),
                      ),
                      if (unread > 0)
                        Container(
                          margin: const EdgeInsets.only(left: 8),
                          constraints: const BoxConstraints(
                            minWidth: 22,
                            minHeight: 22,
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            gradient: _chatGradient,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            unread > 99 ? '99+' : '$unread',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: AppText.xs,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _previewText(String s) => switch (s) {
  'Shared a post' => t('Shared a post'),
  'Shared a profile' => t('Shared a profile'),
  'Message deleted' => t('Message deleted'),
  _ => s,
};

/// Time today, then Yesterday, weekday, date.
String _short(String iso) {
  final d = DateTime.parse(iso).toLocal();
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final that = DateTime(d.year, d.month, d.day);
  if (that == today) return DateFormat('h:mm a').format(d);
  if (that == today.subtract(const Duration(days: 1))) return t('Yesterday');
  if (today.difference(that).inDays < 7) return DateFormat('EEE').format(d);
  return DateFormat('d MMM').format(d);
}

// ── One chat ────────────────────────────────────────────────────────────────

class DirectChatScreen extends StatefulWidget {
  const DirectChatScreen({
    super.key,
    required this.session,
    required this.chatId,
    this.chat,
  });
  final Session session;
  final int chatId;
  final Json? chat;

  @override
  State<DirectChatScreen> createState() => _DirectChatScreenState();
}

class _DirectChatScreenState extends State<DirectChatScreen> {
  late Json? _chat = widget.chat;
  final List<Json> _msgs = [];
  final _text = TextEditingController();
  final _scroll = ScrollController();
  Timer? _poll;
  bool _loading = true;
  bool _hasMore = false;
  bool _loadingOlder = false;
  bool _sending = false;
  bool _accepted = true;
  bool _theyAccepted = true;
  int _theirRead = 0;
  String? _error;
  Json? _replyTo;

  ApiClient get api => widget.session.api;
  int get _lastId => _msgs.isEmpty ? 0 : _msgs.last['id'] as int;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      // The list is reversed: the top (older messages) is the max extent.
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 200) {
        _older();
      }
    });
    _first();
    _poll = Timer.periodic(const Duration(seconds: 3), (_) => _newer());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _meta(Map<String, dynamic>? m) {
    if (m == null) return;
    _theirRead = (m['their_read_id'] as num?)?.toInt() ?? _theirRead;
    _accepted = m['accepted'] as bool? ?? _accepted;
    _theyAccepted = m['they_accepted'] as bool? ?? _theyAccepted;
  }

  Future<void> _first() async {
    try {
      _chat ??= await api.get('/chats/${widget.chatId}') as Json;
      final res = await api.getWithMeta('/chats/${widget.chatId}/messages');
      final meta = (res['meta'] as Map?)?.cast<String, dynamic>();
      _meta(meta);
      _msgs
        ..clear()
        ..addAll((res['data'] as List).cast<Json>());
      _hasMore = meta?['has_more'] == true;
      if (mounted) setState(() => _loading = false);
      _markRead();
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = t('Could not load. Check your connection.');
        });
      }
    }
  }

  Future<void> _newer() async {
    if (_loading || _error != null) return;
    try {
      final res = await api.getWithMeta(
        '/chats/${widget.chatId}/messages?after=$_lastId',
      );
      final fresh = (res['data'] as List).cast<Json>();
      final known = _msgs.map((m) => m['id']).toSet();
      final add = fresh.where((m) => !known.contains(m['id'])).toList();
      final before = (_theirRead, _accepted, _theyAccepted);
      _meta((res['meta'] as Map?)?.cast<String, dynamic>());
      if (!mounted) return;
      if (add.isNotEmpty || before != (_theirRead, _accepted, _theyAccepted)) {
        setState(() => _msgs.addAll(add));
      }
      if (add.any((m) => m['mine'] != true)) _markRead();
    } catch (_) {
      // A missed check is fine: the next one in 3 seconds catches up.
    }
  }

  Future<void> _older() async {
    if (!_hasMore || _loadingOlder || _msgs.isEmpty) return;
    _loadingOlder = true;
    try {
      final res = await api.getWithMeta(
        '/chats/${widget.chatId}/messages?before=${_msgs.first['id']}',
      );
      final meta = (res['meta'] as Map?)?.cast<String, dynamic>();
      if (mounted) {
        setState(() {
          _msgs.insertAll(0, (res['data'] as List).cast<Json>());
          _hasMore = meta?['has_more'] == true;
        });
      }
    } catch (_) {
    } finally {
      _loadingOlder = false;
    }
  }

  Future<void> _markRead() async {
    if (!_accepted || _msgs.isEmpty) return;
    try {
      final d = await api.post('/chats/${widget.chatId}/read', {
        'message_id': _lastId,
      });
      ChatBadge.set((d as Map).cast<String, dynamic>());
    } catch (_) {}
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (text.isEmpty || _sending) return;
    Haptic.tap();
    setState(() => _sending = true);
    try {
      final m = await api.post('/chats/${widget.chatId}/messages', {
        'text': text,
        if (_replyTo != null) 'reply_to_id': _replyTo!['id'],
      }) as Json;
      _text.clear();
      if (!mounted) return;
      setState(() {
        if (!_msgs.any((x) => x['id'] == m['id'])) _msgs.add(m);
        _replyTo = null;
        _accepted = true;
      });
      if (_scroll.hasClients) {
        _scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _accept() async {
    try {
      _chat = await api.post('/chats/${widget.chatId}/accept') as Json;
      if (mounted) setState(() => _accepted = true);
      _markRead();
      ChatBadge.refresh(widget.session);
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  Future<void> _deleteChat() async {
    try {
      final d =
          await api.delete('/chats/${widget.chatId}') as Map<String, dynamic>;
      ChatBadge.set(d);
      if (mounted) Navigator.pop(context);
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  Future<void> _block() async {
    final w = _with;
    final id = w['member_id'] as String?;
    if (id == null) return;
    if (await blockMember(
          context,
          widget.session,
          id,
          (w['name'] as String?) ?? '',
        ) &&
        mounted) {
      await _deleteChat();
    }
  }

  Future<void> _toggleMute() async {
    final muted = !(_chat?['muted'] == true);
    try {
      await api.post('/chats/${widget.chatId}/mute', {'muted': muted});
      if (mounted) setState(() => _chat = {...?_chat, 'muted': muted});
    } catch (_) {}
  }

  Future<void> _actions(Json m) async {
    final mine = m['mine'] == true;
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.reply_rounded),
              title: Text(t('Reply')),
              onTap: () => Navigator.pop(ctx, 'reply'),
            ),
            if ((m['text'] as String?)?.isNotEmpty == true)
              ListTile(
                leading: const Icon(Icons.copy_rounded),
                title: Text(t('Copy')),
                onTap: () => Navigator.pop(ctx, 'copy'),
              ),
            if (mine && m['can_unsend'] == true)
              ListTile(
                leading: Icon(Icons.undo_rounded, color: AppColors.bad),
                title: Text(
                  t('Unsend'),
                  style: TextStyle(color: AppColors.bad),
                ),
                subtitle: Text(t('Removes it for both of you')),
                onTap: () => Navigator.pop(ctx, 'unsend'),
              ),
            if (!mine)
              ListTile(
                leading: Icon(Icons.flag_outlined, color: AppColors.bad),
                title: Text(
                  t('Report'),
                  style: TextStyle(color: AppColors.bad),
                ),
                onTap: () => Navigator.pop(ctx, 'report'),
              ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'reply':
        setState(() => _replyTo = m);
      case 'copy':
        await Clipboard.setData(ClipboardData(text: m['text'] as String));
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(t('Copied'))));
        }
      case 'unsend':
        try {
          await api.delete('/chats/${widget.chatId}/messages/${m['id']}');
          if (mounted) {
            setState(() {
              final i = _msgs.indexWhere((x) => x['id'] == m['id']);
              if (i >= 0) {
                _msgs[i] = {
                  ..._msgs[i],
                  'deleted': true,
                  'text': null,
                  'post': null,
                  'member': null,
                  'can_unsend': false,
                };
              }
            });
          }
        } on ApiException catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text(e.message)));
          }
        }
      case 'report':
        await _report(m);
    }
  }

  Future<void> _report(Json m) async {
    const reasons = {
      'abuse': 'Abusive or hateful',
      'harassment': 'Harassment or threats',
      'spam': 'Spam',
      'private_info': "Shares someone's private details",
      'other': 'Something else',
    };
    final reason = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                t('Why are you reporting this message?'),
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: AppText.body,
                ),
              ),
            ),
            for (final r in reasons.entries)
              ListTile(
                title: Text(t(r.value)),
                onTap: () => Navigator.pop(ctx, r.key),
              ),
          ],
        ),
      ),
    );
    if (reason == null) return;
    try {
      await api.post('/chats/${widget.chatId}/messages/${m['id']}/report', {
        'reason': reason,
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(t('Thanks. Admins will look at this message.')),
          ),
        );
      }
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  Json get _with => (_chat?['with'] as Map?)?.cast<String, dynamic>() ?? {};

  void _doAction(String v) => switch (v) {
    'info' => _openInfo(),
    'profile' => _openProfile(),
    'mute' => _toggleMute(),
    'block' => _block(),
    'delete' => _deleteChat(),
    _ => null,
  };

  Future<void> _openInfo() async {
    final a = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            _ChatInfoScreen(chat: _chat ?? {}, muted: _chat?['muted'] == true),
      ),
    );
    if (a != null && mounted) _doAction(a);
  }

  void _openProfile() {
    final id = _with['member_id'] as String?;
    if (id == null) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            MemberProfileScreen(session: widget.session, memberId: id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = _with;
    final name = (w['name'] as String?) ?? '';
    final blocked = _chat?['blocked'] == true;
    final items = _msgs.reversed.toList();

    final sub = [
      if ((w['username'] as String?)?.isNotEmpty == true)
        w['username'] as String,
      if ((w['place'] as String?)?.isNotEmpty == true) w['place'] as String,
    ].join(' · ');
    return Scaffold(
      backgroundColor: _ChatBackground.color,
      appBar: AppBar(
        systemOverlayStyle: SystemUiOverlayStyle.light,
        backgroundColor: AppColors.maroon,
        surfaceTintColor: Colors.transparent,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
        flexibleSpace: const DecoratedBox(
          decoration: BoxDecoration(gradient: _chatGradient),
        ),
        titleSpacing: 0,
        title: InkWell(
          onTap: _openInfo,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(2),
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                  ),
                  child: Initials(
                    name,
                    photoUrl: w['photo_url'] as String?,
                    size: 38,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      NameWithBadge(
                        name,
                        verified: w['verified'] == true,
                        badgeSize: 14,
                        style: const TextStyle(
                          fontSize: AppText.body,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      if (sub.isNotEmpty)
                        Text(
                          sub,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: AppText.label,
                            color: Colors.white.withValues(alpha: 0.85),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert_rounded, color: Colors.white),
            onSelected: _doAction,
            itemBuilder: (_) => [
              PopupMenuItem(value: 'info', child: Text(t('Chat info'))),
              PopupMenuItem(value: 'profile', child: Text(t('View profile'))),
              PopupMenuItem(
                value: 'mute',
                child: Text(
                  _chat?['muted'] == true
                      ? t('Unmute notifications')
                      : t('Mute notifications'),
                ),
              ),
              PopupMenuItem(value: 'block', child: Text(t('Block'))),
              PopupMenuItem(value: 'delete', child: Text(t('Delete chat'))),
            ],
          ),
        ],
      ),
      body: _loading
          ? const SkeletonList(rows: 6, kind: SkeletonKind.chat)
          : _error != null
          ? EmptyNote(_error!)
          : _ChatBackground(
              child: Column(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: () => FocusScope.of(context).unfocus(),
                      child: ListView.builder(
                        controller: _scroll,
                        reverse: true,
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                        itemCount: items.length + 1,
                        itemBuilder: (_, i) {
                          if (i == items.length) {
                            return _ChatIntro(chat: _chat, hasMore: _hasMore);
                          }
                          final m = items[i];
                          final older = i + 1 < items.length
                              ? items[i + 1]
                              : null;
                          final newer = i > 0 ? items[i - 1] : null;
                          final showDay =
                              older == null || !_sameDay(older['at'], m['at']);
                          final joinsNext =
                              newer != null &&
                              newer['mine'] == m['mine'] &&
                              _sameDay(newer['at'], m['at']);
                          return Column(
                            children: [
                              if (showDay && m['at'] != null)
                                _DayLabel(m['at'] as String),
                              _Bubble(
                                session: widget.session,
                                m: m,
                                tail: !joinsNext,
                                seen:
                                    m['mine'] == true &&
                                    (m['id'] as int) <= _theirRead,
                                onLongPress: m['deleted'] == true
                                    ? null
                                    : () => _actions(m),
                                onSwipeReply: m['deleted'] == true
                                    ? null
                                    : () => setState(() => _replyTo = m),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                  if (blocked)
                    _Notice(t('You can\'t message this person.'))
                  else if (!_accepted)
                    _RequestBar(
                      name: name,
                      onAccept: _accept,
                      onBlock: _block,
                      onDelete: _deleteChat,
                    )
                  else ...[
                    if (!_theyAccepted && _msgs.any((m) => m['mine'] == true))
                      _Notice(
                        t(
                          'Your message request is waiting. They can reply once they accept.',
                        ),
                      ),
                    _Composer(
                      controller: _text,
                      sending: _sending,
                      replyTo: _replyTo,
                      replyName: _replyTo == null
                          ? null
                          : (_replyTo!['mine'] == true ? t('yourself') : name),
                      onCancelReply: () => setState(() => _replyTo = null),
                      onSend: _send,
                    ),
                  ],
                ],
              ),
            ),
    );
  }
}

bool _sameDay(Object? a, Object? b) {
  if (a is! String || b is! String) return true;
  final x = DateTime.parse(a).toLocal();
  final y = DateTime.parse(b).toLocal();
  return x.year == y.year && x.month == y.month && x.day == y.day;
}

class _ChatIntro extends StatelessWidget {
  const _ChatIntro({required this.chat, required this.hasMore});
  final Json? chat;
  final bool hasMore;

  @override
  Widget build(BuildContext context) {
    if (hasMore) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    final w = (chat?['with'] as Map?)?.cast<String, dynamic>() ?? {};
    final name = (w['name'] as String?) ?? '';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
      child: Column(
        children: [
          Initials(name, photoUrl: w['photo_url'] as String?, size: 84),
          const SizedBox(height: 10),
          NameWithBadge(
            name,
            verified: w['verified'] == true,
            style: TextStyle(
              fontSize: AppText.title,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
          if ((w['place'] as String?)?.isNotEmpty == true)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                w['place'] as String,
                style: TextStyle(color: AppColors.muted),
              ),
            ),
          const SizedBox(height: 10),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.lock_outline_rounded,
                size: 14,
                color: AppColors.muted,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  t('Messages are private and stored encrypted.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: AppText.label,
                    color: AppColors.muted,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DayLabel extends StatelessWidget {
  const _DayLabel(this.iso);
  final String iso;

  @override
  Widget build(BuildContext context) {
    final d = DateTime.parse(iso).toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final that = DateTime(d.year, d.month, d.day);
    final label = that == today
        ? t('Today')
        : that == today.subtract(const Duration(days: 1))
        ? t('Yesterday')
        : DateFormat(d.year == now.year ? 'EEE d MMM' : 'd MMM yyyy').format(d);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.cardLine),
          boxShadow: AppShadow.card,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: AppText.label,
            fontWeight: FontWeight.w700,
            color: AppColors.ink,
          ),
        ),
      ),
    );
  }
}

class _Bubble extends StatefulWidget {
  const _Bubble({
    required this.session,
    required this.m,
    required this.tail,
    required this.seen,
    this.onLongPress,
    this.onSwipeReply,
  });
  final Session session;
  final Json m;
  final bool tail;
  final bool seen;
  final VoidCallback? onLongPress;
  final VoidCallback? onSwipeReply;

  @override
  State<_Bubble> createState() => _BubbleState();
}

class _BubbleState extends State<_Bubble> {
  double _dx = 0;

  @override
  Widget build(BuildContext context) {
    final m = widget.m;
    final mine = m['mine'] == true;
    final deleted = m['deleted'] == true;
    final text = m['text'] as String?;
    final post = (m['post'] as Map?)?.cast<String, dynamic>();
    final member = (m['member'] as Map?)?.cast<String, dynamic>();
    final reply = (m['reply_to'] as Map?)?.cast<String, dynamic>();
    final bg = deleted ? Colors.transparent : AppColors.surface;
    final fg = mine && !deleted ? Colors.white : AppColors.ink;
    const r = Radius.circular(18);
    const s = Radius.circular(5);
    final radius = BorderRadius.only(
      topLeft: r,
      topRight: r,
      bottomLeft: mine || !widget.tail ? r : s,
      bottomRight: !mine || !widget.tail ? r : s,
    );
    final time = m['at'] == null
        ? ''
        : DateFormat('h:mm a')
              .format(DateTime.parse(m['at'] as String).toLocal());

    Widget content = Column(
      crossAxisAlignment: mine
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (reply != null)
          Container(
            margin: const EdgeInsets.only(bottom: 2),
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
            constraints: const BoxConstraints(maxWidth: 240),
            decoration: BoxDecoration(
              color: AppColors.soft(0xFFF6F3F0),
              borderRadius: BorderRadius.circular(14),
              border: const Border(
                left: BorderSide(color: AppColors.saffron, width: 3),
              ),
            ),
            child: Text(
              _previewText(reply['text'] as String? ?? ''),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: AppText.label, color: AppColors.muted),
            ),
          ),
        if (post != null) _PostCard(session: widget.session, post: post),
        if (member != null)
          _MemberCard(session: widget.session, member: member),
        if (deleted || (text?.isNotEmpty ?? false))
          Container(
            margin: EdgeInsets.only(
              top: post != null || member != null ? 4 : 0,
            ),
            padding: const EdgeInsets.fromLTRB(13, 8, 10, 6),
            decoration: BoxDecoration(
              color: mine && !deleted ? null : bg,
              gradient: mine && !deleted ? _chatGradient : null,
              borderRadius: radius,
              border: deleted
                  ? Border.all(color: AppColors.line)
                  : mine
                  ? null
                  : Border.all(color: AppColors.cardLine),
              boxShadow: deleted ? null : AppShadow.card,
            ),
            child: Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: 8,
              children: [
                Text(
                  deleted ? t('Message deleted') : text!,
                  style: TextStyle(
                    color: deleted ? AppColors.muted : fg,
                    fontSize: AppText.body,
                    height: 1.3,
                    fontStyle: deleted ? FontStyle.italic : FontStyle.normal,
                  ),
                ),
                _Stamp(
                  time: time,
                  mine: mine && !deleted,
                  seen: widget.seen,
                  onColor: mine && !deleted,
                ),
              ],
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.only(top: 3, left: 6, right: 6),
            child: _Stamp(
              time: time,
              mine: mine,
              seen: widget.seen,
              onColor: false,
            ),
          ),
      ],
    );

    return GestureDetector(
      onLongPress: widget.onLongPress,
      onHorizontalDragUpdate: widget.onSwipeReply == null
          ? null
          : (d) => setState(() => _dx = (_dx + d.delta.dx).clamp(0, 70)),
      onHorizontalDragEnd: widget.onSwipeReply == null
          ? null
          : (_) {
              if (_dx > 50) {
                HapticFeedback.selectionClick();
                widget.onSwipeReply!();
              }
              setState(() => _dx = 0);
            },
      child: Padding(
        padding: EdgeInsets.only(top: 2, bottom: widget.tail ? 8 : 1),
        child: Row(
          mainAxisAlignment: mine
              ? MainAxisAlignment.end
              : MainAxisAlignment.start,
          children: [
            if (_dx > 10)
              Opacity(
                opacity: (_dx / 60).clamp(0, 1),
                child: Padding(
                  padding: EdgeInsets.only(right: 6),
                  child: Icon(Icons.reply_rounded, color: AppColors.muted),
                ),
              ),
            Transform.translate(
              offset: Offset(_dx, 0),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * 0.76,
                ),
                child: content,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Time and ticks inside (or under) a bubble.
class _Stamp extends StatelessWidget {
  const _Stamp({
    required this.time,
    required this.mine,
    required this.seen,
    required this.onColor,
  });
  final String time;
  final bool mine;
  final bool seen;
  final bool onColor;

  @override
  Widget build(BuildContext context) {
    final c = onColor ? Colors.white.withValues(alpha: 0.85) : AppColors.muted;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            time,
            style: TextStyle(fontSize: AppText.xs, color: c),
          ),
          if (mine) ...[
            const SizedBox(width: 3),
            Icon(
              seen ? Icons.done_all_rounded : Icons.done_rounded,
              size: 15,
              color: onColor
                  ? Colors.white
                  : (seen ? AppColors.saffron : AppColors.muted),
              semanticLabel: seen ? t('Seen') : t('Sent'),
            ),
          ],
        ],
      ),
    );
  }
}

/// Warm tinted chat wallpaper with faint doodles.
class _ChatBackground extends StatelessWidget {
  const _ChatBackground({required this.child});
  final Widget child;

  static Color get color => AppColors.ground;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: color),
    child: Stack(
      children: [
        Positioned.fill(
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _DoodlePainter(
                AppColors.dark
                    ? Colors.white.withValues(alpha: 0.035)
                    : AppColors.maroon.withValues(alpha: 0.06),
              ),
            ),
          ),
        ),
        child,
      ],
    ),
  );
}

class _DoodlePainter extends CustomPainter {
  _DoodlePainter(this.color);
  final Color color;

  static const _icons = [
    Icons.flag_outlined,
    Icons.local_florist_outlined,
    Icons.star_border_rounded,
    Icons.chat_bubble_outline_rounded,
    Icons.favorite_border_rounded,
    Icons.school_outlined,
    Icons.menu_book_outlined,
    Icons.wb_sunny_outlined,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    const step = 74.0;
    var k = 0;
    var row = 0;
    for (var y = 16.0; y < size.height; y += step, row++) {
      for (var x = row.isOdd ? 48.0 : 10.0; x < size.width; x += step) {
        final icon = _icons[k % _icons.length];
        final tp = TextPainter(
          text: TextSpan(
            text: String.fromCharCode(icon.codePoint),
            style: TextStyle(
              fontFamily: icon.fontFamily,
              package: icon.fontPackage,
              fontSize: 22,
              color: color,
            ),
          ),
          textDirection: ui.TextDirection.ltr,
        )..layout();
        canvas
          ..save()
          ..translate(x + 11, y + 11)
          ..rotate(((k % 5) - 2) * 0.2);
        tp.paint(canvas, const Offset(-11, -11));
        canvas.restore();
        k++;
      }
    }
  }

  @override
  bool shouldRepaint(_DoodlePainter old) => old.color != color;
}

/// Person, mute, block and delete for one chat.
class _ChatInfoScreen extends StatelessWidget {
  const _ChatInfoScreen({required this.chat, required this.muted});
  final Json chat;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final w = (chat['with'] as Map?)?.cast<String, dynamic>() ?? {};
    final name = (w['name'] as String?) ?? '';
    final place = w['place'] as String?;
    void go(String a) => Navigator.pop(context, a);
    Widget action(IconData icon, String label, String a) => Expanded(
      child: Material(
        color: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppShadow.radius),
          side: BorderSide(color: AppColors.cardLine),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppShadow.radius),
          onTap: () => go(a),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Column(
              children: [
                Icon(icon, color: AppColors.saffron, size: 26),
                const SizedBox(height: 6),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: AppText.small,
                    color: AppColors.ink,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    Widget row(
      IconData icon,
      String label,
      String a, {
      String? trailing,
      bool danger = false,
    }) => ListTile(
      onTap: () => go(a),
      leading: Icon(icon, color: danger ? AppColors.bad : AppColors.saffron),
      title: Text(
        label,
        style: TextStyle(
          fontWeight: FontWeight.w600,
          color: danger ? AppColors.bad : AppColors.ink,
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (trailing != null)
            Text(trailing, style: TextStyle(color: AppColors.muted)),
          Icon(Icons.chevron_right_rounded, color: AppColors.muted),
        ],
      ),
    );
    Widget card(List<Widget> children) => DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppShadow.radius),
        boxShadow: AppShadow.card,
      ),
      child: Material(
        color: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppShadow.radius),
          side: BorderSide(color: AppColors.cardLine),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(children: children),
      ),
    );

    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: AppBar(
        backgroundColor: AppColors.ground,
        title: Text(t('Chat info')),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          Center(
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: _chatGradient,
              ),
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.ground,
                ),
                child: Initials(
                  name,
                  photoUrl: w['photo_url'] as String?,
                  size: 104,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Center(
            child: NameWithBadge(
              name,
              verified: w['verified'] == true,
              style: TextStyle(
                fontFamily: 'Anek',
                fontSize: AppText.title,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
              ),
            ),
          ),
          if ((w['username'] as String?)?.isNotEmpty == true)
            Center(
              child: Text(
                w['username'] as String,
                style: TextStyle(color: AppColors.muted),
              ),
            ),
          if (place != null && place.isNotEmpty)
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 10),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: AppColors.saffronSoft,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.location_on_rounded,
                      size: 15,
                      color: AppColors.saffron,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        place,
                        style: TextStyle(
                          color: AppColors.saffronInk,
                          fontWeight: FontWeight.w700,
                          fontSize: AppText.small,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 20),
          Row(
            children: [
              action(Icons.person_outline_rounded, t('Profile'), 'profile'),
              const SizedBox(width: 10),
              action(
                muted
                    ? Icons.notifications_off_outlined
                    : Icons.notifications_none_rounded,
                muted ? t('Unmute') : t('Mute'),
                'mute',
              ),
              const SizedBox(width: 10),
              action(Icons.block_rounded, t('Block'), 'block'),
            ],
          ),
          const SizedBox(height: 16),
          card([
            row(
              Icons.notifications_none_rounded,
              t('Notifications'),
              'mute',
              trailing: muted ? t('Off') : t('On'),
            ),
            Divider(height: 1, indent: 56, color: AppColors.cardLine),
            ListTile(
              leading: const Icon(
                Icons.lock_outline_rounded,
                color: AppColors.saffron,
              ),
              title: Text(
                t('Messages are private and stored encrypted.'),
                style: TextStyle(
                  fontSize: AppText.small,
                  color: AppColors.muted,
                ),
              ),
            ),
          ]),
          const SizedBox(height: 12),
          card([
            row(
              Icons.block_rounded,
              t('Block {name}', {'name': name}),
              'block',
              danger: true,
            ),
            Divider(height: 1, indent: 56, color: AppColors.cardLine),
            row(
              Icons.delete_outline_rounded,
              t('Delete chat'),
              'delete',
              danger: true,
            ),
          ]),
        ],
      ),
    );
  }
}

class _PostCard extends StatelessWidget {
  const _PostCard({required this.session, required this.post});
  final Session session;
  final Json post;

  @override
  Widget build(BuildContext context) {
    if (post['unavailable'] == true) {
      return Container(
        width: 230,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.line),
        ),
        child: Row(
          children: [
            Icon(
              Icons.visibility_off_outlined,
              color: AppColors.muted,
              size: 18,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                t('This post is no longer available.'),
                style: TextStyle(
                  color: AppColors.muted,
                  fontSize: AppText.small,
                ),
              ),
            ),
          ],
        ),
      );
    }
    final a = (post['author'] as Map?)?.cast<String, dynamic>() ?? {};
    final thumb = post['thumb_url'] as String?;
    final text = (post['text'] as String?) ?? '';
    return GestureDetector(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => PostScreen(session: session, id: post['id'] as int),
        ),
      ),
      child: Container(
        width: 230,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.cardLine),
          boxShadow: AppShadow.card,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              child: Row(
                children: [
                  Initials(
                    (a['name'] as String?) ?? '',
                    photoUrl: a['photo_url'] as String?,
                    size: 26,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: NameWithBadge(
                      (a['name'] as String?) ?? '',
                      verified: a['verified'] == true,
                      badgeSize: 12,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: AppText.small,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (thumb != null)
              AspectRatio(
                aspectRatio: 1,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.network(
                      thumb,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) =>
                          Container(color: AppColors.ground),
                    ),
                    if (post['has_video'] == true)
                      const Center(
                        child: Icon(
                          Icons.play_circle_fill_rounded,
                          size: 46,
                          color: Colors.white,
                        ),
                      ),
                  ],
                ),
              ),
            if (text.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                child: Text(
                  text,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppText.small,
                    color: AppColors.ink,
                    height: 1.3,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MemberCard extends StatelessWidget {
  const _MemberCard({required this.session, required this.member});
  final Session session;
  final Json member;

  @override
  Widget build(BuildContext context) {
    final name = (member['name'] as String?) ?? '';
    return GestureDetector(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => MemberProfileScreen(
            session: session,
            memberId: member['member_id'] as String,
          ),
        ),
      ),
      child: Container(
        width: 230,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.cardLine),
          boxShadow: AppShadow.card,
        ),
        child: Row(
          children: [
            Initials(name, photoUrl: member['photo_url'] as String?, size: 42),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NameWithBadge(
                    name,
                    verified: member['verified'] == true,
                    badgeSize: 13,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                  Text(
                    (member['username'] as String?) ??
                        (member['place'] as String?) ??
                        '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppText.label,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: AppColors.muted),
          ],
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    color: AppColors.ground,
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
    child: SafeArea(
      top: false,
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(color: AppColors.muted, fontSize: AppText.small),
      ),
    ),
  );
}

class _RequestBar extends StatelessWidget {
  const _RequestBar({
    required this.name,
    required this.onAccept,
    required this.onBlock,
    required this.onDelete,
  });
  final String name;
  final VoidCallback onAccept;
  final VoidCallback onBlock;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: AppColors.surface,
      border: Border(top: BorderSide(color: AppColors.line)),
    ),
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
    child: SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            t('{name} wants to send you a message', {'name': name}),
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            t(
              'They won\'t know you\'ve seen it until you accept. Accept to reply.',
            ),
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.muted, fontSize: AppText.label),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: onBlock,
                  child: Text(
                    t('Block'),
                    style: TextStyle(color: AppColors.bad),
                  ),
                ),
              ),
              Expanded(
                child: TextButton(
                  onPressed: onDelete,
                  child: Text(
                    t('Delete'),
                    style: TextStyle(color: AppColors.bad),
                  ),
                ),
              ),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: onAccept,
                  child: Text(t('Accept')),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _Composer extends StatefulWidget {
  const _Composer({
    required this.controller,
    required this.sending,
    required this.replyTo,
    required this.replyName,
    required this.onCancelReply,
    required this.onSend,
  });
  final TextEditingController controller;
  final bool sending;
  final Json? replyTo;
  final String? replyName;
  final VoidCallback onCancelReply;
  final VoidCallback onSend;

  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  final _focus = FocusNode();
  bool _emoji = false;

  TextEditingController get controller => widget.controller;
  bool get sending => widget.sending;
  Json? get replyTo => widget.replyTo;
  String? get replyName => widget.replyName;
  VoidCallback get onCancelReply => widget.onCancelReply;
  VoidCallback get onSend => widget.onSend;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  /// Emoji panel in place of the keyboard, and back.
  void _toggleEmoji() {
    if (_emoji) {
      setState(() => _emoji = false);
      _focus.requestFocus();
    } else {
      _focus.unfocus();
      setState(() => _emoji = true);
    }
  }

  /// Puts the emoji where the cursor is (or at the end).
  void _insert(String e) {
    final v = controller.value;
    final sel = v.selection.isValid
        ? v.selection
        : TextSelection.collapsed(offset: v.text.length);
    final text = v.text.replaceRange(sel.start, sel.end, e);
    if (text.length > 2000) return;
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: sel.start + e.length),
    );
  }

  void _backspace() {
    final v = controller.value;
    final end = v.selection.isValid ? v.selection.end : v.text.length;
    if (end <= 0) return;
    // Remove one whole character, even an emoji made of several code units.
    final before = v.text.substring(0, end).characters;
    final cut = before.skipLast(1).toString();
    controller.value = TextEditingValue(
      text: cut + v.text.substring(end),
      selection: TextSelection.collapsed(offset: cut.length),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      _field(context),
      if (_emoji) _EmojiPanel(onPick: _insert, onBackspace: _backspace),
    ],
  );

  Widget _field(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
    child: SafeArea(
      top: false,
      bottom: !_emoji,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(26),
                border: Border.all(color: AppColors.cardLine),
                boxShadow: AppShadow.card,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (replyTo != null)
                    Container(
                      margin: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                      padding: const EdgeInsets.fromLTRB(10, 6, 0, 6),
                      decoration: BoxDecoration(
                        color: AppColors.saffronSoft,
                        borderRadius: BorderRadius.circular(16),
                        border: const Border(
                          left: BorderSide(color: AppColors.saffron, width: 3),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  t('Replying to {name}', {
                                    'name': replyName ?? '',
                                  }),
                                  style: TextStyle(
                                    fontSize: AppText.label,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.saffronInk,
                                  ),
                                ),
                                Text(
                                  (replyTo!['text'] as String?) ??
                                      (replyTo!['post'] != null
                                          ? t('Shared a post')
                                          : t('Shared a profile')),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: AppText.label,
                                    color: AppColors.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: t('Cancel'),
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: onCancelReply,
                          ),
                        ],
                      ),
                    ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      IconButton(
                        tooltip: _emoji ? t('Keyboard') : t('Emoji'),
                        icon: Icon(
                          _emoji
                              ? Icons.keyboard_rounded
                              : Icons.emoji_emotions_outlined,
                          color: _emoji
                              ? AppColors.saffronInk
                              : AppColors.muted,
                        ),
                        onPressed: _toggleEmoji,
                      ),
                      Expanded(
                        child: TextField(
                          controller: controller,
                          focusNode: _focus,
                          minLines: 1,
                          maxLines: 5,
                          maxLength: 2000,
                          textCapitalization: TextCapitalization.sentences,
                          onTap: () {
                            if (_emoji) setState(() => _emoji = false);
                          },
                          decoration: InputDecoration(
                            hintText: t('Message…'),
                            counterText: '',
                            filled: false,
                            isDense: true,
                            contentPadding: const EdgeInsets.fromLTRB(
                              0,
                              13,
                              18,
                              13,
                            ),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (_, v, _) {
              final can = v.text.trim().isNotEmpty && !sending;
              return AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: can ? _chatGradient : null,
                  color: can ? null : AppColors.line,
                  boxShadow: can
                      ? [
                          BoxShadow(
                            color: AppColors.saffron.withValues(alpha: 0.35),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ]
                      : null,
                ),
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: can ? onSend : null,
                    child: sending
                        ? const Padding(
                            padding: EdgeInsets.all(14),
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Icon(
                            Icons.send_rounded,
                            color: can ? Colors.white : AppColors.muted,
                            size: 22,
                          ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    ),
  );
}

// ── Pickers ─────────────────────────────────────────────────────────────────

/// Search people by name or username (for "New message").
class _PeoplePicker extends StatefulWidget {
  const _PeoplePicker({required this.session});
  final Session session;

  @override
  State<_PeoplePicker> createState() => _PeoplePickerState();
}

class _PeoplePickerState extends State<_PeoplePicker> {
  List<Json> _people = [];
  Timer? _debounce;
  bool _searching = false;

  void _search(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      if (q.trim().isEmpty) {
        setState(() => _people = []);
        return;
      }
      setState(() => _searching = true);
      try {
        final r = await widget.session.api.get(
          '/people/suggest?q=${Uri.encodeQueryComponent(q.trim())}',
        ) as List;
        if (mounted) setState(() => _people = r.cast<Json>());
      } catch (_) {
      } finally {
        if (mounted) setState(() => _searching = false);
      }
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.7,
      child: Column(
        children: [
          Text(
            t('New message'),
            style: const TextStyle(
              fontFamily: 'Anek',
              fontSize: AppText.title,
              fontWeight: FontWeight.w700,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              autofocus: true,
              onChanged: _search,
              decoration: InputDecoration(
                hintText: t('Search by name or username'),
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _searching
                    ? const Padding(
                        padding: EdgeInsets.all(14),
                        child: SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : null,
              ),
            ),
          ),
          Expanded(
            child: ListView(
              children: [
                for (final p in _people)
                  ListTile(
                    leading: Initials(
                      (p['name'] as String?) ?? '',
                      photoUrl: p['photo_url'] as String?,
                      size: 44,
                    ),
                    title: NameWithBadge(
                      (p['name'] as String?) ?? '',
                      verified: p['verified'] == true,
                      badgeSize: 14,
                    ),
                    subtitle: Text(
                      [p['username'], p['place']]
                          .whereType<String>()
                          .where((s) => s.isNotEmpty)
                          .join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => Navigator.pop(context, p),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// Pick recent chats or search people, then send the post to each one picked.
class _SendSheet extends StatefulWidget {
  const _SendSheet({required this.session, required this.postId});
  final Session session;
  final int postId;

  @override
  State<_SendSheet> createState() => _SendSheetState();
}

class _SendSheetState extends State<_SendSheet> {
  List<Json> _recent = [];
  List<Json> _found = [];
  final Map<String, Json> _picked = {};
  final _note = TextEditingController();
  Timer? _debounce;
  bool _sending = false;
  String _q = '';

  @override
  void initState() {
    super.initState();
    widget.session.api
        .get('/chats')
        .then((r) {
          if (mounted) {
            setState(
              () => _recent = (r as List)
                  .cast<Json>()
                  .map((c) => (c['with'] as Map).cast<String, dynamic>())
                  .where((w) => w['member_id'] != null)
                  .toList(),
            );
          }
        })
        .catchError((_) {});
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _note.dispose();
    super.dispose();
  }

  void _search(String q) {
    _q = q.trim();
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      if (_q.isEmpty) {
        setState(() => _found = []);
        return;
      }
      try {
        final r = await widget.session.api.get(
          '/people/suggest?q=${Uri.encodeQueryComponent(_q)}',
        ) as List;
        if (mounted) setState(() => _found = r.cast<Json>());
      } catch (_) {}
    });
  }

  Future<void> _send() async {
    setState(() => _sending = true);
    var sent = 0;
    String? error;
    for (final p in _picked.values) {
      try {
        final c = await widget.session.api.post('/chats', {
          'member_id': p['member_id'],
        }) as Json;
        await widget.session.api.post('/chats/${c['id']}/messages', {
          'post_id': widget.postId,
        });
        if (_note.text.trim().isNotEmpty) {
          await widget.session.api.post('/chats/${c['id']}/messages', {
            'text': _note.text.trim(),
          });
        }
        sent++;
      } on ApiException catch (e) {
        error = e.message;
      } catch (_) {}
    }
    if (!mounted) return;
    if (error != null && sent == 0) {
      setState(() => _sending = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    Navigator.pop(context, sent);
  }

  @override
  Widget build(BuildContext context) {
    final people = _q.isEmpty ? _recent : _found;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.72,
        child: Column(
          children: [
            Text(
              t('Send in chat'),
              style: const TextStyle(
                fontFamily: 'Anek',
                fontSize: AppText.title,
                fontWeight: FontWeight.w700,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: TextField(
                onChanged: _search,
                decoration: InputDecoration(
                  hintText: t('Search by name or username'),
                  prefixIcon: const Icon(Icons.search_rounded),
                ),
              ),
            ),
            Expanded(
              child: people.isEmpty
                  ? EmptyNote(
                      _q.isEmpty
                          ? t('Search for someone to send this post to.')
                          : t('No one found'),
                    )
                  : GridView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 4,
                            childAspectRatio: 0.78,
                          ),
                      itemCount: people.length,
                      itemBuilder: (_, i) {
                        final p = people[i];
                        final id = p['member_id'] as String;
                        final on = _picked.containsKey(id);
                        return InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => setState(
                            () => on ? _picked.remove(id) : _picked[id] = p,
                          ),
                          child: Column(
                            children: [
                              Stack(
                                children: [
                                  Initials(
                                    (p['name'] as String?) ?? '',
                                    photoUrl: p['photo_url'] as String?,
                                    size: 58,
                                  ),
                                  if (on)
                                    Positioned(
                                      right: 0,
                                      bottom: 0,
                                      child: CircleAvatar(
                                        radius: 11,
                                        backgroundColor: AppColors.surface,
                                        child: Icon(
                                          Icons.check_circle_rounded,
                                          color: AppColors.saffron,
                                          size: 22,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                (p['name'] as String?) ?? '',
                                maxLines: 2,
                                textAlign: TextAlign.center,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: AppText.label,
                                  fontWeight: on
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
            if (_picked.isNotEmpty)
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  child: Column(
                    children: [
                      TextField(
                        controller: _note,
                        maxLength: 2000,
                        decoration: InputDecoration(
                          hintText: t('Write a message…'),
                          counterText: '',
                        ),
                      ),
                      const SizedBox(height: 8),
                      FilledButton(
                        onPressed: _sending ? null : _send,
                        child: Text(
                          _picked.length == 1
                              ? t('Send')
                              : t('Send separately to {n}', {
                                  'n': '${_picked.length}',
                                }),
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
}

/// A built-in emoji keyboard: a few groups, tap to add, ⌫ to remove.
class _EmojiPanel extends StatefulWidget {
  const _EmojiPanel({required this.onPick, required this.onBackspace});
  final ValueChanged<String> onPick;
  final VoidCallback onBackspace;

  static const groups = <(IconData, String)>[
    (
      Icons.emoji_emotions_outlined,
      '😀 😃 😄 😁 😆 😅 😂 🤣 😊 😇 🙂 😉 😍 🥰 😘 😋 😎 🤩 🥳 🤗 🤔 🤨 😐 🙄 😏 😴 😌 😛 😜 🤪 😔 😢 😭 😤 😡 🤯 😳 🥺 😱 😬 🤫 🤭 🙃 😮',
    ),
    (
      Icons.back_hand_outlined,
      '🙏 👍 👎 👏 🙌 🤝 👋 ✋ ✌️ 🤞 🤟 👌 🤌 👈 👉 👆 👇 ☝️ ✊ 👊 💪 🫡 🫶 🙋 🙆 🙇',
    ),
    (
      Icons.favorite_border_rounded,
      '❤️ 🧡 💛 💚 💙 💜 🤍 🤎 🖤 💯 💕 💞 💓 💗 💖 💘 💝 ✨ ⭐ 🌟 🔥 💥',
    ),
    (
      Icons.celebration_outlined,
      '🎉 🎊 🎈 🎂 🎁 🏆 🥇 🎯 📣 📢 🎤 🎶 📸 🎥 📚 📖 ✏️ 📝 📅 ⏰ ✅ ❌ ⚡',
    ),
    (
      Icons.temple_hindu_outlined,
      '🇮🇳 🚩 🪔 🕉️ 🛕 🌸 🌺 🌼 🪷 🐯 🦚 🌞 🌅 🏔️ 🌊 🍛 🍚 ☕ 🥭 🏏 🚂 🚌',
    ),
  ];

  @override
  State<_EmojiPanel> createState() => _EmojiPanelState();
}

class _EmojiPanelState extends State<_EmojiPanel> {
  int _group = 0;

  @override
  Widget build(BuildContext context) {
    final list = _EmojiPanel.groups[_group].$2.split(' ');
    return Container(
      height: 270,
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.cardLine)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 4, 6, 0),
              child: Row(
                children: [
                  for (var i = 0; i < _EmojiPanel.groups.length; i++)
                    Expanded(
                      child: IconButton(
                        isSelected: i == _group,
                        icon: Icon(
                          _EmojiPanel.groups[i].$1,
                          color: i == _group
                              ? AppColors.maroonInk
                              : AppColors.muted,
                        ),
                        onPressed: () => setState(() => _group = i),
                      ),
                    ),
                  IconButton(
                    tooltip: t('Delete'),
                    icon: Icon(
                      Icons.backspace_outlined,
                      color: AppColors.muted,
                    ),
                    onPressed: widget.onBackspace,
                  ),
                ],
              ),
            ),
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 8,
                ),
                itemCount: list.length,
                itemBuilder: (_, i) => InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => widget.onPick(list[i]),
                  child: Center(
                    child: Text(list[i], style: const TextStyle(fontSize: 26)),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
