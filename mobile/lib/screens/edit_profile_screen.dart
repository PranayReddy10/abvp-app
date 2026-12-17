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
  bool _public = true;
  String? _gender;
  DateTime? _dob;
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
    _public = p?['public_profile'] != false;
    _gender = (p?['gender'] as String?) ?? (_json['gender'] as String?);
    final d = p?['date_of_birth'] as String?;
    _dob = d == null ? null : DateTime.tryParse(d);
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

  @override
  Widget build(BuildContext context) {
    final photoUrl = _profile?['photo_url'] as String?;
    final approved = _profile?['membership_status'] == 'approved';
    return Scaffold(
      appBar: AppBar(title: Text(t('Edit profile'))),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
          children: [
            FadeSlideIn(
              child: Center(
                child: GestureDetector(
                  onTap: _photoSheet,
                  child: Stack(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            colors: [AppColors.saffron, AppColors.saffronDeep],
                          ),
                        ),
                        child: CircleAvatar(
                          radius: 56,
                          backgroundColor: Colors.white,
                          backgroundImage: _photo != null
                              ? FileImage(_photo!)
                              : (photoUrl != null
                                        ? NetworkImage(photoUrl)
                                        : null)
                                    as ImageProvider?,
                          child: _photo == null && photoUrl == null
                              ? Text(
                                  _name.text.isEmpty
                                      ? '?'
                                      : _name.text.trim()[0].toUpperCase(),
                                  style: const TextStyle(
                                    fontSize: 40,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.saffron,
                                  ),
                                )
                              : null,
                        ),
                      ),
                      Positioned(
                        right: 2,
                        bottom: 2,
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppColors.ink,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 3),
                          ),
                          child: const Icon(
                            Icons.photo_camera_rounded,
                            color: Colors.white,
                            size: 18,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Center(
              child: TextButton(
                onPressed: _photoSheet,
                child: Text(
                  _photo != null || photoUrl != null
                      ? t('Change photo')
                      : t('Add photo'),
                ),
              ),
            ),
            if (_error != null) ...[
              ErrorBanner(_error!),
              const SizedBox(height: 12),
            ],
            _Group(t('About you')),
            // The ABVP member number: shown first, it cannot be changed.
            if ((_profile?['member_id'] as String?)?.isNotEmpty ?? false) ...[
              TextFormField(
                initialValue: _profile!['member_id'] as String,
                readOnly: true,
                enableInteractiveSelection: true,
                decoration: InputDecoration(
                  labelText: t('ABVP member number'),
                  prefixIcon: const Icon(Icons.badge_outlined),
                  suffixIcon: IconButton(
                    tooltip: t('Copy'),
                    icon: const Icon(Icons.copy_rounded, size: 20),
                    onPressed: () {
                      Clipboard.setData(
                        ClipboardData(text: _profile!['member_id'] as String),
                      );
                      ScaffoldMessenger.of(context)
                          .showSnackBar(SnackBar(content: Text(t('Copied'))));
                    },
                  ),
                  helperText: t('Your permanent number – it never changes'),
                ),
              ),
              const SizedBox(height: 14),
            ],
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
                        color: _unOk! ? Colors.green : Colors.red,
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
                      style: const TextStyle(color: Colors.red, fontSize: 13),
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
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: t('Full name'),
                prefixIcon: Icon(Icons.person_outline),
              ),
              validator: (v) =>
                  (v ?? '').trim().length < 2 ? t('Enter your name') : null,
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              initialValue: _gender,
              decoration: InputDecoration(
                labelText: t('Gender'),
                prefixIcon: Icon(Icons.wc_rounded),
              ),
              items: [
                DropdownMenuItem(value: 'male', child: Text(t('Male'))),
                DropdownMenuItem(value: 'female', child: Text(t('Female'))),
                DropdownMenuItem(value: 'other', child: Text(t('Other'))),
              ],
              onChanged: (v) => setState(() => _gender = v),
            ),
            const SizedBox(height: 14),
            InkWell(
              onTap: _pickDob,
              borderRadius: BorderRadius.circular(16),
              child: InputDecorator(
                decoration: InputDecoration(
                  labelText: t('Date of birth'),
                  prefixIcon: Icon(Icons.cake_outlined),
                ),
                child: Text(
                  _dob == null
                      ? t('Choose')
                      : '${_dob!.day.toString().padLeft(2, '0')}/${_dob!.month.toString().padLeft(2, '0')}/${_dob!.year}',
                ),
              ),
            ),
            const SizedBox(height: 14),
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
                    saved.isNotEmpty && v.text.trim().toLowerCase() == saved;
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
                  prefixIcon: Icon(Icons.mail_outline_rounded),
                ),
              ),
            ),
            _Group(t('Area')),
            if (approved && _unit != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  t(
                    t(
                      'Your area is {x}. To move to another area, your district office changes it.',
                    ),
                    {
                      'x': (_unit!['label'] as String?)?.isNotEmpty == true
                          ? _unit!['label']
                          : _unit!['name'],
                    },
                  ),
                  style: const TextStyle(color: AppColors.muted),
                ),
              ),
            AreaPicker(
              api: widget.session.api,
              requireDistrict: true,
              initialStateId: _unit?['state_id'] as int?,
              initialDistrictId: _unit?['district_id'] as int?,
              onChanged: (id, state) {
                _unitId = id;
                _stateName = state;
              },
            ),
            _Group(t('Study and work')),
            TextFormField(
              controller: _institution,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: t('College / institution'),
                prefixIcon: Icon(Icons.school_outlined),
              ),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _course,
              decoration: InputDecoration(
                labelText: t('Course'),
                prefixIcon: Icon(Icons.menu_book_outlined),
              ),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _occupation,
              decoration: InputDecoration(
                labelText: t('Occupation'),
                prefixIcon: Icon(Icons.work_outline),
              ),
            ),
            const SizedBox(height: 14),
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
            const SizedBox(height: 6),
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
            const SizedBox(height: 10),
            FilledButton(
              onPressed: _busy ? null : _save,
              child: Text(_busy ? t('Saving…') : t('Save profile')),
            ),
          ],
        ),
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(0, 22, 0, 12),
    child: Text(
      text.toUpperCase(),
      style: const TextStyle(
        fontSize: 12,
        letterSpacing: 1.1,
        fontWeight: FontWeight.w800,
        color: AppColors.muted,
      ),
    ),
  );
}

/// The mobile or email box with "Verify" beside it (admin: Settings → Sign-in → "Verify mobile and
/// email in the profile"). The code comes by SMS or email and is typed right below; then a green ✓.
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
                    fontSize: 13,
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
              style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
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
                    fontSize: 12.5,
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
                          fontSize: 22,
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
              style: const TextStyle(color: AppColors.bad, fontSize: 13),
            ),
          ),
      ],
    );
  }
}
