import 'package:spendly/features/receipt_import/models/parsed_transaction.dart';

enum ImportWarningType {
  ocrUnreadable,
  ambiguousAmount,
  uncertainDate,
  failedOrPendingPayment,
  incomingOrNonExpense,
  duplicateDetected,
}

class ImportWarning {
  final ImportWarningType type;
  final String title;
  final String message;
  final bool isBlockingDefaultSave;

  const ImportWarning({
    required this.type,
    required this.title,
    required this.message,
    this.isBlockingDefaultSave = false,
  });
}

enum DuplicateMatchTier {
  upiTransactionId,
  providerTransactionId,
  paymentReferenceId,
  compositeHeuristic,
  imageSha256,
}

class DuplicateMatch {
  final DuplicateMatchTier tier;
  final String existingExpenseId;
  final double? existingAmount;
  final String? existingPayee;
  final DateTime? existingDate;
  final DateTime importedAt;
  final String? matchedReference;

  const DuplicateMatch({
    required this.tier,
    required this.existingExpenseId,
    required this.importedAt,
    this.existingAmount,
    this.existingPayee,
    this.existingDate,
    this.matchedReference,
  });

  String get tierLabel => switch (tier) {
        DuplicateMatchTier.upiTransactionId => 'Exact UPI Transaction ID',
        DuplicateMatchTier.providerTransactionId => 'Exact Provider Transaction ID',
        DuplicateMatchTier.paymentReferenceId => 'Exact Payment Reference ID',
        DuplicateMatchTier.compositeHeuristic => 'Matching Amount, Time & Merchant',
        DuplicateMatchTier.imageSha256 => 'Identical Screenshot File',
      };
}

class ReceiptImportResult {
  final ParsedTransaction parsed;
  final String suggestedCategory;
  final String suggestedDescription;
  final DateTime effectiveDate;
  final DuplicateMatch? duplicateMatch;
  final List<ImportWarning> warnings;
  final String imageSha256;
  final bool isOcrFailure;

  const ReceiptImportResult({
    required this.parsed,
    required this.suggestedCategory,
    required this.suggestedDescription,
    required this.effectiveDate,
    required this.warnings,
    required this.imageSha256,
    this.duplicateMatch,
    this.isOcrFailure = false,
  });

  bool get requiresDuplicateOverride => duplicateMatch != null;
  bool get hasWarnings => warnings.isNotEmpty;
}
