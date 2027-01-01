import 'package:flutter/material.dart';

import '../l10n.dart';
import '../state/session.dart';
import '../theme.dart';
import '../widgets/loader.dart';
import 'chats_screen.dart';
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
    'event_cancelled' => Icons.event_busy_outlined,
    'event_announcement' || 'team_announcement' => Icons.campaign_outlined,
    'stay_allocated' => Icons.bed_rounded,
    'pickup_assigned' || 'vehicle_passengers' => Icons.directions_bus_rounded,
    'duty_assigned' ||
    'duty_removed' ||
    'duty_declined' => Icons.badge_outlined,
    'team_added' || 'team_lead' || 'event_staff' => Icons.groups_2_outlined,
    'profile_verified' => Icons.verified_rounded,
    'security_new_sign_in' => Icons.lock_outline_rounded,
    'promotion' => Icons.rocket_launch_outlined,
    'help_resolved' => Icons.check_circle_outline,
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
          IconButton(
            tooltip: t('Clear all'),
            onPressed: () => list.currentState?.clearAll(),
            icon: const Icon(Icons.delete_sweep_outlined),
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

  String _filter = 'all';

  static String _group(String type) {
    if (type.startsWith('post_') || type == 'new_follower') return 'community';
    if (type.startsWith('event_') ||
        type.startsWith('meeting_') ||
        type.startsWith('help_') ||
        type.startsWith('duty_') ||
        type.startsWith('team_') ||
        type.startsWith('call_') ||
        type == 'stay_allocated' ||
        type == 'pickup_assigned' ||
        type == 'vehicle_passengers' ||
        type == 'action_item') {
      return 'events';
    }
    return 'updates';
  }

  static ({Color a, Color b}) _colors(String type) {
    if (type == 'security_new_sign_in' || type == 'post_hidden') {
      return (a: const Color(0xFFFF7A7A), b: const Color(0xFFD32F2F));
    }
    return switch (_group(type)) {
      'community' => (a: const Color(0xFFFF6A88), b: const Color(0xFFE3620C)),
      'events' => (a: const Color(0xFF5B9BFF), b: const Color(0xFF3949AB)),
      _ =>
        type == 'broadcast'
            ? (a: const Color(0xFFFFB347), b: const Color(0xFFE3620C))
            : (a: const Color(0xFF34C3A6), b: const Color(0xFF00796B)),
    };
  }

  static String _section(Map<String, dynamic> n) {
    if (n['is_read'] != true) return 'New';
    final at = DateTime.tryParse(n['at'] as String? ?? '')?.toLocal();
    if (at == null) return 'Earlier';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(at.year, at.month, at.day);
    final d = today.difference(day).inDays;
    if (d <= 0) return 'Today';
    if (d == 1) return 'Yesterday';
    if (d < 7) return 'This week';
    return 'Earlier';
  }

  static String _short(String iso) {
    final diff = DateTime.now().difference(DateTime.parse(iso).toLocal());
    if (diff.inMinutes < 1) return t('now');
    if (diff.inMinutes < 60) return '${diff.inMinutes}m';
    if (diff.inHours < 24) return '${diff.inHours}h';
    if (diff.inDays < 7) return '${diff.inDays}d';
    return '${(diff.inDays / 7).floor()}w';
  }

  @override
  Widget build(BuildContext context) {
    final shown = _filter == 'all'
        ? rows
        : rows.where((n) => _group(n['type'] as String) == _filter).toList();
    final unread = rows.where((n) => n['is_read'] != true).length;
    final out = <Widget>[
      SizedBox(
        height: 52,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          children: [
            for (final f in const [
              ('all', 'All'),
              ('community', 'Community'),
              ('events', 'Events'),
              ('updates', 'Updates'),
            ])
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(
                    f.$1 == 'all' && unread > 0
                        ? '${t(f.$2)} · $unread'
                        : t(f.$2),
                  ),
                  selected: _filter == f.$1,
                  showCheckmark: false,
                  selectedColor: AppColors.ink,
                  labelStyle: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: _filter == f.$1 ? Colors.white : AppColors.ink,
                  ),
                  side: BorderSide(
                    color: _filter == f.$1
                        ? AppColors.ink
                        : const Color(0xFFE2DED8),
                  ),
                  shape: const StadiumBorder(),
                  onSelected: (_) => setState(() => _filter = f.$1),
                ),
              ),
          ],
        ),
      ),
    ];
    if (shown.isEmpty) {
      out.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(32, 70, 32, 40),
          child: Column(
            children: [
              Container(
                width: 86,
                height: 86,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.saffronSoft,
                ),
                child: const Icon(
                  Icons.notifications_none_rounded,
                  size: 42,
                  color: AppColors.saffronInk,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                t('No notifications yet'),
                style: const TextStyle(
                  fontSize: AppText.title,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                t(
                  'Likes, replies, new followers, meetings and announcements show up here.',
                ),
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.muted),
              ),
            ],
          ),
        ),
      );
    } else {
      String? last;
      for (final n in shown) {
        final sec = _section(n);
        if (sec != last) {
          last = sec;
          out.add(
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Text(
                t(sec),
                style: const TextStyle(
                  fontSize: AppText.body,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          );
        }
        out.add(
          Dismissible(
            key: ValueKey(n['id']),
            direction: DismissDirection.endToStart,
            background: Container(
              color: const Color(0xFFFFE3E3),
              alignment: AlignmentDirectional.centerEnd,
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: const Icon(Icons.delete_outline, color: Color(0xFFD32F2F)),
            ),
            onDismissed: (_) => _remove(n),
            child: _tile(context, n),
          ),
        );
      }
      out.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 30),
          child: Text(
            t('Swipe left on a notification to delete it.'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppColors.muted,
              fontSize: AppText.label,
            ),
          ),
        ),
      );
    }
    return ListView(children: out);
  }

  Widget _tile(BuildContext context, Map<String, dynamic> n) {
    // The server may send [] instead of {} when there is nothing extra.
    final raw = n['data'];
    final data = raw is Map
        ? Map<String, dynamic>.from(raw)
        : <String, dynamic>{};
    final type = n['type'] as String;
    final c = _colors(type);
    final unread = n['is_read'] != true;
    final actor = n['actor'] is Map
        ? Map<String, dynamic>.from(n['actor'] as Map)
        : null;
    final photo = actor?['photo_url'] as String?;
    final name = actor?['name'] as String? ?? '';
    final body = n['body'] as String?;
    final image = data['image'] as String?;

    final typeBadge = Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(colors: [c.a, c.b]),
        border: Border.all(color: Colors.white, width: 2),
      ),
      child: Icon(
        NotificationsScreen._icon(type),
        size: 11,
        color: Colors.white,
      ),
    );
    final leading = SizedBox(
      width: 52,
      height: 52,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (actor != null)
            CircleAvatar(
              radius: 26,
              backgroundColor: c.a.withValues(alpha: 0.2),
              backgroundImage: photo == null ? null : NetworkImage(photo),
              child: photo == null
                  ? Text(
                      name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase(),
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: AppText.section,
                        color: c.b,
                      ),
                    )
                  : null,
            )
          else
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [c.a, c.b],
                ),
              ),
              child: Icon(
                NotificationsScreen._icon(type),
                color: Colors.white,
                size: 24,
              ),
            ),
          if (actor != null)
            Positioned(right: -2, bottom: -2, child: typeBadge),
        ],
      ),
    );

    return Material(
      color: unread ? const Color(0xFFFFE9D6) : Colors.transparent,
      child: InkWell(
        onTap: () => openNotification(Navigator.of(context), session, data),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              leading,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      n['title'] as String,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppText.body,
                        height: 1.3,
                        fontWeight: unread ? FontWeight.w800 : FontWeight.w600,
                        color: AppColors.ink,
                      ),
                    ),
                    if (body != null && body.trim().isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        body,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: AppText.small,
                          height: 1.3,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                    if (image != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: AspectRatio(
                            aspectRatio: 16 / 9,
                            child: Image.network(
                              image,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) =>
                                  Container(color: AppColors.saffronSoft),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    n['at'] == null ? '' : _short(n['at'] as String),
                    style: TextStyle(
                      fontSize: AppText.label,
                      fontWeight: FontWeight.w700,
                      color: unread ? AppColors.saffronInk : AppColors.muted,
                    ),
                  ),
                  if (unread) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: 9,
                      height: 9,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppColors.saffron,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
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
  final chat = _int(data['chat_id']);
  if (chat != null && data['type'] == 'chat') {
    return DirectChatScreen(session: session, chatId: chat);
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
