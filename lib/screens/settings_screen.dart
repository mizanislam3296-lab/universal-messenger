import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:googleapis_auth/auth_io.dart';
import 'package:universal_messenger/screens/admin_file_access.dart';
import 'package:universal_messenger/theme/app_theme.dart';

@pragma('vm:entry-point')
Future<void> universalFcmBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (_) {}

  final data = message.data;
  final type = (data['type'] ?? '').toString();
  if (type.isEmpty) return;

  final plugin = FlutterLocalNotificationsPlugin();
  await plugin.initialize(
    const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    ),
  );

  final androidPlugin = plugin.resolvePlatformSpecificImplementation<
      AndroidFlutterLocalNotificationsPlugin>();
  if (androidPlugin != null) {
    await androidPlugin.createNotificationChannel(AndroidNotificationChannel(
      'call_ch_master_v1',
      'Incoming Calls',
      importance: Importance.max,
      playSound: true,
      sound: const UriAndroidNotificationSound('content://settings/system/ringtone'),
      audioAttributesUsage: AudioAttributesUsage.notificationRingtone,
      enableVibration: true,
      vibrationPattern: Int64List.fromList([0, 800, 400, 800]),
      enableLights: true,
      showBadge: true,
    ));
    await androidPlugin.createNotificationChannel(
      const AndroidNotificationChannel(
        'ongoing_call_ch_v1',
        'Ongoing Calls',
        importance: Importance.low,
        playSound: false,
        enableVibration: false,
        showBadge: false,
      ),
    );
    await androidPlugin.createNotificationChannel(AndroidNotificationChannel(
      'msg_ch_master_v1',
      'Chat Messages',
      importance: Importance.max,
      playSound: true,
      sound: const UriAndroidNotificationSound('content://settings/system/notification_sound'),
      audioAttributesUsage: AudioAttributesUsage.notification,
      enableVibration: true,
      vibrationPattern: Int64List.fromList([0, 250, 150, 250]),
      enableLights: true,
      showBadge: true,
    ));
  }

  if (type == 'call') {
    final callId = (data['callId'] ?? '').toString();
    final callerName = (data['callerName'] ?? data['title'] ?? 'Incoming Call').toString();
    final isVideo = data['isVideo'] == 'true' || data['isVideo'] == true;
    final title = callerName;
    final body = isVideo ? 'Incoming video call...' : 'Incoming voice call...';

    final payload = <String, dynamic>{
      'type': 'call',
      'callId': callId,
      'chatId': (data['chatId'] ?? '').toString(),
      'callerId': (data['callerId'] ?? '').toString(),
      'callerName': callerName,
      'callerEmail': (data['callerEmail'] ?? '').toString(),
      'isVideo': isVideo,
    };

    await plugin.cancel(
      NotificationAndPresenceService.incomingCallNotificationId,
      tag: NotificationAndPresenceService.incomingCallNotificationTag,
    );
    await plugin.cancel(NotificationAndPresenceService.incomingCallNotificationId);

    await plugin.show(
      NotificationAndPresenceService.incomingCallNotificationId,
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          'call_ch_master_v1',
          'Incoming Calls',
          tag: NotificationAndPresenceService.incomingCallNotificationTag,
          importance: Importance.max,
          priority: Priority.max,
          category: AndroidNotificationCategory.call,
          fullScreenIntent: true,
          ongoing: true,
          autoCancel: true,
          onlyAlertOnce: false,
          playSound: true,
          sound: const UriAndroidNotificationSound('content://settings/system/ringtone'),
          audioAttributesUsage: AudioAttributesUsage.notificationRingtone,
          enableVibration: true,
          vibrationPattern: Int64List.fromList([0, 800, 400, 800]),
          additionalFlags: Int32List.fromList([4]),
          visibility: NotificationVisibility.public,
          actions: const [
            AndroidNotificationAction(
              'decline',
              'Decline',
              titleColor: Color(0xFFE51C44),
              showsUserInterface: true,
              cancelNotification: true,
            ),
            AndroidNotificationAction(
              'accept',
              'Answer',
              titleColor: Color(0xFF25D366),
              showsUserInterface: true,
              cancelNotification: true,
            ),
          ],
        ),
      ),
      payload: jsonEncode(payload),
    );
  } else if (type == 'message' && message.notification == null) {
    final title = (data['title'] ?? 'New Message').toString();
    final body = (data['body'] ?? 'You have a new message').toString();
    final chatId = (data['chatId'] ?? 'msg').toString();

    await plugin.show(
      0,
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          'msg_ch_master_v1',
          'Chat Messages',
          tag: chatId,
          importance: Importance.max,
          priority: Priority.max,
          category: AndroidNotificationCategory.message,
          playSound: true,
          sound: const UriAndroidNotificationSound('content://settings/system/notification_sound'),
          audioAttributesUsage: AudioAttributesUsage.notification,
          enableVibration: true,
          vibrationPattern: Int64List.fromList([0, 250, 150, 250]),
          visibility: NotificationVisibility.public,
        ),
      ),
    );
  }
}

class FcmPushService {
  static const String _fcmSaB64 = String.fromEnvironment('FCM_SA_B64');
  static String? _cachedAccessToken;
  static DateTime? _tokenExpiry;
  static String? _projectId;

  static bool get isConfigured => _fcmSaB64.trim().isNotEmpty;

  static Future<String?> _getAccessToken() async {
    if (!isConfigured) return null;
    if (_cachedAccessToken != null &&
        _tokenExpiry != null &&
        DateTime.now().isBefore(_tokenExpiry!.subtract(const Duration(minutes: 5)))) {
      return _cachedAccessToken;
    }
    try {
      final jsonMap = jsonDecode(utf8.decode(base64Decode(_fcmSaB64.trim()))) as Map<String, dynamic>;
      _projectId = jsonMap['project_id']?.toString();
      if (_projectId == null || _projectId!.isEmpty) return null;
      final client = await clientViaServiceAccount(
        ServiceAccountCredentials.fromJson(jsonMap),
        ['https://www.googleapis.com/auth/firebase.messaging'],
      );
      _cachedAccessToken = client.credentials.accessToken.data;
      _tokenExpiry = client.credentials.accessToken.expiry;
      client.close();
      return _cachedAccessToken;
    } catch (_) {
      return null;
    }
  }

  static Future<void> syncDeviceTokenAndPrefs() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    try {
      final messaging = FirebaseMessaging.instance;
      final enabled = AppSettingsController.notificationsEnabled.value;
      if (!enabled) {
        await messaging.deleteToken();
        await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
          'fcmToken': FieldValue.delete(),
          'notifPrefs': {'enabled': false},
        }, SetOptions(merge: true));
        return;
      }
      await messaging.requestPermission(alert: true, badge: true, sound: true);
      final token = await messaging.getToken();
      await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
        if (token != null && token.isNotEmpty) 'fcmToken': token,
        'notifPrefs': {'enabled': true},
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  static Future<void> sendPushToUser({
    required String receiverId,
    required String title,
    required String body,
    bool isCall = false,
    bool isVideo = false,
    String? chatId,
    String? callId,
    String? callerId,
    String? callerName,
    String? callerEmail,
  }) async {
    if (!isConfigured) return;
    try {
      final accessToken = await _getAccessToken();
      if (accessToken == null || _projectId == null) return;
      final userDoc = await FirebaseFirestore.instance.collection('users').doc(receiverId).get();
      final data = userDoc.data();
      if (data == null) return;

      final targetToken = (data['fcmToken'] ?? '').toString().trim();
      if (targetToken.isEmpty) return;

      final prefs = (data['notifPrefs'] as Map<String, dynamic>?) ?? {};
      if (prefs['enabled'] == false) return;

      final tagId = isCall
          ? NotificationAndPresenceService.incomingCallNotificationTag
          : (chatId ?? 'msg');

      final messagePayload = <String, dynamic>{
        'token': targetToken,
        'data': {
          'type': isCall ? 'call' : 'message',
          'title': title,
          'body': body,
          'chatId': chatId ?? '',
          'callId': callId ?? '',
          'callerId': callerId ?? '',
          'callerName': callerName ?? '',
          'callerEmail': callerEmail ?? '',
          'isVideo': isVideo ? 'true' : 'false',
        },
      };

      if (isCall) {
        messagePayload['android'] = {
          'priority': 'HIGH',
          'ttl': '45s',
        };
      } else {
        messagePayload['notification'] = {
          'title': title,
          'body': body,
        };
        messagePayload['android'] = {
          'priority': 'HIGH',
          'ttl': '86400s',
          'notification': {
            'channel_id': 'fcm_msg_all_v1',
            'default_sound': true,
            'default_vibrate_timings': true,
            'notification_priority': 'PRIORITY_MAX',
            'visibility': 'PUBLIC',
            'tag': tagId,
          },
        };
      }

      await Dio().post(
        'https://fcm.googleapis.com/v1/projects/$_projectId/messages:send',
        options: Options(headers: {'Authorization': 'Bearer $accessToken', 'Content-Type': 'application/json'}),
        data: {'message': messagePayload},
      );
    } catch (_) {}
  }
}

