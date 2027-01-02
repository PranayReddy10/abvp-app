import 'dart:async';

import '../../l10n.dart';
import '../../models.dart' show Profile;
import '../../util/open_link.dart';
import '../../widgets/theme_banner.dart' show HomeThemeArt;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../api/api_client.dart';
import '../../state/session.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../../widgets/kit.dart';
import '../../widgets/loader.dart';
import '../../widgets/motion.dart';
import '../duties_screen.dart';
import '../sangathan_screen.dart';
import '../edit_profile_screen.dart';
import '../feed_screen.dart' show MemberProfileScreen, openPhoto, PostCard;
import '../guide/guide_hub.dart';
import 'delegate_form.dart';
import '../meeting_screen.dart';
import '../../analytics.dart';
import '../chats_screen.dart';
import '../notifications_screen.dart';
import '../search_screen.dart';
import '../../brand.dart';
import '../my_vehicles.dart' show MyVehiclesCard;
import '../events_screen.dart' show AllEventsScreen, EventScreen;
import '../circulars_screen.dart';
import '../../widgets/format.dart' show day;
import '../qr_screen.dart' show MyQrScreen;
import '../reels_screen.dart' show ReelsScreen;
import '../guide/guide_sections.dart' show ArticleScreen;

typedef Json = Map<String, dynamic>;

Color _hex(String? h, [Color fallback = AppColors.saffron]) {
  if (h == null || h.length != 7) return fallback;
  return Color(int.parse('FF${h.substring(1)}', radix: 16));
}

String _ist(String iso, String pattern) => DateFormat(pattern).format(
  DateTime.parse(iso).toUtc().add(const Duration(hours: 5, minutes: 30)),
);

Future<void> _call(String m) => launchUrl(Uri.parse('tel:$m'));
Future<void> _wa(String m) => launchUrl(
  Uri.parse('https://wa.me/${m.replaceAll(RegExp(r'\D'), '')}'),
  mode: LaunchMode.externalApplication,
);

/// Everything the home needs in one go: the conference, my seva and the team tree.
class _HomeData {
  _HomeData(
    this.conference,
    this.seva,
    this.tree, [
    this.delegate,
    this.posts = const [],
    this.thought,
  ]);

  /// GET /thought-for-today: the admin's thought for today, or null for our own.
  final Json? thought;

  /// Upcoming events (GET /events) and the newest Chhatra Shakti articles (GET /magazine).
  List<Json> events = const [];
  List<Json> magazine = const [];

  /// The newest circular (GET /circulars).
  Json? circular;

  /// The newest community posts, for the strip on Home.
  final List<Json> posts;
  final Json? conference;
  final Json seva;
  final Json? tree;

  /// GET /events/{id}/delegate: whether I have filled the delegate form.
  final Json? delegate;
  bool get isDelegate => delegate?['registration'] != null;
  List<Json> get places => ((seva['places'] as List?) ?? []).cast<Json>();
  List<Json> get chats => ((seva['chats'] as List?) ?? []).cast<Json>();
  List<Json> get ghats => ((tree?['ghats'] as List?) ?? []).cast<Json>();
  Set<int> get manageable => {
    for (final c in chats)
      if (c['can_manage'] == true) c['team_id'] as int,
  };
}

Future<_HomeData> _loadHome(Session session) async {
  final conf = await session.api.get('/conference') as Json?;
  final seva = await session.api.get('/me/seva') as Json;
  Json? tree;
  Json? delegate;
  var posts = <Json>[];
  if (conf != null && conf['has_teams'] == true) {
    tree = await session.api.get('/events/${conf['id']}/teams') as Json;
  }
  if (conf != null) {
    try {
      delegate =
          await session.api.get('/events/${conf['id']}/delegate') as Json?;
    } on ApiException {
      delegate = null;
    }
  }
  try {
    posts = ((await session.api.get('/feed') as List?) ?? [])
        .cast<Json>()
        .where((p) => p['hidden'] != true)
        .take(10)
        .toList();
  } on ApiException {
    posts = [];
  }
  Json? thought;
  try {
    thought = await session.api.get('/thought-for-today') as Json?;
  } on ApiException {
    thought = null;
  }
  final data = _HomeData(conf, seva, tree, delegate, posts, thought);
  try {
    data.events = ((await session.api.get('/events') as List?) ?? [])
        .cast<Json>()
        .where((e) => e['status'] == 'published')
        .take(6)
        .toList();
  } on ApiException {
    data.events = [];
  }
  try {
    data.magazine = ((await session.api.get('/magazine') as List?) ?? [])
        .cast<Json>()
        .take(3)
        .toList();
  } on ApiException {
    data.magazine = [];
  }
  try {
    final c = (await session.api.get('/circulars') as List?) ?? [];
    data.circular = c.isEmpty ? null : c.first as Json;
  } on ApiException {
    data.circular = null;
  }
  return data;
}

/// Home: a saffron header with me in it, the conference with a live countdown, quick actions,
/// the delegate and volunteer sides, a thought for the day, my volunteer team and the newest
/// community posts.
class ConferenceHome extends StatelessWidget {
  const ConferenceHome({
    super.key,
    required this.session,
    this.onOpenCommunity,
  });
  final Session session;
  final VoidCallback? onOpenCommunity;

  @override
  Widget build(BuildContext context) {
    // An occasion theme keeps its own banner header; otherwise the Bharat look.
    final themed = session.theme != null;
    return Loader<_HomeData>(
      load: () => _loadHome(session),
      builder: (context, d, reload) => ListView(
        padding: const EdgeInsets.only(bottom: 120),
        children: [
          // One list item for both: a list only hands a tap to the item whose own area holds it,
          // so the shortcut card (shifted up over the header) must share the header's item, or
          // taps on its icons land on the header behind it.
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (themed)
                _HomeHeader(session: session, data: d)
              else
                _BharatHeader(session: session, data: d),
              Transform.translate(
                offset: Offset(0, themed ? -46 : 0),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // The newest circular, as a strip right under the greeting.
                      if (!themed && d.circular != null) ...[
                        const SizedBox(height: 14),
                        FadeSlideIn(
                          child: _CircularTicker(
                            session: session,
                            c: d.circular!,
                          ),
                        ),
                      ],
                      // No conference on: the shortcuts lead. During one, its countdown and tiles do.
                      if (d.conference == null) ...[
                        if (!themed) const SizedBox(height: 14),
                        FadeSlideIn(
                          child: _QuickActions(
                            session: session,
                            events: d.events,
                          ),
                        ),
                      ],
                      if (d.conference != null) ...[
                        const SizedBox(height: 18),
                        FadeSlideIn(
                          child: _Countdown(
                            session: session,
                            conf: d.conference!,
                          ),
                        ),
                        const SizedBox(height: 18),
                        FadeSlideIn(
                          index: 2,
                          child: _SideTiles(
                            session: session,
                            data: d,
                            onChanged: reload,
                          ),
                        ),
                      ],
                      if (d.conference != null) ...[
                        const SizedBox(height: 18),
                        FadeSlideIn(
                          index: 3,
                          child: _QuickActions(
                            session: session,
                            events: d.events,
                          ),
                        ),
                      ],
                      // Only for the karyakarta in charge of a vehicle: its passengers.
                      MyVehiclesCard(session: session),
                      if (themed && d.circular != null) ...[
                        const SizedBox(height: 22),
                        FadeSlideIn(
                          index: 3,
                          child: _OfficialNotice(
                            session: session,
                            c: d.circular!,
                          ),
                        ),
                      ],
                      if (d.events.isNotEmpty) ...[
                        const SizedBox(height: 22),
                        FadeSlideIn(
                          index: 3,
                          child: _UpcomingEvents(
                            session: session,
                            events: d.events,
                          ),
                        ),
                      ],
                      if (d.magazine.isNotEmpty) ...[
                        const SizedBox(height: 22),
                        FadeSlideIn(
                          index: 4,
                          child: _MagazineCard(articles: d.magazine),
                        ),
                      ],
                      if (_highlights(d.posts).length >= 2) ...[
                        const SizedBox(height: 22),
                        FadeSlideIn(
                          index: 5,
                          child: _Highlights(
                            photos: _highlights(d.posts),
                            onOpen: onOpenCommunity,
                          ),
                        ),
                      ],
                      const SizedBox(height: 22),
                      FadeSlideIn(index: 5, child: _Thought(custom: d.thought)),
                      if (d.posts.isNotEmpty) ...[
                        const SizedBox(height: 22),
                        _HomeFeed(
                          session: session,
                          posts: d.posts,
                          onOpen: onOpenCommunity,
                        ),
                      ],
                    ],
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

/// The whole conference team: my volunteer place, every ghat as a card, and how to join.
class VolunteerScreen extends StatelessWidget {
  const VolunteerScreen({super.key, required this.session});
  final Session session;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Loader<_HomeData>(
        load: () => _loadHome(session),
        builder: (context, d, reload) => CustomScrollView(
          slivers: [
            SliverAppBar(
              systemOverlayStyle: lightStatusBar,
              pinned: true,
              expandedHeight: 150,
              backgroundColor: const Color(0xFFC24F06),
              foregroundColor: Colors.white,
              actions: [
                if (d.chats.isNotEmpty)
                  TeamChatsButton(session: session, filled: false),
                if (d.ghats.isNotEmpty)
                  IconButton(
                    tooltip: t('Search the team'),
                    icon: const Icon(Icons.search_rounded),
                    onPressed: () => showSearch(
                      context: context,
                      delegate: _TeamSearch(
                        session: session,
                        ghats: d.ghats,
                        manageable: d.manageable,
                      ),
                    ),
                  ),
              ],
              flexibleSpace: FlexibleSpaceBar(
                title: Text(
                  t('Volunteer'),
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
                background: DecoratedBox(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xFFF08A3C), Color(0xFFC24F06)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  child: Align(
                    alignment: const Alignment(0.85, 0.1),
                    child: Icon(
                      Icons.volunteer_activism_rounded,
                      size: 90,
                      color: Colors.white.withValues(alpha: 0.18),
                    ),
                  ),
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
              sliver: SliverList.list(
                children: [
                  if (d.places.isNotEmpty) ...[
                    _MySeva(session: session, data: d, onChanged: reload),
                    const SizedBox(height: 22),
                  ],
                  if (d.ghats.isEmpty)
                    EmptyNote(t('The conference team appears here soon.'))
                  else ...[
                    SectionTitle(t('Conference team')),
                    const SizedBox(height: 10),
                    _GhatGrid(
                      session: session,
                      ghats: d.ghats,
                      manageable: d.manageable,
                      onChanged: reload,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The saffron header of Home: me (photo with a turning ring), greeting, member ID, area, what I
/// am at the conference, and notifications. Soft circles drift behind it.
class _HomeHeader extends StatefulWidget {
  const _HomeHeader({required this.session, required this.data});
  final Session session;
  final _HomeData data;

  @override
  State<_HomeHeader> createState() => _HomeHeaderState();
}

class _HomeHeaderState extends State<_HomeHeader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 8),
  )..repeat();

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final me = session.me;
    final p = me?.profile;
    final name = p?.fullName.isNotEmpty == true
        ? p!.fullName
        : (me?.name ?? '');
    final hello = t('Namaste');
    final chips = <(IconData, String)>[
      if (widget.data.isDelegate) (Icons.badge_rounded, t('Delegate')),
      for (final pl in widget.data.places.take(2))
        (
          Icons.volunteer_activism_rounded,
          '${t(pl['role_label'] as String? ?? '')} · ${(pl['team'] as Json)['name']}',
        ),
    ];
    final top = MediaQuery.paddingOf(context).top;
    // Festival / conference look from Admin → Settings → Occasion theme.
    final theme = session.theme;
    final art = theme == null ? null : HomeThemeArt.of(theme);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: lightStatusBar,
      child: Container(
        clipBehavior: art == null ? Clip.none : Clip.antiAlias,
        decoration: BoxDecoration(
          gradient: art == null
              ? const LinearGradient(
                  colors: [
                    Color(0xFFF59A4C),
                    AppColors.saffron,
                    Color(0xFFB8430A),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                )
              : LinearGradient(
                  colors: [art.top, art.bottom],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
          borderRadius: const BorderRadius.vertical(
            bottom: Radius.circular(36),
          ),
        ),
        child: Stack(
          children: [
            if (art != null) ...art.layers(context, session, top: top),
            Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                top + (art?.garlandUrl != null ? 34 : 14),
                20,
                art == null ? 66 : 50,
              ),
              child: _headerBody(context, session, name, hello, chips, p, art),
            ),
          ],
        ),
      ),
    );
  }

  Widget _headerBody(
    BuildContext context,
    Session session,
    String name,
    String hello,
    List<(IconData, String)> chips,
    Profile? p,
    HomeThemeArt? art,
  ) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Drifting circles: a gentle sense of motion behind the header.
        Positioned.fill(
          child: AnimatedBuilder(
            animation: _spin,
            builder: (_, _) {
              final t = _spin.value * 2 * 3.14159;
              Widget dot(double size, double x, double y, double a) =>
                  Positioned(
                    right: x + 10 * math.cos(t + a),
                    top: y + 8 * math.sin(t + a),
                    child: Container(
                      width: size,
                      height: size,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: 0.09),
                      ),
                    ),
                  );
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  dot(140, -50, -60, 0),
                  dot(70, 90, 40, 2),
                  dot(36, 30, 96, 4),
                ],
              );
            },
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                GestureDetector(
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => EditProfileScreen(session: session),
                    ),
                  ),
                  child: SizedBox(
                    width: 66,
                    height: 66,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        RotationTransition(
                          turns: _spin,
                          child: Container(
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: SweepGradient(
                                colors: [
                                  Colors.white,
                                  Color(0xFFFFD7AE),
                                  Color(0x00FFFFFF),
                                  Colors.white,
                                ],
                              ),
                            ),
                          ),
                        ),
                        Container(
                          width: 59,
                          height: 59,
                          padding: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            shape: BoxShape.circle,
                          ),
                          child: Initials(
                            name,
                            photoUrl: p?.photoUrl,
                            size: 55,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            '$hello ',
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: AppText.small,
                            ),
                          ),
                          const _Wave(),
                        ],
                      ),
                      // The full name, always: long names wrap and get a little smaller.
                      Text(
                        name.isEmpty ? t('Welcome') : name,
                        softWrap: true,
                        style: TextStyle(
                          fontFamily: 'Anek',
                          color: Colors.white,
                          fontSize: name.length > 28
                              ? 18
                              : name.length > 18
                              ? 20
                              : 23,
                          fontWeight: FontWeight.w800,
                          height: 1.15,
                        ),
                      ),
                      // Member ID on its own line; the area under it, in full (two lines if long).
                      if ((p?.memberId ?? '').isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.badge_outlined,
                                size: 14,
                                color: Colors.white70,
                              ),
                              const SizedBox(width: 5),
                              Flexible(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    p!.memberId!,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: AppText.small,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.4,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      if ((p?.orgUnitLabel ?? '').isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Padding(
                                padding: EdgeInsets.only(top: 1),
                                child: Icon(
                                  Icons.place_outlined,
                                  size: 14,
                                  color: Colors.white70,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  p!.orgUnitLabel!,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: AppText.label,
                                    height: 1.25,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                ChatIconButton(session: session, light: true),
                const SizedBox(width: 8),
                Material(
                  color: Colors.white.withValues(alpha: 0.18),
                  shape: const CircleBorder(),
                  child: IconButton(
                    tooltip: t('Notifications'),
                    icon: const Icon(
                      Icons.notifications_none_rounded,
                      color: Colors.white,
                    ),
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => NotificationsScreen(session: session),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (chips.isNotEmpty) ...[
              const SizedBox(height: 14),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final (icon, label) in chips)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(icon, size: 15, color: Colors.white),
                          const SizedBox(width: 5),
                          Text(
                            label,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: AppText.label,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
            if (art != null) art.footer(context, session),
          ],
        ),
      ],
    );
  }
}

/// A small namaste that bows now and then.
class _Wave extends StatefulWidget {
  const _Wave();

  @override
  State<_Wave> createState() => _WaveState();
}

class _WaveState extends State<_Wave> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (_, child) {
      final t = _c.value;
      final bow = t < 0.3 ? (t < 0.15 ? t / 0.15 : (0.3 - t) / 0.15) : 0.0;
      return Transform.rotate(angle: -0.35 * bow, child: child);
    },
    child: const Text('🙏', style: TextStyle(fontSize: AppText.small)),
  );
}

/// Delegate: the form the first time (when registration is open); after that the guide.
/// With [edit], a registered delegate opens their form again to change it.
Future<void> _openDelegate(
  BuildContext context,
  Session session,
  _HomeData data,
  Future<void> Function() onChanged, {
  bool edit = false,
}) async {
  final conf = data.conference!;
  final id = conf['id'] as int;
  // Everyone opens the guide; it asks for the delegate form only at Accommodation and Transport.
  if (!edit && conf['guide_enabled'] == true) {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => GuideHub(session: session, eventId: id),
      ),
    );
    await onChanged();
    return;
  }
  if (!data.isDelegate || edit) {
    final d = data.delegate;
    if (d == null || (!data.isDelegate && d['open'] != true)) {
      await _registrationClosed(context, session);
      return;
    }
    final done = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            DelegateFormScreen(session: session, eventId: id, data: d),
      ),
    );
    await onChanged();
    if (done != true || edit || !context.mounted) return;
  }
  if (!context.mounted) return;
  if (conf['guide_enabled'] == true) {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => GuideHub(session: session, eventId: id),
      ),
    );
  } else {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          t(
            'You are registered as a delegate. The guide opens closer to the conference.',
          ),
        ),
      ),
    );
  }
}

