import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../l10n.dart';
import '../state/session.dart';
import '../theme.dart';
import '../widgets/area_picker.dart';
import '../widgets/common.dart';

/// Shown once after signing in when name, gender or area is missing – typically after
/// "Continue with Google", which gives only the name and email.
class CompleteProfileScreen extends StatefulWidget {
  const CompleteProfileScreen({super.key, required this.session});
  final Session session;

  @override
  State<CompleteProfileScreen> createState() => _CompleteProfileScreenState();
}

class _CompleteProfileScreenState extends State<CompleteProfileScreen> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(
    text: (widget.session.me?.profile?.fullName ?? '').isNotEmpty
        ? widget.session.me!.profile!.fullName
        : widget.session.me?.name ?? '',
  );
  late final _email = TextEditingController(
    text: widget.session.me?.json['email'] as String? ?? '',
  );
  String? _gender;
  int? _unitId;
  String? _state;
  bool _busy = false;
  String? _error;

  List<String> get _missing => widget.session.me?.missing ?? const [];

  @override
  void initState() {
    super.initState();
    _gender = widget.session.me?.json['gender'] as String?;
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_gender == null) {
      setState(() => _error = t('Please add {x}.', {'x': t('your gender')}));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.session.api.patch('/me/profile', {
        'full_name': _name.text.trim(),
        'gender': _gender,
        'email': _email.text.trim().isEmpty ? null : _email.text.trim(),
        if (_missing.contains('area') && _unitId != null)
          'org_unit_id': _unitId,
        'prant': ?_state,
      });
      await widget.session.refresh();
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
          children: [
            const Icon(
              Icons.how_to_reg_rounded,
              size: 52,
              color: AppColors.saffron,
            ),
            const SizedBox(height: 12),
            Text(
              t('Complete your profile'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              t(
                'A few details so your area office knows you and you see events near you.',
              ),
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 24),
            if (_error != null) ...[
              ErrorBanner(_error!),
              const SizedBox(height: 12),
            ],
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
            DropdownButtonFormField<String>(
              initialValue: _gender,
              decoration: InputDecoration(
                labelText: t('Gender'),
                prefixIcon: const Icon(Icons.wc_rounded),
              ),
              items: [
                DropdownMenuItem(value: 'male', child: Text(t('Male'))),
                DropdownMenuItem(value: 'female', child: Text(t('Female'))),
                DropdownMenuItem(value: 'other', child: Text(t('Other'))),
              ],
              validator: (v) => v == null ? t('Required') : null,
              onChanged: (v) => setState(() => _gender = v),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: InputDecoration(
                labelText: t('Email (optional)'),
                prefixIcon: const Icon(Icons.alternate_email_rounded),
              ),
            ),
            if (_missing.contains('area')) ...[
              const SizedBox(height: 14),
              AreaPicker(
                api: widget.session.api,
                requireDistrict: true,
                onChanged: (id, state) {
                  _unitId = id;
                  _state = state;
                },
              ),
            ],
            const SizedBox(height: 22),
            FilledButton(
              onPressed: _busy ? null : _save,
              child: Text(_busy ? t('Saving…') : t('Continue')),
            ),
            TextButton(
              onPressed: _busy ? null : widget.session.signOut,
              child: Text(t('Sign out')),
            ),
          ],
        ),
      ),
    ),
  );
}
