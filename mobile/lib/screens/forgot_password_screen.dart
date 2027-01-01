import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api_client.dart';
import '../l10n.dart';
import '../state/session.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Forgot password: a 6-digit code by SMS (or email), then a new password. Signs in at the end.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({
    super.key,
    required this.session,
    this.login = '',
  });
  final Session session;
  final String login;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  late final _login = TextEditingController(text: widget.login);
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _sent = false;
  bool _busy = false;
  bool _show = false;
  String? _error;
  String? _info;

  @override
  void dispose() {
    _login.dispose();
    _code.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_login.text.trim().isEmpty) {
      setState(() => _error = t('Enter your mobile number or email.'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final msg = await widget.session.forgotPassword(_login.text.trim());
      if (mounted) {
        setState(() {
          _sent = true;
          _info = msg;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reset() async {
    if (_code.text.length != 6) {
      setState(() => _error = t('Enter the 6-digit code.'));
      return;
    }
    if (_password.text.length < 8) {
      setState(() => _error = tr('signin.short'));
      return;
    }
    if (_password.text != _confirm.text) {
      setState(() => _error = t('The two passwords do not match.'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.session.resetPassword(
        _login.text.trim(),
        _code.text,
        _password.text,
      );
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: AppBar(title: Text(tr('signin.forgotTitle'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        children: [
          Text(
            _sent
                ? t('Enter the code and choose a new password.')
                : t(
                    'Enter the mobile number (or email) of your account. We will send a 6-digit code to reset your password.',
                  ),
            style: text.bodyMedium?.copyWith(color: AppColors.muted),
          ),
          const SizedBox(height: 20),
          if (_error != null) ...[
            ErrorBanner(_error!),
            const SizedBox(height: 16),
          ],
          if (_sent && (_info ?? '').isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.okSoft,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Text(
                _info!,
                style: const TextStyle(
                  color: AppColors.ok,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
          TextField(
            controller: _login,
            enabled: !_sent,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.username],
            decoration: InputDecoration(
              labelText: t('Mobile number or email'),
              prefixIcon: const Icon(Icons.person_outline),
            ),
            onSubmitted: (_) => _sent ? null : _send(),
          ),
          if (!_sent) ...[
            const SizedBox(height: 18),
            FilledButton(
              onPressed: _busy ? null : _send,
              child: Text(_busy ? tr('signin.sending') : t('Send code')),
            ),
          ] else ...[
            const SizedBox(height: 14),
            TextField(
              controller: _code,
              keyboardType: TextInputType.number,
              autofillHints: const [AutofillHints.oneTimeCode],
              maxLength: 6,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: AppText.large,
                letterSpacing: 12,
                fontWeight: FontWeight.w700,
              ),
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                counterText: '',
                hintText: '••••••',
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _password,
              obscureText: !_show,
              autofillHints: const [AutofillHints.newPassword],
              decoration: InputDecoration(
                labelText: tr('signin.newPassword'),
                prefixIcon: const Icon(Icons.lock_outline),
                suffixIcon: IconButton(
                  tooltip: _show ? t('Hide') : t('Show'),
                  icon: Icon(
                    _show
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                  ),
                  onPressed: () => setState(() => _show = !_show),
                ),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _confirm,
              obscureText: !_show,
              autofillHints: const [AutofillHints.newPassword],
              decoration: InputDecoration(
                labelText: t('Confirm password'),
                prefixIcon: const Icon(Icons.lock_reset_rounded),
              ),
              onSubmitted: (_) => _reset(),
            ),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: _busy ? null : _reset,
              child: Text(
                _busy ? tr('signin.checking') : t('Set new password'),
              ),
            ),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => setState(() {
                      _sent = false;
                      _code.clear();
                      _error = null;
                    }),
              child: Text(t('Send the code again')),
            ),
          ],
        ],
      ),
    );
  }
}
