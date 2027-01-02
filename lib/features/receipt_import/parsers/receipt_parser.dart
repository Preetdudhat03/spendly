import 'package:spendly/features/receipt_import/models/ocr_result.dart';
import 'package:spendly/features/receipt_import/models/parsed_transaction.dart';

abstract class ReceiptParser {
  PaymentProviderApp get provider;

  /// Returns a 0.0..1.0 affinity score indicating how strongly [ocr] matches
  /// this payment app's receipt layout.
  double matchScore(OcrResult ocr);

  /// Parses [ocr] into a unified [ParsedTransaction].
  ParsedTransaction parse(OcrResult ocr, {DateTime? now});
}
