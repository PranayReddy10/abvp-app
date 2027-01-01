import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../l10n.dart';
import '../state/session.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/form_kit.dart';

/// "My ABVP journey": anyone – a current karyakarta, a former karyakarta or a
/// well-wisher – tells since when they are with ABVP, which responsibilities
/// they held, and what they do now. Saved with PUT /me/journey.
class JourneyScreen extends StatefulWidget {
  const JourneyScreen({super.key, required this.session});
  final Session session;

  @override
  State<JourneyScreen> createState() => _JourneyScreenState();
}

class _Role {
  _Role({String? title, this.level, String? place, this.from, this.to})
    : title = TextEditingController(text: title ?? ''),
      place = TextEditingController(text: place ?? '');
  final TextEditingController title;
  final TextEditingController place;
  String? level;
  int? from;
  int? to;

  Map<String, dynamic> toJson() => {
    'title': title.text.trim(),
    'level': level,
    'place': place.text.trim().isEmpty ? null : place.text.trim(),
    'from': from,
    'to': to,
  };

  void dispose() {
    title.dispose();
    place.dispose();
  }
}

class _JourneyScreenState extends State<JourneyScreen> {
  final _form = GlobalKey<FormState>();
  String? _status;
  int? _joined;
  final _joinedPlace = TextEditingController();
  final List<_Role> _roles = [];
  String? _now;
  final _nowDetails = TextEditingController();
  final _nowCity = TextEditingController();
  final Set<String> _help = {};
  final _note = TextEditingController();
  bool _busy = false;
  String? _error;
  bool _had = false;

  static final int _thisYear = DateTime.now().year;

  @override
  void initState() {
    super.initState();
    final j = (widget.session.me?.json['profile'] as Map?)?['journey'] as Map?;
    if (j == null) return;
    _had = true;
    _status = j['status'] as String?;
    _joined = j['joined_year'] as int?;
    _joinedPlace.text = j['joined_place'] as String? ?? '';
    for (final r in (j['roles'] as List? ?? const [])) {
      final m = r as Map;
      _roles.add(
        _Role(
          title: m['title'] as String?,
          level: m['level'] as String?,
          place: m['place'] as String?,
          from: m['from'] as int?,
          to: m['to'] as int?,
        ),
      );
    }
    _now = j['now_doing'] as String?;
    _nowDetails.text = j['now_details'] as String? ?? '';
    _nowCity.text = j['now_city'] as String? ?? '';
    _help.addAll(((j['can_help'] as List?) ?? const []).cast<String>());
    _note.text = j['note'] as String? ?? '';
  }

  @override
  void dispose() {
    for (final r in _roles) {
      r.dispose();
    }
    _joinedPlace.dispose();
    _nowDetails.dispose();
    _nowCity.dispose();
    _note.dispose();
    super.dispose();
  }

  Map<String, String> get _levels => {
    'unit': t('Unit / college'),
    'nagar': t('Nagar'),
    'district': t('District'),
    'vibhag': t('Vibhag'),
    'prant': t('Prant'),
    'kshetra': t('Kshetra'),
    'national': t('National'),
    'other': t('Other'),
  };

  Future<int?> _pickYear(String title, int? current, {int? min}) =>
      showSearchPicker<int>(
        context: context,
        title: title,
        searchHint: t('Type a year'),
        selected: current,
        items: [
          for (var y = _thisYear; y >= (min ?? 1949); y--)
            PickItem(y, '$y', subtitle: y == _thisYear ? t('This year') : null),
        ],
      );

