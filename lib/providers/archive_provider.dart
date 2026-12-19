import 'package:flutter/foundation.dart';
import '../models/archive_config.dart';
import '../models/archive_log.dart';
import '../services/archive_service.dart';

class ArchiveProvider extends ChangeNotifier {
  final ArchiveService _service = ArchiveService();
  ArchiveConfig _config = ArchiveConfig(
    isEnabled: false,
    retentionDays: 30,
    autoArchive: false,
    targetEmail: 'mizanislam3296@gmail.com',
  );
  List<ArchiveLog> _logs = [];
  ArchiveLog? _lastLog;
  bool _isLoading = false;

  ArchiveConfig get config => _config;
  List<ArchiveLog> get logs => _logs;
  ArchiveLog? get lastLog => _lastLog ?? (_logs.isNotEmpty ? _logs.first : null);
  bool get isLoading => _isLoading;

  Future<void> loadArchiveData() async {
    _isLoading = true;
    notifyListeners();
    try {
      // আপনার ArchiveService-এর মেথড অনুযায়ী ডেটা লোড হবে
      _isLoading = false;
      notifyListeners();
    } catch (e) {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> runManualArchive() async {
    if (_isLoading) return;
    _isLoading = true;
    notifyListeners();
    try {
      // ম্যানুয়াল আর্কাইভের কাজ এখানে সম্পন্ন হবে
      _isLoading = false;
      notifyListeners();
    } catch (e) {
      _isLoading = false;
      notifyListeners();
    }
  }

  void updateConfig(ArchiveConfig newConfig) {
    _config = newConfig;
    notifyListeners();
  }

  void addLog(ArchiveLog log) {
    _logs.insert(0, log);
    _lastLog = log;
    notifyListeners();
  }
}
