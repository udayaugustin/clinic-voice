import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import 'api.dart';
import 'screens/login_screen.dart';
import 'widgets.dart';

void main() {
  runApp(
    ChangeNotifierProvider(create: (_) => Api(), child: const ClinicVoiceApp()),
  );
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: teal,
    primary: teal,
    secondary: accent,
    surface: Colors.white,
  );
  final tamil = GoogleFonts.notoSansTamil().fontFamily;
  final base = GoogleFonts.plusJakartaSansTextTheme().apply(
    bodyColor: ink,
    displayColor: ink,
  );
  TextStyle? withTamil(TextStyle? s) =>
      s?.copyWith(fontFamilyFallback: [?tamil]);
  final text = base.copyWith(
    displayLarge: withTamil(base.displayLarge),
    headlineMedium: withTamil(base.headlineMedium),
    titleLarge: withTamil(base.titleLarge),
    titleMedium: withTamil(base.titleMedium),
    titleSmall: withTamil(base.titleSmall),
    bodyLarge: withTamil(base.bodyLarge),
    bodyMedium: withTamil(base.bodyMedium),
    bodySmall: withTamil(base.bodySmall),
    labelLarge: withTamil(base.labelLarge),
    labelMedium: withTamil(base.labelMedium),
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    textTheme: text,
    scaffoldBackgroundColor: canvas,
    appBarTheme: AppBarTheme(
      backgroundColor: teal,
      foregroundColor: Colors.white,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: GoogleFonts.plusJakartaSans(
        fontSize: 19,
        fontWeight: FontWeight.w800,
        color: Colors.white,
      ),
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      side: BorderSide(color: Colors.grey.shade300),
      labelStyle: const TextStyle(fontWeight: FontWeight.w600),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        side: BorderSide(color: Colors.grey.shade300),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: Colors.grey.shade200),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: tealLight, width: 1.5),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
      },
    ),
  );
}

class ClinicVoiceApp extends StatelessWidget {
  const ClinicVoiceApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Clinic Voice',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      // Constrain width so the web build reads like a phone.
      builder: (context, child) => Container(
        color: const Color(0xFFDCE7E5),
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ClipRect(child: child),
        ),
      ),
      home: const LoginScreen(),
    );
  }
}