/// Registration is switched off for the event: say so clearly (and tell admins where to switch it on).
Future<void> _registrationClosed(BuildContext context, Session session) {
  final perms = ((session.me?.json['permissions'] as List?) ?? [])
      .cast<String>();
  final admin = perms.contains('events.manage');
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(
        Icons.event_busy_rounded,
        size: 36,
        color: AppColors.saffron,
      ),
      title: Text(t('Delegate registration is not open yet')),
      content: Text(
        admin
            ? t(
                'Switch it on in the admin panel: Events → the conference → Guide → "Delegate registration". The form opens here straight away after that.',
              )
            : t(
                'The form opens here as soon as registration starts. You will get a notification.',
              ),
      ),
      actions: [
        FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(t('OK'))),
      ],
    ),
  );
}

/// The conference with a live countdown: days, hours, minutes and seconds ticking. From the first
/// day (India time): which day it is, the session on now and the next one. After it: a thank-you.
class _Countdown extends StatefulWidget {
  const _Countdown({required this.session, required this.conf});
  final Session session;
  final Json conf;

  @override
  State<_Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<_Countdown> {
  Timer? _tick;
  int _ticks = 0;

  /// GET /events/{id}/now: phase, day, days, now (sessions) and next.
  Json? _now;

  @override
  void initState() {
    super.initState();
    _loadNow();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (++_ticks % 60 == 0) _loadNow();
      setState(() {});
    });
  }

  Future<void> _loadNow() async {
    try {
      final r = await widget.session.api.get(
        '/events/${widget.conf['id']}/now',
      ) as Json?;
      if (mounted) setState(() => _now = r);
    } catch (_) {
      // The dates alone still give the timer, live or thank-you.
    }
  }

  void _openGuide() => Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) =>
          GuideHub(session: widget.session, eventId: widget.conf['id'] as int),
    ),
  );

  Widget _slot(String label, Json s, {bool now = false}) {
    final ends = s['ends_at'] as String?;
    final sub = [
      s['location'] as String?,
      if (now && ends != null) '${t('till')} ${_ist(ends, 'h:mm a')}',
    ].whereType<String>().where((x) => x.isNotEmpty).join(' · ');
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Material(
        color: AppColors.saffronSoft,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: _openGuide,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label.toUpperCase(),
                        style: const TextStyle(
                          fontSize: AppText.xs,
                          letterSpacing: 1,
                          fontWeight: FontWeight.w800,
                          color: AppColors.saffronDeep,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        s['title'] as String? ?? '',
                        style: const TextStyle(
                          fontSize: AppText.body,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (sub.isNotEmpty)
                        Text(
                          sub,
                          style: TextStyle(
                            fontSize: AppText.label,
                            color: AppColors.muted,
                          ),
                        ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: AppColors.saffronDeep,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final conf = widget.conf;
    final start = DateTime.parse(conf['starts_at'] as String);
    final end = DateTime.parse(conf['ends_at'] as String);
    final now = DateTime.now();
    final left = start.difference(now);
    final phase = _now?['phase'] as String?;
    final over = phase == 'over' || now.isAfter(end);
    final live = !over && (phase == 'live' || now.isAfter(start));
    final day = _now?['day'] as int?;
    final days = _now?['days'] as int?;
    final running = ((_now?['now'] as List?) ?? const []).cast<Json>();
    final next = _now?['next'] as Json?;
    String nextLabel(Json s) {
      final at = s['starts_at'] as String;
      final today = _ist(DateTime.now().toIso8601String(), 'yyyy-MM-dd');
      return _ist(at, 'yyyy-MM-dd') == today
          ? '${t('Next')} · ${_ist(at, 'h:mm a')}'
          : '${t('Next')} · ${_ist(at, 'EEE, h:mm a')}';
    }

    Widget unit(int v, String label) => Expanded(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 4),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.saffronSoft,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          children: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 350),
              transitionBuilder: (c, a) => SlideTransition(
                position: Tween(
                  begin: const Offset(0, -0.5),
                  end: Offset.zero,
                ).animate(a),
                child: FadeTransition(opacity: a, child: c),
              ),
              child: Text(
                v.toString().padLeft(2, '0'),
                key: ValueKey(v),
                style: const TextStyle(
                  fontFamily: 'Anek',
                  fontSize: AppText.large,
                  fontWeight: FontWeight.w800,
                  color: AppColors.saffronDeep,
                ),
              ),
            ),
            Text(
              label,
              style: TextStyle(
                fontSize: AppText.xs,
                fontWeight: FontWeight.w700,
                color: AppColors.saffronInk,
              ),
            ),
          ],
        ),
      ),
    );
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: AppColors.saffron.withValues(alpha: 0.18),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
        border: Border.all(color: AppColors.cardLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 52,
                height: 52,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.saffronSoft, width: 2),
                ),
                child: const BrandLogo(),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      conf['title'] as String,
                      style: const TextStyle(
                        fontFamily: 'Anek',
                        fontSize: AppText.title,
                        fontWeight: FontWeight.w800,
                        height: 1.15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${_ist(conf['starts_at'] as String, 'd')}–${_ist(conf['ends_at'] as String, 'd MMM yyyy')} · ${conf['venue']}',
                      style: TextStyle(
                        color: AppColors.muted,
                        fontSize: AppText.label,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (over)
            Text(
              t('Thank you for being part of it.'),
              style: TextStyle(fontWeight: FontWeight.w700),
            )
          else if (live) ...[
            Container(
              padding: const EdgeInsets.symmetric(vertical: 12),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFF59A4C), AppColors.saffronDeep],
                ),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                day != null && days != null
                    ? '● ${t('Day {n} of {m}', {'n': day, 'm': days})} · ${t('Happening now')}'
                    : t('● Happening now'),
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: AppText.body,
                ),
              ),
            ),
            for (final s in running) _slot(t('Now'), s, now: true),
            if (next != null) _slot(nextLabel(next), next),
          ] else
            Row(
              children: [
                unit(left.inDays, t('DAYS')),
                unit(left.inHours % 24, t('HOURS')),
                unit(left.inMinutes % 60, t('MINS')),
                unit(left.inSeconds % 60, t('SECS')),
              ],
            ),
        ],
      ),
    );
  }
}

/// Delegate side and volunteer side, side by side, in saffron.
class _SideTiles extends StatelessWidget {
  const _SideTiles({
    required this.session,
    required this.data,
    required this.onChanged,
  });
  final Session session;
  final _HomeData data;
  final Future<void> Function() onChanged;

  /// First time the form; after that straight into the guide (which has t("Edit my delegate form")).
  Future<void> _delegate(BuildContext context) =>
      _openDelegate(context, session, data, onChanged);

