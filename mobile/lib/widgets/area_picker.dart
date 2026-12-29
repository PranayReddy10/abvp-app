import 'package:flutter/material.dart';

import '../l10n.dart';
import '../api/api_client.dart';
import '../theme.dart';
import 'form_kit.dart';

typedef _Unit = Map<String, dynamic>;

/// Prant → Vibhag → Jila, from the Areas the admin panel manages (/org/units).
/// The level under the prant is needed when the prant has any; the jila is optional.
/// Reports the deepest chosen area and the prant's name.
class AreaPicker extends StatefulWidget {
  const AreaPicker({
    super.key,
    required this.api,
    required this.onChanged,
    this.initialStateId,
    this.initialVibhagId,
    this.initialDistrictId,
    this.requireDistrict = false,
  });
  final ApiClient api;
  final void Function(int? unitId, String? stateName) onChanged;
  final int? initialStateId;
  final int? initialVibhagId;
  final int? initialDistrictId;

  /// When true, the level under the prant must be chosen if the prant has one.
  final bool requireDistrict;

  @override
  State<AreaPicker> createState() => _AreaPickerState();
}

class _AreaPickerState extends State<AreaPicker> {
  List<_Unit> _prants = [];
  List<_Unit> _second = [];
  List<_Unit> _jilas = [];
  int? _prant;
  int? _mid;
  int? _jila;
  bool _loading = true;
  bool _loadingSecond = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<List<_Unit>> _under(int? parent) async {
    final data = await widget.api.get(
      parent == null ? '/org/units' : '/org/units?parent_id=$parent',
    ) as List;
    return data.cast<_Unit>();
  }

  Future<void> _load() async {
    try {
      final s = await _under(null);
      if (!mounted) return;
      setState(() {
        _prants = s;
        _loading = false;
      });
      if (widget.initialStateId != null &&
          s.any((x) => x['id'] == widget.initialStateId)) {
        await _pickPrant(widget.initialStateId, initial: true);
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
        });
      }
    }
  }

  String? get _prantName =>
      _prants.where((x) => x['id'] == _prant).firstOrNull?['name'] as String?;

  void _report() => widget.onChanged(
    _jila ?? _mid ?? (_second.isEmpty && !_loadingSecond ? _prant : null),
    _prantName,
  );

  bool get _midIsVibhag =>
      _second.where((x) => x['id'] == _mid).firstOrNull?['type'] == 'vibhag';

  Future<void> _pickPrant(int? id, {bool initial = false}) async {
    setState(() {
      _prant = id;
      _mid = null;
      _jila = null;
      _second = [];
      _jilas = [];
      _loadingSecond = id != null;
    });
    _report();
    if (id == null) return;
    final d = await _under(id);
    if (!mounted) return;
    setState(() {
      _second = d;
      _loadingSecond = false;
    });
    if (initial) {
      final want = widget.initialVibhagId ?? widget.initialDistrictId;
      if (d.any((x) => x['id'] == want)) {
        await _pickMid(want, initial: true);
        return;
      }
    }
    _report();
  }

  Future<void> _pickMid(int? id, {bool initial = false}) async {
    setState(() {
      _mid = id;
      _jila = null;
      _jilas = [];
    });
    _report();
    if (id == null || !_midIsVibhag) return;
    final j = await _under(id);
    if (!mounted) return;
    setState(() {
      _jilas = j;
      if (initial && j.any((x) => x['id'] == widget.initialDistrictId)) {
        _jila = widget.initialDistrictId;
      }
    });
    _report();
  }

  String? _name(List<_Unit> l, int? id) =>
      l.where((x) => x['id'] == id).firstOrNull?['name'] as String?;

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Text(_error!, style: const TextStyle(color: AppColors.bad));
    }
    final secondIsVibhag = _second.isEmpty || _second.first['type'] == 'vibhag';
    final secondLabel = secondIsVibhag ? t('Vibhag') : t('Jila');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FormField<int>(
          key: ValueKey('prant-$_loading-$_prant'),
          initialValue: _prant,
          validator: (_) => _prant == null ? t('Choose your prant') : null,
          builder: (f) => PickerField(
            label: t('Prant'),
            icon: Icons.map_outlined,
            loading: _loading,
            placeholder: _loading
                ? t('Loading prants…')
                : t('Choose your prant'),
            value: _name(_prants, _prant),
            errorText: f.errorText,
            onTap: () async {
              final v = await showSearchPicker<int>(
                context: context,
                title: t('Your prant'),
                searchHint: t('Search prants'),
                selected: _prant,
                items: [
                  for (final s in _prants)
                    PickItem(s['id'] as int, s['name'] as String),
                ],
              );
              if (v != null && v != _prant) await _pickPrant(v);
            },
          ),
        ),
        if (_second.isNotEmpty) ...[
          const SizedBox(height: 14),
          FormField<int>(
            key: ValueKey('mid-$_prant-$_mid'),
            initialValue: _mid,
            validator: (_) => _mid == null && widget.requireDistrict
                ? (secondIsVibhag
                      ? t('Choose your vibhag')
                      : t('Choose your jila'))
                : null,
            builder: (f) => PickerField(
              label: secondLabel,
              icon: Icons.account_tree_outlined,
              placeholder: secondIsVibhag
                  ? t('Choose your vibhag')
                  : t('Choose your jila'),
              value: _name(_second, _mid),
              errorText: f.errorText,
              onTap: () async {
                final v = await showSearchPicker<int>(
                  context: context,
                  title: secondIsVibhag ? t('Your vibhag') : t('Your jila'),
                  searchHint: secondIsVibhag
                      ? t('Search vibhags')
                      : t('Search jilas'),
                  selected: _mid,
                  items: [
                    for (final d in _second)
                      PickItem(d['id'] as int, d['name'] as String),
                  ],
                );
                if (v != null && v != _mid) await _pickMid(v);
              },
            ),
          ),
        ],
        if (_midIsVibhag && _jilas.isNotEmpty) ...[
          const SizedBox(height: 14),
          PickerField(
            label: t('Jila (optional)'),
            icon: Icons.location_city_outlined,
            placeholder: t('Choose your jila'),
            value: _name(_jilas, _jila),
            onTap: () async {
              final v = await showSearchPicker<int>(
                context: context,
                title: t('Your jila'),
                searchHint: t('Search jilas'),
                selected: _jila,
                items: [
                  for (final d in _jilas)
                    PickItem(d['id'] as int, d['name'] as String),
                ],
              );
              if (v != null) {
                setState(() => _jila = v);
                _report();
              }
            },
          ),
        ],
      ],
    );
  }
}
