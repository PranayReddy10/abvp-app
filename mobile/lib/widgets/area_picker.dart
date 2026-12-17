import 'package:flutter/material.dart';

import '../l10n.dart';
import '../api/api_client.dart';
import '../theme.dart';
import 'form_kit.dart';

typedef _Unit = Map<String, dynamic>;

/// State → district, from the Areas the admin panel manages (/org/units).
/// Reports the chosen unit (the district, or the state when it has no districts) and the state name.
class AreaPicker extends StatefulWidget {
  const AreaPicker({
    super.key,
    required this.api,
    required this.onChanged,
    this.initialStateId,
    this.initialDistrictId,
    this.requireDistrict = false,
  });
  final ApiClient api;
  final void Function(int? unitId, String? stateName) onChanged;
  final int? initialStateId;
  final int? initialDistrictId;
  final bool requireDistrict;

  @override
  State<AreaPicker> createState() => _AreaPickerState();
}

class _AreaPickerState extends State<AreaPicker> {
  List<_Unit> _states = [];
  List<_Unit> _districts = [];
  int? _state;
  int? _district;
  bool _loading = true;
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
        _states = s;
        _loading = false;
      });
      if (widget.initialStateId != null &&
          s.any((x) => x['id'] == widget.initialStateId)) {
        await _pickState(widget.initialStateId, initial: true);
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

  String? get _stateName =>
      _states.where((x) => x['id'] == _state).firstOrNull?['name'] as String?;

  void _report() => widget.onChanged(
    _district ?? (_districts.isEmpty ? _state : null),
    _stateName,
  );

  Future<void> _pickState(int? id, {bool initial = false}) async {
    setState(() {
      _state = id;
      _district = null;
      _districts = [];
    });
    _report();
    if (id == null) return;
    final d = await _under(id);
    if (!mounted) return;
    setState(() {
      _districts = d;
      if (initial && d.any((x) => x['id'] == widget.initialDistrictId)) {
        _district = widget.initialDistrictId;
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FormField<int>(
          key: ValueKey('state-$_loading-$_state'),
          initialValue: _state,
          validator: (_) => _state == null ? t('Choose your state') : null,
          builder: (f) => PickerField(
            label: t('State / Prant'),
            icon: Icons.map_outlined,
            loading: _loading,
            placeholder: _loading
                ? t('Loading states…')
                : t('Choose your state'),
            value: _name(_states, _state),
            errorText: f.errorText,
            onTap: () async {
              final v = await showSearchPicker<int>(
                context: context,
                title: t('Your state / prant'),
                searchHint: t('Search states'),
                selected: _state,
                items: [
                  for (final s in _states)
                    PickItem(s['id'] as int, s['name'] as String),
                ],
              );
              if (v != null && v != _state) await _pickState(v);
            },
          ),
        ),
        if (_districts.isNotEmpty) ...[
          const SizedBox(height: 14),
          FormField<int>(
            key: ValueKey('district-$_state-$_district'),
            initialValue: _district,
            validator: (_) => _district == null && widget.requireDistrict
                ? t('Choose your district')
                : null,
            builder: (f) => PickerField(
              label: t('District'),
              icon: Icons.location_city_outlined,
              placeholder: t('Choose your district'),
              value: _name(_districts, _district),
              errorText: f.errorText,
              onTap: () async {
                final v = await showSearchPicker<int>(
                  context: context,
                  title: t('Your district'),
                  searchHint: t('Search districts'),
                  selected: _district,
                  items: [
                    for (final d in _districts)
                      PickItem(d['id'] as int, d['name'] as String),
                  ],
                );
                if (v != null) {
                  setState(() => _district = v);
                  _report();
                }
              },
            ),
          ),
        ],
      ],
    );
  }
}
