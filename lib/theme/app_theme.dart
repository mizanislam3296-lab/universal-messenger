import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  final bool isDark;
  final String backgroundImageAsset;
  final Color backgroundOverlay;
  final Color background;
  final Color backgroundSecondary;
  final Color appBar;
  final Color primaryBlue;
  final Color cardBackground;
  final Color cardBorder;
  final Color incomingMessage;
  final Color outgoingMessage;
  final Color outgoingText;
  final Color primaryText;
  final Color secondaryText;
  final Color inputBackground;
  final Color inputBorder;
  final List<Color> callBackgroundGradient;
  final Color callControlBg;
  final Color callControlBorder;
  final Color callControlIcon;

  const AppPalette({
    required this.isDark,
    required this.backgroundImageAsset,
    required this.backgroundOverlay,
    required this.background,
    required this.backgroundSecondary,
    required this.appBar,
    required this.primaryBlue,
    required this.cardBackground,
    required this.cardBorder,
    required this.incomingMessage,
    required this.outgoingMessage,
    required this.outgoingText,
    required this.primaryText,
    required this.secondaryText,
    required this.inputBackground,
    required this.inputBorder,
    required this.callBackgroundGradient,
    required this.callControlBg,
    required this.callControlBorder,
    required this.callControlIcon,
  });

  static const AppPalette light = AppPalette(
    isDark: false,
    backgroundImageAsset: AppTheme.dayBgAsset,
    backgroundOverlay: Color(0x38FFFFFF),
    background: Color(0xFFE8ECEF),
    backgroundSecondary: Color(0xFFD6DCE2),
    appBar: Color(0xC2F8FAFC),
    primaryBlue: Color(0xFF334155),
    cardBackground: Color(0xC7FFFFFF),
    cardBorder: Color(0xB8CBD5E1),
    incomingMessage: Color(0xE0FFFFFF),
    outgoingMessage: Color(0xDFE2E8F0),
    outgoingText: Color(0xFF0F172A),
    primaryText: Color(0xFF0F172A),
    secondaryText: Color(0xFF334155),
    inputBackground: Color(0xD4FFFFFF),
    inputBorder: Color(0xB8CBD5E1),
    callBackgroundGradient: [
      Color(0xFFF1F5F9),
      Color(0xFFE2E8F0),
      Color(0xFFCBD5E1),
    ],
    callControlBg: Color(0xDBFFFFFF),
    callControlBorder: Color(0xFFCBD5E1),
    callControlIcon: Color(0xFF0F172A),
  );

  static const AppPalette dark = AppPalette(
    isDark: true,
    backgroundImageAsset: AppTheme.nightBgAsset,
    backgroundOverlay: Color(0x36000000),
    background: Color(0xFF07090D),
    backgroundSecondary: Color(0xFF11161F),
    appBar: Color(0xB8090C12),
    primaryBlue: Color(0xFF5A6E82),
    cardBackground: Color(0xAD0D1118),
    cardBorder: Color(0x6B94A3B8),
    incomingMessage: Color(0xCC141A24),
    outgoingMessage: Color(0xD12B394D),
    outgoingText: Color(0xFFFFFFFF),
    primaryText: Color(0xFFF8FAFC),
    secondaryText: Color(0xFFCBD5E1),
    inputBackground: Color(0xC211161F),
    inputBorder: Color(0x7394A3B8),
    callBackgroundGradient: [
      Color(0xFF040608),
      Color(0xFF11161F),
      Color(0xFF090C12),
    ],
    callControlBg: Color(0xBD161B24),
    callControlBorder: Color(0x7394A3B8),
    callControlIcon: Color(0xFFFFFFFF),
  );

  @override
  AppPalette copyWith({
    bool? isDark,
    String? backgroundImageAsset,
    Color? backgroundOverlay,
    Color? background,
    Color? backgroundSecondary,
    Color? appBar,
    Color? primaryBlue,
    Color? cardBackground,
    Color? cardBorder,
    Color? incomingMessage,
    Color? outgoingMessage,
    Color? outgoingText,
    Color? primaryText,
    Color? secondaryText,
    Color? inputBackground,
    Color? inputBorder,
    List<Color>? callBackgroundGradient,
    Color? callControlBg,
    Color? callControlBorder,
    Color? callControlIcon,
  }) {
    return AppPalette(
      isDark: isDark ?? this.isDark,
      backgroundImageAsset: backgroundImageAsset ?? this.backgroundImageAsset,
      backgroundOverlay: backgroundOverlay ?? this.backgroundOverlay,
      background: background ?? this.background,
      backgroundSecondary: backgroundSecondary ?? this.backgroundSecondary,
      appBar: appBar ?? this.appBar,
      primaryBlue: primaryBlue ?? this.primaryBlue,
      cardBackground: cardBackground ?? this.cardBackground,
      cardBorder: cardBorder ?? this.cardBorder,
      incomingMessage: incomingMessage ?? this.incomingMessage,
      outgoingMessage: outgoingMessage ?? this.outgoingMessage,
      outgoingText: outgoingText ?? this.outgoingText,
      primaryText: primaryText ?? this.primaryText,
      secondaryText: secondaryText ?? this.secondaryText,
      inputBackground: inputBackground ?? this.inputBackground,
      inputBorder: inputBorder ?? this.inputBorder,
      callBackgroundGradient:
          callBackgroundGradient ?? this.callBackgroundGradient,
      callControlBg: callControlBg ?? this.callControlBg,
      callControlBorder: callControlBorder ?? this.callControlBorder,
      callControlIcon: callControlIcon ?? this.callControlIcon,
    );
  }

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    return t < 0.5 ? this : other;
  }
}

