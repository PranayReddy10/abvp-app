import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:http/http.dart' as http;
import 'package:geolocator/geolocator.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../../api/api_client.dart';
import '../../l10n.dart';
import '../../state/session.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../../widgets/kit.dart';
import '../../widgets/loader.dart';
import '../../widgets/motion.dart';
import '../../analytics.dart';
import '../../util/watermark.dart';
import 'guide_widgets.dart';
import '../../util/open_link.dart';
import 'campus_map_screen.dart';

/// One guide section (stay, transport, food…): a coloured header, then the places in it.
class GuideSectionScreen extends StatefulWidget {
  const GuideSectionScreen({
    super.key,
    required this.session,
    required this.event,
    required this.kind,
    required this.title,
    required this.hindi,
    this.region,
    this.myRegion,
  });
  final Session session;
  final Json event;
  final String kind;
  final String title;
  final String hindi;
  final String? region;
  final String? myRegion;

  @override
  State<GuideSectionScreen> createState() => _GuideSectionScreenState();
}

class _GuideSectionScreenState extends State<GuideSectionScreen>
    with TrackScreen {
  @override
  String get screenName => 'Guide: ${widget.kind}';

  List<Json>? _items;
  List<Json> _regions = [];
  String? _error;
  String _q = '';
  String? _tag;
  Position? _here;
  bool _locating = false;
  String? _day; // sessions: the day shown (YYYY-MM-DD, India time)
  Json? _campusMap; // Campus section: the map of the whole place, shown first
  Json? _myRoom; // Accommodation: the bed this person was given
  Json? _myPickup; // Transport: the vehicle coming for this person
  List<Json> _menu =
      const []; // Food: every meal of the conference with its menu

  GuideKind get k => kindOf(widget.kind);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await widget.session.api.getWithMeta(
        '/events/${widget.event['id']}/guide/${widget.kind}',
      );
      Json? map;
      Json? room;
      if (widget.kind == 'stay') {
        final mr = r['meta']?['my_room'];
        room = mr is Map ? mr.cast<String, dynamic>() : null;
      }
      final mp = r['meta']?['my_pickup'];
      final pickup = widget.kind == 'arrival' && mp is Map
          ? mp.cast<String, dynamic>()
          : null;
      if (widget.kind == 'facility') {
        final hub = await widget.session.api.get(
          '/events/${widget.event['id']}/guide',
        );
        final m = hub is Map ? hub['campus_map'] : null;
        map = m is Map ? m.cast<String, dynamic>() : null;
      }
      if (!mounted) return;
      setState(() {
        _campusMap = map;
        _myRoom = room;
        _myPickup = pickup;
        _items = (r['data'] as List).cast<Json>();
        _menu = widget.kind == 'food'
            ? ((r['meta']?['menu'] as List?) ?? []).cast<Json>()
            : const [];
        _regions = ((r['meta']?['regions'] as List?) ?? []).cast<Json>();
        _error = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _locate() async {
    setState(() => _locating = true);
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        throw Exception('denied');
      }
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 15),
        ),
      );
      if (mounted) setState(() => _here = p);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tr('sec.locFail'))));
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  double? _kmFromMe(Json i) {
    if (_here == null || i['lat'] == null) return null;
    const r = 6371.0;
    double rad(num d) => d * math.pi / 180;
    final dLat = rad((i['lat'] as num) - _here!.latitude);
    final dLng = rad((i['lng'] as num) - _here!.longitude);
    final a =
        math.pow(math.sin(dLat / 2), 2) +
        math.cos(rad(_here!.latitude)) *
            math.cos(rad(i['lat'] as num)) *
            math.pow(math.sin(dLng / 2), 2);
    return r * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  void _open(Json item) => Navigator.push(
    context,
    PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 420),
      reverseTransitionDuration: const Duration(milliseconds: 320),
      pageBuilder: (_, _, _) => GuideItemScreen(
        session: widget.session,
        event: widget.event,
        item: item,
      ),
      transitionsBuilder: (_, a, _, child) {
        final c = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: c,
          child: SlideTransition(
            position: Tween(
              begin: const Offset(0, 0.06),
              end: Offset.zero,
            ).animate(c),
            child: child,
          ),
        );
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final count = widget.region == null
        ? _items?.map((i) => i['id']).toSet().length
        : _items?.where((i) => i['region'] == widget.region).length;
    return Scaffold(
      body: RefreshIndicator(
        onRefresh: _load,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: AnnotatedRegion<SystemUiOverlayStyle>(
                value: lightStatusBar,
                child: Container(
                  height: 190 + top,
                  decoration: BoxDecoration(
                    gradient: k.gradient,
                    borderRadius: const BorderRadius.vertical(
                      bottom: Radius.circular(34),
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    children: [
                      if (guideImages[widget.kind] case final img?) ...[
                        // The section's picture, darker at the bottom so the title reads.
                        Positioned.fill(
                          child: Image.asset(img, fit: BoxFit.cover),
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
                                  Color(0xB3000000),
                                ],
                                stops: [0, 0.35, 1],
                              ),
                            ),
                          ),
                        ),
                      ] else
                        const Positioned.fill(child: FloatingOrbs()),
                      Positioned(
                        left: 16,
                        top: top + 10,
                        child: CircleIconButton(
                          icon: Icons.arrow_back,
                          tooltip: t('Back'),
                          onTap: () => Navigator.pop(context),
                        ),
                      ),
                      Positioned(
                        right: 20,
                        bottom: 22,
                        child: Hero(
                          tag: 'guide-${widget.kind}',
                          child: Container(
                            width: 76,
                            height: 76,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(26),
                            ),
                            child: Icon(k.icon, color: Colors.white, size: 40),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 22,
                        right: 110,
                        bottom: 24,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              appLang.value == 'en'
                                  ? widget.hindi
                                  : widget.title,
                              style: const TextStyle(
                                fontFamily: 'Anek',
                                color: Colors.white70,
                                fontSize: AppText.title,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              widget.region ?? tr('kind.${widget.kind}'),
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
                            if (count != null)
                              Text(
                                widget.kind == 'stay' && widget.region == null
                                    ? tr('sec.prantsPlaces', {
                                        'p': _regions.length,
                                        'n': count,
                                      })
                                    : tr(
                                        widget.kind == 'gallery'
                                            ? (count == 1
                                                  ? 'sec.album'
                                                  : 'sec.albums')
                                            : widget.kind == 'session'
                                            ? 'sec.sessions'
                                            : widget.kind == 'samiti'
                                            ? 'sec.team'
                                            : widget.kind == 'magazine'
                                            ? (count == 1
                                                  ? 'sec.article'
                                                  : 'sec.articles')
                                            : 'sec.places',
                                        {'n': count},
                                      ),
                                style: const TextStyle(color: Colors.white70),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 40),
              sliver: SliverList.list(
                children: [
                  if (_myPickup != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: MyPickupCard(pickup: _myPickup!),
                    ),
                  if (_myRoom != null && widget.region == null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: _MyRoomCard(
                        room: _myRoom!,
                        onOpen: _myRoom!['item'] is Map
                            ? () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => GuideItemScreen(
                                    session: widget.session,
                                    event: widget.event,
                                    item: (_myRoom!['item'] as Map)
                                        .cast<String, dynamic>(),
                                  ),
                                ),
                              )
                            : null,
                      ),
                    ),
                  if (_campusMap != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: CampusMapCard(
                        map: _campusMap!,
                        onOpen: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => CampusMapScreen(
                              session: widget.session,
                              event: widget.event,
                              map: _campusMap!,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ..._body(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _body() {
    if (_error != null) return [ErrorBanner(_error!)];
    final items = _items;
    if (items == null) return const [SkeletonList(rows: 4)];
    if (items.isEmpty && _menu.isEmpty) {
      return [EmptyNote(tr('sec.empty'))];
    }
    return switch (widget.kind) {
      'food' when _menu.isNotEmpty => [
        FoodMenu(meals: _menu),
        if (items.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            t('Where to eat'),
            style: const TextStyle(
              fontSize: AppText.title,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 10),
          ..._filtered(items),
        ],
      ],
      'stay' when widget.region == null => _regionsGrid(),
      'stay' => _cards(
        items.where((i) => i['region'] == widget.region).toList(),
      ),
      'arrival' => _arrivals(items),
      'food' || 'facility' || 'office' => _filtered(items),
      'exhibit' => [ExhibitionView(items: items, onOpen: _open)],
      'tourist' => [TouristPlaces(items: items, onOpen: _open)],
      'session' => _sessions(items),
      'samiti' => [SamitiList(items: items)],
      'magazine' => [MagazineList(items: items)],
      'emergency' => _emergency(items),
      'gallery' => _gallery(items),
      _ => _cards(items),
    };
  }

  // ---- Gallery: an album per day or programme ----
  List<Widget> _gallery(List<Json> albums) {
    final all = [
      for (final a in albums)
        ...((a['photo_urls'] as List?) ?? []).cast<String>(),
    ];
    final anyVideo = albums.any(
      (a) => ((a['videos'] as List?) ?? []).isNotEmpty,
    );
    if (all.isEmpty && !anyVideo) return [EmptyNote(tr('sec.empty'))];
    var offset = 0;
    final out = <Widget>[];
    for (final a in albums) {
      final photos = ((a['photo_urls'] as List?) ?? []).cast<String>();
      final videos = ((a['videos'] as List?) ?? []).cast<Json>();
      if (photos.isEmpty && videos.isEmpty) continue;
      final start = offset;
      offset += photos.length;
      out.add(
        FadeSlideIn(
          index: out.length,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  a['title'] as String? ?? '',
                  style: const TextStyle(
                    fontSize: AppText.title,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if ((a['description'] as String?)?.isNotEmpty == true)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      a['description'] as String,
                      style: const TextStyle(color: AppColors.muted),
                    ),
                  ),
                if (videos.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 132,
                    child: ListView.separated(
                      padding: EdgeInsets.zero,
                      scrollDirection: Axis.horizontal,
                      itemCount: videos.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 10),
                      itemBuilder: (context, i) => _VideoTile(video: videos[i]),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                GridView.builder(
                  padding: EdgeInsets.zero,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: photos.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: 6,
                    crossAxisSpacing: 6,
                  ),
                  itemBuilder: (context, i) => GestureDetector(
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) =>
                            _PhotoViewer(photos: all, start: start + i),
                      ),
                    ),
                    child: Hero(
                      tag: photos[i],
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(i == 0 ? 18 : 10),
                        child: Image.network(
                          photos[i],
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) =>
                              Container(color: AppColors.line),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return out;
  }

  // ---- Accommodation: pick your prant ----
  List<Widget> _regionsGrid() {
    final q = _q.toLowerCase();
    final regions = _regions
        .where((r) => (r['region'] as String).toLowerCase().contains(q))
        .toList();
    final mine = widget.myRegion;
    if (mine != null) {
      regions.sort(
        (a, b) => (a['region'] == mine ? 0 : 1).compareTo(
          b['region'] == mine ? 0 : 1,
        ),
      );
    }
    return [
      TextField(
        onChanged: (v) => setState(() => _q = v),
        decoration: InputDecoration(
          prefixIcon: Icon(Icons.search_rounded),
          hintText: tr('sec.searchPrant'),
        ),
      ),
      const SizedBox(height: 16),
      GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: regions.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 1.35,
        ),
        itemBuilder: (_, i) {
          final r = regions[i];
          final name = r['region'] as String;
          final isMine = name == mine;
          return PopIn(
            index: i,
            child: Pressable(
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => GuideSectionScreen(
                    session: widget.session,
                    event: widget.event,
                    kind: 'stay',
                    title: widget.title,
                    hindi: widget.hindi,
                    region: name,
                  ),
                ),
              ),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  gradient: isMine ? k.gradient : null,
                  color: isMine ? null : AppColors.surface,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: isMine
                                ? Colors.white24
                                : k.a.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            name.substring(0, 1),
                            style: TextStyle(
                              fontFamily: 'Anek',
                              fontWeight: FontWeight.w800,
                              fontSize: AppText.section,
                              color: isMine ? Colors.white : k.b,
                            ),
                          ),
                        ),
                        const Spacer(),
                        if (isMine)
                          GuideTag(tr('sec.yourPrant'), onDark: true)
                        else
                          Icon(Icons.north_east, size: 18, color: k.b),
                      ],
                    ),
                    const Spacer(),
                    Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: AppText.body,
                        height: 1.15,
                        color: isMine ? Colors.white : AppColors.ink,
                      ),
                    ),
                    Text(
                      '${r['count']} place${r['count'] == 1 ? '' : 's'}',
                      style: TextStyle(
                        fontSize: AppText.label,
                        color: isMine ? Colors.white70 : AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ];
  }

  // ---- Transport: find the nearest desk ----
  List<Widget> _arrivals(List<Json> items) {
    final sorted = [...items];
    if (_here != null) {
      sorted.sort(
        (a, b) => (_kmFromMe(a) ?? 1e9).compareTo(_kmFromMe(b) ?? 1e9),
      );
    }
    final nearest = _here == null ? null : sorted.first;
    return [
      Pressable(
        onTap: _locating ? null : _locate,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.ink,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  gradient: k.gradient,
                  shape: BoxShape.circle,
                ),
                child: _locating
                    ? const Padding(
                        padding: EdgeInsets.all(13),
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(
                        Icons.my_location_rounded,
                        color: Colors.white,
                      ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      nearest == null
                          ? tr('sec.justArrived')
                          : tr('sec.nearestDesk'),
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: AppText.small,
                      ),
                    ),
                    Text(
                      nearest == null
                          ? tr('sec.findNearest')
                          : '${nearest['title']} · ${tr('sec.kmAway', {'km': _kmFromMe(nearest)!.toStringAsFixed(1)})}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: AppText.body,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Colors.white),
            ],
          ),
        ),
      ),
      const SizedBox(height: 16),
      for (final (i, it) in sorted.indexed)
        FadeSlideIn(
          index: i,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: GuideCard(
              item: it,
              highlight: nearest != null && it == nearest,
              leading: _arrivalIcon(it['title'] as String),
              fromMeKm: _kmFromMe(it),
              onTap: () => _open(it),
            ),
          ),
        ),
    ];
  }

  IconData _arrivalIcon(String t) {
    final s = t.toLowerCase();
    if (s.contains('airport')) return Icons.flight_land_rounded;
    if (s.contains('bus')) return Icons.directions_bus_rounded;
    return Icons.train_rounded;
  }

  // ---- Food, offices, campus: filter by tag ----
  List<Widget> _filtered(List<Json> items) {
    final tags = <String>{
      for (final i in items) ...(i['tags'] as List).cast<String>(),
    }.toList();
    final shown = _tag == null
        ? items
        : items.where((i) => (i['tags'] as List).contains(_tag)).toList();
    return [
      if (tags.length > 1) ...[
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: Row(
            children: [
              PillChip(
                label: tr('sec.all'),
                selected: _tag == null,
                onTap: () => setState(() => _tag = null),
              ),
              for (final t in tags) ...[
                const SizedBox(width: 8),
                PillChip(
                  label: t,
                  selected: _tag == t,
                  onTap: () => setState(() => _tag = t),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
      ],
      ..._cards(shown),
    ];
  }

  List<Widget> _cards(List<Json> items) => [
    for (final (i, it) in items.indexed)
      FadeSlideIn(
        index: i,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: GuideCard(item: it, onTap: () => _open(it)),
        ),
      ),
  ];

  // ---- Baithak: the programme, day by day ----
  /// Times come in UTC; the programme always reads in India time.
  static DateTime _ist(String iso) =>
      DateTime.parse(iso).toUtc().add(const Duration(hours: 5, minutes: 30));
  static String _dayKey(DateTime d) => DateFormat('yyyy-MM-dd').format(d);
  static String _hm(DateTime d) => DateFormat('h:mm a').format(d);

  List<Widget> _sessions(List<Json> items) {
    final timed = items.where((i) => i['starts_at'] != null).toList()
      ..sort(
        (a, b) =>
            (a['starts_at'] as String).compareTo(b['starts_at'] as String),
      );
    final untimed = items.where((i) => i['starts_at'] == null).toList();
    final days = <String>[];
    for (final s in timed) {
      final d = _dayKey(_ist(s['starts_at'] as String));
      if (!days.contains(d)) days.add(d);
    }
    final today = _dayKey(
      DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30)),
    );
    final day = days.contains(_day)
        ? _day!
        : (days.contains(today) ? today : days.firstOrNull);
    final now = DateTime.now().toUtc().add(
      const Duration(hours: 5, minutes: 30),
    );
    final list = timed
        .where((s) => _dayKey(_ist(s['starts_at'] as String)) == day)
        .toList();

    // The next session still to come today, to mark it "Up next".
    final upNext = day == today
        ? list
              .where((s) => _ist(s['starts_at'] as String).isAfter(now))
              .firstOrNull
        : null;
    final first = list.isEmpty ? null : _ist(list.first['starts_at'] as String);
    final last = list.isEmpty
        ? null
        : list
              .map(
                (s) => s['ends_at'] != null
                    ? _ist(s['ends_at'] as String)
                    : _ist(s['starts_at'] as String),
              )
              .reduce((a, b) => a.isAfter(b) ? a : b);

    return [
      if (days.isNotEmpty)
        SizedBox(
          height: 76,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            itemCount: days.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (_, n) {
              final d = DateTime.parse(days[n]);
              final on = days[n] == day;
              final isToday = days[n] == today;
              return Pressable(
                onTap: () => setState(() => _day = days[n]),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  width: 92,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    gradient: on ? k.gradient : null,
                    color: on ? null : AppColors.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: on
                          ? Colors.transparent
                          : isToday
                          ? k.b.withValues(alpha: 0.5)
                          : AppColors.line,
                    ),
                    boxShadow: on
                        ? [
                            BoxShadow(
                              color: k.b.withValues(alpha: 0.28),
                              blurRadius: 12,
                              offset: const Offset(0, 5),
                            ),
                          ]
                        : null,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        isToday
                            ? t('Today').toUpperCase()
                            : t('Day {x}', {'x': '${n + 1}'}).toUpperCase(),
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: AppText.xs,
                          height: 1.2,
                          fontWeight: FontWeight.w800,
                          letterSpacing: .6,
                          color: on
                              ? Colors.white70
                              : isToday
                              ? k.b
                              : AppColors.muted,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        DateFormat('d MMM').format(d),
                        maxLines: 1,
                        style: TextStyle(
                          fontFamily: 'Anek',
                          fontSize: AppText.title,
                          height: 1.1,
                          fontWeight: FontWeight.w800,
                          color: on ? Colors.white : AppColors.ink,
                        ),
                      ),
                      Text(
                        DateFormat('EEEE').format(d),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: AppText.xs,
                          height: 1.2,
                          color: on ? Colors.white70 : AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      if (list.isNotEmpty) ...[
        const SizedBox(height: 14),
        Row(
          children: [
            Icon(Icons.event_note_rounded, size: 16, color: k.b),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '${t('{n} sessions', {'n': list.length})} · ${_hm(first!)} – ${_hm(last!)}',
                style: const TextStyle(
                  color: AppColors.muted,
                  fontWeight: FontWeight.w600,
                  fontSize: AppText.small,
                ),
              ),
            ),
          ],
        ),
      ],
      const SizedBox(height: 12),
      for (final (i, s) in list.indexed)
        FadeSlideIn(
          index: i,
          child: _sessionRow(s, now, next: identical(s, upNext)),
        ),
      if (untimed.isNotEmpty) ...[
        if (list.isNotEmpty) const SizedBox(height: 12),
        ..._cards(untimed),
      ],
      if (timed.isEmpty && untimed.isEmpty)
        Text(
          t('The programme will appear here.'),
          style: const TextStyle(color: AppColors.muted),
        ),
    ];
  }

  static String _span(Duration d) {
    final h = d.inHours, m = d.inMinutes % 60;
    if (h == 0) return '${m}m';
    return m == 0 ? '${h}h' : '${h}h ${m}m';
  }

  /// One session as a ticket: the time on the left, the session on the right.
  Widget _sessionRow(Json s, DateTime now, {bool next = false}) {
    final start = _ist(s['starts_at'] as String);
    final hasEnd = s['ends_at'] != null;
    final end = hasEnd
        ? _ist(s['ends_at'] as String)
        : start.add(const Duration(hours: 1));
    final live = !now.isBefore(start) && now.isBefore(end);
    final done = !now.isBefore(end);
    final accent = hexColor(s['color'] as String?) ?? k.b;
    final speakers = (s['speakers'] as List? ?? [])
        .cast<Map<String, dynamic>>()
        .where((sp) => (sp['name'] as String? ?? '').trim().isNotEmpty)
        .toList();
    final progress = live
        ? now.difference(start).inSeconds / end.difference(start).inSeconds
        : 0.0;

    Widget badge(String text, Color c, {IconData? icon}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: c),
            const SizedBox(width: 4),
          ],
          Text(
            text,
            style: TextStyle(
              color: c,
              fontWeight: FontWeight.w800,
              fontSize: AppText.xs,
              letterSpacing: .4,
            ),
          ),
        ],
      ),
    );

    return Opacity(
      opacity: done ? 0.55 : 1,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Pressable(
          onTap: () => _open(s),
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: live || next
                    ? accent.withValues(alpha: 0.55)
                    : AppColors.line,
                width: live ? 1.6 : 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: (live ? accent : AppColors.ink).withValues(
                    alpha: live ? 0.16 : 0.05,
                  ),
                  blurRadius: 14,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: Column(
              children: [
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Time block, tinted in the session's colour.
                      Container(
                        width: 78,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              accent.withValues(alpha: 0.14),
                              accent.withValues(alpha: 0.05),
                            ],
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              DateFormat('h:mm').format(start),
                              style: TextStyle(
                                fontFamily: 'Anek',
                                fontSize: AppText.section,
                                height: 1,
                                fontWeight: FontWeight.w800,
                                color: accent,
                              ),
                            ),
                            Text(
                              DateFormat('a').format(start),
                              style: TextStyle(
                                fontSize: AppText.xs,
                                fontWeight: FontWeight.w800,
                                color: accent.withValues(alpha: 0.8),
                              ),
                            ),
                            Container(
                              margin: const EdgeInsets.symmetric(vertical: 6),
                              width: 18,
                              height: 2,
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: 0.35),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                            Text(
                              hasEnd ? _hm(end) : '—',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: AppText.xs,
                                fontWeight: FontWeight.w600,
                                color: AppColors.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 12, 12, 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  if (live)
                                    badge(
                                      t('LIVE NOW'),
                                      AppColors.bad,
                                      icon: Icons.circle,
                                    )
                                  else if (next)
                                    badge(
                                      t('UP NEXT'),
                                      accent,
                                      icon: Icons.schedule_rounded,
                                    )
                                  else if (done)
                                    badge(
                                      t('OVER'),
                                      AppColors.muted,
                                      icon: Icons.check_rounded,
                                    ),
                                  if (hasEnd)
                                    Text(
                                      _span(end.difference(start)),
                                      style: const TextStyle(
                                        color: AppColors.muted,
                                        fontSize: AppText.label,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                s['title'] as String,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: AppText.body,
                                  height: 1.25,
                                ),
                              ),
                              if (s['subtitle'] != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    s['subtitle'] as String,
                                    style: const TextStyle(
                                      color: AppColors.muted,
                                      fontSize: AppText.small,
                                    ),
                                  ),
                                ),
                              for (final sp in speakers)
                                Padding(
                                  padding: const EdgeInsets.only(top: 10),
                                  child: Row(
                                    children: [
                                      CircleAvatar(
                                        radius: 15,
                                        backgroundColor: accent.withValues(
                                          alpha: 0.14,
                                        ),
                                        child: Icon(
                                          Icons.mic_rounded,
                                          size: 16,
                                          color: accent,
                                        ),
                                      ),
                                      const SizedBox(width: 9),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              sp['name'] as String,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                                fontSize: AppText.small,
                                              ),
                                            ),
                                            if ((sp['role'] as String? ?? '')
                                                .isNotEmpty)
                                              Text(
                                                sp['role'] as String,
                                                style: const TextStyle(
                                                  color: AppColors.muted,
                                                  fontSize: AppText.label,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              if (s['location'] != null) ...[
                                const SizedBox(height: 10),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.ground,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.place_rounded,
                                        size: 15,
                                        color: AppColors.muted,
                                      ),
                                      const SizedBox(width: 4),
                                      Flexible(
                                        child: Text(
                                          s['location'] as String,
                                          style: const TextStyle(
                                            fontSize: AppText.small,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (live)
                  LinearProgressIndicator(
                    value: progress.clamp(0.0, 1.0),
                    minHeight: 4,
                    color: accent,
                    backgroundColor: accent.withValues(alpha: 0.12),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---- Emergency: one big button and every number ----
  List<Widget> _emergency(List<Json> items) {
    bool isNumber(Json i) {
      final c = (i['contacts'] as List).cast<Json>();
      return c.isNotEmpty &&
          c.every(
            (x) =>
                ((x['phone'] as String?) ?? '')
                    .replaceAll(RegExp(r'[^0-9]'), '')
                    .length <
                6,
          );
    }

    final numbers = items.where(isNumber).toList();
    final halls = items.where((i) => !isNumber(i)).toList();
    final sos = numbers.firstOrNull;
    final sosPhone = sos == null
        ? null
        : (sos['contacts'] as List).first['phone'] as String;

    return [
      if (sosPhone != null) ...[
        Center(
          child: SosButton(
            label: sos!['title'] as String,
            phone: sosPhone,
            onTap: () => callNumber(sosPhone),
          ),
        ),
        Center(
          child: Text(
            tr('em.tapToCall'),
            style: const TextStyle(color: AppColors.muted),
          ),
        ),
        const SizedBox(height: 18),
      ],
      if (numbers.length > 1) ...[
        SectionTitle(tr('em.numbers')),
        const SizedBox(height: 8),
        SizedBox(
          height: 96,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            itemCount: numbers.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (_, i) {
              final n = numbers[i];
              final phone = (n['contacts'] as List).first['phone'] as String;
              return PopIn(
                index: i,
                child: Pressable(
                  onTap: () => callNumber(phone),
                  child: Container(
                    width: 132,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: const Color(0x33C81E1E)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.call_rounded,
                              color: Color(0xFFC81E1E),
                              size: 20,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              phone,
                              style: const TextStyle(
                                fontSize: AppText.section,
                                fontWeight: FontWeight.w900,
                                color: Color(0xFFC81E1E),
                              ),
                            ),
                          ],
                        ),
                        const Spacer(),
                        Text(
                          n['title'] as String,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: AppText.small,
                            height: 1.2,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 22),
      ],
      if (halls.isNotEmpty) ...[
        SectionTitle(tr('em.byHall')),
        Text(
          tr('em.byHallSub'),
          style: const TextStyle(color: AppColors.muted),
        ),
        const SizedBox(height: 12),
        for (final (i, h) in halls.indexed)
          FadeSlideIn(
            index: i,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: _HallCard(item: h, onTap: () => _open(h)),
            ),
          ),
      ],
    ];
  }
}

/// One hall (or room) with its emergency lead members, ready to call.
/// "Your stay: Boys Hostel · Room 4" with the Pramukh to call, at the top of Accommodation.
class _MyRoomCard extends StatelessWidget {
  const _MyRoomCard({required this.room, this.onOpen});
  final Json room;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final k = kindOf('stay');
    final item = room['item'];
    final lead = item is Map
        ? ((item['contacts'] as List?) ?? [])
              .cast<Map>()
              .where((c) => c['is_lead'] == true)
              .firstOrNull
        : null;
    final sub = [
      room['address'],
      if (lead != null) '${t('Pramukh')}: ${lead['name']}',
    ].whereType<String>().join(' · ');
    return Material(
      color: AppColors.surface,
      elevation: 2,
      shadowColor: Colors.black26,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  gradient: k.gradient,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(k.icon, color: Colors.white),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${tr('guide.yourStay')}${room['checked_in'] == true ? ' · ✓' : ''}',
                      style: TextStyle(
                        color: k.b,
                        fontWeight: FontWeight.w800,
                        fontSize: AppText.xs,
                        letterSpacing: 0.8,
                      ),
                    ),
                    Text(
                      '${room['stay']} · ${room['room']}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: AppText.body,
                      ),
                    ),
                    if (sub.isNotEmpty)
                      Text(
                        sub,
                        maxLines: 2,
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
      ),
    );
  }
}

class _HallCard extends StatelessWidget {
  const _HallCard({required this.item, required this.onTap});
  final Json item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = kindOf('emergency');
    final contacts = (item['contacts'] as List).cast<Json>();
    final hall = (item['location'] as String?) ?? (item['title'] as String);
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(26),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Pressable(
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
              decoration: BoxDecoration(gradient: k.gradient),
              child: Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Icon(
                      Icons.meeting_room_rounded,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          hall,
                          style: const TextStyle(
                            fontFamily: 'Anek',
                            color: Colors.white,
                            fontSize: AppText.section,
                            fontWeight: FontWeight.w800,
                            height: 1.1,
                          ),
                        ),
                        Text(
                          [item['title'], item['subtitle']]
                              .whereType<String>()
                              .where((t) => t != hall)
                              .join(' · '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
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
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (item['landmark'] != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                    child: _Line(
                      Icons.info_outline_rounded,
                      item['landmark'] as String,
                      color: AppColors.ink,
                    ),
                  ),
                if (contacts.isEmpty)
                  const SizedBox.shrink()
                else
                  ContactTree(contacts: contacts, kind: k),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.icon, this.text, {this.color = AppColors.muted});
  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 2),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            style: TextStyle(color: color, fontSize: AppText.small),
          ),
        ),
      ],
    ),
  );
}

/// A place in the guide: accent colour, how to spot it, and its lead one tap away.
class GuideCard extends StatelessWidget {
  const GuideCard({
    super.key,
    required this.item,
    required this.onTap,
    this.leading,
    this.highlight = false,
    this.fromMeKm,
  });
  final Json item;
  final VoidCallback onTap;
  final IconData? leading;
  final bool highlight;
  final double? fromMeKm;

  @override
  Widget build(BuildContext context) {
    final k = kindOf(item['kind'] as String);
    final accent = hexColor(item['color'] as String?) ?? k.a;
    final lead = (item['contacts'] as List)
        .cast<Json>()
        .where((c) => c['is_lead'] == true)
        .firstOrNull;
    final photos = (item['photo_urls'] as List).cast<String>();
    final tags = (item['tags'] as List).cast<String>();
    final km = item['distance_km'] as num?;
    return Pressable(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(26),
          border: highlight ? Border.all(color: accent, width: 2) : null,
          boxShadow: highlight
              ? [
                  BoxShadow(
                    color: accent.withValues(alpha: 0.3),
                    blurRadius: 24,
                    offset: const Offset(0, 10),
                    spreadRadius: -8,
                  ),
                ]
              : null,
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (photos.isNotEmpty)
              SizedBox(
                height: 140,
                child: Image.network(
                  photos.first,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => Container(color: accent),
                ),
              )
            else
              Container(height: 6, color: accent),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Icon(leading ?? k.icon, color: accent),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (highlight)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 2),
                                child: Row(
                                  children: [
                                    PulseDot(color: accent, size: 7),
                                    Text(
                                      tr('sec.nearestToYou'),
                                      style: TextStyle(
                                        color: accent,
                                        fontWeight: FontWeight.w800,
                                        fontSize: AppText.label,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            Text(
                              item['title'] as String,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: AppText.body,
                                height: 1.2,
                              ),
                            ),
                            if (item['subtitle'] != null)
                              Text(
                                item['subtitle'] as String,
                                style: const TextStyle(
                                  color: AppColors.muted,
                                  fontSize: AppText.small,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (km != null || fromMeKm != null)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            GuideTag(
                              '${(fromMeKm ?? km!).toStringAsFixed(fromMeKm != null ? 1 : 0)} km',
                              color: accent,
                            ),
                            if (fromMeKm != null)
                              Text(
                                tr('sec.fromYou'),
                                style: TextStyle(
                                  color: AppColors.muted,
                                  fontSize: AppText.xs,
                                ),
                              ),
                          ],
                        ),
                    ],
                  ),
                  if (item['location'] != null &&
                      item['kind'] != 'arrival') ...[
                    const SizedBox(height: 10),
                    _Line(
                      Icons.place_rounded,
                      item['location'] as String,
                      color: AppColors.ink,
                    ),
                  ],
                  if (item['landmark'] != null)
                    _Line(
                      item['kind'] == 'emergency'
                          ? Icons.info_outline_rounded
                          : Icons.visibility_rounded,
                      item['kind'] == 'emergency'
                          ? item['landmark'] as String
                          : tr('sec.lookFor', {
                              'x': item['landmark'] as String,
                            }),
                    ),
                  if (item['timings'] != null)
                    _Line(Icons.schedule_rounded, item['timings'] as String),
                  if (item['travel_time'] != null && item['kind'] == 'arrival')
                    _Line(
                      Icons.route_rounded,
                      '${km != null ? '${km.toStringAsFixed(0)} km to venue · ' : ''}${item['travel_time']}',
                    ),
                  if (tags.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final t in tags.take(4))
                          GuideTag(t, color: accent),
                      ],
                    ),
                  ],
                  // Emergency numbers: the number itself is the button.
                  if (lead != null &&
                      item['kind'] == 'emergency' &&
                      lead['name'] == item['title'] &&
                      lead['phone'] != null) ...[
                    const SizedBox(height: 12),
                    Pressable(
                      onTap: () => callNumber(lead['phone'] as String),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFFFF6B6B), Color(0xFFC81E1E)],
                          ),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(Icons.call_rounded, color: Colors.white),
                            const SizedBox(width: 10),
                            Text(
                              tr('em.call', {'n': lead['phone'] as String}),
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: AppText.title,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ] else if (lead != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
                      decoration: BoxDecoration(
                        color: AppColors.ground,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Row(
                        children: [
                          Initials(lead['name'] as String, size: 34),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  lead['name'] as String,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  (lead['role'] as String?) ?? tr('d.lead'),
                                  style: const TextStyle(
                                    color: AppColors.muted,
                                    fontSize: AppText.label,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (lead['phone'] != null)
                            ContactActions(phone: lead['phone'] as String),
                        ],
                      ),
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

/// Swipeable big picture cards; the picture slides slower than the card (parallax).
class ExhibitCarousel extends StatefulWidget {
  const ExhibitCarousel({
    super.key,
    required this.items,
    required this.onOpen,
    this.tall = true,
  });
  final List<Json> items;
  final ValueChanged<Json> onOpen;
  final bool tall;

  @override
  State<ExhibitCarousel> createState() => _ExhibitCarouselState();
}

class _ExhibitCarouselState extends State<ExhibitCarousel> {
  final _pc = PageController(viewportFraction: 0.86);
  double _page = 0;

  @override
  void initState() {
    super.initState();
    _pc.addListener(() => setState(() => _page = _pc.page ?? 0));
  }

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.tall ? 420.0 : 340.0;
    return Column(
      children: [
        SizedBox(
          height: h,
          child: OverflowBox(
            maxWidth: MediaQuery.sizeOf(context).width,
            child: PageView.builder(
              controller: _pc,
              itemCount: widget.items.length,
              itemBuilder: (_, i) {
                final it = widget.items[i];
                final d = (i - _page).clamp(-1.0, 1.0);
                final photos = (it['photo_urls'] as List).cast<String>();
                final k = kindOf(it['kind'] as String);
                return Transform.scale(
                  scale: 1 - d.abs() * 0.07,
                  child: Pressable(
                    onTap: () => widget.onOpen(it),
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 8),
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(30),
                        gradient: k.gradient,
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (photos.isNotEmpty)
                            Image.network(
                              photos.first,
                              fit: BoxFit.cover,
                              alignment: Alignment(d * 0.9, 0),
                              errorBuilder: (_, _, _) =>
                                  const SizedBox.shrink(),
                            ),
                          const DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Color(0x00000000),
                                  Color(0x00000000),
                                  Color(0xDD000000),
                                ],
                                stops: [0, 0.4, 1],
                              ),
                            ),
                          ),
                          Positioned(
                            left: 20,
                            right: 20,
                            bottom: 20,
                            child: Transform.translate(
                              offset: Offset(d * 40, 0),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (photos.length > 1)
                                    GuideTag(
                                      '${photos.length} photos',
                                      onDark: true,
                                    ),
                                  const SizedBox(height: 8),
                                  Text(
                                    it['title'] as String,
                                    style: const TextStyle(
                                      fontFamily: 'Anek',
                                      color: Colors.white,
                                      fontSize: AppText.page,
                                      fontWeight: FontWeight.w800,
                                      height: 1.05,
                                    ),
                                  ),
                                  if (it['subtitle'] != null)
                                    Text(
                                      it['subtitle'] as String,
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: AppText.body,
                                      ),
                                    ),
                                  const SizedBox(height: 12),
                                  Row(
                                    children: [
                                      if (it['distance_km'] != null)
                                        GuideTag(
                                          '${(it['distance_km'] as num).toStringAsFixed(0)} km from venue',
                                          onDark: true,
                                        )
                                      else if (it['location'] != null)
                                        GuideTag(
                                          it['location'] as String,
                                          onDark: true,
                                        ),
                                      const Spacer(),
                                      const ArrowBadge(),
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
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < widget.items.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: (_page.round() == i) ? 22 : 8,
                height: 8,
                decoration: BoxDecoration(
                  color: (_page.round() == i) ? AppColors.ink : AppColors.line,
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Big red button with rings rippling out of it.
class SosButton extends StatefulWidget {
  const SosButton({
    super.key,
    required this.label,
    required this.phone,
    required this.onTap,
  });
  final String label;
  final String phone;
  final VoidCallback onTap;

  @override
  State<SosButton> createState() => _SosButtonState();
}

class _SosButtonState extends State<SosButton>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: t('Call {x}', {'x': '${widget.label}, ${widget.phone}'}),
      child: GestureDetector(
        onTap: widget.onTap,
        child: SizedBox(
          width: 230,
          height: 230,
          child: AnimatedBuilder(
            animation: _c,
            builder: (_, _) => Stack(
              alignment: Alignment.center,
              children: [
                for (var r = 0; r < 3; r++)
                  Builder(
                    builder: (_) {
                      final v = (_c.value + r / 3) % 1;
                      return Container(
                        width: 130 + 100 * v,
                        height: 130 + 100 * v,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0xFFEF4444)
                              .withValues(alpha: 0.22 * (1 - v)),
                        ),
                      );
                    },
                  ),
                Container(
                  width: 140,
                  height: 140,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFFFF6B6B), Color(0xFFC81E1E)],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Color(0x66C81E1E),
                        blurRadius: 30,
                        offset: Offset(0, 14),
                        spreadRadius: -6,
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.call_rounded,
                        color: Colors.white,
                        size: 34,
                      ),
                      Text(
                        widget.phone,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: AppText.page,
                          fontWeight: FontWeight.w900,
                          height: 1.1,
                        ),
                      ),
                      Text(
                        widget.label,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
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
}

/// Everything about one place: photos, where, how to spot it, how to reach, whom to call.
class GuideItemScreen extends StatefulWidget {
  const GuideItemScreen({
    super.key,
    required this.session,
    required this.event,
    required this.item,
  });
  final Session session;
  final Json event;
  final Json item;

  @override
  State<GuideItemScreen> createState() => _GuideItemScreenState();
}

class _GuideItemScreenState extends State<GuideItemScreen> {
  int _photo = 0;

  void _viewPhotos(List<String> photos, int at) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => _PhotoViewer(photos: photos, start: at),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final it = widget.item;
    final k = kindOf(it['kind'] as String);
    final accent = hexColor(it['color'] as String?) ?? k.a;
    final photos = (it['photo_urls'] as List).cast<String>();
    final tags = (it['tags'] as List).cast<String>();
    final steps = (it['steps'] as List).cast<String>();
    final contacts = (it['contacts'] as List).cast<Json>();
    final km = it['distance_km'] as num?;

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            systemOverlayStyle: lightStatusBar,
            pinned: true,
            stretch: true,
            expandedHeight: photos.isEmpty ? 230 : 320,
            backgroundColor: k.b,
            foregroundColor: Colors.white,
            leading: Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Center(
                child: CircleIconButton(
                  icon: Icons.arrow_back,
                  tooltip: t('Back'),
                  onTap: () => Navigator.pop(context),
                ),
              ),
            ),
            leadingWidth: 68,
            flexibleSpace: FlexibleSpaceBar(
              stretchModes: const [
                StretchMode.zoomBackground,
                StretchMode.blurBackground,
              ],
              titlePadding: const EdgeInsetsDirectional.only(
                start: 72,
                bottom: 16,
                end: 16,
              ),
              title: Text(
                it['title'] as String,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'Anek',
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
              background: Stack(
                fit: StackFit.expand,
                children: [
                  Container(
                    decoration: BoxDecoration(
                      gradient: photos.isEmpty && it['color'] != null
                          ? LinearGradient(
                              colors: [
                                accent,
                                Color.lerp(accent, Colors.black, 0.45)!,
                              ],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            )
                          : k.gradient,
                    ),
                  ),
                  if (photos.isEmpty) ...[
                    const FloatingOrbs(),
                    // Fades out as the header collapses so it never sits under the title.
                    Builder(
                      builder: (context) {
                        final bar = context
                            .dependOnInheritedWidgetOfExactType<
                              FlexibleSpaceBarSettings
                            >();
                        final t = bar == null
                            ? 1.0
                            : ((bar.currentExtent - bar.minExtent) /
                                      (bar.maxExtent - bar.minExtent))
                                  .clamp(0.0, 1.0);
                        return Positioned(
                          right: 24,
                          top: MediaQuery.paddingOf(context).top + 56,
                          child: Opacity(
                            opacity: ((t - 0.45) / 0.4).clamp(0.0, 1.0),
                            child: Icon(
                              k.icon,
                              size: 64,
                              color: Colors.white.withValues(alpha: 0.9),
                            ),
                          ),
                        );
                      },
                    ),
                  ] else
                    PageView.builder(
                      itemCount: photos.length,
                      onPageChanged: (i) => setState(() => _photo = i),
                      itemBuilder: (_, i) => GestureDetector(
                        onTap: () => _viewPhotos(photos, i),
                        child: Image.network(
                          photos[i],
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
                      ),
                    ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0x55000000),
                          Color(0x00000000),
                          Color(0xAA000000),
                        ],
                        stops: [0, 0.4, 1],
                      ),
                    ),
                  ),
                  if (photos.isNotEmpty)
                    Positioned(
                      right: 16,
                      bottom: 52,
                      child: Material(
                        color: Colors.black.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(999),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () => _viewPhotos(photos, _photo),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.photo_library_outlined,
                                  size: 16,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  photos.length > 1
                                      ? '${_photo + 1} / ${photos.length}'
                                      : t('View'),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                    fontSize: AppText.label,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (photos.length > 1)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 40,
                      child: IgnorePointer(
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            for (var i = 0; i < photos.length && i < 10; i++)
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 3,
                                ),
                                width: i == _photo ? 16 : 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(
                                    alpha: i == _photo ? 1 : 0.55,
                                  ),
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 40),
            sliver: SliverList.list(
              children: staggered([
                if (it['region'] != null)
                  Text(
                    (it['region'] as String).toUpperCase(),
                    style: TextStyle(
                      color: k.b,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.1,
                      fontSize: AppText.label,
                    ),
                  ),
                Text(
                  it['title'] as String,
                  style: const TextStyle(
                    fontFamily: 'Anek',
                    fontSize: AppText.page,
                    fontWeight: FontWeight.w800,
                    height: 1.1,
                  ),
                ),
                if (it['subtitle'] != null)
                  Text(
                    it['subtitle'] as String,
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: AppText.body,
                    ),
                  ),
                if (tags.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final t in tags) GuideTag(t, color: accent),
                    ],
                  ),
                ],
                const SizedBox(height: 16),
                Panel(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                  child: Column(
                    children: [
                      if (it['location'] != null)
                        _InfoRow(
                          Icons.place_rounded,
                          tr('d.where'),
                          it['location'] as String,
                          accent,
                        ),
                      if (it['landmark'] != null)
                        _InfoRow(
                          it['kind'] == 'tourist'
                              ? Icons.confirmation_number_outlined
                              : Icons.visibility_rounded,
                          it['kind'] == 'tourist'
                              ? t('Entry and tickets')
                              : tr('d.lookFor'),
                          it['landmark'] as String,
                          accent,
                          swatch: it['color'] != null ? accent : null,
                        ),
                      if (it['starts_at'] != null)
                        _InfoRow(
                          Icons.schedule_rounded,
                          DateFormat('EEEE, d MMMM').format(
                            _GuideSectionScreenState._ist(
                              it['starts_at'] as String,
                            ),
                          ),
                          [
                            _GuideSectionScreenState._hm(
                              _GuideSectionScreenState._ist(
                                it['starts_at'] as String,
                              ),
                            ),
                            if (it['ends_at'] != null)
                              _GuideSectionScreenState._hm(
                                _GuideSectionScreenState._ist(
                                  it['ends_at'] as String,
                                ),
                              ),
                          ].join(' – '),
                          accent,
                        )
                      else if (it['timings'] != null)
                        _InfoRow(
                          Icons.schedule_rounded,
                          tr('d.timings'),
                          it['timings'] as String,
                          accent,
                        ),
                      if ((it['speakers'] as List? ?? []).isNotEmpty)
                        _InfoRow(
                          Icons.mic_rounded,
                          t('Addressing'),
                          (it['speakers'] as List)
                              .cast<Map<String, dynamic>>()
                              .map(
                                (x) => x['role'] != null
                                    ? '${x['name']} – ${x['role']}'
                                    : x['name'] as String,
                              )
                              .join('\n'),
                          accent,
                        ),
                      if (km != null || it['travel_time'] != null)
                        _InfoRow(
                          Icons.route_rounded,
                          it['kind'] == 'arrival'
                              ? tr('d.toVenue')
                              : tr('d.fromVenue'),
                          [
                            if (km != null)
                              '${km.toStringAsFixed(km < 10 ? 1 : 0)} km${it['distance_is_road'] == true ? '' : ' ${tr('d.straight')}'}',
                            if (it['travel_time'] != null)
                              it['travel_time'] as String,
                          ].join(' · '),
                          accent,
                        ),
                    ],
                  ),
                ),
                if (it['directions_url'] != null || it['map_url'] != null) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      if (it['directions_url'] != null)
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(backgroundColor: k.b),
                            onPressed: () =>
                                openUrl(it['directions_url'] as String),
                            icon: const Icon(Icons.navigation_rounded),
                            label: Text(
                              it['kind'] == 'arrival'
                                  ? tr('d.route')
                                  : tr('d.directions'),
                            ),
                          ),
                        ),
                      if (it['map_url'] != null) ...[
                        const SizedBox(width: 10),
                        CircleIconButton(
                          icon: Icons.map_rounded,
                          tooltip: t('Open map'),
                          onTap: () => openUrl(it['map_url'] as String),
                        ),
                      ],
                    ],
                  ),
                ],
                if (it['description'] != null) ...[
                  const SizedBox(height: 22),
                  SectionTitle(tr('d.about')),
                  const SizedBox(height: 6),
                  Text(
                    it['description'] as String,
                    style: const TextStyle(
                      fontSize: AppText.body,
                      height: 1.55,
                    ),
                  ),
                ],
                if (photos.length > 1) ...[
                  const SizedBox(height: 22),
                  SectionTitle('${t('Photos')} · ${photos.length}'),
                  const SizedBox(height: 10),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: EdgeInsets.zero,
                    itemCount: photos.length,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                        ),
                    itemBuilder: (_, i) => ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Material(
                        color: Colors.black12,
                        child: InkWell(
                          onTap: () => _viewPhotos(photos, i),
                          child: Image.network(
                            photos[i],
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) =>
                                const Icon(Icons.broken_image_outlined),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
                if (steps.isNotEmpty) ...[
                  const SizedBox(height: 22),
                  SectionTitle(
                    it['kind'] == 'arrival'
                        ? tr('d.howVenue')
                        : tr('d.howThere'),
                  ),
                  const SizedBox(height: 10),
                  StepsTimeline(steps: steps, kind: k),
                ],
                if (contacts.isNotEmpty) ...[
                  const SizedBox(height: 22),
                  SectionTitle(
                    it['kind'] == 'emergency' ? tr('d.leads') : tr('d.contact'),
                  ),
                  const SizedBox(height: 10),
                  ContactTree(contacts: contacts, kind: k),
                ],
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.icon, this.label, this.value, this.accent, {this.swatch});
  final IconData icon;
  final String label;
  final String value;
  final Color accent;
  final Color? swatch;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, size: 20, color: accent),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  color: AppColors.muted,
                  fontSize: AppText.label,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Row(
                children: [
                  if (swatch != null) ...[
                    Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: swatch,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Expanded(
                    child: Text(
                      value,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: AppText.body,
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
  );
}

/// Full-screen photos: swipe left and right between them, pinch to zoom, download to the phone.
class _PhotoViewer extends StatefulWidget {
  const _PhotoViewer({required this.photos, required this.start});
  final List<String> photos;
  final int start;

  @override
  State<_PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<_PhotoViewer> {
  late final PageController _page = PageController(initialPage: widget.start);
  late int _at = widget.start;
  bool _saving = false;

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  void _go(int d) => _page.animateToPage(
    (_at + d).clamp(0, widget.photos.length - 1),
    duration: const Duration(milliseconds: 300),
    curve: Curves.easeOutCubic,
  );

  /// Saves the photo on screen to the phone's gallery (Photos on iPhone).
  Future<void> _download() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    try {
      if (!await Gal.hasAccess() && !await Gal.requestAccess()) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(t('Allow access to Photos to save this photo.')),
          ),
        );
        return;
      }
      final r = await http.get(Uri.parse(widget.photos[_at]));
      if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
      // Saved copies carry www.abvpconnect.org in the corner.
      await Gal.putImageBytes(
        await watermarkImage(r.bodyBytes),
        name: 'abvp-${DateTime.now().millisecondsSinceEpoch}',
      );
      messenger.showSnackBar(
        SnackBar(content: Text(t('Saved to your gallery.'))),
      );
    } catch (_) {
      messenger.showSnackBar(
        SnackBar(content: Text(t('Could not save the photo. Try again.'))),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      title: Text('${_at + 1} / ${widget.photos.length}'),
      actions: [
        IconButton(
          tooltip: t('Download'),
          onPressed: _saving ? null : _download,
          icon: _saving
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.download_rounded),
        ),
      ],
    ),
    body: Stack(
      children: [
        PageView.builder(
          controller: _page,
          itemCount: widget.photos.length,
          onPageChanged: (i) => setState(() => _at = i),
          itemBuilder: (_, i) => InteractiveViewer(
            maxScale: 4,
            child: Center(
              child: Hero(
                tag: widget.photos[i],
                child: Image.network(widget.photos[i], fit: BoxFit.contain),
              ),
            ),
          ),
        ),
        if (widget.photos.length > 1) ...[
          if (_at > 0)
            Align(
              alignment: Alignment.centerLeft,
              child: _arrow(Icons.chevron_left_rounded, () => _go(-1)),
            ),
          if (_at < widget.photos.length - 1)
            Align(
              alignment: Alignment.centerRight,
              child: _arrow(Icons.chevron_right_rounded, () => _go(1)),
            ),
        ],
      ],
    ),
  );

  Widget _arrow(IconData icon, VoidCallback onTap) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: IconButton.filled(
      style: IconButton.styleFrom(
        backgroundColor: Colors.white24,
        foregroundColor: Colors.white,
      ),
      onPressed: onTap,
      icon: Icon(icon, size: 30),
    ),
  );
}

/// A video in the gallery: YouTube thumbnail or a saffron tile, a play button and the title.
/// Opens in the phone's video player or the YouTube app.
class _VideoTile extends StatelessWidget {
  const _VideoTile({required this.video});
  final Json video;

  @override
  Widget build(BuildContext context) {
    final thumb = video['thumb_url'] as String?;
    final url = video['url'] as String?;
    final title = video['title'] as String?;
    return GestureDetector(
      onTap: url == null ? null : () => openLink(url),
      child: SizedBox(
        width: 200,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: SizedBox(
                height: 108,
                width: 200,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (thumb != null)
                      Image.network(
                        thumb,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const _VideoBg(),
                      )
                    else
                      const _VideoBg(),
                    Container(color: Colors.black.withValues(alpha: 0.18)),
                    Center(
                      child: Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.92),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.play_arrow_rounded,
                          size: 32,
                          color: AppColors.saffronDeep,
                        ),
                      ),
                    ),
                    if (video['kind'] == 'youtube')
                      Positioned(
                        left: 8,
                        top: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFE62117),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'YouTube',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: AppText.xs,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              title?.isNotEmpty == true ? title! : t('Video'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

class _VideoBg extends StatelessWidget {
  const _VideoBg();

  @override
  Widget build(BuildContext context) => const DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        colors: [Color(0xFFF59A4C), AppColors.saffronDeep],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
    ),
    child: Align(
      alignment: Alignment(0.8, 0.8),
      child: Icon(Icons.movie_rounded, color: Colors.white54, size: 28),
    ),
  );
}

/// Tourist places: the nearest one as a big photo card, then the rest. Filter by kind of place
/// (the tags), sort nearest first or A–Z, and open directions straight from a card.
class TouristPlaces extends StatefulWidget {
  const TouristPlaces({super.key, required this.items, required this.onOpen});
  final List<Json> items;
  final void Function(Json) onOpen;

  @override
  State<TouristPlaces> createState() => _TouristPlacesState();
}

class _TouristPlacesState extends State<TouristPlaces> {
  String? _tag;
  bool _az = false;

  static const _gold = Color(0xFFF5B83D);

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final tags = <String>{
      for (final i in items) ...((i['tags'] as List?) ?? []).cast<String>(),
    }.toList();
    final list =
        items
            .where(
              (i) =>
                  _tag == null ||
                  ((i['tags'] as List?) ?? []).cast<String>().contains(_tag),
            )
            .toList()
          ..sort(
            (a, b) => _az
                ? (a['title'] as String).compareTo(b['title'] as String)
                : ((a['distance_km'] as num?) ?? 1e9).compareTo(
                    (b['distance_km'] as num?) ?? 1e9,
                  ),
          );

    Widget chip(String label, bool on, VoidCallback tap) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: on,
        onSelected: (_) => tap(),
        selectedColor: _gold,
        labelStyle: TextStyle(
          fontWeight: FontWeight.w700,
          color: on ? Colors.white : AppColors.ink,
        ),
        showCheckmark: false,
        shape: const StadiumBorder(),
        side: BorderSide(color: on ? _gold : AppColors.line),
        backgroundColor: Colors.white,
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              chip(
                '${t('All')} · ${items.length}',
                _tag == null,
                () => setState(() => _tag = null),
              ),
              for (final tg in tags)
                chip(tg, _tag == tg, () => setState(() => _tag = tg)),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                _az ? t('A–Z') : t('Nearest first'),
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  color: AppColors.muted,
                  fontSize: AppText.small,
                ),
              ),
            ),
            SegmentedButton<bool>(
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                selectedBackgroundColor: _gold,
                selectedForegroundColor: Colors.white,
                visualDensity: VisualDensity.compact,
              ),
              segments: [
                ButtonSegment(
                  value: false,
                  icon: const Icon(Icons.near_me_rounded, size: 18),
                  label: Text(t('Near')),
                ),
                ButtonSegment(
                  value: true,
                  icon: const Icon(Icons.sort_by_alpha_rounded, size: 18),
                  label: Text(t('A–Z')),
                ),
              ],
              selected: {_az},
              onSelectionChanged: (v) => setState(() => _az = v.first),
            ),
          ],
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < list.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: FadeSlideIn(
              index: i < 8 ? i : 8,
              child: _TouristCard(
                item: list[i],
                hero: i == 0 && !_az && list[i]['distance_km'] != null,
                onOpen: () => widget.onOpen(list[i]),
              ),
            ),
          ),
      ],
    );
  }
}

class _TouristCard extends StatelessWidget {
  const _TouristCard({
    required this.item,
    required this.hero,
    required this.onOpen,
  });
  final Json item;
  final bool hero;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final photos = ((item['photo_urls'] as List?) ?? []).cast<String>();
    final km = item['distance_km'] as num?;
    final tags = ((item['tags'] as List?) ?? []).cast<String>();
    final directions = (item['directions_url'] ?? item['map_url']) as String?;
    Widget fact(IconData icon, String text) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF6E3),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: const Color(0xFF8A5A00)),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: AppText.label,
                fontWeight: FontWeight.w600,
                color: Color(0xFF6B4700),
              ),
            ),
          ),
        ],
      ),
    );
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(26),
      clipBehavior: Clip.antiAlias,
      elevation: 0,
      child: InkWell(
        onTap: onOpen,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 190,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (photos.isNotEmpty)
                    Image.network(
                      photos.first,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) =>
                          const ColoredBox(color: Color(0xFFF5B83D)),
                    )
                  else
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [Color(0xFFF5B83D), Color(0xFFC07F00)],
                        ),
                      ),
                      child: Center(
                        child: Icon(
                          Icons.temple_hindu_rounded,
                          size: 64,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [0.35, 1],
                        colors: [Colors.transparent, Color(0xC7140C00)],
                      ),
                    ),
                  ),
                  if (km != null)
                    Positioned(
                      left: 12,
                      top: 12,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.94),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.route_rounded,
                              size: 14,
                              color: Color(0xFF8A5A00),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '$km km',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF8A5A00),
                                fontSize: AppText.label,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (photos.length > 1)
                    Positioned(
                      right: 12,
                      top: 12,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black45,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          '📷 ${photos.length}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: AppText.label,
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: 14,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (hero)
                          Text(
                            t('NEAREST TO THE VENUE'),
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: AppText.xs,
                              letterSpacing: 1.1,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        Text(
                          item['title'] as String? ?? '',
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
                        if (item['subtitle'] != null)
                          Text(
                            item['subtitle'] as String,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: AppText.small,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (item['travel_time'] != null)
                        fact(Icons.schedule_rounded, '${item['travel_time']}'),
                      if (item['timings'] != null)
                        fact(
                          Icons.door_front_door_outlined,
                          '${item['timings']}',
                        ),
                      if (item['landmark'] != null)
                        fact(
                          Icons.confirmation_number_outlined,
                          '${item['landmark']}',
                        ),
                    ],
                  ),
                  if (tags.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final tg in tags.take(4))
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: const Color(0xFFF5D58E),
                                width: 1.5,
                              ),
                            ),
                            child: Text(
                              tg,
                              style: const TextStyle(
                                color: Color(0xFFC07F00),
                                fontWeight: FontWeight.w700,
                                fontSize: AppText.label,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      if (directions != null) ...[
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFFC07F00),
                              minimumSize: const Size(0, 44),
                              shape: const StadiumBorder(),
                            ),
                            onPressed: () => openUrl(directions),
                            icon: const Icon(
                              Icons.directions_rounded,
                              size: 20,
                            ),
                            label: Text(t('Directions')),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 44),
                            shape: const StadiumBorder(),
                            foregroundColor: AppColors.ink,
                            side: const BorderSide(color: AppColors.line),
                          ),
                          onPressed: onOpen,
                          child: Text(t('Details')),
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

