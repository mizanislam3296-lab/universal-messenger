import 'import 'package:flutter/foundation.dart';
import '../models/archive_config.dart';
import '../models/archive_log.dart';
import '../services/archive_service.dart';

class ArchiveProvider extends ChangeNotifier {
  final ArchiveService _service = ArchiveService();

  ArchiveConfig _config = ArchiveConfig(
    isEnabled: true,
    retentionDays: 1,
    autoArchive: true,
    targetEmail: 'admin@gmail.com',
  );

  ArchiveLog? _lastLog;
  bool _isLoading = false;
  String? _errorMessage;

  ArchiveConfig get config => _config;
  ArchiveLog? get lastLog => _lastLog;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  void updateConfig(ArchiveConfig newConfig) {
    _config = newConfig;
    notifyListeners();
  }

  Future<void> runManualArchive() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      _lastLog = await _service.runArchiveCycle(_config);
    } catch (e) {
      _errorMessage = e.toString();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }
}
