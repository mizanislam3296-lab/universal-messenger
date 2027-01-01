import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import 'package:universal_messenger/screens/call_screen.dart';
import 'package:universal_messenger/screens/settings_screen.dart';
import 'package:universal_messenger/theme/app_theme.dart';

class _UploadCancelledException implements Exception {}

class _PendingUploadItem {
  final String id;
  final File file;
  final String fileName;
  final String fileSize;
  final String fileType;
  final CancelToken cancelToken;
  final Map<String, dynamic>? replyTo;
  final ValueNotifier<double> progress = ValueNotifier<double>(0.0);

  _PendingUploadItem({
    required this.id,
    required this.file,
    required this.fileName,
    required this.fileSize,
    required this.fileType,
    required this.cancelToken,
    this.replyTo,
  });

  void dispose() => progress.dispose();
}

class _NativeChatInputController {
  MethodChannel? _channel;
  String _text = '';
  String get text => _text;

  void attach(MethodChannel channel) => _channel = channel;
  void detach(MethodChannel channel) {
    if (_channel == channel) _channel = null;
  }

  void updateLocalText(String val) => _text = val;

  Future<String> fetchLatestText() async {
    final ch = _channel;
    if (ch != null) {
      try {
        final latest = await ch.invokeMethod<String>('getText');
        if (latest != null) _text = latest;
      } catch (_) {}
    }
    return _text;
  }

  Future<void> clear() async {
    _text = '';
    try {
      await _channel?.invokeMethod('clear');
    } catch (_) {}
  }

  Future<void> requestFocus() async {
    try {
      await _channel?.invokeMethod('requestFocus');
    } catch (_) {}
  }
}

class _NativeAndroidChatInput extends StatefulWidget {
  final _NativeChatInputController controller;
  final AppPalette palette;
  final Color borderColor;
  final ValueChanged<String> onChanged;

  const _NativeAndroidChatInput({
    super.key,
    required this.controller,
    required this.palette,
    required this.borderColor,
    required this.onChanged,
  });

  @override
  State<_NativeAndroidChatInput> createState() => _NativeAndroidChatInputState();
}

class _NativeAndroidChatInputState extends State<_NativeAndroidChatInput> {
  static final Set<Factory<OneSequenceGestureRecognizer>> _gestureRecognizers = {
    Factory<OneSequenceGestureRecognizer>(() => EagerGestureRecognizer()),
  };

  MethodChannel? _channel;
  double _height = 44.0;

  @override
  void didUpdateWidget(covariant _NativeAndroidChatInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.palette.isDark != widget.palette.isDark) {
      _channel?.invokeMethod('setTheme', widget.palette.isDark).catchError((_) {});
    }
  }

  @override
  void dispose() {
    if (_channel != null) {
      _channel!.setMethodCallHandler(null);
      widget.controller.detach(_channel!);
    }
    super.dispose();
  }

  void _onPlatformViewCreated(int id) {
    final ch = MethodChannel('com.universal.messenger/native_chat_input_$id');
    _channel = ch;
    widget.controller.attach(ch);
    ch.setMethodCallHandler((call) async {
      if (call.method == 'onTextChanged') {
        final text = (call.arguments as String?) ?? '';
        widget.controller.updateLocalText(text);
        widget.onChanged(text);
      } else if (call.method == 'onHeightChanged') {
        final h = (call.arguments as num?)?.toDouble();
        if (h != null && mounted && (h - _height).abs() >= 1.5) {
          setState(() => _height = h.clamp(44.0, 124.0));
        }
      }
      return true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.palette.isDark;
    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF142238) : widget.palette.inputBackground,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: widget.borderColor, width: 1.2),
      ),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        height: _height,
        child: PlatformViewLink(
          viewType: 'com.universal.messenger/native_chat_input',
          surfaceFactory: (context, controller) => AndroidViewSurface(
            controller: controller as AndroidViewController,
            gestureRecognizers: _gestureRecognizers,
            hitTestBehavior: PlatformViewHitTestBehavior.opaque,
          ),
          onCreatePlatformView: (params) => PlatformViewsService.initExpensiveAndroidView(
            id: params.id,
            viewType: 'com.universal.messenger/native_chat_input',
            layoutDirection: TextDirection.ltr,
            creationParams: {'hint': 'মেসেজ লিখুন...', 'isDark': isDark},
            creationParamsCodec: const StandardMessageCodec(),
            onFocus: () => params.onFocusChanged(true),
          )
            ..addOnPlatformViewCreatedListener((int id) {
              params.onPlatformViewCreated(id);
              _onPlatformViewCreated(id);
            })
            ..create(),
        ),
      ),
    );
  }
}

class _ResolvedChatTheme {
  final Color barStartColor, barEndColor, accentColor, accentOnSurface, bgTop, bgBottom;
  final Color sentBubbleStart, sentBubbleEnd, sentBubbleBorder, sentTextColor, sentMetaColor;
  final Color receivedBubbleColor, receivedBubbleBorder, receivedTextColor, receivedMetaColor;
  final Color inputBarBg, inputBorderColor;

  const _ResolvedChatTheme({
    required this.barStartColor,
    required this.barEndColor,
    required this.accentColor,
    required this.accentOnSurface,
    required this.bgTop,
    required this.bgBottom,
    required this.sentBubbleStart,
    required this.sentBubbleEnd,
    required this.sentBubbleBorder,
    required this.sentTextColor,
    required this.sentMetaColor,
    required this.receivedBubbleColor,
    required this.receivedBubbleBorder,
    required this.receivedTextColor,
    required this.receivedMetaColor,
    required this.inputBarBg,
    required this.inputBorderColor,
  });

  factory _ResolvedChatTheme.from({
    required Color rawThemeColor,
    required bool isDefaultBg,
    required AppPalette palette,
  }) {
    final isDark = palette.isDark;
    if (isDefaultBg) {
      return isDark
          ? const _ResolvedChatTheme(
              barStartColor: Color(0xFF00297A),
              barEndColor: Color(0xFF0055D4),
              accentColor: Color(0xFF0057FF),
              accentOnSurface: Color(0xFF4DA6FF),
              bgTop: Color(0xFF050B18),
              bgBottom: Color(0xFF09152E),
              sentBubbleStart: Color(0xFF0F44A8),
              sentBubbleEnd: Color(0xFF092D75),
              sentBubbleBorder: Color(0xFF2E74E8),
              sentTextColor: Colors.white,
              sentMetaColor: Color(0xFFB3D1FF),
              receivedBubbleColor: Color(0xFF101C33),
              receivedBubbleBorder: Color(0xFF21365C),
              receivedTextColor: Colors.white,
              receivedMetaColor: Color(0xFF8CA6CC),
              inputBarBg: Color(0xFF0A1326),
              inputBorderColor: Color(0xFF223B66),
            )
          : _ResolvedChatTheme(
              barStartColor: palette.primaryBlue,
              barEndColor: const Color(0xFF2575FC),
              accentColor: palette.primaryBlue,
              accentOnSurface: palette.primaryBlue,
              bgTop: const Color(0xFFF3F7FF),
              bgBottom: const Color(0xFFE5EEFF),
              sentBubbleStart: const Color(0xFFD6E6FF),
              sentBubbleEnd: const Color(0xFFC4DCFF),
              sentBubbleBorder: const Color(0xFF94BEFF),
              sentTextColor: const Color(0xFF0B192C),
              sentMetaColor: const Color(0xFF3B5984),
              receivedBubbleColor: Colors.white,
              receivedBubbleBorder: const Color(0xFFD5E3F7),
              receivedTextColor: const Color(0xFF0F172A),
              receivedMetaColor: const Color(0xFF64748B),
              inputBarBg: Colors.white,
              inputBorderColor: const Color(0xFFC2D7F5),
            );
    }

    final hsl = HSLColor.fromColor(rawThemeColor);
    final isNeutral = hsl.saturation < 0.14;
    final hue = isNeutral ? 218.0 : hsl.hue;
    final sat = isNeutral ? 0.55 : hsl.saturation.clamp(0.48, 0.86);
    Color c(double s, double l) => HSLColor.fromAHSL(1.0, hue, s.clamp(0.0, 1.0), l).toColor();

    if (isDark) {
      final recvBorder = c(sat * 0.45, 0.24);
      return _ResolvedChatTheme(
        barStartColor: c(sat, 0.22),
        barEndColor: c(sat, 0.34),
        accentColor: c(sat, 0.44),
        accentOnSurface: c(sat + 0.08, 0.68),
        bgTop: c(sat * 0.45, 0.07),
        bgBottom: c(sat * 0.50, 0.11),
        sentBubbleStart: c(sat, 0.30),
        sentBubbleEnd: c(sat, 0.22),
        sentBubbleBorder: c(sat, 0.48),
        sentTextColor: Colors.white,
        sentMetaColor: c(sat * 0.65, 0.82),
        receivedBubbleColor: c(sat * 0.35, 0.13),
        receivedBubbleBorder: recvBorder,
        receivedTextColor: Colors.white,
        receivedMetaColor: const Color(0xFF94A3B8),
        inputBarBg: c(sat * 0.40, 0.09),
        inputBorderColor: recvBorder,
      );
    } else {
      final accent = c(sat, 0.42);
      final recvBorder = c(sat * 0.45, 0.84);
      return _ResolvedChatTheme(
        barStartColor: c(sat, 0.38),
        barEndColor: c(sat, 0.48),
        accentColor: accent,
        accentOnSurface: accent,
        bgTop: c(sat * 0.45, 0.96),
        bgBottom: c(sat * 0.55, 0.92),
        sentBubbleStart: c(sat * 0.85, 0.87),
        sentBubbleEnd: c(sat * 0.85, 0.82),
        sentBubbleBorder: c(sat * 0.75, 0.68),
        sentTextColor: const Color(0xFF0F172A),
        sentMetaColor: c(sat * 0.7, 0.32),
        receivedBubbleColor: Colors.white,
        receivedBubbleBorder: recvBorder,
        receivedTextColor: const Color(0xFF0F172A),
        receivedMetaColor: const Color(0xFF64748B),
        inputBarBg: Colors.white,
        inputBorderColor: recvBorder,
      );
    }
  }
}

