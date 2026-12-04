import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  final bool isDark;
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
    background: Color(0xFFF4F8FF),
    backgroundSecondary: Color(0xFFE8F1FF),
    appBar: Color(0xFFFFFFFF),
    primaryBlue: Color(0xFF0057FF),
    cardBackground: Color(0xFFFFFFFF),
    cardBorder: Color(0xFFD9E7FF),
    incomingMessage: Color(0xFFE8F0FF),
    outgoingMessage: Color(0xFFD7E8FF),
    outgoingText: Color(0xFF10213D),
    primaryText: Color(0xFF10213D),
    secondaryText: Color(0xFF64748B),
    inputBackground: Color(0xFFEDF4FF),
    inputBorder: Color(0xFFD0E1FF),
    callBackgroundGradient: [
      Color(0xFFF4F8FF),
      Color(0xFFDCEBFF),
      Color(0xFFEAF2FF),
    ],
    callControlBg: Color(0xFFFFFFFF),
    callControlBorder: Color(0xFFD9E7FF),
    callControlIcon: Color(0xFF10213D),
  );

  static const AppPalette dark = AppPalette(
    isDark: true,
    background: Color(0xFF030812),
    backgroundSecondary: Color(0xFF061124),
    appBar: Color(0xFF06142E),
    primaryBlue: Color(0xFF0057FF),
    cardBackground: Color(0xFF0B172A),
    cardBorder: Color(0xFF1D56B8),
    incomingMessage: Color(0xFF132238),
    outgoingMessage: Color(0xFF0057FF),
    outgoingText: Color(0xFFFFFFFF),
    primaryText: Color(0xFFFFFFFF),
    secondaryText: Color(0xFF94A3B8),
    inputBackground: Color(0xFF0E1D34),
    inputBorder: Color(0xFF1E3A6E),
    callBackgroundGradient: [
      Color(0xFF020817),
      Color(0xFF061B44),
      Color(0xFF030B1E),
    ],
    callControlBg: Color(0xFF0F213E),
    callControlBorder: Color(0xFF1D56B8),
    callControlIcon: Color(0xFFFFFFFF),
  );

  @override
  AppPalette copyWith({
    bool? isDark,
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
      systemNavigationBarColor:
          isDark ? AppPalette.dark.background : AppPalette.light.background,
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
        secondary: p.primaryBlue,
        onSecondary: Colors.white,
        surface: p.cardBackground,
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
        titleMedium: TextStyle(color: p.primaryText, fontWeight: FontWeight.w600),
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
        secondary: const Color(0xFF1A8CFF),
        onSecondary: Colors.white,
        surface: p.cardBackground,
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
          borderSide: const BorderSide(color: Color(0xFF1A8CFF), width: 1.4),
        ),
      ),
      textTheme: TextTheme(
        bodyLarge: TextStyle(color: p.primaryText),
        bodyMedium: TextStyle(color: p.primaryText),
        bodySmall: TextStyle(color: p.secondaryText),
        titleMedium: TextStyle(color: p.primaryText, fontWeight: FontWeight.w600),
        titleLarge: TextStyle(color: p.primaryText, fontWeight: FontWeight.w700),
      ),
      extensions: const [AppPalette.dark],
    );
  }
}
