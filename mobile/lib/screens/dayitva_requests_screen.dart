import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../l10n.dart';
import '../state/session.dart';
import '../theme.dart';
import '../widgets/form_kit.dart';
import '../widgets/loader.dart';

typedef _J = Map<String, dynamic>;

const _kinds = {
  'add': 'Add dayitva',
  'remove': 'Remove dayitva',
  'correction': 'Correction',
};

/// My dayitva requests: anyone can ask to add, remove or correct a dayitva; an admin decides.
class DayitvaRequestsScreen extends StatefulWidget {
  const DayitvaRequestsScreen({super.key, required this.session});
  final Session session;

  @override
  State<DayitvaRequestsScreen> createState() => _DayitvaRequestsScreenState();
}

class _DayitvaRequestsScreenState extends State<DayitvaRequestsScreen> {
  Key _k = UniqueKey();

  Future<void> _new() async {
    final done = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => NewDayitvaRequestScreen(session: widget.session),
      ),
    );
    if (done == true && mounted) {
      setState(() => _k = UniqueKey());
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(t('Request sent. An admin will look at it.'))),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(t('Dayitva requests'))),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _new,
      backgroundColor: AppColors.saffron,
      foregroundColor: Colors.white,
      icon: const Icon(Icons.add_rounded),
      label: Text(t('New request')),
    ),
    body: Loader<List>(
      key: _k,
      load: () async =>
          await widget.session.api.get('/sangathan/requests') as List,
      builder: (context, list, reload) => RefreshIndicator(
        onRefresh: reload,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.saffronSoft,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                t(
                  'Missed in the Sangathan list, or something is wrong? Ask here. An admin checks every request and you can see its status below.',
                ),
                style: const TextStyle(
                  color: AppColors.saffronInk,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 14),
            if (list.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 40),
                child: Center(
                  child: Text(
                    t('No requests yet.'),
                    style: const TextStyle(color: AppColors.muted),
                  ),
                ),
              ),
            for (final r in list.cast<Map>())
              _RequestCard(r.cast<String, dynamic>()),
          ],
        ),
      ),
    ),
  );
}

class _RequestCard extends StatelessWidget {
  const _RequestCard(this.r);
  final _J r;

  @override
  Widget build(BuildContext context) {
    final status = r['status'] as String? ?? 'pending';
    final (label, bg, fg, icon) = switch (status) {
      'approved' => (
        t('Approved'),
        const Color(0xFFE3F6EC),
        const Color(0xFF13804F),
        Icons.check_circle_rounded,
      ),
      'rejected' => (
        t('Not approved'),
        const Color(0xFFFDE8E8),
        const Color(0xFFB42318),
        Icons.cancel_rounded,
      ),
      _ => (
        t('Waiting'),
        const Color(0xFFFFF4DB),
        const Color(0xFF9A6700),
        Icons.schedule_rounded,
      ),
    };
    final person = r['person'] as Map?;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  t(_kinds[r['kind']] ?? 'Request'),
                  style: const TextStyle(
                    color: AppColors.muted,
                    fontWeight: FontWeight.w700,
                    fontSize: AppText.label,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 14, color: fg),
                    const SizedBox(width: 4),
                    Text(
                      label,
                      style: TextStyle(
                        color: fg,
                        fontWeight: FontWeight.w800,
                        fontSize: AppText.label,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            (r['summary'] as String?) ?? (r['note'] as String? ?? ''),
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: AppText.body,
              color: AppColors.ink,
            ),
          ),
          if (person != null && r['for_self'] != true)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                '${t('For')} ${person['name']}',
                style: const TextStyle(color: AppColors.muted),
              ),
            ),
          if (r['summary'] != null &&
              (r['note'] as String?)?.isNotEmpty == true)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '“${r['note']}”',
                style: const TextStyle(color: AppColors.inkSoft),
              ),
            ),
          if ((r['admin_note'] as String?)?.isNotEmpty == true)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '${t('Admin')}: ${r['admin_note']}',
                style: TextStyle(color: fg, fontWeight: FontWeight.w600),
              ),
            ),
        ],
      ),
    );
  }
}

