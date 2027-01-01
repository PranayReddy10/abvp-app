import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_cashfree_pg_sdk/api/cferrorresponse/cferrorresponse.dart';
import 'package:flutter_cashfree_pg_sdk/api/cfpayment/cfwebcheckoutpayment.dart';
import 'package:flutter_cashfree_pg_sdk/api/cfpaymentgateway/cfpaymentgatewayservice.dart';
import 'package:flutter_cashfree_pg_sdk/api/cfsession/cfsession.dart';
import 'package:flutter_cashfree_pg_sdk/utils/cfenums.dart';
import 'package:intl/intl.dart';

import '../../api/api_client.dart';
import '../../l10n.dart';
import '../../state/session.dart';
import '../../theme.dart';

const kindIcon = {
  'post': '🚀',
  'profile': '👤',
  'tag': '🏷️',
  'birthday': '🎂',
  'link': '🔗',
  'business': '🏪',
  'app': '📱',
  'event': '📣',
};

final _rs = NumberFormat.decimalPattern('en_IN');
String rupees(num n) =>
    '₹${_rs.format(n == n.roundToDouble() ? n.round() : n)}';
String count(num n) => _rs.format(n);
String shortDate(String? iso) => iso == null
    ? ''
    : DateFormat('d MMM yyyy').format(DateTime.parse(iso).toLocal());

/// Status chip: label and colours.
(String, Color, Color) promoStatus(String s) => switch (s) {
  'unpaid' => (t('Not paid'), AppColors.muted, AppColors.soft(0xFFF0EEEC)),
  'in_review' => (t('Being checked'), AppColors.warn, AppColors.warnSoft),
  'rejected' => (t('Not approved'), AppColors.bad, AppColors.badSoft),
  'showing' => (t('Live'), AppColors.ok, AppColors.okSoft),
  'scheduled' => (t('Starts soon'), AppColors.info, AppColors.infoSoft),
  'paused' => (t('Paused'), AppColors.muted, AppColors.soft(0xFFF0EEEC)),
  _ => (t('Finished'), AppColors.muted, AppColors.soft(0xFFF0EEEC)),
};

