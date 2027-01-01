import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../api/api_client.dart';
import '../../l10n.dart';
import '../../state/session.dart';
import '../../theme.dart';
import 'guide_sections.dart';
import 'guide_widgets.dart';

/// The whole conference place in one picture, with halls, food, stay, offices and help points
/// pinned on it. Pinch to zoom, drag to move, tap a pin to open the place.
class CampusMapScreen extends StatefulWidget {
  const CampusMapScreen({
    super.key,
    required this.session,
    required this.event,
    required this.map,
  });
  final Session session;
  final Json event;
  final Json map;

  @override
  State<CampusMapScreen> createState() => _CampusMapScreenState();
}

class _CampusMapScreenState extends State<CampusMapScreen> {
  final _view = TransformationController();
  String? _only;
  int? _hot;
  bool _opening = false;
  double _zoom = 1;
  bool _full = false; // map uses the whole screen, list hidden
  Size? _viewSize; // last viewport, to re-fit when it changes
  Offset _origin = Offset.zero; // where the map sits inside the viewport

  List<Json> get _allPins => (widget.map['pins'] as List).cast<Json>();
  List<Json> get _pins =>
      _allPins.where((p) => _only == null || p['kind'] == _only).toList();

  @override
  void initState() {
    super.initState();
    _view.addListener(() {
      final z = _view.value.getMaxScaleOnAxis();
      if ((z - _zoom).abs() > 0.05) setState(() => _zoom = z);
    });
  }

  @override
  void dispose() {
    _view.dispose();
    super.dispose();
  }

  Future<void> _open(Json pin) async {
    if (_opening) return;
    setState(() {
      _hot = pin['id'] as int;
      _opening = true;
    });
    try {
      final r = await widget.session.api.get(
        '/events/${widget.event['id']}/guide/${pin['kind']}',
      );
      final item = (r as List).cast<Json>().where((i) => i['id'] == pin['id']);
      if (!mounted || item.isEmpty) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => GuideItemScreen(
            session: widget.session,
            event: widget.event,
            item: item.first,
          ),
        ),
      );
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  /// Zoom in on a place picked from the list below the map.
  void _focus(Json pin, Size size) {
    final v = _viewSize ?? size;
    final z = math.max(2.6, _coverScale(v, size) * 1.6);
    final x = _origin.dx + (pin['x'] as num).toDouble() / 100 * size.width;
    final y = _origin.dy + (pin['y'] as num).toDouble() / 100 * size.height;
    _setView(v, z, Offset(x, y));
    setState(() => _hot = pin['id'] as int);
  }

  /// The zoom at which the map fills the whole viewport (no empty bands).
  double _coverScale(Size view, Size map) =>
      math.max(view.width / map.width, view.height / map.height);

  /// Zoom to [z] with [at] (in viewport units) in the middle, kept in bounds.
  void _setView(Size v, double z, Offset at) {
    final dx = (v.width / 2 - at.dx * z).clamp(v.width - v.width * z, 0.0);
    final dy = (v.height / 2 - at.dy * z).clamp(v.height - v.height * z, 0.0);
    _view.value = Matrix4.identity()
      ..setEntry(0, 0, z)
      ..setEntry(1, 1, z)
      ..setEntry(0, 3, dx)
      ..setEntry(1, 3, dy);
  }

  /// Start filled: a wide map on a phone opens big, and you slide sideways.
  void _fill(Size v, Size map) {
    _setView(v, _coverScale(v, map), Offset(v.width / 2, v.height / 2));
  }

