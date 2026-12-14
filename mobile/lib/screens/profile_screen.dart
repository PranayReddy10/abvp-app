import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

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
import 'feed_screen.dart' show MemberProfileScreen;
import 'events_screen.dart';
import '../widgets/account_legal.dart';
import 'guide/support_screen.dart';

/// The Me tab. Like Instagram / X: my own profile with my posts; the ☰ button opens
/// Settings with everything else. Before a member number exists, Settings is shown directly.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key, required this.session});
  final Session session;

  @override
  Widget build(BuildContext context) {
    final id = session.me?.profile?.memberId;
    if (id == null) return SettingsScreen(session: session, embedded: true);
    return MemberProfileScreen(
      key: ValueKey(id),
      session: session,
      memberId: id,
      asTab: true,
    );
  }
}

/// Settings: account, privacy, help, events, language, legal and sign out.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.session,
    this.embedded = false,
  });
  final Session session;

  /// Shown as the Me tab itself (no member number yet): keeps the name header, no top bar.
  final bool embedded;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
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

  static const _fieldIcons = {
    'mobile': Icons.phone_outlined,
    'email': Icons.mail_outline_rounded,
    'institution': Icons.school_outlined,
    'date_of_birth': Icons.cake_outlined,
  };

  String? _message;
  late final Future<dynamic> _teams = widget.session.api
      .get('/me/teams')
      .catchError((_) => <dynamic>[]);

  void _pickLevel(String field, String label, String? current) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Text(
                t('Who can see: {what}', {'what': label}),
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
            ),
            for (final l in _levels.entries)
              ListTile(
                title: Text(l.value),
                trailing: l.key == (current ?? 'nobody')
                    ? const Icon(Icons.check_rounded, color: AppColors.saffron)
                    : null,
                onTap: () {
                  Navigator.pop(ctx);
                  _setPrivacy(field, l.key);
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  void _showDetails() {
    final me = widget.session.me!;
    final p = me.profile!;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t('My details'), style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 12),
              Fact(t('Mobile'), me.mobile),
              Fact(t('Area'), p.orgUnitLabel ?? ''),
              Fact(
                t('College'),
                [
                  p.institution,
                  p.course,
                  p.studyYear,
                ].whereType<String>().where((s) => s.isNotEmpty).join(' · '),
              ),
              Fact(t('Vibhags'), p.vibhags.map((v) => v.name).join(', ')),
              Fact(t('Bio'), p.bio ?? ''),
              Fact(t('Skills'), p.skills.join(', ')),
              Fact(t('Languages'), p.languages.join(', ')),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  _editAbout();
                },
                child: Text(t('Edit bio, skills and languages')),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _setPrivacy(String field, Object level) async {
    try {
      await widget.session.api.put('/me/privacy', {field: level});
      await widget.session.refresh();
      setState(() => _message = null);
    } on ApiException catch (e) {
      setState(() => _message = e.message);
    }
  }

  Future<void> _setEmailUpdates(bool on) async {
    try {
      await widget.session.api.put('/me/email-updates', {'on': on});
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

    void go(Widget w) =>
        Navigator.push(context, MaterialPageRoute(builder: (_) => w));

    final list = ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: staggered([
        // Account card: who is signed in, tap to edit.
        Material(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => go(EditProfileScreen(session: widget.session)),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.line),
                gradient: const LinearGradient(
                  colors: [AppColors.surface, AppColors.saffronSoft],
                  stops: [0.55, 1],
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(2.5),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: p.verified
                            ? AppColors.verified
                            : AppColors.saffron,
                        width: 2,
                      ),
                    ),
                    child: Initials(p.fullName, size: 58, photoUrl: p.photoUrl),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        NameWithBadge(
                          p.fullName,
                          verified: p.verified,
                          style: text.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                          badgeSize: 17,
                        ),
                        if (p.username?.isNotEmpty ?? false)
                          Text(
                            '@${p.username}',
                            style: text.bodyMedium?.copyWith(
                              color: AppColors.saffronInk,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        if (p.memberId != null)
                          Text(
                            p.memberId!,
                            style: text.bodySmall?.copyWith(
                              fontFamily: 'monospace',
                              color: AppColors.muted,
                            ),
                          ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            p.verified
                                ? const VerifiedBadge(label: true)
                                : StatusPill.forStatus(p.status),
                            if (me.mobileVerified == true)
                              StatusPill(
                                t('Mobile verified'),
                                color: AppColors.ok,
                                background: AppColors.okSoft,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.muted,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_message != null) ...[
          const SizedBox(height: 12),
          ErrorBanner(_message!),
        ],

        _SettingsGroup(t('Account'), [
          _SettingsRow(
            icon: Icons.edit_rounded,
            color: AppColors.saffron,
            title: t('Edit profile'),
            subtitle: t('Photo, name, username, area and more'),
            onTap: () => go(EditProfileScreen(session: widget.session)),
          ),
          _SettingsRow(
            icon: Icons.badge_outlined,
            color: AppColors.info,
            title: t('My details'),
            subtitle: [
              me.mobile,
              p.orgUnitLabel ?? '',
            ].where((x) => x.isNotEmpty).join(' · '),
            onTap: _showDetails,
          ),
          _SettingsRow(
            icon: Icons.lock_outline_rounded,
            color: AppColors.inkSoft,
            title: me.hasPassword
                ? tr('me.passwordChange')
                : tr('me.passwordSet'),
            subtitle: me.passwordHint,
            onTap: () async {
              await showPasswordSheet(context, widget.session);
              if (mounted) setState(() {});
            },
          ),
          _SettingsRow(
            icon: Icons.qr_code_2_rounded,
            color: AppColors.ok,
            title: t('My QR code'),
            onTap: () => go(MyQrScreen(session: widget.session)),
          ),
          _SettingsRow(
            icon: Icons.qr_code_scanner_rounded,
            color: AppColors.verified,
            title: t('Scan'),
            onTap: () => go(ScanQrScreen(session: widget.session)),
          ),
        ]),

        _SettingsGroup(t('Activity'), [
          FutureBuilder<dynamic>(
            future: _teams,
            builder: (context, snap) {
              final n = (snap.data as List?)?.length ?? 0;
              if (n == 0) return const SizedBox.shrink();
              return _SettingsRow(
                icon: Icons.groups_2_outlined,
                color: AppColors.saffron,
                title: t('My teams'),
                subtitle: t('You lead {n} team(s)', {'n': n}),
                onTap: () => go(MyTeamsScreen(session: widget.session)),
              );
            },
          ),
          _SettingsRow(
            icon: Icons.support_agent_rounded,
            color: AppColors.warn,
            title: t('My help requests'),
            onTap: () => openHelp(context, widget.session),
          ),
          _SettingsRow(
            icon: Icons.event_outlined,
            color: AppColors.info,
            title: tr('nav.events'),
            subtitle: t('Other programmes and your registrations'),
            onTap: () => go(AllEventsScreen(session: widget.session)),
          ),
        ]),

        _SettingsGroup(
          t('Privacy'),
          [
            for (final f in _fields.entries)
              _SettingsRow(
                icon: _fieldIcons[f.key] ?? Icons.visibility_outlined,
                color: AppColors.muted,
                title: f.value,
                subtitle: _levels[p.privacy[f.key] ?? 'nobody'],
                onTap: () => _pickLevel(f.key, f.value, p.privacy[f.key]),
              ),
            _SettingsRow(
              icon: Icons.circle,
              color: AppColors.ok,
              title: t('Show when I am active'),
              subtitle: t(
                'Others see "Active now" or when you were last active.',
              ),
              trailing: Switch(
                value: p.showActivity,
                onChanged: (v) => _setPrivacy('show_activity', v),
              ),
            ),
            _SettingsRow(
              icon: Icons.videocam_outlined,
              color: AppColors.verified,
              title: t('Allow video calls'),
              subtitle: t(
                'Members see a video call button on your profile and can schedule a call with you.',
              ),
              trailing: Switch(
                value: p.allowCalls,
                onChanged: (v) => _setPrivacy('allow_calls', v),
              ),
            ),
          ],
          note: t(
            'Your name, photo, area and Vibhags are visible to members. Choose who sees the rest.',
          ),
        ),

        _SettingsGroup(t('App'), [
          _SettingsRow(
            icon: Icons.mail_outline_rounded,
            color: AppColors.info,
            title: t('Email me updates'),
            subtitle: (me.email ?? '').isEmpty
                ? t('Add an email in Edit profile to get news by email.')
                : t(
                    'News about events and the Rashtriya Adhiveshan. Unsubscribe any time.',
                  ),
            onTap: (me.email ?? '').isEmpty
                ? () => go(EditProfileScreen(session: widget.session))
                : null,
            trailing: Switch(
              value: me.emailUpdates,
              onChanged: (me.email ?? '').isEmpty ? null : _setEmailUpdates,
            ),
          ),
          _SettingsRow(
            icon: Icons.translate_rounded,
            color: AppColors.saffron,
            title: tr('lang.title'),
            subtitle: appLanguages
                .firstWhere((l) => l.code == appLang.value)
                .native,
            onTap: () => showLanguagePicker(
              context,
              save: (c) => widget.session.api.writeCache('lang', c),
            ),
          ),
          _SettingsRow(
            icon: Icons.star_rounded,
            color: AppColors.warn,
            title: t('Rate the app'),
            subtitle: t('Tell others what you think on the store'),
            onTap: () => RateApp.openStore(widget.session),
          ),
        ]),

        _SettingsGroup(t('Support and legal'), [
          AccountLegal(session: widget.session),
        ]),

        const SizedBox(height: 20),
        Material(
          color: AppColors.badSoft,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: widget.session.signOut,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.logout_rounded, color: AppColors.bad),
                  const SizedBox(width: 8),
                  Text(
                    t('Sign out'),
                    style: text.titleSmall?.copyWith(
                      color: AppColors.bad,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        FutureBuilder<PackageInfo>(
          future: PackageInfo.fromPlatform(),
          builder: (context, snap) => Text(
            snap.hasData
                ? 'ABVP Connect · ${snap.data!.version} (${snap.data!.buildNumber})'
                : 'ABVP Connect',
            textAlign: TextAlign.center,
            style: text.bodySmall?.copyWith(color: AppColors.muted),
          ),
        ),
      ]),
    );
    if (widget.embedded) {
      return ColoredBox(
        color: AppColors.ground,
        child: SafeArea(child: list),
      );
    }
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: AppBar(title: Text(t('Settings'))),
      body: list,
    );
  }
}

/// A titled group of rows on one white card, like iOS / Instagram settings.
class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup(this.title, this.children, {this.note});
  final String title;
  final List<Widget> children;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 6, bottom: 8),
            child: Text(
              title.toUpperCase(),
              style: text.labelMedium?.copyWith(
                color: AppColors.muted,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
              ),
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.line),
            ),
            clipBehavior: Clip.antiAlias,
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                children: [
                  for (var i = 0; i < children.length; i++) ...[
                    if (i > 0)
                      const Divider(height: 1, indent: 62, endIndent: 0),
                    children[i],
                  ],
                ],
              ),
            ),
          ),
          if (note != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 8, 6, 0),
              child: Text(
                note!,
                style: text.bodySmall?.copyWith(color: AppColors.muted),
              ),
            ),
        ],
      ),
    );
  }
}

/// One settings row: a coloured icon tile, title, optional subtitle, and a
/// chevron (when tappable) or a custom trailing control.
class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.color,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
  });
  final IconData icon;
  final Color color;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 11, 10, 11),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(
                icon,
                color: color,
                size: icon == Icons.circle ? 12 : 20,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: text.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                  if (subtitle?.isNotEmpty ?? false)
                    Text(
                      subtitle!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall?.copyWith(color: AppColors.muted),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            trailing ??
                (onTap != null
                    ? const Icon(
                        Icons.chevron_right_rounded,
                        color: AppColors.muted,
                      )
                    : const SizedBox.shrink()),
          ],
        ),
      ),
    );
  }
}
