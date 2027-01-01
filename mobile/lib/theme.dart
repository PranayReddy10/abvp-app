import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Saffron marks the one thing to do on each screen; ink carries the rest.
/// The app's text sizes. Use these instead of numbers so every screen matches.
class AppText {
  static const double xs = 11; // badges, counters
  static const double label = 12; // labels, timestamps, chips
  static const double small = 14; // secondary text, captions
  static const double body = 16; // main text
  static const double title = 18; // card and list titles
  static const double section = 20; // section titles
  static const double large = 24;
  static const double page = 28; // page titles
  static const double hero = 34;
}

/// App colours. Neutrals and soft tints switch with the phone's light/dark setting
/// ([dark]); saffron and the status colours stay the same so the brand looks the same.
/// The person's choice in Settings: 'system' (follow the phone), 'light' or 'dark'.
final appThemeMode = ValueNotifier<String>('system');

class AppColors {
  /// Set from the phone's setting at the app root; the whole app rebuilds when it changes.
  static bool dark = false;

  static Color _p(int light, int darkValue) => Color(dark ? darkValue : light);

  static const saffron = Color(0xFFE3620C);
  static const saffronDeep = Color(0xFFC24F06);
  static Color get saffronInk => _p(0xFFB84C04, 0xFFFF9A52);
  static Color get saffronSoft => _p(0xFFFFEFE2, 0xFF3A2414);
  static Color get ink => _p(0xFF2B1710, 0xFFF3EEE9);
  static Color get inkSoft => _p(0xFF4A2C22, 0xFFD9D4CF);
  static Color get muted => _p(0xFF7A6255, 0xFFB0A49C);
  static Color get line => _p(0xFFEBDCCB, 0xFF3A302D);
  // Warm ivory background (warm near-black in dark mode); see RangoliGround.
  static Color get ground => _p(0xFFFBF5EC, 0xFF15100F);
  static Color get surface => _p(0xFFFFFFFF, 0xFF211A18);
  static Color get ok => _p(0xFF1C7F55, 0xFF4CC38A);
  static Color get okSoft => _p(0xFFE3F4EC, 0xFF15301F);
  static Color get warn => _p(0xFF9A6408, 0xFFE8B04A);
  static Color get warnSoft => _p(0xFFFBF1DC, 0xFF33280F);
  static Color get bad => _p(0xFFB8322A, 0xFFF0706A);
  static Color get badSoft => _p(0xFFFBE7E5, 0xFF3A1B19);
  static Color get info => _p(0xFF2E55C9, 0xFF7C9CF5);
  static Color get infoSoft => _p(0xFFE6ECFB, 0xFF1A2340);
  static const verified = Color(0xFF1D7BE0);

  /// Card outline: lighter than [line], so cards read by their shadow, not a hard edge.
  static Color get cardLine => _p(0xFFF0E2D2, 0xFF342A27);

  /// Maroon fill for selected chips and dark buttons (white text on it in both modes).
  static Color get inkFill => _p(0xFF8C1C2C, 0xFF7A2633);

  /// Bharat modern accents: maroon, its dark shade for bars, and gold on maroon.
  static const maroon = Color(0xFF8C1C2C);
  static const maroonDark = Color(0xFF3B1218);
  static const gold = Color(0xFFFFB35C);
  static Color get maroonSoft => _p(0xFFFBE9EA, 0xFF3A1C20);
  static Color get maroonInk => _p(0xFF8C1C2C, 0xFFF29BA6);