  Future<void> _save() async {
    if (_status == null) {
      setState(() => _error = t('Choose how you are connected with ABVP.'));
      return;
    }
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.session.api.put('/me/journey', {
        'status': _status,
        'joined_year': _joined,
        'joined_place': _joinedPlace.text.trim(),
        'roles': [
          for (final r in _roles)
            if (r.title.text.trim().isNotEmpty) r.toJson(),
        ],
        'now_doing': _now,
        'now_details': _nowDetails.text.trim(),
        'now_city': _nowCity.text.trim(),
        'can_help': _help.toList(),
        'note': _note.text.trim(),
      });
      await widget.session.refresh();
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(t('Your ABVP journey is saved'))),
        );
      }
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _clear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('Remove your journey?')),
        content: Text(t('Everything on this page will be deleted.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(t('Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(t('Remove')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.session.api.put('/me/journey', {'clear': true});
      await widget.session.refresh();
      if (mounted) Navigator.pop(context);
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    }
  }

  Widget _roleCard(int i) {
    final r = _roles[i];
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 12),
      decoration: BoxDecoration(
        color: AppColors.ground,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 13,
                backgroundColor: AppColors.saffron,
                child: Text(
                  '${i + 1}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: AppText.small,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  t('Responsibility'),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              IconButton(
                tooltip: t('Remove'),
                icon: const Icon(Icons.close_rounded, color: AppColors.muted),
                onPressed: () => setState(() => _roles.removeAt(i).dispose()),
              ),
            ],
          ),
          const SizedBox(height: 6),
          TextFormField(
            controller: r.title,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              labelText: t('Responsibility'),
              hintText: t('e.g. Unit Pramukh, Prant Sah Mantri'),
            ),
            validator: (v) => (v ?? '').trim().isEmpty && r.from != null
                ? t('Add the responsibility')
                : null,
          ),
          const SizedBox(height: 12),
          PickerField(
            label: t('Level'),
            icon: Icons.account_tree_outlined,
            value: _levels[r.level],
            placeholder: t('Choose'),
            onTap: () async {
              final v = await showSearchPicker<String>(
                context: context,
                title: t('Level'),
                selected: r.level,
                items: [
                  for (final e in _levels.entries) PickItem(e.key, e.value),
                ],
              );
              if (v != null) setState(() => r.level = v);
            },
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: r.place,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              labelText: t('Place'),
              hintText: t('College, district or prant'),
              prefixIcon: const Icon(Icons.place_outlined),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: PickerField(
                  label: t('From'),
                  value: r.from?.toString(),
                  placeholder: t('Year'),
                  onTap: () async {
                    final v = await _pickYear(t('From which year?'), r.from);
                    if (v != null) {
                      setState(() {
                        r.from = v;
                        if (r.to != null && r.to! < v) r.to = null;
                      });
                    }
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PickerField(
                  label: t('To'),
                  value: r.to?.toString() ?? (r.from != null ? t('Now') : null),
                  placeholder: t('Year'),
                  onTap: () async {
                    final v = await showSearchPicker<int>(
                      context: context,
                      title: t('Till which year?'),
                      selected: r.to ?? -1,
                      items: [
                        PickItem(-1, t('Still doing it')),
                        for (var y = _thisYear; y >= (r.from ?? 1949); y--)
                          PickItem(y, '$y'),
                      ],
                    );
                    if (v != null) setState(() => r.to = v == -1 ? null : v);
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final years = _joined == null ? null : _thisYear - _joined!;
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: AppBar(
        title: Text(t('My ABVP journey')),
        actions: [
          if (_had)
            IconButton(
              tooltip: t('Remove'),
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: _busy ? null : _clear,
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton.icon(
          onPressed: _busy ? null : _save,
          icon: const Icon(Icons.check_rounded),
          label: Text(_busy ? t('Saving…') : t('Save my journey')),
        ),
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Container(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [AppColors.saffron, AppColors.saffronDeep],
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.local_fire_department_rounded,
                    color: Colors.white,
                    size: 40,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          years != null && years > 0
                              ? t('{n} years with ABVP', {'n': '$years'})
                              : t('Your story with ABVP'),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: AppText.section,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          t(
                            'For current and former karyakartas and well-wishers. It helps your unit stay in touch and find people who can guide.',
                          ),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: AppText.small,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (_error != null) ...[
              ErrorBanner(_error!),
              const SizedBox(height: 12),
            ],
            FormCard(
              title: t('You and ABVP'),
              icon: Icons.flag_rounded,
              children: [
                ChoicePills<String>(
                  label: t('I am'),
                  value: _status,
                  onChanged: (v) => setState(() => _status = v),
                  options: [
                    Choice(
                      'active',
                      t('Active karyakarta'),
                      icon: Icons.bolt_rounded,
                    ),
                    Choice(
                      'former',
                      t('Former karyakarta'),
                      icon: Icons.history_rounded,
                    ),
                    Choice(
                      'supporter',
                      t('Supporter / well-wisher'),
                      icon: Icons.favorite_border_rounded,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                PickerField(
                  label: t('With ABVP since'),
                  icon: Icons.calendar_month_outlined,
                  value: _joined?.toString(),
                  placeholder: t('Choose the year'),
                  onTap: () async {
                    final v = await _pickYear(t('Since which year?'), _joined);
                    if (v != null) setState(() => _joined = v);
                  },
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _joinedPlace,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    labelText: t('Where you joined'),
                    hintText: t('College or town'),
                    prefixIcon: const Icon(Icons.school_outlined),
                  ),
                ),
              ],
            ),
            FormCard(
              title: t('Responsibilities you held'),
              subtitle: t('Add each one, newest first is fine.'),
              icon: Icons.workspace_premium_rounded,
              color: AppColors.warn,
              children: [
                for (var i = 0; i < _roles.length; i++) _roleCard(i),
                OutlinedButton.icon(
                  onPressed: _roles.length >= 15
                      ? null
                      : () => setState(() => _roles.add(_Role())),
                  icon: const Icon(Icons.add_rounded),
                  label: Text(
                    _roles.isEmpty
                        ? t('Add a responsibility')
                        : t('Add another'),
                  ),
                ),
              ],
            ),
            FormCard(
              title: t('What you do now'),
              icon: Icons.work_rounded,
              color: AppColors.info,
              children: [
                ChoicePills<String>(
                  value: _now,
                  onChanged: (v) => setState(() => _now = v),
                  options: [
                    Choice('student', t('Studying')),
                    Choice('job', t('Job')),
                    Choice('business', t('Business')),
                    Choice('profession', t('Professional')),
                    Choice('teaching', t('Teaching')),
                    Choice('public_life', t('Public life')),
                    Choice('farming', t('Farming')),
                    Choice('homemaker', t('Homemaker')),
                    Choice('retired', t('Retired')),
                    Choice('other', t('Other')),
                  ],
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _nowDetails,
                  maxLength: 160,
                  decoration: InputDecoration(
                    labelText: t('Details'),
                    hintText: t('e.g. Software engineer at a company'),
                    prefixIcon: const Icon(Icons.badge_outlined),
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _nowCity,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    labelText: t('City you live in'),
                    prefixIcon: const Icon(Icons.location_city_outlined),
                  ),
                ),
              ],
            ),
            FormCard(
              title: t('How you can help'),
              subtitle: t('Optional. Choose any.'),
              icon: Icons.volunteer_activism_rounded,
              color: AppColors.ok,
              children: [
                ChoicePills<String>(
                  values: _help,
                  onToggle: (v) => setState(
                    () => _help.contains(v) ? _help.remove(v) : _help.add(v),
                  ),
                  options: [
                    Choice('mentor', t('Guide students')),
                    Choice('volunteer', t('Volunteer at events')),
                    Choice('speak', t('Speak at programmes')),
                    Choice('donate', t('Support financially')),
                    Choice('network', t('Connect people')),
                  ],
                ),
              ],
            ),
            FormCard(
              title: t('Anything else'),
              subtitle: t('A memory, a campaign you led, or a message.'),
              icon: Icons.edit_note_rounded,
              color: AppColors.inkSoft,
              children: [
                TextFormField(
                  controller: _note,
                  maxLines: 4,
                  maxLength: 1000,
                  decoration: InputDecoration(
                    hintText: t('Write here'),
                    alignLabelWithHint: true,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
