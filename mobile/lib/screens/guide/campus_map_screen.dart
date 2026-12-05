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
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  /// Zoom in on a place picked from the list below the map.
  void _focus(Json pin, Size size) {
    const z = 2.6;
    final x = (pin['x'] as num).toDouble() / 100 * size.width;
    final y = (pin['y'] as num).toDouble() / 100 * size.height;
    final dx = (size.width / 2 - x * z).clamp(size.width - size.width * z, 0.0);
    final dy = (size.height / 2 - y * z).clamp(
      size.height - size.height * z,
      0.0,
    );
    _view.value = Matrix4.identity()
      ..setEntry(0, 0, z)
      ..setEntry(1, 1, z)
      ..setEntry(0, 3, dx)
      ..setEntry(1, 3, dy);
    setState(() => _hot = pin['id'] as int);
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
            icon: const Icon(Icons.zoom_out_map_rounded),
            onPressed: () => _view.value = Matrix4.identity(),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, box) {
          // The picture fills the width; very tall maps are capped so the list stays in view.
          final maxH = box.maxHeight * 0.62;
          var mapW = box.maxWidth;
          var mapH = mapW / ratio;
          if (mapH > maxH) {
            mapH = maxH;
            mapW = mapH * ratio;
          }
          final size = Size(mapW, mapH);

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
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                alignment: Alignment.center,
                child: SizedBox(
                  width: mapW,
                  height: mapH,
                  child: ClipRect(
                    child: InteractiveViewer(
                      transformationController: _view,
                      minScale: 1,
                      maxScale: 6,
                      child: SizedBox(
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
                    ),
                  ),
                ),
              ),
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
                          fontSize: 12.5,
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
                      fontSize: 11,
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
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: SizedBox(
                  width: 92,
                  height: 66,
                  child: Image.network(
                    map['url'] as String,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Container(
                      color: AppColors.saffron.withValues(alpha: 0.12),
                      child: const Icon(
                        Icons.map_rounded,
                        color: AppColors.saffron,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t('CAMPUS MAP'),
                      style: const TextStyle(
                        color: AppColors.saffron,
                        fontWeight: FontWeight.w800,
                        fontSize: 11.5,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      t('See the whole conference place'),
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      t('{n} places marked', {'n': pins}),
                      style: TextStyle(
                        fontSize: 12.5,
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
      ),
    );
  }
}
