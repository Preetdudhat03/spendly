import 'dart:io';
import 'dart:ui' as ui;
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:spendly/features/receipt_import/models/ocr_result.dart';

abstract class ReceiptOcrEngine {
  Future<OcrResult> recognizeFile(String filePath);
  Future<void> dispose();
}

class MlKitReceiptOcrEngine implements ReceiptOcrEngine {
  TextRecognizer? _recognizer;

  TextRecognizer get _instance =>
      _recognizer ??= TextRecognizer(script: TextRecognitionScript.latin);

  @override
  Future<OcrResult> recognizeFile(String filePath) async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw const FileSystemException('Receipt image file not found');
    }

    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      throw const FormatException('Receipt image file is empty');
    }

    final imageHash = sha256.convert(bytes).toString();
    final dims = await _decodeDimensions(bytes);

    final inputImage = InputImage.fromFilePath(filePath);
    final recognized = await _instance.processImage(inputImage);

    // Fallback dimensions from max block coordinates if image header decode fails
    double width = dims?.$1 ?? 0.0;
    double height = dims?.$2 ?? 0.0;
    if (width <= 0 || height <= 0) {
      for (final block in recognized.blocks) {
        if (block.boundingBox.right > width) width = block.boundingBox.right;
        if (block.boundingBox.bottom > height) height = block.boundingBox.bottom;
      }
      if (width <= 0) width = 1080.0;
      if (height <= 0) height = 1920.0;
    }

    final ocrBlocks = <OcrBlock>[];
    final allLines = <OcrLine>[];

    for (final block in recognized.blocks) {
      final blockRect = OcrRect(
        left: block.boundingBox.left,
        top: block.boundingBox.top,
        right: block.boundingBox.right,
        bottom: block.boundingBox.bottom,
      );
      final ocrLines = <OcrLine>[];
      for (final line in block.lines) {
        final rect = OcrRect(
          left: line.boundingBox.left,
          top: line.boundingBox.top,
          right: line.boundingBox.right,
          bottom: line.boundingBox.bottom,
        );
        final ocrLine = OcrLine(
          text: line.text.trim(),
          boundingBox: rect,
          normalizedTop: (rect.top / height).clamp(0.0, 1.0),
          normalizedHeight: (rect.height / height).clamp(0.0, 1.0),
        );
        ocrLines.add(ocrLine);
        allLines.add(ocrLine);
      }
      ocrBlocks.add(
        OcrBlock(
          text: block.text.trim(),
          boundingBox: blockRect,
          lines: ocrLines,
        ),
      );
    }

    allLines.sort((a, b) {
      final topDiff = a.boundingBox.top.compareTo(b.boundingBox.top);
      if (topDiff != 0) return topDiff;
      return a.boundingBox.left.compareTo(b.boundingBox.left);
    });

    return OcrResult(
      blocks: ocrBlocks,
      lines: allLines,
      fullText: recognized.text,
      imageWidth: width,
      imageHeight: height,
      imageSha256: imageHash,
    );
  }

  Future<(double, double)?> _decodeDimensions(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final img = frame.image;
      final w = img.width.toDouble();
      final h = img.height.toDouble();
      img.dispose();
      codec.dispose();
      if (w > 0 && h > 0) return (w, h);
    } catch (_) {
      // Fall back to bounding-box dimensions
    }
    return null;
  }

  @override
  Future<void> dispose() async {
    await _recognizer?.close();
    _recognizer = null;
  }
}

class ReceiptOcrService {
  final ReceiptOcrEngine _engine;

  ReceiptOcrService({ReceiptOcrEngine? engine})
      : _engine = engine ?? MlKitReceiptOcrEngine();

  /// Runs on-device OCR on [filePath] and returns structured geometry + text.
  /// Never logs raw OCR text or PII.
  Future<OcrResult?> extractText(String filePath) async {
    if (kIsWeb || filePath.isEmpty) return null;
    try {
      return await _engine.recognizeFile(filePath);
    } catch (_) {
      debugPrint('ReceiptOcrService: OCR failed for receipt image.');
      return null;
    }
  }

  Future<void> dispose() => _engine.dispose();
}