/// Ask for a dayitva to be added, removed or corrected – for yourself or someone else.
class NewDayitvaRequestScreen extends StatefulWidget {
  const NewDayitvaRequestScreen({super.key, required this.session});
  final Session session;

  @override
  State<NewDayitvaRequestScreen> createState() =>
      _NewDayitvaRequestScreenState();
}

class _NewDayitvaRequestScreenState extends State<NewDayitvaRequestScreen> {
  String _kind = 'add';
  bool _self = true;
  final _member = TextEditingController();
  final _note = TextEditingController();
  bool _kendriya = false;
  int? _kendriyaId;
  // The area chain: prant, then optional deeper levels.
  final List<List<_J>> _levels = [];
  final List<int?> _picked = [];
  List<_J> _posts = [];
  List<_J> _teams = [];
  String? _what; // 'post:ID' or 'team:ID'
  String _role = 'member';
  List<_J> _dayitvas = [];
  int? _dayitva;
  String? _personName;
  bool _busy = false;
  String? _error;

  ApiClient get _api => widget.session.api;

  @override
  void initState() {
    super.initState();
    _loadUnits(null);
    _loadOptions();
  }

  @override
  void dispose() {
    _member.dispose();
    _note.dispose();
    super.dispose();
  }

  int? get _unitId {
    if (_kendriya) return _kendriyaId;
    for (var i = _picked.length - 1; i >= 0; i--) {
      if (_picked[i] != null) return _picked[i];
    }
    return null;
  }

