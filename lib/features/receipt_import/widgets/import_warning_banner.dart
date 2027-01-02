import 'package:flutter/material.dart';
import 'package:spendly/features/receipt_import/models/receipt_import_result.dart';

class ImportWarningBanner extends StatelessWidget {
  final ImportWarning warning;

  const ImportWarningBanner({super.key, required this.warning});

  @override
  Widget build(BuildContext context) {
    final isErrorTone = warning.type == ImportWarningType.duplicateDetected ||
        warning.type == ImportWarningType.failedOrPendingPayment ||
        warning.type == ImportWarningType.incomingOrNonExpense;

    final accentColor = isErrorTone ? Colors.red.shade600 : Colors.amber.shade800;
    final bgColor = isErrorTone
        ? Colors.red.withValues(alpha: 0.10)
        : Colors.amber.withValues(alpha: 0.14);
    final borderColor = accentColor.withValues(alpha: 0.35);

    final icon = switch (warning.type) {
      ImportWarningType.duplicateDetected => Icons.content_copy_rounded,
      ImportWarningType.failedOrPendingPayment => Icons.error_outline_rounded,
      ImportWarningType.incomingOrNonExpense => Icons.swap_horiz_rounded,
      ImportWarningType.ambiguousAmount => Icons.currency_rupee_rounded,
      ImportWarningType.uncertainDate => Icons.event_busy_rounded,
      ImportWarningType.ocrUnreadable => Icons.document_scanner_outlined,
    };

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: accentColor),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  warning.title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: accentColor,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  warning.message,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        height: 1.35,
                      ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
