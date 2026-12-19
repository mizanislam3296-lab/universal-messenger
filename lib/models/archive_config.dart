class ArchiveConfig {
  final bool isEnabled;
  final int retentionDays;
  final bool autoArchive;
  final String targetEmail; // ব্যাকআপের জন্য নির্ধারিত জিমেইল

  ArchiveConfig({
    required this.isEnabled,
    required this.retentionDays,
    required this.autoArchive,
    required this.targetEmail,
  });

  factory ArchiveConfig.fromJson(Map<String, dynamic> json) {
    return ArchiveConfig(
      isEnabled: json['isEnabled'] as bool? ?? false,
      retentionDays: json['retentionDays'] as int? ?? 1,
      autoArchive: json['autoArchive'] as bool? ?? true,
      targetEmail: json['targetEmail'] as String? ?? 'default@gmail.com',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'isEnabled': isEnabled,
      'retentionDays': retentionDays,
      'autoArchive': autoArchive,
      'targetEmail': targetEmail,
    };
  }
}