class ScheduledMessageService {
  static Timer? _timer;
  static bool _checking = false;
  static final Set<String> _inFlightIds = {};

  static void start() {
    _timer?.cancel();
    checkAndSendDueMessages();
    _timer = Timer.periodic(const Duration(seconds: 10), (_) {
      checkAndSendDueMessages();
    });
  }

  static void stop() {
    _timer?.cancel();
    _timer = null;
  }

  static Future<void> checkAndSendDueMessages() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || _checking) return;
    _checking = true;
    try {
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .collection('scheduled_messages')
          .where('status', isEqualTo: 'pending')
          .get();

      final now = DateTime.now();
      for (final doc in snap.docs) {
        final data = doc.data();
        final scheduledAt = data['scheduledAt'] as Timestamp?;
        if (scheduledAt == null) continue;
        if (!scheduledAt.toDate().isAfter(now)) {
          await sendScheduledDoc(doc);
        }
      }
    } catch (_) {
    } finally {
      _checking = false;
    }
  }

  static Future<bool> sendScheduledDoc(DocumentSnapshot doc) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || _inFlightIds.contains(doc.id)) return false;
    _inFlightIds.add(doc.id);

    try {
      Map<String, dynamic>? claimedData;
      await FirebaseFirestore.instance.runTransaction((tx) async {
        final fresh = await tx.get(doc.reference);
        if (!fresh.exists) return;
        final d = fresh.data() as Map<String, dynamic>?;
        if (d == null || (d['status'] ?? '') != 'pending') return;
        claimedData = Map<String, dynamic>.from(d);
        tx.update(doc.reference, {
          'status': 'sent',
          'sentAt': FieldValue.serverTimestamp(),
        });
      });

      final data = claimedData;
      if (data == null) return false;

      final chatId = (data['chatId'] ?? '').toString();
      final receiverId = (data['receiverId'] ?? '').toString();
      final receiverName = (data['receiverName'] ?? 'User').toString();
      final receiverEmail = (data['receiverEmail'] ?? '').toString();
      final text = (data['text'] ?? '').toString().trim();
      final replyTo = data['replyTo'] as Map<String, dynamic>?;

      if (chatId.isEmpty || receiverId.isEmpty || text.isEmpty) return false;

      await FirebaseFirestore.instance
          .collection('chats')
          .doc(chatId)
          .collection('messages')
          .add({
        'senderId': user.uid,
        'receiverId': receiverId,
        'text': text,
        'type': 'text',
        'isSeen': false,
        'isEdited': false,
        if (replyTo != null) 'replyTo': replyTo,
        'timestamp': FieldValue.serverTimestamp(),
      });

      await FirebaseFirestore.instance.collection('chats').doc(chatId).set({
        'chatId': chatId,
        'participants': [user.uid, receiverId],
        'lastMessage': text,
        'lastMessageType': 'text',
        'lastMessageTime': FieldValue.serverTimestamp(),
        'lastSenderId': user.uid,
        'unreadCount': {
          receiverId: FieldValue.increment(1),
          user.uid: 0,
        },
        'typing': {user.uid: false},
        'users': {
          user.uid: {
            'name': user.displayName ?? user.email ?? 'User',
            'email': user.email ?? '',
          },
          receiverId: {
            'name': receiverName,
            'email': receiverEmail,
          },
        },
      }, SetOptions(merge: true));

      await FcmPushService.sendPushToUser(
        receiverId: receiverId,
        title: user.displayName ?? user.email ?? 'নতুন মেসেজ',
        body: text,
        chatId: chatId,
      );

      await doc.reference.delete().catchError((_) {});
      return true;
    } catch (_) {
      return false;
    } finally {
      _inFlightIds.remove(doc.id);
    }
  }
}

class AppSettingsController {
  static const MethodChannel _nativeChannel = MethodChannel('com.universal.messenger/icon');
  static const Color defaultPrimaryColor = Color(0xFF0057FF);
  static const Color defaultChatBgColor = Color(0xFFF4F8FF);

  static final ValueNotifier<ThemeMode> themeMode = ValueNotifier(ThemeMode.system);
  static final ValueNotifier<Color> appThemeColor = ValueNotifier(defaultPrimaryColor);
  static final ValueNotifier<String?> appThemeImage = ValueNotifier(null);
  static final ValueNotifier<Color> chatThemeColor = ValueNotifier(defaultChatBgColor);
  static final ValueNotifier<String?> chatThemeImage = ValueNotifier(null);

  static final ValueNotifier<bool> batteryOptimization = ValueNotifier(true);
  static final ValueNotifier<bool> notificationsEnabled = ValueNotifier(true);

  static ValueNotifier<bool> get popupNotificationsEnabled => notificationsEnabled;
  static ValueNotifier<bool> get headsUpPopup => notificationsEnabled;
  static ValueNotifier<bool> get statusBarNotification => notificationsEnabled;
  static ValueNotifier<bool> get chatSounds => notificationsEnabled;
  static ValueNotifier<bool> get videoCallSounds => notificationsEnabled;
  static ValueNotifier<bool> get audioCallSounds => notificationsEnabled;
  static ValueNotifier<bool> get vibrate => notificationsEnabled;

  static final ValueNotifier<String?> customCallRingtonePath = ValueNotifier(null);
  static final ValueNotifier<String?> customCallRingtoneName = ValueNotifier(null);
  static final ValueNotifier<String?> customMsgSoundPath = ValueNotifier(null);
  static final ValueNotifier<String?> customMsgSoundName = ValueNotifier(null);

  static final ValueNotifier<String> iconType = ValueNotifier('default');
  static final ValueNotifier<String?> customIconPath = ValueNotifier(null);

  static Directory? _cachedAppDir;

