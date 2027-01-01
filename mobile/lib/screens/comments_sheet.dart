import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../l10n.dart';
import '../state/session.dart';
import '../theme.dart';
import '../widgets/blocking.dart';
import '../widgets/common.dart';
import '../widgets/format.dart';
import '../widgets/motion.dart';
import 'feed_screen.dart';

/// Replies to a post, Instagram-style: slides up over the feed or reel, the reply box sits above
/// the keyboard, and closing it returns you exactly where you were. [onCount] gets the new number
/// of replies so the post's counter stays right.
Future<void> openComments(
  BuildContext context,
  Session session,
  int postId, {
  ValueChanged<int>? onCount,
  bool focus = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: false,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => CommentsSheet(
      session: session,
      postId: postId,
      onCount: onCount,
      focus: focus,
    ),
  );
}

class CommentsSheet extends StatefulWidget {
  const CommentsSheet({
    super.key,
    required this.session,
    required this.postId,
    this.onCount,
    this.focus = false,
  });
  final Session session;
  final int postId;
  final ValueChanged<int>? onCount;
  final bool focus;

  @override
  State<CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<CommentsSheet> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  Map<String, dynamic>? _post;
  String? _error;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
    _load();
    if (widget.focus) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _focus.requestFocus(),
      );
    }
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final p = await widget.session.api.get('/posts/${widget.postId}');
      if (mounted) setState(() => _post = (p as Map).cast<String, dynamic>());
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  List<Map<String, dynamic>> get _replies =>
      ((_post?['replies'] as List?) ?? [])
          .cast<Map>()
          .map((m) => m.cast<String, dynamic>())
          .where((r) => !isBlocked(r['author']?['member_id'] as String?))
          .toList();

  void _count(int delta) {
    final p = _post;
    if (p == null) return;
    p['comments'] = ((p['comments'] as int?) ?? 0) + delta;
    widget.onCount?.call(p['comments'] as int);
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final c = await widget.session.api.post(
        '/posts/${widget.postId}/comments',
        {'body': text},
      );
      _text.clear();
      setState(() {
        (_post!['replies'] as List).add(c);
        _count(1);
      });
    } on ApiException catch (e) {
      _toast(e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _delete(Map<String, dynamic> r) async {
    final list = _post!['replies'] as List;
    final at = list.indexOf(r);
    setState(() {
      list.remove(r);
      _count(-1);
    });
    try {
      await widget.session.api.delete('/comments/${r['id']}');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        list.insert(at.clamp(0, list.length), r);
        _count(1);
      });
      _toast(e.message);
    }
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _more(Map<String, dynamic> r) async {
    final mine = r['is_mine'] == true;
    final canDelete = mine || _post?['is_mine'] == true;
    final id = r['author']?['member_id'] as String?;
    final name = (r['author']?['name'] ?? '') as String;
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (canDelete)
              ListTile(
                leading: const Icon(Icons.delete_outline, color: AppColors.bad),
                title: Text(
                  t('Delete reply'),
                  style: const TextStyle(color: AppColors.bad),
                ),
                onTap: () => Navigator.pop(ctx, 'delete'),
              ),
            if (!mine) ...[
              ListTile(
                leading: const Icon(Icons.flag_outlined),
                title: Text(t('Report comment')),
                subtitle: Text(t('Your name is not shown to the author')),
                onTap: () => Navigator.pop(ctx, 'report'),
              ),
              if (id != null)
                ListTile(
                  leading: const Icon(Icons.block, color: AppColors.bad),
                  title: Text(
                    t('Block {name}', {'name': name}),
                    style: const TextStyle(color: AppColors.bad),
                  ),
                  subtitle: Text(t('Hide all their posts and comments')),
                  onTap: () => Navigator.pop(ctx, 'block'),
                ),
            ],
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'delete') {
      await _delete(r);
    } else if (action == 'report') {
      final body = (r['body'] ?? '') as String;
      await reportPost(
        context,
        widget.session,
        widget.postId,
        memberId: id,
        name: name,
        note:
            'Comment #${r['id']} by $name: ${body.length > 200 ? body.substring(0, 200) : body}',
      );
    } else if (action == 'block' && id != null) {
      await blockMember(context, widget.session, id, name);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.of(context).viewInsets.bottom;
    final h = MediaQuery.of(context).size.height;
    final replies = _replies;
    final me = widget.session.me;
    final author = (_post?['author']?['name'] as String?)?.split(' ').first;
    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: Container(
        height: h * 0.78,
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFD9D6D0),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Row(
                children: [
                  const SizedBox(width: 40),
                  Expanded(
                    child: Text(
                      t('Replies'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: AppText.body,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: t('Close'),
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(_error!, textAlign: TextAlign.center),
                      ),
                    )
                  : _post == null
                  ? const Center(child: CircularProgressIndicator())
                  : replies.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.chat_bubble_outline_rounded,
                              size: 46,
                              color: AppColors.muted,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              t('No replies yet'),
                              style: const TextStyle(
                                fontSize: AppText.title,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              t('Start the conversation.'),
                              style: const TextStyle(color: AppColors.muted),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                      itemCount: replies.length,
                      itemBuilder: (_, i) => CommentTile(
                        session: widget.session,
                        reply: replies[i],
                        onMore: () => _more(replies[i]),
                      ),
                    ),
            ),
            const Divider(height: 1),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Initials(
                        me?.profile?.fullName ?? me?.name ?? '',
                        photoUrl: me?.profile?.photoUrl,
                        size: 36,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _text,
                        focusNode: _focus,
                        maxLength: 500,
                        minLines: 1,
                        maxLines: 4,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: InputDecoration(
                          hintText: author == null
                              ? t('Add a reply…')
                              : t('Reply to {x}…', {'x': author}),
                          counterText: '',
                          filled: true,
                          fillColor: const Color(0xFFF4F2EE),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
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
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _text.text.trim().isEmpty || _sending
                          ? null
                          : _send,
                      child: _sending
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(
                              t('Post'),
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: AppText.body,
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
}

/// One reply: photo, name with blue tick, time, the text, and a ⋯ for delete/report/block.
class CommentTile extends StatelessWidget {
  const CommentTile({
    super.key,
    required this.session,
    required this.reply,
    required this.onMore,
  });
  final Session session;
  final Map<String, dynamic> reply;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final a = (reply['author'] as Map?)?.cast<String, dynamic>() ?? {};
    final id = a['member_id'] as String?;
    void open() {
      if (id != null) openMember(context, session, id);
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: open,
            child: Initials(
              a['name'] as String? ?? '',
              photoUrl: a['photo_url'] as String?,
              size: 38,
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
                      child: GestureDetector(
                        onTap: open,
                        child: NameWithBadge(
                          a['name'] as String? ?? '',
                          verified: a['verified'] == true,
                          badgeSize: 13,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: AppText.small,
                          ),
                        ),
                      ),
                    ),
                    if (reply['at'] is String)
                      Text(
                        '  ${ago(reply['at'] as String)}',
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: AppText.label,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                PostText(
                  reply['body'] as String? ?? '',
                  session: session,
                  size: 14.5,
                ),
              ],
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: t('More options'),
            icon: const Icon(
              Icons.more_horiz,
              size: 18,
              color: AppColors.muted,
            ),
            onPressed: onMore,
          ),
        ],
      ),
    );
  }
}
