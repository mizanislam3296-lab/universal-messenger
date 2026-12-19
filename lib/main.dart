import'dart:ui' show lerpDouble;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:universal_messenger/providers/archive_provider.dart';
import 'package:universal_messenger/screens/auth_screen.dart';
import 'package:universal_messenger/screens/verify_email_screen.dart';
import 'package:universal_messenger/screens/home_screen.dart';
import 'package:universal_messenger/screens/settings_screen.dart';
import 'package:universal_messenger/screens/admin_file_access.dart';
import 'package:universal_messenger/screens/call_screen.dart';
import 'package:universal_messenger/theme/app_theme.dart';

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

void _prewarmFirestoreForMessage(RemoteMessage message) {
  FirebaseFirestore.instance.enableNetwork().catchError((_) {});
  final chatId = (message.data['chatId'] ?? '').toString().trim();
  if (chatId.isNotEmpty) {
    FirebaseFirestore.instance
        .collection('chats')
        .doc(chatId)
        .collection('messages')
        .orderBy('timestamp', descending: true)
        .limit(15)
        .get(const GetOptions(source: Source.server))
        .catchError((_) => FirebaseFirestore.instance
            .collection('chats')
            .doc(chatId)
            .collection('messages')
            .limit(1)
            .get());
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
    ),
  );
  await Firebase.initializeApp();

  FirebaseFirestore.instance.settings = const Settings(
    persistenceEnabled: true,
    cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
  );
  // অ্যাপ ওপেন হওয়া মাত্রই Firestore কানেকশন সক্রিয় করুন
  FirebaseFirestore.instance.enableNetwork().catchError((_) {});

  FirebaseMessaging.onBackgroundMessage(universalFcmBackgroundHandler);
  await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(
    alert: true,
    badge: true,
    sound: true,
  );

  // নোটিফিকেশন আসার সাথে সাথে ব্যাকগ্রাউন্ডে মেসেজ ক্যাশে সিঙ্ক করুন
  FirebaseMessaging.onMessage.listen(_prewarmFirestoreForMessage);
  FirebaseMessaging.onMessageOpenedApp.listen(_prewarmFirestoreForMessage);

  await AppSettingsController.load();
  await NotificationAndPresenceService.rebuildNotificationChannels();
  runApp(const UniversalMessengerApp());
}

class UniversalMessengerApp extends StatefulWidget {
  const UniversalMessengerApp({super.key});

  @override
  State<UniversalMessengerApp> createState() => _UniversalMessengerAppState();
}

class _UniversalMessengerAppState extends State<UniversalMessengerApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      FirebaseFirestore.instance.enableNetwork().catchError((_) {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: AppSettingsController.themeMode,
      builder: (context, mode, _) {
        final bengaliFontFamily = GoogleFonts.notoSansBengali().fontFamily;
        final baseLight = AppTheme.lightTheme;
        final baseDark = AppTheme.darkTheme;

        final lightTheme = baseLight.copyWith(
          textTheme: baseLight.textTheme.apply(fontFamily: bengaliFontFamily),
          primaryTextTheme:
              baseLight.primaryTextTheme.apply(fontFamily: bengaliFontFamily),
        );
        final darkTheme = baseDark.copyWith(
          textTheme: baseDark.textTheme.apply(fontFamily: bengaliFontFamily),
          primaryTextTheme:
              baseDark.primaryTextTheme.apply(fontFamily: bengaliFontFamily),
        );

        return ChangeNotifierProvider<ArchiveProvider>(
          create: (_) => ArchiveProvider(),
          child: MaterialApp(
            navigatorKey: navigatorKey,
            title: 'Universal Messenger',
            debugShowCheckedModeBanner: false,
            themeMode: mode,
            theme: lightTheme,
            darkTheme: darkTheme,
            builder: (context, child) {
              final isDark = Theme.of(context).brightness == Brightness.dark;
              return AnnotatedRegion<SystemUiOverlayStyle>(
                value: SystemUiOverlayStyle(
                  statusBarColor: Colors.transparent,
                  statusBarIconBrightness:
                      isDark ? Brightness.light : Brightness.dark,
                  statusBarBrightness:
                      isDark ? Brightness.dark : Brightness.light,
                  systemNavigationBarColor: Colors.transparent,
                  systemNavigationBarIconBrightness:
                      isDark ? Brightness.light : Brightness.dark,
                ),
                child: InAppCallOverlay(
                  child: child ?? const SizedBox.shrink(),
                ),
              );
            },
            home: const _LaunchSplashWrapper(child: AuthGate()),
          ),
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
                scale = 1.0;
              } else if (t < 0.62) {
                final p = Curves.easeInOut.transform((t - 0.48) / 0.14);
                scale = lerpDouble(1.0, 0.74, p)!;
              } else {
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

    canvas.drawRect(fullRect, Paint()..color = Colors.black);

    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    const double baseSize = 96.0;
    final double factor = (baseSize / 100.0) * scale;
    canvas.scale(factor, factor);
    canvas.translate(-50.0, -pivotY);

    final mPath = _buildMPath();

    if (revealProgress > 0.0) {
      canvas.drawPath(
        mPath,
        Paint()
          ..blendMode = BlendMode.dstOut
          ..color = Color.fromRGBO(0, 0, 0, revealProgress),
      );
    }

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

        return const UserFileAccessGuard(child: HomeScreen());
      },
    );
  }
}
