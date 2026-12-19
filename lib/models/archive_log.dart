class ArchiveLog {
  final String logId;
  final DateTime startedAt;
  final DateTime? finishedAt;
  final String status;
  final int docCount;
  final String? errorMessage;
  final String targetEmail;

  ArchiveLog({
    required this.logId,
    required this.startedAt,
    this.finishedAt,
    required this.status,
    required this.docCount,
    this.errorMessage,
    required this.targetEmail,
  });

  factory ArchiveLog.fromJson(Map<String, dynamic> json) {
    return ArchiveLog(
      logId: json['logId'] as String,
      startedAt: DateTime.parse(json['startedAt'] as String),
      finishedAt: json['finishedAt'] != null
          ? DateTime.parse(json['finishedAt'] as String)
          : null,
      status: json['status'] as String,
      docCount: json['docCount'] as int? ?? 0,
      errorMessage: json['errorMessage'] as String?,
      targetEmail: json['targetEmail'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'logId': logId,
      'startedAt': startedAt.toIso8601String(),
      'finishedAt': finishedAt?.toIso8601String(),
      'status': status,
      'docCount': docCount,
      'errorMessage': errorMessage,
      'targetEmail': targetEmail,
    };
  }
}
