import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:agora_rtc_engine/agora_rtc_engine.dart';
import 'package:crypto/crypto.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:universal_messenger/screens/settings_screen.dart';
import 'package:universal_messenger/theme/app_theme.dart';

class InAppCallManager {
  static final ValueNotifier<bool> hasActiveCall = ValueNotifier<bool>(false);
  static final ValueNotifier<bool> isMinimized = ValueNotifier<bool>(false);
  static final ValueNotifier<String> peerName = ValueNotifier<String>('');
  static final ValueNotifier<String> statusText =
      ValueNotifier<String>('Ringing...');
  static final ValueNotifier<bool> isVideo = ValueNotifier<bool>(false);

  static String? activeCallId;
  static String? activeOtherUserId;
  static Widget? activeCallWidget;

  static void startCall({
    required String callId,
    required String otherUserName,
    String? otherUserId,
    required bool isVideoCall,
    required Widget callWidget,
  }) {
    activeCallId = callId;
    activeOtherUserId = otherUserId;
    peerName.value = otherUserName;
    statusText.value = 'Ringing...';
    isVideo.value = isVideoCall;
    activeCallWidget = callWidget;
    isMinimized.value = false;
    hasActiveCall.value = true;
  }

  static void updateStatus(String text, {bool? video}) {
    statusText.value = text;
    if (video != null) {
      isVideo.value = video;
    }
  }

  static void minimize() {
    if (hasActiveCall.value) {
      isMinimized.value = true;
    }
  }

  static void expand() {
    if (hasActiveCall.value) {
      isMinimized.value = false;
    }
  }

  static void endCall([String? callId]) {
    if (callId != null && activeCallId != null && callId != activeCallId) {
      return;
    }
    hasActiveCall.value = false;
    isMinimized.value = false;
    activeCallId = null;
    activeOtherUserId = null;
    activeCallWidget = null;
  }
}

