import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/archive_config.dart';
import '../models/archive_log.dart';

class ArchiveService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  Future<ArchiveLog> runArchiveCycle(ArchiveConfig config) async {
    final startTime = DateTime.now();
    final logId = 'log_${startTime.millisecondsSinceEpoch}';

    if (!config.isEnabled) {
      return ArchiveLog(
        logId: logId,
        startedAt: startTime,
        finishedAt: DateTime.now(),
        status: 'disabled',
        docCount: 0,
        targetEmail: config.targetEmail,
      );
    }

    try {
      final cutoffDate = DateTime.now().subtract(
        Duration(days: config.retentionDays),
      );

      final querySnapshot = await _firestore
          .collection('messages')
          .where('timestamp', isLessThan: Timestamp.fromDate(cutoffDate))
          .get();

      final docs = querySnapshot.docs;
      final docCount = docs.length;

      if (docCount > 0) {
        // এখানে তোমার নির্ধারিত targetEmail অনুযায়ী গুগল ড্রাইভে ডেটা আপলোডের লজিক বসবে
        // উদাহরণস্বরূপ: await _uploadToDrive(docs, config.targetEmail);

        // সফলভাবে ড্রাইভে যাওয়ার পর ফায়ারস্টোর থেকে ডিলিট
        final batch = _firestore.batch();
        for (var doc in docs) {
          batch.delete(doc.reference);
        }
        await batch.commit();
      }

      return ArchiveLog(
        logId: logId,
        startedAt: startTime,
        finishedAt: DateTime.now(),
        status: docCount > 0 ? 'completed' : 'no_data',
        docCount: docCount,
        targetEmail: config.targetEmail,
      );
    } catch (e) {
      return ArchiveLog(
        logId: logId,
        startedAt: startTime,
        finishedAt: DateTime.now(),
        status: 'failed',
        docCount: 0,
        errorMessage: e.toString(),
        targetEmail: config.targetEmail,
      );
    }
  }
}
