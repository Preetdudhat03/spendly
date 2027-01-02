enum PaymentDirection {
  outgoingExpense,
  incomingIncome,
  refund,
  selfTransfer,
  unknown,
}

enum PaymentStatus {
  completed,
  failed,
  pending,
  unknown,
}

enum PaymentProviderApp {
  gpay,
  phonepe,
  paytm,
  bhim,
  genericUpi,
  unknown,
}

class ExtractedAmount {
  final double? value;
  final String rawText;
  final double confidence;
  final bool requiresReview;
  final String? currency;
  final String? ambiguityReason;

  const ExtractedAmount({
    required this.value,
    required this.rawText,
    required this.confidence,
    required this.requiresReview,
    this.currency,
    this.ambiguityReason,
  });

  const ExtractedAmount.empty()
      : value = null,
        rawText = '',
        confidence = 0.0,
        requiresReview = true,
        currency = 'INR',
        ambiguityReason = 'No payment amount could be detected.';
}

class ParsedTransaction {
  final PaymentProviderApp provider;
  final ExtractedAmount amount;
  final PaymentDirection direction;
  final PaymentStatus status;
  final String? merchantOrPayee;
  final String? upiId;
  final String? note;
  final DateTime? transactionDate;
  final bool dateUncertain;
  final String? upiTransactionId;
  final String? providerTransactionId;
  final String? paymentReferenceId;
  final String? paymentAccount;
  final double overallConfidence;
  final bool isReceiptRecognized;

  const ParsedTransaction({
    required this.provider,
    required this.amount,
    required this.direction,
    required this.status,
    this.merchantOrPayee,
    this.upiId,
    this.note,
    this.transactionDate,
    this.dateUncertain = false,
    this.upiTransactionId,
    this.providerTransactionId,
    this.paymentReferenceId,
    this.paymentAccount,
    this.overallConfidence = 0.0,
    this.isReceiptRecognized = false,
  });

  String get providerDisplayName => switch (provider) {
        PaymentProviderApp.gpay => 'Google Pay',
        PaymentProviderApp.phonepe => 'PhonePe',
        PaymentProviderApp.paytm => 'Paytm',
        PaymentProviderApp.bhim => 'BHIM',
        PaymentProviderApp.genericUpi => 'UPI',
        PaymentProviderApp.unknown => 'Receipt',
      };

  @override
  String toString() =>
      'ParsedTransaction(provider: ${provider.name}, direction: ${direction.name}, status: ${status.name}, recognized: $isReceiptRecognized, confidence: $overallConfidence)';
}