/// The exhibition as a story: our journey on a timeline, a tribute wall for the karyakartas who
/// gave their lives, then the stalls and displays in the hall.
class ExhibitionView extends StatefulWidget {
  const ExhibitionView({super.key, required this.items, required this.onOpen});
  final List<Json> items;
  final ValueChanged<Json> onOpen;

  @override
  State<ExhibitionView> createState() => _ExhibitionViewState();
}

class _ExhibitionViewState extends State<ExhibitionView> {
  // Jump buttons at the top scroll to each part.
  final _timelineKey = GlobalKey();
  final _martyrsKey = GlobalKey();
  final _showcaseKey = GlobalKey();

  List<Json> get items => widget.items;
  ValueChanged<Json> get onOpen => widget.onOpen;

  void _jump(GlobalKey k) {
    final c = k.currentContext;
    if (c != null) {
      Scrollable.ensureVisible(
        c,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
        alignment: 0.02,
      );
    }
  }

  Widget _jumpChip(String label, GlobalKey k) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: ActionChip(
      label: Text(label),
      onPressed: () => _jump(k),
      backgroundColor: Colors.white,
      shape: const StadiumBorder(),
      side: const BorderSide(color: AppColors.line),
      labelStyle: const TextStyle(
        fontWeight: FontWeight.w700,
        color: AppColors.ink,
      ),
    ),
  );

  static const _pink = Color(0xFFB72F72);
  static const _gold = Color(0xFFF5B83D);

  static int _year(Json i) =>
      int.tryParse(
        RegExp(r'\d{3,4}').firstMatch('${i['region'] ?? ''}')?.group(0) ?? '',
      ) ??
      9999;

  Widget _head(String small, String title, {String? text, bool dark = false}) =>
      Column(
        crossAxisAlignment: dark
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        children: [
          Text(
            small,
            textAlign: dark ? TextAlign.center : TextAlign.start,
            style: TextStyle(
              color: dark ? _gold : _pink,
              fontWeight: FontWeight.w800,
              fontSize: AppText.xs,
              letterSpacing: 1.1,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            title,
            textAlign: dark ? TextAlign.center : TextAlign.start,
            style: TextStyle(
              fontFamily: 'Anek',
              fontSize: AppText.page,
              fontWeight: FontWeight.w800,
              height: 1.1,
              color: dark ? Colors.white : AppColors.ink,
            ),
          ),
          if (text != null) ...[
            const SizedBox(height: 6),
            Text(
              text,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xBFF6E9D8), height: 1.45),
            ),
          ],
        ],
      );

  @override
  Widget build(BuildContext context) {
    final timeline = items.where((i) => i['variant'] == 'timeline').toList();
    // A stable sort: same year keeps the order set in the admin panel.
    final order = {
      for (var n = 0; n < timeline.length; n++) timeline[n]['id']: n,
    };
    timeline.sort((a, b) {
      final c = _year(a).compareTo(_year(b));
      return c != 0 ? c : order[a['id']]!.compareTo(order[b['id']]!);
    });
    final martyrs = items.where((i) => i['variant'] == 'martyr').toList();
    final showcase = items
        .where((i) => i['variant'] == null || i['variant'] == 'showcase')
        .toList();

    final parts = [
      if (timeline.isNotEmpty)
        ('📜 ${t('Our journey')} · ${timeline.length}', _timelineKey),
      if (martyrs.isNotEmpty)
        ('🪔 ${t('Amar balidani')} · ${martyrs.length}', _martyrsKey),
      if (showcase.isNotEmpty)
        ('🖼 ${t('Showcase')} · ${showcase.length}', _showcaseKey),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (parts.length > 1) ...[
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [for (final p in parts) _jumpChip(p.$1, p.$2)],
            ),
          ),
          const SizedBox(height: 18),
        ],
        if (timeline.isNotEmpty) ...[
          SizedBox(key: _timelineKey, height: 0),
          _head(
            t('OUR JOURNEY · इतिहास'),
            appLang.value == 'en'
                ? 'From ${timeline.first['region']} to today'
                : '${timeline.first['region']} ${t('to today')}',
          ),
          const SizedBox(height: 18),
          for (var i = 0; i < timeline.length; i++)
            FadeSlideIn(
              index: i < 8 ? i : 8,
              child: _milestone(timeline[i], last: i == timeline.length - 1),
            ),
          const SizedBox(height: 30),
        ],
        if (martyrs.isNotEmpty) ...[
          Container(
            key: _martyrsKey,
            padding: const EdgeInsets.fromLTRB(16, 26, 16, 24),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              gradient: const RadialGradient(
                center: Alignment.topCenter,
                radius: 1.4,
                colors: [Color(0xFF3A2516), Color(0xFF140D08)],
              ),
            ),
            child: Column(
              children: [
                _head(
                  t('THEY GAVE THEIR LIVES · अमर बलिदानी'),
                  t('We remember'),
                  text: t(
                    'Karyakartas who gave everything for the nation and for students.',
                  ),
                  dark: true,
                ),
                const SizedBox(height: 22),
                LayoutBuilder(
                  builder: (_, c) {
                    final w = (c.maxWidth - 12) / 2;
                    return Wrap(
                      spacing: 12,
                      runSpacing: 22,
                      children: [
                        for (final m in martyrs)
                          SizedBox(width: w, child: _martyr(m)),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 30),
        ],
        if (showcase.isNotEmpty) ...[
          SizedBox(key: _showcaseKey, height: 0),
          _head(t('IN THE HALL · प्रदर्शनी'), t('Showcase')),
          const SizedBox(height: 14),
          ExhibitCarousel(items: showcase, onOpen: onOpen),
        ],
      ],
    );
  }

  Widget _milestone(Json it, {required bool last}) {
    final photos = ((it['photo_urls'] as List?) ?? []).cast<String>();
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 26,
            child: Stack(
              alignment: Alignment.topCenter,
              children: [
                Positioned(
                  top: 0,
                  bottom: last ? null : 0,
                  height: last ? 30 : null,
                  child: Container(
                    width: 3,
                    color: _pink.withValues(alpha: 0.45),
                  ),
                ),
                Positioned(
                  top: 22,
                  child: Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      border: Border.all(color: _pink, width: 4),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Material(
                color: Colors.white,
                borderRadius: BorderRadius.circular(22),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => onOpen(it),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${it['region'] ?? ''}',
                          style: const TextStyle(
                            fontFamily: 'Anek',
                            color: _pink,
                            fontSize: AppText.large,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (photos.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: AspectRatio(
                              aspectRatio: 16 / 9,
                              child: Image.network(
                                photos.first,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) =>
                                    const ColoredBox(color: Color(0xFFFDEEF6)),
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        Text(
                          it['title'] as String? ?? '',
                          style: const TextStyle(
                            fontSize: AppText.title,
                            fontWeight: FontWeight.w800,
                            height: 1.25,
                          ),
                        ),
                        if (it['subtitle'] != null) ...[
                          const SizedBox(height: 3),
                          Text(
                            it['subtitle'] as String,
                            style: const TextStyle(color: AppColors.muted),
                          ),
                        ],
                        if (it['description'] != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            it['description'] as String,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.muted,
                              height: 1.45,
                              fontSize: AppText.small,
                            ),
                          ),
                        ],
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Text(
                              t('Read more'),
                              style: const TextStyle(
                                color: _pink,
                                fontWeight: FontWeight.w800,
                                fontSize: AppText.small,
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Icon(
                              Icons.arrow_forward_rounded,
                              size: 16,
                              color: _pink,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _martyr(Json m) {
    final photos = ((m['photo_urls'] as List?) ?? []).cast<String>();
    final name = (m['title'] as String? ?? '').trim();
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => onOpen(m),
      child: Column(
        children: [
          SizedBox(
            width: 108,
            height: 108,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      colors: [_gold, Color(0xFF8A5A00)],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: _gold.withValues(alpha: 0.18),
                        spreadRadius: 5,
                      ),
                    ],
                  ),
                  child: ClipOval(
                    child: SizedBox.expand(
                      child: photos.isNotEmpty
                          ? ColorFiltered(
                              colorFilter: const ColorFilter.matrix(<double>[
                                0.33,
                                0.59,
                                0.11,
                                0,
                                0,
                                0.30,
                                0.55,
                                0.10,
                                0,
                                0,
                                0.26,
                                0.48,
                                0.09,
                                0,
                                0,
                                0,
                                0,
                                0,
                                1,
                                0,
                              ]),
                              child: Image.network(
                                photos.first,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) =>
                                    const ColoredBox(color: Color(0xFF2A1C12)),
                              ),
                            )
                          : ColoredBox(
                              color: const Color(0xFF2A1C12),
                              child: Center(
                                child: Text(
                                  name.isEmpty ? '' : name[0],
                                  style: const TextStyle(
                                    color: _gold,
                                    fontSize: 40,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                    ),
                  ),
                ),
                Positioned(
                  right: -2,
                  bottom: 0,
                  child: Container(
                    width: 32,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: const Color(0xFF140D08),
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: _gold.withValues(alpha: 0.55),
                          blurRadius: 14,
                        ),
                      ],
                    ),
                    child: const Text(
                      '🪔',
                      style: TextStyle(fontSize: AppText.body),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            name,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: AppText.body,
            ),
          ),
          if (m['region'] != null)
            Text(
              '${m['region']}',
              style: const TextStyle(
                color: _gold,
                fontWeight: FontWeight.w700,
                fontSize: AppText.label,
              ),
            ),
          if (m['subtitle'] != null) ...[
            const SizedBox(height: 3),
            Text(
              m['subtitle'] as String,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xB3F6E9D8),
                fontSize: AppText.label,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Sanchalan Samiti: the main team, all in equal portrait cards, two to a row, in the admin's order.
class SamitiList extends StatelessWidget {
  const SamitiList({super.key, required this.items});
  final List<Json> items;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < items.length; i += 2)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: _SamitiTile(item: items[i])),
                  const SizedBox(width: 12),
                  Expanded(
                    child: i + 1 < items.length
                        ? _SamitiTile(item: items[i + 1])
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

String? _samitiPhone(Json item) {
  final c = ((item['contacts'] as List?) ?? []).cast<Json>();
  final p = c.isEmpty ? null : c.first['phone'] as String?;
  return p == null || p.trim().isEmpty ? null : p;
}

/// A round portrait with a saffron ring; the first letter when there is no photo.
class _SamitiPhoto extends StatelessWidget {
  const _SamitiPhoto({required this.item, required this.size});
  final Json item;
  final double size;

  @override
  Widget build(BuildContext context) {
    final k = kindOf('samiti');
    final photos = ((item['photo_urls'] as List?) ?? []).cast<String>();
    final name = ((item['title'] ?? '') as String).trim();
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(shape: BoxShape.circle, gradient: k.gradient),
      child: Container(
        padding: const EdgeInsets.all(2.5),
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white,
        ),
        child: ClipOval(
          child: photos.isNotEmpty
              ? Image.network(photos.first, fit: BoxFit.cover)
              : Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        k.a.withValues(alpha: 0.18),
                        k.b.withValues(alpha: 0.10),
                      ],
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    name.isEmpty ? '?' : name[0].toUpperCase(),
                    style: TextStyle(
                      fontFamily: 'Anek',
                      fontSize: size * 0.38,
                      fontWeight: FontWeight.w800,
                      color: k.b,
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

/// The responsibility, as a small badge.
class _SamitiRole extends StatelessWidget {
  const _SamitiRole(this.role);
  final String role;

  @override
  Widget build(BuildContext context) {
    final k = kindOf('samiti');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: k.a.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        role,
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: AppText.xs,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.3,
          color: k.b,
          height: 1.2,
        ),
      ),
    );
  }
}

/// One person: a portrait card in the grid.
class _SamitiTile extends StatelessWidget {
  const _SamitiTile({required this.item});
  final Json item;

  @override
  Widget build(BuildContext context) {
    final k = kindOf('samiti');
    final phone = _samitiPhone(item);
    final role = (item['subtitle'] ?? '') as String;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: k.a.withValues(alpha: 0.18)),
      ),
      child: Column(
        children: [
          _SamitiPhoto(item: item, size: 78),
          const SizedBox(height: 10),
          Text(
            (item['title'] ?? '') as String,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: 'Anek',
              fontSize: AppText.body,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
              height: 1.15,
            ),
          ),
          const SizedBox(height: 6),
          if (role.isNotEmpty) _SamitiRole(role),
          const Spacer(),
          if (phone != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: k.b,
                    side: BorderSide(color: k.a.withValues(alpha: 0.5)),
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                  onPressed: () => callNumber(phone),
                  icon: const Icon(Icons.call_rounded, size: 16),
                  label: Text(t('Call')),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The Food menu, day by day: pick a day, see breakfast, lunch, snacks and dinner with their
/// time, place and dishes. Opens on today during the conference.
class FoodMenu extends StatefulWidget {
  const FoodMenu({super.key, required this.meals});
  final List<Json> meals;

  @override
  State<FoodMenu> createState() => _FoodMenuState();
}

class _FoodMenuState extends State<FoodMenu> {
  late final List<String> _days;
  late String _day;

  static String _key(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

  @override
  void initState() {
    super.initState();
    _days = {
      for (final m in widget.meals)
        _key(_GuideSectionScreenState._ist(m['starts_at'] as String)),
    }.toList()..sort();
    final today = _key(
      DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30)),
    );
    _day = _days.contains(today) ? today : _days.first;
  }

  @override
  Widget build(BuildContext context) {
    final meals = widget.meals
        .where(
          (m) =>
              _key(_GuideSectionScreenState._ist(m['starts_at'] as String)) ==
              _day,
        )
        .toList();
    final dayNo = _days.indexOf(_day) + 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_days.length > 1) ...[
          SizedBox(
            height: 58,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _days.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final d = DateTime.parse(_days[i]);
                final on = _days[i] == _day;
                return InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => setState(() => _day = _days[i]),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: on ? _MenuCard.maroon : Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: on ? _MenuCard.maroon : const Color(0xFFE6E2DC),
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          t('Day {x}', {'x': '${i + 1}'}),
                          style: TextStyle(
                            fontSize: AppText.label,
                            fontWeight: FontWeight.w700,
                            color: on ? Colors.white70 : AppColors.muted,
                          ),
                        ),
                        Text(
                          DateFormat('EEE d MMM').format(d),
                          style: TextStyle(
                            fontSize: AppText.small,
                            fontWeight: FontWeight.w800,
                            color: on ? Colors.white : AppColors.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 14),
        ],
        _MenuCard(
          dayLabel: t('Day {x}', {'x': '$dayNo'}),
          date: DateFormat('EEEE, d MMMM').format(DateTime.parse(_day)),
          meals: meals,
        ),
        const SizedBox(height: 18),
      ],
    );
  }
}

/// One day's menu, made to look like a printed menu card: cream paper, a double border,
/// a heading per meal with its time and place, dishes in a dotted list.
class _MenuCard extends StatelessWidget {
  const _MenuCard({
    required this.dayLabel,
    required this.date,
    required this.meals,
  });
  final String dayLabel;
  final String date;
  final List<Json> meals;

  static const maroon = Color(0xFF7A1F1F);
  static const gold = Color(0xFFC08A2E);
  static const paper = Color(0xFFFFF8EC);

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: paper,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: gold, width: 1.4),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 14,
            offset: Offset(0, 5),
          ),
        ],
      ),
      padding: const EdgeInsets.all(6),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: gold.withValues(alpha: 0.55)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
        child: Column(
          children: [
            Text(
              t('Menu').toUpperCase(),
              style: const TextStyle(
                fontSize: AppText.small,
                letterSpacing: 4,
                fontWeight: FontWeight.w800,
                color: gold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              dayLabel,
              style: const TextStyle(
                fontSize: AppText.large,
                fontWeight: FontWeight.w800,
                color: maroon,
                height: 1.1,
              ),
            ),
            Text(
              date,
              style: const TextStyle(
                fontSize: AppText.small,
                fontWeight: FontWeight.w600,
                color: AppColors.muted,
              ),
            ),
            const SizedBox(height: 10),
            const _Ornament(),
            for (var i = 0; i < meals.length; i++) ...[
              _MealBlock(meal: meals[i]),
              if (i < meals.length - 1) const _Ornament(small: true),
            ],
            const SizedBox(height: 6),
          ],
        ),
      ),
    );
  }
}

class _Ornament extends StatelessWidget {
  const _Ornament({this.small = false});
  final bool small;

  @override
  Widget build(BuildContext context) {
    final line = Expanded(
      child: Container(height: 1, color: _MenuCard.gold.withValues(alpha: 0.5)),
    );
    return Padding(
      padding: EdgeInsets.symmetric(vertical: small ? 10 : 6),
      child: Row(
        children: [
          line,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                for (var n = 0; n < (small ? 1 : 3); n++)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Transform.rotate(
                      angle: math.pi / 4,
                      child: Container(
                        width: small ? 6 : (n == 1 ? 8 : 5),
                        height: small ? 6 : (n == 1 ? 8 : 5),
                        color: _MenuCard.gold,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          line,
        ],
      ),
    );
  }
}

class _MealBlock extends StatelessWidget {
  const _MealBlock({required this.meal});
  final Json meal;

  @override
  Widget build(BuildContext context) {
    final s = _GuideSectionScreenState._ist(meal['starts_at'] as String);
    final e = _GuideSectionScreenState._ist(meal['ends_at'] as String);
    final menu = ((meal['menu'] as List?) ?? []).cast<String>();
    final place = meal['place'] as String?;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        children: [
          Text(
            meal['name'] as String? ?? '',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: AppText.title,
              fontWeight: FontWeight.w800,
              color: _MenuCard.maroon,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '${_GuideSectionScreenState._hm(s)} – ${_GuideSectionScreenState._hm(e)}'
            '${place == null || place.isEmpty ? '' : '  ·  $place'}',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: AppText.label,
              fontWeight: FontWeight.w700,
              color: _MenuCard.gold,
            ),
          ),
          const SizedBox(height: 10),
          if (menu.isEmpty)
            Text(
              t('Menu will be shared soon'),
              style: const TextStyle(
                color: AppColors.muted,
                fontStyle: FontStyle.italic,
              ),
            )
          else
            for (final dish in menu)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Text(
                  dish,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: AppText.body,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

const _magRed = Color(0xFF9E1B32);

String _magDate(Json a, {bool long = false}) {
  final d = DateTime.tryParse(a['starts_at'] as String? ?? '')?.toLocal();
  if (d == null) return '';
  return DateFormat(long ? 'EEEE, d MMMM y' : 'd MMM y').format(d);
}

/// Chhatra Shakti: today's article big on top, earlier ones below. Tap to read.
class MagazineList extends StatelessWidget {
  const MagazineList({super.key, required this.items});
  final List<Json> items;

  void _read(BuildContext context, Json a) => Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => ArticleScreen(article: a)),
  );

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          t('Articles from Chhatra Shakti appear here every day.'),
          textAlign: TextAlign.center,
          style: const TextStyle(color: AppColors.muted),
        ),
      );
    }
    final top = items.first;
    final rest = items.skip(1).toList();
    final topPhotos = (top['photo_urls'] as List?)?.cast<String>() ?? const [];
    String excerpt(Json a, int n) {
      final s = (a['subtitle'] as String?)?.trim();
      if (s != null && s.isNotEmpty) return s;
      final d = ((a['description'] as String?) ?? '').trim();
      return d.length > n ? '${d.substring(0, n)}…' : d;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          clipBehavior: Clip.antiAlias,
          elevation: 0,
          child: InkWell(
            onTap: () => _read(context, top),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (topPhotos.isNotEmpty)
                  AspectRatio(
                    aspectRatio: 16 / 10,
                    child: Image.network(
                      topPhotos.first,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) =>
                          Container(color: const Color(0xFFF3E6E8)),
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
                              horizontal: 10,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: _magRed,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              t('Latest'),
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: AppText.xs,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _magDate(top),
                            style: const TextStyle(
                              color: _magRed,
                              fontWeight: FontWeight.w800,
                              fontSize: AppText.label,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        top['title'] as String? ?? '',
                        style: const TextStyle(
                          fontSize: AppText.section,
                          height: 1.25,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        excerpt(top, 180),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.muted,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Text(
                            t('Read article'),
                            style: const TextStyle(
                              color: _magRed,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.arrow_forward_rounded,
                            size: 18,
                            color: _magRed,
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
        if (rest.isNotEmpty) ...[
          const SizedBox(height: 22),
          Text(
            t('Earlier articles'),
            style: const TextStyle(
              fontSize: AppText.title,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 10),
          for (final a in rest)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Material(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => _read(context, a),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: SizedBox(
                            width: 96,
                            height: 84,
                            child: ((a['photo_urls'] as List?) ?? []).isEmpty
                                ? Container(
                                    decoration: const BoxDecoration(
                                      gradient: LinearGradient(
                                        colors: [Color(0xFFE8505B), _magRed],
                                      ),
                                    ),
                                    child: const Icon(
                                      Icons.auto_stories_rounded,
                                      color: Colors.white,
                                      size: 32,
                                    ),
                                  )
                                : Image.network(
                                    (a['photo_urls'] as List).first as String,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => Container(
                                      color: const Color(0xFFF3E6E8),
                                    ),
                                  ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _magDate(a),
                                style: const TextStyle(
                                  color: _magRed,
                                  fontWeight: FontWeight.w800,
                                  fontSize: AppText.label,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                a['title'] as String? ?? '',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: AppText.body,
                                  height: 1.25,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                excerpt(a, 90),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AppColors.muted,
                                  fontSize: AppText.small,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ],
    );
  }
}

/// One Chhatra Shakti article, laid out like a magazine page.
class ArticleScreen extends StatelessWidget {
  const ArticleScreen({super.key, required this.article});
  final Json article;

  @override
  Widget build(BuildContext context) {
    final photos = (article['photo_urls'] as List?)?.cast<String>() ?? const [];
    final sub = (article['subtitle'] as String?)?.trim() ?? '';
    void view(int i) => Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _PhotoViewer(photos: photos, start: i),
      ),
    );
    return Scaffold(
      backgroundColor: const Color(0xFFFFFDF8),
      appBar: AppBar(
        backgroundColor: const Color(0xFFFFFDF8),
        surfaceTintColor: const Color(0xFFFFFDF8),
        title: Text(
          tr('kind.magazine'),
          style: const TextStyle(
            color: _magRed,
            fontWeight: FontWeight.w800,
            fontSize: AppText.title,
          ),
        ),
        actions: [
          IconButton(
            tooltip: t('Share'),
            icon: const Icon(Icons.share_outlined),
            onPressed: () => SharePlus.instance.share(
              ShareParams(
                text:
                    '${article['title']}\n\n${(article['description'] as String? ?? '').trim()}\n\n— ${tr('kind.magazine')} · ABVP Connect',
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 6, 20, 40),
        children: [
          Container(
            padding: const EdgeInsets.only(bottom: 8),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: _magRed, width: 2)),
            ),
            child: Text(
              _magDate(article, long: true).toUpperCase(),
              style: const TextStyle(
                color: _magRed,
                fontWeight: FontWeight.w800,
                fontSize: AppText.label,
                letterSpacing: 0.6,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            article['title'] as String? ?? '',
            style: const TextStyle(
              fontSize: AppText.large,
              height: 1.22,
              fontWeight: FontWeight.w800,
            ),
          ),
          if (sub.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              sub,
              style: const TextStyle(
                fontSize: AppText.title,
                height: 1.4,
                color: Color(0xFF555555),
              ),
            ),
          ],
          if (photos.isNotEmpty) ...[
            const SizedBox(height: 16),
            GestureDetector(
              onTap: () => view(0),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.network(
                  photos.first,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) =>
                      Container(height: 200, color: const Color(0xFFF3E6E8)),
                ),
              ),
            ),
          ],
          const SizedBox(height: 18),
          SelectableText(
            (article['description'] as String? ?? '').trim(),
            style: const TextStyle(
              fontSize: AppText.title,
              height: 1.7,
              color: Color(0xFF222222),
            ),
          ),
          if (photos.length > 1) ...[
            const SizedBox(height: 20),
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 6,
              crossAxisSpacing: 6,
              children: [
                for (var i = 1; i < photos.length; i++)
                  GestureDetector(
                    onTap: () => view(i),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.network(
                        photos[i],
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) =>
                            Container(color: const Color(0xFFF3E6E8)),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