class AppTheme {
  static const String dayBgAsset = 'assets/themes/day_bg.png';
  static const String nightBgAsset = 'assets/themes/night_bg.png';

  static AppPalette of(BuildContext context) {
    final ext = Theme.of(context).extension<AppPalette>();
    if (ext != null) return ext;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return isDark ? AppPalette.dark : AppPalette.light;
  }

  static SystemUiOverlayStyle overlayStyle(bool isDark) {
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness:
          isDark ? Brightness.light : Brightness.dark,
    );
  }

  static ThemeData get lightTheme {
    const p = AppPalette.light;
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      primaryColor: p.primaryBlue,
      scaffoldBackgroundColor: p.background,
      cardColor: p.cardBackground,
      dividerColor: p.cardBorder,
      colorScheme: ColorScheme.light(
        primary: p.primaryBlue,
        onPrimary: Colors.white,
        secondary: const Color(0xFF475569),
        onSecondary: Colors.white,
        surface: const Color(0xFFF8FAFC),
        onSurface: p.primaryText,
        outline: p.cardBorder,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: p.appBar,
        foregroundColor: p.primaryText,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: overlayStyle(false),
        iconTheme: IconThemeData(color: p.primaryBlue),
        titleTextStyle: TextStyle(
          color: p.primaryText,
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
      ),
      cardTheme: CardThemeData(
        color: p.cardBackground,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: p.cardBorder, width: 1.2),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.inputBackground,
        hintStyle: TextStyle(color: p.secondaryText),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: BorderSide(color: p.cardBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: BorderSide(color: p.cardBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: BorderSide(color: p.primaryBlue, width: 1.4),
        ),
      ),
      textTheme: TextTheme(
        bodyLarge: TextStyle(color: p.primaryText),
        bodyMedium: TextStyle(color: p.primaryText),
        bodySmall: TextStyle(color: p.secondaryText),
        titleMedium:
            TextStyle(color: p.primaryText, fontWeight: FontWeight.w600),
        titleLarge: TextStyle(color: p.primaryText, fontWeight: FontWeight.w700),
      ),
      extensions: const [AppPalette.light],
    );
  }

  static ThemeData get darkTheme {
    const p = AppPalette.dark;
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      primaryColor: p.primaryBlue,
      scaffoldBackgroundColor: p.background,
      cardColor: p.cardBackground,
      dividerColor: p.cardBorder,
      colorScheme: ColorScheme.dark(
        primary: p.primaryBlue,
        onPrimary: Colors.white,
        secondary: const Color(0xFF94A3B8),
        onSecondary: Colors.white,
        surface: const Color(0xFF0F141D),
        onSurface: p.primaryText,
        outline: p.cardBorder,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: p.appBar,
        foregroundColor: p.primaryText,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: overlayStyle(true),
        iconTheme: const IconThemeData(color: Colors.white),
        titleTextStyle: TextStyle(
          color: p.primaryText,
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
      ),
      cardTheme: CardThemeData(
        color: p.cardBackground,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: p.cardBorder, width: 1.2),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.inputBackground,
        hintStyle: TextStyle(color: p.secondaryText),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: BorderSide(color: p.cardBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: BorderSide(color: p.cardBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: const BorderSide(color: Color(0xFF94A3B8), width: 1.4),
        ),
      ),
      textTheme: TextTheme(
        bodyLarge: TextStyle(color: p.primaryText),
        bodyMedium: TextStyle(color: p.primaryText),
        bodySmall: TextStyle(color: p.secondaryText),
        titleMedium:
            TextStyle(color: p.primaryText, fontWeight: FontWeight.w600),
        titleLarge: TextStyle(color: p.primaryText, fontWeight: FontWeight.w700),
      ),
      extensions: const [AppPalette.dark],
    );
  }
}

class AppThemeBackground extends StatelessWidget {
  final Widget child;
  final String? overrideImagePath;
  final double? overrideOverlayOpacity;

  const AppThemeBackground({
    super.key,
    required this.child,
    this.overrideImagePath,
    this.overrideOverlayOpacity,
  });

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.of(context);
    final hasCustomFile = overrideImagePath != null &&
        overrideImagePath!.isNotEmpty &&
        File(overrideImagePath!).existsSync();

    final overlayColor = overrideOverlayOpacity != null
        ? (palette.isDark ? Colors.black : Colors.white)
            .withAlpha((overrideOverlayOpacity!.clamp(0.0, 0.9) * 255).round())
        : palette.backgroundOverlay;

    return Stack(
      fit: StackFit.expand,
      children: [
        Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [palette.background, palette.backgroundSecondary],
            ),
          ),
        ),
        if (hasCustomFile)
          Image.file(
            File(overrideImagePath!),
            fit: BoxFit.cover,
            alignment: Alignment.center,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
          )
        else
          Image.asset(
            palette.backgroundImageAsset,
            fit: BoxFit.cover,
            alignment: Alignment.center,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
          ),
        IgnorePointer(
          child: ColoredBox(color: overlayColor),
        ),
        child,
      ],
    );
  }
}
