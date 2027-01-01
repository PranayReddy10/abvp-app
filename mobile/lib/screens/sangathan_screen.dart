import 'package:flutter/material.dart';

import '../l10n.dart';
import '../state/session.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/loader.dart';
import '../widgets/motion.dart';
import 'feed_screen.dart' show MemberProfileScreen;
import 'dayitva_requests_screen.dart';

typedef Json = Map<String, dynamic>;

const _levels = {
  'national': 'Kendriya',
  'state': 'Prant',
  'vibhag': 'Vibhag',
  'district': 'Jila',
  'unit': 'Unit',
};

String _levelName(String? type) => t(_levels[type] ?? 'Area');

/// Sangathan: the dayitva team. Only karyakartas (and admins) can open it; it shows names,
/// photos and dayitva only, never phone numbers.
class SangathanScreen extends StatelessWidget {
  const SangathanScreen({super.key, required this.session});
  final Session session;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(t('Sangathan')),
      actions: [
        TextButton.icon(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => DayitvaRequestsScreen(session: session),
            ),
          ),
          icon: const Icon(Icons.edit_note_rounded),
          label: Text(t('Request a change')),
        ),
      ],
    ),
    body: Loader<Json>(
      load: () async =>
          (await session.api.get('/sangathan') as Map).cast<String, dynamic>(),
      builder: (context, d, reload) {
        final kendriya = (d['kendriya'] as Map?)?.cast<String, dynamic>();
        final home = ((d['home'] as List?) ?? const []).cast<Map>();
        return RefreshIndicator(
          onRefresh: reload,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
            children: [
              _Banner(term: d['term'] as String? ?? ''),
              const SizedBox(height: 16),
              for (final h in home) ...[
                _AreaTile(
                  name: h['name'] as String,
                  type: h['type'] as String?,
                  highlight: true,
                  onTap: () => _open(context, session, h['id'] as int),
                ),
                const SizedBox(height: 10),
              ],
              if (kendriya != null) _NodeBody(session: session, node: kendriya),
            ],
          ),
        );
      },
    ),
  );
}

void _open(BuildContext context, Session session, int id) => Navigator.push(
  context,
  MaterialPageRoute(
    builder: (_) => SangathanUnitScreen(session: session, id: id),
  ),
);

/// One level of the tree: its team, its teams (Social Media…), and the areas below it.
class SangathanUnitScreen extends StatelessWidget {
  const SangathanUnitScreen({
    super.key,
    required this.session,
    required this.id,
  });
  final Session session;
  final int id;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(t('Sangathan'))),
    body: Loader<Json>(
      load: () async => (await session.api.get('/sangathan/units/$id') as Map)
          .cast<String, dynamic>(),
      builder: (context, d, reload) {
        final trail = ((d['trail'] as List?) ?? const []).cast<Map>();
        return RefreshIndicator(
          onRefresh: reload,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
            children: [
              if (trail.length > 1)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    trail.map((x) => x['name']).join('  ›  '),
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              _NodeBody(session: session, node: d),
            ],
          ),
        );
      },
    ),
  );
}

class _NodeBody extends StatelessWidget {
  const _NodeBody({required this.session, required this.node});
  final Session session;
  final Json node;