  @override
  Widget build(BuildContext context) {
    final seva = data.places.isNotEmpty;
    Widget tile(
      String title,
      String sub,
      IconData icon,
      List<Color> colors,
      VoidCallback onTap,
    ) => Expanded(
      child: Pressable(
        onTap: onTap,
        child: Container(
          height: 150,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            gradient: LinearGradient(
              colors: colors,
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            boxShadow: [
              BoxShadow(
                color: colors.last.withValues(alpha: 0.3),
                blurRadius: 16,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Stack(
            children: [
              Positioned(
                right: -14,
                bottom: -14,
                child: Icon(
                  icon,
                  size: 90,
                  color: Colors.white.withValues(alpha: 0.14),
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(icon, color: Colors.white, size: 24),
                  ),
                  const Spacer(),
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: AppText.title,
                    ),
                  ),
                  Text(
                    sub,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: AppText.label,
                    ),
                    maxLines: 2,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    return Row(
      children: [
        tile(
          t('Delegate'),
          data.isDelegate
              ? t('Registered ✓ · open guide')
              : data.conference?['guide_enabled'] == true
              ? t('Stay, transport, food, sessions and help')
              : t('Fill the delegate form'),
          data.isDelegate ? Icons.verified_rounded : Icons.badge_rounded,
          const [Color(0xFFF59A4C), Color(0xFFC24F06)],
          () => _delegate(context),
        ),
        const SizedBox(width: 12),
        tile(
          t('Volunteer'),
          seva
              ? (data.places.first['team'] as Json)['name'] as String
              : t('Ghats, departments, team'),
          Icons.volunteer_activism_rounded,
          const [Color(0xFFFFB35C), Color(0xFFD9730D)],
          () async {
            Analytics.screen('Volunteer');
            await Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => VolunteerScreen(session: session),
              ),
            );
            onChanged();
          },
        ),
      ],
    );
  }
}

/// A thought for the day: the admin's one for today if set, otherwise ours – a new one each day.
class _Thought extends StatelessWidget {
  const _Thought({this.custom});
  final Json? custom;

  static List<(String, String)> get _thoughts => [
    (
      t('Arise, awake, and stop not till the goal is reached.'),
      t('Swami Vivekananda'),
    ),
    (
      t('Education is the manifestation of the perfection already in man.'),
      t('Swami Vivekananda'),
    ),
    (
      t('Take up one idea. Make that one idea your life.'),
      t('Swami Vivekananda'),
    ),
    (t('Strength is life, weakness is death.'), t('Swami Vivekananda')),
    (t('The future depends on what you do today.'), t('Mahatma Gandhi')),
    (
      t('Be the change that you wish to see in the world.'),
      t('Mahatma Gandhi'),
    ),
    (t('Character, once lost, is lost forever.'), t('Swami Vivekananda')),
  ];

  @override
  Widget build(BuildContext context) {
    final day = DateTime.now().difference(DateTime(2026)).inDays;
    final own = (custom?['text'] as String?)?.trim() ?? '';
    final (text, by) = own.isNotEmpty
        ? (own, (custom?['by'] as String?)?.trim() ?? '')
        : _thoughts[day % _thoughts.length];
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: AppColors.surface,
        border: Border.all(color: AppColors.saffronSoft, width: 1.5),
        boxShadow: AppShadow.card,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                colors: [Color(0xFFF59A4C), AppColors.saffronDeep],
              ),
            ),
            child: const Icon(
              Icons.format_quote_rounded,
              color: Colors.white,
              size: 22,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t('THOUGHT FOR TODAY'),
                  style: TextStyle(
                    fontSize: AppText.xs,
                    letterSpacing: 1.1,
                    fontWeight: FontWeight.w800,
                    color: AppColors.saffron,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '“$text”',
                  style: const TextStyle(
                    fontSize: AppText.body,
                    fontWeight: FontWeight.w700,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 4),
                if (by.isNotEmpty)
                  Text(
                    '— $by',
                    style: TextStyle(
                      color: AppColors.muted,
                      fontSize: AppText.label,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// All my conference team chats, opened from the message icon on Home and Volunteer.
class TeamChatsScreen extends StatelessWidget {
  const TeamChatsScreen({super.key, required this.session});
  final Session session;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('Team chats'))),
      body: Loader<List<Json>>(
        load: () async =>
            (((await session.api.get('/me/seva') as Json)['chats'] as List?) ??
                    [])
                .cast<Json>(),
        builder: (context, chats, reload) => chats.isEmpty
            ? Center(child: EmptyNote(t('No messages yet')))
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
                children: [
                  for (final c in chats) _chatTile(context, session, c, reload),
                ],
              ),
      ),
    );
  }
}

/// Round message button for the headers, shown only to conference team members.
class TeamChatsButton extends StatelessWidget {
  const TeamChatsButton({
    super.key,
    required this.session,
    this.filled = true,
    this.compact = false,
  });
  final Session session;
  final bool filled;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final btn = IconButton(
      constraints: compact
          ? const BoxConstraints.tightFor(width: 42, height: 42)
          : null,
      padding: compact ? EdgeInsets.zero : null,
      tooltip: t('Team chats'),
      icon: Icon(Icons.forum_outlined, color: filled ? Colors.white : null),
      onPressed: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => TeamChatsScreen(session: session)),
      ),
    );
    if (!filled) return btn;
    return Material(
      color: Colors.white.withValues(alpha: 0.18),
      shape: const CircleBorder(),
      child: btn,
    );
  }
}

/// My role(s), my team chats, next meeting, tasks and announcements.
class _MySeva extends StatelessWidget {
  const _MySeva({
    required this.session,
    required this.data,
    required this.onChanged,
  });
  final Session session;
  final _HomeData data;
  final Future<void> Function() onChanged;

  @override
  Widget build(BuildContext context) {
    final seva = data.seva;
    final meetings = ((seva['meetings'] as List?) ?? []).cast<Json>();
    final tasks = ((seva['tasks'] as List?) ?? []).cast<Json>();
    final news = ((seva['announcements'] as List?) ?? []).cast<Json>();
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(t('Volunteer')),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final p in data.places)
              _RoleChip(
                color: _hex((p['team'] as Json)['color'] as String?),
                text:
                    '${t(p['role_label'] as String? ?? '')} · ${(p['team'] as Json)['name']}${p['ghat'] != null ? ' · ${(p['ghat'] as Json)['name']}' : ''}',
              ),
          ],
        ),
        const SizedBox(height: 12),
        // What my department may open without the admin panel (set by the admin).
        for (final p in data.places.where(
          (p) => ((p['tools'] as List?) ?? []).isNotEmpty,
        ))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Panel(
              padding: const EdgeInsets.all(14),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => TeamDelegatesScreen(
                    session: session,
                    teamId: (p['team'] as Json)['id'] as int,
                    teamName: (p['team'] as Json)['name'] as String,
                  ),
                ),
              ),
              child: Row(
                children: [
                  const CircleAvatar(
                    backgroundColor: Color(0x222F6BFF),
                    child: Icon(Icons.train_rounded, color: Color(0xFF2F6BFF)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${((p['tools'] as List).contains('arrivals')) ? t('Arrivals') : t('Delegates')} · ${(p['team'] as Json)['name']}',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        Text(
                          ((p['tools'] as List).contains('arrivals'))
                              ? t(
                                  'Who comes when – train, bus, flight – and where',
                                )
                              : t('Delegate list with phone numbers'),
                          style: TextStyle(
                            color: AppColors.muted,
                            fontSize: AppText.small,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded),
                ],
              ),
            ),
          ),
        if (meetings.isNotEmpty) ...[
          const SizedBox(height: 6),
          for (final m in meetings.take(2))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Panel(
                color: AppColors.infoSoft,
                padding: const EdgeInsets.all(14),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) =>
                        MeetingScreen(session: session, id: m['id'] as int),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(Icons.groups_rounded, color: AppColors.info),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(m['title'] as String, style: text.titleSmall),
                          Text(
                            '${_ist(m['starts_at'] as String, 'EEE d MMM, h:mm a')} · ${m['team'] ?? ''}',
                            style: text.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    if (m['link'] != null)
                      FilledButton(
                        onPressed: () => launchUrl(
                          Uri.parse(m['link'] as String),
                          mode: LaunchMode.externalApplication,
                        ),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 40),
                        ),
                        child: Text(t('Join')),
                      ),
                  ],
                ),
              ),
            ),
        ],
        if (news.isNotEmpty) ...[
          const SizedBox(height: 6),
          Panel(
            color: AppColors.saffronSoft,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t('📣 Announcements'),
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: AppColors.saffronInk,
                  ),
                ),
                for (final n in news.take(3)) ...[
                  const SizedBox(height: 8),
                  Text(n['body'] as String),
                  Text(
                    '${n['by']} · ${n['team']} · ${_ist(n['at'] as String, 'd MMM, h:mm a')}',
                    style: text.bodySmall?.copyWith(color: AppColors.muted),
                  ),
                ],
              ],
            ),
          ),
        ],
        if (tasks.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(t('My tasks'), style: text.titleMedium),
          const SizedBox(height: 6),
          for (final t in tasks)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: DutyCard(session: session, d: t, onChanged: onChanged),
            ),
        ],
      ],
    );
  }
}

class _RoleChip extends StatelessWidget {
  const _RoleChip({required this.color, required this.text});
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: color,
        fontWeight: FontWeight.w700,
        fontSize: AppText.small,
      ),
    ),
  );
}

class _GhatGrid extends StatelessWidget {
  const _GhatGrid({
    required this.session,
    required this.ghats,
    required this.manageable,
    required this.onChanged,
  });
  final Session session;
  final List<Json> ghats;
  final Set<int> manageable;
  final Future<void> Function() onChanged;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      // No inherited MediaQuery padding: inside the home list it left a big gap below.
      padding: EdgeInsets.zero,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        mainAxisExtent: 196,
      ),
      itemCount: ghats.length,
      itemBuilder: (context, i) {
        final g = ghats[i];
        final c = _hex(g['color'] as String?);
        final heads = (g['heads'] as List).cast<Json>();
        final pramukh = heads
            .where((h) => h['role'] == 'ghat_pramukh')
            .toList();
        final counts = g['counts'] as Json;
        final bg = HSLColor.fromColor(c).withLightness(0.95).toColor();
        return FadeSlideIn(
          index: i,
          child: Pressable(
            onTap: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => GhatScreen(
                    session: session,
                    ghat: g,
                    manageable: manageable,
                  ),
                ),
              );
              onChanged();
            },
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(26),
                border: Border.all(color: c.withValues(alpha: 0.14)),
              ),
              child: Stack(
                children: [
                  Positioned(
                    right: -10,
                    bottom: 34,
                    child: Icon(
                      _ghatIcon(g['name'] as String),
                      size: 70,
                      color: c.withValues(alpha: 0.07),
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(15),
                              gradient: LinearGradient(
                                colors: [
                                  Color.lerp(c, Colors.white, 0.2)!,
                                  Color.lerp(c, Colors.black, 0.15)!,
                                ],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: c.withValues(alpha: 0.3),
                                  blurRadius: 10,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Icon(
                              _ghatIcon(g['name'] as String),
                              color: Colors.white,
                              size: 24,
                            ),
                          ),
                          const Spacer(),
                          Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: AppColors.surface,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.arrow_outward_rounded,
                              size: 18,
                              color: AppColors.ink,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        g['name'] as String,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: AppText.body,
                          height: 1.15,
                          color: AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${counts['departments']} departments',
                        style: TextStyle(
                          color: Color.lerp(c, Colors.black, 0.2),
                          fontSize: AppText.label,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      if (heads.isNotEmpty) _AvatarStack(heads),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              pramukh.isEmpty
                                  ? '${counts['people']} people'
                                  : (pramukh.first['name'] as String)
                                        .replaceFirst(
                                          RegExp(r'^(Shri|Kum|Dr|Smt)\.? '),
                                          '',
                                        ),
                              maxLines: 2,
                              style: TextStyle(
                                fontSize: AppText.xs,
                                height: 1.2,
                                fontWeight: FontWeight.w600,
                                color: AppColors.inkSoft,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// An icon for each ghat, falling back to the department icons.
IconData _ghatIcon(String name) {
  final n = name.toLowerCase();
  const map = <String, IconData>{
    'karyalaya': Icons.apartment_rounded,
    'baithak': Icons.forum_rounded,
    'yatha': Icons.directions_bus_rounded,
    'nivas': Icons.hotel_rounded,
    'bhojan': Icons.restaurant_rounded,
    'jala': Icons.water_drop_rounded,
    'nirmaan': Icons.construction_rounded,
    'karyakram': Icons.theater_comedy_rounded,
    'dvani': Icons.speaker_rounded,
    'prachar': Icons.campaign_rounded,
    'parisar': Icons.place_rounded,
    'athidi': Icons.emoji_people_rounded,
    'kosh': Icons.account_balance_wallet_rounded,
    'karyakarta': Icons.diversity_3_rounded,
    'aapoorti': Icons.local_shipping_rounded,
    'pradarshini': Icons.museum_rounded,
    'shobhayathra': Icons.flag_rounded,
  };
  for (final e in map.entries) {
    if (n.contains(e.key)) return e.value;
  }
  return _deptIcon(name);
}

/// Role colours so a list of people reads at a glance.
Color _roleColor(String? role) => switch (role) {
  'ghat_pramukh' || 'pramukh' => AppColors.saffron,
  'ghat_saha_pramukh' || 'saha_pramukh' => const Color(0xFF7C4DDB),
  'ghat_palak' => const Color(0xFF0E9F8E),
  _ => const Color(0xFF2E55C9),
};

/// One person as a small card. Tap opens their details in a popup.
class PersonTile extends StatelessWidget {
  const PersonTile({
    super.key,
    required this.p,
    this.dense = false,
    this.team,
    this.session,
  });
  final Session? session;
  final Json p;
  final bool dense;
  final String? team;

  @override
  Widget build(BuildContext context) {
    final m = p['mobile'] as String?;
    final rc = _roleColor(p['role'] as String?);
    return Padding(
      padding: EdgeInsets.only(bottom: dense ? 6 : 10),
      child: Pressable(
        onTap: () => showPersonSheet(context, p, team: team, session: session),
        child: Container(
          padding: EdgeInsets.all(dense ? 10 : 12),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF171A2E).withValues(alpha: 0.05),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
            border: Border.all(color: AppColors.cardLine),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(2.5),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: rc, width: 2),
                ),
                child: Initials(
                  p['name'] as String,
                  photoUrl: p['photo_url'] as String?,
                  size: dense ? 36 : 44,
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
                            p['name'] as String,
                            maxLines: 2,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: AppText.body,
                            ),
                          ),
                        ),
                        if (p['verified'] == true) ...[
                          const SizedBox(width: 4),
                          const VerifiedBadge(size: 16),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: rc.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            t(p['role_label'] as String? ?? ''),
                            style: TextStyle(
                              color: rc,
                              fontSize: AppText.xs,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (p['linked'] == true) ...[
                          const SizedBox(width: 6),
                          Icon(
                            Icons.verified_rounded,
                            size: 15,
                            color: AppColors.ok,
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              if (m != null) ...[
                _RoundIcon(Icons.call_rounded, AppColors.ok, () => _call(m)),
                const SizedBox(width: 8),
                _RoundIcon(
                  Icons.chat_rounded,
                  const Color(0xFF25D366),
                  () => _wa(m),
                ),
              ] else
                Icon(Icons.chevron_right_rounded, color: AppColors.muted),
            ],
          ),
        ),
      ),
    );
  }
}

/// A team's people: leads (Pramukh, Saha pramukh) as bigger cards with Call and
/// WhatsApp buttons, then everyone else in one grouped list.
class TeamPeopleList extends StatelessWidget {
  const TeamPeopleList({
    super.key,
    required this.people,
    this.session,
    this.team,
  });
  final List<Json> people;
  final Session? session;
  final String? team;

  static bool isLead(Json p) => const {
    'pramukh',
    'saha_pramukh',
    'ghat_pramukh',
    'ghat_saha_pramukh',
  }.contains(p['role']);

  @override
  Widget build(BuildContext context) {
    final leads = people.where(isLead).toList();
    final rest = people.where((p) => !isLead(p)).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (leads.isNotEmpty) ...[
          _PeopleHeading(t('Team leads'), leads.length),
          for (var i = 0; i < leads.length; i++)
            FadeSlideIn(
              index: i,
              child: _LeadCard(p: leads[i], session: session, team: team),
            ),
          const SizedBox(height: 10),
        ],
        if (rest.isNotEmpty) ...[
          _PeopleHeading(t('Volunteers'), rest.length),
          for (var i = 0; i < rest.length; i++)
            FadeSlideIn(
              index: leads.length + i,
              child: _MemberRow(p: rest[i], session: session, team: team),
            ),
        ],
      ],
    );
  }
}

class _PeopleHeading extends StatelessWidget {
  const _PeopleHeading(this.label, this.count);
  final String label;
  final int count;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 6, 4, 10),
    child: Row(
      children: [
        Text(
          label.toUpperCase(),
          style: TextStyle(
            fontSize: AppText.label,
            letterSpacing: 1,
            fontWeight: FontWeight.w800,
            color: AppColors.muted,
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
          decoration: BoxDecoration(
            color: AppColors.line,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            '$count',
            style: TextStyle(
              fontSize: AppText.label,
              fontWeight: FontWeight.w800,
              color: AppColors.inkSoft,
            ),
          ),
        ),
      ],
    ),
  );
}

