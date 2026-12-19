import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/archive_provider.dart';

class ArchiveScreen extends StatelessWidget {
  const ArchiveScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Data Archive')),
      body: Consumer<ArchiveProvider>(
        builder: (context, provider, child) {
          return Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (provider.lastLog != null) ...[
                  Text('Last Status: ${provider.lastLog!.status}'),
                  Text('Docs Processed: ${provider.lastLog!.docCount}'),
                  const SizedBox(height: 20),
                ],
                ElevatedButton(
                  onPressed: provider.isLoading
                      ? null
                      : () => provider.runManualArchive(),
                  child: provider.isLoading
                      ? const CircularProgressIndicator()
                      : const Text('Run Archive Now'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
