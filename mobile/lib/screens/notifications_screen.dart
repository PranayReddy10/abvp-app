import 'package:flutter/material.dart';

import '../l10n.dart';
import '../state/session.dart';
import '../theme.dart';
import '../widgets/format.dart';
import '../widgets/loader.dart';
import 'circulars_screen.dart';
import 'events_screen.dart';
import 'feed_screen.dart';
import 'guide/support_screen.dart';
import 'meeting_screen.dart';
import '../links.dart';
import '../util/open_link.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key, required this.session});
  final Session session;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();

  static IconData _icon(String type) => switch (type) {
    'meeting_invite' || 'meeting_reminder' => Icons.groups_outlined,
    'call_request' || 'call_reply' => Icons.videocam_outlined,
    'meeting_cancelled' => Icons.event_busy_outlined,
    'action_item' => Icons.task_alt,
    'circular_reminder' || 'broadcast' => Icons.campaign_outlined,
    'post_comment' => Icons.chat_bubble_outline,
    'post_repost' => Icons.repeat,
    'post_tag' => Icons.person_add_alt_1_outlined,
    'post_hidden' => Icons.visibility_off_outlined,
    'post_approved' => Icons.check_circle_outline,
    'new_follower' => Icons.person_add_alt,
    'help_reply' || 'help_request' => Icons.support_agent_rounded,
    'event_registration_decided' ||
    'event_changed' => Icons.event_available_outlined,
    _ => Icons.notifications_none,
  };
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  final list = GlobalKey<_NotificationListState>();
  Session get session => widget.session;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(t('Notifications')),
        actions: [
          TextButton.icon(
            onPressed: () => list.currentState?.clearAll(),
            icon: const Icon(Icons.delete_sweep_outlined),
            label: Text(t('Clear all')),
          ),
        ],
      ),
      body: Loader<List<dynamic>>(
        load: () async {
          final rows = await session.api.get('/notifications') as List;
          await session.api.post('/notifications/read-all');
          return rows;
        },
        builder: (context, rows, _) => _NotificationList(
          key: list,
          session: session,
          rows: rows.cast<Map<String, dynamic>>(),
        ),
      ),
    );
  }
}

/// The list itself: swipe one away to delete it, or clear them all.
class _NotificationList extends StatefulWidget {
  const _NotificationList({
    super.key,
    required this.session,
    required this.rows,
  });
  final Session session;
  final List<Map<String, dynamic>> rows;

  @override
  State<_NotificationList> createState() => _NotificationListState();
}

class _NotificationListState extends State<_NotificationList> {
  late final List<Map<String, dynamic>> rows = [...widget.rows];
  Session get session => widget.session;

  void _toast(String msg) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  Future<void> clearAll() async {
    if (rows.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('Clear all notifications?')),
        content: Text(t('They are removed from this list for good.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(t('Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(t('Clear all')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final before = [...rows];
    setState(rows.clear);
    try {
      await session.api.delete('/notifications');
    } catch (_) {
      if (!mounted) return;
      setState(() => rows.addAll(before));
      _toast(t('Could not clear. Try again.'));
    }
  }

  Future<void> _remove(Map<String, dynamic> n) async {
    final at = rows.indexOf(n);
    setState(() => rows.remove(n));
    try {
      await session.api.delete('/notifications/${n['id']}');
    } catch (_) {
      if (!mounted) return;
      setState(() => rows.insert(at.clamp(0, rows.length), n));
      _toast(t('Could not delete. Try again.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) {
      return ListView(
        children: [
          EmptyNote(
            t(
              'Nothing yet. Meeting invitations, call requests and reminders show up here.',
            ),
          ),
        ],
      );
    }
    return ListView.separated(
      itemCount: rows.length,
      separatorBuilder: (_, _) => const Divider(height: 1, indent: 64),
      itemBuilder: (context, i) {
        final n = rows[i];
        return Dismissible(
          key: ValueKey(n['id']),
          direction: DismissDirection.endToStart,
          background: Container(
            color: AppColors.saffronSoft,
            alignment: AlignmentDirectional.centerEnd,
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: const Icon(
              Icons.delete_outline,
              color: AppColors.saffronInk,
            ),
          ),
          onDismissed: (_) => _remove(n),
          child: _tile(context, n),
        );
      },
    );
  }

  Widget _tile(BuildContext context, Map<String, dynamic> n) {
    // The server may send [] instead of {} when there is nothing extra.
    final raw = n['data'];
    final data = raw is Map
        ? Map<String, dynamic>.from(raw)
        : <String, dynamic>{};
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: n['is_read'] == true
            ? AppColors.ground
            : AppColors.saffronSoft,
        child: Icon(
          NotificationsScreen._icon(n['type'] as String),
          color: AppColors.saffronInk,
          size: 20,
        ),
      ),
      title: Text(
        n['title'] as String,
        style: TextStyle(
          fontWeight: n['is_read'] == true ? FontWeight.w500 : FontWeight.w800,
        ),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [n['body'], ago(n['at'] as String)].whereType<String>().join(' · '),
          ),
          if (data['image'] is String)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Image.network(
                    data['image'] as String,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
        ],
      ),
      onTap: () => openNotification(Navigator.of(context), session, data),
    );
  }
}

int? _int(Object? v) => v is int ? v : int.tryParse('${v ?? ''}');

/// The screen a notification opens: its link (a post, profile, guide page…) or what it is about.
/// Push messages carry every value as text, so ids are read either way.
Widget? notificationScreen(Session session, Map<String, dynamic> data) {
  final link = data['link'];
  if (link is String && link.isNotEmpty) {
    final uri = Uri.tryParse(link);
    final w = uri == null ? null : AbvpLinks.screenFor(session, uri);
    if (w != null) return w;
  }
  final meeting = _int(data['meeting_id']);
  final help = _int(data['help_id']);
  final event = _int(data['event_id']);
  final post = _int(data['post_id']);
  final circular = _int(data['circular_id']);
  if (meeting != null) return MeetingScreen(session: session, id: meeting);
  if (help != null && event != null) {
    return ChatScreen(session: session, eventId: event, helpId: help);
  }
  if (post != null) return PostScreen(session: session, id: post);
  final member = data['member_id'];
  if (member is String && member.isNotEmpty) {
    return MemberProfileScreen(session: session, memberId: member);
  }
  if (event != null) return EventScreen(session: session, id: event);
  if (circular != null) return CircularScreen(session: session, id: circular);
  return null;
}

/// Opens what a notification is about. A link to another website opens in the browser; with
/// nothing to open, [fallbackToList] shows the notifications list.
void openNotification(
  NavigatorState nav,
  Session session,
  Map<String, dynamic> data, {
  bool fallbackToList = false,
}) {
  final w = notificationScreen(session, data);
  if (w != null) {
    nav.push(MaterialPageRoute(builder: (_) => w));
    return;
  }
  final link = data['link'];
  if (link is String && link.startsWith('http')) {
    openLink(link);
    return;
  }
  if (fallbackToList) {
    nav.push(
      MaterialPageRoute(builder: (_) => NotificationsScreen(session: session)),
    );
  }
}
