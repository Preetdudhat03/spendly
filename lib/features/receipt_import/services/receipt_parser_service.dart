import 'package:spendly/features/receipt_import/models/ocr_result.dart';
import 'package:spendly/features/receipt_import/models/parsed_transaction.dart';
import 'package:spendly/features/receipt_import/parsers/generic_upi_parser.dart';
import 'package:spendly/features/receipt_import/parsers/gpay_receipt_parser.dart';
import 'package:spendly/features/receipt_import/parsers/receipt_parser.dart';

class ReceiptParserService {
  final List<ReceiptParser> _parsers;

  ReceiptParserService({List<ReceiptParser>? parsers})
      : _parsers = parsers ??
            [
              GpayReceiptParser(),
              GenericUpiParser(),
            ];

  ParsedTransaction parse(OcrResult? ocr, {DateTime? now}) {
    if (ocr == null || ocr.isEmpty) {
      return const ParsedTransaction(
        provider: PaymentProviderApp.unknown,
        amount: ExtractedAmount.empty(),
        direction: PaymentDirection.unknown,
        status: PaymentStatus.unknown,
        dateUncertain: true,
        overallConfidence: 0.0,
        isReceiptRecognized: false,
      );
    }

    ReceiptParser? bestParser;
    var bestScore = 0.0;

    for (final parser in _parsers) {
      final score = parser.matchScore(ocr);
      if (score > bestScore) {
        bestScore = score;
        bestParser = parser;
      }
    }

    if (bestParser == null || bestScore <= 0.0) {
      return const ParsedTransaction(
        provider: PaymentProviderApp.unknown,
        amount: ExtractedAmount.empty(),
        direction: PaymentDirection.unknown,
        status: PaymentStatus.unknown,
        dateUncertain: true,
        overallConfidence: 0.0,
        isReceiptRecognized: false,
      );
    }

    return bestParser.parse(ocr, now: now);
  }
}
