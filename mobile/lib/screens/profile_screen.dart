import 'package:flutter/material.dart';

import 'qr_screen.dart';
import '../rate_app.dart';
import '../api/api_client.dart';
import '../state/session.dart';
import '../l10n.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/motion.dart';
import '../widgets/password_sheet.dart';
import 'duties_screen.dart';
import 'edit_profile_screen.dart';
import 'feed_screen.dart' show openMember;
import 'events_screen.dart';
import '../widgets/account_legal.dart';
import 'guide/support_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, required this.session});
  final Session session;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  static Map<String, String> get _fields => {
    'mobile': t('Mobile number'),
    'email': t('Email'),
    'institution': t('College and course'),
    'date_of_birth': t('Date of birth'),
  };
  static Map<String, String> get _levels => {
    'nobody': t('Only me'),
    'office_bearers': t('Office bearers'),
    'my_unit': t('My unit'),
    'members': t('All members'),
  };

  String? _message;

  Future<void> _setPrivacy(String field, Object level) async {
    try {
      await widget.session.api.put('/me/privacy', {field: level});
      await widget.session.refresh();
      setState(() => _message = null);
    } on ApiException catch (e) {
      setState(() => _message = e.message);
    }
  }

  Future<void> _editAbout() async {
    final p = widget.session.me!.profile!;
    final bio = TextEditingController(text: p.bio ?? '');
    final skills = TextEditingController(text: p.skills.join(', '));
    final langs = TextEditingController(text: p.languages.join(', '));

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          MediaQuery.of(ctx).viewInsets.bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t('About you'), style: Theme.of(ctx).textTheme.titleMedium),
            const SizedBox(height: 12),
            TextField(
              controller: bio,
              maxLines: 3,
              maxLength: 500,
              decoration: InputDecoration(labelText: t('Short bio')),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: skills,
              decoration: InputDecoration(
                labelText: t('Skills'),
                hintText: t('Public speaking, Poster design'),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: langs,
              decoration: InputDecoration(
                labelText: t('Languages'),
                hintText: t('Telugu, Hindi, English'),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(t('Save')),
            ),
          ],
        ),
      ),
    );

    if (saved != true) return;
    List<String> split(String s) =>
        s.split(',').map((x) => x.trim()).where((x) => x.isNotEmpty).toList();
    try {
      await widget.session.api.patch('/me/profile', {
        'bio': bio.text.trim(),
        'skills': split(skills.text),
        'languages': split(langs.text),
      });
      await widget.session.refresh();
    } on ApiException catch (e) {
      setState(() => _message = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = widget.session.me!;
    final p = me.profile!;
    final text = Theme.of(context).textTheme;

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        children: staggered([
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: p.verified ? AppColors.verified : AppColors.saffron,
                    width: 2.5,
                  ),
                ),
                child: GestureDetector(
                  // Like Instagram: my photo opens my profile with my posts.
                  onTap: p.memberId == null
                      ? null
                      : () => openMember(context, widget.session, p.memberId!),
                  child: Initials(p.fullName, size: 68, photoUrl: p.photoUrl),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    NameWithBadge(
                      p.fullName,
                      verified: p.verified,
                      style: text.headlineSmall,
                      badgeSize: 20,
                    ),
                    if (p.username?.isNotEmpty ?? false)
                      Text(
                        '@${p.username}',
                        style: text.titleSmall?.copyWith(
                          color: AppColors.saffron,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    Text(
                      p.memberId ?? '',
                      style: text.bodySmall?.copyWith(fontFamily: 'monospace'),
                    ),
                    const SizedBox(height: 6),
                    p.verified
                        ? const VerifiedBadge(label: true)
                        : StatusPill.forStatus(p.status),
                    if (widget.session.me?.mobileVerified == true)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: StatusPill(
                          t('Mobile verified'),
                          color: AppColors.ok,
                          background: AppColors.okSoft,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => EditProfileScreen(session: widget.session),
              ),
            ),
            icon: const Icon(Icons.edit_rounded),
            label: Text(t('Edit profile – photo, name, area and more')),
          ),
          const SizedBox(height: 10),
          // Like WhatsApp: my QR code, and a scanner for other members' codes.
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => MyQrScreen(session: widget.session),
                    ),
                  ),
                  icon: const Icon(Icons.qr_code_2_rounded),
                  label: Text(t('My QR code')),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ScanQrScreen(session: widget.session),
                    ),
                  ),
                  icon: const Icon(Icons.qr_code_scanner_rounded),
                  label: Text(t('Scan')),
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),
          if (_message != null) ...[
            ErrorBanner(_message!),
            const SizedBox(height: 12),
          ],
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Fact(t('Mobile'), me.mobile),
                  Fact(t('Area'), p.orgUnitLabel ?? ''),
                  Fact(
                    t('College'),
                    [p.institution, p.course, p.studyYear]
                        .whereType<String>()
                        .where((s) => s.isNotEmpty)
                        .join(' · '),
                  ),
                  Fact(t('Vibhags'), p.vibhags.map((v) => v.name).join(', ')),
                  Fact(t('Bio'), p.bio ?? ''),
                  Fact(t('Skills'), p.skills.join(', ')),
                  Fact(t('Languages'), p.languages.join(', ')),
                  const SizedBox(height: 6),
                  OutlinedButton(
                    onPressed: _editAbout,
                    child: Text(t('Edit bio, skills and languages')),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Column(
              children: [
                FutureBuilder<dynamic>(
                  future: widget.session.api
                      .get('/me/teams')
                      .catchError((_) => <dynamic>[]),
                  builder: (context, snap) =>
                      (snap.data as List?)?.isNotEmpty == true
                      ? ListTile(
                          leading: const Icon(
                            Icons.groups_2_outlined,
                            color: AppColors.saffron,
                          ),
                          title: Text(
                            t('My teams'),
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            t('You lead {n} team(s)', {
                              'n': (snap.data as List).length,
                            }),
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  MyTeamsScreen(session: widget.session),
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
                ListTile(
                  leading: const Icon(
                    Icons.support_agent,
                    color: AppColors.saffron,
                  ),
                  title: Text(
                    t('My help requests'),
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => openHelp(context, widget.session),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Text(t('Who can see my details'), style: text.titleMedium),
          const SizedBox(height: 4),
          Text(
            t(
              'Your name, photo, area and Vibhags are visible to members. Choose who sees the rest.',
            ),
            style: text.bodySmall,
          ),
          const SizedBox(height: 10),
          Card(
            child: Column(
              children: _fields.entries
                  .map(
                    (f) => ListTile(
                      title: Text(f.value),
                      trailing: DropdownButton<String>(
                        value: p.privacy[f.key] ?? 'nobody',
                        underline: const SizedBox.shrink(),
                        items: _levels.entries
                            .map(
                              (l) => DropdownMenuItem(
                                value: l.key,
                                child: Text(l.value),
                              ),
                            )
                            .toList(),
                        onChanged: (v) =>
                            v == null ? null : _setPrivacy(f.key, v),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(
                    Icons.circle,
                    size: 14,
                    color: AppColors.ok,
                  ),
                  title: Text(t('Show when I am active')),
                  subtitle: Text(
                    t('Others see "Active now" or when you were last active.'),
                  ),
                  value: p.showActivity,
                  onChanged: (v) => _setPrivacy('show_activity', v),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.videocam_outlined),
                  title: Text(t('Allow video calls')),
                  subtitle: Text(
                    t(
                      'Members see a video call button on your profile and can schedule a call with you.',
                    ),
                  ),
                  value: p.allowCalls,
                  onChanged: (v) => _setPrivacy('allow_calls', v),
                ),
              ],
            ),
          ),
          if (me.profile?.memberId != null) ...[
            const SizedBox(height: 16),
            Card(
              child: ListTile(
                leading: const Icon(
                  Icons.dynamic_feed_rounded,
                  color: AppColors.saffron,
                ),
                title: Text(
                  t('My profile and posts'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  t('How others see you, your posts and followers'),
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () =>
                    openMember(context, widget.session, me.profile!.memberId!),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              leading: const Icon(Icons.lock_outline, color: AppColors.saffron),
              title: Text(
                me.hasPassword ? tr('me.passwordChange') : tr('me.passwordSet'),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(me.passwordHint),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () async {
                await showPasswordSheet(context, widget.session);
                if (mounted) setState(() {});
              },
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              leading: const Icon(
                Icons.event_outlined,
                color: AppColors.saffron,
              ),
              title: Text(
                tr('nav.events'),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(t('Other programmes and your registrations')),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => AllEventsScreen(session: widget.session),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              leading: const Icon(
                Icons.translate_rounded,
                color: AppColors.saffron,
              ),
              title: Text(
                tr('lang.title'),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                appLanguages.firstWhere((l) => l.code == appLang.value).native,
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => showLanguagePicker(
                context,
                save: (c) => widget.session.api.writeCache('lang', c),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: const Icon(
                Icons.star_rate_rounded,
                color: AppColors.saffron,
              ),
              title: Text(
                t('Rate the app'),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(t('Tell others what you think on the store')),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => RateApp.openStore(widget.session),
            ),
          ),
          const SizedBox(height: 16),
          Card(child: AccountLegal(session: widget.session)),
          const SizedBox(height: 24),
          OutlinedButton(
            onPressed: widget.session.signOut,
            style: OutlinedButton.styleFrom(foregroundColor: AppColors.bad),
            child: Text(t('Sign out')),
          ),
        ]),
      ),
    );
  }
}
