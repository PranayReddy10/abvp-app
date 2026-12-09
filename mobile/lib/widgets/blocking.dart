import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../l10n.dart';
import '../state/session.dart';
import '../theme.dart';

import 'package:url_launcher/url_launcher.dart';

import 'loader.dart';

/// Member IDs blocked while the app is open. Posts, reels and comments from
/// them disappear at once; the server hides them from every list after that.
final blockedNow = ValueNotifier<Set<String>>(<String>{});

bool isBlocked(String? memberId) =>
    memberId != null && blockedNow.value.contains(memberId);

/// Asks, then blocks. Returns true when the member is now blocked.
Future<bool> blockMember(
  BuildContext context,
  Session session,
  String memberId,
  String name,
) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(t('Block {name}?', {'name': name})),
      content: Text(
        t(
          'You will no longer see their posts, videos or comments, and they will not see yours. Neither of you can follow the other. They are not told. You can unblock them in Me → Blocked members.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(t('Cancel')),
        ),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: AppColors.bad),
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(t('Block')),
        ),
      ],
    ),
  );
  if (ok != true) return false;
  try {
    await session.api.post('/members/$memberId/block');
    blockedNow.value = {...blockedNow.value, memberId};
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(t('{name} is blocked', {'name': name}))),
      );
    }
    return true;
  } on ApiException catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
    return false;
  }
}

Future<bool> unblockMember(
  BuildContext context,
  Session session,
  String memberId,
  String name,
) async {
  try {
    await session.api.delete('/members/$memberId/block');
    blockedNow.value = {...blockedNow.value}..remove(memberId);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(t('{name} is unblocked', {'name': name}))),
      );
    }
    return true;
  } on ApiException catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
    return false;
  }
}

/// Me → Blocked members: everyone you blocked, with Unblock.
class BlockedMembersScreen extends StatelessWidget {
  const BlockedMembersScreen({super.key, required this.session});
  final Session session;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(t('Blocked members'))),
    body: Loader<List<Map<String, dynamic>>>(
      load: () async => ((await session.api.get('/me/blocked')) as List)
          .cast<Map<String, dynamic>>(),
      builder: (context, rows, reload) {
        if (rows.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                t(
                  'You have not blocked anyone. To block someone, open the ⋯ menu on their post or profile.',
                ),
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.muted),
              ),
            ),
          );
        }
        return ListView.separated(
          itemCount: rows.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (context, i) {
            final r = rows[i];
            final name = (r['name'] ?? '') as String;
            final photo = r['photo_url'] as String?;
            return ListTile(
              leading: CircleAvatar(
                backgroundColor: AppColors.surface,
                backgroundImage: photo != null ? NetworkImage(photo) : null,
                child: photo == null
                    ? Text(name.isEmpty ? '?' : name.characters.first)
                    : null,
              ),
              title: Text(name),
              subtitle: r['place'] != null ? Text(r['place'] as String) : null,
              trailing: OutlinedButton(
                // The app's buttons are full width by default; this one sits beside the name.
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                onPressed: () async {
                  if (await unblockMember(
                    context,
                    session,
                    r['member_id'] as String,
                    name,
                  )) {
                    reload();
                  }
                },
                child: Text(t('Unblock')),
              ),
            );
          },
        );
      },
    ),
  );
}

/// Before someone's first post: the community rules, which they must accept.
/// Asked once on this phone.
Future<bool> agreeCommunityRules(BuildContext context, Session session) async {
  const key = 'community.rules.v1';
  if (await session.api.readCache(key) == 'yes') return true;
  if (!context.mounted) return false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(t('Community rules')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              t(
                'There is no tolerance for objectionable content or abusive users in ABVP Connect.',
              ),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            Text(
              t(
                '• No abusive, hateful, sexual or violent posts, no false information, spam or advertising, and no one else’s private details.\n• Anyone can report a post or block a member.\n• We review reports within 24 hours, remove content that breaks the rules and block the account that posted it.',
              ),
            ),
            const SizedBox(height: 10),
            InkWell(
              onTap: () => launchUrl(
                Uri.parse('https://abvpconnect.org/terms'),
                mode: LaunchMode.externalApplication,
              ),
              child: Text(
                t('Read the Terms of use'),
                style: const TextStyle(
                  color: AppColors.saffron,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(t('Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(t('I agree')),
        ),
      ],
    ),
  );
  if (ok != true) return false;
  await session.api.writeCache(key, 'yes');
  return true;
}