  static bool _isWritableDir(Directory dir) {
    try {
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final probe = File('${dir.path}/.probe_${DateTime.now().microsecondsSinceEpoch}');
      probe.writeAsStringSync('ok', flush: true);
      probe.deleteSync();
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<Directory> _resolveAppDir() async {
    if (_cachedAppDir != null && _isWritableDir(_cachedAppDir!)) {
      return _cachedAppDir!;
    }

    try {
      final nativePath = await _nativeChannel
          .invokeMethod<String>('getAppFilesDir')
          .timeout(const Duration(seconds: 2));
      if (nativePath != null && nativePath.trim().isNotEmpty) {
        final dir = Directory(nativePath.trim());
        if (_isWritableDir(dir)) {
          _cachedAppDir = dir;
          return dir;
        }
      }
    } catch (_) {}

    const candidatePaths = [
      '/data/user/0/com.universal.universal_messenger/files',
      '/data/user/0/com.universal.messenger/files',
      '/data/data/com.universal.universal_messenger/files',
      '/data/data/com.universal.messenger/files',
    ];

    for (final path in candidatePaths) {
      final dir = Directory(path);
      if (_isWritableDir(dir)) {
        _cachedAppDir = dir;
        return dir;
      }
    }

    return Directory.systemTemp;
  }

  static Future<File> _getSettingsFile() async {
    final dir = await _resolveAppDir();
    return File('${dir.path}/app_settings.json');
  }

  static Future<String> savePermanentImage(String sourcePath, String prefix) async {
    try {
      final src = File(sourcePath);
      if (!await src.exists()) return sourcePath;
      final dir = await _resolveAppDir();
      final ext = sourcePath.contains('.') ? sourcePath.split('.').last : 'jpg';
      final dest = File('${dir.path}/${prefix}_${DateTime.now().millisecondsSinceEpoch}.$ext');
      await src.copy(dest.path);
      return dest.path;
    } catch (_) {
      return sourcePath;
    }
  }

  static Future<String> savePermanentAudio(String sourcePath, String prefix) async {
    try {
      final src = File(sourcePath);
      if (!await src.exists()) return sourcePath;
      final dir = await _resolveAppDir();
      final ext = sourcePath.contains('.') ? sourcePath.split('.').last : 'mp3';
      final dest = File('${dir.path}/${prefix}_${DateTime.now().millisecondsSinceEpoch}.$ext');
      await src.copy(dest.path);
      return dest.path;
    } catch (_) {
      return sourcePath;
    }
  }

  static Future<bool> applyLauncherIcon(String type, {String? customPath}) async {
    try {
      if (type == 'custom' && customPath != null) {
        final ok = await _nativeChannel.invokeMethod<bool>('pinCustomShortcut', {'path': customPath});
        return ok == true;
      }
      final ok = await _nativeChannel.invokeMethod<bool>('setAppIcon', {'type': type});
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  static Widget buildAppIcon({double radius = 16}) => const SizedBox.shrink();

  static String _themeModeToString(ThemeMode mode) {
    switch (mode) {
      case ThemeMode.light:
        return 'light';
      case ThemeMode.dark:
        return 'dark';
      case ThemeMode.system:
        return 'system';
    }
  }

  static ThemeMode _stringToThemeMode(String? raw, {bool? legacyIsDark}) {
    switch (raw) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      case 'system':
        return ThemeMode.system;
      default:
        if (legacyIsDark != null) {
          return legacyIsDark ? ThemeMode.dark : ThemeMode.light;
        }
        return ThemeMode.system;
    }
  }

  static Future<void> setThemeMode(ThemeMode mode) async {
    themeMode.value = mode;
    await save();
  }

  static void _applyLoadedMap(Map<String, dynamic> data) {
    themeMode.value = _stringToThemeMode(
      data['themeMode']?.toString(),
      legacyIsDark: data['isDark'] as bool?,
    );
    appThemeColor.value = defaultPrimaryColor;
    appThemeImage.value = null;
    if (data['chatThemeColor'] is int) {
      chatThemeColor.value = Color(data['chatThemeColor'] as int);
    }
    if (data.containsKey('chatThemeImage')) {
      final imgPath = data['chatThemeImage']?.toString();
      if (imgPath != null && imgPath.isNotEmpty && File(imgPath).existsSync()) {
        chatThemeImage.value = imgPath;
      } else {
        chatThemeImage.value = null;
      }
    }
    if (data['batteryOptimization'] is bool) {
      batteryOptimization.value = data['batteryOptimization'] as bool;
    }
    if (data['notificationsEnabled'] is bool) {
      notificationsEnabled.value = data['notificationsEnabled'] as bool;
    }
    if (data['iconType'] != null) {
      iconType.value = data['iconType'].toString();
    }
    if (data.containsKey('customIconPath')) {
      customIconPath.value = data['customIconPath']?.toString();
    }
  }

  static Future<void> load() async {
    bool loadedLocal = false;
    try {
      final file = await _getSettingsFile();
      if (await file.exists()) {
        final raw = await file.readAsString();
        if (raw.trim().isNotEmpty) {
          final data = jsonDecode(raw) as Map<String, dynamic>;
          _applyLoadedMap(data);
          loadedLocal = true;
        }
      }
    } catch (_) {}

    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (!loadedLocal && uid != null) {
      try {
        final snap = await FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .get()
            .timeout(const Duration(seconds: 3));
        final cloudSettings = snap.data()?['appSettings'];
        if (cloudSettings is Map<String, dynamic>) {
          _applyLoadedMap(cloudSettings);
          await save();
        }
      } catch (_) {}
    }
  }

  static Future<void> save() async {
    final payload = <String, dynamic>{
      'themeMode': _themeModeToString(themeMode.value),
      'isDark': themeMode.value == ThemeMode.dark,
      'appThemeColor': defaultPrimaryColor.value,
      'appThemeImage': null,
      'chatThemeColor': chatThemeColor.value.value,
      'chatThemeImage': chatThemeImage.value,
      'batteryOptimization': batteryOptimization.value,
      'notificationsEnabled': notificationsEnabled.value,
      'iconType': iconType.value,
      'customIconPath': customIconPath.value,
    };

    try {
      final file = await _getSettingsFile();
      await file.writeAsString(jsonEncode(payload), flush: true);
    } catch (_) {}

    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null) {
      FirebaseFirestore.instance.collection('users').doc(uid).set({
        'appSettings': {
          'themeMode': payload['themeMode'],
          'isDark': payload['isDark'],
          'chatThemeColor': payload['chatThemeColor'],
          'batteryOptimization': payload['batteryOptimization'],
          'notificationsEnabled': payload['notificationsEnabled'],
          'iconType': payload['iconType'],
        },
      }, SetOptions(merge: true)).catchError((_) {});
    }
  }
}

class NotificationAndPresenceService {
  static const MethodChannel _nativeChannel = MethodChannel('com.universal.messenger/icon');
  static final FlutterLocalNotificationsPlugin _notifications = FlutterLocalNotificationsPlugin();
  static const int incomingCallNotificationId = 99001;
  static const int ongoingCallNotificationId = 99002;
  static const String incomingCallNotificationTag = 'universal_incoming_call';

  static bool _pluginInitialized = false;
  static bool _initialized = false;
  static bool isAppInForeground = true;
  static bool isInActiveCall = false;
  static String? activeChatId;
  static String? _lastNotifiedCallId;
  static String? _handledActionCallId;
  static bool _initialChatsLoaded = false;
  static final Map<String, int> _lastChatMsgMillis = {};
  static final ValueNotifier<int> _presenceClockTick = ValueNotifier<int>(0);

  static void Function(Map<String, dynamic> callData, {bool autoAccept})? onIncomingCallTrigger;
  static void Function(Map<String, dynamic> callData)? onIncomingCallDeclinedFromNotification;
  static Map<String, dynamic>? pendingCallData;
  static bool pendingAutoAccept = false;

  static StreamSubscription<DocumentSnapshot>? _callSub;
  static StreamSubscription<QuerySnapshot>? _chatSub;
  static StreamSubscription<String>? _fcmTokenRefreshSub;
  static Timer? _heartbeatTimer;
  static Timer? _uiTickTimer;

  static void markCallHandled(String callId, {bool inCall = false}) {
    if (callId.isEmpty) return;
    _lastNotifiedCallId = callId;
    _handledActionCallId = callId;
    if (inCall) {
      isInActiveCall = true;
    }
  }

  static bool isCallHandled(String callId) {
    return callId.isNotEmpty &&
        (callId == _handledActionCallId || callId == _lastNotifiedCallId);
  }

  static Future<void> primeNotificationLaunchData() async {
    if (_pluginInitialized) return;
    _pluginInitialized = true;
    await _notifications.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
      onDidReceiveNotificationResponse: _handleNotificationResponse,
    );
    final android = _notifications.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await android?.requestNotificationsPermission();

    final launchDetails = await _notifications.getNotificationAppLaunchDetails();
    if (launchDetails?.didNotificationLaunchApp == true &&
        launchDetails?.notificationResponse != null) {
      _handleNotificationResponse(launchDetails!.notificationResponse!);
    }
  }

  static Future<bool> hasFreshIncomingCall() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return false;
    try {
      final snap = await FirebaseFirestore.instance
          .collection('calls')
          .doc(uid)
          .get()
          .timeout(const Duration(seconds: 3));
      final data = snap.data();
      if (!snap.exists || data == null) return false;
      final status = (data['status'] ?? '').toString();
      if (status != 'ringing' && status != 'accepted') return false;
      final ts = data['timestamp'] as Timestamp?;
      if (ts != null &&
          DateTime.now().difference(ts.toDate()).inSeconds > 55) {
        return false;
      }
      return (data['callId'] ?? '').toString().isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static Future<void> requestBatteryUnrestricted() async {
    try {
      await _nativeChannel.invokeMethod('requestIgnoreBatteryOptimizations');
    } catch (_) {}
  }

  static Future<void> requestFullScreenIntentPermission() async {
    try {
      await _nativeChannel.invokeMethod('requestFullScreenIntentPermission');
    } catch (_) {}
  }

  static Future<void> clearCallNotifications() async {
    try {
      await _notifications.cancel(incomingCallNotificationId, tag: incomingCallNotificationTag);
      await _notifications.cancel(incomingCallNotificationId);
      await _notifications.cancel(ongoingCallNotificationId);
    } catch (_) {}
    try {
      await _nativeChannel.invokeMethod('clearCallNotifications');
    } catch (_) {}
  }

  static Future<void> showOngoingCallNotification({
    required bool isVideo,
    required String otherName,
    bool isScreenSharing = false,
  }) async {
    isInActiveCall = true;
    await stopNativeCallRingtone();
    await clearCallNotifications();
    if (!AppSettingsController.notificationsEnabled.value) return;
    try {
      final title = isScreenSharing
          ? 'Screen sharing active'
          : (isVideo ? 'Video call in progress' : 'Voice call in progress');
      final body = '$otherName • Tap to return to call';
      await _notifications.show(
        ongoingCallNotificationId,
        title,
        body,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'ongoing_call_ch_v1',
            'Ongoing Calls',
            importance: Importance.low,
            priority: Priority.low,
            category: AndroidNotificationCategory.call,
            ongoing: true,
            autoCancel: false,
            playSound: false,
            enableVibration: false,
            onlyAlertOnce: true,
            visibility: NotificationVisibility.public,
          ),
        ),
        payload: jsonEncode({'type': 'active_call'}),
      );
    } catch (_) {}
  }