  Future<void> _loadUnits(int? parent) async {
    try {
      final list = (await _api.get(
        parent == null ? '/org/units' : '/org/units?parent_id=$parent',
      ) as List).cast<Map>();
      if (!mounted) return;
      setState(() {
        if (list.isNotEmpty) {
          _levels.add(list.map((e) => e.cast<String, dynamic>()).toList());
          _picked.add(null);
        }
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _pick(int level, int? id) async {
    setState(() {
      _picked[level] = id;
      _levels.removeRange(level + 1, _levels.length);
      _picked.removeRange(level + 1, _picked.length);
      _what = null;
    });
    if (id != null) {
      final unit = _levels[level].firstWhere((u) => u['id'] == id);
      if ((unit['children_count'] as int? ?? 1) > 0) await _loadUnits(id);
    }
    await _loadOptions();
  }

  Future<void> _loadOptions() async {
    final id = _unitId;
    try {
      final d = (await _api.get(
        '/sangathan/request-options${id != null ? '?unit_id=$id' : ''}',
      ) as Map).cast<String, dynamic>();
      if (!mounted) return;
      setState(() {
        _kendriyaId ??= d['kendriya_id'] as int?;
        _posts = id == null && !_kendriya
            ? []
            : ((d['posts'] as List?) ?? [])
                  .cast<Map>()
                  .map((e) => e.cast<String, dynamic>())
                  .toList();
        _teams = ((d['teams'] as List?) ?? [])
            .cast<Map>()
            .map((e) => e.cast<String, dynamic>())
            .toList();
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _findDayitvas() async {
    final who = _self
        ? widget.session.me?.profile?.memberId
        : _member.text.trim();
    if (who == null || who.isEmpty) return;
    setState(() => _error = null);
    try {
      final d = (await _api.get(
        '/sangathan/request-options?member=${Uri.encodeQueryComponent(who)}',
      ) as Map).cast<String, dynamic>();
      if (!mounted) return;
      setState(() {
        _personName = (d['person'] as Map?)?['name'] as String?;
        _dayitvas = ((d['dayitvas'] as List?) ?? [])
            .cast<Map>()
            .map((e) => e.cast<String, dynamic>())
            .toList();
        _dayitva = null;
        if (d['person'] == null)
          _error = t('No member with that member number or username.');
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  bool get _ready => switch (_kind) {
    'add' =>
      _unitId != null &&
          _what != null &&
          (_self || _member.text.trim().isNotEmpty),
    'remove' => _dayitva != null,
    _ => _note.text.trim().isNotEmpty,
  };

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final parts = _what?.split(':');
      await _api.post('/sangathan/requests', {
        'kind': _kind,
        if (!_self) 'member': _member.text.trim(),
        if (_kind == 'add') 'org_unit_id': _unitId,
        if (_kind == 'add' && parts?[0] == 'post')
          'post_id': int.parse(parts![1]),
        if (_kind == 'add' && parts?[0] == 'team') ...{
          'team_id': int.parse(parts![1]),
          'team_role': _role,
        },
        if (_kind == 'remove') 'sangathan_member_id': _dayitva,
        if (_note.text.trim().isNotEmpty) 'note': _note.text.trim(),
      });
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickLevel(int i) async {
    final v = await showSearchPicker<int>(
      context: context,
      title: i == 0 ? t('Choose prant') : t('Below (optional)'),
      selected: _picked[i],
      items: [
        for (final u in _levels[i])
          PickItem(u['id'] as int, u['name'] as String),
      ],
    );
    if (v != null) await _pick(i, v);
  }

  Future<void> _pickWhat(String Function(_J) nameOf) async {
    final v = await showSearchPicker<String>(
      context: context,
      title: t('Choose dayitva'),
      selected: _what,
      items: [
        for (final p in _posts) PickItem('post:${p['id']}', nameOf(p)),
        for (final tm in _teams)
          PickItem(
            'team:${tm['id']}',
            '${nameOf(tm)} ${t('team')}',
            subtitle: t('Team'),
          ),
      ],
    );
    if (v != null) setState(() => _what = v);
  }

  String? _whatLabel(String Function(_J) nameOf) {
    final w = _what;
    if (w == null) return null;
    final id = int.parse(w.split(':')[1]);
    if (w.startsWith('post:')) {
      final p = _posts.where((x) => x['id'] == id).firstOrNull;
      return p == null ? null : nameOf(p);
    }
    final tm = _teams.where((x) => x['id'] == id).firstOrNull;
    return tm == null ? null : '${nameOf(tm)} ${t('team')}';
  }

  Widget _kindTile(
    String value,
    IconData icon,
    String title,
    String sub,
    Color c,
  ) {
    final on = _kind == value;
    return Expanded(
      child: Material(
        color: on ? c.withValues(alpha: 0.10) : AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: on ? c : AppColors.line,
            width: on ? 1.8 : 1.2,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => setState(() {
            _kind = value;
            _error = null;
          }),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 14, 10, 12),
            child: Column(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: on ? c : c.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(icon, color: on ? Colors.white : c, size: 22),
                ),
                const SizedBox(height: 8),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: on ? c : AppColors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  sub,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: AppText.xs,
                    color: AppColors.muted,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hi = appLang.value == 'hi';
    String nameOf(_J x) => ((hi ? x['name_hi'] : null) ?? x['name']) as String;
    return Scaffold(
      appBar: AppBar(title: Text(t('New request'))),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_error != null)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFDE8E8),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  _error!,
                  style: const TextStyle(
                    color: AppColors.bad,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            SizedBox(
              width: double.infinity,
              height: 54,
              child: FilledButton.icon(
                onPressed: _ready && !_busy ? _send : null,
                icon: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.send_rounded),
                label: Text(_busy ? t('Sending…') : t('Send request')),
              ),
            ),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 10),
            child: Text(
              t('What do you want?'),
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: AppText.body,
                color: AppColors.ink,
              ),
            ),
          ),
          Row(
            children: [
              _kindTile(
                'add',
                Icons.person_add_alt_1_rounded,
                t('Add'),
                t('Missing dayitva'),
                const Color(0xFFE8590C),
              ),
              const SizedBox(width: 8),
              _kindTile(
                'remove',
                Icons.person_remove_alt_1_rounded,
                t('Remove'),
                t('No longer holds it'),
                const Color(0xFFB42318),
              ),
              const SizedBox(width: 8),
              _kindTile(
                'correction',
                Icons.edit_note_rounded,
                t('Correction'),
                t('Something is wrong'),
                const Color(0xFF2557C7),
              ),
            ],
          ),
          const SizedBox(height: 16),
          FormCard(
            title: t('For whom?'),
            icon: Icons.person_rounded,
            children: [
              ChoicePills<bool>(
                expand: true,
                value: _self,
                options: [
                  Choice(true, t('Me')),
                  Choice(false, t('Someone else')),
                ],
                onChanged: (v) => setState(() {
                  _self = v;
                  _dayitvas = [];
                  _personName = null;
                }),
              ),
              if (!_self) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _member,
                  decoration: InputDecoration(
                    labelText: t('Member number or @username'),
                    helperText: t('They need to be on ABVP Connect.'),
                    prefixIcon: const Icon(Icons.badge_outlined),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ],
            ],
          ),
          if (_kind == 'add') ...[
            FormCard(
              title: t('Where?'),
              subtitle: t('Choose the prant, then go deeper only if needed.'),
              icon: Icons.place_rounded,
              color: const Color(0xFF13804F),
              children: [
                ChoicePills<bool>(
                  expand: true,
                  value: _kendriya,
                  options: [
                    Choice(false, t('Prant & below')),
                    Choice(true, t('Kendriya')),
                  ],
                  onChanged: (v) async {
                    setState(() {
                      _kendriya = v;
                      _what = null;
                    });
                    await _loadOptions();
                  },
                ),
                if (!_kendriya)
                  for (var i = 0; i < _levels.length; i++) ...[
                    const SizedBox(height: 12),
                    PickerField(
                      label: i == 0 ? t('Prant') : t('Below (optional)'),
                      icon: i == 0
                          ? Icons.map_outlined
                          : Icons.subdirectory_arrow_right_rounded,
                      placeholder: i == 0
                          ? t('Choose prant')
                          : t('— stop here —'),
                      value:
                          _levels[i]
                                  .where((u) => u['id'] == _picked[i])
                                  .firstOrNull?['name']
                              as String?,
                      onTap: () => _pickLevel(i),
                    ),
                    if (i > 0 && _picked[i] != null)
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: () => _pick(i, null),
                          child: Text(t('— stop here —')),
                        ),
                      ),
                  ],
              ],
            ),
            if (_unitId != null)
              FormCard(
                title: t('Dayitva'),
                icon: Icons.workspace_premium_rounded,
                color: const Color(0xFF6C3FC9),
                children: [
                  PickerField(
                    label: t('Choose dayitva'),
                    icon: Icons.account_tree_outlined,
                    placeholder: t('Choose dayitva'),
                    value: _whatLabel(nameOf),
                    onTap: () => _pickWhat(nameOf),
                  ),
                  if (_what?.startsWith('team:') == true) ...[
                    const SizedBox(height: 12),
                    ChoicePills<String>(
                      expand: true,
                      value: _role,
                      options: [
                        Choice('head', t('Team head')),
                        Choice('member', t('Team member')),
                      ],
                      onChanged: (v) => setState(() => _role = v),
                    ),
                  ],
                ],
              ),
          ],
          if (_kind == 'remove')
            FormCard(
              title: t('Which dayitva?'),
              icon: Icons.person_remove_alt_1_rounded,
              color: AppColors.bad,
              children: [
                OutlinedButton.icon(
                  onPressed: _findDayitvas,
                  icon: const Icon(Icons.search_rounded),
                  label: Text(t('Show current dayitvas')),
                ),
                if (_personName != null && _dayitvas.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      t('{name} has no dayitva this term.', {
                        'name': _personName!,
                      }),
                      style: const TextStyle(color: AppColors.muted),
                    ),
                  ),
                if (_dayitvas.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  ChoicePills<int>(
                    value: _dayitva,
                    options: [
                      for (final d in _dayitvas)
                        Choice(d['id'] as int, d['label'] as String),
                    ],
                    onChanged: (v) => setState(() => _dayitva = v),
                  ),
                ],
              ],
            ),
          FormCard(
            title: _kind == 'correction'
                ? t('What is wrong?')
                : t('Note for the admin (optional)'),
            icon: Icons.chat_bubble_outline_rounded,
            color: const Color(0xFF2557C7),
            children: [
              TextField(
                controller: _note,
                maxLines: 4,
                minLines: 3,
                maxLength: 500,
                decoration: InputDecoration(
                  hintText: _kind == 'correction'
                      ? t(
                          'e.g. My post should be Prant Sah Mantri, not Prant Mantri',
                        )
                      : t('e.g. Missed in the list'),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
