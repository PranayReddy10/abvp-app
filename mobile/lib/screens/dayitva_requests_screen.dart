import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../l10n.dart';
import '../state/session.dart';
import '../theme.dart';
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
                    fontSize: 12.5,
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
                        fontSize: 12,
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
              fontSize: 15.5,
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

  Widget _label(String s) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 8),
    child: Text(
      s,
      style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.ink),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final hi = appLang.value == 'hi';
    String nameOf(_J x) => ((hi ? x['name_hi'] : null) ?? x['name']) as String;
    return Scaffold(
      appBar: AppBar(title: Text(t('New request'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
        children: [
          _label(t('What do you want?')),
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: 'add', label: Text(t('Add'))),
              ButtonSegment(value: 'remove', label: Text(t('Remove'))),
              ButtonSegment(value: 'correction', label: Text(t('Correction'))),
            ],
            selected: {_kind},
            onSelectionChanged: (s) => setState(() {
              _kind = s.first;
              _error = null;
            }),
          ),
          _label(t('For whom?')),
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: true, label: Text(t('Me'))),
              ButtonSegment(value: false, label: Text(t('Someone else'))),
            ],
            selected: {_self},
            onSelectionChanged: (s) => setState(() {
              _self = s.first;
              _dayitvas = [];
              _personName = null;
            }),
          ),
          if (!_self) ...[
            const SizedBox(height: 10),
            TextField(
              controller: _member,
              decoration: InputDecoration(
                labelText: t('Member number or @username'),
                helperText: t('They need to be on ABVP Connect.'),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
          if (_kind == 'add') ...[
            _label(t('Where?')),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(t('Kendriya (national) dayitva')),
              value: _kendriya,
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
                DropdownButtonFormField<int?>(
                  key: ValueKey(
                    'lvl$i-${_levels[i].length}-${i == 0 ? 0 : _picked[i - 1]}',
                  ),
                  initialValue: _picked[i],
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: i == 0 ? t('Prant') : t('Below (optional)'),
                  ),
                  items: [
                    DropdownMenuItem<int?>(
                      value: null,
                      child: Text(
                        i == 0 ? t('Choose prant') : t('— stop here —'),
                      ),
                    ),
                    for (final u in _levels[i])
                      DropdownMenuItem<int?>(
                        value: u['id'] as int,
                        child: Text(u['name'] as String),
                      ),
                  ],
                  onChanged: (v) => _pick(i, v),
                ),
                const SizedBox(height: 10),
              ],
            if (_unitId != null) ...[
              _label(t('Dayitva')),
              DropdownButtonFormField<String>(
                key: ValueKey('what-$_unitId-${_posts.length}'),
                initialValue: _what,
                isExpanded: true,
                decoration: InputDecoration(labelText: t('Choose dayitva')),
                items: [
                  for (final p in _posts)
                    DropdownMenuItem(
                      value: 'post:${p['id']}',
                      child: Text(nameOf(p)),
                    ),
                  for (final tm in _teams)
                    DropdownMenuItem(
                      value: 'team:${tm['id']}',
                      child: Text('${nameOf(tm)} ${t('team')}'),
                    ),
                ],
                onChanged: (v) => setState(() => _what = v),
              ),
              if (_what?.startsWith('team:') == true) ...[
                const SizedBox(height: 10),
                SegmentedButton<String>(
                  segments: [
                    ButtonSegment(value: 'head', label: Text(t('Team head'))),
                    ButtonSegment(
                      value: 'member',
                      label: Text(t('Team member')),
                    ),
                  ],
                  selected: {_role},
                  onSelectionChanged: (s) => setState(() => _role = s.first),
                ),
              ],
            ],
          ],
          if (_kind == 'remove') ...[
            _label(t('Which dayitva?')),
            OutlinedButton.icon(
              onPressed: _findDayitvas,
              icon: const Icon(Icons.search_rounded),
              label: Text(t('Show current dayitvas')),
            ),
            if (_personName != null && _dayitvas.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  t('{name} has no dayitva this term.', {'name': _personName!}),
                  style: const TextStyle(color: AppColors.muted),
                ),
              ),
            RadioGroup<int>(
              groupValue: _dayitva,
              onChanged: (v) => setState(() => _dayitva = v),
              child: Column(
                children: [
                  for (final d in _dayitvas)
                    RadioListTile<int>(
                      contentPadding: EdgeInsets.zero,
                      value: d['id'] as int,
                      title: Text(d['label'] as String),
                    ),
                ],
              ),
            ),
          ],
          _label(
            _kind == 'correction'
                ? t('What is wrong?')
                : t('Note for the admin (optional)'),
          ),
          TextField(
            controller: _note,
            maxLines: 3,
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
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                _error!,
                style: const TextStyle(
                  color: Color(0xFFB42318),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          FilledButton(
            onPressed: _ready && !_busy ? _send : null,
            child: Text(_busy ? t('Sending…') : t('Send request')),
          ),
        ],
      ),
    );
  }
}