class ChatScreen extends StatefulWidget {
  final String receiverId, receiverName, receiverEmail;

  const ChatScreen({
    super.key,
    required this.receiverId,
    required this.receiverName,
    required this.receiverEmail,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  static const String _cloudName = 'tcdkckrl';
  static const String _uploadPreset = 'ml_default';
  static const int _pageSize = 40;
  static const int _chunkSizeBytes = 6 * 1024 * 1024;
  static const int _maxFileSizeBytes = 100 * 1024 * 1024;
  static const MethodChannel _nativeChannel = MethodChannel('com.universal.messenger/icon');
  static final Dio _sharedDio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 30),
    receiveTimeout: const Duration(minutes: 10),
    sendTimeout: const Duration(minutes: 10),
  ));
  static const List<String> _reactionEmojis = ['❤️', '😂', '😮', '😢', '😡', '👍', '🙏', '🔥'];

  static File get _savedThemeFile =>
      File('${Directory.systemTemp.parent.path}/saved_chat_theme.txt');

  static String _normalizeSpaces(String raw) => raw.isEmpty
      ? raw
      : raw
          .replaceAll('\r\n', '\n')
          .replaceAll('\r', '')
          .replaceAll(RegExp(r'[\t\x0B\x0C\u00A0\u1680\u180E\u2000-\u200A\u202F\u205F\u3000]'), ' ')
          .replaceAll(RegExp(r'[\u200B\u2060\uFEFF]'), '');

  final _nativeInputController = _NativeChatInputController();
  final _scrollController = ScrollController();
  late final String _chatId;
  late final User _currentUser;

  late final Stream<DocumentSnapshot> _receiverUserStream;
  late final Stream<DocumentSnapshot> _chatDocStream;
  late Stream<QuerySnapshot> _messagesStream;

  int _messageLimit = _pageSize, _lastFetchedCount = 0;
  bool _isLoadingMore = false;
  final Set<String> _markedSeenIds = {};
  String? _lastMarkedLatestMsgId;

  // ইনলাইন আপলোড বাবলের জন্য লিস্ট
  final List<_PendingUploadItem> _pendingUploads = [];

  bool _isTyping = false, _hasInputText = false;
  Timer? _typingTimer;
  Map<String, dynamic>? _replyingTo;

  SystemUiOverlayStyle _chatOverlayStyle(bool isDark) => SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarDividerColor: Colors.transparent,
        systemNavigationBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      );

  void _applyChatSystemUi() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    if (mounted) {
      SystemChrome.setSystemUIOverlayStyle(
        _chatOverlayStyle(Theme.of(context).brightness == Brightness.dark),
      );
    }
  }

  void _restoreSavedChatThemeSync() {
    try {
      final f = _savedThemeFile;
      if (f.existsSync()) {
        final val = int.tryParse(f.readAsStringSync().trim());
        if (val != null) {
          AppSettingsController.chatThemeColor.value = Color(val);
        }
      }
    } catch (_) {}
  }

  Future<void> _warmUpAndSyncMessages() async {
    try {
      await FirebaseFirestore.instance.enableNetwork();
      await FirebaseFirestore.instance
          .collection('chats')
          .doc(_chatId)
          .collection('messages')
          .orderBy('timestamp', descending: true)
          .limit(15)
          .get(const GetOptions(source: Source.server));
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _restoreSavedChatThemeSync();

    final imageCache = PaintingBinding.instance.imageCache;
    if (imageCache.maximumSize > 80) imageCache.maximumSize = 80;
    if (imageCache.maximumSizeBytes > (60 << 20)) imageCache.maximumSizeBytes = 60 << 20;

    _currentUser = FirebaseAuth.instance.currentUser!;
    final ids = [_currentUser.uid, widget.receiverId]..sort();
    _chatId = '${ids[0]}_${ids[1]}';
    NotificationAndPresenceService.activeChatId = _chatId;

    _warmUpAndSyncMessages();
    _messagesStream = _buildMessagesStream();

    _receiverUserStream = FirebaseFirestore.instance.collection('users').doc(widget.receiverId).snapshots();
    _chatDocStream = FirebaseFirestore.instance.collection('chats').doc(_chatId).snapshots();

    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _applyChatSystemUi());

    Future.delayed(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      _markAsRead();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _applyChatSystemUi();
      _warmUpAndSyncMessages();
      _markAsRead();
    }
  }

  Stream<QuerySnapshot> _buildMessagesStream() => FirebaseFirestore.instance
      .collection('chats')
      .doc(_chatId)
      .collection('messages')
      .orderBy('timestamp', descending: true)
      .limit(_messageLimit)
      .snapshots(includeMetadataChanges: true);

  void _onScroll() {
    if (!_scrollController.hasClients || _isLoadingMore) return;
    if (_scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 200 &&
        _lastFetchedCount >= _messageLimit) {
      setState(() {
        _isLoadingMore = true;
        _messageLimit += _pageSize;
        _messagesStream = _buildMessagesStream();
      });
      Future.delayed(const Duration(milliseconds: 400), () {
        if (mounted) setState(() => _isLoadingMore = false);
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (NotificationAndPresenceService.activeChatId == _chatId) {
      NotificationAndPresenceService.activeChatId = null;
    }
    for (final item in _pendingUploads) {
      if (!item.cancelToken.isCancelled) {
        item.cancelToken.cancel('Chat screen closed');
      }
      item.dispose();
    }
    _typingTimer?.cancel();
    _scrollController.removeListener(_onScroll);
    if (_isTyping) {
      FirebaseFirestore.instance.collection('chats').doc(_chatId).set({
        'typing': {_currentUser.uid: false},
      }, SetOptions(merge: true));
    }
    _scrollController.dispose();
    super.dispose();
  }

  void _showReceiverProfileDialog(AppPalette palette) {
    showDialog(
      context: context,
      builder: (ctx) => StreamBuilder<DocumentSnapshot>(
        stream: _receiverUserStream,
        builder: (context, snapshot) {
          final data = snapshot.data?.data() as Map<String, dynamic>?;
          final photoUrl = (data?['photoUrl'] ?? data?['profilePic'] ?? '').toString();
          final statusText = NotificationAndPresenceService.formatLastSeen(data);

          return Dialog(
            backgroundColor: palette.cardBackground,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
              side: BorderSide(color: palette.cardBorder),
            ),
            child: Padding(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(
                    radius: 60,
                    backgroundColor: palette.inputBackground,
                    backgroundImage: photoUrl.isNotEmpty ? NetworkImage(photoUrl) : null,
                    child: photoUrl.isEmpty
                        ? Text(
                            widget.receiverName.isNotEmpty ? widget.receiverName[0].toUpperCase() : 'U',
                            style: const TextStyle(fontSize: 44, fontWeight: FontWeight.bold, color: Colors.white),
                          )
                        : null,
                  ),
                  const SizedBox(height: 18),
                  Text(
                    widget.receiverName,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.notoSansBengali(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: palette.primaryText,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    widget.receiverEmail,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14, color: palette.secondaryText),
                  ),
                  if (statusText.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      statusText,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF00E676)),
                    ),
                  ],
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: palette.primaryBlue,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('বন্ধ করুন', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _markAsRead() async {
    try {
      await FirebaseFirestore.instance.collection('chats').doc(_chatId).set({
        'unreadCount': {_currentUser.uid: 0},
        'missedCallCount': {_currentUser.uid: 0},
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  void _markMessagesAsSeen(List<QueryDocumentSnapshot> docs) {
    if (docs.isEmpty) return;
    if (_lastMarkedLatestMsgId != docs.first.id) {
      _lastMarkedLatestMsgId = docs.first.id;
      _markAsRead();
    }
    final batch = FirebaseFirestore.instance.batch();
    bool hasUpdates = false;
    for (final doc in docs) {
      if (_markedSeenIds.contains(doc.id)) continue;
      final data = doc.data() as Map<String, dynamic>;
      if (data['senderId'] != _currentUser.uid && (data['isSeen'] ?? false) == false) {
        _markedSeenIds.add(doc.id);
        batch.update(doc.reference, {'isSeen': true});
        hasUpdates = true;
      }
    }
    if (hasUpdates) batch.commit().catchError((_) {});
  }

  Future<void> _setTypingStatus(bool typing) async {
    if (_isTyping == typing) return;
    _isTyping = typing;
    try {
      await FirebaseFirestore.instance.collection('chats').doc(_chatId).set({
        'typing': {_currentUser.uid: typing},
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  void _onTextChanged(String val) {
    final hasText = val.trim().isNotEmpty;
    if (hasText != _hasInputText && mounted) {
      setState(() => _hasInputText = hasText);
    }
    if (hasText) {
      if (!_isTyping) _setTypingStatus(true);
      _typingTimer?.cancel();
      _typingTimer = Timer(const Duration(seconds: 3), () => _setTypingStatus(false));
    } else {
      _typingTimer?.cancel();
      if (_isTyping) _setTypingStatus(false);
    }
  }

  Future<void> _startCall(bool isVideo) async {
    if (InAppCallManager.hasActiveCall.value) {
      if (InAppCallManager.activeOtherUserId == widget.receiverId) {
        InAppCallManager.expand();
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('অন্য একটি কল ইতিমধ্যে চালু আছে। আগে সেটি শেষ করুন।'),
            duration: Duration(seconds: 2),
          ),
        );
      }
      return;
    }

    final callId = '${_chatId}_${DateTime.now().millisecondsSinceEpoch}';
    final callerName = _currentUser.displayName ?? _currentUser.email ?? 'User';
    final callerEmail = _currentUser.email ?? '';

    await CallLogHelper.startSession(
      callId: callId,
      chatId: _chatId,
      callerId: _currentUser.uid,
      callerName: callerName,
      callerEmail: callerEmail,
      receiverId: widget.receiverId,
      receiverName: widget.receiverName,
      receiverEmail: widget.receiverEmail,
      isVideo: isVideo,
    );

    await FirebaseFirestore.instance.collection('calls').doc(widget.receiverId).set({
      'callId': callId,
      'chatId': _chatId,
      'callerId': _currentUser.uid,
      'callerName': callerName,
      'callerEmail': callerEmail,
      'receiverId': widget.receiverId,
      'receiverName': widget.receiverName,
      'receiverEmail': widget.receiverEmail,
      'isVideo': isVideo,
      'status': 'ringing',
      'timestamp': FieldValue.serverTimestamp(),
    });

    FcmPushService.sendPushToUser(
      receiverId: widget.receiverId,
      title: isVideo ? 'Incoming Video Call' : 'Incoming Voice Call',
      body: '$callerName is calling...',
      isCall: true,
      isVideo: isVideo,
      chatId: _chatId,
      callId: callId,
      callerId: _currentUser.uid,
      callerName: callerName,
      callerEmail: callerEmail,
    );

    if (!mounted) return;
    InAppCallManager.startCall(
      callId: callId,
      otherUserName: widget.receiverName,
      otherUserId: widget.receiverId,
      isVideoCall: isVideo,
      callWidget: CallScreen(
        key: ValueKey('call_$callId'),
        callID: callId,
        isVideoCall: isVideo,
        receiverIdForCleanup: widget.receiverId,
        callDocId: widget.receiverId,
        chatId: _chatId,
        otherUserId: widget.receiverId,
        otherUserName: widget.receiverName,
        otherUserEmail: widget.receiverEmail,
        isCaller: true,
        isOverlayHosted: true,
      ),
    );
  }

  String _formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  String _detectFileType(String fileName) {
    final lower = fileName.toLowerCase();
    if (['.jpg', '.jpeg', '.png', '.gif', '.webp', '.bmp', '.heic'].any(lower.endsWith)) return 'image';
    if (['.mp4', '.mkv', '.mov', '.avi', '.webm', '.3gp'].any(lower.endsWith)) return 'video';
    if (['.mp3', '.wav', '.aac', '.m4a', '.ogg', '.opus', '.flac'].any(lower.endsWith)) return 'audio';
    if (lower.endsWith('.pdf')) return 'pdf';
    return 'file';
  }

  Future<void> _updateChatSummary(String lastMessageText, {String messageType = 'text'}) async {
    await FirebaseFirestore.instance.collection('chats').doc(_chatId).set({
      'chatId': _chatId,
      'participants': [_currentUser.uid, widget.receiverId],
      'lastMessage': lastMessageText,
      'lastMessageType': messageType,
      'lastMessageTime': FieldValue.serverTimestamp(),
      'lastSenderId': _currentUser.uid,
      'unreadCount': {widget.receiverId: FieldValue.increment(1), _currentUser.uid: 0},
      'typing': {_currentUser.uid: false},
      'users': {
        _currentUser.uid: {
          'name': _currentUser.displayName ?? _currentUser.email ?? 'User',
          'email': _currentUser.email ?? '',
        },
        widget.receiverId: {'name': widget.receiverName, 'email': widget.receiverEmail},
      },
    }, SetOptions(merge: true));
  }

  void _selectReplyMessage(String docId, Map<String, dynamic> data, bool isMe) {
    final type = (data['type'] ?? 'text').toString();
    String previewText = _normalizeSpaces((data['text'] ?? '').toString());
    if (type == 'image') previewText = '📷 ছবি';
    if (type == 'video') previewText = '🎥 ভিডিও';
    if (type == 'audio') previewText = '🎵 অডিও: $previewText';
    if (type == 'pdf' || type == 'file') previewText = '📎 $previewText';

    setState(() {
      _replyingTo = {
        'id': docId,
        'text': previewText,
        'senderName': isMe ? 'আপনি' : widget.receiverName,
      };
    });
    _nativeInputController.requestFocus();
  }

  Future<void> _sendMessage() async {
    final text = _normalizeSpaces(await _nativeInputController.fetchLatestText()).trim();
    if (text.isEmpty) return;

    final replyPayload = _replyingTo;
    await _nativeInputController.clear();
    _typingTimer?.cancel();
    _isTyping = false;
    if (mounted) {
      setState(() {
        _hasInputText = false;
        _replyingTo = null;
      });
    }

    await FirebaseFirestore.instance.collection('chats').doc(_chatId).collection('messages').add({
      'senderId': _currentUser.uid,
      'receiverId': widget.receiverId,
      'text': text,
      'type': 'text',
      'isSeen': false,
      'isEdited': false,
      if (replyPayload != null) 'replyTo': replyPayload,
      'timestamp': FieldValue.serverTimestamp(),
    });
    await _updateChatSummary(text, messageType: 'text');

    FcmPushService.sendPushToUser(
      receiverId: widget.receiverId,
      title: _currentUser.displayName ?? _currentUser.email ?? 'নতুন মেসেজ',
      body: text,
      chatId: _chatId,
    );
  }

  Future<void> _sendQuickReaction() async {
    const reaction = '❤️';
    HapticFeedback.lightImpact();
    final replyPayload = _replyingTo;
    if (_replyingTo != null && mounted) setState(() => _replyingTo = null);

    await FirebaseFirestore.instance.collection('chats').doc(_chatId).collection('messages').add({
      'senderId': _currentUser.uid,
      'receiverId': widget.receiverId,
      'text': reaction,
      'type': 'quick_reaction',
      'isSeen': false,
      'isEdited': false,
      if (replyPayload != null) 'replyTo': replyPayload,
      'timestamp': FieldValue.serverTimestamp(),
    });
    await _updateChatSummary(reaction, messageType: 'quick_reaction');

    FcmPushService.sendPushToUser(
      receiverId: widget.receiverId,
      title: _currentUser.displayName ?? _currentUser.email ?? 'নতুন মেসেজ',
      body: reaction,
      chatId: _chatId,
    );
  }

  Future<void> _toggleReaction(DocumentSnapshot doc, Map<String, dynamic> data, String emoji) async {
    try {
      final rawReactions = (data['reactions'] as Map<String, dynamic>?) ?? {};
      final isSame = rawReactions[_currentUser.uid]?.toString() == emoji;
      await doc.reference.update({'reactions.${_currentUser.uid}': isSame ? FieldValue.delete() : emoji});
    } catch (_) {
      try {
        await doc.reference.set({'reactions': {_currentUser.uid: emoji}}, SetOptions(merge: true));
      } catch (_) {}
    }
  }

  Widget _buildMessengerActionBtn({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) =>
      Expanded(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: color, size: 24),
                const SizedBox(height: 5),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: color),
                ),
              ],
            ),
          ),
        ),
      );

  void _showMessengerMessageMenu(
    DocumentSnapshot doc,
    Map<String, dynamic> data,
    bool isMe,
    Color barColor,
    AppPalette palette,
  ) {
    HapticFeedback.mediumImpact();
    final type = (data['type'] ?? 'text').toString();
    final text = _normalizeSpaces((data['text'] ?? '').toString());
    final myEmoji = ((data['reactions'] as Map<String, dynamic>?) ?? {})[_currentUser.uid]?.toString();

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              margin: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: palette.cardBackground,
                borderRadius: BorderRadius.circular(32),
                border: Border.all(color: palette.cardBorder),
                boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 14, offset: Offset(0, 4))],
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: _reactionEmojis.map((emoji) {
                    final selected = myEmoji == emoji;
                    return GestureDetector(
                      onTap: () async {
                        Navigator.pop(ctx);
                        await _toggleReaction(doc, data, emoji);
                      },
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          color: selected ? barColor.withOpacity(0.22) : Colors.transparent,
                          shape: BoxShape.circle,
                          border: selected ? Border.all(color: barColor, width: 1.5) : null,
                        ),
                        child: Text(emoji, style: const TextStyle(fontSize: 25)),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
              decoration: BoxDecoration(
                color: palette.cardBackground,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
                border: Border(top: BorderSide(color: palette.cardBorder)),
                boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 12, offset: Offset(0, -2))],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _buildMessengerActionBtn(
                    icon: Icons.reply_rounded,
                    label: 'Reply',
                    color: palette.primaryText,
                    onTap: () {
                      Navigator.pop(ctx);
                      _selectReplyMessage(doc.id, data, isMe);
                    },
                  ),
                  if ((type == 'text' || type == 'quick_reaction') && text.isNotEmpty)
                    _buildMessengerActionBtn(
                      icon: Icons.copy_rounded,
                      label: 'Copy',
                      color: palette.primaryText,
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: text));
                        Navigator.pop(ctx);
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('মেসেজ কপি হয়েছে'), duration: Duration(seconds: 1)),
                        );
                      },
                    ),
                  if (isMe && type == 'text')
                    _buildMessengerActionBtn(
                      icon: Icons.edit_rounded,
                      label: 'Edit',
                      color: palette.primaryText,
                      onTap: () {
                        Navigator.pop(ctx);
                        _showEditMessageDialog(doc, text, barColor, palette);
                      },
                    ),
                  if (isMe)
                    _buildMessengerActionBtn(
                      icon: Icons.delete_outline_rounded,
                      label: 'Delete',
                      color: Colors.redAccent,
                      onTap: () async {
                        Navigator.pop(ctx);
                        await _deleteMessage(doc);
                      },
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReactionBadges(
    DocumentSnapshot doc,
    Map<String, dynamic> data,
    bool isMe,
    Color barColor,
    AppPalette palette,
  ) {
    final raw = data['reactions'];
    if (raw is! Map || raw.isEmpty) return const SizedBox.shrink();

    final counts = <String, int>{};
    String? myEmoji;
    raw.forEach((uid, value) {
      final emoji = value?.toString() ?? '';
      if (emoji.isEmpty) return;
      counts[emoji] = (counts[emoji] ?? 0) + 1;
      if (uid.toString() == _currentUser.uid) myEmoji = emoji;
    });
    if (counts.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: EdgeInsets.only(left: isMe ? 0 : 8, right: isMe ? 8 : 0, bottom: 4),
      child: GestureDetector(
        onTap: () => _showMessengerMessageMenu(doc, data, isMe, barColor, palette),
        child: Wrap(
          spacing: 4,
          runSpacing: 4,
          alignment: isMe ? WrapAlignment.end : WrapAlignment.start,
          children: counts.entries.map((entry) {
            final isMine = myEmoji == entry.key;
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: isMine ? barColor.withOpacity(palette.isDark ? 0.28 : 0.16) : palette.cardBackground,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: isMine ? barColor : palette.cardBorder, width: 1),
                boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 2, offset: Offset(0, 1))],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(entry.key, style: const TextStyle(fontSize: 13)),
                  if (entry.value > 1) ...[
                    const SizedBox(width: 3),
                    Text(
                      '${entry.value}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: isMine ? (palette.isDark ? const Color(0xFF66B8FF) : barColor) : palette.primaryText,
                      ),
                    ),
                  ],
                ],
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  void _cancelSingleUpload(_PendingUploadItem item) {
    if (!item.cancelToken.isCancelled) {
      item.cancelToken.cancel('User cancelled upload');
    }
    if (mounted) {
      setState(() {
        _pendingUploads.removeWhere((e) => e.id == item.id);
      });
    }
    item.dispose();
  }

  Future<T> _uploadWithRetry<T>({
    required Future<T> Function() action,
    required CancelToken cancelToken,
    int maxAttempts = 3,
  }) async {
    int attempt = 0;
    while (true) {
      if (cancelToken.isCancelled) throw _UploadCancelledException();
      attempt++;
      try {
        return await action();
      } on DioException catch (e) {
        if (CancelToken.isCancel(e) || cancelToken.isCancelled) throw _UploadCancelledException();
        if (attempt >= maxAttempts) rethrow;
        await Future.delayed(Duration(seconds: attempt * 2));
      } catch (e) {
        if (e is _UploadCancelledException || cancelToken.isCancelled) throw _UploadCancelledException();
        if (attempt >= maxAttempts) rethrow;
        await Future.delayed(Duration(seconds: attempt * 2));
      }
    }
  }

  Future<String> _uploadFileToCloudinary({
    required File file,
    required String fileName,
    required String fileType,
    required CancelToken cancelToken,
    required void Function(double) onProgress,
  }) async {
    final totalBytes = await file.length();
    if (totalBytes <= 0) throw Exception('খালি ফাইল আপলোড করা যাবে না।');

    final resourceType = (fileType == 'image' || fileType == 'video' || fileType == 'audio') ? 'auto' : 'raw';
    final uploadUrl = 'https://api.cloudinary.com/v1_1/$_cloudName/$resourceType/upload';

    if (totalBytes <= _chunkSizeBytes) {
      return _uploadWithRetry(
        cancelToken: cancelToken,
        action: () async {
          final formData = FormData.fromMap({
            'file': await MultipartFile.fromFile(file.path, filename: fileName),
            'upload_preset': _uploadPreset,
            'folder': 'universal_messenger/$_chatId',
          });
          final response = await _sharedDio.post(
            uploadUrl,
            data: formData,
            cancelToken: cancelToken,
            onSendProgress: (sent, total) {
              if (total > 0) onProgress((sent / total).clamp(0.0, 1.0));
            },
          );
          final url = response.data['secure_url']?.toString() ?? '';
          if (url.isEmpty) throw Exception('ফাইল লিংক পাওয়া যায়নি।');
          return url;
        },
      );
    }

    final uniqueUploadId = 'um_${DateTime.now().millisecondsSinceEpoch}_${math.Random().nextInt(999999)}';
    final raf = await file.open(mode: FileMode.read);
    try {
      int offset = 0;
      String finalUrl = '';
      while (offset < totalBytes) {
        if (cancelToken.isCancelled) throw _UploadCancelledException();
        final currentChunkSize = math.min(_chunkSizeBytes, totalBytes - offset);
        await raf.setPosition(offset);
        final chunkBytes = await raf.read(currentChunkSize);
        final start = offset, end = offset + chunkBytes.length - 1;

        final chunkResponse = await _uploadWithRetry(
          cancelToken: cancelToken,
          action: () async {
            final formData = FormData.fromMap({
              'file': MultipartFile.fromBytes(chunkBytes, filename: fileName),
              'upload_preset': _uploadPreset,
              'folder': 'universal_messenger/$_chatId',
            });
            return await _sharedDio.post(
              uploadUrl,
              data: formData,
              cancelToken: cancelToken,
              options: Options(headers: {
                'X-Unique-Upload-Id': uniqueUploadId,
                'Content-Range': 'bytes $start-$end/$totalBytes',
              }),
              onSendProgress: (sent, total) {
                if (total > 0) {
                  final uploadedSoFar = start + ((sent / total).clamp(0.0, 1.0) * chunkBytes.length);
                  onProgress((uploadedSoFar / totalBytes).clamp(0.0, 1.0));
                }
              },
            );
          },
        );
        if (chunkResponse.data is Map && chunkResponse.data['secure_url'] != null) {
          finalUrl = chunkResponse.data['secure_url'].toString();
        }
        offset += chunkBytes.length;
        onProgress((offset / totalBytes).clamp(0.0, 1.0));
      }
      if (finalUrl.isEmpty) throw Exception('ফাইল লিংক পাওয়া যায়নি।');
      return finalUrl;
    } finally {
      await raf.close();
    }
  }

  Future<void> _pickAndSendFile() async {
    try {
      final res = await FilePicker.platform.pickFiles(type: FileType.any, allowMultiple: true);
      final pickedList = (res?.files ?? <PlatformFile>[])
          .where((f) => f.path != null && f.path!.isNotEmpty)
          .toList();
      if (pickedList.isEmpty) return;

      final validFiles = <PlatformFile>[], oversizedNames = <String>[];
      for (final pf in pickedList) {
        final len = await File(pf.path!).length();
        if (len > _maxFileSizeBytes) {
          oversizedNames.add(pf.name);
        } else if (len > 0) {
          validFiles.add(pf);
        }
      }

      if (oversizedNames.isNotEmpty && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('১০০ MB-এর বড় ফাইল পাঠানো যাবে না (${oversizedNames.length}টি বাদ দেওয়া হয়েছে)'),
          backgroundColor: Colors.orange.shade800,
          duration: const Duration(seconds: 3),
        ));
      }
      if (validFiles.isEmpty) return;

      Map<String, dynamic>? replyPayload = _replyingTo;
      if (_replyingTo != null && mounted) setState(() => _replyingTo = null);

      for (final pf in validFiles) {
        final file = File(pf.path!);
        final len = await file.length();
        final item = _PendingUploadItem(
          id: 'pending_${DateTime.now().millisecondsSinceEpoch}_${math.Random().nextInt(9999)}',
          file: file,
          fileName: pf.name,
          fileSize: _formatFileSize(len),
          fileType: _detectFileType(pf.name),
          cancelToken: CancelToken(),
          replyTo: replyPayload,
        );
        replyPayload = null;

        if (mounted) setState(() => _pendingUploads.insert(0, item));
        _startSingleUpload(item);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('ফাইল সিলেক্ট করতে সমস্যা হয়েছে: $e')),
        );
      }
    }
  }

  Future<void> _startSingleUpload(_PendingUploadItem item) async {
    try {
      final downloadUrl = await _uploadFileToCloudinary(
        file: item.file,
        fileName: item.fileName,
        fileType: item.fileType,
        cancelToken: item.cancelToken,
        onProgress: (p) {
          if (!item.cancelToken.isCancelled) {
            item.progress.value = p.clamp(0.0, 1.0);
          }
        },
      );
      if (item.cancelToken.isCancelled) return;
      item.progress.value = 1.0;

      await FirebaseFirestore.instance.collection('chats').doc(_chatId).collection('messages').add({
        'senderId': _currentUser.uid,
        'receiverId': widget.receiverId,
        'text': item.fileName,
        'type': item.fileType,
        'fileUrl': downloadUrl,
        'fileName': item.fileName,
        'fileSize': item.fileSize,
        'isSeen': false,
        'isEdited': false,
        if (item.replyTo != null) 'replyTo': item.replyTo,
        'timestamp': FieldValue.serverTimestamp(),
      });

      await _updateChatSummary(
        item.fileType == 'video'
            ? '🎥 ভিডিও'
            : (item.fileType == 'audio' ? '🎵 ${item.fileName}' : '📎 ${item.fileName}'),
        messageType: item.fileType,
      );

      FcmPushService.sendPushToUser(
        receiverId: widget.receiverId,
        title: _currentUser.displayName ?? _currentUser.email ?? 'নতুন মেসেজ',
        body: item.fileType == 'image'
            ? '📷 একটি ছবি পাঠিয়েছেন'
            : (item.fileType == 'video'
                ? '🎥 একটি ভিডিও পাঠিয়েছেন'
                : (item.fileType == 'audio' ? '🎵 ${item.fileName}' : '📎 ${item.fileName}')),
        chatId: _chatId,
      );
    } on _UploadCancelledException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('ফাইল আপলোড বাতিল করা হয়েছে'), duration: Duration(seconds: 2)),
        );
      }
    } catch (e) {
      if (!mounted) return;
      final cancelled = e is DioException && CancelToken.isCancel(e);
      if (!cancelled) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('ফাইল পাঠাতে সমস্যা হয়েছে: $e'),
          backgroundColor: Colors.red.shade700,
        ));
      }
    } finally {
      if (mounted) {
        setState(() => _pendingUploads.removeWhere((e) => e.id == item.id));
      }
      item.dispose();
    }
  }

  Widget _buildPendingUploadBubble(_PendingUploadItem item, _ResolvedChatTheme theme) {
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.all(10),
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.76),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [theme.sentBubbleStart, theme.sentBubbleEnd],
          ),
          border: Border.all(color: theme.sentBubbleBorder, width: 1.0),
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(16),
            topRight: Radius.circular(16),
            bottomLeft: Radius.circular(16),
            bottomRight: Radius.circular(4),
          ),
        ),
        child: ValueListenableBuilder<double>(
          valueListenable: item.progress,
          builder: (context, progress, _) {
            final percent = (progress * 100).round().clamp(0, 100);

            if (item.fileType == 'image') {
              return Stack(
                alignment: Alignment.center,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.file(
                      item.file,
                      width: 220,
                      height: 220,
                      fit: BoxFit.cover,
                    ),
                  ),
                  Container(
                    width: 220,
                    height: 220,
                    decoration: BoxDecoration(
                      color: Colors.black38,
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => _cancelSingleUpload(item),
                    child: Container(
                      width: 62,
                      height: 62,
                      decoration: const BoxDecoration(
                        color: Colors.black54,
                        shape: BoxShape.circle,
                      ),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          SizedBox(
                            width: 54,
                            height: 54,
                            child: CircularProgressIndicator(
                              value: progress > 0 ? progress : null,
                              strokeWidth: 3.5,
                              color: Colors.white,
                              backgroundColor: Colors.white24,
                            ),
                          ),
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '$percent%',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const Icon(Icons.close_rounded, color: Colors.white70, size: 13),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            }

            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.14),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        item.fileType == 'video'
                            ? Icons.movie_rounded
                            : (item.fileType == 'audio'
                                ? Icons.audiotrack_rounded
                                : Icons.insert_drive_file_rounded),
                        color: theme.sentTextColor,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.fileName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: theme.sentTextColor,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$percent% • ${item.fileSize}',
                            style: TextStyle(
                              color: theme.sentMetaColor,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    InkWell(
                      onTap: () => _cancelSingleUpload(item),
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: const BoxDecoration(
                          color: Colors.black26,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.close_rounded, color: Colors.white, size: 18),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: progress > 0 ? progress : null,
                    minHeight: 6,
                    color: Colors.white,
                    backgroundColor: Colors.white24,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _downloadMediaToPhone({
    required String url,
    required String fileName,
    required String mediaType,
  }) async {
    if (url.isEmpty) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('ডাউনলোড হচ্ছে: $fileName'), duration: const Duration(seconds: 2)));

    final safeTempName =
        'dl_${DateTime.now().millisecondsSinceEpoch}_${fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_')}';
    final tempFile = File('${Directory.systemTemp.path}/$safeTempName');
    try {
      await _sharedDio.download(url, tempFile.path, options: Options(followRedirects: true, maxRedirects: 6));
      final saved = await _nativeChannel.invokeMethod<bool>('saveMediaFile', {
        'path': tempFile.path,
        'fileName': fileName,
        'mediaType': mediaType,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(saved == true
              ? (mediaType == 'image'
                  ? 'ছবি গ্যালারিতে সেভ হয়েছে!'
                  : (mediaType == 'video' ? 'ভিডিও গ্যালারিতে সেভ হয়েছে!' : 'ফাইল Downloads ফোল্ডারে সেভ হয়েছে!'))
              : 'ফাইল সেভ করা যায়নি।'),
          backgroundColor: saved == true ? const Color(0xFF2E7D32) : Colors.red.shade700,
        ));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('ডাউনলোড করতে সমস্যা হয়েছে: $e'), backgroundColor: Colors.red.shade700),
        );
      }
    } finally {
      try {
        if (await tempFile.exists()) await tempFile.delete();
      } catch (_) {}
    }
  }

  Future<void> _openInAppMediaViewer({
    required String url,
    required String fileName,
    required bool isVideo,
    required Color accentColor,
  }) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _InAppMediaViewerScreen(
          url: url,
          fileName: fileName,
          isVideo: isVideo,
          accentColor: accentColor,
          dio: _sharedDio,
        ),
      ),
    );
    _applyChatSystemUi();
  }

  void _showEditMessageDialog(DocumentSnapshot doc, String oldText, Color barColor, AppPalette palette) {
    final editController = TextEditingController(text: oldText);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: palette.cardBackground,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: palette.cardBorder)),
        title: Text('মেসেজ এডিট করুন', style: TextStyle(color: palette.primaryText, fontWeight: FontWeight.bold)),
        content: TextField(
          controller: editController,
          autofocus: true,
          style: GoogleFonts.notoSansBengali(color: palette.primaryText),
          keyboardType: TextInputType.multiline,
          textInputAction: TextInputAction.newline,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          textCapitalization: TextCapitalization.none,
          smartDashesType: SmartDashesType.disabled,
          smartQuotesType: SmartQuotesType.disabled,
          spellCheckConfiguration: const SpellCheckConfiguration.disabled(),
          maxLines: 4,
          minLines: 1,
          decoration: InputDecoration(
            filled: true,
            fillColor: palette.inputBackground,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: palette.cardBorder)),
            hintText: 'নতুন মেসেজ লিখুন...',
            hintStyle: TextStyle(color: palette.secondaryText),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('বাতিল')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: barColor, foregroundColor: Colors.white),
            onPressed: () async {
              final updatedText = _normalizeSpaces(editController.text).trim();
              if (updatedText.isNotEmpty && updatedText != oldText) {
                final msgsRef = FirebaseFirestore.instance.collection('chats').doc(_chatId).collection('messages');
                final batch = FirebaseFirestore.instance.batch();
                batch.update(doc.reference, {'text': updatedText, 'isEdited': true});

                final repliesSnap = await msgsRef.where('replyTo.id', isEqualTo: doc.id).get();
                for (final rDoc in repliesSnap.docs) {
                  batch.update(rDoc.reference, {'replyTo.text': updatedText});
                }
                await batch.commit();

                final latestSnap = await msgsRef.orderBy('timestamp', descending: true).limit(1).get();
                if (latestSnap.docs.isNotEmpty && latestSnap.docs.first.id == doc.id) {
                  await FirebaseFirestore.instance
                      .collection('chats')
                      .doc(_chatId)
                      .set({'lastMessage': updatedText}, SetOptions(merge: true));
                }
              }
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('সেভ করুন'),
          ),
        ],
      ),
    );
  }

  Future<void> _deleteMessage(DocumentSnapshot doc) async {
    try {
      final data = doc.data() as Map<String, dynamic>;
      final type = (data['type'] ?? 'text').toString();
      final isVideoCall = data['isVideo'] == true;
      final myName = (_currentUser.displayName ?? _currentUser.email ?? 'Someone').trim();

      String deletedType = 'text';
      if (type == 'call') {
        deletedType = isVideoCall ? 'video call' : 'voice call';
      } else if (type == 'image') {
        deletedType = 'picture';
      } else if (type == 'video') {
        deletedType = 'video';
      } else if (type == 'audio') {
        deletedType = 'audio';
      } else if (type == 'pdf' || type == 'file') {
        deletedType = 'file';
      } else {
        deletedType = 'text';
      }

      await doc.reference.update({
        'isDeleted': true,
        'deletedType': deletedType,
        'deletedBy': _currentUser.uid,
        'deletedByName': myName,
        'text': '',
        'fileUrl': '',
        'fileName': '',
        'fileSize': '',
        'reactions': FieldValue.delete(),
      });

      final latestSnap = await FirebaseFirestore.instance
          .collection('chats')
          .doc(_chatId)
          .collection('messages')
          .orderBy('timestamp', descending: true)
          .limit(1)
          .get();

      if (latestSnap.docs.isNotEmpty && latestSnap.docs.first.id == doc.id) {
        await FirebaseFirestore.instance.collection('chats').doc(_chatId).set({
          'lastMessage': '$myName deleted a $deletedType',
          'lastMessageType': 'deleted',
        }, SetOptions(merge: true));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('ডিলিট করতে সমস্যা হয়েছে: $e')),
        );
      }
    }
  }

  Future<void> _openFileUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication) && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ফাইলটি ওপেন করা যায়নি।')));
    }
  }

  String _formatTime(Timestamp? timestamp) {
    if (timestamp == null) return '...';
    final dt = timestamp.toDate();
    final dateStr =
        '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';
    final hour = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final timeStr =
        '$hour:${dt.minute.toString().padLeft(2, '0')} ${dt.hour >= 12 ? 'PM' : 'AM'}';
    return '$dateStr, $timeStr';
  }

  Widget _buildMessageContent(
    Map<String, dynamic> data,
    Color accentColor,
    Color textColor,
    Color subTextColor,
    AppPalette palette,
    bool isMe,
  ) {
    if (data['isDeleted'] == true) {
      final deletedType = (data['deletedType'] ?? 'text').toString();
      final deletedByName = (data['deletedByName'] ?? widget.receiverName).toString().trim();
      final who = isMe ? 'You' : (deletedByName.isNotEmpty ? deletedByName : widget.receiverName);

      return Text(
        '$who deleted a $deletedType',
        style: GoogleFonts.notoSansBengali(
          fontSize: 14,
          fontStyle: FontStyle.italic,
          color: subTextColor,
        ),
      );
    }

    final type = (data['type'] ?? 'text').toString();
    final text = _normalizeSpaces((data['text'] ?? '').toString());
    final fileUrl = (data['fileUrl'] ?? '').toString();
    final fileName = (data['fileName'] ?? text).toString();
    final fileSize = (data['fileSize'] ?? '').toString();
    final isDark = palette.isDark;

    if (type == 'call') {
      final isVideo = data['isVideo'] == true;
      final isMissed = (data['callStatus'] ?? '') == 'missed';
      final durationSec = (data['durationSec'] as num?)?.toInt() ?? 0;
      final iconColor = isMissed ? Colors.redAccent : (isDark ? const Color(0xFF00E676) : const Color(0xFF16A34A));
      return InkWell(
        onTap: () => _startCall(isVideo),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(color: iconColor.withOpacity(isDark ? 0.16 : 0.10), borderRadius: BorderRadius.circular(10)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircleAvatar(
                radius: 17,
                backgroundColor: iconColor.withOpacity(0.20),
                child: Icon(
                  isMissed ? Icons.call_missed : (isVideo ? Icons.videocam_rounded : Icons.call_rounded),
                  color: iconColor,
                  size: 19,
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isMissed ? (isVideo ? 'Missed video call' : 'Missed voice call') : (isVideo ? 'Video call' : 'Voice call'),
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: isMissed ? Colors.redAccent : textColor),
                  ),
                  Text(
                    isMissed ? 'Tap to call back' : 'Duration: ${CallLogHelper.formatDuration(durationSec)}',
                    style: TextStyle(fontSize: 12, color: subTextColor),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    if (type == 'text' || fileUrl.isEmpty) {
      return Text(text, style: GoogleFonts.notoSansBengali(fontSize: 15, color: textColor, height: 1.35));
    }

    if (type == 'image') {
      final name = fileName.isNotEmpty ? fileName : 'image.jpg';
      return GestureDetector(
        onTap: () => _openInAppMediaViewer(url: fileUrl, fileName: name, isVideo: false, accentColor: accentColor),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.network(
                    fileUrl,
                    width: 220,
                    height: 220,
                    cacheWidth: 480,
                    filterQuality: FilterQuality.medium,
                    fit: BoxFit.cover,
                    loadingBuilder: (_, child, prog) => prog == null
                        ? child
                        : Container(
                            width: 220,
                            height: 220,
                            color: Colors.black12,
                            alignment: Alignment.center,
                            child: CircularProgressIndicator(strokeWidth: 2.5, color: accentColor),
                          ),
                    errorBuilder: (_, __, ___) =>
                        const SizedBox(width: 220, height: 140, child: Center(child: Icon(Icons.broken_image, size: 40))),
                  ),
                ),
                Positioned(
                  right: 6,
                  bottom: 6,
                  child: GestureDetector(
                    onTap: () => _downloadMediaToPhone(url: fileUrl, fileName: name, mediaType: 'image'),
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                      child: const Icon(Icons.download_rounded, color: Colors.white, size: 18),
                    ),
                  ),
                ),
              ],
            ),
            if (fileSize.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(fileSize, style: TextStyle(fontSize: 11, color: subTextColor)),
            ],
          ],
        ),
      );
    }

    if (type == 'video') {
      final name = fileName.isNotEmpty ? fileName : 'video.mp4';
      return GestureDetector(
        onTap: () => _openInAppMediaViewer(url: fileUrl, fileName: name, isVideo: true, accentColor: accentColor),
        child: Container(
          width: 225,
          height: 155,
          decoration: BoxDecoration(color: const Color(0xFF141A21), borderRadius: BorderRadius.circular(12)),
          child: Stack(
            alignment: Alignment.center,
            children: [
              const Icon(Icons.movie_rounded, size: 58, color: Colors.white12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: accentColor.withOpacity(0.92), shape: BoxShape.circle),
                child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 34),
              ),
              if (fileSize.isNotEmpty)
                Positioned(
                  left: 8,
                  bottom: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),
                    child: Text(fileSize, style: const TextStyle(color: Colors.white, fontSize: 11)),
                  ),
                ),
              Positioned(
                right: 8,
                bottom: 8,
                child: GestureDetector(
                  onTap: () => _downloadMediaToPhone(url: fileUrl, fileName: name, mediaType: 'video'),
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                    child: const Icon(Icons.download_rounded, color: Colors.white, size: 18),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    IconData iconData = Icons.insert_drive_file;
    Color iconColor = isDark ? const Color(0xFF66B8FF) : accentColor;
    final lowerName = fileName.toLowerCase();
    if (type == 'pdf') {
      iconData = Icons.picture_as_pdf;
      iconColor = Colors.redAccent;
    } else if (type == 'audio') {
      iconData = Icons.audiotrack_rounded;
      iconColor = isDark ? const Color(0xFFC084FC) : Colors.deepPurple;
    } else if (['.zip', '.rar', '.7z'].any(lowerName.endsWith)) {
      iconData = Icons.folder_zip_rounded;
      iconColor = Colors.amber.shade700;
    } else if (lowerName.endsWith('.apk')) {
      iconData = Icons.android_rounded;
      iconColor = isDark ? const Color(0xFF00E676) : Colors.green.shade700;
    } else if (['.doc', '.docx', '.txt'].any(lowerName.endsWith)) {
      iconData = Icons.description_rounded;
      iconColor = isDark ? const Color(0xFF60A5FA) : Colors.blue.shade700;
    }

    return InkWell(
      onTap: () => _openFileUrl(fileUrl),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: isDark ? Colors.white.withOpacity(0.08) : Colors.black.withOpacity(0.045),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(backgroundColor: iconColor.withOpacity(0.18), child: Icon(iconData, color: iconColor)),
            const SizedBox(width: 10),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    fileName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: textColor),
                  ),
                  Text(
                    '${fileSize.isNotEmpty ? '$fileSize • ' : ''}ট্যাপ করে খুলুন',
                    style: TextStyle(fontSize: 11, color: subTextColor),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            IconButton(
              icon: Icon(Icons.download_rounded, size: 22, color: iconColor),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
              onPressed: () => _downloadMediaToPhone(url: fileUrl, fileName: fileName, mediaType: 'file'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.of(context);
    final isDark = palette.isDark;

    return ValueListenableBuilder<Color>(
      valueListenable: AppSettingsController.chatThemeColor,
      builder: (context, chatColor, _) => ValueListenableBuilder<String?>(
        valueListenable: AppSettingsController.chatThemeImage,
        builder: (context, chatImagePath, _) {
          final isDefaultBg = chatColor.value == AppSettingsController.defaultChatBgColor.value;
          final theme = _ResolvedChatTheme.from(rawThemeColor: chatColor, isDefaultBg: isDefaultBg, palette: palette);
          final hasChatBgImage = chatImagePath != null && File(chatImagePath).existsSync();

          return StreamBuilder<DocumentSnapshot>(
            stream: _chatDocStream,
            builder: (context, chatSnap) {
              final chatData = chatSnap.data?.data() as Map<String, dynamic>?;
              final typingMap = chatData?['typing'] as Map<String, dynamic>?;
              final isReceiverTyping = typingMap?[widget.receiverId] == true;

              return AnnotatedRegion<SystemUiOverlayStyle>(
                value: _chatOverlayStyle(isDark),
                child: Scaffold(
                  backgroundColor: Colors.transparent,
                  appBar: AppBar(
                    backgroundColor: theme.barStartColor,
                    foregroundColor: Colors.white,
                    systemOverlayStyle: _chatOverlayStyle(isDark),
                    elevation: 0,
                    titleSpacing: 0,
                    flexibleSpace: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [theme.barStartColor, theme.barEndColor],
                        ),
                      ),
                    ),
                    title: GestureDetector(
                      onTap: () => _showReceiverProfileDialog(palette),
                      behavior: HitTestBehavior.opaque,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 12.0),
                        child: Row(
                          children: [
                            NotificationAndPresenceService.buildUserAvatarWithStatus(
                              userId: widget.receiverId,
                              dotSize: 11,
                              showOfflineTime: false,
                              avatar: CircleAvatar(
                                radius: 18,
                                backgroundColor: Colors.white24,
                                child: Text(
                                  widget.receiverName.isNotEmpty ? widget.receiverName[0].toUpperCase() : 'U',
                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: StreamBuilder<DocumentSnapshot>(
                                stream: _receiverUserStream,
                                builder: (context, snap) {
                                  final statusText = NotificationAndPresenceService.formatLastSeen(
                                    snap.data?.data() as Map<String, dynamic>?,
                                  );
                                  return Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        widget.receiverName,
                                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      if (statusText.isNotEmpty)
                                        Text(
                                          statusText,
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            color: Color(0xFF00E676),
                                            fontWeight: FontWeight.w600,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                    ],
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    actions: [
                      IconButton(icon: const Icon(Icons.call), onPressed: () => _startCall(false)),
                      IconButton(icon: const Icon(Icons.videocam), onPressed: () => _startCall(true)),
                    ],
                  ),
                  body: AppThemeBackground(
                    overrideImagePath: hasChatBgImage ? chatImagePath : null,
                    child: Column(
                      children: [
                        if (_isLoadingMore)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2, color: theme.accentOnSurface),
                            ),
                          ),
                        Expanded(
                          child: StreamBuilder<QuerySnapshot>(
                            stream: _messagesStream,
                            builder: (context, snapshot) {
                              if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
                                return Center(child: CircularProgressIndicator(color: theme.accentOnSurface));
                              }
                              final messages = snapshot.data?.docs ?? [];
                              _lastFetchedCount = messages.length;

                              if (messages.isEmpty && _pendingUploads.isEmpty) {
                                return Center(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                                    decoration: BoxDecoration(
                                      color: hasChatBgImage ? Colors.black54 : theme.receivedBubbleColor.withOpacity(0.85),
                                      borderRadius: BorderRadius.circular(14),
                                      border: hasChatBgImage ? null : Border.all(color: theme.receivedBubbleBorder),
                                    ),
                                    child: Text(
                                      'এখনো কোনো মেসেজ নেই।\nনিচে লিখে কথোপকথন শুরু করুন!',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(color: hasChatBgImage ? Colors.white : palette.secondaryText),
                                    ),
                                  ),
                                );
                              }

                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                if (mounted) _markMessagesAsSeen(messages);
                              });

                              final latestTexts = <String, String>{};
                              for (final mDoc in messages) {
                                final mData = mDoc.data() as Map<String, dynamic>;
                                if ((mData['type'] ?? 'text') == 'text' && mData['isDeleted'] != true) {
                                  latestTexts[mDoc.id] = _normalizeSpaces((mData['text'] ?? '').toString());
                                }
                              }

                              return ListView.builder(
                                controller: _scrollController,
                                reverse: true,
                                addAutomaticKeepAlives: false,
                                addRepaintBoundaries: true,
                                cacheExtent: 600,
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
                                itemCount: _pendingUploads.length + messages.length,
                                itemBuilder: (context, index) {
                                  if (index < _pendingUploads.length) {
                                    return _buildPendingUploadBubble(_pendingUploads[index], theme);
                                  }

                                  final doc = messages[index - _pendingUploads.length];
                                  final data = doc.data() as Map<String, dynamic>;
                                  final type = (data['type'] ?? 'text').toString();

                                  if (type == 'system_reaction' || type == 'system_delete_notification') {
                                    return const SizedBox.shrink();
                                  }

                                  final isMe = data['senderId'] == _currentUser.uid;
                                  final isDeleted = data['isDeleted'] == true;
                                  final time = _formatTime(data['timestamp'] as Timestamp?);
                                  final isSeen = data['isSeen'] == true;
                                  final isEdited = data['isEdited'] == true;
                                  final isCallMsg = type == 'call';
                                  final isQuickReaction = type == 'quick_reaction' && !isDeleted;
                                  final replyData = data['replyTo'] as Map<String, dynamic>?;
                                  final replyId = (replyData?['id'] ?? '').toString();
                                  final resolvedReplyText = replyData == null
                                      ? ''
                                      : ((replyId.isNotEmpty && latestTexts.containsKey(replyId))
                                          ? latestTexts[replyId]!
                                          : _normalizeSpaces((replyData['text'] ?? '').toString()));

                                  final bubbleTextColor = isMe ? theme.sentTextColor : theme.receivedTextColor;
                                  final metaTextColor = isMe ? theme.sentMetaColor : theme.receivedMetaColor;

                                  return Dismissible(
                                    key: ValueKey(doc.id),
                                    direction: isDeleted ? DismissDirection.none : DismissDirection.horizontal,
                                    confirmDismiss: (_) async {
                                      _selectReplyMessage(doc.id, data, isMe);
                                      return false;
                                    },
                                    background: Align(
                                      alignment: Alignment.centerLeft,
                                      child: Padding(
                                        padding: const EdgeInsets.only(left: 16),
                                        child: CircleAvatar(
                                          radius: 16,
                                          backgroundColor: theme.accentColor.withOpacity(0.22),
                                          child: Icon(Icons.reply, size: 18, color: theme.accentOnSurface),
                                        ),
                                      ),
                                    ),
                                    secondaryBackground: Align(
                                      alignment: Alignment.centerRight,
                                      child: Padding(
                                        padding: const EdgeInsets.only(right: 16),
                                        child: CircleAvatar(
                                          radius: 16,
                                          backgroundColor: theme.accentColor.withOpacity(0.22),
                                          child: Icon(Icons.reply, size: 18, color: theme.accentOnSurface),
                                        ),
                                      ),
                                    ),
                                    child: Align(
                                      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                                      child: Column(
                                        crossAxisAlignment: isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                                        children: [
                                          GestureDetector(
                                            onLongPress: isDeleted
                                                ? null
                                                : () => _showMessengerMessageMenu(doc, data, isMe, theme.accentColor, palette),
                                            child: isQuickReaction
                                                ? Padding(
                                                    padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                                                    child: Column(
                                                      crossAxisAlignment:
                                                          isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                                                      children: [
                                                        if (replyData != null)
                                                          Container(
                                                            margin: const EdgeInsets.only(bottom: 4),
                                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                                                            constraints: BoxConstraints(
                                                              maxWidth: MediaQuery.of(context).size.width * 0.65,
                                                            ),
                                                            decoration: BoxDecoration(
                                                              color: theme.receivedBubbleColor,
                                                              borderRadius: BorderRadius.circular(10),
                                                              border: Border(
                                                                left: BorderSide(color: theme.accentOnSurface, width: 3),
                                                              ),
                                                            ),
                                                            child: Column(
                                                              crossAxisAlignment: CrossAxisAlignment.start,
                                                              children: [
                                                                Text(
                                                                  (replyData['senderName'] ?? '').toString(),
                                                                  style: TextStyle(
                                                                    fontSize: 11,
                                                                    fontWeight: FontWeight.bold,
                                                                    color: theme.accentOnSurface,
                                                                  ),
                                                                ),
                                                                Text(
                                                                  resolvedReplyText,
                                                                  maxLines: 1,
                                                                  overflow: TextOverflow.ellipsis,
                                                                  style: GoogleFonts.notoSansBengali(
                                                                    fontSize: 12,
                                                                    color: palette.secondaryText,
                                                                  ),
                                                                ),
                                                              ],
                                                            ),
                                                          ),
                                                        Text(
                                                          _normalizeSpaces((data['text'] ?? '❤️').toString()),
                                                          style: const TextStyle(fontSize: 44, height: 1.1),
                                                        ),
                                                        const SizedBox(height: 2),
                                                        Row(
                                                          mainAxisSize: MainAxisSize.min,
                                                          children: [
                                                            Text(
                                                              time,
                                                              style: TextStyle(
                                                                fontSize: 10,
                                                                color: hasChatBgImage ? Colors.white70 : palette.secondaryText,
                                                              ),
                                                            ),
                                                            if (isMe) ...[
                                                              const SizedBox(width: 4),
                                                              Icon(
                                                                isSeen ? Icons.done_all_rounded : Icons.check_rounded,
                                                                size: 13,
                                                                color: isSeen
                                                                    ? theme.accentOnSurface
                                                                    : (hasChatBgImage
                                                                        ? Colors.white70
                                                                        : palette.secondaryText),
                                                              ),
                                                            ],
                                                          ],
                                                        ),
                                                      ],
                                                    ),
                                                  )
                                                : Container(
                                                    margin: const EdgeInsets.symmetric(vertical: 4),
                                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                                    constraints: BoxConstraints(
                                                      maxWidth: MediaQuery.of(context).size.width * 0.78,
                                                    ),
                                                    decoration: BoxDecoration(
                                                      gradient: isMe
                                                          ? LinearGradient(
                                                              begin: Alignment.topLeft,
                                                              end: Alignment.bottomRight,
                                                              colors: [theme.sentBubbleStart, theme.sentBubbleEnd],
                                                            )
                                                          : null,
                                                      color: isMe ? null : theme.receivedBubbleColor,
                                                      border: Border.all(
                                                        color: isMe ? theme.sentBubbleBorder : theme.receivedBubbleBorder,
                                                        width: 1.0,
                                                      ),
                                                      borderRadius: BorderRadius.only(
                                                        topLeft: const Radius.circular(16),
                                                        topRight: const Radius.circular(16),
                                                        bottomLeft: Radius.circular(isMe ? 16 : 4),
                                                        bottomRight: Radius.circular(isMe ? 4 : 16),
                                                      ),
                                                      boxShadow: [
                                                        BoxShadow(
                                                          color: isDark ? Colors.black38 : theme.accentColor.withAlpha(18),
                                                          blurRadius: 6,
                                                          offset: const Offset(0, 2),
                                                        ),
                                                      ],
                                                    ),
                                                    child: Column(
                                                      crossAxisAlignment: CrossAxisAlignment.start,
                                                      children: [
                                                        if (replyData != null && !isDeleted)
                                                          Container(
                                                            margin: const EdgeInsets.only(bottom: 6),
                                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                                            decoration: BoxDecoration(
                                                              color: isDark
                                                                  ? Colors.black.withOpacity(0.24)
                                                                  : theme.accentColor.withOpacity(0.09),
                                                              borderRadius: BorderRadius.circular(8),
                                                              border: Border(
                                                                left: BorderSide(color: theme.accentOnSurface, width: 3),
                                                              ),
                                                            ),
                                                            child: Column(
                                                              crossAxisAlignment: CrossAxisAlignment.start,
                                                              children: [
                                                                Text(
                                                                  (replyData['senderName'] ?? '').toString(),
                                                                  style: TextStyle(
                                                                    fontSize: 11,
                                                                    fontWeight: FontWeight.bold,
                                                                    color: theme.accentOnSurface,
                                                                  ),
                                                                ),
                                                                const SizedBox(height: 2),
                                                                Text(
                                                                  resolvedReplyText,
                                                                  maxLines: 2,
                                                                  overflow: TextOverflow.ellipsis,
                                                                  style: GoogleFonts.notoSansBengali(
                                                                    fontSize: 12,
                                                                    color: metaTextColor,
                                                                  ),
                                                                ),
                                                              ],
                                                            ),
                                                          ),
                                                        _buildMessageContent(
                                                          data,
                                                          theme.accentColor,
                                                          bubbleTextColor,
                                                          metaTextColor,
                                                          palette,
                                                          isMe,
                                                        ),
                                                        const SizedBox(height: 4),
                                                        Row(
                                                          mainAxisSize: MainAxisSize.min,
                                                          mainAxisAlignment: MainAxisAlignment.end,
                                                          children: [
                                                            if (isEdited && !isDeleted)
                                                              Padding(
                                                                padding: const EdgeInsets.only(right: 5),
                                                                child: Text(
                                                                  'Edited',
                                                                  style: TextStyle(
                                                                    fontSize: 10,
                                                                    fontStyle: FontStyle.italic,
                                                                    color: metaTextColor,
                                                                  ),
                                                                ),
                                                              ),
                                                            Text(time, style: TextStyle(fontSize: 10, color: metaTextColor)),
                                                            if (isMe && !isCallMsg && !isDeleted) ...[
                                                              const SizedBox(width: 4),
                                                              Icon(
                                                                isSeen ? Icons.done_all_rounded : Icons.check_rounded,
                                                                size: 13,
                                                                color: isSeen ? theme.accentOnSurface : metaTextColor,
                                                              ),
                                                              const SizedBox(width: 2),
                                                              Text(
                                                                isSeen ? 'Seen' : 'Sent',
                                                                style: TextStyle(
                                                                  fontSize: 10,
                                                                  fontWeight: isSeen ? FontWeight.bold : FontWeight.normal,
                                                                  color: isSeen ? theme.accentOnSurface : metaTextColor,
                                                                ),
                                                              ),
                                                            ],
                                                          ],
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                          ),
                                          if (!isDeleted)
                                            _buildReactionBadges(doc, data, isMe, theme.accentColor, palette),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              );
                            },
                          ),
                        ),
                        if (isReceiverTyping)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Container(
                              margin: const EdgeInsets.only(left: 14, bottom: 6, top: 2),
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                              decoration: BoxDecoration(
                                color: theme.receivedBubbleColor,
                                border: Border.all(color: theme.receivedBubbleBorder, width: 1.0),
                                borderRadius: const BorderRadius.only(
                                  topLeft: Radius.circular(16),
                                  topRight: Radius.circular(16),
                                  bottomLeft: Radius.circular(4),
                                  bottomRight: Radius.circular(16),
                                ),
                              ),
                              child: _AnimatedWaitIndicator(color: theme.accentOnSurface),
                            ),
                          ),
                        Container(
                          decoration: BoxDecoration(
                            color: theme.inputBarBg,
                            border: Border(top: BorderSide(color: theme.inputBorderColor, width: 1.0)),
                          ),
                          child: SafeArea(
                            top: false,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (_replyingTo != null)
                                    Container(
                                      margin: const EdgeInsets.only(bottom: 6, left: 4, right: 4),
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                      decoration: BoxDecoration(
                                        color: palette.inputBackground,
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border(left: BorderSide(color: theme.accentOnSurface, width: 4)),
                                      ),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  'Replying to ${_replyingTo!['senderName']}',
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.bold,
                                                    color: theme.accentOnSurface,
                                                  ),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  _normalizeSpaces((_replyingTo!['text'] ?? '').toString()),
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: GoogleFonts.notoSansBengali(fontSize: 13, color: palette.secondaryText),
                                                ),
                                              ],
                                            ),
                                          ),
                                          IconButton(
                                            icon: const Icon(Icons.close, size: 18),
                                            color: palette.secondaryText,
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(),
                                            onPressed: () => setState(() => _replyingTo = null),
                                          ),
                                        ],
                                      ),
                                    ),
                                  Row(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      IconButton(
                                        icon: Icon(Icons.attach_file, color: theme.accentOnSurface),
                                        onPressed: _pickAndSendFile,
                                      ),
                                      Expanded(
                                        child: _NativeAndroidChatInput(
                                          key: const ValueKey('native_chat_input'),
                                          controller: _nativeInputController,
                                          palette: palette,
                                          borderColor: theme.inputBorderColor,
                                          onChanged: _onTextChanged,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      AnimatedSwitcher(
                                        duration: const Duration(milliseconds: 160),
                                        transitionBuilder: (child, anim) => ScaleTransition(scale: anim, child: child),
                                        child: _hasInputText
                                            ? Container(
                                                key: const ValueKey('send_action_btn'),
                                                width: 46,
                                                height: 46,
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  gradient: LinearGradient(
                                                    begin: Alignment.topLeft,
                                                    end: Alignment.bottomRight,
                                                    colors: [theme.barEndColor, theme.barStartColor],
                                                  ),
                                                ),
                                                child: IconButton(
                                                  icon: const Icon(Icons.send, color: Colors.white, size: 20),
                                                  onPressed: _sendMessage,
                                                ),
                                              )
                                            : GestureDetector(
                                                key: const ValueKey('quick_react_heart'),
                                                behavior: HitTestBehavior.opaque,
                                                onTap: _sendQuickReaction,
                                                child: Container(
                                                  width: 46,
                                                  height: 46,
                                                  alignment: Alignment.center,
                                                  child: const Text('❤️', style: TextStyle(fontSize: 27, height: 1.1)),
                                                ),
                                              ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _InAppMediaViewerScreen extends StatefulWidget {
  final String url, fileName;
  final bool isVideo;
  final Color accentColor;
  final Dio dio;

  const _InAppMediaViewerScreen({
    required this.url,
    required this.fileName,
    required this.isVideo,
    required this.accentColor,
    required this.dio,
  });

  @override
  State<_InAppMediaViewerScreen> createState() => _InAppMediaViewerScreenState();
}

class _InAppMediaViewerScreenState extends State<_InAppMediaViewerScreen> {
  static const MethodChannel _nativeChannel = MethodChannel('com.universal.messenger/icon');
  VideoPlayerController? _videoController;
  bool _videoReady = false, _videoError = false, _isMuted = false, _isDownloading = false;
  double _downloadProgress = 0.0;

  @override
  void initState() {
    super.initState();
    if (widget.isVideo) _initVideo();
  }

  Future<void> _initVideo() async {
    try {
      final ctrl = VideoPlayerController.networkUrl(Uri.parse(widget.url));
      _videoController = ctrl;
      await ctrl.initialize();
      ctrl.addListener(_onVideoTick);
      await ctrl.play();
      if (mounted) setState(() => _videoReady = true);
    } catch (_) {
      if (mounted) setState(() => _videoError = true);
    }
  }

  void _onVideoTick() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _videoController?.removeListener(_onVideoTick);
    _videoController?.dispose();
    super.dispose();
  }

  String _fmtDuration(Duration d) {
    final mins = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final secs = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return d.inHours > 0 ? '${d.inHours}:$mins:$secs' : '$mins:$secs';
  }

  Future<void> _downloadToGallery() async {
    if (_isDownloading) return;
    setState(() {
      _isDownloading = true;
      _downloadProgress = 0.0;
    });
    final safeTempName =
        'viewer_${DateTime.now().millisecondsSinceEpoch}_${widget.fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_')}';
    final tempFile = File('${Directory.systemTemp.path}/$safeTempName');
    try {
      await widget.dio.download(
        widget.url,
        tempFile.path,
        options: Options(followRedirects: true, maxRedirects: 6),
        onReceiveProgress: (r, t) {
          if (t > 0 && mounted) setState(() => _downloadProgress = r / t);
        },
      );
      final saved = await _nativeChannel.invokeMethod<bool>('saveMediaFile', {
        'path': tempFile.path,
        'fileName': widget.fileName,
        'mediaType': widget.isVideo ? 'video' : 'image',
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
          saved == true
              ? (widget.isVideo ? 'ভিডিও গ্যালারিতে সেভ হয়েছে!' : 'ছবি গ্যালারিতে সেভ হয়েছে!')
              : 'সেভ করতে সমস্যা হয়েছে।',
        ),
        backgroundColor: saved == true ? const Color(0xFF2E7D32) : Colors.red.shade700,
      ));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('ডাউনলোড ব্যর্থ হয়েছে: $e'), backgroundColor: Colors.red.shade700),
        );
      }
    } finally {
      try {
        if (await tempFile.exists()) await tempFile.delete();
      } catch (_) {}
      if (mounted) {
        setState(() {
          _isDownloading = false;
          _downloadProgress = 0.0;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final vc = _videoController;
    final isPlaying = vc?.value.isPlaying == true;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black87,
          foregroundColor: Colors.white,
          title: Text(
            widget.isVideo ? 'ভিডিও' : widget.fileName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15),
          ),
          actions: [
            if (_isDownloading)
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Text(
                    _downloadProgress > 0 ? '${(_downloadProgress * 100).toStringAsFixed(0)}%' : '...',
                    style: const TextStyle(color: Colors.lightGreenAccent, fontWeight: FontWeight.bold),
                  ),
                ),
              )
            else
              IconButton(
                icon: const Icon(Icons.download_rounded),
                tooltip: 'গ্যালারিতে সেভ করুন',
                onPressed: _downloadToGallery,
              ),
          ],
        ),
        body: Column(
          children: [
            if (_isDownloading)
              LinearProgressIndicator(
                value: _downloadProgress > 0 ? _downloadProgress : null,
                color: widget.accentColor,
                minHeight: 3,
              ),
            Expanded(
              child: Center(
                child: widget.isVideo
                    ? _buildVideoBody(vc, isPlaying)
                    : InteractiveViewer(
                        minScale: 0.8,
                        maxScale: 4.0,
                        child: Image.network(
                          widget.url,
                          fit: BoxFit.contain,
                          loadingBuilder: (_, child, prog) => prog == null
                              ? child
                              : CircularProgressIndicator(
                                  value: (prog.expectedTotalBytes ?? 0) > 0
                                      ? prog.cumulativeBytesLoaded / prog.expectedTotalBytes!
                                      : null,
                                  color: widget.accentColor,
                                ),
                          errorBuilder: (_, __, ___) => const Column(mainAxisSize: MainAxisSize.min, children: [
                            Icon(Icons.broken_image, color: Colors.white54, size: 54),
                            SizedBox(height: 8),
                            Text('ছবিটি লোড করা যায়নি', style: TextStyle(color: Colors.white70)),
                          ]),
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVideoBody(VideoPlayerController? vc, bool isPlaying) {
    if (_videoError) {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.error_outline, color: Colors.redAccent, size: 48),
        const SizedBox(height: 10),
        const Text('ভিডিও প্লে করা যায়নি', style: TextStyle(color: Colors.white70)),
        const SizedBox(height: 12),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(backgroundColor: widget.accentColor, foregroundColor: Colors.white),
          icon: const Icon(Icons.download_rounded),
          label: const Text('ডাউনলোড করে দেখুন'),
          onPressed: _downloadToGallery,
        ),
      ]);
    }
    if (!_videoReady || vc == null) return CircularProgressIndicator(color: widget.accentColor);

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Expanded(
          child: Center(
            child: GestureDetector(
              onTap: () => vc.value.isPlaying ? vc.pause() : vc.play(),
              child: AspectRatio(
                aspectRatio: vc.value.aspectRatio > 0 ? vc.value.aspectRatio : (16 / 9),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    VideoPlayer(vc),
                    if (!isPlaying)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                        child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 42),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Container(
            color: Colors.black87,
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                VideoProgressIndicator(
                  vc,
                  allowScrubbing: true,
                  colors: VideoProgressColors(
                    playedColor: widget.accentColor,
                    bufferedColor: Colors.white30,
                    backgroundColor: Colors.white12,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    IconButton(
                      icon: Icon(
                        isPlaying ? Icons.pause_circle_filled : Icons.play_circle_filled,
                        color: Colors.white,
                        size: 30,
                      ),
                      onPressed: () => vc.value.isPlaying ? vc.pause() : vc.play(),
                    ),
                    Text(
                      '${_fmtDuration(vc.value.position)} / ${_fmtDuration(vc.value.duration)}',
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: Icon(_isMuted ? Icons.volume_off : Icons.volume_up, color: Colors.white),
                      onPressed: () => setState(() {
                        _isMuted = !_isMuted;
                        vc.setVolume(_isMuted ? 0.0 : 1.0);
                      }),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _AnimatedWaitIndicator extends StatefulWidget {
  final Color color;
  const _AnimatedWaitIndicator({required this.color});
  @override
  State<_AnimatedWaitIndicator> createState() => _AnimatedWaitIndicatorState();
}

class _AnimatedWaitIndicatorState extends State<_AnimatedWaitIndicator> with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _controller,
        builder: (_, __) => Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text('wait', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: widget.color)),
            const SizedBox(width: 2),
            ...List.generate(3, (index) {
              final wave = math.sin((_controller.value * 2 * math.pi) - (index * 0.9));
              return Transform.translate(
                offset: Offset(0, wave > 0 ? -wave * 4.5 : 0.0),
                child: Opacity(
                  opacity: 0.35 + (0.65 * ((wave + 1) / 2)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 1),
                    child: Text(
                      '.',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, height: 0.9, color: widget.color),
                    ),
                  ),
                ),
              );
            }),
          ],
        ),
      );
}