class InAppCallOverlay extends StatelessWidget {
  final Widget child;
  const InAppCallOverlay({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: InAppCallManager.hasActiveCall,
      builder: (context, active, _) {
        return ValueListenableBuilder<bool>(
          valueListenable: InAppCallManager.isMinimized,
          builder: (context, minimized, __) {
            final showBanner = active && minimized;
            return Stack(
              fit: StackFit.expand,
              children: [
                Column(
                  children: [
                    if (showBanner)
                      Material(
                        color: const Color(0xFF16A34A),
                        child: InkWell(
                          onTap: InAppCallManager.expand,
                          child: Container(
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.centerLeft,
                                end: Alignment.centerRight,
                                colors: [
                                  Color(0xFF15803D),
                                  Color(0xFF22C55E),
                                ],
                              ),
                            ),
                            child: SafeArea(
                              bottom: false,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 8,
                                ),
                                child: Row(
                                  children: [
                                    ValueListenableBuilder<bool>(
                                      valueListenable: InAppCallManager.isVideo,
                                      builder: (_, video, __) => Icon(
                                        video
                                            ? Icons.videocam_rounded
                                            : Icons.call_rounded,
                                        color: Colors.white,
                                        size: 18,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    const Text(
                                      'RETURN TO CALL',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12,
                                        letterSpacing: 0.4,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: ValueListenableBuilder<String>(
                                        valueListenable:
                                            InAppCallManager.peerName,
                                        builder: (_, name, __) =>
                                            ValueListenableBuilder<String>(
                                          valueListenable:
                                              InAppCallManager.statusText,
                                          builder: (_, status, __) => Text(
                                            '• $name ($status)',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontWeight: FontWeight.w600,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    const Icon(
                                      Icons.open_in_full_rounded,
                                      color: Colors.white,
                                      size: 16,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    Expanded(
                      child: showBanner
                          ? MediaQuery.removePadding(
                              context: context,
                              removeTop: true,
                              child: child,
                            )
                          : child,
                    ),
                  ],
                ),
                if (active && InAppCallManager.activeCallWidget != null)
                  Positioned.fill(
                    child: Offstage(
                      offstage: minimized,
                      child: TickerMode(
                        enabled: true,
                        child: InAppCallManager.activeCallWidget!,
                      ),
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

class CallCleanupCoordinator {
  static const MethodChannel _nativeChannel =
      MethodChannel('com.universal.messenger/icon');
  static bool _handlerRegistered = false;
  static Future<void> Function()? _activeCallKillHandler;
  static Map<String, dynamic>? _activeCallMeta;

  static void ensureRegistered() {
    if (_handlerRegistered) return;
    _handlerRegistered = true;
    _nativeChannel.setMethodCallHandler((call) async {
      if (call.method == 'onAppSwipedFromRecents') {
        await handleForceKill(call.arguments);
      }
      return true;
    });
  }

  static void attachActiveCall(
    Future<void> Function() handler, {
    Map<String, dynamic>? meta,
  }) {
    ensureRegistered();
    _activeCallKillHandler = handler;
    if (meta != null) {
      _activeCallMeta = Map<String, dynamic>.from(meta);
    }
  }

  static void updateActiveCallMeta(Map<String, dynamic> updates) {
    _activeCallMeta = {...?_activeCallMeta, ...updates};
  }

  static void detachActiveCall(Future<void> Function() handler) {
    if (_activeCallKillHandler == handler) {
      _activeCallKillHandler = null;
      _activeCallMeta = null;
    }
  }

  static Future<void> releaseAllHardwareAndRoom() async {
    try {
      await _nativeChannel.invokeMethod('stopScreenShareService');
      await _nativeChannel.invokeMethod('setCallAudioMode', {'active': false});
    } catch (_) {}
  }

  static Future<void> handleForceKill(dynamic args) async {
    NotificationAndPresenceService.isInActiveCall = false;
    NotificationAndPresenceService.stopNativeCallRingtone();
    NotificationAndPresenceService.clearCallNotifications();
    InAppCallManager.endCall();

    await releaseAllHardwareAndRoom();

    if (_activeCallKillHandler != null) {
      try {
        await _activeCallKillHandler!();
      } catch (_) {}
      return;
    }

    if (args is Map) {
      final callId = (args['callId'] ?? '').toString();
      final callDocId = (args['callDocId'] ?? '').toString();
      await endStaleCallInFirestore(callId: callId, callDocId: callDocId);
    }
  }

  static Future<void> cleanupOnFreshAppLaunch() async {
    ensureRegistered();
    NotificationAndPresenceService.isInActiveCall = false;
    await releaseAllHardwareAndRoom();

    try {
      final dynamic killed =
          await _nativeChannel.invokeMethod('consumeKilledCallState');
      if (killed is Map) {
        final callId = (killed['callId'] ?? '').toString();
        final callDocId = (killed['callDocId'] ?? '').toString();
        await endStaleCallInFirestore(callId: callId, callDocId: callDocId);
      }
    } catch (_) {}
  }

  static Future<void> endStaleCallInFirestore({
    required String callId,
    required String callDocId,
  }) async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (callId.isEmpty && callDocId.isEmpty) return;

    final payload = {
      if (callId.isNotEmpty) 'callId': callId,
      'status': 'ended',
      if (uid.isNotEmpty) 'endedBy': uid,
      'endedAt': FieldValue.serverTimestamp(),
    };

    if (callId.isNotEmpty) {
      final meta = _activeCallMeta;
      await CallLogHelper.finalizeCall(
        callId: callId,
        isVideo: meta?['isVideo'] == true,
        wasConnected: meta?['wasConnected'] == true,
        localConnectedAt: meta?['connectedAt'] as DateTime?,
        fallbackChatId: meta?['chatId']?.toString(),
        fallbackCallerId: meta?['callerId']?.toString(),
        fallbackCallerName: meta?['callerName']?.toString(),
        fallbackCallerEmail: meta?['callerEmail']?.toString(),
        fallbackReceiverId: meta?['receiverId']?.toString() ?? callDocId,
        fallbackReceiverName: meta?['receiverName']?.toString(),
        fallbackReceiverEmail: meta?['receiverEmail']?.toString(),
        fallbackCallDocId: callDocId,
      ).catchError((_) {});

      await FirebaseFirestore.instance
          .collection('call_sessions')
          .doc(callId)
          .set(payload, SetOptions(merge: true))
          .catchError((_) {});
    }

    if (callDocId.isNotEmpty) {
      await FirebaseFirestore.instance
          .collection('calls')
          .doc(callDocId)
          .set(payload, SetOptions(merge: true))
          .catchError((_) {});
    }

    if (uid.isNotEmpty && uid != callDocId) {
      try {
        final ownRef = FirebaseFirestore.instance.collection('calls').doc(uid);
        final snap = await ownRef.get();
        if (snap.exists &&
            (callId.isEmpty || (snap.data()?['callId'] ?? '') == callId)) {
          await ownRef.set(payload, SetOptions(merge: true));
        }
      } catch (_) {}
    }
  }
}

class CallLogHelper {
  static final Set<String> _finalizingOrLoggedKeys = {};

  static String formatDuration(int totalSeconds) {
    if (totalSeconds <= 0) return '00:00';
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    final mm = minutes.toString().padLeft(2, '0');
    final ss = seconds.toString().padLeft(2, '0');
    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:$mm:$ss';
    }
    return '$mm:$ss';
  }

  static Future<void> startSession({
    required String callId,
    required String chatId,
    required String callerId,
    required String callerName,
    required String callerEmail,
    required String receiverId,
    required String receiverName,
    required String receiverEmail,
    required bool isVideo,
  }) async {
    try {
      await FirebaseFirestore.instance
          .collection('call_sessions')
          .doc(callId)
          .set({
        'callId': callId,
        'chatId': chatId,
        'callerId': callerId,
        'callerName': callerName,
        'callerEmail': callerEmail,
        'receiverId': receiverId,
        'receiverName': receiverName,
        'receiverEmail': receiverEmail,
        'isVideo': isVideo,
        'status': 'ringing',
        'logged': false,
        'videoUsers': {callerId: isVideo},
        'screenShareUsers': {},
        'startedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  static Future<void> markConnected(String callId) async {
    if (callId.isEmpty) return;
    try {
      await FirebaseFirestore.instance
          .collection('call_sessions')
          .doc(callId)
          .set({
        'callId': callId,
        'status': 'accepted',
        'connectedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  static String _inferChatIdFromCallId(String callId) {
    final parts = callId.split('_');
    if (parts.length >= 3) {
      return '${parts[0]}_${parts[1]}';
    }
    return '';
  }

  static Future<void> finalizeCall({
    required String callId,
    required bool isVideo,
    bool forceMissed = false,
    bool wasConnected = false,
    bool sendMissedPush = false,
    DateTime? localConnectedAt,
    String? fallbackChatId,
    String? fallbackCallerId,
    String? fallbackCallerName,
    String? fallbackCallerEmail,
    String? fallbackReceiverId,
    String? fallbackReceiverName,
    String? fallbackReceiverEmail,
    String? fallbackCallDocId,
  }) async {
    if (callId.isEmpty) return;

    final dedupeKey = '$callId:${wasConnected && !forceMissed ? 'done' : 'miss'}';
    if (_finalizingOrLoggedKeys.contains(dedupeKey)) return;
    _finalizingOrLoggedKeys.add(dedupeKey);

    Map<String, dynamic> remoteData = {};
    try {
      final sessionSnap = await FirebaseFirestore.instance
          .collection('call_sessions')
          .doc(callId)
          .get()
          .timeout(const Duration(seconds: 3));
      if (sessionSnap.exists && sessionSnap.data() != null) {
        remoteData = Map<String, dynamic>.from(sessionSnap.data()!);
      }
    } catch (_) {}

    if (remoteData.isEmpty) {
      final docIdsToCheck = <String>{
        if (fallbackCallDocId != null && fallbackCallDocId.isNotEmpty)
          fallbackCallDocId,
        if (fallbackReceiverId != null && fallbackReceiverId.isNotEmpty)
          fallbackReceiverId,
        if (FirebaseAuth.instance.currentUser?.uid != null)
          FirebaseAuth.instance.currentUser!.uid,
      };
      for (final dId in docIdsToCheck) {
        try {
          final snap = await FirebaseFirestore.instance
              .collection('calls')
              .doc(dId)
              .get()
              .timeout(const Duration(seconds: 2));
          final d = snap.data();
          if (snap.exists && d != null && (d['callId'] ?? '') == callId) {
            remoteData = Map<String, dynamic>.from(d);
            break;
          }
        } catch (_) {}
      }
    }

    String chatId = (fallbackChatId != null && fallbackChatId.isNotEmpty)
        ? fallbackChatId
        : (remoteData['chatId'] ?? '').toString();
    String callerId = (fallbackCallerId != null && fallbackCallerId.isNotEmpty)
        ? fallbackCallerId
        : (remoteData['callerId'] ?? '').toString();
    String callerName =
        (fallbackCallerName != null && fallbackCallerName.isNotEmpty)
            ? fallbackCallerName
            : (remoteData['callerName'] ?? 'User').toString();
    String callerEmail =
        (fallbackCallerEmail != null && fallbackCallerEmail.isNotEmpty)
            ? fallbackCallerEmail
            : (remoteData['callerEmail'] ?? '').toString();
    String receiverId =
        (fallbackReceiverId != null && fallbackReceiverId.isNotEmpty)
            ? fallbackReceiverId
            : (remoteData['receiverId'] ?? '').toString();
    String receiverName =
        (fallbackReceiverName != null && fallbackReceiverName.isNotEmpty)
            ? fallbackReceiverName
            : (remoteData['receiverName'] ?? 'User').toString();
    String receiverEmail =
        (fallbackReceiverEmail != null && fallbackReceiverEmail.isNotEmpty)
            ? fallbackReceiverEmail
            : (remoteData['receiverEmail'] ?? '').toString();

    if (chatId.isEmpty) {
      if (callerId.isNotEmpty && receiverId.isNotEmpty) {
        final ids = [callerId, receiverId]..sort();
        chatId = '${ids[0]}_${ids[1]}';
      } else {
        chatId = _inferChatIdFromCallId(callId);
      }
    }

    if (chatId.isEmpty) {
      _finalizingOrLoggedKeys.remove(dedupeKey);
      return;
    }

    final chatParts = chatId.split('_');
    if (chatParts.length == 2) {
      if (callerId.isEmpty && receiverId.isNotEmpty) {
        callerId = chatParts[0] == receiverId ? chatParts[1] : chatParts[0];
      } else if (receiverId.isEmpty && callerId.isNotEmpty) {
        receiverId = chatParts[0] == callerId ? chatParts[1] : chatParts[0];
      }
    }
    if (callerId.isEmpty || receiverId.isEmpty) {
      _finalizingOrLoggedKeys.remove(dedupeKey);
      return;
    }

    final videoFlag = isVideo || (remoteData['isVideo'] == true);
    final connectedTs = remoteData['connectedAt'] as Timestamp?;
    final DateTime? connectedTime = localConnectedAt ?? connectedTs?.toDate();
    final wasAccepted = !forceMissed &&
        (wasConnected ||
            connectedTime != null ||
            remoteData['status'] == 'accepted');

    int durationSec = 0;
    if (wasAccepted) {
      if (connectedTime != null) {
        final diff = DateTime.now().difference(connectedTime).inSeconds;
        durationSec = diff < 1 ? 1 : diff;
      } else {
        durationSec = 1;
      }
    }

    final isMissed = !wasAccepted;
    final callStatus = isMissed ? 'missed' : 'completed';
    final summaryText = isMissed
        ? (videoFlag ? 'Missed video call' : 'Missed voice call')
        : '${videoFlag ? 'Video call' : 'Voice call'} • ${formatDuration(durationSec)}';

    final chatRef = FirebaseFirestore.instance.collection('chats').doc(chatId);
    final msgRef = chatRef.collection('messages').doc('call_$callId');

    final msgData = <String, dynamic>{
      'senderId': callerId,
      'receiverId': receiverId,
      'text': summaryText,
      'type': 'call',
      'callId': callId,
      'isVideo': videoFlag,
      'callStatus': callStatus,
      'durationSec': durationSec,
      'isSeen': !isMissed,
      'isEdited': false,
      'timestamp': FieldValue.serverTimestamp(),
    };

    final baseChatUpdate = <String, dynamic>{
      'chatId': chatId,
      'participants': [callerId, receiverId],
      'lastMessage': summaryText,
      'lastMessageType': 'call',
      'lastCallStatus': callStatus,
      'lastCallIsVideo': videoFlag,
      'lastCallDurationSec': durationSec,
      'lastCallCallerId': callerId,
      'lastMessageTime': FieldValue.serverTimestamp(),
      'lastSenderId': callerId,
      'users': {
        callerId: {'name': callerName, 'email': callerEmail},
        receiverId: {'name': receiverName, 'email': receiverEmail},
      },
    };

    final missedChatUpdate = <String, dynamic>{
      ...baseChatUpdate,
      if (isMissed) 'unreadCount': {receiverId: FieldValue.increment(1)},
      if (isMissed) 'missedCallCount': {receiverId: FieldValue.increment(1)},
    };

    bool createdFresh = false;
    try {
      await FirebaseFirestore.instance.runTransaction((tx) async {
        final existing = await tx.get(msgRef);
        if (existing.exists) {
          final exData = existing.data() ?? <String, dynamic>{};
          final exStatus = (exData['callStatus'] ?? '').toString();
          final exDur = (exData['durationSec'] as num?)?.toInt() ?? 0;
          if ((exStatus == 'missed' && !isMissed) ||
              (!isMissed && durationSec > exDur)) {
            tx.set(msgRef, msgData, SetOptions(merge: true));
            tx.set(chatRef, baseChatUpdate, SetOptions(merge: true));
          }
          return;
        }
        tx.set(msgRef, msgData);
        tx.set(chatRef, missedChatUpdate, SetOptions(merge: true));
        createdFresh = true;
      });
    } catch (_) {
      try {
        await msgRef.set(msgData, SetOptions(merge: true));
        await chatRef.set(missedChatUpdate, SetOptions(merge: true));
        createdFresh = true;
      } catch (_) {}
    }

    FirebaseFirestore.instance
        .collection('call_sessions')
        .doc(callId)
        .set({
      'callId': callId,
      'status': isMissed ? (forceMissed ? 'declined' : 'ended') : 'ended',
      'callStatus': callStatus,
      'durationSec': durationSec,
      'logged': true,
      'endedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true)).catchError((_) {});

    if (isMissed && createdFresh && sendMissedPush) {
      FcmPushService.sendPushToUser(
        receiverId: receiverId,
        title: videoFlag ? 'Missed video call' : 'Missed voice call',
        body: '$callerName tried to call you',
        isCall: false,
        chatId: chatId,
      ).catchError((_) {});
    }
  }
}

class IncomingCallScreen extends StatefulWidget {
  final String callID;
  final bool isVideoCall;
  final String callerId;
  final String callerName;
  final String callerEmail;
  final String chatId;
  final String callDocId;

  const IncomingCallScreen({
    super.key,
    required this.callID,
    required this.isVideoCall,
    required this.callerId,
    required this.callerName,
    required this.callerEmail,
    required this.chatId,
    required this.callDocId,
  });

  @override
  State<IncomingCallScreen> createState() => _IncomingCallScreenState();
}

class _IncomingCallScreenState extends State<IncomingCallScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;
  StreamSubscription<DocumentSnapshot>? _callSub;
  StreamSubscription<DocumentSnapshot>? _sessionSub;
  bool _handled = false;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
    _listenForCancel();
  }

  void _listenForCancel() {
    _callSub = FirebaseFirestore.instance
        .collection('calls')
        .doc(widget.callDocId)
        .snapshots()
        .listen((snap) {
      if (_handled || !mounted) return;
      final data = snap.data();
      if (!snap.exists || data == null) {
        _closeBecauseEnded();
        return;
      }
      final docCallId = (data['callId'] ?? '').toString();
      final status = (data['status'] ?? '').toString();
      if (docCallId != widget.callID || status != 'ringing') {
        _closeBecauseEnded();
      }
    });

    _sessionSub = FirebaseFirestore.instance
        .collection('call_sessions')
        .doc(widget.callID)
        .snapshots()
        .listen((snap) {
      if (_handled || !mounted || !snap.exists) return;
      final status = (snap.data()?['status'] ?? '').toString();
      if (status == 'ended' ||
          status == 'declined' ||
          status == 'rejected' ||
          status == 'cancelled') {
        _closeBecauseEnded();
      }
    });
  }

  void _closeBecauseEnded() {
    if (_handled) return;
    _handled = true;
    NotificationAndPresenceService.stopNativeCallRingtone();
    NotificationAndPresenceService.clearCallNotifications();
    if (mounted && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _acceptCall() async {
    if (_handled) return;
    _handled = true;
    HapticFeedback.mediumImpact();
    NotificationAndPresenceService.stopNativeCallRingtone();
    await NotificationAndPresenceService.clearCallNotifications();

    await FirebaseFirestore.instance
        .collection('calls')
        .doc(widget.callDocId)
        .set({
      'callId': widget.callID,
      'status': 'accepted',
    }, SetOptions(merge: true));

    await CallLogHelper.markConnected(widget.callID);

    InAppCallManager.startCall(
      callId: widget.callID,
      otherUserName: widget.callerName,
      otherUserId: widget.callerId.isNotEmpty ? widget.callerId : null,
      isVideoCall: widget.isVideoCall,
      callWidget: CallScreen(
        key: ValueKey('call_${widget.callID}'),
        callID: widget.callID,
        isVideoCall: widget.isVideoCall,
        callDocId: widget.callDocId,
        chatId: widget.chatId.isNotEmpty ? widget.chatId : null,
        otherUserId: widget.callerId.isNotEmpty ? widget.callerId : null,
        otherUserName: widget.callerName,
        otherUserEmail: widget.callerEmail,
        isCaller: false,
        isOverlayHosted: true,
      ),
    );

    if (!mounted) return;
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _declineCall() async {
    if (_handled) return;
    _handled = true;
    HapticFeedback.mediumImpact();
    NotificationAndPresenceService.stopNativeCallRingtone();
    NotificationAndPresenceService.clearCallNotifications();

    if (mounted && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }

    final currentUser = FirebaseAuth.instance.currentUser;
    FirebaseFirestore.instance
        .collection('calls')
        .doc(widget.callDocId)
        .set({
      'callId': widget.callID,
      'status': 'declined',
    }, SetOptions(merge: true)).catchError((_) {});

    CallLogHelper.finalizeCall(
      callId: widget.callID,
      isVideo: widget.isVideoCall,
      forceMissed: true,
      wasConnected: false,
      sendMissedPush: false,
      fallbackChatId: widget.chatId,
      fallbackCallerId: widget.callerId,
      fallbackCallerName: widget.callerName,
      fallbackCallerEmail: widget.callerEmail,
      fallbackReceiverId: currentUser?.uid ?? widget.callDocId,
      fallbackReceiverName:
          currentUser?.displayName ?? currentUser?.email ?? 'User',
      fallbackReceiverEmail: currentUser?.email ?? '',
      fallbackCallDocId: widget.callDocId,
    ).catchError((_) {});
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    _callSub?.cancel();
    _sessionSub?.cancel();
    super.dispose();
  }

  Widget _buildCallerAvatar(AppPalette palette) {
    final initial = widget.callerName.isNotEmpty
        ? widget.callerName[0].toUpperCase()
        : 'U';

    Widget fallbackAvatar() {
      return Container(
        width: 124,
        height: 124,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: palette.isDark
                ? const [Color(0xFF1E90FF), Color(0xFF0039A6)]
                : [const Color(0xFF2B7FFF), palette.primaryBlue],
          ),
          border: Border.all(
            color: palette.isDark
                ? const Color(0xFF66B8FF)
                : const Color(0xFFB6D3FA),
            width: 2.5,
          ),
          boxShadow: [
            BoxShadow(
              color: palette.primaryBlue.withAlpha(palette.isDark ? 95 : 55),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        alignment: Alignment.center,
        child: Text(
          initial,
          style: const TextStyle(
            fontSize: 48,
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
      );
    }

    if (widget.callerId.isEmpty) {
      return fallbackAvatar();
    }

    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance
          .collection('users')
          .doc(widget.callerId)
          .snapshots(),
      builder: (context, snap) {
        final data = snap.data?.data() as Map<String, dynamic>?;
        final photoUrl =
            (data?['photoUrl'] ?? data?['profilePic'] ?? '').toString().trim();

        ImageProvider? img;
        if (photoUrl.startsWith('http')) {
          img = NetworkImage(photoUrl);
        } else if (photoUrl.startsWith('data:image')) {
          try {
            img = MemoryImage(base64Decode(photoUrl.split(',').last));
          } catch (_) {}
        }

        if (img == null) return fallbackAvatar();

        return Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: palette.primaryBlue.withAlpha(140),
              width: 2.5,
            ),
            boxShadow: [
              BoxShadow(
                color: palette.primaryBlue.withAlpha(palette.isDark ? 90 : 50),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: CircleAvatar(
            radius: 60,
            backgroundColor: palette.cardBackground,
            backgroundImage: img,
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.of(context);
    final isDark = palette.isDark;
    final doodleColor = isDark
        ? Colors.white.withOpacity(0.035)
        : palette.primaryBlue.withOpacity(0.06);

    return PopScope(
      canPop: false,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: AppTheme.overlayStyle(isDark),
        child: Scaffold(
          backgroundColor: palette.background,
          body: Stack(
            children: [
              Positioned.fill(
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        palette.background,
                        palette.backgroundSecondary,
                      ],
                    ),
                  ),
                ),
              ),
              SizedBox.expand(
                child: CustomPaint(
                  painter: _WhatsAppDoodlePainter(color: doodleColor),
                ),
              ),
              SafeArea(
                child: Column(
                  children: [
                    const SizedBox(height: 22),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          widget.isVideoCall
                              ? Icons.videocam_rounded
                              : Icons.call_rounded,
                          color: isDark ? Colors.white70 : palette.primaryBlue,
                          size: 18,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          widget.isVideoCall
                              ? 'Universal Messenger Video Call'
                              : 'Universal Messenger Voice Call',
                          style: TextStyle(
                            color: palette.secondaryText,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ],
                    ),
                    const Spacer(flex: 2),
                    AnimatedBuilder(
                      animation: _pulseCtrl,
                      builder: (_, child) {
                        final scale = 1.0 + (_pulseCtrl.value * 0.14);
                        final alpha = 0.28 - (_pulseCtrl.value * 0.2);
                        return Stack(
                          alignment: Alignment.center,
                          children: [
                            Transform.scale(
                              scale: scale,
                              child: Container(
                                width: 152,
                                height: 152,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: (isDark
                                          ? const Color(0xFF25D366)
                                          : palette.primaryBlue)
                                      .withOpacity(alpha),
                                ),
                              ),
                            ),
                            child!,
                          ],
                        );
                      },
                      child: _buildCallerAvatar(palette),
                    ),
                    const SizedBox(height: 24),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Text(
                        widget.callerName,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.primaryText,
                          fontSize: 28,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      widget.isVideoCall
                          ? 'Incoming video call...'
                          : 'Incoming voice call...',
                      style: TextStyle(
                        color: palette.secondaryText,
                        fontSize: 16,
                      ),
                    ),
                    const Spacer(flex: 3),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 42),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              GestureDetector(
                                onTap: _declineCall,
                                child: Container(
                                  width: 72,
                                  height: 72,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFFE51C44),
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black26,
                                        blurRadius: 12,
                                        offset: Offset(0, 4),
                                      ),
                                    ],
                                  ),
                                  child: const Icon(
                                    Icons.call_end_rounded,
                                    color: Colors.white,
                                    size: 34,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                'Decline',
                                style: TextStyle(
                                  color: palette.primaryText,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              GestureDetector(
                                onTap: _acceptCall,
                                child: Container(
                                  width: 72,
                                  height: 72,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFF25D366),
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black26,
                                        blurRadius: 12,
                                        offset: Offset(0, 4),
                                      ),
                                    ],
                                  ),
                                  child: Icon(
                                    widget.isVideoCall
                                        ? Icons.videocam_rounded
                                        : Icons.call_rounded,
                                    color: Colors.white,
                                    size: 34,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                'Accept',
                                style: TextStyle(
                                  color: palette.primaryText,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 44),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class CallScreen extends StatefulWidget {
  final String callID;
  final bool isVideoCall;
  final String? receiverIdForCleanup;
  final String? callDocId;
  final String? chatId;
  final String? otherUserId;
  final String? otherUserName;
  final String? otherUserEmail;
  final bool isCaller;
  final bool isOverlayHosted;

  const CallScreen({
    super.key,
    required this.callID,
    required this.isVideoCall,
    this.receiverIdForCleanup,
    this.callDocId,
    this.chatId,
    this.otherUserId,
    this.otherUserName,
    this.otherUserEmail,
    this.isCaller = true,
    this.isOverlayHosted = false,
  });

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> with WidgetsBindingObserver {
  static const MethodChannel _nativeChannel =
      MethodChannel('com.universal.messenger/icon');

  static const String _agoraAppId = 'fd64401e3f0a4f1da4ced0f27476787a';
  static const String _agoraAppCertificate = '190324e146bc4b61843826ea9817f687';

  static Future<void>? _pendingRelease;

  late final User _currentUser;
  late final _sessionRef =
      FirebaseFirestore.instance.collection('call_sessions').doc(widget.callID);

  final ValueNotifier<int> _elapsedSecondsNotifier = ValueNotifier<int>(0);

  RtcEngine? _engine;
  int? _remoteUid;
  bool _engineReady = false;
  bool _agoraJoined = false;
  bool _hasRemoteVideoTrack = false;
  bool _permissionBlocked = false;
  bool _transferredToOverlay = false;

  StreamSubscription<DocumentSnapshot>? _callDocSub;
  StreamSubscription<DocumentSnapshot>? _sessionDocSub;
  Stream<DocumentSnapshot>? _otherUserStream;
  Timer? _durationTimer;
  Timer? _ringTimeoutTimer;

  bool _allowPop = false;
  bool _cleanedUp = false;
  bool _remoteEnded = false;
  bool _isHangingUp = false;
  bool _callDocExisted = false;
  bool _isConnected = false;
  DateTime? _connectedAt;

  bool _areControlsVisible = true;
  late bool _isSpeakerOn;
  late bool _isCameraOn;
  bool _isFrontCamera = true;
  bool _isMuted = false;
  bool _isScreenSharing = false;
  bool _isRemoteCameraOn = false;
  bool _isRemoteScreenSharing = false;
  bool _swapViews = false;
  String? _agoraError;

  // ছোট প্রিভিউ স্ক্রিন যেকোনো জায়গায় ড্র্যাগ ও আটকানোর জন্য
  double? _pipLeft;
  double? _pipTop;

  String? get _effectiveCallDocId =>
      widget.callDocId ?? widget.receiverIdForCleanup;

  String get _agoraChannelId {
    final clean = widget.callID.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
    if (clean.length <= 60) return clean;
    return '${clean.substring(0, 30)}${clean.substring(clean.length - 30)}';
  }

  bool get _hasRemoteVideo =>
      _remoteUid != null &&
      (_isRemoteCameraOn || _isRemoteScreenSharing || _hasRemoteVideoTrack);

  bool get _showVoiceAvatarOverlay =>
      !widget.isVideoCall && !_isCameraOn && !_hasRemoteVideo;

  bool get _controlsShown => _showVoiceAvatarOverlay || _areControlsVisible;

  bool _isEndedStatus(String status) {
    return status == 'ended' ||
        status == 'declined' ||
        status == 'rejected' ||
        status == 'cancelled';
  }

  Map<String, dynamic> _buildCallMeta() {
    final myUid = _currentUser.uid;
    final myName = _currentUser.displayName ?? _currentUser.email ?? 'User';
    final myEmail = _currentUser.email ?? '';
    return {
      'callId': widget.callID,
      'chatId': widget.chatId ?? '',
      'isVideo': widget.isVideoCall || _isCameraOn || _isRemoteCameraOn,
      'wasConnected': _isConnected,
      'connectedAt': _connectedAt,
      'callerId': widget.isCaller ? myUid : (widget.otherUserId ?? ''),
      'callerName':
          widget.isCaller ? myName : (widget.otherUserName ?? 'User'),
      'callerEmail':
          widget.isCaller ? myEmail : (widget.otherUserEmail ?? ''),
      'receiverId': widget.isCaller
          ? (widget.otherUserId ?? widget.receiverIdForCleanup ?? '')
          : myUid,
      'receiverName':
          widget.isCaller ? (widget.otherUserName ?? 'User') : myName,
      'receiverEmail':
          widget.isCaller ? (widget.otherUserEmail ?? '') : myEmail,
    };
  }

  @override
  void initState() {
    super.initState();
    _currentUser = FirebaseAuth.instance.currentUser!;
    _isSpeakerOn = widget.isVideoCall;
    _isCameraOn = widget.isVideoCall;

    if (!widget.isOverlayHosted) {
      _transferredToOverlay = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        InAppCallManager.startCall(
          callId: widget.callID,
          otherUserName: widget.otherUserName ?? 'User',
          otherUserId: widget.otherUserId,
          isVideoCall: widget.isVideoCall,
          callWidget: CallScreen(
            key: ValueKey('call_${widget.callID}'),
            callID: widget.callID,
            isVideoCall: widget.isVideoCall,
            receiverIdForCleanup: widget.receiverIdForCleanup,
            callDocId: widget.callDocId,
            chatId: widget.chatId,
            otherUserId: widget.otherUserId,
            otherUserName: widget.otherUserName,
            otherUserEmail: widget.otherUserEmail,
            isCaller: widget.isCaller,
            isOverlayHosted: true,
          ),
        );
        if (mounted && Navigator.of(context).canPop()) {
          _allowPop = true;
          Navigator.of(context).pop();
        }
      });
      return;
    }

    if (widget.otherUserId != null && widget.otherUserId!.isNotEmpty) {
      _otherUserStream = FirebaseFirestore.instance
          .collection('users')
          .doc(widget.otherUserId)
          .snapshots();
    }

    WidgetsBinding.instance.addObserver(this);
    CallCleanupCoordinator.attachActiveCall(
      _handleAppKilledDuringCall,
      meta: _buildCallMeta(),
    );

    NotificationAndPresenceService.isInActiveCall = true;
    NotificationAndPresenceService.stopNativeCallRingtone();
    NotificationAndPresenceService.showOngoingCallNotification(
      isVideo: widget.isVideoCall,
      otherName: widget.otherUserName ?? 'Call',
      isScreenSharing: false,
    );

    if (!widget.isCaller) {
      _markLocallyConnected(notifyUi: false);
      CallLogHelper.markConnected(widget.callID);
    } else {
      _ringTimeoutTimer = Timer(const Duration(seconds: 45), () {
        if (mounted && !_isConnected && !_cleanedUp && !_remoteEnded) {
          _hangUpNow();
        }
      });
    }

    _setNativeCallState(true);
    _stopNativeRingtone();
    _listenForRemoteHangUp();
    _initAgora();
  }

  Future<bool> _requestCallPermissions() async {
    final statuses = await [
      Permission.microphone,
      Permission.camera,
    ].request();

    final micGranted = statuses[Permission.microphone]?.isGranted ?? false;
    final camGranted = statuses[Permission.camera]?.isGranted ?? false;

    if (!micGranted || (_isCameraOn && !camGranted)) {
      final blocked =
          (statuses[Permission.microphone]?.isPermanentlyDenied ?? false) ||
              (statuses[Permission.camera]?.isPermanentlyDenied ?? false);
      _permissionBlocked = blocked;
      if (mounted) {
        setState(() {
          _agoraError = blocked
              ? 'Camera/Mic blocked! Tap here to allow in Settings'
              : 'Camera & Microphone permission denied';
        });
      }
      return false;
    }
    _permissionBlocked = false;
    return true;
  }

  Future<void> _restoreCallAudioRouting() async {
    if (_cleanedUp || _isHangingUp) return;
    try {
      await _engine?.enableAudio();
      await _engine?.enableLocalAudio(true);
      await _engine?.muteLocalAudioStream(_isMuted);
      await _engine?.setEnableSpeakerphone(_isSpeakerOn);
    } catch (_) {}
    try {
      await _nativeChannel.invokeMethod('setCallAudioMode', {'active': true});
      await _nativeChannel
          .invokeMethod('setSpeakerphone', {'enabled': _isSpeakerOn});
    } catch (_) {}
  }

  Future<void> _initAgora() async {
    String step = 'permission';
    try {
      final hasPerms = await _requestCallPermissions();
      if (!hasPerms || _cleanedUp || _isHangingUp) return;

      if (_pendingRelease != null) {
        try {
          await _pendingRelease;
        } catch (_) {}
      }

      if (_cleanedUp || _isHangingUp) return;

      step = 'init';
      final engine = createAgoraRtcEngine();
      await engine.initialize(const RtcEngineContext(
        appId: _agoraAppId,
        channelProfile: ChannelProfileType.channelProfileCommunication,
        audioScenario: AudioScenarioType.audioScenarioGameStreaming,
      ));

      if (_cleanedUp || _isHangingUp) {
        await engine.release();
        return;
      }

      _engine = engine;

      engine.registerEventHandler(
        RtcEngineEventHandler(
          onJoinChannelSuccess: (RtcConnection connection, int elapsed) async {
            if (_cleanedUp || _isHangingUp) return;
            _agoraJoined = true;
            await _restoreCallAudioRouting();
            if (mounted) {
              setState(() => _agoraError = null);
            }
          },
          onError: (ErrorCodeType err, String msg) {
            if (_cleanedUp || _isHangingUp) return;
            if (mounted) {
              setState(() => _agoraError = 'Agora Error: ${err.name} ($msg)');
            }
          },
          onRequestToken: (RtcConnection connection) {
            if (_cleanedUp || _isHangingUp) return;
            if (mounted) {
              setState(() => _agoraError = 'Token Rejected / Expired');
            }
          },
          onConnectionStateChanged: (
            RtcConnection connection,
            ConnectionStateType state,
            ConnectionChangedReasonType reason,
          ) {
            if (_cleanedUp || _isHangingUp) return;
            if (state == ConnectionStateType.connectionStateFailed ||
                state == ConnectionStateType.connectionStateDisconnected) {
              if (mounted) {
                setState(() => _agoraError = 'Conn ${state.name}: ${reason.name}');
              }
            } else if (state == ConnectionStateType.connectionStateConnected) {
              if (mounted && _agoraError != null) {
                setState(() => _agoraError = null);
              }
            }
          },
          onUserJoined: (RtcConnection connection, int remoteUid, int elapsed) {
            if (_cleanedUp || _isHangingUp) return;
            _remoteUid = remoteUid;
            _markLocallyConnected();
            if (mounted) setState(() {});
          },
          onUserOffline: (RtcConnection connection, int remoteUid,
              UserOfflineReasonType reason) {
            if (_cleanedUp || _isHangingUp) return;
            if (_remoteUid == remoteUid) {
              _remoteUid = null;
              _hasRemoteVideoTrack = false;
              if (mounted) setState(() {});
            }
          },
          onUserMuteVideo: (RtcConnection connection, int remoteUid, bool muted) {
            if (_cleanedUp || _isHangingUp) return;
            _remoteUid = remoteUid;
            _hasRemoteVideoTrack = !muted;
            if (mounted) setState(() {});
          },
          onRemoteVideoStateChanged: (
            RtcConnection connection,
            int remoteUid,
            RemoteVideoState state,
            RemoteVideoStateReason reason,
            int elapsed,
          ) {
            if (_cleanedUp || _isHangingUp) return;
            _remoteUid = remoteUid;
            if (state == RemoteVideoState.remoteVideoStateStarting ||
                state == RemoteVideoState.remoteVideoStateDecoding) {
              _hasRemoteVideoTrack = true;
            } else if (state == RemoteVideoState.remoteVideoStateStopped) {
              _hasRemoteVideoTrack = false;
            }
            if (mounted) setState(() {});
          },
        ),
      );

      step = 'video';
      await engine.enableVideo();
      await engine.setVideoEncoderConfiguration(
        const VideoEncoderConfiguration(
          dimensions: VideoDimensions(width: 640, height: 480),
          frameRate: 24,
          bitrate: 0,
          mirrorMode: VideoMirrorModeType.videoMirrorModeDisabled,
        ),
      );

      if (_isCameraOn) {
        await engine.enableLocalVideo(true);
        await engine.muteLocalVideoStream(false);
        await engine.startPreview();
      } else {
        await engine.enableLocalVideo(false);
        await engine.muteLocalVideoStream(true);
      }

      _engineReady = true;
      if (mounted) setState(() {});

      step = 'audio';
      await engine.enableAudio();
      await engine.enableLocalAudio(true);
      await engine.setClientRole(role: ClientRoleType.clientRoleBroadcaster);
      try {
        await engine.setDefaultAudioRouteToSpeakerphone(_isSpeakerOn);
      } catch (_) {}

      step = 'join';
      final token = _AgoraTokenBuilder.buildRtcToken(
        appId: _agoraAppId,
        appCertificate: _agoraAppCertificate,
        channelName: _agoraChannelId,
        uid: 0,
      );

      await engine.joinChannel(
        token: token,
        channelId: _agoraChannelId,
        uid: 0,
        options: ChannelMediaOptions(
          clientRoleType: ClientRoleType.clientRoleBroadcaster,
          channelProfile: ChannelProfileType.channelProfileCommunication,
          publishCameraTrack: _isCameraOn,
          publishMicrophoneTrack: !_isMuted,
          publishScreenCaptureVideo: false,
          publishScreenCaptureAudio: false,
          autoSubscribeAudio: true,
          autoSubscribeVideo: true,
        ),
      );

      _syncLocalMediaFlags();
    } catch (e) {
      if (mounted) {
        setState(() => _agoraError = 'Init[$step] Error: $e');
      }
    }
  }

  void _markLocallyConnected({DateTime? serverTime, bool notifyUi = true}) {
    if (_isConnected) return;
    _ringTimeoutTimer?.cancel();
    _ringTimeoutTimer = null;
    _isConnected = true;
    _connectedAt ??= serverTime ?? DateTime.now();
    CallCleanupCoordinator.updateActiveCallMeta({
      'wasConnected': true,
      'connectedAt': _connectedAt,
    });
    _durationTimer?.cancel();
    final initialSecs =
        DateTime.now().difference(_connectedAt!).inSeconds.clamp(0, 86400);
    _elapsedSecondsNotifier.value = initialSecs;
    InAppCallManager.updateStatus(CallLogHelper.formatDuration(initialSecs));

    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _cleanedUp) return;
      final start = _connectedAt ?? DateTime.now();
      final secs = DateTime.now().difference(start).inSeconds.clamp(0, 86400);
      _elapsedSecondsNotifier.value = secs;
      InAppCallManager.updateStatus(CallLogHelper.formatDuration(secs));
    });
    if (notifyUi && mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (mounted && !_isHangingUp) {
        setState(() => _areControlsVisible = true);
        if (_permissionBlocked && _engine == null) {
          _initAgora();
        } else if (_isScreenSharing) {
          _restoreCallAudioRouting();
        }
      }
    } else if (state == AppLifecycleState.detached) {
      _handleAppKilledDuringCall();
    }
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    if (mounted && !_isHangingUp && !_areControlsVisible) {
      setState(() => _areControlsVisible = true);
    }
  }

  Future<void> _handleAppKilledDuringCall() async {
    await _disposeAgoraEngine();
    await _cleanupCallStatus();
  }

  Future<void> _disposeAgoraEngine() async {
    final engine = _engine;
    _engine = null;
    _engineReady = false;
    _agoraJoined = false;
    if (engine == null) return;

    final completer = Completer<void>();
    _pendingRelease = completer.future;

    try {
      if (_isScreenSharing) {
        try {
          await engine.stopScreenCapture();
        } catch (_) {}
      }
      try {
        await engine.stopPreview();
      } catch (_) {}
      try {
        await engine.leaveChannel();
      } catch (_) {}
      try {
        await engine.release();
      } catch (_) {}
      try {
        await _nativeChannel.invokeMethod('setCallAudioMode', {'active': false});
      } catch (_) {}
    } finally {
      if (!completer.isCompleted) completer.complete();
      if (_pendingRelease == completer.future) _pendingRelease = null;
    }
  }

  @override
  void dispose() {
    _ringTimeoutTimer?.cancel();
    _durationTimer?.cancel();
    _elapsedSecondsNotifier.dispose();
    if (_transferredToOverlay) {
      super.dispose();
      return;
    }
    WidgetsBinding.instance.removeObserver(this);
    CallCleanupCoordinator.detachActiveCall(_handleAppKilledDuringCall);
    _callDocSub?.cancel();
    _sessionDocSub?.cancel();
    _disposeAgoraEngine();
    _cleanupCallStatus();
    super.dispose();
  }

  Future<void> _syncLocalMediaFlags() async {
    if (_cleanedUp || _isHangingUp) return;
    try {
      await _sessionRef.set({
        'videoUsers': {_currentUser.uid: _isCameraOn},
        'screenShareUsers': {_currentUser.uid: _isScreenSharing},
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  Future<void> _toggleSpeaker() async {
    HapticFeedback.selectionClick();
    final next = !_isSpeakerOn;
    setState(() => _isSpeakerOn = next);
    try {
      await _engine?.setEnableSpeakerphone(next);
      await _nativeChannel.invokeMethod('setSpeakerphone', {'enabled': next});
    } catch (_) {}
  }

  Future<void> _toggleCamera() async {
    HapticFeedback.selectionClick();
    final next = !_isCameraOn;
    if (next) {
      final camStatus = await Permission.camera.request();
      if (!camStatus.isGranted) {
        if (mounted) {
          setState(() {
            _permissionBlocked = camStatus.isPermanentlyDenied;
            _agoraError = 'Camera permission denied';
          });
        }
        return;
      }
    }
    if (next && _isScreenSharing) {
      await _stopScreenSharingImmediately();
    }
    setState(() {
      _isCameraOn = next;
      if (!next && _showVoiceAvatarOverlay) _areControlsVisible = true;
    });
    InAppCallManager.isVideo.value =
        widget.isVideoCall || next || _isRemoteCameraOn;
    if (next) {
      CallCleanupCoordinator.updateActiveCallMeta({'isVideo': true});
    }
    try {
      await _engine?.enableLocalVideo(next);
      await _engine?.muteLocalVideoStream(!next);
      if (next) {
        await _engine?.startPreview();
      } else {
        await _engine?.stopPreview();
      }
      await _engine?.updateChannelMediaOptions(
        ChannelMediaOptions(
          publishCameraTrack: next,
          publishMicrophoneTrack: !_isMuted,
          publishScreenCaptureVideo: false,
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _agoraError = 'Camera Err: $e');
      }
    }
    _syncLocalMediaFlags();
  }

  Future<void> _toggleMute() async {
    HapticFeedback.selectionClick();
    final nextMuted = !_isMuted;
    setState(() => _isMuted = nextMuted);
    try {
      await _engine?.muteLocalAudioStream(nextMuted);
      await _engine?.updateChannelMediaOptions(
        ChannelMediaOptions(
          publishMicrophoneTrack: !nextMuted,
        ),
      );
    } catch (_) {}
  }

  Future<void> _flipCamera() async {
    if (!_isCameraOn) return;
    HapticFeedback.selectionClick();
    try {
      await _engine?.switchCamera();
      if (mounted) {
        setState(() => _isFrontCamera = !_isFrontCamera);
      } else {
        _isFrontCamera = !_isFrontCamera;
      }
      await _engine?.setLocalRenderMode(
        renderMode: RenderModeType.renderModeHidden,
        mirrorMode: _isFrontCamera
            ? VideoMirrorModeType.videoMirrorModeEnabled
            : VideoMirrorModeType.videoMirrorModeDisabled,
      );
    } catch (_) {}
  }

  Future<void> _setNativeCallState(bool active) async {
    try {
      await _nativeChannel.invokeMethod('setCallActive', {
        'active': active,
        'callId': widget.callID,
        'callDocId': _effectiveCallDocId ?? '',
      });
    } catch (_) {}
  }

  Future<void> _stopNativeRingtone() async {
    try {
      await _nativeChannel.invokeMethod('stopRingtone');
    } catch (_) {}
  }

  Future<void> _moveToBackgroundForScreenShare() async {
    try {
      await _nativeChannel.invokeMethod('moveToBackground');
    } catch (_) {}
  }

  void _minimizeInApp() {
    HapticFeedback.selectionClick();
    InAppCallManager.minimize();
  }

  Future<void> _stopScreenSharingImmediately() async {
    if (!_isScreenSharing) return;
    try {
      await _engine?.stopScreenCapture();
      await Future.delayed(const Duration(milliseconds: 200));
      await _engine?.updateChannelMediaOptions(
        ChannelMediaOptions(
          clientRoleType: ClientRoleType.clientRoleBroadcaster,
          publishCameraTrack: _isCameraOn,
          publishMicrophoneTrack: !_isMuted,
          publishScreenCaptureVideo: false,
          publishScreenCaptureAudio: false,
        ),
      );
      if (_isCameraOn) {
        await _engine?.enableLocalVideo(true);
        await _engine?.startPreview();
      }
    } catch (_) {}

    try {
      await _nativeChannel.invokeMethod('setScreenSharing', {'active': false});
      await _nativeChannel.invokeMethod('stopScreenShareService');
    } catch (_) {}

    await _restoreCallAudioRouting();

    if (mounted) {
      setState(() => _isScreenSharing = false);
    }
    _syncLocalMediaFlags();
    if (!_cleanedUp) {
      NotificationAndPresenceService.showOngoingCallNotification(
        isVideo: widget.isVideoCall || _isCameraOn,
        otherName: widget.otherUserName ?? 'Call',
        isScreenSharing: false,
      );
    }
  }

  Future<void> _toggleScreenSharing() async {
    HapticFeedback.selectionClick();
    if (_isScreenSharing) {
      await _stopScreenSharingImmediately();
      return;
    }

    if (_engine == null) return;

    try {
      // ১. প্রথমেই PiP সাপ্রেস করুন (সার্ভিস পরে চালু হবে)
      await _nativeChannel.invokeMethod('suppressPipOnce', true);

      // ২. ব্যান্ডউইথ ও মেমোরি কনফ্লিক্ট এড়াতে লোকাল ক্যামেরা আগে পুরোপুরি বন্ধ করুন
      if (_isCameraOn) {
        setState(() => _isCameraOn = false);
        await _engine?.stopPreview();
        await _engine?.enableLocalVideo(false);
        await _engine?.muteLocalVideoStream(true);
        await Future.delayed(const Duration(milliseconds: 250));
      }

      // ৩. Agora-র নিজস্ব স্ক্রিন ক্যাপচার আগে স্টার্ট করুন (Android 10+ MediaProjection ডায়ালগ আনবে)
      await _engine?.startScreenCapture(
        const ScreenCaptureParameters2(
          captureAudio: false,
          captureVideo: true,
          videoParams: ScreenVideoParameters(
            dimensions: VideoDimensions(width: 540, height: 960),
            frameRate: 15,
            bitrate: 500,
          ),
        ),
      );

      // ৪. ক্যাপচার ইনিশিয়ালাইজ হওয়ার জন্য একটু সময় দিন, নাহলে UI থ্রেড আটকে যায়
      await Future.delayed(const Duration(milliseconds: 400));

      // ৫. এবার চ্যানেল মিডিয়া অপশন আপডেট করুন
      await _engine?.updateChannelMediaOptions(
        ChannelMediaOptions(
          clientRoleType: ClientRoleType.clientRoleBroadcaster,
          publishCameraTrack: false,
          publishMicrophoneTrack: !_isMuted,
          publishScreenCaptureVideo: true,
          publishScreenCaptureAudio: false,
          autoSubscribeAudio: true,
          autoSubscribeVideo: true,
        ),
      );

      // ৬. স্ক্রিন ক্যাপচার সফল হলে নেটিভ ফ্ল্যাগ অন করুন
      await _nativeChannel.invokeMethod('setScreenSharing', {'active': true});

      await _engine?.setEnableSpeakerphone(_isSpeakerOn);
      await _engine?.muteLocalAudioStream(_isMuted);

      if (mounted) {
        setState(() {
          _isScreenSharing = true;
          _areControlsVisible = true;
        });
      }
      _syncLocalMediaFlags();
      NotificationAndPresenceService.showOngoingCallNotification(
        isVideo: true,
        otherName: widget.otherUserName ?? 'Call',
        isScreenSharing: true,
      );
    } catch (e) {
      if (mounted) {
        setState(() => _agoraError = 'ScreenShare Err: $e');
      }
      try {
        await _engine?.stopScreenCapture();
        await _nativeChannel.invokeMethod('setScreenSharing', {'active': false});
        await _nativeChannel.invokeMethod('stopScreenShareService');
      } catch (_) {}
      await _restoreCallAudioRouting();
    }
  }

  void _listenForRemoteHangUp() {
    final currentUid = _currentUser.uid;

    _sessionDocSub = _sessionRef.snapshots().listen((snap) {
      if (_remoteEnded || _cleanedUp || _isHangingUp || !snap.exists) return;
      final data = snap.data();
      if (data == null) return;

      final status = (data['status'] ?? '').toString();
      if (status == 'accepted') {
        final ts = data['connectedAt'] as Timestamp?;
        _markLocallyConnected(serverTime: ts?.toDate());
      }

      final videoUsers = data['videoUsers'];
      bool remoteCam = false;
      if (videoUsers is Map) {
        videoUsers.forEach((k, v) {
          if (k.toString() != currentUid && v == true) remoteCam = true;
        });
      }

      final shareUsers = data['screenShareUsers'];
      bool remoteShare = false;
      if (shareUsers is Map) {
        shareUsers.forEach((k, v) {
          if (k.toString() != currentUid && v == true) remoteShare = true;
        });
      }

      if ((remoteCam != _isRemoteCameraOn ||
              remoteShare != _isRemoteScreenSharing) &&
          mounted) {
        setState(() {
          _isRemoteCameraOn = remoteCam;
          _isRemoteScreenSharing = remoteShare;
          if (_showVoiceAvatarOverlay) _areControlsVisible = true;
        });
      }

      if (_isEndedStatus(status)) {
        _endCallFromRemote(wasDeclined: status == 'declined');
      }
    });

    final docId =
        (_effectiveCallDocId != null && _effectiveCallDocId!.isNotEmpty)
            ? _effectiveCallDocId!
            : currentUid;
    if (docId.isEmpty) return;

    _callDocSub = FirebaseFirestore.instance
        .collection('calls')
        .doc(docId)
        .snapshots()
        .listen((snap) {
      if (_remoteEnded || _cleanedUp || _isHangingUp) return;

      if (!snap.exists) {
        if (_callDocExisted) _endCallFromRemote();
        return;
      }

      final data = snap.data();
      if (data == null) return;

      final docCallId = (data['callId'] ?? '').toString();
      final status = (data['status'] ?? '').toString();

      if (docCallId == widget.callID) {
        _callDocExisted = true;
        if (status == 'accepted') _markLocallyConnected();
        if (_isEndedStatus(status)) {
          _endCallFromRemote(wasDeclined: status == 'declined');
        }
      }
    });
  }

  Future<void> _recordCallLog({bool sendMissedPush = false}) async {
    final myUid = _currentUser.uid;
    final myName = _currentUser.displayName ?? _currentUser.email ?? 'User';
    final myEmail = _currentUser.email ?? '';

    final callerId = widget.isCaller ? myUid : (widget.otherUserId ?? '');
    final callerName =
        widget.isCaller ? myName : (widget.otherUserName ?? 'User');
    final callerEmail =
        widget.isCaller ? myEmail : (widget.otherUserEmail ?? '');

    final receiverId = widget.isCaller
        ? (widget.otherUserId ?? widget.receiverIdForCleanup ?? '')
        : myUid;
    final receiverName =
        widget.isCaller ? (widget.otherUserName ?? 'User') : myName;
    final receiverEmail =
        widget.isCaller ? (widget.otherUserEmail ?? '') : myEmail;

    await CallLogHelper.finalizeCall(
      callId: widget.callID,
      isVideo: widget.isVideoCall || _isCameraOn || _isRemoteCameraOn,
      wasConnected: _isConnected,
      sendMissedPush: sendMissedPush,
      localConnectedAt: _connectedAt,
      fallbackChatId: widget.chatId,
      fallbackCallerId: callerId,
      fallbackCallerName: callerName,
      fallbackCallerEmail: callerEmail,
      fallbackReceiverId: receiverId,
      fallbackReceiverName: receiverName,
      fallbackReceiverEmail: receiverEmail,
      fallbackCallDocId: _effectiveCallDocId,
    );
  }

  void _hangUpNow() {
    if (_isHangingUp) return;
    _isHangingUp = true;
    HapticFeedback.mediumImpact();
    _ringTimeoutTimer?.cancel();
    _durationTimer?.cancel();

    NotificationAndPresenceService.isInActiveCall = false;
    NotificationAndPresenceService.stopNativeCallRingtone();
    NotificationAndPresenceService.clearCallNotifications();
    InAppCallManager.endCall(widget.callID);

    if (mounted && !widget.isOverlayHosted) {
      _allowPop = true;
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    }

    unawaited(_disposeAgoraEngine());
    unawaited(_cleanupCallStatus(
      sendMissedPush: widget.isCaller && !_isConnected,
    ));
  }

  void _endCallFromRemote({bool wasDeclined = false}) {
    if (_remoteEnded || _isHangingUp) return;
    _remoteEnded = true;
    _isHangingUp = true;
    _cleanedUp = true;
    _ringTimeoutTimer?.cancel();
    _durationTimer?.cancel();

    NotificationAndPresenceService.isInActiveCall = false;
    NotificationAndPresenceService.stopNativeCallRingtone();
    NotificationAndPresenceService.clearCallNotifications();
    InAppCallManager.endCall(widget.callID);

    if (mounted && !widget.isOverlayHosted) {
      _allowPop = true;
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    }

    unawaited(_disposeAgoraEngine());
    unawaited(_setNativeCallState(false));
    unawaited(_stopNativeRingtone());
    unawaited(_recordCallLog(sendMissedPush: false));
  }

  Future<void> _cleanupCallStatus({bool sendMissedPush = false}) async {
    if (_cleanedUp) return;
    _cleanedUp = true;
    _ringTimeoutTimer?.cancel();
    NotificationAndPresenceService.isInActiveCall = false;
    NotificationAndPresenceService.clearCallNotifications();
    InAppCallManager.endCall(widget.callID);
    _setNativeCallState(false);
    _stopNativeRingtone();

    final currentUid = _currentUser.uid;
    final payload = {
      'callId': widget.callID,
      'status': 'ended',
      'endedBy': currentUid,
      'endedAt': FieldValue.serverTimestamp(),
    };

    _sessionRef.set(payload, SetOptions(merge: true)).catchError((_) {});

    final docId = _effectiveCallDocId;
    if (docId != null && docId.isNotEmpty) {
      FirebaseFirestore.instance
          .collection('calls')
          .doc(docId)
          .set(payload, SetOptions(merge: true))
          .catchError((_) {});
    }

    if (currentUid.isNotEmpty && currentUid != docId) {
      final ownRef =
          FirebaseFirestore.instance.collection('calls').doc(currentUid);
      ownRef.get().then((snap) {
        if (snap.exists && (snap.data()?['callId'] ?? '') == widget.callID) {
          ownRef.set(payload, SetOptions(merge: true)).catchError((_) {});
        }
      }).catchError((_) {});
    }

    await _recordCallLog(
      sendMissedPush: sendMissedPush || (widget.isCaller && !_isConnected),
    );
  }

  void _toggleControlsVisibility() {
    if (_showVoiceAvatarOverlay || _isScreenSharing) return;
    setState(() => _areControlsVisible = !_areControlsVisible);
  }

  Widget _buildLocalVideoView() {
    if (!_engineReady || _engine == null) {
      return const ColoredBox(color: Colors.black);
    }
    return AgoraVideoView(
      key: ValueKey('agora_local_view_$_isFrontCamera'),
      onAgoraVideoViewCreated: (viewId) {
        if (_isCameraOn && !_cleanedUp && !_isHangingUp) {
          _engine?.startPreview().catchError((_) {});
        }
      },
      controller: VideoViewController(
        rtcEngine: _engine!,
        canvas: VideoCanvas(
          uid: 0,
          renderMode: RenderModeType.renderModeHidden,
          mirrorMode: (_isFrontCamera && !_isScreenSharing)
              ? VideoMirrorModeType.videoMirrorModeEnabled
              : VideoMirrorModeType.videoMirrorModeDisabled,
        ),
      ),
    );
  }

  Widget _buildRemoteVideoView() {
    if (!_engineReady || _engine == null || _remoteUid == null) {
      return const ColoredBox(color: Colors.black);
    }
    return AgoraVideoView(
      key: ValueKey('agora_remote_$_remoteUid'),
      controller: VideoViewController.remote(
        rtcEngine: _engine!,
        canvas: VideoCanvas(
          uid: _remoteUid!,
          renderMode: _isRemoteScreenSharing
              ? RenderModeType.renderModeFit
              : RenderModeType.renderModeHidden,
          mirrorMode: VideoMirrorModeType.videoMirrorModeDisabled,
        ),
        connection: RtcConnection(channelId: _agoraChannelId),
      ),
    );
  }

  Widget _buildCenterAvatar(AppPalette palette) {
    final displayName = widget.otherUserName ?? 'User';
    final initial =
        displayName.isNotEmpty ? displayName[0].toUpperCase() : 'U';

    Widget avatarFallback() {
      return Container(
        width: 148,
        height: 148,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: palette.isDark
                ? const [Color(0xFF1E90FF), Color(0xFF0039A6)]
                : [const Color(0xFF2B7FFF), palette.primaryBlue],
          ),
          border: Border.all(
            color: palette.isDark
                ? const Color(0xFF66B8FF)
                : const Color(0xFFB6D3FA),
            width: 2.5,
          ),
          boxShadow: [
            BoxShadow(
              color: palette.primaryBlue.withAlpha(palette.isDark ? 95 : 55),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        alignment: Alignment.center,
        child: Text(
          initial,
          style: const TextStyle(
            fontSize: 54,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
      );
    }

    if (_otherUserStream == null) return avatarFallback();

    return StreamBuilder<DocumentSnapshot>(
      stream: _otherUserStream,
      builder: (context, snap) {
        final data = snap.data?.data() as Map<String, dynamic>?;
        final photoUrl =
            (data?['photoUrl'] ?? data?['profilePic'] ?? '').toString().trim();

        ImageProvider? img;
        if (photoUrl.startsWith('http')) {
          img = NetworkImage(photoUrl);
        } else if (photoUrl.startsWith('data:image')) {
          try {
            img = MemoryImage(base64Decode(photoUrl.split(',').last));
          } catch (_) {}
        }

        if (img == null) return avatarFallback();

        return Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: palette.primaryBlue.withAlpha(140),
              width: 2.5,
            ),
            boxShadow: [
              BoxShadow(
                color: palette.primaryBlue.withAlpha(palette.isDark ? 90 : 50),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: CircleAvatar(
            radius: 72,
            backgroundColor: palette.cardBackground,
            backgroundImage: img,
          ),
        );
      },
    );
  }

  Widget _buildWhatsAppPillButton({
    required IconData icon,
    required VoidCallback onTap,
    required AppPalette palette,
    required bool isVideoMode,
    bool isActive = false,
    bool isDestructive = false,
  }) {
    final useDarkChrome = palette.isDark || isVideoMode;
    final Color bgColor;
    final Color iconColor;

    if (isDestructive) {
      bgColor = const Color(0xFFE51C44);
      iconColor = Colors.white;
    } else if (isActive) {
      bgColor = useDarkChrome ? Colors.white : palette.primaryBlue;
      iconColor = useDarkChrome ? const Color(0xFF111B21) : Colors.white;
    } else {
      bgColor =
          useDarkChrome ? const Color(0xFF323A3F) : palette.inputBackground;
      iconColor = useDarkChrome ? Colors.white : palette.primaryText;
    }

    return Material(
      color: bgColor,
      shape: const CircleBorder(),
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: SizedBox(
          width: 52,
          height: 52,
          child: Icon(icon, color: iconColor, size: 24),
        ),
      ),
    );
  }

  Widget _buildWhatsAppTopBar(AppPalette palette, bool isVideoMode) {
    final displayName = widget.otherUserName ?? 'User';
    final useDarkChrome = palette.isDark || isVideoMode;

    final topBtnBg = useDarkChrome
        ? const Color(0xFF222C32).withOpacity(0.88)
        : palette.cardBackground.withOpacity(0.95);
    final topBtnIcon = useDarkChrome ? Colors.white : palette.primaryText;
    final titleColor = useDarkChrome ? Colors.white : palette.primaryText;
    final subtitleColor =
        useDarkChrome ? Colors.white70 : palette.secondaryText;
    final titleShadows = useDarkChrome
        ? const [Shadow(color: Colors.black54, blurRadius: 6)]
        : null;

    return SafeArea(
      bottom: false,
      child: Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Material(
                color: topBtnBg,
                shape: CircleBorder(
                  side: useDarkChrome
                      ? BorderSide.none
                      : BorderSide(color: palette.cardBorder, width: 1.0),
                ),
                child: InkWell(
                  onTap: _minimizeInApp,
                  customBorder: const CircleBorder(),
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Icon(
                      Icons.close_fullscreen_rounded,
                      color: topBtnIcon,
                      size: 21,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: titleColor,
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                        decoration: TextDecoration.none,
                        shadows: titleShadows,
                      ),
                    ),
                    const SizedBox(height: 3),
                    if (!_isConnected)
                      Text(
                        'Ringing...',
                        style: TextStyle(
                          color: subtitleColor,
                          fontSize: 14,
                          decoration: TextDecoration.none,
                          shadows: titleShadows,
                        ),
                      )
                    else
                      ValueListenableBuilder<int>(
                        valueListenable: _elapsedSecondsNotifier,
                        builder: (_, secs, __) => Text(
                          CallLogHelper.formatDuration(secs),
                          style: TextStyle(
                            color: subtitleColor,
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            decoration: TextDecoration.none,
                            shadows: titleShadows,
                          ),
                        ),
                      ),
                    if (_agoraError != null) ...[
                      const SizedBox(height: 4),
                      GestureDetector(
                        onTap: _permissionBlocked ? openAppSettings : null,
                        child: Text(
                          _agoraError!,
                          maxLines: 2,
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.redAccent,
                            fontSize: 11,
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ),
                    ] else if (_isConnected && !_agoraJoined) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Connecting media...',
                        style: TextStyle(
                          color: useDarkChrome
                              ? Colors.amberAccent
                              : Colors.orange.shade800,
                          fontSize: 11,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (_isCameraOn)
                Material(
                  color: topBtnBg,
                  shape: CircleBorder(
                    side: useDarkChrome
                        ? BorderSide.none
                        : BorderSide(color: palette.cardBorder, width: 1.0),
                  ),
                  child: InkWell(
                    onTap: _flipCamera,
                    customBorder: const CircleBorder(),
                    child: SizedBox(
                      width: 44,
                      height: 44,
                      child: Icon(
                        Icons.cameraswitch_rounded,
                        color: topBtnIcon,
                        size: 21,
                      ),
                    ),
                  ),
                )
              else
                const SizedBox(width: 44, height: 44),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWhatsAppControlCard(AppPalette palette, bool isVideoMode) {
    final useDarkChrome = palette.isDark || isVideoMode;
    return SafeArea(
      top: false,
      child: Material(
        type: MaterialType.transparency,
        child: Container(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 18),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: useDarkChrome
                ? const Color(0xFF1C2327).withOpacity(0.92)
                : palette.cardBackground.withOpacity(0.96),
            borderRadius: BorderRadius.circular(42),
            border: useDarkChrome
                ? null
                : Border.all(color: palette.cardBorder, width: 1.2),
            boxShadow: [
              BoxShadow(
                color: useDarkChrome
                    ? Colors.black45
                    : palette.primaryBlue.withAlpha(32),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildWhatsAppPillButton(
                icon: _isSpeakerOn
                    ? Icons.volume_up_rounded
                    : Icons.volume_down_rounded,
                palette: palette,
                isVideoMode: isVideoMode,
                isActive: _isSpeakerOn,
                onTap: _toggleSpeaker,
              ),
              _buildWhatsAppPillButton(
                icon: _isCameraOn
                    ? Icons.videocam_rounded
                    : Icons.videocam_off_rounded,
                palette: palette,
                isVideoMode: isVideoMode,
                isActive: _isCameraOn,
                onTap: _toggleCamera,
              ),
              _buildWhatsAppPillButton(
                icon: _isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
                palette: palette,
                isVideoMode: isVideoMode,
                isActive: _isMuted,
                onTap: _toggleMute,
              ),
              _buildWhatsAppPillButton(
                icon: _isScreenSharing
                    ? Icons.stop_screen_share_rounded
                    : Icons.screen_share_rounded,
                palette: palette,
                isVideoMode: isVideoMode,
                isActive: _isScreenSharing,
                onTap: _toggleScreenSharing,
              ),
              _buildWhatsAppPillButton(
                icon: Icons.call_end_rounded,
                palette: palette,
                isVideoMode: isVideoMode,
                isDestructive: true,
                onTap: _hangUpNow,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMessengerScreenSharingOverlay(AppPalette palette) {
    final isDark = palette.isDark;
    final accentColor = isDark ? const Color(0xFF25D366) : palette.primaryBlue;

    return Material(
      color: palette.background,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 92,
                height: 92,
                decoration: BoxDecoration(
                  color: accentColor.withOpacity(0.15),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.present_to_all_rounded,
                  color: accentColor,
                  size: 46,
                ),
              ),
              const SizedBox(height: 22),
              Text(
                'You\'re sharing your screen',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: palette.primaryText,
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Everyone in this call can see your screen.',
                textAlign: TextAlign.center,
                style: TextStyle(color: palette.secondaryText, fontSize: 14),
              ),
              const SizedBox(height: 28),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor:
                        isDark ? const Color(0xFF00A884) : palette.primaryBlue,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(24),
                    ),
                  ),
                  icon: const Icon(Icons.open_in_new_rounded),
                  label: const Text(
                    'Open another app',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                  ),
                  onPressed: _moveToBackgroundForScreenShare,
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFE51C44),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(24),
                    ),
                  ),
                  icon: const Icon(Icons.stop_screen_share_rounded),
                  label: const Text(
                    'Stop sharing',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                  ),
                  onPressed: _stopScreenSharingImmediately,
                ),
              ),
              const SizedBox(height: 16),
              TextButton.icon(
                icon:
                    const Icon(Icons.call_end_rounded, color: Color(0xFFE51C44)),
                label: const Text(
                  'End call',
                  style: TextStyle(color: Color(0xFFE51C44)),
                ),
                onPressed: _hangUpNow,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.of(context);
    final isDark = palette.isDark;
    final screenSize = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final isPipMode = screenSize.width < 280 || screenSize.height < 360;
    final showControls = !isPipMode && _controlsShown;

    final hasLiveVideo =
        !_showVoiceAvatarOverlay && (_hasRemoteVideo || _isCameraOn);
    final showLocalAsMain =
        (_swapViews && _isCameraOn) || (!_hasRemoteVideo && _isCameraOn);

    final doodleColor = isDark
        ? Colors.white.withOpacity(0.035)
        : palette.primaryBlue.withOpacity(0.06);

    const double pipWidth = 112;
    const double pipHeight = 164;
    final double defaultLeft = screenSize.width - pipWidth - 16;
    final double defaultTop =
        screenSize.height - pipHeight - (showControls ? 112 : 28);
    final double currentLeft = (_pipLeft ?? defaultLeft)
        .clamp(8.0, (screenSize.width - pipWidth - 8.0).clamp(8.0, 9999.0));
    final double currentTop = (_pipTop ?? defaultTop).clamp(
        padding.top + 8.0,
        (screenSize.height - pipHeight - padding.bottom - 8.0)
            .clamp(padding.top + 8.0, 9999.0));

    return PopScope(
      canPop: _allowPop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _minimizeInApp();
        }
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: hasLiveVideo
            ? SystemUiOverlayStyle.light
            : AppTheme.overlayStyle(isDark),
        child: Scaffold(
          backgroundColor: hasLiveVideo ? Colors.black : palette.background,
          body: Stack(
            fit: StackFit.expand,
            children: [
              if (!_showVoiceAvatarOverlay)
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: isPipMode ? null : _toggleControlsVisibility,
                    child: Container(
                      decoration: hasLiveVideo
                          ? const BoxDecoration(color: Colors.black)
                          : BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  palette.background,
                                  palette.backgroundSecondary,
                                ],
                              ),
                            ),
                      child: hasLiveVideo
                          ? (showLocalAsMain
                              ? _buildLocalVideoView()
                              : _buildRemoteVideoView())
                          : Center(
                              child: Transform.scale(
                                scale: isPipMode ? 0.55 : 1.0,
                                child: _buildCenterAvatar(palette),
                              ),
                            ),
                    ),
                  ),
                ),
              if (_showVoiceAvatarOverlay)
                Positioned.fill(
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          palette.background,
                          palette.backgroundSecondary,
                        ],
                      ),
                    ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        CustomPaint(
                          painter: _WhatsAppDoodlePainter(color: doodleColor),
                        ),
                        Center(
                          child: Padding(
                            padding:
                                EdgeInsets.only(bottom: isPipMode ? 0 : 110),
                            child: isPipMode
                                ? Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Transform.scale(
                                        scale: 0.45,
                                        child: _buildCenterAvatar(palette),
                                      ),
                                      Text(
                                        widget.otherUserName ?? 'Call',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: palette.primaryText,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  )
                                : _buildCenterAvatar(palette),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (!isPipMode &&
                  _isCameraOn &&
                  _hasRemoteVideo &&
                  !_isScreenSharing)
                Positioned(
                  left: currentLeft,
                  top: currentTop,
                  child: GestureDetector(
                    onTap: () => setState(() => _swapViews = !_swapViews),
                    onPanUpdate: (details) {
                      setState(() {
                        _pipLeft = (currentLeft + details.delta.dx).clamp(
                          8.0,
                          (screenSize.width - pipWidth - 8.0)
                              .clamp(8.0, 9999.0),
                        );
                        _pipTop = (currentTop + details.delta.dy).clamp(
                          padding.top + 8.0,
                          (screenSize.height -
                                  pipHeight -
                                  padding.bottom -
                                  8.0)
                              .clamp(padding.top + 8.0, 9999.0),
                        );
                      });
                    },
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        width: pipWidth,
                        height: pipHeight,
                        decoration: BoxDecoration(
                          color: Colors.black,
                          border: Border.all(color: Colors.white38, width: 1.5),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: showLocalAsMain
                            ? _buildRemoteVideoView()
                            : _buildLocalVideoView(),
                      ),
                    ),
                  ),
                ),
              if (!isPipMode)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: AnimatedSlide(
                    offset: showControls ? Offset.zero : const Offset(0, -1.2),
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeInOut,
                    child: AnimatedOpacity(
                      opacity: showControls ? 1.0 : 0.0,
                      duration: const Duration(milliseconds: 180),
                      child: IgnorePointer(
                        ignoring: !showControls,
                        child: _buildWhatsAppTopBar(palette, hasLiveVideo),
                      ),
                    ),
                  ),
                ),
              if (!isPipMode)
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: AnimatedSlide(
                    offset: showControls ? Offset.zero : const Offset(0, 1.3),
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeInOut,
                    child: AnimatedOpacity(
                      opacity: showControls ? 1.0 : 0.0,
                      duration: const Duration(milliseconds: 180),
                      child: IgnorePointer(
                        ignoring: !showControls,
                        child: _buildWhatsAppControlCard(palette, hasLiveVideo),
                      ),
                    ),
                  ),
                ),
              if (_isScreenSharing)
                Positioned.fill(
                  child: _buildMessengerScreenSharingOverlay(palette),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WhatsAppDoodlePainter extends CustomPainter {
  final Color color;

  const _WhatsAppDoodlePainter({
    this.color = const Color(0x09FFFFFF),
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    const double step = 64;
    for (double y = 20; y < size.height; y += step) {
      for (double x = 20; x < size.width; x += step) {
        final offsetX = ((y ~/ step).isOdd) ? step * 0.5 : 0.0;
        final cx = x + offsetX;
        final idx = ((x ~/ step) + (y ~/ step)) % 4;
        if (idx == 0) {
          canvas.drawCircle(Offset(cx, y), 10, paint);
        } else if (idx == 1) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset(cx, y), width: 20, height: 14),
              const Radius.circular(5),
            ),
            paint,
          );
        } else if (idx == 2) {
          canvas.drawArc(
            Rect.fromCenter(center: Offset(cx, y), width: 18, height: 18),
            0.2,
            2.4,
            false,
            paint,
          );
        } else {
          final path = Path()
            ..moveTo(cx, y - 9)
            ..lineTo(cx + 9, y)
            ..lineTo(cx, y + 9)
            ..lineTo(cx - 9, y)
            ..close();
          canvas.drawPath(path, paint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _WhatsAppDoodlePainter oldDelegate) =>
      oldDelegate.color != color;
}

class _AgoraTokenBuilder {
  static String buildRtcToken({
    required String appId,
    required String appCertificate,
    required String channelName,
    int uid = 0,
    int expireSeconds = 86400,
  }) {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final salt = Random.secure().nextInt(99999999) + 1;
    final ts = now + 86400;
    final expireTs = now + expireSeconds;
    final uidStr = uid == 0 ? '' : uid.toString();

    final privileges = <int, int>{
      1: expireTs,
      2: expireTs,
      3: expireTs,
      4: expireTs,
    };

    final message = <int>[
      ..._packUint32(salt),
      ..._packUint32(ts),
      ..._packMapUint32(privileges),
    ];

    final appIdBytes = utf8.encode(appId);
    final channelBytes = utf8.encode(channelName);
    final uidBytes = utf8.encode(uidStr);

    final toSign = <int>[
      ...appIdBytes,
      ...channelBytes,
      ...uidBytes,
      ...message,
    ];

    final signature =
        Hmac(sha256, utf8.encode(appCertificate)).convert(toSign).bytes;
    final crcChannel = _crc32(channelBytes);
    final crcUid = _crc32(uidBytes);

    final content = <int>[
      ..._packBytes(signature),
      ..._packUint32(crcChannel),
      ..._packUint32(crcUid),
      ..._packBytes(message),
    ];

    return '006$appId${base64Encode(content)}';
  }

  static List<int> _packUint16(int v) => [v & 0xFF, (v >> 8) & 0xFF];

  static List<int> _packUint32(int v) => [
        v & 0xFF,
        (v >> 8) & 0xFF,
        (v >> 16) & 0xFF,
        (v >> 24) & 0xFF,
      ];

  static List<int> _packBytes(List<int> b) => [..._packUint16(b.length), ...b];

  static List<int> _packMapUint32(Map<int, int> map) {
    final keys = map.keys.toList()..sort();
    final out = <int>[..._packUint16(keys.length)];
    for (final k in keys) {
      out.addAll(_packUint16(k));
      out.addAll(_packUint32(map[k]!));
    }
    return out;
  }

  static int _crc32(List<int> bytes) {
    int crc = 0xFFFFFFFF;
    for (final b in bytes) {
      crc ^= b;
      for (int i = 0; i < 8; i++) {
        if ((crc & 1) != 0) {
          crc = (crc >> 1) ^ 0xEDB88320;
        } else {
          crc = crc >> 1;
        }
      }
    }
    return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  }
}
