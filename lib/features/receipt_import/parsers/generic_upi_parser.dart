import 'package:spendly/features/receipt_import/models/ocr_result.dart';
import 'package:spendly/features/receipt_import/models/parsed_transaction.dart';
import 'package:spendly/features/receipt_import/parsers/gpay_receipt_parser.dart';
import 'package:spendly/features/receipt_import/parsers/receipt_parser.dart';

/// Fallback parser for generic UPI payment screenshots (e.g., bank apps or
/// unrecognized layouts) using the shared GPay geometry engine with lower match threshold.
class GenericUpiParser implements ReceiptParser {
  final GpayReceiptParser _baseHelper = GpayReceiptParser();

  @override
  PaymentProviderApp get provider => PaymentProviderApp.genericUpi;

  @override
  double matchScore(OcrResult ocr) {
    if (ocr.isEmpty) return 0.0;
    final lower = ocr.fullText.toLowerCase();
    final hasUpiSignals = lower.contains('upi') ||
        lower.contains('₹') ||
        lower.contains('utr') ||
        lower.contains('rs.') ||
        RegExp(r'@[a-z]{3,}').hasMatch(lower);
    return hasUpiSignals ? 0.35 : 0.0;
  }

  @override
  ParsedTransaction parse(OcrResult ocr, {DateTime? now}) {
    final parsed = _baseHelper.parse(ocr, now: now);
    final isRecognized = matchScore(ocr) >= 0.3 &&
        (parsed.amount.value != null ||
            parsed.upiTransactionId != null ||
            parsed.upiId != null);

    // Force review on generic fallback receipts if amount was found
    final adjustedAmount = parsed.amount.value != null
        ? ExtractedAmount(
            value: parsed.amount.value,
            rawText: parsed.amount.rawText,
            confidence: (parsed.amount.confidence * 0.8).clamp(0.0, 0.8),
            requiresReview: true,
            currency: parsed.amount.currency,
            ambiguityReason: parsed.amount.ambiguityReason ??
                'Unrecognized receipt layout — please verify extracted amount.',
          )
        : parsed.amount;

    return ParsedTransaction(
      provider: PaymentProviderApp.genericUpi,
      amount: adjustedAmount,
      direction: parsed.direction,
      status: parsed.status,
      merchantOrPayee: parsed.merchantOrPayee,
      upiId: parsed.upiId,
      note: parsed.note,
      transactionDate: parsed.transactionDate,
      dateUncertain: parsed.dateUncertain,
      upiTransactionId: parsed.upiTransactionId,
      providerTransactionId: parsed.providerTransactionId,
      paymentReferenceId: parsed.paymentReferenceId,
      paymentAccount: parsed.paymentAccount,
      overallConfidence: isRecognized
          ? (parsed.overallConfidence * 0.75).clamp(0.0, 0.75)
          : 0.0,
      isReceiptRecognized: isRecognized,
    );
  }
}
