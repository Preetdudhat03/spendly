import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spendly/core/services/sync_service.dart';
import 'package:spendly/main.dart';

/// Displays a compact status banner on the Home dashboard when offline writes
/// are pending upload or have exhausted automatic retries.
class SyncStatusBanner extends ConsumerWidget {
  const SyncStatusBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final queueAsync = ref.watch(syncQueueStatusProvider);
    final isSyncing = ref.watch(syncStateProvider);

    final status = queueAsync.valueOrNull;
    if (status == null || status.isEmpty) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final hasFailed = status.hasFailed;
    final accentColor = hasFailed ? const Color(0xFFEF4444) : colorScheme.primary;
    final bgColor = accentColor.withValues(alpha: theme.brightness == Brightness.dark ? 0.16 : 0.08);
    final borderColor = accentColor.withValues(alpha: 0.35);

    final String titleText;
    final String subtitleText;
    if (hasFailed) {
      titleText =
          '${status.failedCount} change${status.failedCount == 1 ? '' : 's'} failed to sync';
      subtitleText = status.pendingCount > 0
          ? '${status.pendingCount} more waiting • Tap Retry All to re-upload'
          : 'Tap Retry All to re-upload when online';
    } else {
      titleText = isSyncing
          ? 'Syncing ${status.pendingCount} pending change${status.pendingCount == 1 ? '' : 's'}...'
          : '${status.pendingCount} change${status.pendingCount == 1 ? '' : 's'} waiting to sync';
      subtitleText = 'Saved safely offline on this device';
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: borderColor, width: 1),
        ),
        child: Row(
          children: [
            Icon(
              hasFailed
                  ? Icons.sync_problem_rounded
                  : (isSyncing ? Icons.sync_rounded : Icons.cloud_upload_outlined),
              size: 20,
              color: accentColor,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    titleText,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  Text(
                    subtitleText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: isSyncing
                  ? null
                  : () {
                      if (hasFailed) {
                        ref.read(syncServiceProvider).retryFailedOperations();
                      } else {
                        ref.read(syncServiceProvider).syncNow();
                      }
                    },
              style: TextButton.styleFrom(
                foregroundColor: accentColor,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                hasFailed ? 'Retry All' : (isSyncing ? 'Syncing' : 'Sync Now'),
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
