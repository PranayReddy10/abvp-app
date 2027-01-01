import 'package:flutter/material.dart';

import '../../api/api_client.dart';
import '../../l10n.dart';
import '../../state/session.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import 'new_promotion_screen.dart';
import 'promote_widgets.dart';
import 'promotion_detail_screen.dart';

/// Settings → Promote: your promotions, with views and taps.
class PromotionsScreen extends StatefulWidget {
  const PromotionsScreen({super.key, required this.session});
  final Session session;

  @override
  State<PromotionsScreen> createState() => _PromotionsScreenState();
}

class _PromotionsScreenState extends State<PromotionsScreen> {
  List<Map<String, dynamic>>? _list;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await widget.session.api.get('/promotions') as List;
      if (mounted) {
        setState(() {
          _list = d.cast<Map>().map((m) => m.cast<String, dynamic>()).toList();
          _error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _create() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => NewPromotionScreen(session: widget.session),
      ),
    );
    _load();
  }

  Future<void> _open(Map<String, dynamic> p) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            PromotionDetailScreen(session: widget.session, id: p['id'] as int),
      ),
    );
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    final live = list?.where((p) => p['status'] == 'showing').length ?? 0;
    final views =
        list?.fold<int>(0, (s, p) => s + (p['impressions'] as int? ?? 0)) ?? 0;
    final taps =
        list?.fold<int>(0, (s, p) => s + (p['clicks'] as int? ?? 0)) ?? 0;

    return CompactButtons(
      child: Scaffold(
        appBar: AppBar(title: Text(t('Promote'))),
        floatingActionButton: list == null || list.isEmpty
            ? null
            : FloatingActionButton.extended(
                onPressed: _create,
                backgroundColor: AppColors.saffron,
                foregroundColor: Colors.white,
                icon: const Icon(Icons.add_rounded),
                label: Text(t('Create promotion')),
              ),
        body: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
            children: [
              if (_error != null) ErrorBanner(_error!),
              if (list == null && _error == null)
                const Padding(
                  padding: EdgeInsets.only(top: 80),
                  child: Center(child: CircularProgressIndicator()),
                ),
              if (list != null && list.isEmpty) _Empty(onCreate: _create),
              if (list != null && list.isNotEmpty) ...[
                Row(
                  children: [
                    _Stat(count(live), t('Live now')),
                    const SizedBox(width: 10),
                    _Stat(count(views), t('Views')),
                    const SizedBox(width: 10),
                    _Stat(count(taps), t('Taps')),
                  ],
                ),
                const SizedBox(height: 16),
                for (final p in list) _Row(p: p, onTap: () => _open(p)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.value, this.label);
  final String value;
  final String label;
  @override
  Widget build(BuildContext context) => Expanded(
    child: Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: const TextStyle(
              fontSize: AppText.section,
              fontWeight: FontWeight.w800,
            ),
          ),
          Text(
            label,
            style: const TextStyle(
              color: AppColors.muted,
              fontSize: AppText.label,
            ),
          ),
        ],
      ),
    ),
  );
}

class _Row extends StatelessWidget {
  const _Row({required this.p, required this.onTap});
  final Map<String, dynamic> p;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final preview = (p['preview'] as Map?)?.cast<String, dynamic>() ?? {};
    final kind = p['kind'] as String;
    final days = p['days'] as int? ?? 0;
    final subtitle =
        (p['tag_text'] as String?) ??
        (preview['body'] as String?) ??
        (preview['advertiser'] as String? ?? '');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.line),
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.saffronSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    kindIcon[kind] ?? '📣',
                    style: const TextStyle(fontSize: AppText.section),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            t(p['kind_label'] as String? ?? ''),
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          StatusChip(
                            p['status'] as String,
                            payment: p['payment_status'] as String?,
                          ),
                        ],
                      ),
                      if (subtitle.isNotEmpty)
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.muted,
                            fontSize: AppText.small,
                          ),
                        ),
                      Text(
                        '${rupees(p['amount_rupees'] as num)} · ${t('{n} days', {'n': days})}',
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: AppText.label,
                        ),
                      ),
                    ],
                  ),
                ),
                if (kind != 'tag') ...[
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        count(p['impressions'] as int? ?? 0),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        t('views'),
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: AppText.xs,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onCreate});
  final VoidCallback onCreate;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 40),
    child: Column(
      children: [
        const Text('📣', style: TextStyle(fontSize: 52)),
        const SizedBox(height: 10),
        Text(
          t('Reach every karyakarta'),
          style: const TextStyle(
            fontSize: AppText.section,
            fontWeight: FontWeight.w800,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 6),
        Text(
          t('Boost a post, your profile, a birthday wish or your business'),
          textAlign: TextAlign.center,
          style: const TextStyle(color: AppColors.muted),
        ),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: onCreate,
          icon: const Icon(Icons.add_rounded),
          label: Text(t('Create promotion')),
        ),
        const SizedBox(height: 24),
        Text(
          t(
            'Every promotion is checked before it goes live. Not approved? Your money is refunded in full.',
          ),
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: AppColors.muted,
            fontSize: AppText.label,
          ),
        ),
      ],
    ),
  );
}
