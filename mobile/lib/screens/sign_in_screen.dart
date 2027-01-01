import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../api/api_client.dart';
import '../state/session.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/motion.dart';
import '../widgets/area_picker.dart';
import '../widgets/form_kit.dart';
import '../l10n.dart';
import 'legal_screen.dart';
import '../app_info.dart';
import '../brand.dart';
import 'forgot_password_screen.dart';

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, required this.session});
  final Session session;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen>
    with WidgetsBindingObserver {
  final _mobile = TextEditingController();
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _confirm = TextEditingController();
  String? _gender;
  int? _unitId;

  /// code: SMS code · password: mobile + password · create: new account with a password.
  String _mode = 'code';
  bool _showPassword = false;
  String? _sentTo;
  String? _error;
  bool _googleHelp = false;
  bool _busy = false;
  ({String linkToken, String email, String? name})? _googleLink;

  /// Which account the link above is for: 'google' or 'apple'.
  String _linkVia = 'google';

  /// Sign in with Apple: iPhone only, when switched on in the admin panel.
  bool get _showApple =>
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.iOS &&
      widget.session.appleEnabled &&
      _googleLink == null;

  /// Google sign-up onto a number that already has an account: its password, once.
  bool _needAccountPassword = false;

  /// The code step is confirming a new account's mobile (not signing in).
  bool _signupStep = false;

  @override
  void initState() {
    super.initState();
    if (!widget.session.otpEnabled) _mode = 'password';
    widget.session.addListener(_onSession);
    WidgetsBinding.instance.addObserver(this);
    // Ask the server again: the first try at launch can fail on a new iPhone.
    widget.session.loadOptions(tries: 5);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed)
      widget.session.loadOptions(tries: 2);
  }

  void _onSession() {
    if (!mounted) return;
    // Options can arrive after the screen opens: redraw for the buttons they switch on.
    final toPassword = !widget.session.otpEnabled && _mode == 'code';
    if (toPassword) FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      if (toPassword) _mode = 'password';
    });
  }

  @override
  void dispose() {
    widget.session.removeListener(_onSession);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _google() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final link = await widget.session.signInWithGoogle();
      if (link != null && mounted) {
        setState(() {
          _googleLink = link;
          _linkVia = 'google';
          // With codes off a Google sign-up is just the details and the mobile – no password.
          if (!widget.session.otpEnabled) {
            _mode = 'create';
            if (_name.text.isEmpty) _name.text = link.name ?? '';
            if (_email.text.isEmpty) _email.text = link.email;
          }
        });
      }
    } on GoogleSignInException catch (e) {
      final why = googleFailureMessage(e);
      if (why != null && mounted) {
        setState(() {
          _error = why;
          _googleHelp = why == googleSetupMessage;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = t(
            'Google sign-in is not available on this device. Use your mobile number.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _apple() async {
    setState(() {
      _busy = true;
      _error = null;
      _googleHelp = false;
    });
    try {
      final link = await widget.session.signInWithApple();
      if (link != null && mounted) {
        setState(() {
          _googleLink = link;
          _linkVia = 'apple';
          if (!widget.session.otpEnabled) {
            _mode = 'create';
            if (_name.text.isEmpty) _name.text = link.name ?? '';
            if (_email.text.isEmpty) _email.text = link.email;
          }
        });
      }
    } on SignInWithAppleAuthorizationException catch (e) {
      if (e.code != AuthorizationErrorCode.canceled && mounted) {
        setState(
          () => _error = t(
            'Apple sign-in did not finish. Try again or use your mobile number.',
          ),
        );
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = t(
            'Apple sign-in is not available on this device. Use your mobile number.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _appleButton() => FilledButton.icon(
    onPressed: _busy ? null : _apple,
    style: FilledButton.styleFrom(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      minimumSize: const Size.fromHeight(56),
    ),
    icon: const Icon(Icons.apple, size: 24),
    label: Text(tr('signin.apple')),
  );

  Future<void> _forgot() async {
    final done = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ForgotPasswordScreen(
          session: widget.session,
          login: _mobile.text.trim(),
        ),
      ),
    );
    if (done == true && mounted) setState(() => _error = null);
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on ApiException catch (e) {
      setState(() {
        _error = e.message;
        if (e.code == 'ACCOUNT_EXISTS_LINK') _needAccountPassword = true;
        // No account uses this mobile or email: switch to "Create account" with it filled in.
        if (e.code == 'ACCOUNT_NOT_FOUND') {
          final typed = _mobile.text.trim();
          if (typed.contains('@')) {
            if (_email.text.isEmpty) _email.text = typed;
            _mobile.clear();
          }
          _password.clear();
          _confirm.clear();
          _sentTo = null;
          _mode = 'create';
          _error = t('No account uses {x} yet. Create one below.', {
            'x': typed,
          });
        }
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final top = MediaQuery.paddingOf(context).top;

    return Scaffold(
      backgroundColor: AppColors.ground,
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          // Brand band: saffron into ink, with the torch.
          AnnotatedRegion<SystemUiOverlayStyle>(
            value: lightStatusBar,
            child: Container(
              padding: EdgeInsets.fromLTRB(24, top + 36, 24, 44),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    AppColors.saffron,
                    AppColors.saffronDeep,
                    AppColors.ink,
                  ],
                  stops: [0, 0.35, 1],
                ),
              ),
              child: FadeSlideIn(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        // The ABVP emblem in a soft white ring.
                        Container(
                          width: 64,
                          height: 64,
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.18),
                                blurRadius: 14,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: const BrandLogo(),
                        ),
                        const Spacer(),
                        LanguageButton(
                          light: true,
                          save: (c) => widget.session.api.writeCache('lang', c),
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    const Text(
                      'ABVP Connect',
                      style: TextStyle(
                        fontFamily: 'Anek',
                        color: Colors.white,
                        fontSize: AppText.hero,
                        fontWeight: FontWeight.w800,
                        height: 1,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'एक सदस्य · एक पहचान · हर कार्यक्रम',
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: AppText.body,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          // Form sheet.
          Container(
            constraints: BoxConstraints(
              minHeight: MediaQuery.sizeOf(context).height * 0.62,
            ),
            decoration: const BoxDecoration(
              color: AppColors.ground,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            ),
            transform: Matrix4.translationValues(0, -24, 0),
            padding: const EdgeInsets.fromLTRB(24, 30, 24, 24),
            child: FadeSlideIn(
              index: 2,
              child: AnimatedSwitcher(
                // The form sliding out lets go of the keyboard at once, so two
                // text fields never hold it together.
                layoutBuilder: (current, previous) => Stack(
                  alignment: Alignment.topCenter,
                  children: [
                    for (final p in previous)
                      ExcludeFocus(child: IgnorePointer(child: p)),
                    ?current,
                  ],
                ),
                duration: const Duration(milliseconds: 280),
                transitionBuilder: (child, a) => FadeTransition(
                  opacity: a,
                  child: SlideTransition(
                    position: Tween(
                      begin: const Offset(0.06, 0),
                      end: Offset.zero,
                    ).animate(a),
                    child: child,
                  ),
                ),
                child: _sentTo != null
                    ? _codeStep(text)
                    : _mode == 'code'
                    ? _mobileStep(text)
                    : _passwordStep(text),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _mobileStep(TextTheme text) => Column(
    key: const ValueKey('mobile'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(tr('signin.title'), style: text.headlineSmall),
      const SizedBox(height: 6),
      Text(
        tr('signin.desc'),
        style: text.bodyMedium?.copyWith(color: AppColors.muted),
      ),
      const SizedBox(height: 20),
      _modeSwitch(),
      const SizedBox(height: 20),
      if (_error != null) ...[ErrorBanner(_error!), const SizedBox(height: 16)],
      if (_googleLink != null) ...[
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.okSoft,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Text(
            _linkVia == 'apple'
                ? tr('signin.appleLink')
                : tr('signin.googleLink', {'email': _googleLink!.email}),
            style: const TextStyle(
              color: AppColors.ok,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(height: 16),
      ],
      TextField(
        controller: _mobile,
        keyboardType: TextInputType.emailAddress,
        autocorrect: false,
        autofillHints: const [AutofillHints.username],
        style: const TextStyle(
          fontSize: AppText.title,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.5,
        ),
        decoration: InputDecoration(
          labelText: t('Mobile number or email'),
          hintText: '98480 12345',
          prefixIcon: const Icon(Icons.person_outline_rounded),
          helperText: t(
            widget.session.whatsappCode
                ? 'We send a 6-digit code on WhatsApp, or by email if you type your email.'
                : 'We send a 6-digit code by SMS, or by email if you type your email.',
          ),
          helperMaxLines: 2,
        ),
      ),
      const SizedBox(height: 18),
      FilledButton(
        onPressed: _busy
            ? null
            : () => _run(() async {
                if (_mobile.text.contains('@') && !widget.session.emailCode) {
                  throw ApiException(
                    'EMAIL_CODE_UNAVAILABLE',
                    t(
                      'Codes cannot be sent by email yet. Type your mobile number, or sign in with your password.',
                    ),
                  );
                }
                final masked = await widget.session.sendOtp(_mobile.text);
                FocusManager.instance.primaryFocus?.unfocus();
                setState(() => _sentTo = masked);
              }),
        child: Text(_busy ? tr('signin.sending') : tr('signin.send')),
      ),
      if (_googleLink == null &&
          (widget.session.googleEnabled || _showApple)) ...[
        const SizedBox(height: 18),
        Row(
          children: [
            const Expanded(child: Divider()),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(tr('signin.or'), style: text.bodySmall),
            ),
            const Expanded(child: Divider()),
          ],
        ),
        if (_showApple) ...[const SizedBox(height: 18), _appleButton()],
        if (widget.session.googleEnabled) ...[
          SizedBox(height: _showApple ? 12 : 18),
          OutlinedButton.icon(
            onPressed: _busy ? null : _google,
            style: OutlinedButton.styleFrom(
              backgroundColor: AppColors.surface,
              foregroundColor: AppColors.ink,
              minimumSize: const Size.fromHeight(56),
            ),
            icon: const _GoogleMark(),
            label: Text(tr('signin.google')),
          ),
        ],
      ],
      const SizedBox(height: 18),
      Row(
        children: [
          const Icon(Icons.lock_outline, size: 16, color: AppColors.muted),
          const SizedBox(width: 6),
          Expanded(child: Text(tr('signin.nopass'), style: text.bodySmall)),
        ],
      ),
    ],
  );

  /// Code by SMS ↔ Password. Hidden when codes are switched off (password only).
  Widget _modeSwitch() {
    if (!widget.session.otpEnabled) return const SizedBox.shrink();
    return SegmentedButton<String>(
      showSelectedIcon: false,
      segments: [
        ButtonSegment(
          value: 'code',
          label: Text(
            widget.session.whatsappCode
                ? t('Code on WhatsApp')
                : tr('signin.tabCode'),
          ),
          icon: Icon(
            widget.session.whatsappCode
                ? Icons.chat_outlined
                : Icons.sms_outlined,
          ),
        ),
        ButtonSegment(
          value: 'password',
          label: Text(tr('signin.tabPassword')),
          icon: const Icon(Icons.lock_outline),
        ),
      ],
      selected: {_mode == 'create' ? 'password' : _mode},
      onSelectionChanged: (v) => setState(() {
        FocusManager.instance.primaryFocus?.unfocus();
        _mode = v.first;
        _error = null;
      }),
    );
  }

  Widget _passwordStep(TextTheme text) {
    final creating = _mode == 'create';
    return Column(
      key: ValueKey(_mode),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          creating ? tr('signin.create') : tr('signin.title'),
          style: text.headlineSmall,
        ),
        const SizedBox(height: 20),
        if (widget.session.otpEnabled) ...[
          _modeSwitch(),
          const SizedBox(height: 20),
        ],
        if (_error != null) ...[
          ErrorBanner(_error!),
          const SizedBox(height: 16),
        ],
        if (_googleHelp) ...[
          GoogleSetupHelp(session: widget.session),
          const SizedBox(height: 16),
        ],
        if (creating) ...[
          FormCard(
            title: t('About you'),
            subtitle: t('Your name as your unit knows you.'),
            icon: Icons.person_rounded,
            children: [
              TextField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                autofillHints: const [AutofillHints.name],
                decoration: InputDecoration(
                  labelText: tr('signin.name'),
                  prefixIcon: const Icon(Icons.person_outline),
                ),
              ),
              const SizedBox(height: 16),
              GenderPills(
                value: _gender,
                onChanged: (v) => setState(() => _gender = v),
              ),
            ],
          ),
          FormCard(
            title: t('Your area'),
            subtitle: t('So you see events and people near you.'),
            icon: Icons.place_rounded,
            color: AppColors.info,
            children: [
              AreaPicker(
                api: widget.session.api,
                requireDistrict: true,
                onChanged: (id, _) => _unitId = id,
              ),
            ],
          ),
        ],
        if (creating)
          FormCard(
            title: t('Sign-in details'),
            subtitle: t('You sign in with your mobile number and password.'),
            icon: Icons.lock_rounded,
            color: AppColors.ok,
            children: _credentials(creating),
          )
        else
          ..._credentials(creating),
        const SizedBox(height: 18),
        FilledButton(
          onPressed: _busy ? null : _passwordAction,
          child: Text(
            _busy
                ? tr('signin.checking')
                : creating
                ? tr('signin.create')
                : tr('signin.signIn'),
          ),
        ),
        if (!creating && widget.session.passwordResetEnabled)
          TextButton(
            onPressed: _busy ? null : _forgot,
            child: Text(tr('signin.forgot')),
          ),
        if (creating)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  t('By creating an account you agree to the'),
                  style: const TextStyle(
                    fontSize: AppText.label,
                    color: AppColors.muted,
                  ),
                ),
                for (final (doc, label) in [
                  (LegalDoc.terms, t('Terms of use')),
                  (LegalDoc.privacy, t('Privacy policy')),
                ])
                  InkWell(
                    onTap: () => openLegal(context, doc),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 3,
                        vertical: 4,
                      ),
                      child: Text(
                        label,
                        style: const TextStyle(
                          fontSize: AppText.label,
                          color: AppColors.saffron,
                          fontWeight: FontWeight.w700,
                          decoration: TextDecoration.underline,
                          decorationColor: AppColors.saffron,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        if (!widget.session.otpEnabled)
          TextButton(
            onPressed: () => setState(() {
              FocusManager.instance.primaryFocus?.unfocus();
              _mode = creating ? 'password' : 'create';
              _error = null;
            }),
            child: Text(
              creating ? tr('signin.haveAccount') : tr('signin.newHere'),
            ),
          ),
        if (_googleLink == null && widget.session.googleEnabled) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _busy ? null : _google,
            style: OutlinedButton.styleFrom(
              backgroundColor: AppColors.surface,
              foregroundColor: AppColors.ink,
              minimumSize: const Size.fromHeight(56),
            ),
            icon: const _GoogleMark(),
            label: Text(tr('signin.google')),
          ),
        ],
        if (_showApple) ...[const SizedBox(height: 10), _appleButton()],
      ],
    );
  }

  List<Widget> _credentials(bool creating) => [
    TextField(
      controller: _mobile,
      keyboardType: creating ? TextInputType.phone : TextInputType.emailAddress,
      autocorrect: false,
      autofillHints: const [AutofillHints.username],
      inputFormatters: [
        if (creating) FilteringTextInputFormatter.allow(RegExp(r'[0-9 +]')),
      ],
      decoration: InputDecoration(
        labelText: creating ? tr('signin.mobile') : t('Mobile number or email'),
        prefixIcon: Icon(
          creating ? Icons.phone_iphone : Icons.person_outline_rounded,
        ),
        prefixText: creating ? '+91  ' : null,
      ),
    ),
    if (creating) ...[
      const SizedBox(height: 14),
      TextField(
        controller: _email,
        keyboardType: TextInputType.emailAddress,
        autofillHints: const [AutofillHints.email],
        decoration: InputDecoration(
          labelText: t('Email (optional)'),
          prefixIcon: const Icon(Icons.alternate_email_rounded),
        ),
      ),
    ],
    if (!(creating && _googleLink != null) || _needAccountPassword) ...[
      const SizedBox(height: 14),
      TextField(
        controller: _password,
        obscureText: !_showPassword,
        autofillHints: [
          creating ? AutofillHints.newPassword : AutofillHints.password,
        ],
        decoration: InputDecoration(
          labelText: _needAccountPassword
              ? t('Password of this account')
              : creating
              ? tr('signin.newPassword')
              : tr('signin.password'),
          prefixIcon: const Icon(Icons.lock_outline),
          suffixIcon: IconButton(
            tooltip: _showPassword ? t('Hide') : t('Show'),
            icon: Icon(
              _showPassword
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
            ),
            onPressed: () => setState(() => _showPassword = !_showPassword),
          ),
        ),
        onSubmitted: (_) => _passwordAction(),
      ),
    ],
    if (creating && _googleLink == null) ...[
      const SizedBox(height: 14),
      TextField(
        controller: _confirm,
        obscureText: !_showPassword,
        autofillHints: const [AutofillHints.newPassword],
        decoration: InputDecoration(
          labelText: t('Confirm password'),
          prefixIcon: Icon(Icons.lock_reset_rounded),
        ),
        onSubmitted: (_) => _passwordAction(),
      ),
    ],
  ];

  void _passwordAction() {
    if (_mode == 'create') {
      final missing = [
        if (_name.text.trim().length < 2) t('your name'),
        if (_gender == null) t('your gender'),
        if (_unitId == null) t('your state and district'),
      ];
      if (missing.isNotEmpty) {
        setState(
          () => _error = t('Please add {x}.', {'x': missing.join(', ')}),
        );
        return;
      }
      if (_googleLink == null) {
        if (_password.text.length < 8) {
          setState(() => _error = tr('signin.short'));
          return;
        }
        if (_password.text != _confirm.text) {
          setState(() => _error = t('The two passwords do not match.'));
          return;
        }
      } else if (_needAccountPassword && _password.text.isEmpty) {
        setState(() => _error = t('Enter the password of this account.'));
        return;
      }
      // The admin asks new accounts to confirm their mobile: send the code first.
      if (widget.session.verifySignup && !widget.session.otpEnabled) {
        _run(() async {
          final masked = await widget.session.sendOtp(
            _mobile.text,
            signup: true,
          );
          FocusManager.instance.primaryFocus?.unfocus();
          if (!mounted) return;
          setState(() {
            _signupStep = true;
            _sentTo = masked;
            _code.clear();
          });
        });
        return;
      }
    }
    _run(
      () => _mode == 'create'
          ? _register()
          : widget.session.passwordLogin(_mobile.text, _password.text),
    );
  }

  Future<void> _register({String? code}) => widget.session.registerWithPassword(
    name: _name.text.trim(),
    mobile: _mobile.text,
    // Google sign-up: no password (only an existing account's, to link it once).
    password: _googleLink == null || _needAccountPassword
        ? _password.text
        : null,
    email: _email.text.trim().isEmpty ? null : _email.text.trim(),
    gender: _gender,
    orgUnitId: _unitId,
    googleLinkToken: _googleLink?.linkToken,
    linkVia: _linkVia,
    code: code,
  );

  Widget _codeStep(TextTheme text) => Column(
    key: const ValueKey('code'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(tr('signin.enter'), style: text.headlineSmall),
      const SizedBox(height: 6),
      Text(
        widget.session.whatsappCode && !(_sentTo ?? '').contains('@')
            ? t('Sent on WhatsApp to {to}', {'to': _sentTo ?? ''})
            : tr('signin.sentTo', {'to': _sentTo ?? ''}),
        style: text.bodyMedium?.copyWith(color: AppColors.muted),
      ),
      if (_signupStep) ...[
        const SizedBox(height: 4),
        Text(
          t('Confirm your mobile number to finish creating your account.'),
          style: text.bodyMedium?.copyWith(color: AppColors.muted),
        ),
      ],
      const SizedBox(height: 24),
      if (_error != null) ...[ErrorBanner(_error!), const SizedBox(height: 16)],
      TextField(
        controller: _code,
        keyboardType: TextInputType.number,
        autofillHints: const [AutofillHints.oneTimeCode],
        maxLength: 6,
        autofocus: true,
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: AppText.page,
          letterSpacing: 14,
          fontWeight: FontWeight.w700,
        ),
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: const InputDecoration(counterText: '', hintText: '••••••'),
      ),
      const SizedBox(height: 18),
      FilledButton(
        onPressed: _busy
            ? null
            : () => _run(
                () => _signupStep
                    ? _register(code: _code.text)
                    : widget.session.verifyOtp(
                        _mobile.text,
                        _code.text,
                        googleLinkToken: _googleLink?.linkToken,
                      ),
              ),
        child: Text(_busy ? tr('signin.checking') : tr('signin.verify')),
      ),
      TextButton(
        onPressed: () => setState(() {
          FocusManager.instance.primaryFocus?.unfocus();
          _sentTo = null;
          _signupStep = false;
          _code.clear();
          _error = null;
        }),
        child: Text(_signupStep ? t('Change details') : tr('signin.other')),
      ),
    ],
  );
}

/// Google's four-colour G, drawn so no image asset is needed.
class _GoogleMark extends StatelessWidget {
  const _GoogleMark();

  @override
  Widget build(BuildContext context) =>
      SizedBox(width: 20, height: 20, child: CustomPaint(painter: _GPainter()));
}

class _GPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(2, 2, size.width - 4, size.height - 4);
    final w = size.width * 0.18;
    Paint p(Color c) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = w;
    const deg = 3.14159265 / 180;
    canvas.drawArc(r, -40 * deg, -100 * deg, false, p(const Color(0xFFEA4335)));
    canvas.drawArc(
      r,
      -140 * deg,
      -100 * deg,
      false,
      p(const Color(0xFFFBBC05)),
    );
    canvas.drawArc(r, 120 * deg, -100 * deg, false, p(const Color(0xFF34A853)));
    canvas.drawArc(r, 20 * deg, -60 * deg, false, p(const Color(0xFF4285F4)));
    canvas.drawLine(
      Offset(size.width / 2, size.height / 2),
      Offset(size.width - 2, size.height / 2),
      p(const Color(0xFF4285F4)),
    );
  }

  @override
  bool shouldRepaint(_GPainter old) => false;
}

String get googleSetupMessage => t(
  'Google sign-in is not set up for this app yet. Please use your mobile number for now – the team has been told.',
);

/// For whoever sets up Google Cloud: exactly what Google needs to recognise this installed app –
/// the package name and the SHA-1 of the key that signed it – plus Google's own error.
class GoogleSetupHelp extends StatelessWidget {
  const GoogleSetupHelp({super.key, required this.session});
  final Session session;

  @override
  Widget build(BuildContext context) => FutureBuilder<List<String>>(
    future: AppInfo.signingSha1(),
    builder: (context, snap) {
      final sha = snap.data ?? const <String>[];
      final client = session.googleClientIdInUse ?? '–';
      final text = [
        'Package name: ${AppInfo.packageName}',
        for (final x in sha) 'SHA-1: $x',
        'Web client ID used: $client',
        if (session.lastGoogleError != null)
          'Google said: ${session.lastGoogleError}',
      ].join('\n');
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Google setup details (for the admin)',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            const Text(
              'In Google Cloud Console → Credentials (the project of the Web client ID below), create an OAuth client ID of type Android with exactly this package name and SHA-1.',
              style: TextStyle(fontSize: AppText.label, color: AppColors.muted),
            ),
            const SizedBox(height: 8),
            SelectableText(
              text,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: AppText.label,
              ),
            ),
            const SizedBox(height: 6),
            TextButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: text));
                ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text('Copied')));
              },
              icon: const Icon(Icons.copy_rounded, size: 18),
              label: const Text('Copy details'),
            ),
          ],
        ),
      );
    },
  );
}

/// What to tell the person when Google sign-in stops, or null when they simply closed it.
/// On Android a wrongly set-up app (its SHA-1 fingerprint not added in Google Cloud) is reported
/// by Google as a "cancel" ("[16] Account reauth failed"), which made the sign-in close silently.
String? googleFailureMessage(GoogleSignInException e) {
  final d = (e.description ?? '').toLowerCase();
  final setup =
      d.contains('[16]') ||
      d.contains('reauth') ||
      d.contains('developer') ||
      d.contains('10:') ||
      d.contains('serverclientid') ||
      e.code == GoogleSignInExceptionCode.clientConfigurationError ||
      e.code == GoogleSignInExceptionCode.providerConfigurationError;
  if (e.code == GoogleSignInExceptionCode.canceled && !setup) return null;
  if (setup) return googleSetupMessage;
  if (d.contains('no credential')) {
    return t(
      'No Google account is signed in on this phone. Add one in Settings → Accounts, or use your mobile number.',
    );
  }
  if (e.code == GoogleSignInExceptionCode.interrupted) {
    return t('Google sign-in was interrupted. Please try again.');
  }
  return t(
    'Google sign-in did not finish. Try again or use your mobile number.',
  );
}
