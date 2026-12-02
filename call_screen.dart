import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:universal_messenger/screens/settings_screen.dart';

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

    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => CallScreen(
          callID: widget.callID,
          isVideoCall: widget.isVideoCall,
          callDocId: widget.callDocId,
          chatId: widget.chatId.isNotEmpty ? widget.chatId : null,
          otherUserId: widget.callerId.isNotEmpty ? widget.callerId : null,
          otherUserName: widget.callerName,
          otherUserEmail: widget.callerEmail,
          isCaller: false,
        ),
      ),
    );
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

  Widget _buildCallerAvatar() {
    final initial = widget.callerName.isNotEmpty
        ? widget.callerName[0].toUpperCase()
        : 'U';

    if (widget.callerId.isEmpty) {
      return CircleAvatar(
        radius: 62,
        backgroundColor: Colors.white24,
        child: Text(
          initial,
          style: const TextStyle(
              fontSize: 46, color: Colors.white, fontWeight: FontWeight.bold),
        ),
      );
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

        return CircleAvatar(
          radius: 62,
          backgroundColor: Colors.white24,
          backgroundImage: img,
          child: img == null
              ? Text(
                  initial,
                  style: const TextStyle(
                      fontSize: 46,
                      color: Colors.white,
                      fontWeight: FontWeight.bold),
                )
              : null,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: const Color(0xFF0B141A),
        body: Stack(
          children: [
            const SizedBox.expand(
              child: CustomPaint(painter: _WhatsAppDoodlePainter()),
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
                        color: Colors.white70,
                        size: 18,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        widget.isVideoCall
                            ? 'Universal Messenger Video Call'
                            : 'Universal Messenger Voice Call',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 13,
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
                                color:
                                    const Color(0xFF25D366).withOpacity(alpha),
                              ),
                            ),
                          ),
                          child!,
                        ],
                      );
                    },
                    child: _buildCallerAvatar(),
                  ),
                  const SizedBox(height: 24),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Text(
                      widget.callerName,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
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
                    style: const TextStyle(
                      color: Colors.white70,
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
                                      color: Colors.black38,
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
                            const Text(
                              'Decline',
                              style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500),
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
                                      color: Colors.black38,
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
                            const Text(
                              'Accept',
                              style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500),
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
  });

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> with WidgetsBindingObserver {
  static const MethodChannel _nativeChannel =
      MethodChannel('com.universal.messenger/icon');

  static const Map<String, dynamic> _rtcConfig = {
    'iceServers': [
      {'urls': 'stun:stun.l.google.com:19302'},
      {'urls': 'stun:stun1.l.google.com:19302'},
      {'urls': 'stun:stun2.l.google.com:19302'},
      {'urls': 'stun:stun3.l.google.com:19302'},
      {'urls': 'stun:stun4.l.google.com:19302'},
      {'urls': 'stun:stun.relay.metered.ca:80'},
      {
        'urls': 'turn:global.relay.metered.ca:80',
        'username': 'openrelayproject',
        'credential': 'openrelayproject',
      },
      {
        'urls': 'turn:global.relay.metered.ca:80?transport=tcp',
        'username': 'openrelayproject',
        'credential': 'openrelayproject',
      },
      {
        'urls': 'turn:global.relay.metered.ca:443',
        'username': 'openrelayproject',
        'credential': 'openrelayproject',
      },
      {
        'urls': 'turns:global.relay.metered.ca:443?transport=tcp',
        'username': 'openrelayproject',
        'credential': 'openrelayproject',
      },
      {
        'urls': 'turn:openrelay.metered.ca:80',
        'username': 'openrelayproject',
        'credential': 'openrelayproject',
      },
      {
        'urls': 'turn:openrelay.metered.ca:443?transport=tcp',
        'username': 'openrelayproject',
        'credential': 'openrelayproject',
      },
    ],
    'iceCandidatePoolSize': 10,
    'iceTransportPolicy': 'all',
    'sdpSemantics': 'unified-plan',
  };

  static const Map<String, dynamic> _sdpConstraints = {
    'mandatory': {
      'OfferToReceiveAudio': true,
      'OfferToReceiveVideo': true,
    },
    'optional': [],
  };

  late final User _currentUser;
  late final _sessionRef =
      FirebaseFirestore.instance.collection('call_sessions').doc(widget.callID);

  final RTCVideoRenderer _localRenderer = RTCVideoRenderer();
  final RTCVideoRenderer _remoteRenderer = RTCVideoRenderer();
  final ValueNotifier<int> _elapsedSecondsNotifier = ValueNotifier<int>(0);

  RTCPeerConnection? _peerConnection;
  MediaStream? _localStream;
  MediaStream? _remoteStream;
  MediaStream? _screenStream;
  RTCRtpSender? _videoSender;

  StreamSubscription<DocumentSnapshot>? _callDocSub;
  StreamSubscription<DocumentSnapshot>? _sessionDocSub;
  StreamSubscription<QuerySnapshot>? _remoteCandidatesSub;
  Stream<DocumentSnapshot>? _otherUserStream;
  Timer? _durationTimer;
  Timer? _ringTimeoutTimer;

  bool _allowPop = false;
  bool _cleanedUp = false;
  bool _remoteEnded = false;
  bool _isHangingUp = false;
  bool _callDocExisted = false;
  bool _isConnected = false;
  bool _remoteDescSet = false;
  bool _answerHandled = false;
  bool _offerHandled = false;
  bool _hasRemoteVideoTrack = false;
  final List<RTCIceCandidate> _pendingRemoteCandidates = [];
  DateTime? _connectedAt;

  // Controls
  bool _areControlsVisible = true;
  late bool _isSpeakerOn;
  late bool _isCameraOn;
  bool _isMuted = false;
  bool _isFrontCamera = true;
  bool _isScreenSharing = false;
  bool _isRemoteCameraOn = false;
  bool _isRemoteScreenSharing = false;
  bool _swapViews = false;

  String _rtcStatus = 'Initializing...';

  void _setRtcStatus(String msg) {
    if (!mounted) return;
    setState(() => _rtcStatus = msg);
  }

  String? get _effectiveCallDocId =>
      widget.callDocId ?? widget.receiverIdForCleanup;

  bool get _hasRemoteVideo =>
      _isRemoteCameraOn || _isRemoteScreenSharing || _hasRemoteVideoTrack;

  bool get _showVoiceAvatarOverlay =>
      !widget.isVideoCall &&
      !_isCameraOn &&
      !_hasRemoteVideo;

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
    _initWebRtc();
  }

  Future<void> _configureAndroidAudio() async {
    try {
      await Helper.setAndroidAudioConfiguration(
        AndroidAudioConfiguration(
          androidAudioMode: AndroidAudioMode.inCommunication,
          androidAudioFocusMode: AndroidAudioFocusMode.gain,
          androidAudioStreamType: AndroidAudioStreamType.voiceCall,
          androidAudioAttributesUsageType:
              AndroidAudioAttributesUsageType.voiceCommunication,
          androidAudioAttributesContentType:
              AndroidAudioAttributesContentType.speech,
        ),
      );
    } catch (_) {}
    try {
      await _nativeChannel.invokeMethod('setCallAudioMode', {'active': true});
    } catch (_) {}
  }

  Future<void> _attachRemoteTrack(
      MediaStreamTrack track, List<MediaStream> streams) async {
    if (_cleanedUp || _isHangingUp) return;
    track.enabled = true;

    if (streams.isNotEmpty) {
      _remoteStream = streams.first;
    } else {
      _remoteStream ??= await createLocalMediaStream('remote_${widget.callID}');
      final exists = _remoteStream!.getTracks().any((t) => t.id == track.id);
      if (!exists) {
        await _remoteStream!.addTrack(track);
      }
    }

    if (track.kind == 'video') {
      _hasRemoteVideoTrack = true;
    }

    _remoteRenderer.srcObject = _remoteStream;
    _setRtcStatus('Remote ${track.kind} active');
    await _applySpeakerRouting(_isSpeakerOn);
    if (mounted) setState(() {});
  }

  Future<void> _initWebRtc() async {
    try {
      _setRtcStatus('Configuring audio...');
      await _configureAndroidAudio();
      await _localRenderer.initialize();
      await _remoteRenderer.initialize();

      _setRtcStatus('Opening camera/mic...');
      final mediaConstraints = <String, dynamic>{
        'audio': {
          'echoCancellation': true,
          'noiseSuppression': true,
          'autoGainControl': true,
        },
        'video': {
          'facingMode': 'user',
          'width': {'ideal': 640},
          'height': {'ideal': 480},
          'frameRate': {'ideal': 24},
        },
      };

      MediaStream stream;
      try {
        stream = await navigator.mediaDevices.getUserMedia(mediaConstraints);
      } catch (_) {
        stream = await navigator.mediaDevices.getUserMedia({
          'audio': {
            'echoCancellation': true,
            'noiseSuppression': true,
            'autoGainControl': true,
          },
          'video': false,
        });
      }

      if (_cleanedUp || _isHangingUp) {
        for (final t in stream.getTracks()) {
          t.stop();
        }
        await stream.dispose();
        return;
      }

      _localStream = stream;
      for (final track in stream.getAudioTracks()) {
        track.enabled = !_isMuted;
      }
      for (final track in stream.getVideoTracks()) {
        track.enabled = _isCameraOn;
      }
      _localRenderer.srcObject = stream;

      _setRtcStatus('Creating peer connection...');
      final pc = await createPeerConnection(_rtcConfig);
      _peerConnection = pc;

      for (final track in stream.getTracks()) {
        final sender = await pc.addTrack(track, stream);
        if (track.kind == 'video') {
          _videoSender = sender;
        }
      }

      pc.onTrack = (RTCTrackEvent event) {
        _attachRemoteTrack(event.track, event.streams);
      };

      pc.onAddStream = (MediaStream stream) {
        if (_cleanedUp || _isHangingUp) return;
        _remoteStream = stream;
        if (stream.getVideoTracks().isNotEmpty) {
          _hasRemoteVideoTrack = true;
        }
        _remoteRenderer.srcObject = stream;
        _setRtcStatus('Remote stream added');
        _applySpeakerRouting(_isSpeakerOn);
        if (mounted) setState(() {});
      };

      pc.onIceConnectionState = (RTCIceConnectionState state) async {
        if (_cleanedUp || _isHangingUp) return;
        _setRtcStatus(
            'ICE: ${state.name.replaceAll("RTCIceConnectionState", "")}');
        if (state == RTCIceConnectionState.RTCIceConnectionStateConnected ||
            state == RTCIceConnectionState.RTCIceConnectionStateCompleted) {
          _markLocallyConnected();
          await _applySpeakerRouting(_isSpeakerOn);
        } else if (state == RTCIceConnectionState.RTCIceConnectionStateFailed &&
            widget.isCaller) {
          try {
            final restartOffer = await pc.createOffer({
              ..._sdpConstraints,
              'iceRestart': true,
            });
            await pc.setLocalDescription(restartOffer);
            await _sessionRef.set({
              'offer': {'sdp': restartOffer.sdp, 'type': restartOffer.type},
            }, SetOptions(merge: true));
            _setRtcStatus('ICE restart sent');
          } catch (e) {
            _setRtcStatus('RestartErr: $e');
          }
        }
      };

      pc.onConnectionState = (RTCPeerConnectionState state) {
        if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
          _markLocallyConnected();
          _applySpeakerRouting(_isSpeakerOn);
        }
      };

      final localCandCol =
          widget.isCaller ? 'callerCandidates' : 'calleeCandidates';
      final remoteCandCol =
          widget.isCaller ? 'calleeCandidates' : 'callerCandidates';

      pc.onIceCandidate = (RTCIceCandidate candidate) {
        if (_cleanedUp || _isHangingUp || candidate.candidate == null) return;
        _sessionRef
            .collection(localCandCol)
            .add(candidate.toMap())
            .catchError((e) {
          _setRtcStatus('CandErr: $e');
        });
      };

      _remoteCandidatesSub = _sessionRef
          .collection(remoteCandCol)
          .snapshots()
          .listen((snap) {
        if (_cleanedUp || _isHangingUp) return;
        for (final change in snap.docChanges) {
          if (change.type == DocumentChangeType.added) {
            final d = change.doc.data();
            if (d == null) continue;
            final cand = RTCIceCandidate(
              d['candidate']?.toString(),
              d['sdpMid']?.toString(),
              (d['sdpMLineIndex'] as num?)?.toInt(),
            );
            if (_remoteDescSet) {
              _peerConnection?.addCandidate(cand).catchError((_) {});
            } else {
              _pendingRemoteCandidates.add(cand);
            }
          }
        }
      }, onError: (e) {
        _setRtcStatus('SubCandErr: $e');
      });

      if (widget.isCaller) {
        _setRtcStatus('Creating offer...');
        final offer = await pc.createOffer(_sdpConstraints);
        await pc.setLocalDescription(offer);
        await _sessionRef.set({
          'offer': {'sdp': offer.sdp, 'type': offer.type},
        }, SetOptions(merge: true));
        _setRtcStatus('Offer sent');
      } else {
        _setRtcStatus('Waiting for offer...');
      }

      _syncLocalMediaFlags();
      _listenForRemoteHangUp();
      await _applySpeakerRouting(_isSpeakerOn);

      if (mounted) setState(() {});
    } catch (e) {
      _setRtcStatus('InitErr: $e');
      _listenForRemoteHangUp();
    }
  }

  Future<void> _flushPendingCandidates() async {
    for (final c in _pendingRemoteCandidates) {
      await _peerConnection?.addCandidate(c).catchError((_) {});
    }
    _pendingRemoteCandidates.clear();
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
    _elapsedSecondsNotifier.value =
        DateTime.now().difference(_connectedAt!).inSeconds.clamp(0, 86400);
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _cleanedUp) return;
      final start = _connectedAt ?? DateTime.now();
      _elapsedSecondsNotifier.value =
          DateTime.now().difference(start).inSeconds.clamp(0, 86400);
    });
    if (notifyUi && mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (mounted && !_isHangingUp) {
        setState(() {
          _areControlsVisible = true;
        });
      }
    } else if (state == AppLifecycleState.detached) {
      _handleAppKilledDuringCall();
    }
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    if (mounted && !_isHangingUp && !_areControlsVisible) {
      setState(() {
        _areControlsVisible = true;
      });
    }
  }

  Future<void> _handleAppKilledDuringCall() async {
    _stopAllMediaSynchronously();
    await _disposeRtcResources();
    await _cleanupCallStatus();
  }

  void _stopAllMediaSynchronously() {
    try {
      for (final t in _localStream?.getTracks() ?? <MediaStreamTrack>[]) {
        t.enabled = false;
        t.stop();
      }
    } catch (_) {}
    try {
      for (final t in _remoteStream?.getTracks() ?? <MediaStreamTrack>[]) {
        t.enabled = false;
        t.stop();
      }
    } catch (_) {}
    try {
      for (final t in _screenStream?.getTracks() ?? <MediaStreamTrack>[]) {
        t.enabled = false;
        t.stop();
      }
    } catch (_) {}
    try {
      _localRenderer.srcObject = null;
      _remoteRenderer.srcObject = null;
    } catch (_) {}
  }

  Future<void> _disposeRtcResources() async {
    _stopAllMediaSynchronously();
    final screen = _screenStream;
    final local = _localStream;
    final remote = _remoteStream;
    final pc = _peerConnection;
    _screenStream = null;
    _localStream = null;
    _remoteStream = null;
    _peerConnection = null;

    try {
      await screen?.dispose();
    } catch (_) {}
    try {
      await local?.dispose();
    } catch (_) {}
    try {
      await remote?.dispose();
    } catch (_) {}
    try {
      await pc?.close();
      await pc?.dispose();
    } catch (_) {}
    try {
      await _nativeChannel.invokeMethod('setCallAudioMode', {'active': false});
    } catch (_) {}
  }

  @override
  void dispose() {
    _ringTimeoutTimer?.cancel();
    _durationTimer?.cancel();
    _elapsedSecondsNotifier.dispose();
    WidgetsBinding.instance.removeObserver(this);
    CallCleanupCoordinator.detachActiveCall(_handleAppKilledDuringCall);
    _remoteCandidatesSub?.cancel();
    _callDocSub?.cancel();
    _sessionDocSub?.cancel();
    _disposeRtcResources();
    _localRenderer.dispose();
    _remoteRenderer.dispose();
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

  Future<void> _applySpeakerRouting(bool speakerOn) async {
    try {
      await Helper.setSpeakerphoneOn(speakerOn);
    } catch (_) {}
    try {
      await _nativeChannel
          .invokeMethod('setSpeakerphone', {'enabled': speakerOn});
    } catch (_) {}
  }

  Future<void> _toggleSpeaker() async {
    HapticFeedback.selectionClick();
    final next = !_isSpeakerOn;
    setState(() => _isSpeakerOn = next);
    await _applySpeakerRouting(next);
  }

  Future<void> _toggleCamera() async {
    HapticFeedback.selectionClick();
    final next = !_isCameraOn;
    if (next && _isScreenSharing) {
      await _stopScreenSharingImmediately();
    }
    setState(() {
      _isCameraOn = next;
      if (!next && _showVoiceAvatarOverlay) _areControlsVisible = true;
    });
    if (next) {
      CallCleanupCoordinator.updateActiveCallMeta({'isVideo': true});
    }
    final tracks = _localStream?.getVideoTracks() ?? <MediaStreamTrack>[];
    for (final t in tracks) {
      t.enabled = next;
    }
    if (tracks.isNotEmpty && _videoSender != null) {
      try {
        await _videoSender!.replaceTrack(tracks.first);
      } catch (_) {}
    }
    _syncLocalMediaFlags();
  }

  void _toggleMute() {
    HapticFeedback.selectionClick();
    final nextMuted = !_isMuted;
    setState(() => _isMuted = nextMuted);
    for (final t in _localStream?.getAudioTracks() ?? <MediaStreamTrack>[]) {
      t.enabled = !nextMuted;
    }
  }

  Future<void> _flipCamera() async {
    if (!_isCameraOn) return;
    HapticFeedback.selectionClick();
    final tracks = _localStream?.getVideoTracks() ?? <MediaStreamTrack>[];
    if (tracks.isEmpty) return;
    try {
      await Helper.switchCamera(tracks.first);
      setState(() => _isFrontCamera = !_isFrontCamera);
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

  Future<void> _enterPipOrMinimize() async {
    if (_isScreenSharing) {
      await _moveToBackgroundForScreenShare();
      return;
    }
    try {
      await _nativeChannel.invokeMethod('enterPipMode');
    } catch (_) {
      await _moveToBackgroundForScreenShare();
    }
  }

  Future<void> _stopScreenSharingImmediately() async {
    if (!_isScreenSharing && _screenStream == null) return;
    try {
      for (final t in _screenStream?.getTracks() ?? <MediaStreamTrack>[]) {
        t.stop();
      }
      await _screenStream?.dispose();
      _screenStream = null;
    } catch (_) {}

    final camTracks = _localStream?.getVideoTracks() ?? <MediaStreamTrack>[];
    if (camTracks.isNotEmpty) {
      camTracks.first.enabled = _isCameraOn;
      try {
        await _videoSender?.replaceTrack(camTracks.first);
      } catch (_) {}
    }

    try {
      await _nativeChannel.invokeMethod('stopScreenShareService');
    } catch (_) {}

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

    try {
      await _nativeChannel.invokeMethod('suppressPipOnce', true);
      await _nativeChannel.invokeMethod('setScreenSharing', {'active': true});

      final screenStream = await navigator.mediaDevices.getDisplayMedia({
        'video': true,
        'audio': false,
      });

      final screenTracks = screenStream.getVideoTracks();
      if (screenTracks.isEmpty) {
        await screenStream.dispose();
        return;
      }

      _screenStream = screenStream;
      if (_isCameraOn) {
        _isCameraOn = false;
        for (final t in _localStream?.getVideoTracks() ?? <MediaStreamTrack>[]) {
          t.enabled = false;
        }
      }

      await _videoSender?.replaceTrack(screenTracks.first);

      screenTracks.first.onEnded = () {
        _stopScreenSharingImmediately();
      };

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
      _setRtcStatus('ScreenErr: $e');
      try {
        await _nativeChannel.invokeMethod('stopScreenShareService');
      } catch (_) {}
    }
  }

  void _listenForRemoteHangUp() {
    final currentUid = _currentUser.uid;

    _sessionDocSub = _sessionRef.snapshots().listen((snap) async {
      if (_remoteEnded || _cleanedUp || _isHangingUp || !snap.exists) return;
      final data = snap.data();
      if (data == null) return;

      final status = (data['status'] ?? '').toString();
      if (status == 'accepted') {
        final ts = data['connectedAt'] as Timestamp?;
        _markLocallyConnected(serverTime: ts?.toDate());
      }

      // WebRTC SDP Handshake
      if (widget.isCaller && !_answerHandled && data['answer'] is Map) {
        _answerHandled = true;
        final ans = data['answer'] as Map<String, dynamic>;
        try {
          await _peerConnection?.setRemoteDescription(
            RTCSessionDescription(
              ans['sdp']?.toString(),
              ans['type']?.toString(),
            ),
          );
          _remoteDescSet = true;
          await _flushPendingCandidates();
          _setRtcStatus('Answer applied');
        } catch (e) {
          _setRtcStatus('AnsErr: $e');
        }
      } else if (!widget.isCaller && !_offerHandled && data['offer'] is Map) {
        _offerHandled = true;
        final off = data['offer'] as Map<String, dynamic>;
        try {
          _setRtcStatus('Offer received');
          await _peerConnection?.setRemoteDescription(
            RTCSessionDescription(
              off['sdp']?.toString(),
              off['type']?.toString(),
            ),
          );
          _remoteDescSet = true;
          await _flushPendingCandidates();
          final answer = await _peerConnection?.createAnswer(_sdpConstraints);
          if (answer != null) {
            await _peerConnection?.setLocalDescription(answer);
            await _sessionRef.set({
              'answer': {'sdp': answer.sdp, 'type': answer.type},
            }, SetOptions(merge: true));
            _setRtcStatus('Answer sent');
          }
        } catch (e) {
          _setRtcStatus('OffErr: $e');
        }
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

    _stopAllMediaSynchronously();
    NotificationAndPresenceService.isInActiveCall = false;
    NotificationAndPresenceService.stopNativeCallRingtone();
    NotificationAndPresenceService.clearCallNotifications();

    if (mounted) {
      _allowPop = true;
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    }

    unawaited(_disposeRtcResources());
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

    _stopAllMediaSynchronously();
    NotificationAndPresenceService.isInActiveCall = false;
    NotificationAndPresenceService.stopNativeCallRingtone();
    NotificationAndPresenceService.clearCallNotifications();

    if (mounted) {
      _allowPop = true;
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    }

    unawaited(_disposeRtcResources());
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

  Widget _buildCenterAvatar() {
    final displayName = widget.otherUserName ?? 'User';
    final initial =
        displayName.isNotEmpty ? displayName[0].toUpperCase() : 'U';

    Widget avatarFallback() {
      return CircleAvatar(
        radius: 74,
        backgroundColor: const Color(0xFF008069),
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
            border: Border.all(color: Colors.white24, width: 2.5),
            boxShadow: const [
              BoxShadow(
                color: Colors.black45,
                blurRadius: 18,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: CircleAvatar(
            radius: 72,
            backgroundColor: const Color(0xFF1F2C34),
            backgroundImage: img,
          ),
        );
      },
    );
  }

  Widget _buildWhatsAppPillButton({
    required IconData icon,
    required VoidCallback onTap,
    bool isActive = false,
    bool isDestructive = false,
  }) {
    final Color bgColor;
    final Color iconColor;

    if (isDestructive) {
      bgColor = const Color(0xFFE51C44);
      iconColor = Colors.white;
    } else if (isActive) {
      bgColor = Colors.white;
      iconColor = const Color(0xFF111B21);
    } else {
      bgColor = const Color(0xFF323A3F);
      iconColor = Colors.white;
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

  Widget _buildWhatsAppTopBar() {
    final displayName = widget.otherUserName ?? 'User';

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
                color: const Color(0xFF222C32).withOpacity(0.88),
                shape: const CircleBorder(),
                child: InkWell(
                  onTap: _enterPipOrMinimize,
                  customBorder: const CircleBorder(),
                  child: const SizedBox(
                    width: 44,
                    height: 44,
                    child: Icon(
                      Icons.close_fullscreen_rounded,
                      color: Colors.white,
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
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                        decoration: TextDecoration.none,
                        shadows: [Shadow(color: Colors.black54, blurRadius: 6)],
                      ),
                    ),
                    const SizedBox(height: 3),
                    if (!_isConnected)
                      const Text(
                        'Ringing...',
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 14,
                          decoration: TextDecoration.none,
                          shadows: [
                            Shadow(color: Colors.black54, blurRadius: 6)
                          ],
                        ),
                      )
                    else
                      ValueListenableBuilder<int>(
                        valueListenable: _elapsedSecondsNotifier,
                        builder: (_, secs, __) => Text(
                          CallLogHelper.formatDuration(secs),
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            decoration: TextDecoration.none,
                            shadows: [
                              Shadow(color: Colors.black54, blurRadius: 6)
                            ],
                          ),
                        ),
                      ),
                    const SizedBox(height: 2),
                    Text(
                      _rtcStatus,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.amberAccent,
                        fontSize: 11,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ],
                ),
              ),
              if (_isCameraOn)
                Material(
                  color: const Color(0xFF222C32).withOpacity(0.88),
                  shape: const CircleBorder(),
                  child: InkWell(
                    onTap: _flipCamera,
                    customBorder: const CircleBorder(),
                    child: const SizedBox(
                      width: 44,
                      height: 44,
                      child: Icon(
                        Icons.cameraswitch_rounded,
                        color: Colors.white,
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

  Widget _buildWhatsAppControlCard() {
    return SafeArea(
      top: false,
      child: Material(
        type: MaterialType.transparency,
        child: Container(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 18),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFF1C2327).withOpacity(0.92),
            borderRadius: BorderRadius.circular(42),
            boxShadow: const [
              BoxShadow(
                color: Colors.black45,
                blurRadius: 16,
                offset: Offset(0, 6),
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
                isActive: _isSpeakerOn,
                onTap: _toggleSpeaker,
              ),
              _buildWhatsAppPillButton(
                icon: _isCameraOn
                    ? Icons.videocam_rounded
                    : Icons.videocam_off_rounded,
                isActive: _isCameraOn,
                onTap: _toggleCamera,
              ),
              _buildWhatsAppPillButton(
                icon: _isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
                isActive: _isMuted,
                onTap: _toggleMute,
              ),
              _buildWhatsAppPillButton(
                icon: _isScreenSharing
                    ? Icons.stop_screen_share_rounded
                    : Icons.screen_share_rounded,
                isActive: _isScreenSharing,
                onTap: _toggleScreenSharing,
              ),
              _buildWhatsAppPillButton(
                icon: Icons.call_end_rounded,
                isDestructive: true,
                onTap: _hangUpNow,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMessengerScreenSharingOverlay() {
    return Material(
      color: const Color(0xFF0B141A),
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
                  color: const Color(0xFF25D366).withOpacity(0.16),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.present_to_all_rounded,
                  color: Color(0xFF25D366),
                  size: 46,
                ),
              ),
              const SizedBox(height: 22),
              const Text(
                'You\'re sharing your screen',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Everyone in this call can see your screen.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70, fontSize: 14),
              ),
              const SizedBox(height: 28),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF00A884),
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
    final screenSize = MediaQuery.sizeOf(context);
    final isPipMode = screenSize.width < 280 || screenSize.height < 360;
    final showControls = !isPipMode && _controlsShown;

    final showLocalAsMain =
        (_swapViews && _isCameraOn) || (!_hasRemoteVideo && _isCameraOn);
    final mainRenderer = showLocalAsMain ? _localRenderer : _remoteRenderer;
    final pipRenderer = showLocalAsMain ? _remoteRenderer : _localRenderer;
    final mainFit = _isRemoteScreenSharing && !showLocalAsMain
        ? RTCVideoViewObjectFit.RTCVideoViewObjectFitContain
        : RTCVideoViewObjectFit.RTCVideoViewObjectFitCover;

    return PopScope(
      canPop: _allowPop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _enterPipOrMinimize();
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0B141A),
        body: Stack(
          fit: StackFit.expand,
          children: [
            // 1. Main Fullscreen Video / Screen Share Canvas
            if (!_showVoiceAvatarOverlay)
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: isPipMode ? null : _toggleControlsVisibility,
                  child: Container(
                    color: Colors.black,
                    child: (_hasRemoteVideo || _isCameraOn)
                        ? RTCVideoView(
                            mainRenderer,
                            objectFit: mainFit,
                            mirror: (showLocalAsMain && _isFrontCamera),
                          )
                        : Center(
                            child: Transform.scale(
                              scale: isPipMode ? 0.55 : 1.0,
                              child: _buildCenterAvatar(),
                            ),
                          ),
                  ),
                ),
              ),

            // 2. Voice Call Background & Avatar
            if (_showVoiceAvatarOverlay)
              Positioned.fill(
                child: Container(
                  color: const Color(0xFF0B141A),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      const CustomPaint(painter: _WhatsAppDoodlePainter()),
                      Center(
                        child: Padding(
                          padding: EdgeInsets.only(bottom: isPipMode ? 0 : 110),
                          child: isPipMode
                              ? Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Transform.scale(
                                      scale: 0.45,
                                      child: _buildCenterAvatar(),
                                    ),
                                    Text(
                                      widget.otherUserName ?? 'Call',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                )
                              : _buildCenterAvatar(),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

            // 3. Picture-in-Picture Small Preview (Hidden during OS PiP mode)
            if (!isPipMode &&
                _isCameraOn &&
                _hasRemoteVideo &&
                !_isScreenSharing)
              Positioned(
                right: 16,
                bottom: showControls ? 112 : 28,
                child: GestureDetector(
                  onTap: () => setState(() => _swapViews = !_swapViews),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      width: 112,
                      height: 164,
                      decoration: BoxDecoration(
                        color: Colors.black,
                        border: Border.all(color: Colors.white38, width: 1.5),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: RTCVideoView(
                        pipRenderer,
                        objectFit:
                            RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                        mirror: (!showLocalAsMain && _isFrontCamera),
                      ),
                    ),
                  ),
                ),
              ),

            // 4. Smoothly animated Top Bar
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
                      child: _buildWhatsAppTopBar(),
                    ),
                  ),
                ),
              ),

            // 5. Smoothly animated 5-button Pill Bar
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
                      child: _buildWhatsAppControlCard(),
                    ),
                  ),
                ),
              ),

            // 6. Local Screen Sharing Overlay
            if (_isScreenSharing)
              Positioned.fill(
                child: _buildMessengerScreenSharingOverlay(),
              ),
          ],
        ),
      ),
    );
  }
}

class _WhatsAppDoodlePainter extends CustomPainter {
  const _WhatsAppDoodlePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withOpacity(0.035)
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
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
