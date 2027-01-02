import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:spendly/features/receipt_import/models/shared_receipt_item.dart';

/// Phase 1 Intake Verification Sheet:
/// Confirms the shared or picked screenshot was securely copied, validated,
/// queued per-screenshot, and gated behind Auth + AppLock + Hive readiness.
/// Phase 2–4 will replace the body with ML Kit OCR parsing and the editable
/// transaction review form.
class SharedReceiptIntakeSheet extends StatelessWidget {
  final SharedReceiptItem item;
  final int remainingAfterCurrent;
  final VoidCallback onOpenManualAdd;
  final VoidCallback onDismiss;
  final ImageProvider? previewImage;

  const SharedReceiptIntakeSheet({
    super.key,
    required this.item,
    required this.remainingAfterCurrent,
    required this.onOpenManualAdd,
    required this.onDismiss,
    this.previewImage,
  });

  static Future<void> show(
    BuildContext context, {
    required SharedReceiptItem item,
    required int remainingAfterCurrent,
    required VoidCallback onOpenManualAdd,
    required Future<void> Function() onCompleteOrDiscard,
    ImageProvider? previewImage,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      isDismissible: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return SharedReceiptIntakeSheet(
          item: item,
          remainingAfterCurrent: remainingAfterCurrent,
          previewImage: previewImage,
          onOpenManualAdd: () {
            Navigator.of(sheetCtx).pop();
            onOpenManualAdd();
          },
          onDismiss: () {
            Navigator.of(sheetCtx).pop();
          },
        );
      },
    );
    await onCompleteOrDiscard();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final sourceLabel = item.source == SharedReceiptSource.shareSheet
        ? 'Received via Share Sheet'
        : 'Selected from Gallery';

    return SafeArea(
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: theme.cardTheme.color ?? colorScheme.surface,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(
            color: colorScheme.outline.withValues(alpha: isDark ? 0.35 : 0.6),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.12),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: colorScheme.onSurfaceVariant.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: colorScheme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    Icons.receipt_long_rounded,
                    color: colorScheme.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Payment Screenshot Ready',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        remainingAfterCurrent > 0
                            ? '$sourceLabel • $remainingAfterCurrent more queued'
                            : sourceLabel,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (!kIsWeb)
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  height: 180,
                  width: double.infinity,
                  color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                  child: Image(
                    image: previewImage ?? FileImage(File(item.filePath)),
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stackTrace) => Center(
                      child: Icon(
                        Icons.broken_image_outlined,
                        size: 36,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colorScheme.primary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.verified_user_outlined,
                    size: 18,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Screenshot validated in private cache. Automatic GPay OCR & expense review will connect here next.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurface,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: onDismiss,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: const Text('Dismiss'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: onOpenManualAdd,
                    icon: const Icon(Icons.edit_note_rounded, size: 18),
                    label: const Text('Add Manually'),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