/// "@username · Hyderabad", or their note, for the line under a name.
String _personLine(Json p) {
  final bits = <String>[
    if ((p['username'] as String?)?.isNotEmpty ?? false) '@${p['username']}',
    if ((p['place'] as String?)?.isNotEmpty ?? false) p['place'] as String,
  ];
  if (bits.isEmpty && ((p['note'] as String?)?.isNotEmpty ?? false)) {
    bits.add(p['note'] as String);
  }
  return bits.join(' · ');
}

class _TeamRoleChip extends StatelessWidget {
  const _TeamRoleChip(this.p, {this.star = false});
  final Json p;
  final bool star;

  @override
  Widget build(BuildContext context) {
    final rc = _roleColor(p['role'] as String?);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: rc.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (star) ...[
            Icon(Icons.star_rounded, size: 13, color: rc),
            const SizedBox(width: 3),
          ],
          Text(
            t(p['role_label'] as String? ?? ''),
            style: TextStyle(
              color: rc,
              fontSize: AppText.xs,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// A Pramukh or Saha pramukh: big photo, role, @username, and labelled Call / WhatsApp.
class _LeadCard extends StatelessWidget {
  const _LeadCard({required this.p, this.session, this.team});
  final Json p;
  final Session? session;
  final String? team;

  @override
  Widget build(BuildContext context) {
    final m = p['mobile'] as String?;
    final rc = _roleColor(p['role'] as String?);
    final line = _personLine(p);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Pressable(
        onTap: () => showPersonSheet(context, p, team: team, session: session),
        // White behind the photo and name so they read clearly; the role colour
        // fades in on the right side.
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: LinearGradient(
              colors: _softFade(rc, 0.18),
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              stops: _softFadeStops,
            ),
            border: Border.all(color: rc.withValues(alpha: 0.15)),
            boxShadow: [
              BoxShadow(
                color: rc.withValues(alpha: 0.08),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(
                              colors: [rc, Color.lerp(rc, Colors.white, 0.45)!],
                            ),
                          ),
                          child: Container(
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              color: AppColors.surface,
                              shape: BoxShape.circle,
                            ),
                            child: Initials(
                              p['name'] as String,
                              photoUrl: p['photo_url'] as String?,
                              size: 56,
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _TeamRoleChip(p, star: true),
                              const SizedBox(height: 5),
                              NameWithBadge(
                                p['name'] as String,
                                verified: p['verified'] == true,
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: AppText.title,
                                  color: AppColors.ink,
                                ),
                                badgeSize: 17,
                              ),
                              if (line.isNotEmpty)
                                Text(
                                  line,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: AppColors.muted,
                                    fontSize: AppText.small,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (m != null) ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: _ActionPill(
                              icon: Icons.call_rounded,
                              label: t('Call'),
                              color: AppColors.ok,
                              onTap: () => _call(m),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _ActionPill(
                              icon: Icons.chat_rounded,
                              label: 'WhatsApp',
                              color: const Color(0xFF1DA851),
                              onTap: () => _wa(m),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionPill extends StatelessWidget {
  const _ActionPill({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    // Solid, so the card's tint does not show through.
    color: Color.alphaBlend(color.withValues(alpha: 0.12), Colors.white),
    borderRadius: BorderRadius.circular(14),
    child: InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: color, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// One volunteer in the grouped list: photo, name, role, @username, call and WhatsApp.
class _MemberRow extends StatelessWidget {
  const _MemberRow({required this.p, this.session, this.team});
  final Json p;
  final Session? session;
  final String? team;

  @override
  Widget build(BuildContext context) {
    final m = p['mobile'] as String?;
    final rc = _roleColor(p['role'] as String?);
    final line = _personLine(p);
    // A smaller, lighter version of the lead card: white on the left, a faint
    // role colour on the right, role badge beside the name.
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Pressable(
        onTap: () => showPersonSheet(context, p, team: team, session: session),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: LinearGradient(
              colors: _softFade(rc, 0.14),
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              stops: _softFadeStops,
            ),
            border: Border.all(color: rc.withValues(alpha: 0.12)),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF171A2E).withValues(alpha: 0.04),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: rc.withValues(alpha: 0.55),
                    width: 2,
                  ),
                ),
                child: Initials(
                  p['name'] as String,
                  photoUrl: p['photo_url'] as String?,
                  size: 42,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    NameWithBadge(
                      p['name'] as String,
                      verified: p['verified'] == true,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: AppText.body,
                        color: AppColors.ink,
                      ),
                      badgeSize: 15,
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        _TeamRoleChip(p),
                        if (line.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              line,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppColors.muted,
                                fontSize: AppText.label,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              if (m != null) ...[
                _RoundIcon(Icons.call_rounded, AppColors.ok, () => _call(m)),
                const SizedBox(width: 6),
                _RoundIcon(
                  Icons.chat_rounded,
                  const Color(0xFF1DA851),
                  () => _wa(m),
                ),
              ] else
                Icon(Icons.chevron_right_rounded, color: AppColors.muted),
            ],
          ),
        ),
      ),
    );
  }
}

/// A person's details as a popup: photo, role, team, phone, and Call / WhatsApp / Copy.
Future<void> showPersonSheet(
  BuildContext context,
  Json p, {
  String? team,
  Session? session,
}) {
  // Everyone gets this card first; members also get View profile and Follow on it.
  final m = p['mobile'] as String?;
  final rc = _roleColor(p['role'] as String?);
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    showDragHandle: false,
    builder: (ctx) => Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.cardLine),
        boxShadow: AppShadow.card,
      ),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      rc.withValues(alpha: 0.18),
                      rc.withValues(alpha: 0.04),
                    ],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                ),
                child: Column(
                  children: [
                    Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.line,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppColors.surface,
                        border: Border.all(color: rc, width: 3),
                      ),
                      child: GestureDetector(
                        onTap: p['photo_url'] == null
                            ? null
                            : () => openPhoto(ctx, p['photo_url'] as String),
                        child: Initials(
                          p['name'] as String,
                          photoUrl: p['photo_url'] as String?,
                          size: 88,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(
                          child: Text(
                            p['name'] as String,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: AppText.section,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        if (p['verified'] == true) ...[
                          const SizedBox(width: 6),
                          const VerifiedBadge(size: 22),
                        ],
                      ],
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: rc,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        t(p['role_label'] as String? ?? ''),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (team != null)
                      _InfoRow(Icons.groups_rounded, t('Team'), team),
                    _InfoRow(
                      Icons.phone_rounded,
                      t('Mobile'),
                      m ??
                          (p['has_mobile'] == true
                              ? t('Sign in to see the number')
                              : t('No phone yet')),
                    ),
                    _InfoRow(
                      p['linked'] == true
                          ? Icons.verified_rounded
                          : Icons.phone_android_rounded,
                      t('App'),
                      p['linked'] == true
                          ? t('Using ABVP Connect')
                          : t('Not signed in yet'),
                    ),
                    if (p['note'] != null &&
                        (p['note'] as String).trim().isNotEmpty)
                      _InfoRow(
                        Icons.notes_rounded,
                        t('Note'),
                        p['note'] as String,
                      ),
                    if (session != null &&
                        p['member_id'] != null &&
                        p['member_id'] != session.me?.profile?.memberId) ...[
                      const SizedBox(height: 10),
                      _ProfileActions(
                        session: session,
                        memberId: p['member_id'] as String,
                        mobile: m,
                      ),
                    ],
                    if (m != null) ...[
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: AppColors.ok,
                                minimumSize: const Size.fromHeight(50),
                              ),
                              onPressed: () => _call(m),
                              icon: const Icon(Icons.call_rounded),
                              label: Text(t('Call')),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF25D366),
                                minimumSize: const Size.fromHeight(50),
                              ),
                              onPressed: () => _wa(m),
                              icon: const Icon(Icons.chat_rounded),
                              label: const Text('WhatsApp'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: m));
                          Navigator.pop(ctx);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(t('Number copied'))),
                          );
                        },
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        label: Text(t('Copy number')),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Follow and View profile, for people who use the app.
class _ProfileActions extends StatefulWidget {
  const _ProfileActions({
    required this.session,
    required this.memberId,
    this.mobile,
  });
  final Session session;
  final String memberId;
  final String? mobile;

  @override
  State<_ProfileActions> createState() => _ProfileActionsState();
}

class _ProfileActionsState extends State<_ProfileActions> {
  bool? _following;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r =
          await widget.session.api.get('/members/${widget.memberId}') as Json?;
      final social = (r?['social'] as Json?) ?? {};
      if (mounted) setState(() => _following = social['is_following'] == true);
    } catch (_) {
      if (mounted) setState(() => _following = false);
    }
  }

  Future<void> _toggle() async {
    setState(() => _busy = true);
    try {
      final r = await widget.session.api.post(
        '/members/${widget.memberId}/follow',
      ) as Json;
      if (mounted) setState(() => _following = r['following'] == true);
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final following = _following == true;
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
            ),
            onPressed: () {
              final nav = Navigator.of(context);
              nav.pop();
              nav.push(
                MaterialPageRoute(
                  builder: (_) => MemberProfileScreen(
                    session: widget.session,
                    memberId: widget.memberId,
                    mobile: widget.mobile,
                  ),
                ),
              );
            },
            icon: const Icon(Icons.person_rounded),
            label: Text(t('View profile')),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              backgroundColor: following ? AppColors.saffronSoft : null,
              foregroundColor: following ? AppColors.saffronDeep : null,
            ),
            onPressed: _busy || _following == null ? null : _toggle,
            icon: Icon(
              following ? Icons.check_rounded : Icons.person_add_alt_1_rounded,
            ),
            label: Text(following ? t('Following') : t('Follow')),
          ),
        ),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.icon, this.label, this.value);
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: AppColors.ground,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, size: 20, color: AppColors.inkSoft),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  color: AppColors.muted,
                  fontSize: AppText.label,
                ),
              ),
              Text(
                value,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: AppText.body,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// A ghat: its three heads and every department with its people. Heads get their tools here.
class GhatScreen extends StatelessWidget {
  const GhatScreen({
    super.key,
    required this.session,
    required this.ghat,
    required this.manageable,
  });
  final Session session;
  final Json ghat;
  final Set<int> manageable;

  @override
  Widget build(BuildContext context) {
    final c = _hex(ghat['color'] as String?);
    final heads = (ghat['heads'] as List).cast<Json>();
    final depts = (ghat['departments'] as List).cast<Json>();
    final canGhat = manageable.contains(ghat['id']);
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            systemOverlayStyle: lightStatusBar,
            pinned: true,
            expandedHeight: 150,
            backgroundColor: c,
            foregroundColor: Colors.white,
            actions: [
              if (canGhat)
                IconButton(
                  tooltip: t('Ghat chat'),
                  icon: const Icon(Icons.forum_rounded),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => TeamChatScreen(
                        session: session,
                        teamId: ghat['id'] as int,
                      ),
                    ),
                  ),
                ),
            ],
            flexibleSpace: FlexibleSpaceBar(
              title: Text(
                ghat['name'] as String,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
              background: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [c, Color.lerp(c, Colors.black, 0.35)!],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
            sliver: SliverList.list(
              children: [
                _Heading(t('Ghat heads')),
                const SizedBox(height: 10),
                // Each head as a card with Call and WhatsApp, like a department's leads.
                for (var i = 0; i < heads.length; i++)
                  FadeSlideIn(
                    index: i,
                    child: _LeadCard(
                      p: heads[i],
                      team: ghat['name'] as String,
                      session: session,
                    ),
                  ),
                if (heads.isEmpty) EmptyNote(t('No ghat heads yet.')),
                if (canGhat) ...[
                  const SizedBox(height: 12),
                  _HeadActions(
                    session: session,
                    teamId: ghat['id'] as int,
                    isGhat: true,
                    people: [
                      for (final d in depts)
                        ...(d['people'] as List).cast<Json>(),
                    ],
                  ),
                ],
                const SizedBox(height: 22),
                _Heading(t('Departments'), trailing: '${depts.length}'),
                const SizedBox(height: 10),
                for (var i = 0; i < depts.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: FadeSlideIn(
                      index: i,
                      child: _DeptCard(
                        dept: depts[i],
                        ghatName: ghat['name'] as String,
                        color: c,
                        shade: i,
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => DepartmentScreen(
                              session: session,
                              dept: depts[i],
                              ghatName: ghat['name'] as String,
                              color: c,
                              canManage:
                                  canGhat ||
                                  manageable.contains(depts[i]['id']),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Small section heading with an optional count pill.
class _Heading extends StatelessWidget {
  const _Heading(this.text, {this.trailing});
  final String text;
  final String? trailing;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Text(
        text,
        style: const TextStyle(
          fontSize: AppText.title,
          fontWeight: FontWeight.w800,
        ),
      ),
      if (trailing != null) ...[
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
          decoration: BoxDecoration(
            color: AppColors.ground,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            trailing!,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: AppColors.muted,
            ),
          ),
        ),
      ],
    ],
  );
}

/// An icon that fits the department, picked from its name.
IconData _deptIcon(String name) {
  final n = name.toLowerCase();
  const map = <String, IconData>{
    'kitchen': Icons.soup_kitchen_rounded,
    'bhojan': Icons.restaurant_rounded,
    'distribution': Icons.room_service_rounded,
    'tea': Icons.emoji_food_beverage_rounded,
    'leftover': Icons.recycling_rounded,
    'store': Icons.inventory_2_rounded,
    'apoorthi': Icons.local_shipping_rounded,
    'aapoorti': Icons.local_shipping_rounded,
    'medical': Icons.medical_services_rounded,
    'enquiry': Icons.support_agent_rounded,
    'suraksha': Icons.shield_rounded,
    'parking': Icons.local_parking_rounded,
    'sound': Icons.speaker_rounded,
    'light': Icons.lightbulb_rounded,
    'live': Icons.live_tv_rounded,
    'media': Icons.newspaper_rounded,
    'social': Icons.share_rounded,
    'photo': Icons.photo_camera_rounded,
    'stall': Icons.storefront_rounded,
    'decoration': Icons.celebration_rounded,
    'sajavat': Icons.celebration_rounded,
    'water': Icons.water_drop_rounded,
    'clean': Icons.cleaning_services_rounded,
    'tent': Icons.festival_rounded,
    'plumb': Icons.plumbing_rounded,
    'flag': Icons.flag_rounded,
    'stage': Icons.theater_comedy_rounded,
    'sabhagar': Icons.event_seat_rounded,
    'cultural': Icons.music_note_rounded,
    'conference': Icons.groups_rounded,
    'guest': Icons.emoji_people_rounded,
    'welcome': Icons.waving_hand_rounded,
    'reservation': Icons.confirmation_number_rounded,
    'paryatan': Icons.tour_rounded,
    'pratinidhi': Icons.badge_rounded,
    'boys': Icons.hotel_rounded,
    'girls': Icons.hotel_rounded,
    'teacher': Icons.school_rounded,
    'house': Icons.house_rounded,
    'office': Icons.apartment_rounded,
    'printing': Icons.print_rounded,
    'smaarika': Icons.menu_book_rounded,
    'nimantran': Icons.mail_rounded,
    'anumathi': Icons.verified_user_rounded,
    'account': Icons.account_balance_wallet_rounded,
    'vignapana': Icons.campaign_rounded,
    'vastu': Icons.category_rounded,
    'baithak': Icons.forum_rounded,
    'prastav': Icons.description_rounded,
    'samiti': Icons.groups_2_rounded,
    'nec': Icons.groups_2_rounded,
    'vistarak': Icons.directions_walk_rounded,
    'reserved': Icons.bolt_rounded,
    'pradarshini': Icons.museum_rounded,
    'shobhayathra': Icons.directions_run_rounded,
    'speech': Icons.mic_rounded,
    'central': Icons.hub_rounded,
    'vyavasta': Icons.settings_suggest_rounded,
  };
  for (final e in map.entries) {
    if (n.contains(e.key)) return e.value;
  }
  return Icons.groups_rounded;
}

/// Soft pastel tints around the ghat colour, so a list of cards is lively but still belongs to its ghat.
Color _tint(Color c, int i) {
  final hsl = HSLColor.fromColor(c);
  final shifts = [0.0, 28.0, -24.0, 52.0];
  return hsl
      .withHue((hsl.hue + shifts[i % shifts.length]) % 360)
      .withSaturation((hsl.saturation * 0.75).clamp(0.35, 0.8))
      .withLightness(0.93)
      .toColor();
}

Color _deep(Color tint) {
  final hsl = HSLColor.fromColor(tint);
  return hsl.withLightness(0.36).withSaturation(0.6).toColor();
}

class _RoundIcon extends StatelessWidget {
  const _RoundIcon(this.icon, this.color, this.onTap);
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Color.alphaBlend(color.withValues(alpha: 0.12), Colors.white),
    shape: const CircleBorder(),
    child: InkWell(
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(7),
        child: Icon(icon, size: 18, color: color),
      ),
    ),
  );
}

/// Overlapping initials, then +N.
class _AvatarStack extends StatelessWidget {
  const _AvatarStack(this.people);
  final List<Json> people;
  static const max = 3;

  @override
  Widget build(BuildContext context) {
    final shown = people.take(max).toList();
    final more = people.length - shown.length;
    return SizedBox(
      height: 32,
      width: shown.length * 22.0 + 10 + (more > 0 ? 34 : 0),
      child: Stack(
        children: [
          for (var i = 0; i < shown.length; i++)
            Positioned(
              left: i * 22.0,
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  shape: BoxShape.circle,
                ),
                child: Initials(
                  shown[i]['name'] as String,
                  photoUrl: shown[i]['photo_url'] as String?,
                  size: 28,
                ),
              ),
            ),
          if (more > 0)
            Positioned(
              left: shown.length * 22.0 + 6,
              top: 7,
              child: Text(
                '+$more',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: AppColors.inkSoft,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A department as a soft card: icon, name, lead, how many can be reached, people, arrow.
class _DeptCard extends StatelessWidget {
  const _DeptCard({
    required this.dept,
    required this.ghatName,
    required this.color,
    required this.shade,
    required this.onTap,
  });
  final Json dept;
  final String ghatName;
  final Color color;
  final int shade;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final people = (dept['people'] as List).cast<Json>();
    final leads = people
        .where((p) => p['role'] == 'pramukh' || p['role'] == 'saha_pramukh')
        .map((p) => p['name'] as String)
        .toList();
    final bg = _tint(color, shade);
    final ink = _deep(bg);
    final name = dept['name'] as String;
    return Pressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(26),
        ),
        child: Stack(
          children: [
            Positioned(
              right: -6,
              top: -6,
              child: Icon(
                _deptIcon(name),
                size: 64,
                color: ink.withValues(alpha: 0.08),
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 58,
                      height: 58,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        gradient: LinearGradient(
                          colors: [Color.lerp(ink, Colors.white, 0.25)!, ink],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: ink.withValues(alpha: 0.25),
                            blurRadius: 10,
                            offset: const Offset(0, 5),
                          ),
                        ],
                      ),
                      child: Icon(
                        _deptIcon(name),
                        color: Colors.white,
                        size: 30,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.75),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              leads.isEmpty
                                  ? t('Needs a Pramukh')
                                  : t('Pramukh'),
                              style: TextStyle(
                                fontSize: AppText.xs,
                                fontWeight: FontWeight.w700,
                                color: leads.isEmpty ? AppColors.bad : ink,
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            name,
                            style: TextStyle(
                              fontSize: AppText.title,
                              fontWeight: FontWeight.w800,
                              color: AppColors.ink,
                            ),
                          ),
                          Text(
                            leads.isEmpty ? ghatName : leads.join(', '),
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppColors.muted,
                              fontSize: AppText.small,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    if (people.isNotEmpty)
                      _AvatarStack(people)
                    else
                      Text(
                        t('No one yet'),
                        style: TextStyle(color: AppColors.muted),
                      ),
                    const SizedBox(width: 8),
                    if (people.isNotEmpty)
                      Text(
                        people.length == 1
                            ? t('1 person')
                            : t('{n} people', {'n': people.length}),
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: AppColors.inkSoft,
                        ),
                      ),
                    const Spacer(),
                    Container(
                      width: 44,
                      height: 36,
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppColors.cardLine),
                        boxShadow: AppShadow.card,
                      ),
                      child: Icon(
                        Icons.arrow_forward_rounded,
                        color: AppColors.ink,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// One department: its people with call and WhatsApp, and the heads' tools.
class DepartmentScreen extends StatelessWidget {
  const DepartmentScreen({
    super.key,
    required this.session,
    required this.dept,
    required this.ghatName,
    required this.color,
    required this.canManage,
  });
  final Session session;
  final Json dept;
  final String ghatName;
  final Color color;
  final bool canManage;

  @override
  Widget build(BuildContext context) {
    final people = (dept['people'] as List).cast<Json>();
    final bg = _tint(color, 0);
    final ink = _deep(bg);
    final name = dept['name'] as String;
    final order = {'pramukh': 0, 'saha_pramukh': 1, 'volunteer': 2};
    final sorted = [
      ...people,
    ]..sort((a, b) => (order[a['role']] ?? 3).compareTo(order[b['role']] ?? 3));
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: AppBar(backgroundColor: bg, foregroundColor: AppColors.ink),
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: const BorderRadius.vertical(
                bottom: Radius.circular(32),
              ),
            ),
            child: Row(
              children: [
                Hero(
                  tag: 'dept-${dept['id']}',
                  child: Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      color: ink,
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Icon(_deptIcon(name), color: Colors.white, size: 38),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        ghatName.toUpperCase(),
                        style: TextStyle(
                          color: ink,
                          fontSize: AppText.label,
                          letterSpacing: 1,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        name,
                        style: TextStyle(
                          fontSize: AppText.large,
                          fontWeight: FontWeight.w800,
                          color: AppColors.ink,
                        ),
                      ),
                      Text(
                        people.length == 1
                            ? t('1 person')
                            : t('{n} people', {'n': people.length}),
                        style: TextStyle(color: AppColors.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (canManage) ...[
                  _HeadActions(
                    session: session,
                    teamId: dept['id'] as int,
                    isGhat: false,
                    people: people,
                  ),
                  const SizedBox(height: 14),
                ],
                if (sorted.isEmpty)
                  EmptyNote(t('No one in this department yet.'))
                else
                  TeamPeopleList(
                    people: sorted,
                    session: session,
                    team: '$name · $ghatName',
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Team chat, refreshed every 5 seconds. Heads can post an announcement and use their tools.
class TeamChatScreen extends StatefulWidget {
  const TeamChatScreen({
    super.key,
    required this.session,
    required this.teamId,
  });
  final Session session;
  final int teamId;

  @override
  State<TeamChatScreen> createState() => _TeamChatScreenState();
}

class _TeamChatScreenState extends State<TeamChatScreen> {
  final _text = TextEditingController();
  final _scroll = ScrollController();
  final List<Json> _messages = [];
  Json? _team;
  bool _canManage = false;
  bool _announce = false;
  bool _sending = false;
  String? _error;
  Timer? _timer;

  ApiClient get api => widget.session.api;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(
      const Duration(seconds: 10),
      (_) => _load(after: true),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load({bool after = false}) async {
    try {
      final last = _messages.isEmpty ? null : _messages.last['id'];
      final r = await api.get(
        '/teams/${widget.teamId}/messages${after && last != null ? '?after=$last' : ''}',
      ) as Json;
      if (!mounted) return;
      final rows = (r['messages'] as List).cast<Json>();
      setState(() {
        _team = r['team'] as Json;
        _canManage = r['can_manage'] == true;
        if (!after) _messages.clear();
        _messages.addAll(rows);
        _error = null;
      });
      if (rows.isNotEmpty) _toBottom();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  void _toBottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (_scroll.hasClients) {
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  });

  Future<void> _send() async {
    final body = _text.text.trim();
    if (body.isEmpty) return;
    setState(() => _sending = true);
    try {
      final m = await api.post('/teams/${widget.teamId}/messages', {
        'body': body,
        'announcement': _announce,
      }) as Json;
      setState(() {
        _messages.add(m);
        _text.clear();
        _announce = false;
      });
      _toBottom();
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _hex(_team?['color'] as String?);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: c,
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _team?['name'] as String? ?? t('Team chat'),
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
            if (_team?['ghat'] != null)
              Text(
                '${_team!['ghat']} ghat',
                style: const TextStyle(
                  fontSize: AppText.label,
                  color: Colors.white70,
                ),
              ),
          ],
        ),
        actions: [
          if (_canManage)
            IconButton(
              tooltip: t('Team tools'),
              icon: const Icon(Icons.more_vert_rounded),
              onPressed: () => showModalBottomSheet(
                context: context,
                builder: (_) => Padding(
                  padding: const EdgeInsets.all(16),
                  child: _HeadActions(
                    session: widget.session,
                    teamId: widget.teamId,
                    isGhat: _team?['kind'] == 'ghat',
                    people: const [],
                  ),
                ),
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: ErrorBanner(_error!),
            ),
          Expanded(
            child: _messages.isEmpty
                ? EmptyNote(t('No messages yet. Say namaste to your team!'))
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                    itemCount: _messages.length,
                    itemBuilder: (context, i) =>
                        _Bubble(m: _messages[i], color: c),
                  ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_canManage)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FilterChip(
                        label: Text(t('📣 Send as announcement')),
                        selected: _announce,
                        onSelected: (v) => setState(() => _announce = v),
                      ),
                    ),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _text,
                          minLines: 1,
                          maxLines: 4,
                          maxLength: 2000,
                          decoration: InputDecoration(
                            hintText: t('Message your team'),
                            counterText: '',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                        onPressed: _sending ? null : _send,
                        style: IconButton.styleFrom(backgroundColor: c),
                        icon: const Icon(Icons.send_rounded),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.m, required this.color});
  final Json m;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final mine = m['mine'] == true;
    final ann = m['announcement'] == true;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.8,
        ),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        decoration: BoxDecoration(
          color: ann
              ? AppColors.saffronSoft
              : mine
              ? color.withValues(alpha: 0.15)
              : AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: ann ? AppColors.saffron : AppColors.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!mine || ann)
              Text(
                '${ann ? '📣 ' : ''}${m['by']}',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: AppText.label,
                  color: ann ? AppColors.saffronInk : color,
                ),
              ),
            Text(m['body'] as String),
            Text(
              _ist(m['at'] as String, 'd MMM, h:mm a'),
              style: TextStyle(fontSize: AppText.xs, color: AppColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}

/// Heads' tools for a ghat or department: chat, add a person, schedule a meeting, assign a task.
class _HeadActions extends StatelessWidget {
  const _HeadActions({
    required this.session,
    required this.teamId,
    required this.isGhat,
    required this.people,
  });
  final Session session;
  final int teamId;
  final bool isGhat;
  final List<Json> people;

  @override
  Widget build(BuildContext context) {
    Widget chip(IconData i, String l, VoidCallback f) =>
        ActionChip(avatar: Icon(i, size: 18), label: Text(l), onPressed: f);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        chip(
          Icons.forum_outlined,
          t('Team chat'),
          () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => TeamChatScreen(session: session, teamId: teamId),
            ),
          ),
        ),
        chip(
          Icons.person_add_alt_1_outlined,
          isGhat ? t('Add ghat head') : t('Add volunteer'),
          () => _addPerson(context),
        ),
        chip(Icons.event_outlined, t('Meeting'), () => _meeting(context)),
        if (people.isNotEmpty)
          chip(Icons.task_alt_outlined, t('Assign task'), () => _task(context)),
      ],
    );
  }

  Future<void> _sheet(
    BuildContext context,
    String title,
    List<Widget> fields,
    Future<void> Function() submit,
  ) async {
    String? error;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 12),
              if (error != null) ...[
                ErrorBanner(error!),
                const SizedBox(height: 10),
              ],
              ...fields,
              const SizedBox(height: 14),
              FilledButton(
                onPressed: () async {
                  try {
                    await submit();
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context)
                          .showSnackBar(SnackBar(content: Text(t('Done.'))));
                    }
                  } on ApiException catch (e) {
                    set(() => error = e.message);
                  }
                },
                child: Text(t('Save')),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _addPerson(BuildContext context) {
    final name = TextEditingController();
    final mobile = TextEditingController();
    var role = isGhat ? 'ghat_saha_pramukh' : 'volunteer';
    final roles = isGhat
        ? {
            'ghat_pramukh': t('Ghat Pramukh'),
            'ghat_saha_pramukh': t('Ghat Saha Pramukh'),
            'ghat_palak': t('Ghat Palak'),
          }
        : {
            'volunteer': t('Volunteer'),
            'pramukh': t('Pramukh'),
            'saha_pramukh': t('Saha Pramukh'),
          };
    final idq = TextEditingController();
    Json? found;
    String? findError;
    return _sheet(
      context,
      isGhat ? t('Add a ghat head') : t('Add to this department'),
      [
        StatefulBuilder(
          builder: (c, set) {
            Future<void> find() async {
              final q = idq.text.trim();
              if (q.length < 4) return;
              try {
                final r = await session.api.get(
                  '/team-members/lookup?q=${Uri.encodeQueryComponent(q)}',
                ) as Json;
                found = r;
                name.text = r['name'] as String? ?? '';
                mobile.text = (r['mobile'] as String? ?? '').replaceFirst(
                  '+91',
                  '',
                );
                set(() => findError = null);
              } on ApiException catch (e) {
                found = null;
                set(() => findError = e.message);
              }
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: idq,
                  textCapitalization: TextCapitalization.characters,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => find(),
                  onChanged: (_) {
                    if (found != null) set(() => found = null);
                  },
                  decoration: InputDecoration(
                    labelText: t('Member ID or mobile'),
                    hintText: 'ABVP-TG-000123',
                    helperText: found == null
                        ? t('Fills the name and phone for you')
                        : null,
                    errorText: findError,
                    suffixIcon: IconButton(
                      tooltip: t('Find'),
                      icon: const Icon(Icons.search_rounded),
                      onPressed: find,
                    ),
                  ),
                ),
                if (found != null)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.ok.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.verified_rounded,
                          color: AppColors.ok,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            [
                              found!['name'],
                              found!['member_id'],
                              found!['area'],
                            ].whereType<String>().join(' · '),
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 10),
        TextField(
          controller: name,
          decoration: InputDecoration(labelText: t('Name')),
          textCapitalization: TextCapitalization.words,
        ),
        const SizedBox(height: 10),
        TextField(
          controller: mobile,
          decoration: InputDecoration(
            labelText: t('Mobile number'),
            prefixText: '+91  ',
          ),
          keyboardType: TextInputType.phone,
        ),
        const SizedBox(height: 10),
        StatefulBuilder(
          builder: (c, set) => DropdownButtonFormField<String>(
            initialValue: role,
            decoration: InputDecoration(labelText: t('Role')),
            items: [
              for (final e in roles.entries)
                DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: (v) => set(() => role = v ?? role),
          ),
        ),
      ],
      () => session.api.post('/teams/$teamId/members', {
        if (found != null)
          'member_id': (found!['member_id'] ?? found!['mobile']) as String,
        'name': name.text.trim(),
        'mobile': mobile.text.trim().isEmpty ? null : mobile.text.trim(),
        'role': role,
      }),
    );
  }

  Future<void> _meeting(BuildContext context) {
    final title = TextEditingController(
      text: isGhat ? t('Ghat baithak') : t('Team baithak'),
    );
    final link = TextEditingController();
    final venue = TextEditingController();
    var when = DateTime.now().add(const Duration(hours: 2));
    return _sheet(
      context,
      t('Schedule a meeting'),
      [
        TextField(
          controller: title,
          decoration: InputDecoration(labelText: t('Title')),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: link,
          decoration: InputDecoration(
            labelText: t('Online link (Google Meet, Zoom…)'),
            hintText: 'https://',
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: venue,
          decoration: InputDecoration(labelText: t('Or a place')),
        ),
        const SizedBox(height: 10),
        StatefulBuilder(
          builder: (c, set) => OutlinedButton.icon(
            icon: const Icon(Icons.schedule),
            label: Text(DateFormat('EEE d MMM, h:mm a').format(when)),
            onPressed: () async {
              final d = await showDatePicker(
                context: c,
                initialDate: when,
                firstDate: DateTime.now(),
                lastDate: DateTime.now().add(const Duration(days: 365)),
              );
              if (d == null || !c.mounted) return;
              final t = await showTimePicker(
                context: c,
                initialTime: TimeOfDay.fromDateTime(when),
              );
              if (t == null) return;
              set(
                () => when = DateTime(d.year, d.month, d.day, t.hour, t.minute),
              );
            },
          ),
        ),
      ],
      () {
        final hasLink = link.text.trim().isNotEmpty;
        final hasVenue = venue.text.trim().isNotEmpty;
        return session.api.post('/teams/$teamId/meetings', {
          'title': title.text.trim(),
          'mode': hasLink && hasVenue
              ? 'hybrid'
              : hasLink
              ? 'online'
              : 'in_person',
          if (hasLink) 'link': link.text.trim(),
          if (hasVenue) 'venue': venue.text.trim(),
          'starts_at': when.toIso8601String(),
          'ends_at': when.add(const Duration(hours: 1)).toIso8601String(),
        });
      },
    );
  }

  Future<void> _task(BuildContext context) {
    final title = TextEditingController();
    final where = TextEditingController();
    int? member = people.isEmpty ? null : people.first['id'] as int;
    final start = DateTime.now().add(const Duration(hours: 1));
    return _sheet(
      context,
      t('Assign a task'),
      [
        StatefulBuilder(
          builder: (c, set) => DropdownButtonFormField<int>(
            initialValue: member,
            decoration: InputDecoration(labelText: t('To')),
            items: [
              for (final p in people)
                DropdownMenuItem(
                  value: p['id'] as int,
                  child: Text(
                    '${p['name']} · ${t(p['role_label'] as String? ?? '')}',
                  ),
                ),
            ],
            onChanged: (v) => set(() => member = v),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: title,
          decoration: InputDecoration(labelText: t('What to do')),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: where,
          decoration: InputDecoration(labelText: t('Where (optional)')),
        ),
      ],
      () => session.api.post('/teams/$teamId/tasks', {
        'member_id': member,
        'title': title.text.trim(),
        if (where.text.trim().isNotEmpty) 'location': where.text.trim(),
        'starts_at': start.toIso8601String(),
        'ends_at': start.add(const Duration(hours: 4)).toIso8601String(),
      }),
    );
  }
}

/// Search across the whole team: a person, a phone number, a department or a ghat.
class _TeamSearch extends SearchDelegate<void> {
  _TeamSearch({
    required this.session,
    required this.ghats,
    required this.manageable,
  }) : super(searchFieldLabel: t('Name, phone or department – e.g. parking'));
  final Session session;
  final List<Json> ghats;
  final Set<int> manageable;

  @override
  List<Widget> buildActions(BuildContext context) => [
    IconButton(icon: const Icon(Icons.clear), onPressed: () => query = ''),
  ];

  @override
  Widget buildLeading(BuildContext context) => IconButton(
    icon: const Icon(Icons.arrow_back),
    onPressed: () => close(context, null),
  );

  @override
  Widget buildResults(BuildContext context) => buildSuggestions(context);

  @override
  Widget buildSuggestions(BuildContext context) {
    final q = query.trim().toLowerCase();
    final rows = <Widget>[];
    for (final g in ghats) {
      final gHit = q.isEmpty || (g['name'] as String).toLowerCase().contains(q);
      final heads = (g['heads'] as List).cast<Json>();
      final people = <Json>[
        for (final h in heads) {...h, 'where': '${g['name']} ghat'},
        for (final d in (g['departments'] as List).cast<Json>())
          for (final p in (d['people'] as List).cast<Json>())
            {...p, 'where': '${d['name']} · ${g['name']}', 'dept': d['name']},
      ];
      final hits = people
          .where(
            (p) =>
                gHit ||
                (p['name'] as String).toLowerCase().contains(q) ||
                ((p['mobile'] as String?) ?? '').contains(q) ||
                ((p['dept'] as String?) ?? '').toLowerCase().contains(q),
          )
          .toList();
      if (!gHit && hits.isEmpty) continue;
      rows.add(
        ListTile(
          leading: CircleAvatar(
            backgroundColor: _hex(g['color'] as String?),
            child: const Icon(Icons.groups_rounded, color: Colors.white),
          ),
          title: Text(
            g['name'] as String,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          subtitle: Text('${(g['counts'] as Json)['departments']} departments'),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) =>
                  GhatScreen(session: session, ghat: g, manageable: manageable),
            ),
          ),
        ),
      );
      if (q.isNotEmpty) {
        for (final p in hits.take(12)) {
          rows.add(
            Padding(
              padding: const EdgeInsets.only(left: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PersonTile(p: p, dense: true, session: session),
                  Padding(
                    padding: const EdgeInsets.only(left: 52, bottom: 4),
                    child: Text(
                      p['where'] as String,
                      style: TextStyle(
                        fontSize: AppText.label,
                        color: AppColors.muted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        }
      }
    }
    return rows.isEmpty
        ? EmptyNote(t('No one found.'))
        : ListView(children: rows);
  }
}

/// Volunteers of a department the admin opened it for: who is coming, how, when and where they
/// arrive, with call and WhatsApp – no admin panel needed.
class TeamDelegatesScreen extends StatefulWidget {
  const TeamDelegatesScreen({
    super.key,
    required this.session,
    required this.teamId,
    required this.teamName,
  });
  final Session session;
  final int teamId;
  final String teamName;

  @override
  State<TeamDelegatesScreen> createState() => _TeamDelegatesScreenState();
}

class _TeamDelegatesScreenState extends State<TeamDelegatesScreen> {
  String? _view;
  String _q = '';
  String? _mode;
  String? _point;
  List<Json>? _rows;
  Json _meta = {};
  String? _error;

  static const _modes = {
    'train': '🚆 Train',
    'bus': '🚌 Bus',
    'flight': '✈️ Flight',
    'car': '🚗 Car',
    'own': '🚗 Own vehicle',
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _rows = null);
    final qs = [
      if (_view != null) 'view=$_view',
      if (_mode != null) 'mode=${Uri.encodeQueryComponent(_mode!)}',
      if (_point != null) 'point=${Uri.encodeQueryComponent(_point!)}',
    ].join('&');
    try {
      final r = await widget.session.api.getWithMeta(
        '/conference-teams/${widget.teamId}/delegates?$qs',
      );
      if (!mounted) return;
      setState(() {
        _rows = (r['data'] as List).cast<Json>();
        _meta = Json.from(r['meta'] as Map? ?? {});
        _error = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  DateTime _ist(String iso) =>
      DateTime.parse(iso).toUtc().add(const Duration(hours: 5, minutes: 30));

  @override
  Widget build(BuildContext context) {
    final view = (_meta['view'] as String?) ?? _view ?? 'arrivals';
    final tools = ((_meta['tools'] as List?) ?? []).cast<String>();
    final q = _q.toLowerCase();
    final rows = (_rows ?? [])
        .where(
          (r) =>
              q.isEmpty ||
              '${r['name']} ${r['member_id'] ?? ''} ${r['mobile'] ?? ''} ${r['prant'] ?? ''} ${(r['travel'] as Json?)?['reference'] ?? ''}'
                  .toLowerCase()
                  .contains(q),
        )
        .toList();
    String? lastDay;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          '${view == 'arrivals' ? t('Arrivals') : t('Delegates')} · ${widget.teamName}',
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
          children: [
            if (_error != null) ErrorBanner(_error!),
            if (tools.length > 1)
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: Text(t('Arrivals')),
                    selected: view == 'arrivals',
                    onSelected: (_) {
                      _view = 'arrivals';
                      _load();
                    },
                  ),
                  ChoiceChip(
                    label: Text(t('All delegates')),
                    selected: view == 'delegates',
                    onSelected: (_) {
                      _view = 'delegates';
                      _load();
                    },
                  ),
                ],
              ),
            const SizedBox(height: 8),
            TextField(
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: t('Search name, phone, prant, train number…'),
              ),
              onChanged: (v) => setState(() => _q = v),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final m
                    in ((_meta['modes'] as List?) ?? []).cast<String>())
                  FilterChip(
                    label: Text(_modes[m] ?? m),
                    selected: _mode == m,
                    onSelected: (on) {
                      _mode = on ? m : null;
                      _load();
                    },
                  ),
                for (final p
                    in ((_meta['points'] as List?) ?? []).cast<String>())
                  FilterChip(
                    label: Text(p),
                    selected: _point == p,
                    onSelected: (on) {
                      _point = on ? p : null;
                      _load();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (_rows == null && _error == null) const SkeletonList(rows: 5),
            if (_rows != null && rows.isEmpty)
              Padding(
                padding: const EdgeInsets.all(30),
                child: Center(child: Text(t('No one here yet.'))),
              ),
            for (final r in rows) ...[
              if (view == 'arrivals')
                () {
                  final at = (r['travel'] as Json?)?['arriving_at'] as String?;
                  final d = at == null
                      ? t('Time not given')
                      : DateFormat('EEE, d MMM').format(_ist(at));
                  if (d == lastDay) return const SizedBox.shrink();
                  lastDay = d;
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(2, 14, 0, 6),
                    child: Text(
                      d,
                      style: const TextStyle(
                        fontFamily: 'Anek',
                        fontSize: AppText.title,
                        fontWeight: FontWeight.w800,
                        color: AppColors.saffronDeep,
                      ),
                    ),
                  );
                }(),
              _row(r, view == 'arrivals'),
            ],
          ],
        ),
      ),
    );
  }

  Widget _row(Json r, bool arrivals) {
    final tr = r['travel'] as Json?;
    final at = tr?['arriving_at'] as String?;
    final mobile = r['mobile'] as String?;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Panel(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            if (arrivals)
              SizedBox(
                width: 64,
                child: Text(
                  at == null ? '–' : DateFormat('h:mm a').format(_ist(at)),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${r['name']}${r['arrived'] == true ? '  ✓' : ''}',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  Text(
                    [
                      r['member_id'],
                      r['prant'],
                      r['gender'],
                    ].whereType<String>().join(' · '),
                    style: TextStyle(
                      color: AppColors.muted,
                      fontSize: AppText.label,
                    ),
                  ),
                  if (tr != null)
                    Text(
                      [
                        _modes[tr['mode']] ?? tr['mode'],
                        tr['reference'],
                        tr['arrival_point'],
                        if (tr['needs_pickup'] == true) t('needs pickup'),
                        if (tr['needs_stay'] == true) t('needs stay'),
                      ].whereType<String>().join(' · '),
                      style: const TextStyle(fontSize: AppText.label),
                    ),
                ],
              ),
            ),
            if (mobile != null) ...[
              IconButton(
                tooltip: t('Call'),
                icon: Icon(Icons.call_rounded, color: AppColors.ok),
                onPressed: () => launchUrl(Uri.parse('tel:$mobile')),
              ),
              IconButton(
                tooltip: 'WhatsApp',
                icon: const Icon(Icons.chat_rounded, color: Color(0xFF25D366)),
                onPressed: () => launchUrl(
                  Uri.parse(
                    'https://wa.me/${mobile.replaceAll(RegExp(r'\D'), '')}',
                  ),
                  mode: LaunchMode.externalApplication,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A slow, eased fade from white on the left to a faint role colour on the
/// right, so there is no visible edge in the middle of the card.
const _softFadeStops = [0.0, 0.25, 0.45, 0.62, 0.78, 0.9, 1.0];
List<Color> _softFade(Color c, double max) => [
  for (final f in const [0.0, 0.0, 0.08, 0.25, 0.5, 0.78, 1.0])
    Color.alphaBlend(c.withValues(alpha: max * f), Colors.white),
];

/// Home's shortcut row: five things not already in the bottom menu.
class _QuickActions extends StatelessWidget {
  const _QuickActions({required this.session, this.events = const []});
  final Session session;
  final List<Json> events;

  @override
  Widget build(BuildContext context) {
    void go(Widget w) =>
        Navigator.push(context, MaterialPageRoute(builder: (_) => w));
    // Four small tiles beside the big Events tile; optional ones first.
    final small = <(IconData, String, int, Color, VoidCallback)>[
      (
        Icons.campaign_rounded,
        t('Circulars'),
        0xFFFDEBE0,
        const Color(0xFFC2410C),
        () => go(CircularsScreen(session: session)),
      ),
      // Kwikpic: selfie → your photos. Opens inside the app (not the Kwikpic app).
      if (session.photos != null)
        (
          Icons.photo_library_rounded,
          t('Photos'),
          0xFFEEE9FB,
          const Color(0xFF6A4FD0),
          () => openInAppBrowser('${session.photos!['url']}'),
        ),
      // The Sangathan tree is open to every approved member (help desk is in Settings).
      if (session.me?.sangathan == true)
        (
          Icons.account_tree_rounded,
          t('Sangathan'),
          0xFFE6F2EC,
          const Color(0xFF1F8A55),
          () => go(SangathanScreen(session: session)),
        ),
      (
        Icons.search_rounded,
        t('Search'),
        0xFFE6ECFB,
        const Color(0xFF3B63D6),
        () => go(SearchScreen(session: session)),
      ),
      (
        Icons.qr_code_2_rounded,
        t('My QR'),
        0xFFE6F2EC,
        const Color(0xFF1F8A55),
        () => go(MyQrScreen(session: session)),
      ),
      (
        Icons.slow_motion_video_rounded,
        t('Reels'),
        0xFFFDEBE0,
        const Color(0xFFC2410C),
        () => go(ReelsScreen(session: session)),
      ),
    ].take(4).toList();

    Widget tile((IconData, String, int, Color, VoidCallback) it) => Expanded(
      child: Pressable(
        onTap: it.$5,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.cardLine),
            boxShadow: AppShadow.card,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: AppColors.soft(it.$3),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(it.$1, color: it.$4, size: 22),
              ),
              const Spacer(),
              Text(
                it.$2,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppText.small,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final cover = events
        .map((e) => e['cover_url'] as String?)
        .firstWhere((u) => u != null && u.isNotEmpty, orElse: () => null);
    final big = Pressable(
      onTap: () => go(AllEventsScreen(session: session)),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (cover != null)
              Image.network(
                cover,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const DecoratedBox(
                  decoration: BoxDecoration(gradient: AppColors.heroGradient),
                ),
              )
            else
              DecoratedBox(
                decoration: const BoxDecoration(
                  gradient: AppColors.heroGradient,
                ),
                child: Align(
                  alignment: const Alignment(1.4, -0.1),
                  child: Icon(
                    Icons.event_available_rounded,
                    size: 110,
                    color: Colors.white.withValues(alpha: 0.14),
                  ),
                ),
              ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0x00000000), Color(0xB3000000)],
                  stops: [0.35, 1],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.event_rounded,
                      color: Color(0xFFC2410C),
                      size: 22,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    t('Events'),
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: AppText.body,
                    ),
                  ),
                  Text(
                    events.isEmpty
                        ? t('See all')
                        : t('{n} coming up', {'n': events.length}),
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: AppText.label,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    return SizedBox(
      height: 206,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(flex: 23, child: big),
          const SizedBox(width: 10),
          Expanded(
            flex: 40,
            child: Column(
              children: [
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      tile(small[0]),
                      const SizedBox(width: 10),
                      tile(small[1]),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      tile(small[2]),
                      const SizedBox(width: 10),
                      tile(small[3]),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The top of Home: wordmark and buttons, then a maroon-to-saffron greeting card.
class _BharatHeader extends StatelessWidget {
  const _BharatHeader({required this.session, required this.data});
  final Session session;
  final _HomeData data;

  @override
  Widget build(BuildContext context) {
    void go(Widget w) =>
        Navigator.push(context, MaterialPageRoute(builder: (_) => w));
    final me = session.me;
    final p = me?.profile;
    final name = p?.fullName.isNotEmpty == true
        ? p!.fullName
        : (me?.name ?? '');
    final chips = <(IconData, String)>[
      if (data.isDelegate) (Icons.badge_rounded, t('Delegate')),
      for (final pl in data.places.take(2))
        (
          Icons.volunteer_activism_rounded,
          '${t(pl['role_label'] as String? ?? '')} · ${(pl['team'] as Json)['name']}',
        ),
    ];
    Widget button(IconData icon, String tip, VoidCallback onTap) => Tooltip(
      message: tip,
      child: Pressable(
        onTap: onTap,
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.cardLine),
            boxShadow: AppShadow.card,
          ),
          child: Icon(icon, color: AppColors.inkSoft, size: 24),
        ),
      ),
    );
    final top = MediaQuery.paddingOf(context).top;
    Widget line(IconData icon, String text, {int lines = 1}) => Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 15, color: Colors.white70),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              maxLines: lines,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: AppText.label,
                fontWeight: FontWeight.w700,
                height: 1.25,
              ),
            ),
          ),
        ],
      ),
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: darkStatusBar,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, top + 8, 16, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                // A saffron diamond, like the + in the bottom menu.
                Transform.rotate(
                  angle: 0.7854,
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      gradient: const LinearGradient(
                        colors: [Color(0xFFF59A2E), Color(0xFFD4500A)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                    ),
                    child: Transform.rotate(
                      angle: -0.7854,
                      child: const Icon(
                        Icons.local_fire_department_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text.rich(
                      TextSpan(
                        children: [
                          const TextSpan(text: 'ABVP '),
                          TextSpan(
                            text: 'Connect',
                            style: TextStyle(color: AppColors.saffronInk),
                          ),
                        ],
                      ),
                      maxLines: 1,
                      style: TextStyle(
                        fontFamily: 'Anek',
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                ),
                button(
                  Icons.search_rounded,
                  t('Search'),
                  () => go(SearchScreen(session: session)),
                ),
                const SizedBox(width: 8),
                // Messages: hidden when chat is switched off in admin.
                ChatIconButton(session: session),
                const SizedBox(width: 8),
                button(
                  Icons.notifications_none_rounded,
                  t('Notifications'),
                  () => go(NotificationsScreen(session: session)),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                gradient: AppColors.heroGradient,
                borderRadius: BorderRadius.circular(24),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x408C1C2C),
                    blurRadius: 22,
                    offset: Offset(0, 10),
                    spreadRadius: -6,
                  ),
                ],
              ),
              child: Stack(
                children: [
                  // Rangoli-like rings in the corner.
                  Positioned(
                    right: -60,
                    top: -60,
                    child: Container(
                      width: 200,
                      height: 200,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.08),
                          width: 18,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    right: -20,
                    top: -20,
                    child: Container(
                      width: 120,
                      height: 120,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.06),
                          width: 10,
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            GestureDetector(
                              onTap: () =>
                                  go(EditProfileScreen(session: session)),
                              child: Container(
                                padding: const EdgeInsets.all(2),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Colors.white.withValues(alpha: 0.9),
                                ),
                                child: Initials(
                                  name,
                                  photoUrl: p?.photoUrl,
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
                                      Text(
                                        '${t('Namaste')} ',
                                        style: const TextStyle(
                                          color: Colors.white70,
                                          fontSize: AppText.small,
                                        ),
                                      ),
                                      const _Wave(),
                                    ],
                                  ),
                                  Text(
                                    name.isEmpty ? t('Welcome') : name,
                                    style: TextStyle(
                                      fontFamily: 'Anek',
                                      color: Colors.white,
                                      fontSize: name.length > 24 ? 19 : 23,
                                      fontWeight: FontWeight.w800,
                                      height: 1.1,
                                    ),
                                  ),
                                  if ((p?.memberId ?? '').isNotEmpty)
                                    line(Icons.badge_outlined, p!.memberId!),
                                  if ((p?.orgUnitLabel ?? '').isNotEmpty)
                                    line(
                                      Icons.place_outlined,
                                      p!.orgUnitLabel!,
                                      lines: 2,
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Pressable(
                              onTap: () => go(MyQrScreen(session: session)),
                              child: Container(
                                width: 68,
                                height: 76,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const Icon(
                                      Icons.qr_code_2_rounded,
                                      size: 32,
                                      color: AppColors.maroon,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      t('My QR'),
                                      style: const TextStyle(
                                        color: AppColors.maroon,
                                        fontWeight: FontWeight.w800,
                                        fontSize: AppText.label,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (chips.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final (icon, label) in chips)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.18),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(icon, size: 15, color: Colors.white),
                                      const SizedBox(width: 5),
                                      Text(
                                        label,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w700,
                                          fontSize: AppText.label,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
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

/// The newest circular as one strip: tag, title, arrow.
class _CircularTicker extends StatelessWidget {
  const _CircularTicker({required this.session, required this.c});
  final Session session;
  final Json c;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: () => Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CircularScreen(session: session, id: c['id'] as int),
      ),
    ),
    child: Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.cardLine),
        boxShadow: AppShadow.card,
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 4, color: AppColors.maroon),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 11, 8, 11),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.maroonSoft,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.campaign_rounded,
                            size: 15,
                            color: AppColors.maroonInk,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            t('Circular').toUpperCase(),
                            style: TextStyle(
                              fontSize: AppText.xs,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                              color: AppColors.maroonInk,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        (c['title'] as String?) ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: AppText.small,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, color: AppColors.muted),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// A section heading with an icon, like "📣 Official circular   View all".
class _HomeTitle extends StatelessWidget {
  const _HomeTitle(this.icon, this.title, {this.onAll});
  final IconData icon;
  final String title;
  final VoidCallback? onAll;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, color: AppColors.maroonInk, size: 22),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          title,
          style: TextStyle(
            fontFamily: 'Anek',
            fontSize: AppText.section,
            fontWeight: FontWeight.w800,
            color: AppColors.ink,
          ),
        ),
      ),
      if (onAll != null)
        TextButton(onPressed: onAll, child: Text(t('View all'))),
    ],
  );
}

/// The newest circular, pinned like an official announcement.
class _OfficialNotice extends StatelessWidget {
  const _OfficialNotice({required this.session, required this.c});
  final Session session;
  final Json c;

  @override
  Widget build(BuildContext context) {
    void go(Widget w) =>
        Navigator.push(context, MaterialPageRoute(builder: (_) => w));
    final when = c['published_at'] as String?;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _HomeTitle(
          Icons.campaign_rounded,
          t('Official circular'),
          onAll: () => go(CircularsScreen(session: session)),
        ),
        const SizedBox(height: 6),
        Pressable(
          onTap: () => go(CircularScreen(session: session, id: c['id'] as int)),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.cardLine),
              boxShadow: AppShadow.card,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 46,
                  height: 46,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.soft(0xFFFFF1E6),
                  ),
                  child: const ClipOval(child: BrandLogo()),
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
                              (c['from'] as String?) ?? 'ABVP',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: AppColors.ink,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.verified_rounded,
                            size: 16,
                            color: Color(0xFF2557C7),
                          ),
                        ],
                      ),
                      if (when != null)
                        Text(
                          day(when),
                          style: TextStyle(
                            fontSize: AppText.label,
                            color: AppColors.muted,
                          ),
                        ),
                      const SizedBox(height: 4),
                      Text(
                        (c['title'] as String?) ?? '',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: AppText.small,
                          height: 1.3,
                          color: AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Text(
                            t('Read'),
                            style: const TextStyle(
                              color: AppColors.saffronDeep,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.arrow_forward_rounded,
                            size: 16,
                            color: AppColors.saffronDeep,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.push_pin_rounded,
                  color: AppColors.saffronDeep,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The first photo of each community post that has one.
List<String> _highlights(List<Json> posts) => [
  for (final p in posts)
    if (((p['thumb_urls'] ?? p['photo_urls']) as List? ?? []).isNotEmpty)
      ((p['thumb_urls'] ?? p['photo_urls']) as List).first as String,
].take(8).toList();

/// Community photos in a row, like the top of a gallery.
class _Highlights extends StatelessWidget {
  const _Highlights({required this.photos, this.onOpen});
  final List<String> photos;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _HomeTitle(
          Icons.photo_library_rounded,
          t('Community highlights'),
          onAll: onOpen,
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 104,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.zero,
            itemCount: photos.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, i) => Pressable(
              onTap: onOpen,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Image.network(
                  photos[i],
                  width: 104,
                  height: 104,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) =>
                      Container(width: 104, color: AppColors.saffronSoft),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Upcoming events as a timeline: a maroon date block, name, place and time, picture.
class _UpcomingEvents extends StatelessWidget {
  const _UpcomingEvents({required this.session, required this.events});
  final Session session;
  final List<Json> events;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _HomeTitle(
          Icons.event_note_rounded,
          t('Upcoming events'),
          onAll: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => AllEventsScreen(session: session),
            ),
          ),
        ),
        const SizedBox(height: 6),
        for (final e in events.take(3)) _row(context, e),
      ],
    );
  }

  Widget _row(BuildContext context, Json e) {
    final at = e['starts_at'] as String?;
    final cover = e['cover_url'] as String?;
    final open = e['registration_open'] == true && e['my_registration'] == null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Pressable(
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => EventScreen(session: session, id: e['id'] as int),
          ),
        ),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.cardLine),
            boxShadow: AppShadow.card,
          ),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 58,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  gradient: const LinearGradient(
                    colors: [AppColors.maroon, Color(0xFFC2410C)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: at == null
                    ? const Icon(Icons.event_rounded, color: Colors.white)
                    : Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            _ist(at, 'd'),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 21,
                              fontWeight: FontWeight.w800,
                              height: 1,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _ist(at, 'MMM').toUpperCase(),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ],
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (e['title'] as String?) ?? '',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: AppText.small,
                        height: 1.25,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Icon(
                          Icons.place_outlined,
                          size: 14,
                          color: AppColors.muted,
                        ),
                        const SizedBox(width: 3),
                        Expanded(
                          child: Text(
                            [
                              if ((e['venue'] as String?)?.isNotEmpty ?? false)
                                e['venue'] as String,
                              if (at != null) _ist(at, 'h:mm a'),
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: AppText.label,
                              color: AppColors.muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (open) ...[
                      const SizedBox(height: 5),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.saffronSoft,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          t('Register'),
                          style: TextStyle(
                            color: AppColors.saffronInk,
                            fontWeight: FontWeight.w800,
                            fontSize: AppText.label,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (cover != null) ...[
                const SizedBox(width: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.network(
                    cover,
                    width: 66,
                    height: 58,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const SizedBox(
                      width: 66,
                      height: 58,
                      child: _EventArt(),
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

class _EventArt extends StatelessWidget {
  const _EventArt();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        colors: [Color(0xFFFFB067), Color(0xFFE8590C)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
    ),
    child: Align(
      alignment: const Alignment(0.85, 0.2),
      child: Icon(
        Icons.event_available_rounded,
        size: 64,
        color: Colors.white.withValues(alpha: 0.3),
      ),
    ),
  );
}

/// The newest Chhatra Shakti article as a big card, and the next ones as rows.
class _MagazineCard extends StatelessWidget {
  const _MagazineCard({required this.articles});
  final List<Json> articles;

  @override
  Widget build(BuildContext context) {
    void open(Json a) => Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ArticleScreen(article: a)),
    );
    final top = articles.first;
    final cover = ((top['photo_urls'] as List?) ?? []).cast<String>();
    String date(Json a) {
      final s = a['starts_at'] as String?;
      return s == null ? '' : _ist(s, 'd MMM yyyy');
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _HomeTitle(Icons.auto_stories_rounded, t('Chhatra Shakti')),
        const SizedBox(height: 10),
        Pressable(
          onTap: () => open(top),
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: AppColors.soft(0xFFFFFBF3),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (cover.isNotEmpty)
                  AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Image.network(
                      cover.first,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF9E1B32),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              t('Latest').toUpperCase(),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: AppText.xs,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.6,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            date(top),
                            style: TextStyle(
                              fontSize: AppText.label,
                              color: AppColors.muted,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        (top['title'] as String?) ?? '',
                        style: TextStyle(
                          fontSize: AppText.title,
                          height: 1.25,
                          fontWeight: FontWeight.w900,
                          color: AppColors.ink,
                        ),
                      ),
                      if ((top['subtitle'] as String?)?.trim().isNotEmpty ??
                          false) ...[
                        const SizedBox(height: 4),
                        Text(
                          top['subtitle'] as String,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: AppText.small,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Text(
                            t('Read article'),
                            style: const TextStyle(
                              color: Color(0xFF9E1B32),
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.arrow_forward_rounded,
                            size: 18,
                            color: Color(0xFF9E1B32),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        for (final a in articles.skip(1))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Pressable(
              onTap: () => open(a),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.cardLine),
                  boxShadow: AppShadow.card,
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.auto_stories_rounded,
                      color: Color(0xFFE8505B),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            (a['title'] as String?) ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: AppColors.ink,
                            ),
                          ),
                          Text(
                            date(a),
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
            ),
          ),
      ],
    );
  }
}

/// Home's feed: full posts you can like, comment on and share right here.
class _HomeFeed extends StatelessWidget {
  const _HomeFeed({required this.session, required this.posts, this.onOpen});
  final Session session;
  final List<Json> posts;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _HomeTitle(
          Icons.dynamic_feed_rounded,
          t('From the community'),
          onAll: onOpen,
        ),
        for (final p in posts)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: PostCard(key: ValueKey(p['id']), session: session, post: p),
          ),
        if (onOpen != null) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: onOpen,
            icon: const Icon(Icons.dynamic_feed_rounded),
            label: Text(t('See more in Community')),
          ),
        ],
      ],
    );
  }
}

/// One team chat row: team colour, name and the last message.
Widget _chatTile(
  BuildContext context,
  Session session,
  Json c,
  Future<void> Function() onChanged,
) {
  final text = Theme.of(context).textTheme;
  return Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Panel(
      padding: const EdgeInsets.all(14),
      onTap: () async {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) =>
                TeamChatScreen(session: session, teamId: c['team_id'] as int),
          ),
        );
        onChanged();
      },
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: _hex(c['color'] as String?)
                .withValues(alpha: 0.15),
            child: Icon(
              Icons.forum_rounded,
              color: _hex(c['color'] as String?),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${c['name']}${c['kind'] == 'ghat' ? ' ghat' : ''}',
                  style: text.titleSmall,
                ),
                Text(
                  c['last'] == null
                      ? t('No messages yet')
                      : '${(c['last'] as Json)['by']}: ${(c['last'] as Json)['body']}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.bodySmall?.copyWith(color: AppColors.muted),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded),
        ],
      ),
    ),
  );
}

/// All my conference team chats, opened from the message icon on Home and Volunteer.
