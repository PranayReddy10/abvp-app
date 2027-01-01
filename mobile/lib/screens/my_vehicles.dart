import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/api_client.dart';
import '../l10n.dart';
import '../state/session.dart';
import '../theme.dart';
import '../widgets/kit.dart';

typedef Json = Map<String, dynamic>;

const _blue = Color(0xFF1E5FD0);
const _mode = {
  'train': '🚆 Train',
  'bus': '🚌 Bus',
  'flight': '✈️ Flight',
  'own': '🚗 Own vehicle',
  'other': 'Other',
};

String _when(String iso) =>
    DateFormat('EEE d MMM, h:mm a').format(DateTime.parse(iso).toLocal());

/// On Home, for the karyakarta in charge of a vehicle: the vehicle and how many are picked up.
/// Shows nothing for everyone else.
class MyVehiclesCard extends StatefulWidget {
  const MyVehiclesCard({super.key, required this.session});
  final Session session;

  @override
  State<MyVehiclesCard> createState() => _MyVehiclesCardState();
}

class _MyVehiclesCardState extends State<MyVehiclesCard> {
  List<Json> _vehicles = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await widget.session.api.get('/me/vehicles');
      if (mounted)
        setState(() => _vehicles = ((r as List?) ?? []).cast<Json>());
    } on ApiException {
      // Not in charge of any vehicle, or offline: show nothing.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_vehicles.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final v in _vehicles)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Panel(
                onTap: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => VehiclePassengersScreen(
                        session: widget.session,
                        vehicleId: v['id'] as int,
                      ),
                    ),
                  );
                  _load();
                },
                child: _VehicleHead(v: v, showArrow: true),
              ),
            ),
        ],
      ),
    );
  }
}

class _VehicleHead extends StatelessWidget {
  const _VehicleHead({required this.v, this.showArrow = false});
  final Json v;
  final bool showArrow;

  @override
  Widget build(BuildContext context) {
    final people = ((v['passengers'] as List?) ?? []).cast<Json>();
    final done = people.where((p) => p['picked_up'] == true).length;
    final sub = [
      if (v['pickup_point'] != null) '${t('Pickup at')} ${v['pickup_point']}',
      if (v['departs_at'] != null)
        '${t('leaves')} ${_when(v['departs_at'] as String)}',
    ].join(' · ');
    return Row(
      children: [
        Container(
          width: 50,
          height: 50,
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [Color(0xFF4A9BFF), _blue]),
            borderRadius: BorderRadius.circular(16),
          ),
          child: const Icon(Icons.directions_bus_rounded, color: Colors.white),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                t('MY VEHICLE'),
                style: const TextStyle(
                  color: _blue,
                  fontWeight: FontWeight.w800,
                  fontSize: AppText.xs,
                  letterSpacing: 0.8,
                ),
              ),
              Text(
                '${v['name']}${v['number'] != null ? ' · ${v['number']}' : ''}',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: AppText.body,
                ),
              ),
              if (sub.isNotEmpty)
                Text(
                  sub,
                  style: const TextStyle(
                    color: AppColors.muted,
                    fontSize: AppText.small,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Column(
          children: [
            Text(
              '$done/${people.length}',
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: AppText.title,
              ),
            ),
            Text(
              t('picked up'),
              style: const TextStyle(
                color: AppColors.muted,
                fontSize: AppText.xs,
              ),
            ),
          ],
        ),
        if (showArrow)
          const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
      ],
    );
  }
}

/// The passengers of one vehicle: phone, train or flight, arrival, and a "Picked up" tick.
class VehiclePassengersScreen extends StatefulWidget {
  const VehiclePassengersScreen({
    super.key,
    required this.session,
    required this.vehicleId,
  });
  final Session session;
  final int vehicleId;

  @override
  State<VehiclePassengersScreen> createState() =>
      _VehiclePassengersScreenState();
}

class _VehiclePassengersScreenState extends State<VehiclePassengersScreen> {
  Json? _v;
  String? _error;
  int? _busy;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = ((await widget.session.api.get('/me/vehicles') as List?) ?? [])
          .cast<Json>();
      if (!mounted) return;
      setState(() {
        _v = r.where((v) => v['id'] == widget.vehicleId).firstOrNull;
        _error = _v == null
            ? t('This vehicle is no longer given to you.')
            : null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _mark(Json p) async {
    setState(() => _busy = p['id'] as int);
    try {
      await widget.session.api.post(
        '/me/vehicles/${widget.vehicleId}/passengers/${p['id']}',
        {'picked_up': p['picked_up'] != true},
      );
      await _load();
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = _v;
    final people = ((v?['passengers'] as List?) ?? []).cast<Json>();
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: AppBar(
        title: Text(v == null ? t('My vehicle') : v['name'] as String),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
          children: [
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_error!, textAlign: TextAlign.center),
              )
            else if (v == null)
              const Padding(
                padding: EdgeInsets.all(40),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              Panel(child: _VehicleHead(v: v)),
              const SizedBox(height: 14),
              if (people.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    t(
                      'No passengers yet. The organisers will add people to this vehicle.',
                    ),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.muted),
                  ),
                ),
              for (final p in people)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Panel(
                    padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                (p['name'] ?? '') as String,
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: AppText.body,
                                  color: p['picked_up'] == true
                                      ? AppColors.muted
                                      : AppColors.ink,
                                ),
                              ),
                              Text(
                                [
                                  if (p['mode'] != null)
                                    _mode[p['mode']] ?? p['mode'],
                                  p['reference'],
                                  if (p['arriving_at'] != null)
                                    _when(p['arriving_at'] as String),
                                  p['arrival_point'],
                                ].whereType<String>().join(' · '),
                                style: const TextStyle(
                                  color: AppColors.muted,
                                  fontSize: AppText.small,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (p['mobile'] != null)
                          IconButton.filledTonal(
                            tooltip: t('Call'),
                            icon: const Icon(Icons.call_rounded),
                            onPressed: () =>
                                launchUrl(Uri.parse('tel:${p['mobile']}')),
                          ),
                        const SizedBox(width: 4),
                        p['picked_up'] == true
                            ? OutlinedButton(
                                // Not full width (the theme's default) – it sits in a row.
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 40),
                                ),
                                onPressed: _busy == p['id']
                                    ? null
                                    : () => _mark(p),
                                child: Text('✓ ${t('Picked up')}'),
                              )
                            : FilledButton(
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size(0, 40),
                                ),
                                onPressed: _busy == p['id']
                                    ? null
                                    : () => _mark(p),
                                child: Text(t('Picked up')),
                              ),
                      ],
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
