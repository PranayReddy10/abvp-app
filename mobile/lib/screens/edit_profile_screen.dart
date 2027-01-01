import 'dart:async';
import 'dart:io';

import '../l10n.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../api/api_client.dart';
import '../state/session.dart';
import '../theme.dart';
import '../widgets/area_picker.dart';
import '../widgets/form_kit.dart';
import 'journey_screen.dart';
import 'feed_screen.dart' show InstagramGlyph;
import '../widgets/common.dart';
import '../analytics.dart';
import '../widgets/motion.dart';

/// Everything about me in one place: photo, name, gender, date of birth, email, area, college,
/// occupation and a short bio.
class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key, required this.session});
  final Session session;

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen>
    with TrackScreen {
  @override
  String get screenName => 'Edit profile';

  final _form = GlobalKey<FormState>();
  late final TextEditingController _username;
  late final TextEditingController _name;
  late final TextEditingController _email;
  late final TextEditingController _institution;
  late final TextEditingController _course;
  late final TextEditingController _occupation;
  late final TextEditingController _bio;
  late final TextEditingController _instagram;
  late final TextEditingController _facebook;
  late final TextEditingController _skills;
  late final TextEditingController _langs;
  bool _public = true;
  String? _gender;
  DateTime? _dob;
  String? _blood;
  int? _unitId;
  String? _stateName;
  File? _photo;
  bool _busy = false;
  String? _error;

  Map<String, dynamic> get _json => widget.session.me!.json;
  Map<String, dynamic>? get _profile =>
      _json['profile'] as Map<String, dynamic>?;
  Map<String, dynamic>? get _unit =>
      _profile?['org_unit'] as Map<String, dynamic>?;

  @override
  void initState() {
    super.initState();
    final p = _profile;
    _username = TextEditingController(text: p?['username'] as String? ?? '');
    _name = TextEditingController(
      text: (p?['full_name'] as String?) ?? (_json['name'] as String?) ?? '',
    );
    _email = TextEditingController(text: _json['email'] as String? ?? '');
    _institution = TextEditingController(
      text:
          (p?['institution'] as String?) ??
          (_json['institution'] as String?) ??
          '',
    );
    _course = TextEditingController(text: p?['course'] as String? ?? '');
    _occupation = TextEditingController(
      text: _json['occupation'] as String? ?? '',
    );
    _bio = TextEditingController(text: p?['bio'] as String? ?? '');
    final socials = p?['socials'] as Map?;
    _instagram = TextEditingController(
      text: (socials?['instagram'] as Map?)?['handle'] as String? ?? '',
    );
    _facebook = TextEditingController(
      text: (socials?['facebook'] as Map?)?['handle'] as String? ?? '',
    );
    _skills = TextEditingController(
      text: ((p?['skills'] as List?) ?? const []).join(', '),
    );
    _langs = TextEditingController(
      text: ((p?['languages'] as List?) ?? const []).join(', '),
    );
    _public = p?['public_profile'] != false;
    _gender = (p?['gender'] as String?) ?? (_json['gender'] as String?);
    final d = p?['date_of_birth'] as String?;
    _dob = d == null ? null : DateTime.tryParse(d);
    _blood = p?['blood_group'] as String?;
    _unitId = _unit?['id'] as int?;
  }

  // Live "is this @username free?" check while typing, like Instagram.
  Timer? _unTimer;
  String? _unMsg;
  bool? _unOk;
  String? _unSuggestion;

  String get _cleanUsername =>
      _username.text.trim().toLowerCase().replaceFirst(RegExp(r'^@'), '');

  void _checkUsername() {
    _unTimer?.cancel();
    final u = _cleanUsername;
    if (u.isEmpty || u == (_profile?['username'] as String? ?? '')) {
      setState(() {
        _unOk = null;
        _unMsg = null;
      });
      return;
    }
    _unTimer = Timer(const Duration(milliseconds: 450), () async {
      try {
        final r = await widget.session.api.get(
          '/me/username-check?u=${Uri.encodeQueryComponent(u)}',
        ) as Map<String, dynamic>;
        if (!mounted || u != _cleanUsername) return;
        setState(() {
          _unOk = r['available'] == true;
          _unMsg = r['message'] as String?;
          _unSuggestion = r['suggestion'] as String?;
        });
      } catch (_) {
        /* offline: the save will tell */
      }
    });
  }

  @override
  void dispose() {
    _unTimer?.cancel();
    super.dispose();
  }

  Future<void> _pick(ImageSource source) async {
    Navigator.pop(context);
    final x = await ImagePicker().pickImage(
      source: source,
      maxWidth: 1200,
      imageQuality: 85,
      preferredCameraDevice: CameraDevice.front,
    );
    if (x != null) setState(() => _photo = File(x.path));
  }

  void _photoSheet() => showModalBottomSheet<void>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: Text(t('Take a photo')),
            onTap: () => _pick(ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: Text(t('Choose from gallery')),
            onTap: () => _pick(ImageSource.gallery),
          ),
        ],
      ),
    ),
  );

  Future<void> _pickDob() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _dob ?? DateTime(now.year - 20),
      firstDate: DateTime(now.year - 60),
      lastDate: DateTime(now.year - 14),
    );
    if (d != null) setState(() => _dob = d);
  }

  static List<String> _split(String s) =>
      s.split(',').map((x) => x.trim()).where((x) => x.isNotEmpty).toList();

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final api = widget.session.api;
    try {
      await api.patch('/me/profile', {
        if (_cleanUsername.isNotEmpty &&
            _cleanUsername != (_profile?['username'] as String? ?? ''))
          'username': _cleanUsername,
        'full_name': _name.text.trim(),
        'gender': _gender,
        'blood_group': _blood,
        'date_of_birth': _dob == null
            ? null
            : '${_dob!.year}-${_dob!.month.toString().padLeft(2, '0')}-${_dob!.day.toString().padLeft(2, '0')}',
        'email': _email.text.trim().isEmpty ? null : _email.text.trim(),
        'institution': _institution.text.trim().isEmpty
            ? null
            : _institution.text.trim(),
        'course': _course.text.trim().isEmpty ? null : _course.text.trim(),
        'occupation': _occupation.text.trim().isEmpty
            ? null
            : _occupation.text.trim(),
        'bio': _bio.text.trim().isEmpty ? null : _bio.text.trim(),
        'instagram': _instagram.text.trim().isEmpty
            ? null
            : _instagram.text.trim(),
        'facebook': _facebook.text.trim().isEmpty
            ? null
            : _facebook.text.trim(),
        'skills': _split(_skills.text),
        'languages': _split(_langs.text),
        'public_profile': _public,
        if (_unitId != null && _unitId != _unit?['id']) 'org_unit_id': _unitId,
        'prant': ?_stateName,
      });
      if (_photo != null) await api.upload('/me/photo', 'photo', _photo!);
      await widget.session.refresh();
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(t('Profile saved'))));
      }
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String get _dobText => _dob == null
      ? ''
      : '${_dob!.day.toString().padLeft(2, '0')}/${_dob!.month.toString().padLeft(2, '0')}/${_dob!.year}';

  Widget _header(String? photoUrl) {
    final memberId = _profile?['member_id'] as String?;
    final avatar = CircleAvatar(
      radius: 44,
      backgroundColor: Colors.white,
      backgroundImage: _photo != null
          ? FileImage(_photo!)
          : (photoUrl != null ? NetworkImage(photoUrl) : null)
                as ImageProvider?,
      child: _photo == null && photoUrl == null
          ? Text(
              _name.text.trim().isEmpty
                  ? '?'
                  : _name.text.trim()[0].toUpperCase(),
              style: const TextStyle(
                fontSize: AppText.hero,
                fontWeight: FontWeight.w800,
                color: AppColors.saffron,
              ),
            )
          : null,
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.saffron, AppColors.saffronDeep, AppColors.ink],
          stops: [0, 0.45, 1],
        ),
      ),
      child: Row(
        children: [
          Semantics(
            button: true,
            label: t('Change photo'),
            child: GestureDetector(
              onTap: _photoSheet,
              child: Stack(
                children: [
                  Container(
                    padding: const EdgeInsets.all(3),
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                    child: avatar,
                  ),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: AppColors.ink,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                      child: const Icon(
                        Icons.photo_camera_rounded,
                        color: Colors.white,
                        size: 15,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _name,
                  builder: (_, v, _) => Text(
                    v.text.trim().isEmpty ? t('Your name') : v.text.trim(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: AppText.section,
                      fontWeight: FontWeight.w800,
                      height: 1.15,
                    ),
                  ),
                ),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _username,
                  builder: (_, _, _) => Text(
                    _cleanUsername.isEmpty ? '' : '@$_cleanUsername',
                    style: const TextStyle(color: Colors.white70),
                  ),
                ),
                if (memberId != null && memberId.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Material(
                    color: Colors.white.withValues(alpha: 0.16),
                    shape: const StadiumBorder(),
                    child: InkWell(
                      customBorder: const StadiumBorder(),
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: memberId));
                        ScaffoldMessenger.of(context)
                            .showSnackBar(SnackBar(content: Text(t('Copied'))));
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.badge_outlined,
                              color: Colors.white,
                              size: 15,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                memberId,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: AppText.label,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            const Icon(
                              Icons.copy_rounded,
                              color: Colors.white70,
                              size: 13,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 4),
                TextButton(
                  onPressed: _photoSheet,
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    _photo != null || photoUrl != null
                        ? t('Change photo')
                        : t('Add photo'),
                    style: const TextStyle(
                      decoration: TextDecoration.underline,
                      decorationColor: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _journeyCard() {
    final summary = _profile?['journey_summary'] as String?;
    return FormCard(
      title: t('My ABVP journey'),
      subtitle:
          summary ??
          t(
            'Your years in ABVP, responsibilities you held and what you do now.',
          ),
      icon: Icons.auto_awesome_rounded,
      color: AppColors.warn,
      trailing: const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
      children: [
        OutlinedButton.icon(
          onPressed: () async {
            await Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => JourneyScreen(session: widget.session),
              ),
            );
            if (mounted) setState(() {});
          },
          icon: Icon(summary == null ? Icons.add_rounded : Icons.edit_rounded),
          label: Text(
            summary == null ? t('Add my journey') : t('Edit my journey'),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final photoUrl = _profile?['photo_url'] as String?;
    final approved = _profile?['membership_status'] == 'approved';
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: AppBar(title: Text(t('Edit profile'))),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton.icon(
          onPressed: _busy ? null : _save,
          icon: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.check_rounded),
          label: Text(_busy ? t('Saving…') : t('Save profile')),
        ),
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            FadeSlideIn(child: _header(photoUrl)),
            if (_error != null) ...[
              ErrorBanner(_error!),
              const SizedBox(height: 12),
            ],
            FormCard(
              title: t('Basic details'),
              icon: Icons.person_rounded,
              children: [
                TextFormField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    labelText: t('Full name'),
                    prefixIcon: const Icon(Icons.person_outline),
                  ),
                  validator: (v) =>
                      (v ?? '').trim().length < 2 ? t('Enter your name') : null,
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _username,
                  autocorrect: false,
                  enableSuggestions: false,
                  textCapitalization: TextCapitalization.none,
                  maxLength: 31,
                  onChanged: (_) => _checkUsername(),
                  decoration: InputDecoration(
                    labelText: t('Username'),
                    prefixText: '@',
                    prefixIcon: const Icon(Icons.link_rounded),
                    counterText: '',
                    helperText:
                        'abvpconnect.org/@${_cleanUsername.isEmpty ? 'username' : _cleanUsername}',
                    suffixIcon: _unOk == null
                        ? null
                        : Icon(
                            _unOk! ? Icons.check_circle : Icons.error_outline,
                            color: _unOk! ? AppColors.ok : AppColors.bad,
                          ),
                  ),
                ),
                if (_unOk == false && _unMsg != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4, left: 12),
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      children: [
                        Text(
                          _unMsg!,
                          style: const TextStyle(
                            color: AppColors.bad,
                            fontSize: AppText.small,
                          ),
                        ),
                        if (_unSuggestion != null)
                          TextButton(
                            onPressed: () {
                              _username.text = _unSuggestion!;
                              _checkUsername();
                            },
                            child: Text('${t('Use')} @$_unSuggestion'),
                          ),
                      ],
                    ),
                  ),
                const SizedBox(height: 14),
                GenderPills(
                  value: _gender,
                  onChanged: (v) => setState(() => _gender = v),
                ),
                const SizedBox(height: 16),
                PickerField(
                  label: t('Date of birth'),
                  icon: Icons.cake_outlined,
                  value: _dobText,
                  placeholder: t('Choose'),
                  onTap: _pickDob,
                ),
                const SizedBox(height: 16),
                PickerField(
                  label: t('Blood group'),
                  icon: Icons.bloodtype_outlined,
                  value: _blood,
                  placeholder: t('Not added'),
                  onTap: () async {
                    final v = await showSearchPicker<String>(
                      context: context,
                      title: t('Blood group'),
                      searchHint: t('Blood group'),
                      selected: _blood,
                      items: [
                        for (final g in const [
                          'A+',
                          'A-',
                          'B+',
                          'B-',
                          'AB+',
                          'AB-',
                          'O+',
                          'O-',
                        ])
                          PickItem(g, g),
                      ],
                    );
                    if (v != null) setState(() => _blood = v);
                  },
                ),
              ],
            ),
            FormCard(
              title: t('Contact'),
              subtitle: t('Never shown on your public profile.'),
              icon: Icons.call_rounded,
              color: AppColors.ok,
              children: [
                if (widget.session.me?.mobile != null) ...[
                  _VerifyField(
                    session: widget.session,
                    type: 'mobile',
                    verified: widget.session.me!.mobileVerified,
                    canVerify: true,
                    child: TextFormField(
                      initialValue: widget.session.me!.mobile,
                      enabled: false,
                      decoration: InputDecoration(
                        labelText: t('Mobile'),
                        prefixIcon: const Icon(Icons.phone_iphone),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _email,
                  builder: (context, v, field) {
                    final me = widget.session.me;
                    final saved = (me?.email ?? '').toLowerCase();
                    final same =
                        saved.isNotEmpty &&
                        v.text.trim().toLowerCase() == saved;
                    return _VerifyField(
                      session: widget.session,
                      type: 'email',
                      verified: same && (me?.emailVerified ?? false),
                      canVerify: same,
                      hint: v.text.trim().isNotEmpty && !same
                          ? t('Save your new email, then verify it.')
                          : null,
                      child: field!,
                    );
                  },
                  child: TextFormField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    decoration: InputDecoration(
                      labelText: t('Email (optional)'),
                      prefixIcon: const Icon(Icons.mail_outline_rounded),
                    ),
                  ),
                ),
              ],
            ),
            FormCard(
              title: t('Your area'),
              subtitle: approved && _unit != null
                  ? t(
                      'Your area is {x}. To move to another area, your district office changes it.',
                      {
                        'x': (_unit!['label'] as String?)?.isNotEmpty == true
                            ? _unit!['label']
                            : _unit!['name'],
                      },
                    )
                  : t('So you see events and people near you.'),
              icon: Icons.place_rounded,
              color: AppColors.info,
              children: [
                AreaPicker(
                  api: widget.session.api,
                  requireDistrict: true,
                  initialStateId: _unit?['state_id'] as int?,
                  initialVibhagId: _unit?['vibhag_id'] as int?,
                  initialDistrictId: _unit?['district_id'] as int?,
                  onChanged: (id, state) {
                    _unitId = id;
                    _stateName = state;
                  },
                ),
              ],
            ),
            FormCard(
              title: t('Study and work'),
              icon: Icons.school_rounded,
              color: AppColors.inkSoft,
              children: [
                TextFormField(
                  controller: _institution,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    labelText: t('College / institution'),
                    prefixIcon: const Icon(Icons.school_outlined),
                  ),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _course,
                  decoration: InputDecoration(
                    labelText: t('Course'),
                    prefixIcon: const Icon(Icons.menu_book_outlined),
                  ),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _occupation,
                  decoration: InputDecoration(
                    labelText: t('Occupation'),
                    prefixIcon: const Icon(Icons.work_outline),
                  ),
                ),
              ],
            ),
            FormCard(
              title: t('About you'),
              subtitle: t('Shown on your profile.'),
              icon: Icons.format_quote_rounded,
              color: AppColors.saffronDeep,
              children: [
                TextFormField(
                  controller: _bio,
                  maxLines: 3,
                  maxLength: 500,
                  decoration: InputDecoration(
                    labelText: t('Short bio'),
                    alignLabelWithHint: true,
                  ),
                ),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _skills,
                  decoration: InputDecoration(
                    labelText: t('Skills'),
                    hintText: t('Public speaking, Poster design'),
                    prefixIcon: const Icon(Icons.star_outline_rounded),
                    helperText: t('Separate with commas'),
                  ),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _langs,
                  decoration: InputDecoration(
                    labelText: t('Languages'),
                    hintText: t('Telugu, Hindi, English'),
                    prefixIcon: const Icon(Icons.translate_rounded),
                    helperText: t('Separate with commas'),
                  ),
                ),
              ],
            ),
            if (widget.session.journeyOn) _journeyCard(),
            FormCard(
              title: t('Social links'),
              icon: Icons.link_rounded,
              color: const Color(0xFFDD2A7B),
              children: [
                TextFormField(
                  controller: _instagram,
                  autocorrect: false,
                  keyboardType: TextInputType.url,
                  decoration: InputDecoration(
                    labelText: t('Instagram'),
                    hintText: t('Username or profile link'),
                    prefixIcon: const Padding(
                      padding: EdgeInsets.all(14),
                      child: InstagramGlyph(size: 20, color: Color(0xFFDD2A7B)),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _facebook,
                  autocorrect: false,
                  keyboardType: TextInputType.url,
                  decoration: InputDecoration(
                    labelText: t('Facebook'),
                    hintText: t('Username or profile link'),
                    prefixIcon: const Icon(Icons.facebook),
                  ),
                ),
              ],
            ),
            FormCard(
              title: t('Privacy'),
              icon: Icons.shield_outlined,
              color: AppColors.muted,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _public,
                  onChanged: (v) => setState(() => _public = v),
                  title: Text(
                    t('Public profile'),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    t(
                      'Anyone with the link can see your name, photo, district, bio and posts for all members. Phone, email, college and date of birth are never shown.',
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _VerifyField extends StatefulWidget {
  const _VerifyField({
    required this.session,
    required this.type,
    required this.verified,
    required this.canVerify,
    required this.child,
    this.hint,
  });

  final Session session;
  final String type; // 'mobile' or 'email'
  final bool verified;
  final bool canVerify;
  final String? hint;
  final Widget child;

  @override
  State<_VerifyField> createState() => _VerifyFieldState();
}

class _VerifyFieldState extends State<_VerifyField> {
  final _code = TextEditingController();
  String? _sentTo;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final d = await widget.session.api.post('/me/verify/send', {
        'type': widget.type,
      });
      setState(() {
        _sentTo = d['to'] as String?;
        _code.clear();
      });
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirm() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.session.api.post('/me/verify/confirm', {
        'type': widget.type,
        'code': _code.text,
      });
      await widget.session.refresh();
      if (mounted) setState(() => _sentTo = null);
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!(widget.session.me?.verifyContacts ?? false)) return widget.child;
    final side = widget.verified
        ? Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: AppColors.okSoft,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.check_rounded, size: 16, color: AppColors.ok),
                const SizedBox(width: 4),
                Text(
                  t('Verified'),
                  style: const TextStyle(
                    color: AppColors.ok,
                    fontWeight: FontWeight.w700,
                    fontSize: AppText.small,
                  ),
                ),
              ],
            ),
          )
        : TextButton(
            onPressed: _busy || !widget.canVerify ? null : _send,
            child: Text(
              _busy && _sentTo == null
                  ? t('Sending…')
                  : _sentTo != null
                  ? t('Resend')
                  : t('Verify'),
            ),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: widget.child),
            const SizedBox(width: 8),
            side,
          ],
        ),
        if (widget.hint != null && !widget.verified)
          Padding(
            padding: const EdgeInsets.only(top: 4, left: 4),
            child: Text(
              widget.hint!,
              style: const TextStyle(
                color: AppColors.muted,
                fontSize: AppText.label,
              ),
            ),
          ),
        if (_sentTo != null && !widget.verified)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.ground,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  t('Code sent to {x}', {'x': _sentTo!}),
                  style: const TextStyle(
                    color: AppColors.muted,
                    fontSize: AppText.label,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _code,
                        autofocus: true,
                        keyboardType: TextInputType.number,
                        maxLength: 6,
                        autofillHints: const [AutofillHints.oneTimeCode],
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: AppColors.ink,
                          fontSize: AppText.section,
                          letterSpacing: 8,
                          fontWeight: FontWeight.w700,
                        ),
                        onChanged: (v) {
                          setState(() {});
                          if (v.length == 6 && !_busy) _confirm();
                        },
                        decoration: const InputDecoration(
                          counterText: '',
                          hintText: '••••••',
                          filled: true,
                          fillColor: AppColors.surface,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 14,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(96, 52),
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                      ),
                      onPressed: _busy || _code.text.length != 6
                          ? null
                          : _confirm,
                      child: Text(_busy ? t('Checking…') : t('Confirm')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 4),
            child: Text(
              _error!,
              style: const TextStyle(
                color: AppColors.bad,
                fontSize: AppText.small,
              ),
            ),
          ),
      ],
    );
  }
}
