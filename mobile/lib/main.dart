import 'package:flutter/material.dart';

import 'widgets/tablet_frame.dart';

import 'package:flutter/services.dart';

import 'links.dart';

import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

import 'api/api_client.dart';

import 'package:package_info_plus/package_info_plus.dart';

import 'l10n.dart';
import 'screens/apply_screen.dart';
import 'screens/account_shell.dart';
import 'screens/guest_shell.dart';
import 'screens/member_shell.dart';
import 'screens/sign_in_screen.dart';
import 'screens/splash_screen.dart';
import 'screens/status_screen.dart';
import 'analytics.dart';
import 'state/session.dart';
import 'screens/complete_profile_screen.dart';
import 'theme.dart';
import 'push.dart';
import 'screens/closed_screen.dart';
import 'brand.dart';
import 'widgets/update_gate.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final info = await PackageInfo.fromPlatform();
    ApiClient.build = info.buildNumber;
    ApiClient.version = info.version;
  } catch (_) {}
  final api = ApiClient();
  try {
    final saved = await api.readCache('lang');
    if (saved != null && appLanguages.any((l) => l.code == saved)) {
      appLang.value = saved;
    }
  } catch (_) {
    // First run or storage unavailable: the phone's language is used.
  }
  try {
    final mode = await api.readCache('theme');
    if (mode == 'light' || mode == 'dark') appThemeMode.value = mode!;
  } catch (_) {}
  // Dates (weekdays, months) follow the chosen language.
  try {
    await initializeDateFormatting();
  } catch (_) {}
  Intl.defaultLocale = appLang.value;
  appLang.addListener(() => Intl.defaultLocale = appLang.value);
  await Brand.restore();
  await Analytics.init(api);
  final session = Session(api)..start();
  runApp(AbvpConnectApp(session: session));
  // abvpconnect.org profile, post and event links open in the app (like WhatsApp).
  AbvpLinks.start(session);
}

class AbvpConnectApp extends StatefulWidget {
  const AbvpConnectApp({super.key, required this.session, this.splash = true});
  final Session session;

  /// Play the animated ABVP opening first (off in widget tests).
  final bool splash;

  @override
  State<AbvpConnectApp> createState() => _AbvpConnectAppState();
}

