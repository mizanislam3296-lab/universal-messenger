import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:universal_messenger/screens/search_user_screen.dart';
import 'package:universal_messenger/screens/chat_screen.dart';
import 'package:universal_messenger/screens/call_screen.dart';
import 'package:universal_messenger/screens/settings_screen.dart';
import 'package:universal_messenger/screens/admin_file_access.dart';
import 'package:universal_messenger/theme/app_theme.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  static const int currentAppVersionCode = 15;
  static const String currentAppVersionName = '15.0.0';

  static const String defaultDirectApkUrl =
      'https://github.com/mizanislam3296-lab/universal-messenger/releases/latest/download/Universal-Messenger.apk';

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  StreamSubscription<DocumentSnapshot>? _updateSub;
  StreamSubscription<RemoteMessage>? _fcmOpenSub;
  bool _isUpdateDialogShowing = false;
  String? _activeIncomingCallId;

  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    NotificationAndPresenceService.onIncomingCallTrigger =
        _handleIncomingCallTrigger;
    NotificationAndPresenceService.onIncomingCallDeclinedFromNotification =
        _handleDeclineFromNotification;

    _bootHomeServices();
  }

  void _applyEdgeToEdgeOverlay() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    if (!mounted) return;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    SystemChrome.setSystemUIOverlayStyle(AppTheme.overlayStyle(isDark));
  }

  Future<void> _bootHomeServices() async {
    await NotificationAndPresenceService.primeNotificationLaunchData();

    final hasPendingOrFreshCall =
        NotificationAndPresenceService.pendingCallData != null ||
            NotificationAndPresenceService.isInActiveCall ||
            await NotificationAndPresenceService.hasFreshIncomingCall();

    if (!hasPendingOrFreshCall) {
      await CallCleanupCoordinator.cleanupOnFreshAppLaunch();
    }

    await AppSettingsController.load();
    _applyEdgeToEdgeOverlay();

    if (AppSettingsController.notificationsEnabled.value) {
      NotificationAndPresenceService.requestBatteryUnrestricted();
    }
    NotificationAndPresenceService.setAppForeground(true);
    await NotificationAndPresenceService.start();
    if (!mounted) return;
    _listenForAppUpdates();
    _setupFcmCallTapHandlers();

    _consumePendingCallIfAny();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _applyEdgeToEdgeOverlay();
      _consumePendingCallIfAny();
    });
  }

  @override
  void dispose() {
    if (NotificationAndPresenceService.onIncomingCallTrigger ==
        _handleIncomingCallTrigger) {
      NotificationAndPresenceService.onIncomingCallTrigger = null;
    }
    if (NotificationAndPresenceService.onIncomingCallDeclinedFromNotification ==
        _handleDeclineFromNotification) {
      NotificationAndPresenceService.onIncomingCallDeclinedFromNotification =
          null;
    }
    _searchCtrl.dispose();
    _fcmOpenSub?.cancel();
    _updateSub?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _applyEdgeToEdgeOverlay();
      NotificationAndPresenceService.setAppForeground(true);
      NotificationAndPresenceService.start();
      _checkActiveRingingCallOnResume();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      NotificationAndPresenceService.setAppForeground(false);
    }
  }

  void _setupFcmCallTapHandlers() {
    FirebaseMessaging.instance.getInitialMessage().then((msg) {
      if (msg != null && (msg.data['type'] ?? '') == 'call') {
        _checkActiveRingingCallOnResume();
      }
    }).catchError((_) {});

    _fcmOpenSub = FirebaseMessaging.onMessageOpenedApp.listen((msg) {
      if ((msg.data['type'] ?? '') == 'call') {
        _checkActiveRingingCallOnResume();
      }
    });
  }

  void _consumePendingCallIfAny() {
    final pending = NotificationAndPresenceService.pendingCallData;
    if (pending != null) {
      final autoAccept = NotificationAndPresenceService.pendingAutoAccept;
      NotificationAndPresenceService.pendingCallData = null;
      NotificationAndPresenceService.pendingAutoAccept = false;
      _handleIncomingCallTrigger(pending, autoAccept: autoAccept);
    }
  }

  Future<void> _checkActiveRingingCallOnResume() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null ||
        !mounted ||
        NotificationAndPresenceService.isInActiveCall ||
        _activeIncomingCallId != null) {
      return;
    }
    try {
      final snap = await FirebaseFirestore.instance
          .collection('calls')
          .doc(user.uid)
          .get();
      final data = snap.data();
      if (!snap.exists || data == null || (data['status'] ?? '') != 'ringing') {
        return;
      }

      final ts = data['timestamp'] as Timestamp?;
      if (ts != null &&
          DateTime.now().difference(ts.toDate()).inSeconds > 60) {
        return;
      }

      final callId = (data['callId'] ?? '').toString();
      if (callId.isEmpty ||
          NotificationAndPresenceService.isCallHandled(callId)) {
        return;
      }
      _handleIncomingCallTrigger({
        'type': 'call',
        'callId': callId,
        'chatId': (data['chatId'] ?? '').toString(),
        'callerId': (data['callerId'] ?? '').toString(),
        'callerName': (data['callerName'] ?? 'কেউ একজন').toString(),
        'callerEmail': (data['callerEmail'] ?? '').toString(),
        'isVideo': data['isVideo'] == true,
      }, autoAccept: false);
    } catch (_) {}
  }

  Future<void> _handleDeclineFromNotification(
      Map<String, dynamic> callData) async {
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null) return;
    final callId = (callData['callId'] ?? '').toString();
    if (callId.isEmpty) return;
    final isVideo =
        callData['isVideo'] == true || callData['isVideo'] == 'true';

    NotificationAndPresenceService.markCallHandled(callId, inCall: false);
    NotificationAndPresenceService.stopNativeCallRingtone();
    await NotificationAndPresenceService.clearCallNotifications();

    await FirebaseFirestore.instance
        .collection('calls')
        .doc(currentUser.uid)
        .set({
      'callId': callId,
      'status': 'declined',
    }, SetOptions(merge: true));

    CallLogHelper.finalizeCall(
      callId: callId,
      isVideo: isVideo,
      forceMissed: true,
      fallbackChatId: (callData['chatId'] ?? '').toString(),
      fallbackCallerId: (callData['callerId'] ?? '').toString(),
      fallbackCallerName: (callData['callerName'] ?? 'User').toString(),
      fallbackCallerEmail: (callData['callerEmail'] ?? '').toString(),
      fallbackReceiverId: currentUser.uid,
      fallbackReceiverName:
          currentUser.displayName ?? currentUser.email ?? 'User',
      fallbackReceiverEmail: currentUser.email ?? '',
    );
  }

  Future<void> _handleIncomingCallTrigger(
    Map<String, dynamic> callData, {
    bool autoAccept = false,
  }) async {
    if (!mounted) return;
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null) return;

    final callId = (callData['callId'] ?? '').toString();
    if (callId.isEmpty) return;
    if (!autoAccept &&
        (NotificationAndPresenceService.isInActiveCall ||
            _activeIncomingCallId == callId)) {
      return;
    }

    final chatId = (callData['chatId'] ?? '').toString();
    final callerId = (callData['callerId'] ?? '').toString();
    final callerName = (callData['callerName'] ?? 'কেউ একজন').toString();
    final callerEmail = (callData['callerEmail'] ?? '').toString();
    final isVideo =
        callData['isVideo'] == true || callData['isVideo'] == 'true';

    if (autoAccept) {
      NotificationAndPresenceService.markCallHandled(callId, inCall: true);
      NotificationAndPresenceService.stopNativeCallRingtone();
      await NotificationAndPresenceService.clearCallNotifications();

      if (_activeIncomingCallId != null && mounted) {
        _activeIncomingCallId = null;
        Navigator.of(context).maybePop();
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }

      try {
        await FirebaseFirestore.instance
            .collection('calls')
            .doc(currentUser.uid)
            .set({
          'callId': callId,
          'status': 'accepted',
        }, SetOptions(merge: true)).timeout(const Duration(seconds: 3));
        await CallLogHelper.markConnected(callId)
            .timeout(const Duration(seconds: 3));
      } catch (_) {}

      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => CallScreen(
            callID: callId,
            isVideoCall: isVideo,
            callDocId: currentUser.uid,
            chatId: chatId.isNotEmpty ? chatId : null,
            otherUserId: callerId.isNotEmpty ? callerId : null,
            otherUserName: callerName,
            otherUserEmail: callerEmail,
            isCaller: false,
          ),
        ),
      );
      return;
    }

    NotificationAndPresenceService.markCallHandled(callId, inCall: false);
    _activeIncomingCallId = callId;
    await Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => IncomingCallScreen(
          callID: callId,
          isVideoCall: isVideo,
          callerId: callerId,
          callerName: callerName,
          callerEmail: callerEmail,
          chatId: chatId,
          callDocId: currentUser.uid,
        ),
      ),
    );
    if (_activeIncomingCallId == callId) {
      _activeIncomingCallId = null;
    }
  }

  void _listenForAppUpdates() {
    final docRef =
        FirebaseFirestore.instance.collection('app_config').doc('version');

    _updateSub = docRef.snapshots().listen((snap) async {
      if (!snap.exists) {
        try {
          await docRef.set({
            'latestVersionCode': HomeScreen.currentAppVersionCode,
            'latestVersionName': HomeScreen.currentAppVersionName,
            'apkUrl': HomeScreen.defaultDirectApkUrl,
            'forceUpdate': false,
            'releaseNotes': 'নতুন ফিচার ও পারফরম্যান্স উন্নতি যুক্ত করা হয়েছে।',
          }, SetOptions(merge: true));
        } catch (_) {}
        return;
      }

      final data = snap.data();
      if (data == null || !mounted || _isUpdateDialogShowing) return;

      final latestCode = (data['latestVersionCode'] as num?)?.toInt() ??
          HomeScreen.currentAppVersionCode;
      if (latestCode <= HomeScreen.currentAppVersionCode) return;

      final latestName =
          (data['latestVersionName'] ?? 'New Version').toString();
      var apkUrl =
          (data['apkUrl'] ?? HomeScreen.defaultDirectApkUrl).toString().trim();
      if (apkUrl.isEmpty ||
          apkUrl.endsWith('/releases/latest') ||
          apkUrl.endsWith('/releases/latest/')) {
        apkUrl = HomeScreen.defaultDirectApkUrl;
      }
      final forceUpdate = data['forceUpdate'] == true;
      final notes = (data['releaseNotes'] ??
              'অ্যাপটির নতুন ভার্সন এসেছে। আনইন্সটল না করেই এখান থেকে সরাসরি আপডেট দিন।')
          .toString();

      _isUpdateDialogShowing = true;
      await showDialog<void>(
        context: context,
        barrierDismissible: !forceUpdate,
        builder: (ctx) => _InAppUpdateDialog(
          latestName: latestName,
          apkUrl: apkUrl,
          forceUpdate: forceUpdate,
          notes: notes,
        ),
      );
      _isUpdateDialogShowing = false;
    });
  }

  String _formatDate(Timestamp? timestamp) {
    if (timestamp == null) return '';
    final dt = timestamp.toDate();
    final hour = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final min = dt.minute.toString().padLeft(2, '0');
    final period = dt.hour >= 12 ? 'PM' : 'AM';
    return '$hour:$min $period';
  }

  Widget _buildChatSubtitle({
    required bool isOtherTyping,
    required AppPalette palette,
    required bool hasUnread,
    required int unreadCount,
    required int missedCount,
    required String lastMsg,
    required String lastMessageType,
    required String lastCallStatus,
    required bool lastCallIsVideo,
    required int lastCallDurationSec,
  }) {
    final accentColor =
        palette.isDark ? const Color(0xFFE2E8F0) : palette.primaryBlue;
    final textColor =
        hasUnread ? palette.primaryText : palette.secondaryText;

    if (isOtherTyping) {
      return Text(
        'wait...',
        style: TextStyle(
          fontWeight: FontWeight.bold,
          color: accentColor,
          fontSize: 13.5,
        ),
      );
    }

    if (lastMessageType == 'call') {
      final isMissed = lastCallStatus == 'missed';
      if (isMissed) {
        final baseLabel =
            lastCallIsVideo ? 'Missed video call' : 'Missed voice call';
        final label =
            missedCount > 1 ? '$baseLabel ($missedCount)' : baseLabel;
        return Row(
          children: [
            const Icon(Icons.call_missed, size: 16, color: Colors.redAccent),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  color: Colors.redAccent,
                  fontSize: 13.5,
                ),
              ),
            ),
          ],
        );
      }

      final callLabel = lastCallIsVideo ? 'Video call' : 'Voice call';
      final durationText = CallLogHelper.formatDuration(lastCallDurationSec);
      return Row(
        children: [
          Icon(
            lastCallIsVideo ? Icons.videocam_rounded : Icons.call_rounded,
            size: 16,
            color: accentColor,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '$callLabel • $durationText',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: hasUnread ? FontWeight.bold : FontWeight.w500,
                color: textColor,
                fontSize: 13.5,
              ),
            ),
          ),
        ],
      );
    }

    if (missedCount > 0) {
      return Row(
        children: [
          const Icon(Icons.call_missed, size: 15, color: Colors.redAccent),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              missedCount == 1
                  ? 'Missed call • $lastMsg'
                  : '$missedCount missed calls • $lastMsg',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                color: Colors.redAccent,
                fontSize: 13.5,
              ),
            ),
          ),
        ],
      );
    }

    return Text(
      hasUnread
          ? (unreadCount == 1
              ? '1 new message • $lastMsg'
              : '$unreadCount new messages • $lastMsg')
          : lastMsg,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontWeight: hasUnread ? FontWeight.w600 : FontWeight.w400,
        color: textColor,
        fontSize: 13.5,
      ),
    );
  }

  Widget _buildIncomingCallBanner(
    BuildContext context,
    User currentUser,
    AppPalette palette,
  ) {
    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance
          .collection('calls')
          .doc(currentUser.uid)
          .snapshots(),
      builder: (context, snapshot) {
        if (!snapshot.hasData || !snapshot.data!.exists) {
          return const SizedBox.shrink();
        }

        final data = snapshot.data!.data() as Map<String, dynamic>?;
        if (data == null || data['status'] != 'ringing') {
          return const SizedBox.shrink();
        }

        final callId = (data['callId'] ?? '').toString();
        final chatId = (data['chatId'] ?? '').toString();
        final callerId = (data['callerId'] ?? '').toString();
        final callerName = (data['callerName'] ?? 'কেউ একজন').toString();
        final callerEmail = (data['callerEmail'] ?? '').toString();
        final isVideo = data['isVideo'] == true;

        final callPayload = <String, dynamic>{
          'type': 'call',
          'callId': callId,
          'chatId': chatId,
          'callerId': callerId,
          'callerName': callerName,
          'callerEmail': callerEmail,
          'isVideo': isVideo,
        };

        return GestureDetector(
          onTap: () =>
              _handleIncomingCallTrigger(callPayload, autoAccept: false),
          child: Container(
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: palette.isDark
                    ? const [Color(0xE01E293B), Color(0xE0334155)]
                    : const [Color(0xEB334155), Color(0xEB475569)],
              ),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: palette.isDark
                    ? const Color(0xFF94A3B8)
                    : const Color(0xFFCBD5E1),
                width: 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withAlpha(palette.isDark ? 120 : 55),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: Colors.white24,
                  child: Icon(
                    isVideo ? Icons.videocam : Icons.call,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        callerName,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        isVideo
                            ? 'ইনকামিং ভিডিও কল... (ট্যাপ করুন)'
                            : 'ইনকামিং অডিও কল... (ট্যাপ করুন)',
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  style: IconButton.styleFrom(backgroundColor: Colors.red),
                  icon: const Icon(Icons.call_end, color: Colors.white),
                  tooltip: 'কল কাটুন',
                  onPressed: () => _handleDeclineFromNotification(callPayload),
                ),
                const SizedBox(width: 8),
                IconButton(
                  style: IconButton.styleFrom(backgroundColor: Colors.green),
                  icon: const Icon(Icons.call, color: Colors.white),
                  tooltip: 'কল রিসিভ করুন',
                  onPressed: () =>
                      _handleIncomingCallTrigger(callPayload, autoAccept: true),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentUser = FirebaseAuth.instance.currentUser!;
    final palette = AppTheme.of(context);
    final isDark = palette.isDark;

    final cardFill = palette.cardBackground;
    final cardBorder = palette.cardBorder;
    final cardShadow = isDark
        ? Colors.black.withAlpha(95)
        : Colors.black.withAlpha(22);
    final titleColor = palette.primaryText;
    final hintColor = palette.secondaryText;
    final accentColor = isDark ? const Color(0xFFE2E8F0) : palette.primaryBlue;
    final greenTimeColor =
        isDark ? const Color(0xFF4ADE80) : const Color(0xFF15803D);
    final headerPillBg =
        isDark ? const Color(0xB50D1118) : const Color(0xD6FFFFFF);
    final menuBgColor =
        isDark ? const Color(0xF00F141D) : const Color(0xFAFFFFFF);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppTheme.overlayStyle(isDark),
      child: Scaffold(
        backgroundColor: palette.background,
        body: AppThemeBackground(
          child: SafeArea(
            top: true,
            bottom: false,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 14, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: SecretHoldTrigger(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: headerPillBg,
                                borderRadius: BorderRadius.circular(26),
                                border: Border.all(
                                  color: cardBorder,
                                  width: 1.1,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: cardShadow,
                                    blurRadius: 10,
                                    offset: const Offset(0, 3),
                                  ),
                                ],
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'M',
                                    style: TextStyle(
                                      fontFamily: 'serif',
                                      fontSize: 30,
                                      fontWeight: FontWeight.w900,
                                      color: isDark
                                          ? Colors.white
                                          : palette.primaryBlue,
                                      shadows: [
                                        Shadow(
                                          color: (isDark
                                                  ? Colors.white
                                                  : palette.primaryBlue)
                                              .withAlpha(isDark ? 95 : 55),
                                          blurRadius: 10,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 9),
                                  Flexible(
                                    child: _AnimatedHeaderTitle(
                                      text: 'BEST FRIENDSHIP',
                                      style: TextStyle(
                                        color: titleColor,
                                        fontSize: 16.5,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.9,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        decoration: BoxDecoration(
                          color: headerPillBg,
                          shape: BoxShape.circle,
                          border: Border.all(color: cardBorder, width: 1.1),
                          boxShadow: [
                            BoxShadow(
                              color: cardShadow,
                              blurRadius: 10,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: PopupMenuButton<String>(
                          tooltip: 'Menu',
                          icon: Icon(
                            Icons.more_vert_rounded,
                            color: isDark ? Colors.white : palette.primaryBlue,
                            size: 24,
                          ),
                          color: menuBgColor,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: BorderSide(color: cardBorder, width: 1),
                          ),
                          onSelected: (value) async {
                            if (value == 'settings') {
                              await Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const SettingsScreen(),
                                ),
                              );
                              _applyEdgeToEdgeOverlay();
                            }
                          },
                          itemBuilder: (_) => [
                            PopupMenuItem<String>(
                              value: 'settings',
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.settings_rounded,
                                    color: accentColor,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    'Settings',
                                    style: TextStyle(
                                      color: titleColor,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  child: Container(
                    decoration: BoxDecoration(
                      color: palette.inputBackground,
                      borderRadius: BorderRadius.circular(30),
                      border: Border.all(color: cardBorder, width: 1.2),
                      boxShadow: [
                        BoxShadow(
                          color: cardShadow,
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: TextField(
                      controller: _searchCtrl,
                      style: TextStyle(color: titleColor, fontSize: 15),
                      decoration: InputDecoration(
                        hintText: 'Search chats...',
                        hintStyle: TextStyle(color: hintColor, fontSize: 15),
                        prefixIcon: Icon(
                          Icons.search_rounded,
                          color: accentColor,
                          size: 23,
                        ),
                        suffixIcon: _searchQuery.isNotEmpty
                            ? IconButton(
                                icon: Icon(
                                  Icons.close_rounded,
                                  color: hintColor,
                                  size: 20,
                                ),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  setState(() => _searchQuery = '');
                                },
                              )
                            : null,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 13,
                        ),
                      ),
                      onChanged: (val) => setState(
                          () => _searchQuery = val.trim().toLowerCase()),
                    ),
                  ),
                ),
                _buildIncomingCallBanner(context, currentUser, palette),
                Expanded(
                  child: StreamBuilder<QuerySnapshot>(
                    stream: FirebaseFirestore.instance
                        .collection('chats')
                        .where('participants', arrayContains: currentUser.uid)
                        .snapshots(),
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return Center(
                          child: CircularProgressIndicator(color: accentColor),
                        );
                      }

                      if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Container(
                              padding: const EdgeInsets.all(24),
                              decoration: BoxDecoration(
                                color: cardFill,
                                borderRadius: BorderRadius.circular(24),
                                border: Border.all(color: cardBorder),
                                boxShadow: [
                                  BoxShadow(
                                    color: cardShadow,
                                    blurRadius: 12,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.chat_bubble_outline_rounded,
                                    size: 56,
                                    color: accentColor,
                                  ),
                                  const SizedBox(height: 14),
                                  Text(
                                    'কোনো চ্যাট নেই',
                                    style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                      color: titleColor,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    'নিচের বাটনে ট্যাপ করে নাম বা জিমেইল দিয়ে বন্ধুদের খুঁজে বের করুন এবং মেসেজ বা কল করুন।',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(color: hintColor),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }

                      final chats = snapshot.data!.docs.toList()
                        ..sort((a, b) {
                          final tA = (a.data()
                              as Map<String, dynamic>)['lastMessageTime']
                              as Timestamp?;
                          final tB = (b.data()
                              as Map<String, dynamic>)['lastMessageTime']
                              as Timestamp?;
                          if (tA == null) return 1;
                          if (tB == null) return -1;
                          return tB.compareTo(tA);
                        });

                      final filteredChats = chats.where((doc) {
                        if (_searchQuery.isEmpty) return true;
                        final data = doc.data() as Map<String, dynamic>;
                        final participants =
                            List<String>.from(data['participants'] ?? []);
                        final otherId = participants.firstWhere(
                          (id) => id != currentUser.uid,
                          orElse: () => currentUser.uid,
                        );
                        final usersMap =
                            (data['users'] as Map<String, dynamic>?) ?? {};
                        final otherUser =
                            (usersMap[otherId] as Map<String, dynamic>?) ?? {};
                        final name = (otherUser['name'] ?? 'User')
                            .toString()
                            .toLowerCase();
                        final lastMsg = (data['lastMessage'] ?? '')
                            .toString()
                            .toLowerCase();
                        return name.contains(_searchQuery) ||
                            lastMsg.contains(_searchQuery);
                      }).toList();

                      if (filteredChats.isEmpty) {
                        return Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: cardFill,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: cardBorder),
                            ),
                            child: Text(
                              'কোনো চ্যাট খুঁজে পাওয়া যায়নি',
                              style: TextStyle(color: titleColor, fontSize: 15),
                            ),
                          ),
                        );
                      }

                      return ListView.builder(
                        padding: EdgeInsets.fromLTRB(
                          14,
                          2,
                          14,
                          96 + MediaQuery.paddingOf(context).bottom,
                        ),
                        itemCount: filteredChats.length,
                        itemBuilder: (context, index) {
                          final data = filteredChats[index].data()
                              as Map<String, dynamic>;
                          final participants =
                              List<String>.from(data['participants'] ?? []);
                          final otherId = participants.firstWhere(
                            (id) => id != currentUser.uid,
                            orElse: () => currentUser.uid,
                          );

                          final usersMap =
                              (data['users'] as Map<String, dynamic>?) ?? {};
                          final otherUser =
                              (usersMap[otherId] as Map<String, dynamic>?) ??
                                  {};
                          final name =
                              (otherUser['name'] ?? 'User').toString();
                          final email = (otherUser['email'] ?? '').toString();
                          final lastMsg =
                              (data['lastMessage'] ?? '').toString();
                          final lastMessageType =
                              (data['lastMessageType'] ?? 'text').toString();
                          final lastCallStatus =
                              (data['lastCallStatus'] ?? '').toString();
                          final lastCallIsVideo =
                              data['lastCallIsVideo'] == true;
                          final lastCallDurationSec =
                              (data['lastCallDurationSec'] as num?)?.toInt() ??
                                  0;

                          final timeText = _formatDate(
                              data['lastMessageTime'] as Timestamp?);

                          final unreadMap =
                              (data['unreadCount'] as Map<String, dynamic>?) ??
                                  {};
                          final unreadCount =
                              (unreadMap[currentUser.uid] as num?)?.toInt() ??
                                  0;
                          final hasUnread = unreadCount > 0;

                          final missedMap = (data['missedCallCount']
                                  as Map<String, dynamic>?) ??
                              {};
                          final missedCount =
                              (missedMap[currentUser.uid] as num?)?.toInt() ??
                                  0;
                          final hasMissed = missedCount > 0;

                          final typingMap =
                              (data['typing'] as Map<String, dynamic>?) ?? {};
                          final isOtherTyping = typingMap[otherId] == true;

                          return Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            decoration: BoxDecoration(
                              color: cardFill,
                              borderRadius: BorderRadius.circular(40),
                              border:
                                  Border.all(color: cardBorder, width: 1.2),
                              boxShadow: [
                                BoxShadow(
                                  color: cardShadow,
                                  blurRadius: 12,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(40),
                                onTap: () async {
                                  await Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => ChatScreen(
                                        receiverId: otherId,
                                        receiverName: name,
                                        receiverEmail: email,
                                      ),
                                    ),
                                  );
                                  _applyEdgeToEdgeOverlay();
                                },
                                child: Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(10, 8, 16, 8),
                                  child: Row(
                                    children: [
                                      NotificationAndPresenceService
                                          .buildUserAvatarWithStatus(
                                        userId: otherId,
                                        dotSize: 14,
                                        showOfflineTime: true,
                                        avatar: Container(
                                          width: 52,
                                          height: 52,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            gradient: LinearGradient(
                                              begin: Alignment.topLeft,
                                              end: Alignment.bottomRight,
                                              colors: isDark
                                                  ? const [
                                                      Color(0xFF475569),
                                                      Color(0xFF1E293B),
                                                    ]
                                                  : const [
                                                      Color(0xFF64748B),
                                                      Color(0xFF334155),
                                                    ],
                                            ),
                                            border: Border.all(
                                              color: isDark
                                                  ? const Color(0xFF94A3B8)
                                                  : const Color(0xFFCBD5E1),
                                              width: 1.2,
                                            ),
                                          ),
                                          alignment: Alignment.center,
                                          child: Text(
                                            name.isNotEmpty
                                                ? name[0].toUpperCase()
                                                : 'U',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 21,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 13),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 16.5,
                                                color: titleColor,
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            _buildChatSubtitle(
                                              isOtherTyping: isOtherTyping,
                                              palette: palette,
                                              hasUnread: hasUnread,
                                              unreadCount: unreadCount,
                                              missedCount: missedCount,
                                              lastMsg: lastMsg,
                                              lastMessageType: lastMessageType,
                                              lastCallStatus: lastCallStatus,
                                              lastCallIsVideo: lastCallIsVideo,
                                              lastCallDurationSec:
                                                  lastCallDurationSec,
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.end,
                                        children: [
                                          Text(
                                            timeText,
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              color: hasMissed
                                                  ? Colors.redAccent
                                                  : greenTimeColor,
                                            ),
                                          ),
                                          const SizedBox(height: 5),
                                          if (hasMissed || hasUnread)
                                            Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                if (hasMissed)
                                                  Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 6,
                                                      vertical: 2,
                                                    ),
                                                    decoration: BoxDecoration(
                                                      color: Colors.redAccent,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              12),
                                                    ),
                                                    child: Row(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        const Icon(
                                                          Icons.call_missed,
                                                          color: Colors.white,
                                                          size: 11,
                                                        ),
                                                        const SizedBox(
                                                            width: 2),
                                                        Text(
                                                          '$missedCount',
                                                          style:
                                                              const TextStyle(
                                                            color: Colors.white,
                                                            fontSize: 11,
                                                            fontWeight:
                                                                FontWeight.bold,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                if (hasMissed &&
                                                    unreadCount > missedCount)
                                                  const SizedBox(width: 4),
                                                if (!hasMissed && hasUnread)
                                                  Container(
                                                    width: 23,
                                                    height: 23,
                                                    alignment: Alignment.center,
                                                    decoration: BoxDecoration(
                                                      color:
                                                          palette.primaryBlue,
                                                      shape: BoxShape.circle,
                                                      boxShadow: [
                                                        BoxShadow(
                                                          color: Colors.black
                                                              .withAlpha(65),
                                                          blurRadius: 6,
                                                        ),
                                                      ],
                                                    ),
                                                    child: Text(
                                                      '$unreadCount',
                                                      style: const TextStyle(
                                                        color: Colors.white,
                                                        fontSize: 11.5,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                      ),
                                                    ),
                                                  )
                                                else if (hasMissed &&
                                                    unreadCount > missedCount)
                                                  Container(
                                                    width: 22,
                                                    height: 22,
                                                    alignment: Alignment.center,
                                                    decoration: BoxDecoration(
                                                      color:
                                                          palette.primaryBlue,
                                                      shape: BoxShape.circle,
                                                    ),
                                                    child: Text(
                                                      '${unreadCount - missedCount}',
                                                      style: const TextStyle(
                                                        color: Colors.white,
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                            )
                                          else
                                            const SizedBox(height: 23),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
        floatingActionButton: Container(
          width: 62,
          height: 62,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: isDark
                  ? const [Color(0xE8475569), Color(0xE81E293B)]
                  : const [Color(0xF0475569), Color(0xF01E293B)],
            ),
            border: Border.all(
              color: isDark
                  ? const Color(0xFF94A3B8)
                  : const Color(0xFFCBD5E1),
              width: 1.4,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withAlpha(isDark ? 140 : 75),
                blurRadius: 16,
                spreadRadius: 1,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const SearchUsersScreen()),
                );
                _applyEdgeToEdgeOverlay();
              },
              child: const Icon(
                Icons.chat_rounded,
                color: Colors.white,
                size: 28,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AnimatedHeaderTitle extends StatefulWidget {
  final String text;
  final TextStyle? style;

  const _AnimatedHeaderTitle({
    required this.text,
    this.style,
  });

  @override
  State<_AnimatedHeaderTitle> createState() => _AnimatedHeaderTitleState();
}

class _AnimatedHeaderTitleState extends State<_AnimatedHeaderTitle>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3600),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chars = widget.text.split('');
    final baseStyle = widget.style ??
        const TextStyle(
          color: Colors.white,
          fontSize: 16.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.9,
        );

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        return FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: List.generate(chars.length, (index) {
              final ch = chars[index];
              if (ch == ' ') return const SizedBox(width: 5);

              final start = (index * 0.025).clamp(0.0, 0.40);
              final end = (start + 0.16).clamp(0.0, 0.65);

              double opacity = 0.0;
              double offsetY = -18.0;

              if (t < start) {
                opacity = 0.0;
                offsetY = -18.0;
              } else if (t <= end) {
                final progress = ((t - start) / (end - start)).clamp(0.0, 1.0);
                final curved = Curves.easeOutBack.transform(progress);
                opacity = progress.clamp(0.0, 1.0);
                offsetY = -18.0 * (1.0 - curved);
              } else if (t < 0.78) {
                opacity = 1.0;
                offsetY = 0.0;
              } else if (t < 0.88) {
                final fade = ((0.88 - t) / 0.10).clamp(0.0, 1.0);
                opacity = fade;
                offsetY = 0.0;
              } else {
                opacity = 0.0;
                offsetY = -18.0;
              }

              return Transform.translate(
                offset: Offset(0, offsetY),
                child: Opacity(
                  opacity: opacity,
                  child: Text(ch, style: baseStyle),
                ),
              );
            }),
          ),
        );
      },
    );
  }
}

class _InAppUpdateDialog extends StatefulWidget {
  final String latestName;
  final String apkUrl;
  final bool forceUpdate;
  final String notes;

  const _InAppUpdateDialog({
    required this.latestName,
    required this.apkUrl,
    required this.forceUpdate,
    required this.notes,
  });

  @override
  State<_InAppUpdateDialog> createState() => _InAppUpdateDialogState();
}

class _InAppUpdateDialogState extends State<_InAppUpdateDialog> {
  static const MethodChannel _nativeChannel =
      MethodChannel('com.universal.messenger/icon');

  bool _isDownloading = false;
  double _progress = 0.0;
  String _sizeText = '';
  String? _downloadedApkPath;
  String? _statusMessage;
  bool _hasError = false;

  String get _targetApkPath {
    for (final pkg in const [
      'com.universal.universal_messenger',
      'com.universal.messenger',
    ]) {
      try {
        final dir = Directory('/data/user/0/$pkg/files');
        if (!dir.existsSync()) dir.createSync(recursive: true);
        final probe = File('${dir.path}/.probe_apk');
        probe.writeAsStringSync('ok');
        probe.deleteSync();
        return '${dir.path}/universal_messenger_update.apk';
      } catch (_) {}
    }
    return '${Directory.systemTemp.path}/universal_messenger_update.apk';
  }

  Future<void> _downloadAndInstall() async {
    if (_isDownloading) return;

    if (_downloadedApkPath != null && File(_downloadedApkPath!).existsSync()) {
      await _triggerInstall(_downloadedApkPath!);
      return;
    }

    setState(() {
      _isDownloading = true;
      _hasError = false;
      _progress = 0.0;
      _sizeText = '';
      _statusMessage = 'আপডেট ফাইল ডাউনলোড হচ্ছে...';
    });

    try {
      final savePath = _targetApkPath;
      final file = File(savePath);
      if (await file.exists()) await file.delete();

      await Dio().download(
        widget.apkUrl,
        savePath,
        options: Options(followRedirects: true, maxRedirects: 8),
        onReceiveProgress: (received, total) {
          if (!mounted) return;
          final recMb = (received / (1024 * 1024)).toStringAsFixed(1);
          if (total > 0) {
            final totMb = (total / (1024 * 1024)).toStringAsFixed(1);
            setState(() {
              _progress = received / total;
              _sizeText = '$recMb MB / $totMb MB';
            });
          } else {
            setState(() {
              _sizeText = '$recMb MB';
            });
          }
        },
      );

      if (!mounted) return;
      setState(() {
        _isDownloading = false;
        _downloadedApkPath = savePath;
        _statusMessage = 'ডাউনলোড সম্পন্ন হয়েছে! ইনস্টল শুরু হচ্ছে...';
      });

      await _triggerInstall(savePath);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isDownloading = false;
        _hasError = true;
        _statusMessage =
            'সরাসরি ডাউনলোডে সমস্যা হয়েছে। নিচের বাটন থেকে আবার চেষ্টা করুন।';
      });
    }
  }

  Future<void> _triggerInstall(String path) async {
    try {
      final dynamic res =
          await _nativeChannel.invokeMethod('installApk', {'path': path});
      if (!mounted) return;
      if (res == 'PERMISSION_REQUIRED' || res == false) {
        setState(() {
          _statusMessage =
              'অনুগ্রহ করে সেটিংস থেকে "Allow from this source" চালু করে ফিরে আসুন, তারপর নিচের Install Now বাটনে চাপুন।';
        });
      } else {
        setState(() {
          _statusMessage = 'পপ-আপে "Update" বাটনে চাপ দিয়ে ইনস্টল সম্পন্ন করুন।';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _hasError = true;
        _statusMessage = 'ইনস্টলার চালু করা যায়নি: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.of(context);
    final dialogBg =
        palette.isDark ? const Color(0xF50F141D) : const Color(0xFAFFFFFF);
    final readyToInstall =
        _downloadedApkPath != null && File(_downloadedApkPath!).existsSync();

    return PopScope(
      canPop: !widget.forceUpdate && !_isDownloading,
      child: AlertDialog(
        backgroundColor: dialogBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: palette.cardBorder),
        ),
        title: Row(
          children: [
            Icon(Icons.system_update, color: palette.primaryBlue),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'নতুন আপডেট (${widget.latestName})',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: palette.primaryText,
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.notes,
              style: TextStyle(color: palette.secondaryText),
            ),
            if (_isDownloading || _statusMessage != null) ...[
              const SizedBox(height: 16),
              if (_isDownloading) ...[
                LinearProgressIndicator(
                  value: _progress > 0 ? _progress : null,
                  color: palette.primaryBlue,
                  minHeight: 7,
                  borderRadius: BorderRadius.circular(6),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      _progress > 0
                          ? '${(_progress * 100).toStringAsFixed(0)}%'
                          : 'ডাউনলোড হচ্ছে...',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: palette.primaryText,
                      ),
                    ),
                    Text(
                      _sizeText,
                      style: TextStyle(
                        fontSize: 12,
                        color: palette.secondaryText,
                      ),
                    ),
                  ],
                ),
              ],
              if (_statusMessage != null) ...[
                const SizedBox(height: 8),
                Text(
                  _statusMessage!,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: _hasError
                        ? Colors.red.shade700
                        : palette.primaryBlue,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ],
        ),
        actions: [
          if (!widget.forceUpdate && !_isDownloading)
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('পরে'),
            ),
          if (_hasError)
            TextButton(
              onPressed: () async {
                final uri = Uri.tryParse(widget.apkUrl);
                if (uri != null) {
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                }
              },
              child: const Text('ব্রাউজারে খুলুন'),
            ),
          if (!_isDownloading)
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: palette.primaryBlue,
                foregroundColor: Colors.white,
              ),
              icon: Icon(readyToInstall ? Icons.install_mobile : Icons.download),
              label: Text(readyToInstall
                  ? 'Install Now'
                  : (_hasError ? 'আবার চেষ্টা করুন' : 'Update Now')),
              onPressed: _downloadAndInstall,
            ),
        ],
      ),
    );
  }
}
