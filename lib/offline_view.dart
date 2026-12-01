import 'package:flutter/material.dart';

import 'config.dart';
import 'offline_store.dart';

String timeAgo(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'الآن';
  if (d.inMinutes < 60) return 'قبل ${d.inMinutes} دقيقة';
  if (d.inHours < 24) return 'قبل ${d.inHours} ساعة';
  return 'قبل ${d.inDays} يوم';
}

/// Native screen shown when there is no internet and the requested page has
/// not been saved.
class OfflineView extends StatelessWidget {
  final VoidCallback onRetry;
  final ValueChanged<Snapshot> onOpenSnapshot;

  const OfflineView({
    super.key,
    required this.onRetry,
    required this.onOpenSnapshot,
  });

  @override
  Widget build(BuildContext context) {
    final saved = OfflineStore.instance.all;
    final theme = Theme.of(context);
    return ColoredBox(
      color: theme.colorScheme.surface,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
        children: [
          Image.asset('assets/logo.png', height: 56),
          const SizedBox(height: 32),
          const Icon(Icons.wifi_off_rounded, size: 64, color: AppConfig.brand),
          const SizedBox(height: 16),
          Text('لا يوجد اتصال بالإنترنت',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Text(
            saved.isEmpty
                ? 'تحقق من اتصالك ثم حاول مرة أخرى.'
                : 'هذه الصفحة غير محفوظة. يمكنك تصفح الصفحات المحفوظة أدناه.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 20),
          Center(
            child: FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('إعادة المحاولة'),
            ),
          ),
          if (saved.isNotEmpty) ...[
            const SizedBox(height: 32),
            Text('الصفحات المحفوظة', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            SavedPagesList(snapshots: saved, onOpen: onOpenSnapshot),
          ],
        ],
      ),
    );
  }
}

class SavedPagesList extends StatelessWidget {
  final List<Snapshot> snapshots;
  final ValueChanged<Snapshot> onOpen;

  const SavedPagesList(
      {super.key, required this.snapshots, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final s in snapshots)
          Card(
            margin: const EdgeInsets.symmetric(vertical: 4),
            child: ListTile(
              leading: const Icon(Icons.bookmark_outline,
                  color: AppConfig.brand),
              title: Text(s.title,
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text('محفوظة ${timeAgo(s.savedAt)}'),
              onTap: () => onOpen(s),
            ),
          ),
      ],
    );
  }
}