class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key, this.payment});
  final String status;
  final String? payment;

  @override
  Widget build(BuildContext context) {
    final (label, fg, bg) = promoStatus(status);
    final extra = payment == 'refunded'
        ? ' · ${t('refunded')}'
        : payment == 'refund_failed'
        ? ' · ${t('refund pending')}'
        : '';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        '$label$extra',
        style: TextStyle(
          color: fg,
          fontSize: AppText.label,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// How the promotion looks in Community (same look as sponsored cards).
class PromoPreview extends StatelessWidget {
  const PromoPreview({
    super.key,
    required this.kind,
    required this.name,
    this.body,
    this.imageUrl,
    this.imageWidget,
    this.isVideo = false,
    this.cta,
    this.link,
    this.tag,
  });
  final String kind;
  final String name;
  final String? body;
  final String? imageUrl;
  final Widget? imageWidget;
  final bool isVideo;
  final String? cta;
  final String? link;
  final String? tag;

  @override
  Widget build(BuildContext context) {
    final head = Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      child: Row(
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: AppColors.saffronSoft,
            child: Text(
              kind == 'birthday'
                  ? '🎂'
                  : (name.isEmpty ? '?' : name.characters.first.toUpperCase()),
              style: TextStyle(
                color: AppColors.saffronInk,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name.isEmpty ? t('Your name') : name,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (kind == 'tag')
                  _TagPill(
                    tag?.isNotEmpty == true ? tag! : '🏷️ ${t('Your tag')}',
                  )
                else
                  Text(
                    t('Sponsored'),
                    style: TextStyle(
                      color: AppColors.muted,
                      fontSize: AppText.label,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    if (kind == 'tag') {
      return _frame(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            head,
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Text(
                t('Shows on your profile, under your name.'),
                style: TextStyle(
                  color: AppColors.muted,
                  fontSize: AppText.label,
                ),
              ),
            ),
          ],
        ),
      );
    }
    Widget? media = imageWidget;
    if (media == null && imageUrl != null) {
      media = Image.network(
        imageUrl!,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      );
    }
    return _frame(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          head,
          if (body?.isNotEmpty == true)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: Text(body!, maxLines: 6, overflow: TextOverflow.ellipsis),
            ),
          if (media != null)
            AspectRatio(
              aspectRatio: 4 / 3,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(color: AppColors.soft(0xFFF4F2F0), child: media),
                  if (isVideo)
                    const Center(
                      child: CircleAvatar(
                        radius: 22,
                        backgroundColor: Colors.black45,
                        child: Icon(
                          Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 30,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          if (cta != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              decoration: BoxDecoration(
                color: AppColors.soft(0xFFFAF8F6),
                border: Border(top: BorderSide(color: AppColors.line)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _host(link),
                      style: TextStyle(
                        color: AppColors.muted,
                        fontSize: AppText.small,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    '$cta →',
                    style: TextStyle(
                      color: AppColors.saffronInk,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static String _host(String? link) {
    final u = link == null ? null : Uri.tryParse(link);
    return u?.host.replaceFirst('www.', '') ?? '';
  }

  Widget _frame(Widget child) => Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppColors.cardLine),
      boxShadow: const [
        BoxShadow(
          color: Color(0x0F000000),
          blurRadius: 20,
          offset: Offset(0, 6),
        ),
      ],
    ),
    child: child,
  );
}

class _TagPill extends StatelessWidget {
  const _TagPill(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 3),
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
    decoration: BoxDecoration(
      gradient: LinearGradient(
        colors: [AppColors.soft(0xFFFFE7D4), AppColors.soft(0xFFFFF4EA)],
      ),
      borderRadius: BorderRadius.circular(99),
      border: Border.all(color: AppColors.soft(0xFFFFD4B3)),
    ),
    child: Text(
      text,
      style: const TextStyle(
        color: Color(0xFFB84D0C),
        fontWeight: FontWeight.w700,
        fontSize: AppText.label,
      ),
    ),
  );
}

/// Pays for promotion [id] with Cashfree's own payment screen (UPI apps,
/// cards, net banking) and confirms with the server. Returns the updated
/// promotion, or throws an [ApiException] with a message to show.
Future<Map<String, dynamic>> payPromotion(Session session, int id) async {
  final r = (await session.api.post('/promotions/$id/pay') as Map)
      .cast<String, dynamic>();
  final cfSession = CFSessionBuilder()
      .setEnvironment(
        r['mode'] == 'production'
            ? CFEnvironment.PRODUCTION
            : CFEnvironment.SANDBOX,
      )
      .setOrderId(r['order_id'] as String)
      .setPaymentSessionId(r['payment_session_id'] as String)
      .build();
  final checkout = CFWebCheckoutPaymentBuilder().setSession(cfSession).build();

  final done = Completer<String?>();
  final gateway = CFPaymentGatewayService();
  gateway.setCallback(
    (orderId) => done.isCompleted ? null : done.complete(null),
    (CFErrorResponse e, String orderId) =>
        done.isCompleted ? null : done.complete(e.getMessage() ?? ''),
  );
  gateway.doPayment(checkout);
  final error = await done.future;

  // Ask the server either way: a payment can succeed even when the screen
  // was closed early.
  final row = (await session.api.post('/promotions/$id/verify') as Map)
      .cast<String, dynamic>();
  if (row['status'] == 'unpaid') {
    throw ApiException(
      'NOT_PAID',
      error?.isNotEmpty == true
          ? error!
          : t('The payment was not completed. You can try again.'),
    );
  }
  return row;
}

/// The app's buttons are full width by default; this lets buttons sit side
/// by side (Back / Next, Pay / Delete, Add photo / Add video).
class CompactButtons extends StatelessWidget {
  const CompactButtons({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const size = WidgetStatePropertyAll(Size(0, 46));
    ButtonStyle fix(ButtonStyle? s) =>
        (s ?? const ButtonStyle()).copyWith(minimumSize: size);
    return Theme(
      data: theme.copyWith(
        filledButtonTheme: FilledButtonThemeData(
          style: fix(theme.filledButtonTheme.style),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: fix(theme.outlinedButtonTheme.style),
        ),
        textButtonTheme: TextButtonThemeData(
          style: fix(theme.textButtonTheme.style),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: fix(theme.elevatedButtonTheme.style),
        ),
      ),
      child: child,
    );
  }
}
