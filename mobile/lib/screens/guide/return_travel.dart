import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../api/api_client.dart';
import '../../l10n.dart';
import '../../state/session.dart';
import '../../theme.dart';

typedef Json = Map<String, dynamic>;

/// The return travel form, switched on by admin near the end of the conference: when and how
/// the person goes back, from where, and whether they need a drop from the venue.
class ReturnTravelScreen extends StatefulWidget {
  const ReturnTravelScreen({
    super.key,
    required this.session,
    required this.eventId,
  });
  final Session session;
  final int eventId;

  @override
  State<ReturnTravelScreen> createState() => _ReturnTravelScreenState();
}

class _ReturnTravelScreenState extends State<ReturnTravelScreen> {
  Json? _data;
  String? _error;
  bool _busy = false;
  DateTime? _when;
  String? _mode;
  bool _drop = true;
  final _ref = TextEditingController();
  final _point = TextEditingController();
  final _notes = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _ref.dispose();
    _point.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final d = await widget.session.api.get(
        '/events/${widget.eventId}/return-travel',
      ) as Json;
      final f = d['form'] as Json?;
      final p = d['prefill'] as Json?;
      if (!mounted) return;
      setState(() {
        _data = d;
        _when = DateTime.tryParse(
          (f?['return_at'] ?? p?['return_at'] ?? '') as String,
        )?.toLocal();
        _mode = (f?['return_mode'] ?? p?['return_mode']) as String?;
        _drop = f == null ? true : f['needs_drop'] == true;
        _ref.text = (f?['return_reference'] as String?) ?? '';
        _point.text = (f?['return_point'] as String?) ?? '';
        _notes.text = (f?['return_notes'] as String?) ?? '';
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  List<Json> get _modes =>
      (((_data?['options'] as Json?)?['modes'] as List?) ?? []).cast<Json>();
  List<String> get _points =>
      (((_data?['options'] as Json?)?['points'] as List?) ?? []).cast<String>();

  Future<void> _pickWhen() async {
    final ev = (_data?['event'] as Json?) ?? {};
    final end =
        DateTime.tryParse((ev['ends_at'] ?? '') as String)?.toLocal() ??
        DateTime.now();
    final base = _when ?? end;
    final day = await showDatePicker(
      context: context,
      initialDate: base,
      firstDate: end.subtract(const Duration(days: 10)),
      lastDate: end.add(const Duration(days: 10)),
      helpText: t('Date you leave'),
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(base),
      helpText: t('Time you leave'),
    );
    if (time == null) return;
    setState(
      () => _when = DateTime(
        day.year,
        day.month,
        day.day,
        time.hour,
        time.minute,
      ),
    );
  }

  Future<void> _save() async {
    final own = _mode == 'own';
    if (_when == null) {
      setState(() => _error = t('Choose when you leave.'));
      return;
    }
    if (!own && _point.text.trim().isEmpty) {
      setState(() => _error = t('Choose where you leave from.'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.session.api.put('/events/${widget.eventId}/return-travel', {
        'return_at': _when!.toUtc().toIso8601String(),
        'return_mode': _mode,
        'return_reference': _ref.text.trim().isEmpty ? null : _ref.text.trim(),
        'return_point': own ? null : _point.text.trim(),
        'needs_drop': !own && _drop,
        'return_notes': _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(t('Your return details are saved.'))),
      );
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    final own = _mode == 'own';
    return Scaffold(
      appBar: AppBar(title: Text(t('Return travel form'))),
      body: d == null
          ? Center(
              child: _error != null
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(_error!, textAlign: TextAlign.center),
                    )
                  : const CircularProgressIndicator(),
            )
          : d['open'] != true
          ? ListView(
              padding: const EdgeInsets.all(24),
              children: [
                const Icon(
                  Icons.schedule_rounded,
                  size: 48,
                  color: AppColors.saffron,
                ),
                const SizedBox(height: 12),
                Text(
                  t('The return travel form is not open'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: AppText.title,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  d['form'] != null
                      ? t(
                          'Your return details are in. Call the helpline if something changes.',
                        )
                      : t(
                          'It opens closer to the end of the conference. Please check again later.',
                        ),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.muted),
                ),
              ],
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
              children: [
                Text(
                  d['form'] != null
                      ? t(
                          'Your return details are in – change anything and save again.',
                        )
                      : t(
                          'Tell us when and how you go back, so a vehicle can drop you on time.',
                        ),
                  style: TextStyle(color: AppColors.muted),
                ),
                const SizedBox(height: 18),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(
                      color: Colors.black.withValues(alpha: .12),
                    ),
                  ),
                  leading: const Icon(Icons.event_rounded),
                  title: Text(t('Date and time you leave')),
                  subtitle: Text(
                    _when == null
                        ? t('Tap to choose')
                        : DateFormat('EEE d MMM, h:mm a').format(_when!),
                  ),
                  onTap: _pickWhen,
                ),
                const SizedBox(height: 18),
                Text(
                  t('How you are going back'),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final m in _modes)
                      ChoiceChip(
                        label: Text(m['label'] as String),
                        selected: _mode == m['key'],
                        onSelected: (_) =>
                            setState(() => _mode = m['key'] as String),
                      ),
                  ],
                ),
                if (_mode != null && !own) ...[
                  const SizedBox(height: 16),
                  TextField(
                    controller: _ref,
                    decoration: InputDecoration(
                      labelText: t('Train, bus or flight number (optional)'),
                      prefixIcon: const Icon(
                        Icons.confirmation_number_outlined,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Autocomplete<String>(
                    initialValue: TextEditingValue(text: _point.text),
                    optionsBuilder: (v) => _points.where(
                      (p) => p.toLowerCase().contains(v.text.toLowerCase()),
                    ),
                    onSelected: (v) => _point.text = v,
                    fieldViewBuilder: (context, c, focus, submit) => TextField(
                      controller: c,
                      focusNode: focus,
                      onChanged: (v) => _point.text = v,
                      decoration: InputDecoration(
                        labelText: t('Leaving from'),
                        hintText: t('Station, airport or bus stand'),
                        prefixIcon: const Icon(Icons.place_outlined),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _drop,
                    onChanged: (v) => setState(() => _drop = v),
                    title: Text(
                      t('I need a drop from the venue to this place'),
                    ),
                  ),
                ],
                if (own)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      t(
                        'No drop is arranged for people going back in their own vehicle.',
                      ),
                      style: TextStyle(
                        color: AppColors.muted,
                        fontSize: AppText.small,
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                TextField(
                  controller: _notes,
                  maxLines: 3,
                  maxLength: 300,
                  decoration: InputDecoration(
                    labelText: t('Anything else (optional)'),
                  ),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      _error!,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ),
                FilledButton(
                  onPressed: _busy || _mode == null ? null : _save,
                  child: Text(
                    _busy
                        ? t('Saving…')
                        : d['form'] != null
                        ? t('Save changes')
                        : t('Send return details'),
                  ),
                ),
              ],
            ),
    );
  }
}
