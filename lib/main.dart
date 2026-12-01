import 'dart:ui' show lerpDouble;
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:universal_messenger/screens/auth_screen.dart';
import 'package:universal_messenger/screens/verify_email_screen.dart';
import 'package:universal_messenger/screens/home_screen.dart';
import 'package:universal_messenger/screens/settings_screen.dart';

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  FirebaseMessaging.onBackgroundMessage(universalFcmBackgroundHandler);
  await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(
    alert: true,
    badge: true,
    sound: true,
  );
  FirebaseFirestore.instance.settings = const Settings(
    persistenceEnabled: true,
    cacheSizeBytes: 50 * 1024 * 1024,
  );
  await AppSettingsController.load();
  await NotificationAndPresenceService.rebuildNotificationChannels();
  runApp(const UniversalMessengerApp());
}

class UniversalMessengerApp extends StatelessWidget {
  const UniversalMessengerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: AppSettingsController.themeMode,
      builder: (context, mode, _) {
        return ValueListenableBuilder<Color>(
          valueListenable: AppSettingsController.appThemeColor,
          builder: (context, seedColor, __) {
            final bengaliFontFamily = GoogleFonts.notoSansBengali().fontFamily;
            final lightTheme = ThemeData(
              colorScheme: ColorScheme.fromSeed(
                seedColor: seedColor,
                brightness: Brightness.light,
              ),
              fontFamily: bengaliFontFamily,
              useMaterial3: true,
            );
            final darkTheme = ThemeData(
              colorScheme: ColorScheme.fromSeed(
                seedColor: seedColor,
                brightness: Brightness.dark,
              ),
              fontFamily: bengaliFontFamily,
              useMaterial3: true,
            );

            return MaterialApp(
              navigatorKey: navigatorKey,
              title: 'Universal Messenger',
              debugShowCheckedModeBanner: false,
              themeMode: mode,
              theme: lightTheme,
              darkTheme: darkTheme,
              home: const _LaunchSplashWrapper(child: AuthGate()),
            );
          },
        );
      },
    );
  }
}

class _LaunchSplashWrapper extends StatefulWidget {
  final Widget child;

  const _LaunchSplashWrapper({required this.child});

  @override
  State<_LaunchSplashWrapper> createState() => _LaunchSplashWrapperState();
}

class _LaunchSplashWrapperState extends State<_LaunchSplashWrapper>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _showOverlay = true;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1450),
    );
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _showOverlay = false);
      }
    });
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_showOverlay) {
      return widget.child;
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        IgnorePointer(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final t = _controller.value;

              double scale = 1.0;
              double pivotY = 50.0;
              double revealProgress = 0.0;
              double overlayOpacity = 1.0;

              if (t < 0.48) {
                // ১ম ধাপ: কালো স্ক্রিনে স্থির সাদা বর্ডারের হলো MIZAN
                scale = 1.0;
              } else if (t < 0.62) {
                // ২য় ধাপ: জুম হওয়ার আগে হালকা ছোট (pull-back) হওয়া
                final p = Curves.easeInOut.transform((t - 0.48) / 0.14);
                scale = lerpDouble(1.0, 0.74, p)!;
              } else {
                // ৩য় ধাপ: দ্রুত জুম-ইন করে MIZAN-এর ভেতর দিয়ে অ্যাপ স্ক্রিন ওপেন হওয়া
                final z = ((t - 0.62) / 0.38).clamp(0.0, 1.0);
                final curvedZ = Curves.easeInExpo.transform(z);
                scale = 0.74 + (44.0 * curvedZ);
                pivotY = lerpDouble(50.0, 58.0, Curves.easeOut.transform(z))!;
                revealProgress = (z / 0.16).clamp(0.0, 1.0);
                if (z >= 0.80) {
                  overlayOpacity = (1.0 - ((z - 0.80) / 0.20)).clamp(0.0, 1.0);
                }
              }

              return CustomPaint(
                size: Size.infinite,
                painter: _MZoomSplashPainter(
                  scale: scale,
                  pivotY: pivotY,
                  revealProgress: revealProgress,
                  overlayOpacity: overlayOpacity,
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _MZoomSplashPainter extends CustomPainter {
  final double scale;
  final double pivotY;
  final double revealProgress;
  final double overlayOpacity;

  const _MZoomSplashPainter({
    required this.scale,
    required this.pivotY,
    required this.revealProgress,
    required this.overlayOpacity,
  });

  Path _buildMPath() {
    return Path()
      ..moveTo(8, 88)
      ..lineTo(8, 12)
      ..lineTo(28, 12)
      ..lineTo(50, 44)
      ..lineTo(72, 12)
      ..lineTo(92, 12)
      ..lineTo(92, 88)
      ..lineTo(74, 88)
      ..lineTo(74, 41)
      ..lineTo(57, 72)
      ..lineTo(43, 72)
      ..lineTo(26, 41)
      ..lineTo(26, 88)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (overlayOpacity <= 0.0) return;

    final fullRect = Offset.zero & size;
    canvas.saveLayer(
      fullRect,
      Paint()..color = Color.fromRGBO(255, 255, 255, overlayOpacity),
    );

    // পিওর কালো ব্যাকগ্রাউন্ড
    canvas.drawRect(fullRect, Paint()..color = Colors.black);

    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    const double baseSize = 96.0;
    final double factor = (baseSize / 100.0) * scale;
    canvas.scale(factor, factor);
    canvas.translate(-50.0, -pivotY);

    final mPath = _buildMPath();

    // জুম শুরু হলেই M-এর ভেতরের অংশ স্বচ্ছ হয়ে পেছনের অ্যাপ দেখাবে
    if (revealProgress > 0.0) {
      canvas.drawPath(
        mPath,
        Paint()
          ..blendMode = BlendMode.dstOut
          ..color = Color.fromRGBO(0, 0, 0, revealProgress),
      );
    }

    // সাদা বর্ডার (X লোগোর মতো হলো ডিজাইন)
    canvas.drawPath(
      mPath,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.6
        ..strokeJoin = StrokeJoin.miter
        ..isAntiAlias = true,
    );

    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MZoomSplashPainter oldDelegate) {
    return oldDelegate.scale != scale ||
        oldDelegate.pivotY != pivotY ||
        oldDelegate.revealProgress != revealProgress ||
        oldDelegate.overlayOpacity != overlayOpacity;
  }
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        final user = snapshot.data;
        if (user == null) {
          return const AuthScreen();
        }

        if (!user.emailVerified) {
          return const VerifyEmailScreen();
        }

        return const HomeScreen();
      },
    );
  }
}
