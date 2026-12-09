import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/api_client.dart';
import '../l10n.dart';
import '../state/session.dart';
import '../theme.dart';
import 'blocking.dart';

const _site = 'https://abvpconnect.org';

/// Privacy policy, terms and "Delete my account" – shown in Me (Google Play requires deletion in the app).
class AccountLegal extends StatelessWidget {
  const AccountLegal({super.key, required this.session});
  final Session session;

  Future<void> _open(String path) =>
      launchUrl(Uri.parse('$_site$path'), mode: LaunchMode.externalApplication);

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      ListTile(
        leading: const Icon(Icons.block),
        title: Text(t('Blocked members')),
        subtitle: Text(t('People whose posts you have hidden · unblock here')),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => BlockedMembersScreen(session: session),
          ),
        ),
      ),
      ListTile(
        leading: const Icon(Icons.privacy_tip_outlined),
        title: Text(t('Privacy policy')),
        trailing: const Icon(Icons.open_in_new_rounded, size: 18),
        onTap: () => _open('/privacy'),
      ),
      ListTile(
        leading: const Icon(Icons.description_outlined),
        title: Text(t('Terms of use')),
        trailing: const Icon(Icons.open_in_new_rounded, size: 18),
        onTap: () => _open('/terms'),
      ),
      ListTile(
        leading: const Icon(
          Icons.delete_forever_outlined,
          color: AppColors.bad,
        ),
        title: Text(
          t('Delete my account'),
          style: const TextStyle(color: AppColors.bad),
        ),
        onTap: () => confirmDeleteAccount(context, session),
      ),
    ],
  );
}

Future<void> confirmDeleteAccount(BuildContext context, Session session) async {
  final hasPassword = session.me?.hasPassword == true;
  final field = TextEditingController();
  String? error;
  var busy = false;
  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: Text(t('Delete my account')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                t(
                  'This deletes your profile, photo, posts, comments, chats, help requests, delegate forms and location history for good. It cannot be undone.',
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: field,
                obscureText: hasPassword,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: hasPassword
                      ? t('Your password')
                      : t('Type DELETE to confirm'),
                  errorText: error,
                  errorMaxLines: 4,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(ctx),
            child: Text(t('Cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.bad),
            onPressed: busy
                ? null
                : () async {
                    set(() {
                      busy = true;
                      error = null;
                    });
                    try {
                      await session.deleteAccount(
                        password: hasPassword ? field.text : null,
                        confirm: hasPassword ? null : field.text,
                      );
                      if (ctx.mounted) Navigator.pop(ctx);
                    } on ApiException catch (e) {
                      set(() {
                        busy = false;
                        error = e.message;
                      });
                    }
                  },
            child: Text(busy ? t('Deleting…') : t('Delete for good')),
          ),
        ],
      ),
    ),
  );
}
