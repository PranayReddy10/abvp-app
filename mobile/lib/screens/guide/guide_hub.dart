import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../journey_screen.dart';
import '../../api/api_client.dart';
import '../../l10n.dart';
import '../../state/session.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../../widgets/format.dart';
import '../../widgets/kit.dart';
import '../../widgets/motion.dart';
import 'guide_sections.dart';
import '../conference/delegate_form.dart' show DelegateFormScreen;
import 'return_travel.dart' show ReturnTravelScreen;
import 'support_screen.dart';
import '../../analytics.dart';
import 'guide_widgets.dart';

/// "26 Dec · Starts in 45 days" or "Day 2 · Live now".
(String, bool) guideWhen(Json event) {
  final s = DateTime.parse(event['starts_at'] as String).toLocal();
  final e = DateTime.parse(event['ends_at'] as String).toLocal();
  final now = DateTime.now();
  if (now.isAfter(s) && now.isBefore(e)) {
    final day =
        DateTime(
          now.year,
          now.month,
          now.day,
        ).difference(DateTime(s.year, s.month, s.day)).inDays +
        1;
    return (tr('guide.live', {'n': day}), true);
  }
  final days = DateTime(
    s.year,
    s.month,
    s.day,
  ).difference(DateTime(now.year, now.month, now.day)).inDays;
  final date = '${s.day} ${monthShort(s)}';
  return (
    days <= 0
        ? '$date · ${tr('guide.today')}'
        : days == 1
        ? '$date · ${tr('guide.tomorrow')}'
        : '$date · ${tr('guide.inDays', {'n': days})}',
    false,
  );
}

/// The conference guide: every service a delegate needs, with whom to call.
class GuideHub extends StatefulWidget {
  const GuideHub({
    super.key,
    required this.session,
    required this.eventId,
    this.landing = false,
  });
  final Session session;
  final int eventId;

  /// Opened by itself when the app starts near the event: shows t("Continue to app").
  final bool landing;

  @override
  State<GuideHub> createState() => _GuideHubState();
}

class _GuideHubState extends State<GuideHub> with TrackScreen {
  @override
  String get screenName => 'Guide';

  Json? _hub;
  String? _error;

  /// GET /events/{id}/delegate for a signed-in member: whether the form is in, and whether it is open.
  Json? _delegate;
  bool get _registered => _delegate?['registration'] != null;

  /// Which forms admin switched on. With the delegate form off, the whole guide is open.
  bool get _delegateFormOn => (_hub?['forms'] as Json?)?['delegate'] == true;
  bool get _returnFormOn => (_hub?['forms'] as Json?)?['return'] == true;

