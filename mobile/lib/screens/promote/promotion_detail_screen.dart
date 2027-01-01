import 'package:flutter/material.dart';

import '../../api/api_client.dart';
import '../../l10n.dart';
import '../../state/session.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import 'promote_widgets.dart';

class PromotionDetailScreen extends StatefulWidget {
  const PromotionDetailScreen({
    super.key,
    required this.session,
    required this.id,
  });
  final Session session;
  final int id;

  @override
  State<PromotionDetailScreen> createState() => _PromotionDetailScreenState();
}

class _PromotionDetailScreenState extends State<PromotionDetailScreen> {
  Map<String, dynamic>? _p;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await widget.session.api.get('/promotions/${widget.id}') as Map;
      if (mounted)
        setState(() {
          _p = d.cast<String, dynamic>();
          _error = null;
        });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _pay() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final row = await payPromotion(widget.session, widget.id);
      if (mounted) setState(() => _p = row);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted)
        setState(
          () => _error = t('Could not open the payment page. Try again.'),
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('Delete this unpaid promotion?')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(t('Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(t('Delete')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.session.api.delete('/promotions/${widget.id}');
      if (mounted) Navigator.pop(context);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    return CompactButtons(
      child: Scaffold(
        appBar: AppBar(
          title: Text(p == null ? t('Promote') : t(p['kind_label'] as String)),
        ),
        body: p == null
            ? Center(
                child: _error != null
                    ? Padding(
                        padding: const EdgeInsets.all(16),
                        child: ErrorBanner(_error!),
                      )
                    : const CircularProgressIndicator(),
              )
            : RefreshIndicator(onRefresh: _load, child: _body(p)),
      ),
    );
  }

  Widget _body(Map<String, dynamic> p) {
    final status = p['status'] as String;
    final kind = p['kind'] as String;
    final pv = (p['preview'] as Map?)?.cast<String, dynamic>() ?? {};
    final views = p['impressions'] as int? ?? 0;
    final taps = p['clicks'] as int? ?? 0;
    final total = p['views_total'] as int?;
    final states = (p['audience_states'] as List?)?.cast<String>() ?? const [];
    final amount = p['amount_rupees'] as num;

    Widget note(
      Color bg,
      Color fg,
      String title,
      String text, [
      List<Widget> actions = const [],
    ]) => Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(fontWeight: FontWeight.w800, color: fg),
          ),
          if (text.isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 4), child: Text(text)),
          if (actions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(children: actions),
            ),
        ],
      ),
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        Row(
          children: [
            Text(
              kindIcon[kind] ?? '📣',
              style: const TextStyle(fontSize: AppText.large),
            ),
            const SizedBox(width: 10),
            StatusChip(status, payment: p['payment_status'] as String?),
          ],
        ),
        const SizedBox(height: 14),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: ErrorBanner(_error!),
          ),
        if (status == 'unpaid')
          note(
            AppColors.warnSoft,
            AppColors.warn,
            t('Not paid yet'),
            t('Pay to send it for checking.'),
            [
              FilledButton(
                onPressed: _busy ? null : _pay,
                child: Text(
                  _busy
                      ? t('Opening payment…')
                      : t('Pay {amount}', {'amount': rupees(amount)}),
                ),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: _busy ? null : _delete,
                child: Text(t('Delete')),
              ),
            ],
          ),
        if (status == 'in_review')
          note(
            AppColors.infoSoft,
            AppColors.info,
            t('Paid — being checked'),
            t(
              'The ABVP Connect team usually approves promotions within a day. You get a notification when it goes live.',
            ),
          ),
        if (status == 'rejected')
          note(
            AppColors.badSoft,
            AppColors.bad,
            t('Not approved'),
            [
              if ((p['review_note'] as String?)?.isNotEmpty == true)
                p['review_note'] as String,
              p['payment_status'] == 'refunded'
                  ? t(
                      '{amount} was refunded on {date}. It reaches your account in 5–7 working days.',
                      {
                        'amount': rupees(amount),
                        'date': shortDate(p['refunded_at'] as String?),
                      },
                    )
                  : t('Your refund is being processed.'),
            ].join('\n'),
          ),
        if (kind != 'tag') ...[
          Row(
            children: [
              _Stat(count(views), t('Views')),
              const SizedBox(width: 10),
              _Stat(count(taps), t('Taps')),
              const SizedBox(width: 10),
              _Stat(
                views == 0
                    ? '0%'
                    : '${(taps * 100 / views).toStringAsFixed(1)}%',
                t('Tap rate'),
              ),
            ],
          ),
          if (total != null && total > 0) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Text(
                  t('Delivered'),
                  style: const TextStyle(fontSize: AppText.small),
                ),
                const Spacer(),
                Text(
                  '${count(views)} / ${count(total)}',
                  style: const TextStyle(
                    color: AppColors.muted,
                    fontSize: AppText.small,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: (views / total).clamp(0, 1).toDouble(),
                minHeight: 8,
                color: AppColors.saffron,
                backgroundColor: const Color(0xFFF0EEEC),
              ),
            ),
          ],
          const SizedBox(height: 16),
        ],
        _Facts([
          (
            t('Budget'),
            '${rupees(p['per_day'] as num)} × ${t('{n} days', {'n': p['days'] ?? 0})} = ${rupees(amount)}',
          ),
          if (p['spent_rupees'] != null)
            (t('Used so far'), rupees(p['spent_rupees'] as num)),
          if (kind != 'tag')
            (
              t('Audience'),
              states.isEmpty ? t('All of Bharat') : states.join(', '),
            ),
          (
            t('Runs'),
            p['starts_at'] == null
                ? t('Starts when approved')
                : '${shortDate(p['starts_at'] as String?)} – ${shortDate(p['ends_at'] as String?)}',
          ),
          if (p['paid_at'] != null)
            (t('Paid'), shortDate(p['paid_at'] as String?)),
        ]),
        const SizedBox(height: 18),
        Text(
          t('How it looks'),
          style: const TextStyle(
            color: AppColors.muted,
            fontSize: AppText.small,
          ),
        ),
        const SizedBox(height: 8),
        PromoPreview(
          kind: kind,
          name: pv['advertiser'] as String? ?? '',
          body: pv['body'] as String?,
          imageUrl: pv['media_url'] as String?,
          isVideo: pv['media_type'] == 'video',
          cta: pv['cta_label'] as String?,
          link: pv['link_url'] as String?,
          tag: p['tag_text'] as String?,
        ),
      ],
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
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: const TextStyle(
              fontSize: AppText.title,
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

class _Facts extends StatelessWidget {
  const _Facts(this.rows);
  final List<(String, String)> rows;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppColors.line),
    ),
    child: Column(
      children: [
        for (final (k, v) in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 110,
                  child: Text(
                    k,
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: AppText.small,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    v,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}