/// Light or dark: the person's choice in Settings, or the phone's setting ("System").
/// Redraws every screen when either changes.
class _AbvpConnectAppState extends State<AbvpConnectApp>
    with WidgetsBindingObserver {
  Session get session => widget.session;
  bool get splash => widget.splash;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppColors.dark = _wantDark;
    appThemeMode.addListener(_apply);
  }

  @override
  void dispose() {
    appThemeMode.removeListener(_apply);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  bool get _wantDark => switch (appThemeMode.value) {
    'dark' => true,
    'light' => false,
    _ => _phoneIsDark,
  };

  bool get _phoneIsDark =>
      WidgetsBinding.instance.platformDispatcher.platformBrightness ==
      Brightness.dark;

  @override
  void didChangePlatformBrightness() => _apply();

  void _apply() {
    if (!mounted || _wantDark == AppColors.dark) return;
    setState(() => AppColors.dark = _wantDark);
    // Colours are read directly by many widgets, so redraw them all.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final root = appRootKey.currentContext;
      if (root != null) rebuildAll(root);
    });
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      key: appRootKey,
      valueListenable: appLang,
      builder: (context, lang, _) => MaterialApp(
        title: 'ABVP Connect',
        debugShowCheckedModeBanner: false,
        navigatorKey: navigatorKey,
        scaffoldMessengerKey: messengerKey,
        navigatorObservers: [KeyboardCloser()],
        // Tapping anywhere outside a text field closes the keyboard.
        // Follows the phone's text size, but within limits so layouts don't break.
        builder: (context, child) => MediaQuery.withClampedTextScaling(
          minScaleFactor: 0.9,
          maxScaleFactor: 1.3,
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: darkStatusBar,
            child: TabletFrame(child: TapOutsideCloser(child: child!)),
          ),
        ),
        locale: Locale(lang),
        supportedLocales: [for (final l in appLanguages) Locale(l.code)],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: buildTheme(),
        home: _SplashGate(
          enabled: splash,
          session: session,
          child: UpdateGate(
            api: session.api,
            navigatorKey: navigatorKey,
            child: ListenableBuilder(
              listenable: session,
              // Maintenance / Coming soon: everyone sees the page; admins can still sign in and use the app.
              builder: (context, _) =>
                  session.closed &&
                      !(session.stage == SessionStage.signedOut &&
                          session.adminSignIn)
                  ? ClosedScreen(session: session)
                  : switch (session.stage) {
                      SessionStage.loading => const Scaffold(
                        body: Center(child: CircularProgressIndicator()),
                      ),
                      SessionStage.signedOut => SignInScreen(session: session),
                      SessionStage.completing => CompleteProfileScreen(
                        session: session,
                      ),
                      SessionStage.applying => ApplyScreen(session: session),
                      SessionStage.waiting => StatusScreen(session: session),
                      SessionStage.member => MemberShell(session: session),
                      SessionStage.guest => GuestShell(session: session),
                      SessionStage.account => AccountShell(session: session),
                    },
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows [AbvpSplash] once per launch, then fades into the app as soon as both the animation
/// has played and the session has finished loading.
class _SplashGate extends StatefulWidget {
  const _SplashGate({
    required this.enabled,
    required this.session,
    required this.child,
  });
  final bool enabled;
  final Session session;
  final Widget child;

  @override
  State<_SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<_SplashGate> {
  late bool _played = !widget.enabled;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.session,
      builder: (context, _) {
        final show =
            !_played ||
            widget.session.stage == SessionStage.loading && widget.enabled;
        return AnimatedSwitcher(
          duration: const Duration(milliseconds: 600),
          switchInCurve: Curves.easeOut,
          child: show
              ? AbvpSplash(
                  key: const ValueKey('splash'),
                  onDone: () {
                    if (mounted) setState(() => _played = true);
                  },
                )
              : KeyedSubtree(key: const ValueKey('app'), child: widget.child),
        );
      },
    );
  }
}

/// Closes the on-screen keyboard.
void closeKeyboard() => FocusManager.instance.primaryFocus?.unfocus();

/// Closes the keyboard whenever a screen or sheet opens or closes. Otherwise
/// a field on the screen underneath gets focus back and the keyboard stays up.
class KeyboardCloser extends NavigatorObserver {
  void _close() {
    closeKeyboard();
    // Flutter restores the old screen's focus a frame later: close it again.
    WidgetsBinding.instance.addPostFrameCallback((_) => closeKeyboard());
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    // Opening a screen whose field asks for the keyboard (autofocus) is fine:
    // only close it for the screen being left.
    closeKeyboard();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _close();

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _close();

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      closeKeyboard();
}

/// Closes the keyboard when a tap lands outside every text field. It only
/// listens to the finger (it never competes with buttons or fields for the tap),
/// and leaves the keyboard alone when the tap itself opened a field.
class TapOutsideCloser extends StatefulWidget {
  const TapOutsideCloser({super.key, required this.child});
  final Widget child;

  @override
  State<TapOutsideCloser> createState() => _TapOutsideCloserState();
}

class _TapOutsideCloserState extends State<TapOutsideCloser> {
  Offset? _down;
  FocusNode? _focusAtDown;

  static bool _onTextField(Offset at, int viewId) {
    final hit = HitTestResult();
    WidgetsBinding.instance.hitTestInView(hit, at, viewId);
    return hit.path.any((e) => e.target is RenderEditable);
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: (e) {
      _down = e.position;
      _focusAtDown = FocusManager.instance.primaryFocus;
    },
    onPointerUp: (e) {
      final down = _down;
      _down = null;
      // A scroll or drag is not a tap.
      if (down == null || (e.position - down).distance > 12) return;
      final viewId = View.of(context).viewId;
      if (_onTextField(e.position, viewId)) return;
      final before = _focusAtDown;
      // Let the tap do its work first (a field's label or padding focuses it).
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final now = FocusManager.instance.primaryFocus;
        if (now != before) return;
        if (now?.context?.findAncestorWidgetOfExactType<EditableText>() !=
            null) {
          closeKeyboard();
        }
      });
    },
    child: widget.child,
  );
}