  @override
  Widget build(BuildContext context) {
    final unit = (node['unit'] as Map).cast<String, dynamic>();
    final people = ((node['people'] as List?) ?? const []).cast<Map>();
    final teams = ((node['teams'] as List?) ?? const []).cast<Map>();
    final kids = ((node['children'] as List?) ?? const []).cast<Map>();
    final hi = appLang.value == 'hi';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Heading(
          icon: Icons.account_tree_rounded,
          title:
              '${_levelName(unit['type'] as String?)} ${t('team')} · ${unit['name']}',
        ),
        if (people.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              t('No dayitva added here yet.'),
              style: const TextStyle(color: AppColors.muted),
            ),
          )
        else
          _Grid(
            children: [
              for (final p in people)
                _PersonCard(
                  session: session,
                  p: p,
                  role:
                      (hi ? p['post_hi'] : null) as String? ??
                      p['post'] as String? ??
                      '',
                ),
            ],
          ),
        for (final tm in teams) ...[
          const SizedBox(height: 18),
          _Heading(
            icon: Icons.groups_rounded,
            title: '${(hi ? tm['name_hi'] : null) ?? tm['name']} ${t('team')}',
          ),
          _Grid(
            children: [
              for (final p in ((tm['people'] as List?) ?? const []).cast<Map>())
                _PersonCard(
                  session: session,
                  p: p,
                  role: p['role'] == 'head' ? t('Team head') : t('Team member'),
                ),
            ],
          ),
        ],
        if (kids.isNotEmpty) ...[
          const SizedBox(height: 22),
          _Heading(icon: Icons.location_city_rounded, title: t('Areas below')),
          for (final k in kids) ...[
            _AreaTile(
              name: k['name'] as String,
              type: k['type'] as String?,
              count: k['people'] as int? ?? 0,
              onTap: () => _open(context, session, k['id'] as int),
            ),
            const SizedBox(height: 8),
          ],
        ],
      ],
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.term});
  final String term;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(20),
      gradient: const LinearGradient(
        colors: [Color(0xFFFF8A3D), Color(0xFFE8590C)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
    ),
    child: Row(
      children: [
        const Icon(Icons.account_tree_rounded, color: Colors.white, size: 34),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                t('Sangathan'),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: AppText.section,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                '${t('Dayitva team')} · $term',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.9),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Heading extends StatelessWidget {
  const _Heading({required this.icon, required this.title});
  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      children: [
        Icon(icon, size: 20, color: AppColors.saffron),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              fontSize: AppText.body,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
        ),
      ],
    ),
  );
}

class _Grid extends StatelessWidget {
  const _Grid({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final w = (c.maxWidth - 10) / 2;
      return Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [for (final ch in children) SizedBox(width: w, child: ch)],
      );
    },
  );
}

class _PersonCard extends StatelessWidget {
  const _PersonCard({
    required this.session,
    required this.p,
    required this.role,
  });
  final Session session;
  final Map p;
  final String role;

  @override
  Widget build(BuildContext context) {
    final handle = (p['member_id'] ?? p['username']) as String?;
    return Pressable(
      onTap: handle == null
          ? null
          : () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) =>
                    MemberProfileScreen(session: session, memberId: handle),
              ),
            ),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 14, 10, 12),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.line),
          gradient: const LinearGradient(
            colors: [Colors.white, Color(0xFFFFF3E8)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: Column(
          children: [
            Initials(
              p['name'] as String? ?? '',
              size: 58,
              photoUrl: p['photo_url'] as String?,
            ),
            const SizedBox(height: 8),
            Text(
              p['name'] as String? ?? '',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: AppColors.saffronSoft,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                role,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: AppText.xs,
                  fontWeight: FontWeight.w700,
                  color: AppColors.saffronInk,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AreaTile extends StatelessWidget {
  const _AreaTile({
    required this.name,
    required this.type,
    required this.onTap,
    this.count,
    this.highlight = false,
  });
  final String name;
  final String? type;
  final int? count;
  final bool highlight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      decoration: BoxDecoration(
        color: highlight ? AppColors.saffronSoft : AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: highlight
              ? AppColors.saffron.withValues(alpha: 0.4)
              : AppColors.line,
        ),
      ),
      child: Row(
        children: [
          Icon(
            highlight ? Icons.star_rounded : Icons.place_outlined,
            color: AppColors.saffron,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink,
                  ),
                ),
                Text(
                  highlight
                      ? t('Your prant')
                      : (count != null && count! > 0
                            ? t('{n} with dayitva', {'n': '$count'})
                            : _levelName(type)),
                  style: const TextStyle(
                    fontSize: AppText.label,
                    color: AppColors.muted,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
        ],
      ),
    ),
  );
}