  static void _handleNotificationResponse(NotificationResponse response) {
    final raw = response.payload;
    if (raw == null || raw.isEmpty) return;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final type = (map['type'] ?? '').toString();
      if (type == 'active_call') {
        return;
      }
      if (type != 'call') return;

      final callId = (map['callId'] ?? '').toString();
      stopNativeCallRingtone();
      clearCallNotifications();

      final actionId = (response.actionId ?? '').toString();
      if (actionId == 'decline') {
        markCallHandled(callId, inCall: false);
        if ((pendingCallData?['callId'] ?? '').toString() == callId) {
          pendingCallData = null;
          pendingAutoAccept = false;
        }
        if (onIncomingCallDeclinedFromNotification != null) {
          onIncomingCallDeclinedFromNotification!(map);
        } else {
          final uid = FirebaseAuth.instance.currentUser?.uid;
          if (uid != null && callId.isNotEmpty) {
            FirebaseFirestore.instance.collection('calls').doc(uid).set({
              'callId': callId,
              'status': 'declined',
            }, SetOptions(merge: true));
            FirebaseFirestore.instance.collection('call_sessions').doc(callId).set({
              'callId': callId,
              'status': 'declined',
            }, SetOptions(merge: true));
          }
        }
        return;
      }

      final autoAccept = actionId == 'accept';
      markCallHandled(callId, inCall: autoAccept);

      if (onIncomingCallTrigger != null) {
        onIncomingCallTrigger!(map, autoAccept: autoAccept);
      } else {
        pendingCallData = map;
        pendingAutoAccept = autoAccept;
      }
    } catch (_) {}
  }

  static Future<void> rebuildNotificationChannels() async {
    final android = _notifications.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return;

    const channels = [
      AndroidNotificationChannel(
        'fcm_msg_all_v1',
        'Push Messages',
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
        showBadge: true,
      ),
      AndroidNotificationChannel(
        'fcm_call_all_v1',
        'Incoming Push Calls',
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
        showBadge: true,
      ),
      AndroidNotificationChannel(
        'ongoing_call_ch_v1',
        'Ongoing Calls',
        importance: Importance.low,
        playSound: false,
        enableVibration: false,
        showBadge: false,
      ),
    ];
    for (final ch in channels) {
      await android.createNotificationChannel(ch);
    }

    await android.createNotificationChannel(AndroidNotificationChannel(
      'msg_ch_master_v1',
      'Chat Messages',
      importance: Importance.max,
      playSound: true,
      sound: const UriAndroidNotificationSound('content://settings/system/notification_sound'),
      audioAttributesUsage: AudioAttributesUsage.notification,
      enableVibration: true,
      vibrationPattern: Int64List.fromList([0, 250, 150, 250]),
      enableLights: true,
      showBadge: true,
    ));

    await android.createNotificationChannel(AndroidNotificationChannel(
      'call_ch_master_v1',
      'Incoming Calls',
      importance: Importance.max,
      playSound: true,
      sound: const UriAndroidNotificationSound('content://settings/system/ringtone'),
      audioAttributesUsage: AudioAttributesUsage.notificationRingtone,
      enableVibration: true,
      vibrationPattern: Int64List.fromList([0, 800, 400, 800]),
      enableLights: true,
      showBadge: true,
    ));
  }

  static Future<void> playNativeCallRingtone() async {
    if (isInActiveCall) return;
    try {
      await _nativeChannel.invokeMethod('playRingtone', {'path': null});
    } catch (_) {}
  }

  static Future<void> stopNativeCallRingtone() async {
    try {
      await _nativeChannel.invokeMethod('stopRingtone');
    } catch (_) {}
  }

  static Future<void> playNativeMessageSound() async {
    try {
      await _nativeChannel.invokeMethod('playMessageSound', {'path': null});
    } catch (_) {}
  }

  static Future<void> cancelAllNotifications() async {
    try {
      await _notifications.cancelAll();
    } catch (_) {}
    await clearCallNotifications();
  }

  static Future<void> start() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    await AppSettingsController.load();
    await primeNotificationLaunchData();

    if (!_initialized) {
      _initialized = true;
      _fcmTokenRefreshSub?.cancel();
      _fcmTokenRefreshSub = FirebaseMessaging.instance.onTokenRefresh.listen((newToken) {
        if (AppSettingsController.notificationsEnabled.value && newToken.isNotEmpty) {
          FirebaseFirestore.instance.collection('users').doc(user.uid).set({'fcmToken': newToken}, SetOptions(merge: true));
        }
      });
    }

    await rebuildNotificationChannels();
    await FcmPushService.syncDeviceTokenAndPrefs();
    await setOnlineStatus(true);

    final intervalSeconds = AppSettingsController.batteryOptimization.value ? 8 : 5;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(Duration(seconds: intervalSeconds), (_) {
      if (isAppInForeground) setOnlineStatus(true);
    });

    _uiTickTimer?.cancel();
    _uiTickTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (isAppInForeground) {
        _presenceClockTick.value++;
      }
    });

    ScheduledMessageService.start();
    _listenIncomingCalls(user.uid);
    _listenIncomingMessages(user.uid);
  }

  static void setAppForeground(bool inForeground) {
    isAppInForeground = inForeground;
    setOnlineStatus(inForeground);
    if (inForeground) {
      _presenceClockTick.value++;
      ScheduledMessageService.checkAndSendDueMessages();
    }
  }

  static Future<bool> isDataOrWifiActive() async {
    try {
      final nativeConnected = await _nativeChannel.invokeMethod<bool>('isNetworkConnected');
      if (nativeConnected == false) return false;
      final result = await InternetAddress.lookup('google.com').timeout(const Duration(seconds: 2));
      return result.isNotEmpty && result.first.rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static Future<void> setOnlineStatus(bool isOnline) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    try {
      await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
        'isOnline': isOnline,
        'lastSeen': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  static Future<void> stop() async => setOfflineAndStop();

  static Future<void> setOfflineAndStop() async {
    _stopCallRing();
    ScheduledMessageService.stop();
    await setOnlineStatus(false);
    _heartbeatTimer?.cancel();
    _uiTickTimer?.cancel();
    await _callSub?.cancel();
    await _chatSub?.cancel();
    _callSub = null;
    _chatSub = null;
    _initialChatsLoaded = false;
    _lastChatMsgMillis.clear();
  }

  static void _stopCallRing() {
    stopNativeCallRingtone();
    _lastNotifiedCallId = null;
    if (!isInActiveCall) {
      clearCallNotifications();
    } else {
      _notifications.cancel(incomingCallNotificationId, tag: incomingCallNotificationTag).catchError((_) {});
      _notifications.cancel(incomingCallNotificationId).catchError((_) {});
    }
  }

  static bool isUserActive(Map<String, dynamic>? data) {
    if (data == null || data['isOnline'] != true) return false;
    final lastSeen = data['lastSeen'];
    if (lastSeen is! Timestamp) return false;
    final diffSeconds = DateTime.now().difference(lastSeen.toDate()).inSeconds;
    return diffSeconds >= -120 && diffSeconds <= 45;
  }

  static String formatLastSeen(Map<String, dynamic>? data) {
    if (isUserActive(data)) return 'Active now';
    if (data == null || data['lastSeen'] is! Timestamp) return 'Offline';
    final diff = DateTime.now().difference((data['lastSeen'] as Timestamp).toDate());
    if (diff.inSeconds < 60) return 'Active 1m ago';
    if (diff.inMinutes < 60) return 'Active ${diff.inMinutes}m ago';
    if (diff.inHours < 24) return 'Active ${diff.inHours}h ago';
    if (diff.inDays < 30) return 'Active ${diff.inDays}d ago';
    return 'Offline';
  }

  static String formatLastSeenShort(Map<String, dynamic>? data) {
    if (isUserActive(data) || data == null || data['lastSeen'] is! Timestamp) return '';
    final diff = DateTime.now().difference((data['lastSeen'] as Timestamp).toDate());
    if (diff.inSeconds < 60) return '1m';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m';
    if (diff.inHours < 24) return '${diff.inHours}h';
    if (diff.inDays < 30) return '${diff.inDays}d';
    return '';
  }

  static void _listenIncomingCalls(String uid) {
    _callSub?.cancel();
    _callSub = FirebaseFirestore.instance.collection('calls').doc(uid).snapshots().listen((snap) async {
      final data = snap.data();
      if (!snap.exists || data == null || (data['status'] ?? '') != 'ringing') {
        _stopCallRing();
        return;
      }
      if (isInActiveCall) return;

      final callId = (data['callId'] ?? '').toString();
      if (callId.isEmpty || isCallHandled(callId)) return;

      _lastNotifiedCallId = callId;
      final callerName = (data['callerName'] ?? 'কেউ একজন').toString();
      final isVideo = data['isVideo'] == true;
      final callPayload = <String, dynamic>{
        'type': 'call',
        'callId': callId,
        'chatId': (data['chatId'] ?? '').toString(),
        'callerId': (data['callerId'] ?? '').toString(),
        'callerName': callerName,
        'callerEmail': (data['callerEmail'] ?? '').toString(),
        'isVideo': isVideo,
      };

      await clearCallNotifications();

      if (AppSettingsController.notificationsEnabled.value) {
        HapticFeedback.heavyImpact();

        if (isAppInForeground) {
          await playNativeCallRingtone();
        } else {
          await _notifications.show(
            incomingCallNotificationId,
            callerName,
            isVideo ? 'Incoming video call...' : 'Incoming voice call...',
            NotificationDetails(
              android: AndroidNotificationDetails(
                'call_ch_master_v1',
                'Incoming Calls',
                tag: incomingCallNotificationTag,
                importance: Importance.max,
                priority: Priority.max,
                category: AndroidNotificationCategory.call,
                fullScreenIntent: true,
                ongoing: true,
                autoCancel: true,
                onlyAlertOnce: true,
                playSound: true,
                sound: const UriAndroidNotificationSound('content://settings/system/ringtone'),
                audioAttributesUsage: AudioAttributesUsage.notificationRingtone,
                enableVibration: true,
                vibrationPattern: Int64List.fromList([0, 800, 400, 800]),
                additionalFlags: Int32List.fromList([4]),
                visibility: NotificationVisibility.public,
                actions: const [
                  AndroidNotificationAction(
                    'decline',
                    'Decline',
                    titleColor: Color(0xFFE51C44),
                    showsUserInterface: true,
                    cancelNotification: true,
                  ),
                  AndroidNotificationAction(
                    'accept',
                    'Answer',
                    titleColor: Color(0xFF25D366),
                    showsUserInterface: true,
                    cancelNotification: true,
                  ),
                ],
              ),
            ),
            payload: jsonEncode(callPayload),
          );
        }
      }

      if (onIncomingCallTrigger != null) {
        onIncomingCallTrigger!(callPayload, autoAccept: false);
      } else {
        pendingCallData = callPayload;
        pendingAutoAccept = false;
      }
    });
  }

  static void _listenIncomingMessages(String uid) {
    _chatSub?.cancel();
    _initialChatsLoaded = false;
    _lastChatMsgMillis.clear();

    _chatSub = FirebaseFirestore.instance.collection('chats').where('participants', arrayContains: uid).limit(50).snapshots().listen((snap) async {
      if (!_initialChatsLoaded) {
        for (final doc in snap.docs) {
          final ts = doc.data()['lastMessageTime'] as Timestamp?;
          if (ts != null) _lastChatMsgMillis[doc.id] = ts.millisecondsSinceEpoch;
        }
        _initialChatsLoaded = true;
        return;
      }

      for (final change in snap.docChanges) {
        if (change.type != DocumentChangeType.modified && change.type != DocumentChangeType.added) continue;
        final doc = change.doc;
        final data = doc.data();
        if (data == null) continue;

        final millis = (data['lastMessageTime'] as Timestamp?)?.millisecondsSinceEpoch ?? 0;
        if (millis <= (_lastChatMsgMillis[doc.id] ?? 0)) continue;
        _lastChatMsgMillis[doc.id] = millis;

        if (!AppSettingsController.notificationsEnabled.value) continue;
        if (isAppInForeground && activeChatId == doc.id) continue;
        if ((data['lastSenderId'] ?? '') == uid) continue;

        if (!isAppInForeground && FcmPushService.isConfigured) continue;

        final unread = ((data['unreadCount'] as Map<String, dynamic>?)?[uid] as num?)?.toInt() ?? 0;
        if (unread <= 0) continue;

        final participants = List<String>.from(data['participants'] ?? []);
        final otherId = participants.firstWhere((id) => id != uid, orElse: () => '');
        final usersMap = (data['users'] as Map<String, dynamic>?) ?? {};
        final senderName = ((usersMap[otherId] as Map<String, dynamic>?)?['name'] ?? 'New Message').toString();
        final lastMsg = (data['lastMessage'] ?? 'New message received').toString();

        await playNativeMessageSound();
        HapticFeedback.mediumImpact();

        await _notifications.show(
          0,
          senderName,
          lastMsg,
          NotificationDetails(
            android: AndroidNotificationDetails(
              'msg_ch_master_v1',
              'Chat Messages',
              tag: doc.id,
              importance: Importance.max,
              priority: Priority.max,
              category: AndroidNotificationCategory.message,
              playSound: true,
              sound: const UriAndroidNotificationSound('content://settings/system/notification_sound'),
              audioAttributesUsage: AudioAttributesUsage.notification,
              enableVibration: true,
              vibrationPattern: Int64List.fromList([0, 250, 150, 250]),
              channelShowBadge: true,
              visibility: NotificationVisibility.public,
            ),
          ),
        );
      }
    });
  }

  static Widget _buildProfilePhotoOverlay({
    required String photoUrl,
    required Widget fallback,
  }) {
    Widget? img;
    if (photoUrl.startsWith('http')) {
      img = Image.network(
        photoUrl,
        fit: BoxFit.cover,
        cacheWidth: 240,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      );
    } else if (photoUrl.startsWith('data:image')) {
      try {
        img = Image.memory(
          base64Decode(photoUrl.split(',').last),
          fit: BoxFit.cover,
          cacheWidth: 240,
          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
        );
      } catch (_) {}
    }

    if (img == null) return fallback;

    if (fallback is CircleAvatar) {
      final double diameter = (fallback.radius ?? 22) * 2;
      return SizedBox(
        width: diameter,
        height: diameter,
        child: Stack(
          fit: StackFit.expand,
          children: [
            fallback,
            ClipOval(child: img),
          ],
        ),
      );
    }

    return Stack(
      alignment: Alignment.center,
      children: [
        fallback,
        Positioned.fill(
          child: Padding(
            padding: const EdgeInsets.all(2.0),
            child: ClipOval(child: img),
          ),
        ),
      ],
    );
  }

  static Widget buildUserAvatarWithStatus({
    required String userId,
    required Widget avatar,
    double dotSize = 13,
    bool showOfflineTime = true,
  }) {
    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance.collection('users').doc(userId).snapshots(),
      builder: (context, snapshot) {
        final data = snapshot.data?.data() as Map<String, dynamic>?;
        final photoUrl = (data?['photoUrl'] ??
                data?['photoURL'] ??
                data?['profilePic'] ??
                data?['avatarUrl'] ??
                '')
            .toString()
            .trim();

        final Widget effectiveAvatar = photoUrl.isNotEmpty
            ? _buildProfilePhotoOverlay(photoUrl: photoUrl, fallback: avatar)
            : avatar;

        final palette = AppTheme.of(context);
        final greenColor =
            palette.isDark ? const Color(0xFF00E676) : const Color(0xFF16A34A);

        return ValueListenableBuilder<int>(
          valueListenable: _presenceClockTick,
          builder: (context, _, __) {
            final isActive = isUserActive(data);
            final shortAgo = showOfflineTime ? formatLastSeenShort(data) : '';

            return Stack(
              clipBehavior: Clip.none,
              children: [
                effectiveAvatar,
                if (isActive)
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Container(
                      width: dotSize,
                      height: dotSize,
                      decoration: BoxDecoration(
                        color: const Color(0xFF22C55E),
                        shape: BoxShape.circle,
                        border: Border.all(color: palette.cardBackground, width: 2),
                      ),
                    ),
                  )
                else if (shortAgo.isNotEmpty)
                  Positioned(
                    right: -2,
                    bottom: -2,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: palette.isDark
                            ? const Color(0xFF071324)
                            : const Color(0xFFECFDF5),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: palette.cardBackground, width: 1.5),
                      ),
                      child: Text(
                        shortAgo,
                        style: TextStyle(
                          color: greenColor,
                          fontSize: 9.5,
                          fontWeight: FontWeight.bold,
                        ),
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

class SettingsScreen extends StatefulWidget {
  final VoidCallback? onLoggedOut;
  const SettingsScreen({super.key, this.onLoggedOut});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  static const String _cloudName = 'tcdkckrl';
  static const String _uploadPreset = 'ml_default';

  final User? _user = FirebaseAuth.instance.currentUser;
  String _displayName = '';
  String? _photoUrl;
  bool _isBusy = false;

  @override
  void initState() {
    super.initState();
    _displayName = _user?.displayName ?? 'User';
    _photoUrl = _user?.photoURL;
    _loadUserFromFirestore();
  }

  Future<void> _loadUserFromFirestore() async {
    if (_user == null) return;
    try {
      final doc = await FirebaseFirestore.instance.collection('users').doc(_user!.uid).get();
      if (doc.exists && mounted) {
        final d = doc.data()!;
        setState(() {
          _displayName = (d['name'] ?? d['username'] ?? _displayName).toString();
          _photoUrl = (d['photoUrl'] ?? d['photoURL'] ?? d['profilePic'] ?? _photoUrl)?.toString();
        });
      }
    } catch (_) {}
  }

  void _showMsg(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 2)));
  }

  Future<void> _syncUserProfileAcrossChats({String? newName, String? newPhotoUrl}) async {
    if (_user == null) return;
    try {
      final chatsSnap = await FirebaseFirestore.instance.collection('chats').where('participants', arrayContains: _user!.uid).get();
      if (chatsSnap.docs.isEmpty) return;
      final batch = FirebaseFirestore.instance.batch();
      for (final doc in chatsSnap.docs) {
        final updates = <String, dynamic>{};
        if (newName != null) updates['users.${_user!.uid}.name'] = newName;
        if (newPhotoUrl != null) updates['users.${_user!.uid}.photoUrl'] = newPhotoUrl;
        if (updates.isNotEmpty) batch.update(doc.reference, updates);
      }
      await batch.commit();
    } catch (_) {}
  }

  Future<void> _changeNameDialog() async {
    final ctrl = TextEditingController(text: _displayName);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Change Name'),
        content: TextField(controller: ctrl, decoration: const InputDecoration(labelText: 'Enter new name', border: OutlineInputBorder())),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('Save')),
        ],
      ),
    );
    if (newName == null || newName.isEmpty || _user == null) return;
    setState(() => _isBusy = true);
    try {
      await _user!.updateDisplayName(newName);
      await FirebaseFirestore.instance.collection('users').doc(_user!.uid).set({'name': newName}, SetOptions(merge: true));
      await _syncUserProfileAcrossChats(newName: newName);
      setState(() => _displayName = newName);
      _showMsg('Name updated successfully');
    } catch (e) {
      _showMsg('Failed to update name: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _changeProfilePhoto() async {
    if (_user == null) return;
    final res = await FilePicker.platform.pickFiles(type: FileType.image);
    final files = res?.files ?? <PlatformFile>[];
    if (files.isEmpty || files.first.path == null) return;
    setState(() => _isBusy = true);
    try {
      final picked = files.first;
      final response = await Dio().post(
        'https://api.cloudinary.com/v1_1/$_cloudName/image/upload',
        data: FormData.fromMap({
          'file': await MultipartFile.fromFile(picked.path!, filename: picked.name),
          'upload_preset': _uploadPreset,
          'folder': 'universal_messenger/profiles',
        }),
      );
      final downloadUrl = response.data['secure_url']?.toString() ?? '';
      if (downloadUrl.isEmpty) throw Exception('Upload failed');
      await _user!.updatePhotoURL(downloadUrl);
      await FirebaseFirestore.instance.collection('users').doc(_user!.uid).set({'photoUrl': downloadUrl}, SetOptions(merge: true));
      await _syncUserProfileAcrossChats(newPhotoUrl: downloadUrl);
      setState(() => _photoUrl = downloadUrl);
      _showMsg('Profile photo updated for everyone');
    } catch (e) {
      _showMsg('Photo update failed: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _changePasswordDialog() async {
    final oldCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Change Password'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: oldCtrl, obscureText: true, decoration: const InputDecoration(labelText: 'Current Password', border: OutlineInputBorder())),
            const SizedBox(height: 12),
            TextField(controller: newCtrl, obscureText: true, decoration: const InputDecoration(labelText: 'New Password (min 6 chars)', border: OutlineInputBorder())),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Update')),
        ],
      ),
    );
    if (ok != true || _user == null) return;
    if (newCtrl.text.trim().length < 6) {
      _showMsg('New password must be at least 6 characters');
      return;
    }
    setState(() => _isBusy = true);
    try {
      final email = _user!.email;
      if (email != null && oldCtrl.text.isNotEmpty) {
        await _user!.reauthenticateWithCredential(EmailAuthProvider.credential(email: email, password: oldCtrl.text.trim()));
      }
      await _user!.updatePassword(newCtrl.text.trim());
      _showMsg('Password changed successfully');
    } catch (e) {
      _showMsg('Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _logout() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Log Out'),
        content: const Text('Are you sure you want to log out?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('No')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Log Out'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    await NotificationAndPresenceService.setOfflineAndStop();
    await FirebaseAuth.instance.signOut();
    if (!mounted) return;
    if (widget.onLoggedOut != null) {
      widget.onLoggedOut!();
    } else {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  Future<void> _openChatThemePicker() async {
    final colors = [
      const Color(0xFFF4F8FF),
      const Color(0xFFECE5DD),
      const Color(0xFF0057FF),
      const Color(0xFF0A192F),
      const Color(0xFF6A1B9A),
      const Color(0xFFE53935),
      const Color(0xFF2E7D32),
      const Color(0xFF263238),
    ];

    await showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Chat Theme', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 14),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: colors.map((c) => GestureDetector(
                onTap: () async {
                  AppSettingsController.chatThemeColor.value = c;
                  AppSettingsController.chatThemeImage.value = null;
                  await AppSettingsController.save();
                  if (mounted) setState(() {});
                  if (ctx.mounted) Navigator.pop(ctx);
                  _showMsg('Chat theme updated');
                },
                child: Container(width: 44, height: 44, decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: Colors.grey.shade400, width: 1.5))),
              )).toList(),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0057FF),
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.image),
                label: const Text('Choose Image from Gallery'),
                onPressed: () async {
                  final res = await FilePicker.platform.pickFiles(type: FileType.image);
                  final files = res?.files ?? <PlatformFile>[];
                  if (files.isNotEmpty && files.first.path != null) {
                    final savedPath = await AppSettingsController.savePermanentImage(files.first.path!, 'chat_theme');
                    AppSettingsController.chatThemeImage.value = savedPath;
                    await AppSettingsController.save();
                    if (mounted) setState(() {});
                    if (ctx.mounted) Navigator.pop(ctx);
                    _showMsg('Theme image applied');
                  }
                },
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.refresh),
                label: const Text('Reset to Default'),
                onPressed: () async {
                  AppSettingsController.chatThemeColor.value = AppSettingsController.defaultChatBgColor;
                  AppSettingsController.chatThemeImage.value = null;
                  await AppSettingsController.save();
                  if (mounted) setState(() {});
                  if (ctx.mounted) Navigator.pop(ctx);
                  _showMsg('Reset to default theme');
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _selectPresetIcon(String type, String label) async {
    AppSettingsController.iconType.value = type;
    await AppSettingsController.save();
    final ok = await AppSettingsController.applyLauncherIcon(type);
    if (mounted) setState(() {});
    _showMsg(
      ok
          ? 'হোম স্ক্রিনে $label লোগো ও নাম সেট হয়েছে (২-৩ সেকেন্ডে আপডেট হবে)'
          : 'লোগো পরিবর্তন করতে সমস্যা হয়েছে',
    );
  }

  Future<void> _pickCustomPhotoIcon() async {
    final res = await FilePicker.platform.pickFiles(type: FileType.image);
    final files = res?.files ?? <PlatformFile>[];
    if (files.isNotEmpty && files.first.path != null) {
      final savedPath = await AppSettingsController.savePermanentImage(files.first.path!, 'custom_icon');
      AppSettingsController.iconType.value = 'custom';
      AppSettingsController.customIconPath.value = savedPath;
      await AppSettingsController.save();
      await AppSettingsController.applyLauncherIcon('custom', customPath: savedPath);
      if (mounted) setState(() {});
      _showMsg('হোম স্ক্রিনে কাস্টম ছবির লোগো যোগ করার পপ-আপ পাঠানো হয়েছে');
    }
  }

  Widget _buildAppIconTile({required String type, required String label, required String currentType, required Widget preview, required VoidCallback onTap}) {
    final selected = currentType == type;
    const activeBorder = Color(0xFF0057FF);
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 74,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 62,
              height: 62,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: selected ? activeBorder : Colors.transparent, width: 2.5)),
              child: ClipRRect(borderRadius: BorderRadius.circular(14), child: preview),
            ),
            const SizedBox(height: 6),
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: selected ? FontWeight.bold : FontWeight.w500, color: selected ? activeBorder : null)),
          ],
        ),
      ),
    );
  }

  ImageProvider? _buildAvatarProvider(String? src) {
    if (src == null || src.isEmpty) return null;
    if (src.startsWith('data:image')) {
      try {
        return MemoryImage(base64Decode(src.split(',').last));
      } catch (_) {
        return null;
      }
    }
    if (src.startsWith('http')) return NetworkImage(src);
    final f = File(src);
    return f.existsSync() ? FileImage(f) : null;
  }

  Widget _buildStyledCard({
    required Widget child,
    required AppPalette palette,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: palette.cardBackground,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: palette.cardBorder, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: palette.isDark
                ? const Color(0xFF0055FF).withAlpha(36)
                : const Color(0xFF0057FF).withAlpha(18),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: child,
      ),
    );
  }

  Widget _buildThemeModeOption({
    required ThemeMode targetMode,
    required ThemeMode currentMode,
    required IconData icon,
    required String label,
    required AppPalette palette,
  }) {
    final selected = currentMode == targetMode;
    return Expanded(
      child: GestureDetector(
        onTap: () async {
          await AppSettingsController.setThemeMode(targetMode);
          if (mounted) {
            final effectiveDark = targetMode == ThemeMode.dark ||
                (targetMode == ThemeMode.system &&
                    MediaQuery.platformBrightnessOf(context) == Brightness.dark);
            SystemChrome.setSystemUIOverlayStyle(AppTheme.overlayStyle(effectiveDark));
          }
          _showMsg('$label চালু হয়েছে');
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
          decoration: BoxDecoration(
            color: selected ? palette.primaryBlue : palette.inputBackground,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? palette.primaryBlue : palette.cardBorder,
              width: 1.2,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 20,
                color: selected ? Colors.white : palette.primaryBlue,
              ),
              const SizedBox(height: 5),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: selected ? Colors.white : palette.primaryText,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: AppSettingsController.themeMode,
      builder: (context, selectedMode, _) {
        final palette = AppTheme.of(context);
        final isDark = palette.isDark;
        final avatarProvider = _buildAvatarProvider(_photoUrl);

        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: AppTheme.overlayStyle(isDark),
          child: Scaffold(
            backgroundColor: palette.background,
            appBar: AppBar(
              title: Text(
                'Settings',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: isDark ? Colors.white : palette.primaryText,
                ),
              ),
              foregroundColor: isDark ? Colors.white : palette.primaryBlue,
              backgroundColor: isDark ? Colors.transparent : palette.appBar,
              elevation: 0,
              systemOverlayStyle: AppTheme.overlayStyle(isDark),
              bottom: isDark
                  ? null
                  : PreferredSize(
                      preferredSize: const Size.fromHeight(1),
                      child: Container(height: 1, color: palette.cardBorder),
                    ),
              flexibleSpace: isDark
                  ? Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color(0xFF001C55),
                            Color(0xFF0047B3),
                            Color(0xFF0077FF),
                          ],
                        ),
                      ),
                    )
                  : null,
            ),
            body: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [palette.background, palette.backgroundSecondary],
                ),
              ),
              child: Stack(
                children: [
                  ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      _buildStyledCard(
                        palette: palette,
                        child: ExpansionTile(
                          initiallyExpanded: false,
                          iconColor: palette.primaryBlue,
                          collapsedIconColor: palette.primaryBlue,
                          leading: CircleAvatar(
                            backgroundColor: palette.primaryBlue,
                            backgroundImage: avatarProvider,
                            child: avatarProvider == null
                                ? const Icon(Icons.person, color: Colors.white)
                                : null,
                          ),
                          title: Text(
                            'Account Info',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: palette.primaryText,
                            ),
                          ),
                          subtitle: Text(
                            _displayName,
                            style: TextStyle(color: palette.secondaryText),
                          ),
                          children: [
                            ListTile(
                              leading: Icon(Icons.edit, color: palette.primaryBlue),
                              title: Text('Change name', style: TextStyle(color: palette.primaryText)),
                              onTap: _changeNameDialog,
                            ),
                            ListTile(
                              leading: Icon(Icons.photo_camera, color: palette.primaryBlue),
                              title: Text('Change photo', style: TextStyle(color: palette.primaryText)),
                              onTap: _changeProfilePhoto,
                            ),
                            ListTile(
                              leading: Icon(Icons.lock_reset, color: palette.primaryBlue),
                              title: Text('Change password', style: TextStyle(color: palette.primaryText)),
                              onTap: _changePasswordDialog,
                            ),
                            ListTile(
                              leading: const Icon(Icons.logout, color: Colors.red),
                              title: const Text('Log out', style: TextStyle(color: Colors.red)),
                              onTap: _logout,
                            ),
                          ],
                        ),
                      ),
                      _buildStyledCard(
                        palette: palette,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    isDark ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
                                    color: palette.primaryBlue,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'App Theme Mode',
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 15,
                                            color: palette.primaryText,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          selectedMode == ThemeMode.system
                                              ? 'System Default Active'
                                              : (selectedMode == ThemeMode.dark
                                                  ? 'Dark Mode Active'
                                                  : 'Light Mode Active'),
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: palette.secondaryText,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              Row(
                                children: [
                                  _buildThemeModeOption(
                                    targetMode: ThemeMode.light,
                                    currentMode: selectedMode,
                                    icon: Icons.light_mode_rounded,
                                    label: 'Light Mode',
                                    palette: palette,
                                  ),
                                  const SizedBox(width: 8),
                                  _buildThemeModeOption(
                                    targetMode: ThemeMode.dark,
                                    currentMode: selectedMode,
                                    icon: Icons.dark_mode_rounded,
                                    label: 'Dark Mode',
                                    palette: palette,
                                  ),
                                  const SizedBox(width: 8),
                                  _buildThemeModeOption(
                                    targetMode: ThemeMode.system,
                                    currentMode: selectedMode,
                                    icon: Icons.brightness_auto_rounded,
                                    label: 'System Default',
                                    palette: palette,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      _buildStyledCard(
                        palette: palette,
                        child: ExpansionTile(
                          iconColor: palette.primaryBlue,
                          collapsedIconColor: palette.primaryBlue,
                          leading: Icon(Icons.color_lens, color: palette.primaryBlue),
                          title: Text(
                            'Change Theme',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: palette.primaryText,
                            ),
                          ),
                          children: [
                            ListTile(
                              leading: Icon(Icons.chat_bubble_outline, color: palette.primaryBlue),
                              title: Text('Chat Theme', style: TextStyle(color: palette.primaryText)),
                              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                                ValueListenableBuilder<Color>(valueListenable: AppSettingsController.chatThemeColor, builder: (_, c, __) => CircleAvatar(radius: 10, backgroundColor: c)),
                                const SizedBox(width: 6),
                                Icon(Icons.chevron_right, color: palette.primaryBlue),
                              ]),
                              onTap: _openChatThemePicker,
                            ),
                          ],
                        ),
                      ),
                      _buildStyledCard(
                        palette: palette,
                        child: ValueListenableBuilder<bool>(
                          valueListenable: AppSettingsController.batteryOptimization,
                          builder: (context, isBatteryOpt, _) {
                            return SwitchListTile(
                              activeColor: palette.primaryBlue,
                              secondary: Icon(isBatteryOpt ? Icons.battery_saver : Icons.battery_std, color: palette.primaryBlue),
                              title: Text(
                                'Battery Optimization',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: palette.primaryText,
                                ),
                              ),
                              subtitle: Text(
                                isBatteryOpt
                                    ? 'Active: Low power mode & smart background sync'
                                    : 'Off: Full background speed mode',
                                style: TextStyle(color: palette.secondaryText),
                              ),
                              value: isBatteryOpt,
                              onChanged: (val) async {
                                AppSettingsController.batteryOptimization.value = val;
                                await AppSettingsController.save();
                                await NotificationAndPresenceService.start();
                                _showMsg(val ? 'Battery Optimization ON' : 'Battery Optimization OFF');
                              },
                            );
                          },
                        ),
                      ),
                      _buildStyledCard(
                        palette: palette,
                        child: ValueListenableBuilder<bool>(
                          valueListenable: AppSettingsController.notificationsEnabled,
                          builder: (context, isNotifOn, _) {
                            return SwitchListTile(
                              activeColor: palette.primaryBlue,
                              secondary: Icon(isNotifOn ? Icons.notifications_active : Icons.notifications_off, color: palette.primaryBlue),
                              title: Text(
                                'Notification',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: palette.primaryText,
                                ),
                              ),
                              subtitle: Text(
                                isNotifOn
                                    ? (FcmPushService.isConfigured
                                        ? 'Active: Lock-screen, status bar, sound & killed-app push ON'
                                        : 'Active: Add FCM_SERVICE_ACCOUNT in GitHub Secrets for killed-app push')
                                    : 'Off: All notifications & sounds muted',
                                style: TextStyle(color: palette.secondaryText),
                              ),
                              value: isNotifOn,
                              onChanged: (val) async {
                                AppSettingsController.notificationsEnabled.value = val;
                                await AppSettingsController.save();
                                await NotificationAndPresenceService.rebuildNotificationChannels();
                                await FcmPushService.syncDeviceTokenAndPrefs();
                                if (val) {
                                  await NotificationAndPresenceService.requestBatteryUnrestricted();
                                  await NotificationAndPresenceService.requestFullScreenIntentPermission();
                                  await NotificationAndPresenceService.start();
                                  NotificationAndPresenceService.playNativeMessageSound();
                                  HapticFeedback.mediumImpact();
                                } else {
                                  await NotificationAndPresenceService.stopNativeCallRingtone();
                                  await NotificationAndPresenceService.cancelAllNotifications();
                                }
                                _showMsg(val ? 'Notification ON' : 'Notification OFF');
                              },
                            );
                          },
                        ),
                      ),
                      _buildStyledCard(
                        palette: palette,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('App Icon', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: palette.primaryBlue)),
                              const SizedBox(height: 4),
                              Text('ফোনের হোম স্ক্রিনের অ্যাপ লোগো ও নাম পরিবর্তন করুন', style: TextStyle(fontSize: 12, color: palette.secondaryText)),
                              const SizedBox(height: 14),
                              ValueListenableBuilder<String>(
                                valueListenable: AppSettingsController.iconType,
                                builder: (_, currentType, __) {
                                  final customImg = _buildAvatarProvider(AppSettingsController.customIconPath.value);
                                  return SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: Row(
                                      children: [
                                        _buildAppIconTile(
                                          type: 'default',
                                          label: 'Default',
                                          currentType: currentType,
                                          preview: Container(
                                            decoration: const BoxDecoration(
                                              gradient: LinearGradient(
                                                colors: [Color(0xFF1E90FF), Color(0xFF0057FF)],
                                                begin: Alignment.topLeft,
                                                end: Alignment.bottomRight,
                                              ),
                                            ),
                                            child: const Icon(Icons.forum_rounded, color: Colors.white, size: 30),
                                          ),
                                          onTap: () => _selectPresetIcon('default', 'Default'),
                                        ),
                                        const SizedBox(width: 8),
                                        _buildAppIconTile(
                                          type: 'google',
                                          label: 'Google',
                                          currentType: currentType,
                                          preview: Container(
                                            color: Colors.white,
                                            alignment: Alignment.center,
                                            child: const Text('G', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 28, color: Color(0xFF4285F4))),
                                          ),
                                          onTap: () => _selectPresetIcon('google', 'Google'),
                                        ),
                                        const SizedBox(width: 8),
                                        _buildAppIconTile(
                                          type: 'chatgpt',
                                          label: 'ChatGPT',
                                          currentType: currentType,
                                          preview: Container(
                                            color: const Color(0xFF0D0D0D),
                                            alignment: Alignment.center,
                                            child: const Text('C', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 28, color: Color(0xFF10A37F))),
                                          ),
                                          onTap: () => _selectPresetIcon('chatgpt', 'ChatGPT'),
                                        ),
                                        const SizedBox(width: 8),
                                        _buildAppIconTile(
                                          type: 'playstore',
                                          label: 'Play Store',
                                          currentType: currentType,
                                          preview: Container(
                                            color: Colors.white,
                                            alignment: Alignment.center,
                                            child: const Text('P', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 28, color: Color(0xFF34A853))),
                                          ),
                                          onTap: () => _selectPresetIcon('playstore', 'Play Store'),
                                        ),
                                        const SizedBox(width: 8),
                                        _buildAppIconTile(
                                          type: 'aqua',
                                          label: 'Aqua',
                                          currentType: currentType,
                                          preview: Container(
                                            decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xFF1DA1F2), Color(0xFF00C896)], begin: Alignment.topLeft, end: Alignment.bottomRight)),
                                            child: const Icon(Icons.send_rounded, color: Colors.white, size: 28),
                                          ),
                                          onTap: () => _selectPresetIcon('aqua', 'Aqua'),
                                        ),
                                        const SizedBox(width: 8),
                                        _buildAppIconTile(
                                          type: 'dark',
                                          label: 'Dark',
                                          currentType: currentType,
                                          preview: Container(color: const Color(0xFF141A21), child: const Icon(Icons.forum_rounded, color: Color(0xFF1A8CFF), size: 30)),
                                          onTap: () => _selectPresetIcon('dark', 'Dark'),
                                        ),
                                        const SizedBox(width: 8),
                                        _buildAppIconTile(
                                          type: 'sunset',
                                          label: 'Sunset',
                                          currentType: currentType,
                                          preview: Container(
                                            decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xFFF4511E), Color(0xFF8E24AA)], begin: Alignment.topCenter, end: Alignment.bottomCenter)),
                                            child: const Icon(Icons.star_rounded, color: Colors.white, size: 32),
                                          ),
                                          onTap: () => _selectPresetIcon('sunset', 'Sunset'),
                                        ),
                                        const SizedBox(width: 8),
                                        _buildAppIconTile(
                                          type: 'custom',
                                          label: 'Custom',
                                          currentType: currentType,
                                          preview: Container(
                                            decoration: BoxDecoration(color: Colors.grey.shade800, image: customImg != null ? DecorationImage(image: customImg, fit: BoxFit.cover) : null),
                                            child: customImg == null ? const Icon(Icons.add_a_photo, color: Colors.white, size: 26) : null,
                                          ),
                                          onTap: _pickCustomPhotoIcon,
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Center(
                        child: SecretHoldTrigger(
                          holdDuration: const Duration(seconds: 3),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 14,
                            ),
                            child: Text(
                              'Developer By MIZAN',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 1.1,
                                color: isDark ? Colors.white54 : palette.secondaryText,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_isBusy) Container(color: Colors.black38, child: const Center(child: CircularProgressIndicator())),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