  Future<void> _openReturnForm() async {
    if (widget.session.me == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(t('Sign in to fill the return travel form.'))),
      );
      return;
    }
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ReturnTravelScreen(
          session: widget.session,
          eventId: widget.eventId,
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final h = await widget.session.api.get(
        '/events/${widget.eventId}/guide',
      ) as Json;
      Json? d;
      final formOn = (h['forms'] as Json?)?['delegate'] == true;
      if (widget.session.me != null && formOn) {
        try {
          d = await widget.session.api.get(
            '/events/${widget.eventId}/delegate',
          ) as Json?;
        } on ApiException {
          d = null;
        }
      }
      if (mounted) {
        setState(() {
          _hub = h;
          _delegate = d;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  /// Open my delegate form to change it, from inside the guide.
  Future<void> _editDelegateForm() async {
    try {
      final d = await widget.session.api.get(
        '/events/${widget.eventId}/delegate',
      ) as Json;
      if (!mounted) return;
      final saved = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => DelegateFormScreen(
            session: widget.session,
            eventId: widget.eventId,
            data: d,
          ),
        ),
      );
      if (saved == true && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(t('Your delegate form is saved.'))),
        );
      }
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  /// Accommodation and Transport are for delegates: a signed-in member who has not filled the
  /// delegate form fills it here first. Every other section is open to everyone.
  Future<bool> _formFirst() async {
    if (!_delegateFormOn || widget.session.me == null || _registered) {
      return true;
    }
    final d = _delegate;
    if (d == null || d['open'] != true) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(
            Icons.event_busy_rounded,
            size: 36,
            color: AppColors.saffron,
          ),
          title: Text(t('Delegate registration is not open yet')),
          content: Text(
            t(
              'Accommodation and transport are for registered delegates. The form opens here as soon as registration starts.',
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(t('OK')),
            ),
          ],
        ),
      );
      return false;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          t('Fill the delegate form to see your accommodation and transport.'),
        ),
      ),
    );
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => DelegateFormScreen(
          session: widget.session,
          eventId: widget.eventId,
          data: d,
        ),
      ),
    );
    if (saved != true || !mounted) return false;
    await _load();
    return _registered;
  }

  Future<void> _openSection(Json s) async {
    if (const {'stay', 'arrival'}.contains(s['kind']) && !await _formFirst()) {
      return;
    }
    if (!mounted) return;
    final hub = _hub!;
    if (s['kind'] == 'support' && hub['signed_in'] != true) {
      // No account: the help desk still takes the ticket with name and mobile.
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => GuestHelpScreen(
            session: widget.session,
            eventId: widget.eventId,
            eventTitle: hub['event']['title'] as String,
            helpline: hub['event']['helpline'] as String?,
          ),
        ),
      );
      return;
    }
    if (s['kind'] == 'support') {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => SupportScreen(
            session: widget.session,
            eventId: widget.eventId,
            eventTitle: hub['event']['title'] as String,
            helpline: hub['event']['helpline'] as String?,
          ),
        ),
      );
      return;
    }
    Navigator.push(
      context,
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 520),
        reverseTransitionDuration: const Duration(milliseconds: 380),
        pageBuilder: (_, _, _) => GuideSectionScreen(
          session: widget.session,
          event: hub['event'] as Json,
          kind: s['kind'] as String,
          title: s['title'] as String,
          hindi: s['hindi'] as String,
          myRegion: hub['my_region'] as String?,
        ),
        transitionsBuilder: (_, a, _, child) => FadeTransition(
          opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
          child: child,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hub = _hub;
    return Scaffold(
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: widget.landing && hub != null
          ? PopIn(
              index: 12,
              child: Pressable(
                onTap: () => Navigator.pop(context),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(22, 14, 16, 14),
                  decoration: BoxDecoration(
                    color: AppColors.ink,
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x55171A2E),
                        blurRadius: 24,
                        offset: Offset(0, 10),
                        spreadRadius: -6,
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        tr('guide.continue'),
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: AppText.body,
                        ),
                      ),
                      SizedBox(width: 10),
                      Icon(Icons.arrow_forward_rounded, color: Colors.white),
                    ],
                  ),
                ),
              ),
            )
          : null,
      body: _error != null
          ? SafeArea(
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: CircleIconButton(
                      icon: Icons.arrow_back,
                      onTap: () => Navigator.pop(context),
                    ),
                  ),
                  const SizedBox(height: 16),
                  ErrorBanner(_error!),
                ],
              ),
            )
          : hub == null
          ? const SafeArea(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: SkeletonList(rows: 6),
              ),
            )
          : RefreshIndicator(onRefresh: _load, child: _content(hub)),
    );
  }

  Widget _content(Json hub) {
    final event = hub['event'] as Json;
    final top = MediaQuery.paddingOf(context).top;
    final (whenText, live) = guideWhen(event);
    final sections = [
      ...(hub['sections'] as List).cast<Json>(),
      {
        'kind': 'support',
        'title': tr('kind.support'),
        'hindi': 'सहायता',
        'count': hub['open_tickets'] ?? 0,
      },
    ];
    final myStays = (hub['my_stays'] as List).cast<Json>();
    final helpline = event['helpline'] as String?;

    final tiles = sections.where((x) => x['kind'] != 'support').toList();
    final support = sections.firstWhere((x) => x['kind'] == 'support');

    return CustomScrollView(
      slivers: [
        // Header and the "my stay" card in one box so the card can overlap the header.
        SliverToBoxAdapter(
          child: Column(
            children: [
              AnnotatedRegion<SystemUiOverlayStyle>(
                value: lightStatusBar,
                child: Container(
                  height: 330 + top,
                  decoration: const BoxDecoration(
                    color: AppColors.saffronDeep,
                    borderRadius: BorderRadius.vertical(
                      bottom: Radius.circular(36),
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    children: [
                      // Telangana picture, darker at the bottom so the title reads.
                      Positioned.fill(
                        child: Image.asset(
                          'assets/guide/hub.webp',
                          fit: BoxFit.cover,
                          alignment: Alignment.topCenter,
                        ),
                      ),
                      const Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Color(0x33000000),
                                Color(0x00000000),
                                Color(0xCC000000),
                              ],
                              stops: [0, 0.3, 1],
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 16,
                        right: 16,
                        top: top + 10,
                        child: Row(
                          children: [
                            if (!widget.landing)
                              CircleIconButton(
                                icon: Icons.arrow_back,
                                tooltip: t('Back'),
                                onTap: () => Navigator.pop(context),
                              )
                            else
                              Pressable(
                                onTap: () => Navigator.pop(context),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.18),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    tr('guide.skip'),
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            const Spacer(),
                            LanguageButton(
                              light: true,
                              save: (c) =>
                                  widget.session.api.writeCache('lang', c),
                            ),
                            const SizedBox(width: 8),
                            if (helpline != null)
                              Tooltip(
                                message: '${tr('guide.helpline')} $helpline',
                                child: Pressable(
                                  onTap: () => _openSection(support),
                                  child: Container(
                                    padding: const EdgeInsets.fromLTRB(
                                      12,
                                      10,
                                      16,
                                      10,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.headset_mic_rounded,
                                          size: 18,
                                          color: AppColors.saffronInk,
                                        ),
                                        SizedBox(width: 6),
                                        Text(
                                          tr('guide.helpline'),
                                          style: TextStyle(
                                            fontWeight: FontWeight.w800,
                                            color: AppColors.ink,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Positioned(
                        left: 22,
                        right: 22,
                        bottom: 64,
                        child: FadeSlideIn(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                padding: const EdgeInsets.fromLTRB(6, 5, 12, 5),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (live)
                                      const PulseDot(
                                        color: Color(0xFF4ADE80),
                                        size: 8,
                                      )
                                    else
                                      const SizedBox(width: 6),
                                    Text(
                                      whenText,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w700,
                                        fontSize: AppText.small,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                appLang.value == 'hi'
                                    ? tr('guide.title')
                                    : '${tr('guide.title')} · अधिवेशन मार्गदर्शिका',
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: AppText.small,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                event['title'] as String,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: 'Anek',
                                  color: Colors.white,
                                  fontSize: AppText.page,
                                  fontWeight: FontWeight.w800,
                                  height: 1.05,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  const Icon(
                                    Icons.place_rounded,
                                    color: Colors.white70,
                                    size: 16,
                                  ),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Text(
                                      event['venue'] as String,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white70,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Transform.translate(
                offset: const Offset(0, -40),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: FadeSlideIn(
                    index: 2,
                    child: _MyStay(
                      room: hub['my_room'] is Map
                          ? (hub['my_room'] as Map).cast<String, dynamic>()
                          : null,
                      stays: myStays,
                      region: hub['my_region'] as String?,
                      onFind: () => _openSection(
                        sections.firstWhere(
                          (x) => x['kind'] == 'stay',
                          orElse: () => sections.first,
                        ),
                      ),
                      onOpen: (stay) async {
                        if (!await _formFirst() || !mounted) return;
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => GuideItemScreen(
                              session: widget.session,
                              event: event,
                              item: stay,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
              if (_returnFormOn)
                Transform.translate(
                  offset: const Offset(0, -28),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                    child: Material(
                      color: const Color(0xFFE8F2FF),
                      borderRadius: BorderRadius.circular(18),
                      child: ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                        leading: const CircleAvatar(
                          backgroundColor: Color(0xFF1F7AE0),
                          foregroundColor: Colors.white,
                          child: Icon(Icons.directions_bus_rounded),
                        ),
                        title: Text(
                          t('Fill the return travel form'),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        subtitle: Text(
                          t('When you leave, how, and if you need a drop'),
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: _openReturnForm,
                      ),
                    ),
                  ),
                ),
              if (widget.session.me != null && widget.session.journeyOn)
                Transform.translate(
                  offset: const Offset(0, -28),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                    child: Material(
                      color: const Color(0xFFFFF4E0),
                      borderRadius: BorderRadius.circular(18),
                      child: ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                        leading: const CircleAvatar(
                          backgroundColor: AppColors.warn,
                          foregroundColor: Colors.white,
                          child: Icon(Icons.auto_awesome_rounded),
                        ),
                        title: Text(
                          t('My ABVP journey'),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        subtitle: Text(
                          widget.session.me?.profile?.json['journey_summary']
                                  as String? ??
                              t(
                                'Years in ABVP, responsibilities, what you do now',
                              ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  JourneyScreen(session: widget.session),
                            ),
                          );
                          if (mounted) setState(() {});
                        },
                      ),
                    ),
                  ),
                ),
              if (widget.session.me != null && _registered)
                Transform.translate(
                  offset: const Offset(0, -28),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        onPressed: _editDelegateForm,
                        icon: const Icon(Icons.edit_note_rounded),
                        label: Text(t('Edit my delegate form')),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
          sliver: SliverToBoxAdapter(
            child: Transform.translate(
              offset: const Offset(0, -24),
              child: SectionTitle(tr('guide.everything')),
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
          sliver: SliverGrid.builder(
            itemCount: tiles.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 0.80,
            ),
            itemBuilder: (_, i) => Transform.translate(
              offset: const Offset(0, -16),
              child: PopIn(
                index: i + 2,
                child: _Tile(
                  section: tiles[i],
                  onTap: () => _openSection(tiles[i]),
                ),
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, widget.landing ? 120 : 40),
          sliver: SliverToBoxAdapter(
            child: PopIn(
              index: 11,
              child: _SupportCard(
                open: support['count'] as int? ?? 0,
                onTap: () => _openSection(support),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SupportCard extends StatelessWidget {
  const _SupportCard({required this.open, required this.onTap});
  final int open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = kindOf('support');
    return Pressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          gradient: k.gradient,
          borderRadius: BorderRadius.circular(26),
          boxShadow: [
            BoxShadow(
              color: k.b.withValues(alpha: 0.35),
              blurRadius: 24,
              offset: const Offset(0, 12),
              spreadRadius: -10,
            ),
          ],
        ),
        child: Row(
          children: [
            Hero(
              tag: 'guide-support',
              child: Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Icon(k.icon, color: Colors.white, size: 28),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    appLang.value == 'hi'
                        ? 'सहायता'
                        : 'सहायता · ${tr('kind.support')}',
                    style: const TextStyle(
                      fontFamily: 'Anek',
                      color: Colors.white,
                      fontSize: AppText.title,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    open > 0
                        ? tr('support.cardOpen', {'n': open})
                        : tr('support.cardNone'),
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: AppText.small,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: Colors.white),
          ],
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.section, required this.onTap});
  final Json section;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final kind = section['kind'] as String;
    final k = kindOf(kind);
    final count = section['count'] as int? ?? 0;
    return Semantics(
      button: true,
      label: '${section['title']}, ${section['hindi']}',
      child: Pressable(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
          decoration: BoxDecoration(
            color: kind == 'emergency'
                ? const Color(0xFFFFF1F1)
                : AppColors.surface,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Hero(
                    tag: 'guide-$kind',
                    child: Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        gradient: k.gradient,
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: k.b.withValues(alpha: 0.35),
                            blurRadius: 14,
                            offset: const Offset(0, 6),
                            spreadRadius: -4,
                          ),
                        ],
                      ),
                      child: Icon(k.icon, color: Colors.white, size: 24),
                    ),
                  ),
                  const Spacer(),
                  if (count > 0)
                    CountUp(
                      count,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: k.b,
                        fontSize: AppText.small,
                      ),
                    ),
                ],
              ),
              const Spacer(),
              // One line in every language: long Telugu words shrink instead of breaking.
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  tr('kind.${section['kind']}'),
                  maxLines: 1,
                  style: const TextStyle(
                    fontFamily: 'Anek',
                    fontSize: AppText.title,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                    height: 1.1,
                  ),
                ),
              ),
              Text(
                appLang.value == 'en'
                    ? section['hindi'] as String
                    : section['title'] as String,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.muted,
                  fontSize: AppText.label,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MyStay extends StatelessWidget {
  const _MyStay({
    required this.stays,
    required this.region,
    required this.onFind,
    required this.onOpen,
    this.room,
  });
  final List<Json> stays;
  final String? region;

  /// The bed this person was given: hostel, room and its guide page.
  final Json? room;
  final VoidCallback onFind;
  final ValueChanged<Json> onOpen;

  @override
  Widget build(BuildContext context) {
    final k = kindOf('stay');
    final roomItem = room?['item'];
    final stay = roomItem is Map
        ? roomItem.cast<String, dynamic>()
        : stays.firstOrNull;
    final lead = stay == null
        ? null
        : (stay['contacts'] as List)
              .cast<Json>()
              .where((c) => c['is_lead'] == true)
              .firstOrNull;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(26),
        boxShadow: const [
          BoxShadow(
            color: Color(0x22171A2E),
            blurRadius: 30,
            offset: Offset(0, 14),
            spreadRadius: -10,
          ),
        ],
      ),
      child: stay == null && room == null
          ? Pressable(
              onTap: onFind,
              child: Row(
                children: [
                  Container(
                    width: 50,
                    height: 50,
                    decoration: BoxDecoration(
                      gradient: k.gradient,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Icon(k.icon, color: Colors.white),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('guide.whereStay'),
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: AppText.body,
                          ),
                        ),
                        Text(
                          tr('guide.pickPrant'),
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
            )
          : Pressable(
              onTap: () => stay != null ? onOpen(stay) : onFind(),
              child: Row(
                children: [
                  Container(
                    width: 50,
                    height: 50,
                    decoration: BoxDecoration(
                      gradient: k.gradient,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Icon(k.icon, color: Colors.white),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          room != null
                              ? '${tr('guide.yourStay')}${room!['checked_in'] == true ? ' · ✓' : ''}'
                              : '${tr('guide.yourStay')} · ${(region ?? '').toUpperCase()}',
                          style: TextStyle(
                            color: k.b,
                            fontWeight: FontWeight.w800,
                            fontSize: AppText.xs,
                            letterSpacing: 0.8,
                          ),
                        ),
                        Text(
                          room != null
                              ? '${room!['stay']} · ${room!['room']}'
                              : stay!['title'] as String,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: AppText.body,
                          ),
                        ),
                        Text(
                          [
                            room?['address'] ?? stay?['location'],
                            if (lead != null)
                              tr('guide.lead', {
                                'name': lead['name'] as String,
                              }),
                          ].whereType<String>().join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.muted,
                            fontSize: AppText.small,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (lead?['phone'] != null)
                    ContactActions(phone: lead!['phone'] as String),
                ],
              ),
            ),
    );
  }
}

/// Card on Home that opens the guide; shows the countdown or "live".
class GuideBanner extends StatelessWidget {
  const GuideBanner({
    super.key,
    required this.session,
    required this.data,
    this.onClosed,
  });
  final Session session;
  final Json data;
  final VoidCallback? onClosed;

  @override
  Widget build(BuildContext context) {
    final event = data['event'] as Json;
    final (whenText, live) = guideWhen(event);
    return Pressable(
      onTap: () async {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) =>
                GuideHub(session: session, eventId: event['id'] as int),
          ),
        );
        onClosed?.call();
      },
      child: Container(
        height: 150,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [AppColors.saffron, AppColors.saffronDeep, AppColors.ink],
            stops: [0, 0.45, 1],
          ),
        ),
        child: Stack(
          children: [
            const Positioned.fill(child: FloatingOrbs()),
            Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (live)
                        const PulseDot(color: Color(0xFF4ADE80), size: 8),
                      Text(
                        whenText,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: AppText.small,
                        ),
                      ),
                      const Spacer(),
                      GuideTag(tr('guide.title'), onDark: true),
                    ],
                  ),
                  const Spacer(),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              event['title'] as String,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'Anek',
                                color: Colors.white,
                                fontSize: AppText.section,
                                fontWeight: FontWeight.w800,
                                height: 1.1,
                              ),
                            ),
                            Text(
                              tr('guide.bannerSub'),
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: AppText.label,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      const ArrowBadge(),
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

/// Near the event (two days before until it ends), open the guide first, once per app launch.
/// Delegates tap Skip or t("Continue to app") to reach the usual app.
Future<void> maybeOpenGuide(BuildContext context, Session session) async {
  if (session.guideLandingShown) return;
  session.guideLandingShown = true;
  try {
    final rows = (await session.api.get('/me/guide-events') as List)
        .cast<Json>();
    final next = rows.where((r) => r['open_first'] == true).firstOrNull;
    if (next == null || !context.mounted) return;
    // The guide is for delegates: it opens only after the delegate form is filled.
    final id = (next['event'] as Json)['id'];
    // With the delegate form on, the guide opens first only for people who filled it.
    if ((next['forms'] as Map?)?['delegate'] == true) {
      final mine = await session.api.get('/events/$id/delegate') as Json?;
      if (mine?['registration'] == null) return;
    }
    if (!context.mounted) return;
    await Navigator.push(
      context,
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 600),
        pageBuilder: (_, _, _) => GuideHub(
          session: session,
          eventId: (next['event'] as Json)['id'] as int,
          landing: true,
        ),
        transitionsBuilder: (_, a, _, child) => FadeTransition(
          opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
          child: ScaleTransition(
            scale: Tween(
              begin: 1.04,
              end: 1.0,
            ).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
            child: child,
          ),
        ),
      ),
    );
  } on ApiException {
    // No guide today; the usual app is fine.
  }
}

/// Guide cards for whoever is looking, signed in or not. Shows nothing when no guide is on.
class GuideEntry extends StatefulWidget {
  const GuideEntry({
    super.key,
    required this.session,
    this.padding = EdgeInsets.zero,
  });
  final Session session;
  final EdgeInsets padding;

  @override
  State<GuideEntry> createState() => _GuideEntryState();
}

class _GuideEntryState extends State<GuideEntry> {
  List<Json> _rows = const [];

  @override
  void initState() {
    super.initState();
    widget.session.api
        .get('/guide/events')
        .then((r) {
          if (mounted) setState(() => _rows = (r as List).cast<Json>());
        })
        .catchError((_) {});
  }

  @override
  Widget build(BuildContext context) => AnimatedSize(
    duration: const Duration(milliseconds: 350),
    curve: Curves.easeOutCubic,
    child: Column(
      children: [
        for (final g in _rows)
          Padding(
            padding: widget.padding,
            child: FadeSlideIn(
              child: GuideBanner(session: widget.session, data: g),
            ),
          ),
      ],
    ),
  );
}

/// Opens one guide section from a link (a notification, a shared abvpconnect.org/guide/1/food
/// link): loads the guide first for the section's name, then shows the section.
class GuideSectionLink extends StatefulWidget {
  const GuideSectionLink({
    super.key,
    required this.session,
    required this.eventId,
    required this.kind,
  });
  final Session session;
  final int eventId;
  final String kind;

  @override
  State<GuideSectionLink> createState() => _GuideSectionLinkState();
}

class _GuideSectionLinkState extends State<GuideSectionLink> {
  @override
  void initState() {
    super.initState();
    _go();
  }

  Future<void> _go() async {
    Widget next;
    try {
      final hub = (await widget.session.api.get(
        '/events/${widget.eventId}/guide',
      ) as Map).cast<String, dynamic>();
      final s = ((hub['sections'] as List?) ?? [])
          .cast<Map>()
          .map((m) => m.cast<String, dynamic>())
          .where((m) => m['kind'] == widget.kind)
          .firstOrNull;
      next = s == null || widget.kind == 'support'
          ? GuideHub(session: widget.session, eventId: widget.eventId)
          : GuideSectionScreen(
              session: widget.session,
              event: (hub['event'] as Map).cast<String, dynamic>(),
              kind: widget.kind,
              title: s['title'] as String,
              hindi: s['hindi'] as String? ?? '',
              myRegion: hub['my_region'] as String?,
            );
    } catch (_) {
      next = GuideHub(session: widget.session, eventId: widget.eventId);
    }
    if (!mounted) return;
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => next));
  }

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: CircularProgressIndicator()));
}