  /// Maroon to saffron, for hero cards and date blocks.
  static const heroGradient = LinearGradient(
    colors: [Color(0xFF8C1C2C), Color(0xFFC2410C), Color(0xFFF08A24)],
    stops: [0, 0.6, 1],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  /// A pale background colour: itself in light mode, a faint tint of it in dark mode.
  static Color soft(int argb) => dark
      ? Color.alphaBlend(Color(argb).withValues(alpha: 0.10), surface)
      : Color(argb);
}

/// Soft, layered shadow used on raised cards.
const softShadow = [
  BoxShadow(color: Color(0x0F171A2E), blurRadius: 2, offset: Offset(0, 1)),
  BoxShadow(
    color: Color(0x14171A2E),
    blurRadius: 18,
    offset: Offset(0, 8),
    spreadRadius: -6,
  ),
];

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    brightness: AppColors.dark ? Brightness.dark : Brightness.light,
    seedColor: AppColors.saffron,
    primary: AppColors.saffron,
    onPrimary: Colors.white,
    surface: AppColors.surface,
    onSurface: AppColors.ink,
  );

  final field = OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: BorderSide(color: AppColors.line),
  );
  final display = TextStyle(
    fontFamily: 'Anek',
    color: AppColors.ink,
    height: 1.15,
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: 'Mukta',
    // Telugu text falls back to the bundled Anek Telugu.
    fontFamilyFallback: const ['AnekTelugu'],
    scaffoldBackgroundColor: AppColors.ground,
    splashFactory: InkSparkle.splashFactory,
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      },
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: AppColors.ground,
      foregroundColor: AppColors.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: 'Anek',
        fontSize: AppText.section,
        fontWeight: FontWeight.w700,
        color: AppColors.ink,
      ),
    ),
    textTheme: TextTheme(
      headlineMedium: display.copyWith(
        fontSize: AppText.page,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.4,
      ),
      headlineSmall: display.copyWith(
        fontSize: AppText.large,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
      ),
      titleLarge: display.copyWith(
        fontSize: AppText.section,
        fontWeight: FontWeight.w700,
      ),
      titleMedium: TextStyle(
        fontSize: AppText.body,
        fontWeight: FontWeight.w700,
        color: AppColors.ink,
      ),
      bodyLarge: TextStyle(
        fontSize: AppText.body,
        color: AppColors.ink,
        height: 1.5,
      ),
      bodyMedium: TextStyle(
        fontSize: AppText.body,
        color: AppColors.ink,
        height: 1.5,
      ),
      bodySmall: TextStyle(
        fontSize: AppText.small,
        color: AppColors.muted,
        height: 1.4,
      ),
      labelLarge: const TextStyle(
        fontSize: AppText.body,
        fontWeight: FontWeight.w700,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.surface,
      border: field,
      enabledBorder: field,
      focusedBorder: field.copyWith(
        borderSide: const BorderSide(color: AppColors.saffron, width: 1.6),
      ),
      labelStyle: TextStyle(color: AppColors.muted),
      floatingLabelStyle: TextStyle(
        color: AppColors.saffronInk,
        fontWeight: FontWeight.w600,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(
          fontFamily: 'Mukta',
          fontSize: AppText.body,
          fontWeight: FontWeight.w700,
        ),
        elevation: 0,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(50),
        foregroundColor: AppColors.ink,
        backgroundColor: AppColors.surface,
        side: BorderSide(color: AppColors.line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(
          fontFamily: 'Mukta',
          fontSize: AppText.body,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.saffronInk,
        textStyle: const TextStyle(
          fontFamily: 'Mukta',
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    cardTheme: CardThemeData(
      color: AppColors.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppShadow.radius),
        side: BorderSide(color: AppColors.cardLine),
      ),
    ),
    listTileTheme: ListTileThemeData(
      titleTextStyle: TextStyle(
        fontFamily: 'Mukta',
        fontSize: AppText.body,
        color: AppColors.ink,
      ),
      subtitleTextStyle: TextStyle(
        fontFamily: 'Mukta',
        fontSize: AppText.small,
        color: AppColors.muted,
        height: 1.4,
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: AppColors.surface,
      side: BorderSide(color: AppColors.line),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      labelStyle: TextStyle(
        fontFamily: 'Mukta',
        fontWeight: FontWeight.w600,
        color: AppColors.ink,
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        side: WidgetStatePropertyAll(BorderSide(color: AppColors.line)),
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? AppColors.ink
              : AppColors.surface,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) =>
              s.contains(WidgetState.selected) ? Colors.white : AppColors.ink,
        ),
        textStyle: const WidgetStatePropertyAll(
          TextStyle(fontFamily: 'Mukta', fontWeight: FontWeight.w600),
        ),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: AppColors.surface,
      height: 72,
      elevation: 0,
      indicatorColor: AppColors.saffronSoft,
      indicatorShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontFamily: 'Mukta',
          fontSize: AppText.label,
          fontWeight: s.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
          color: s.contains(WidgetState.selected)
              ? AppColors.ink
              : AppColors.muted,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(
          color: s.contains(WidgetState.selected)
              ? AppColors.saffronInk
              : AppColors.muted,
        ),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.ink,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      contentTextStyle: const TextStyle(
        fontFamily: 'Mukta',
        color: Colors.white,
      ),
    ),
    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: AppColors.surface,
      showDragHandle: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
  );
}

/// One card look for the whole app: 16 corners, light outline, soft shadow.
class AppShadow {
  static const double radius = 20;

  /// A gentle lift under cards (none in dark mode, where shadows don't show).
  static List<BoxShadow> get card => AppColors.dark
      ? const []
      : const [
          BoxShadow(
            color: Color(0x1278320A),
            blurRadius: 18,
            offset: Offset(0, 4),
          ),
          BoxShadow(
            color: Color(0x0A3A2410),
            blurRadius: 3,
            offset: Offset(0, 1),
          ),
        ];
}

/// Status bar for ordinary screens: dark icons on the light theme, white icons in dark mode.
SystemUiOverlayStyle get darkStatusBar =>
    AppColors.dark ? lightStatusBar : _darkIcons;

/// Status bar (time, battery) in dark icons: for light screens.
const _darkIcons = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.dark, // Android
  statusBarBrightness: Brightness.light, // iPhone
);

/// Status bar in white icons: over coloured headers and photos.
const lightStatusBar = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.light,
  statusBarBrightness: Brightness.dark,
);

/// Warm ivory ground with a faint rangoli pattern, used behind the main tabs.
class RangoliGround extends StatelessWidget {
  const RangoliGround({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: AppColors.ground),
    child: CustomPaint(
      painter: _RangoliPainter(
        AppColors.dark
            ? const Color(0x0DFFFFFF)
            : AppColors.saffron.withValues(alpha: 0.075),
      ),
      child: child,
    ),
  );
}

class _RangoliPainter extends CustomPainter {
  _RangoliPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    const step = 88.0;
    for (var y = 0.0; y < size.height + step; y += step) {
      for (var x = 0.0; x < size.width + step; x += step) {
        final c = Offset(x + step / 2, y + step / 2);
        canvas.drawCircle(c, 10, p);
        for (var k = 0; k < 4; k++) {
          canvas.save();
          canvas.translate(c.dx, c.dy);
          canvas.rotate(k * 1.5708);
          final petal = Path()
            ..moveTo(0, -24)
            ..quadraticBezierTo(8, -17, 0, -10)
            ..quadraticBezierTo(-8, -17, 0, -24);
          canvas.drawPath(petal, p);
          canvas.restore();
        }
        canvas.drawCircle(Offset(x, y), 4, p);
      }
    }
  }

  @override
  bool shouldRepaint(_RangoliPainter old) => old.color != color;
}