  @override
  Widget build(BuildContext context) {
    final w = (widget.map['width'] as num?)?.toDouble();
    final h = (widget.map['height'] as num?)?.toDouble();
    final ratio = (w != null && h != null && h > 0) ? w / h : 16 / 10;
    final kinds = <String, (String, int)>{};
    for (final p in _allPins) {
      final k = p['kind'] as String;
      kinds[k] = (p['section'] as String? ?? k, (kinds[k]?.$2 ?? 0) + 1);
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(t('Campus map')),
        actions: [
          IconButton(
            tooltip: t('Show the whole map'),
            icon: const Icon(Icons.fit_screen_rounded),
            onPressed: () => _view.value = Matrix4.identity(),
          ),
          IconButton(
            tooltip: _full ? t('Exit full screen') : t('Full screen'),
            icon: Icon(
              _full ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
            ),
            onPressed: () => setState(() {
              _full = !_full;
              _viewSize = null; // re-fill for the new size
            }),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, box) {
          // The map area is most of the screen (all of it in full screen).
          // The picture is fitted inside it, then opened zoomed in to fill it,
          // so a wide layout drawing is big on a phone and you slide sideways.
          final viewH = _full
              ? box.maxHeight - 52
              : math.min(box.maxHeight * 0.66, box.maxWidth * 1.25);
          final view = Size(box.maxWidth, viewH);
          var mapW = view.width;
          var mapH = mapW / ratio;
          if (mapH > view.height) {
            mapH = view.height;
            mapW = mapH * ratio;
          }
          final size = Size(mapW, mapH);
          _origin = Offset((view.width - mapW) / 2, (view.height - mapH) / 2);
          if (_viewSize != view) {
            _viewSize = view;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _fill(view, size);
            });
          }

          return Column(
            children: [
              SizedBox(
                height: 52,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  children: [
                    _Filter(
                      label: '${t('All')} · ${_allPins.length}',
                      on: _only == null,
                      onTap: () => setState(() => _only = null),
                    ),
                    for (final e in kinds.entries)
                      _Filter(
                        label: '${e.value.$1} · ${e.value.$2}',
                        color: kindOf(e.key).b,
                        on: _only == e.key,
                        onTap: () => setState(
                          () => _only = _only == e.key ? null : e.key,
                        ),
                      ),
                  ],
                ),
              ),
              Container(
                width: double.infinity,
                height: view.height,
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: ClipRect(
                  child: InteractiveViewer(
                    transformationController: _view,
                    minScale: 1,
                    maxScale: 10,
                    child: SizedBox(
                      width: view.width,
                      height: view.height,
                      child: Stack(
                        children: [
                          Positioned(
                            left: _origin.dx,
                            top: _origin.dy,
                            width: mapW,
                            height: mapH,
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Positioned.fill(
                                  child: Image.network(
                                    widget.map['url'] as String,
                                    fit: BoxFit.fill,
                                    loadingBuilder: (_, child, p) => p == null
                                        ? child
                                        : const Center(
                                            child: CircularProgressIndicator(),
                                          ),
                                    errorBuilder: (_, _, _) => Center(
                                      child: Text(t('Could not load the map')),
                                    ),
                                  ),
                                ),
                                for (final p in _pins)
                                  _Pin(
                                    pin: p,
                                    size: size,
                                    zoom: _zoom,
                                    hot: _hot == p['id'],
                                    showLabel:
                                        _zoom >= 1.8 ||
                                        _pins.length <= 4 ||
                                        _hot == p['id'],
                                    onTap: () => _open(p),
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
              if (!_full) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                  child: Row(
                    children: [
                      Icon(
                        Icons.touch_app_rounded,
                        size: 16,
                        color: Theme.of(context).hintColor,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          t('Pinch to zoom · tap a pin to open the place'),
                          style: TextStyle(
                            fontSize: AppText.label,
                            color: Theme.of(context).hintColor,
                          ),
                        ),
                      ),
                      if (_opening)
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                    itemCount: _pins.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (_, i) {
                      final p = _pins[i];
                      final k = kindOf(p['kind'] as String);
                      final color = hexColor(p['color'] as String?) ?? k.b;
                      final sub = [
                        p['section'],
                        p['location'],
                      ].where((x) => x != null && '$x'.isNotEmpty).join(' · ');
                      return Material(
                        color: _hot == p['id']
                            ? AppColors.saffron.withValues(alpha: 0.1)
                            : Theme.of(context).colorScheme.surface,
                        borderRadius: BorderRadius.circular(14),
                        child: ListTile(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: BorderSide(
                              color: _hot == p['id']
                                  ? AppColors.saffron
                                  : Theme.of(context).dividerColor,
                            ),
                          ),
                          leading: CircleAvatar(
                            backgroundColor: color,
                            foregroundColor: Colors.white,
                            child: Icon(k.icon, size: 20),
                          ),
                          title: Text(
                            p['title'] as String,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: sub.isEmpty
                              ? null
                              : Text(
                                  sub,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                          trailing: IconButton(
                            tooltip: t('Open'),
                            icon: const Icon(Icons.chevron_right_rounded),
                            onPressed: () => _open(p),
                          ),
                          onTap: () => _focus(p, size),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _Pin extends StatelessWidget {
  const _Pin({
    required this.pin,
    required this.size,
    required this.zoom,
    required this.hot,
    required this.showLabel,
    required this.onTap,
  });
  final Json pin;
  final Size size;
  final double zoom;
  final bool hot;
  final bool showLabel;
  final VoidCallback onTap;

  static const _w = 160.0;
  static const _h = 64.0;

  @override
  Widget build(BuildContext context) {
    final k = kindOf(pin['kind'] as String);
    final color = hexColor(pin['color'] as String?) ?? k.b;
    final x = (pin['x'] as num).toDouble() / 100 * size.width;
    final y = (pin['y'] as num).toDouble() / 100 * size.height;

    // The pin keeps the same size on screen at any zoom; its tip sits on the spot.
    return Positioned(
      left: x - _w / 2,
      top: y - _h,
      width: _w,
      height: _h,
      child: Transform.scale(
        scale: 1 / zoom,
        alignment: Alignment.bottomCenter,
        child: GestureDetector(
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (showLabel)
                Container(
                  constraints: const BoxConstraints(maxWidth: _w),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xE014161F),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(
                    pin['title'] as String,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: AppText.xs,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              const SizedBox(height: 2),
              Icon(
                Icons.location_on_rounded,
                size: hot ? 40 : 34,
                color: color,
                shadows: const [Shadow(color: Colors.black45, blurRadius: 6)],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Filter extends StatelessWidget {
  const _Filter({
    required this.label,
    required this.on,
    required this.onTap,
    this.color,
  });
  final String label;
  final bool on;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        selected: on,
        onSelected: (_) => onTap(),
        avatar: color == null
            ? null
            : CircleAvatar(backgroundColor: color, radius: 5),
        label: Text(label),
        showCheckmark: false,
      ),
    );
  }
}

/// "See the whole conference place": opens the campus map (top of the Campus section).
class CampusMapCard extends StatelessWidget {
  const CampusMapCard({super.key, required this.map, required this.onOpen});
  final Json map;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final pins = (map['pins'] as List?)?.length ?? 0;
    return Material(
      color: Theme.of(context).colorScheme.surface,
      elevation: 2,
      shadowColor: Colors.black26,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // A big preview of the map, so the place is visible straight away.
            AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.network(
                    map['url'] as String,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Container(
                      color: AppColors.saffron.withValues(alpha: 0.12),
                      child: const Icon(
                        Icons.map_rounded,
                        size: 40,
                        color: AppColors.saffron,
                      ),
                    ),
                  ),
                  Positioned(
                    right: 10,
                    bottom: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.62),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.open_in_full_rounded,
                            size: 15,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            t('Open map'),
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: AppText.small,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 10, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          t('CAMPUS MAP'),
                          style: const TextStyle(
                            color: AppColors.saffron,
                            fontWeight: FontWeight.w800,
                            fontSize: AppText.xs,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          t('See the whole conference place'),
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: AppText.body,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          t('{n} places marked', {'n': pins}),
                          style: TextStyle(
                            fontSize: AppText.label,
                            color: Theme.of(context).hintColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
