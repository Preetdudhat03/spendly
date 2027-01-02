import 'package:spendly/core/utils/schema_validator.dart';
import 'package:spendly/features/receipt_import/models/parsed_transaction.dart';
import 'package:spendly/features/receipt_import/models/receipt_import_result.dart';
import 'package:spendly/features/receipt_import/services/receipt_category_classifier.dart';
import 'package:spendly/features/receipt_import/services/receipt_duplicate_guard.dart';
import 'package:spendly/models/expense.dart';

class ReceiptValidationService {
  final ReceiptCategoryClassifier _classifier;
  final ReceiptDuplicateGuard _duplicateGuard;

  ReceiptValidationService({
    ReceiptCategoryClassifier? classifier,
    ReceiptDuplicateGuard? duplicateGuard,
  })  : _classifier = classifier ?? ReceiptCategoryClassifier(),
        _duplicateGuard = duplicateGuard ?? ReceiptDuplicateGuard();

  ReceiptImportResult validate({
    required ParsedTransaction parsed,
    required String imageSha256,
    required List<Expense> activeUserExpenses,
    DateTime? now,
  }) {
    final refNow = now ?? DateTime.now();
    final warnings = <ImportWarning>[];
    final isOcrFailure = !parsed.isReceiptRecognized;

    if (isOcrFailure) {
      warnings.add(
        const ImportWarning(
          type: ImportWarningType.ocrUnreadable,
          title: 'Could Not Read Receipt Automatically',
          message:
              'We could not reliably recognize payment details from this image. You can enter the details manually below.',
        ),
      );
    }

    if (parsed.status == PaymentStatus.failed ||
        parsed.status == PaymentStatus.pending) {
      final statusWord =
          parsed.status == PaymentStatus.failed ? 'Failed' : 'Pending';
      warnings.add(
        ImportWarning(
          type: ImportWarningType.failedOrPendingPayment,
          title: 'Payment Status: $statusWord',
          message:
              'This payment shows as $statusWord. Only confirm if money was actually deducted.',
        ),
      );
    }

    if (parsed.direction == PaymentDirection.incomingIncome ||
        parsed.direction == PaymentDirection.refund ||
        parsed.direction == PaymentDirection.selfTransfer) {
      final dirLabel = switch (parsed.direction) {
        PaymentDirection.incomingIncome => 'Money Received',
        PaymentDirection.refund => 'Refund',
        PaymentDirection.selfTransfer => 'Self-Transfer',
        _ => 'Non-Expense',
      };
      warnings.add(
        ImportWarning(
          type: ImportWarningType.incomingOrNonExpense,
          title: '$dirLabel Detected',
          message:
              'This screenshot looks like a $dirLabel transaction rather than an outgoing expense.',
        ),
      );
    }

    if (!isOcrFailure &&
        (parsed.amount.requiresReview || parsed.amount.value == null)) {
      warnings.add(
        ImportWarning(
          type: ImportWarningType.ambiguousAmount,
          title: 'Verify Amount',
          message: parsed.amount.ambiguityReason ??
              'Please verify or enter the exact payment amount.',
        ),
      );
    }

    // Clamp or flag uncertain date (never silently substitute now() without warning)
    DateTime effectiveDate = DateTime(refNow.year, refNow.month, refNow.day);
    bool dateFlagged = parsed.dateUncertain || parsed.transactionDate == null;
    if (parsed.transactionDate != null) {
      final local = parsed.transactionDate!.toLocal();
      final today = DateTime(refNow.year, refNow.month, refNow.day);
      final parsedDay = DateTime(local.year, local.month, local.day);
      if (parsedDay.isAfter(today) || local.year < 2020) {
        dateFlagged = true;
      } else {
        effectiveDate = local;
      }
    }

    if (!isOcrFailure && dateFlagged) {
      warnings.add(
        const ImportWarning(
          type: ImportWarningType.uncertainDate,
          title: 'Verify Date',
          message:
              'Transaction date could not be reliably extracted. Please confirm the expense date.',
        ),
      );
    }

    // 5-tier duplicate check
    final duplicate = _duplicateGuard.findDuplicate(
      parsed: parsed,
      imageSha256: imageSha256,
    );
    if (duplicate != null) {
      warnings.add(
        ImportWarning(
          type: ImportWarningType.duplicateDetected,
          title: 'Possible Duplicate (${duplicate.tierLabel})',
          message: _buildDuplicateMessage(duplicate),
          isBlockingDefaultSave: true,
        ),
      );
    }

    final suggestedCategory = _classifier.classify(
      merchantOrPayee: parsed.merchantOrPayee,
      upiId: parsed.upiId,
      note: parsed.note,
      userExpenses: activeUserExpenses,
    );

    final suggestedDescription = _buildSafeDescription(
      payee: parsed.merchantOrPayee,
      note: parsed.note,
    );

    return ReceiptImportResult(
      parsed: parsed,
      suggestedCategory: suggestedCategory,
      suggestedDescription: suggestedDescription,
      effectiveDate: effectiveDate,
      duplicateMatch: duplicate,
      warnings: warnings,
      imageSha256: imageSha256,
      isOcrFailure: isOcrFailure,
    );
  }

  String _buildDuplicateMessage(DuplicateMatch match) {
    final parts = <String>[];
    if (match.existingAmount != null) {
      parts.add('₹${match.existingAmount!.toStringAsFixed(2)}');
    }
    if (match.existingPayee != null && match.existingPayee!.isNotEmpty) {
      parts.add('to ${match.existingPayee}');
    }
    if (match.matchedReference != null && match.matchedReference!.isNotEmpty) {
      final r = match.matchedReference!;
      final tail = r.length > 4 ? r.substring(r.length - 4) : r;
      parts.add('(Ref ••••$tail)');
    }
    final summary = parts.isEmpty ? 'A matching receipt' : parts.join(' ');
    return '$summary was already imported. To add it again, enable Override and choose a reason.';
  }

  String _buildSafeDescription({String? payee, String? note}) {
    final p = (payee ?? '').trim();
    final n = (note ?? '').trim();
    var combined = '';
    if (p.isNotEmpty && n.isNotEmpty && p.toLowerCase() != n.toLowerCase()) {
      combined = '$p - $n';
    } else if (p.isNotEmpty) {
      combined = p;
    } else if (n.isNotEmpty) {
      combined = n;
    }
    combined = combined.replaceAll(RegExp(r'[<>]'), '').trim();
    if (combined.length > 200) {
      combined = combined.substring(0, 200).trim();
    }
    try {
      return SchemaValidator.validateExpenseDescription(combined);
    } catch (_) {
      return '';
    }
  }
}
