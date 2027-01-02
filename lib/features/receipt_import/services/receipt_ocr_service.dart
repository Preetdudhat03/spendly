import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:spendly/features/receipt_import/models/ocr_result.dart';

abstract class ReceiptOcrEngine {
  Future<void> warmUp() async {}
  Future<OcrResult> recognizeFile(String filePath);
  Future<void> dispose();
}

/// Fast pure-Dart image header dimension reader (PNG, JPEG, WebP) so we avoid
/// decoding multi-megabyte screenshots into full RGBA bitmaps on the UI thread.
class ImageHeaderDimensions {
  static Future<(double, double)?> readFromFile(String filePath) async {
    try {
      final file = File(filePath);
      final raf = await file.open(mode: FileMode.read);
      try {
        final len = await raf.length();
        if (len < 24) return null;
        final headerSize = len < 65536 ? len : 65536;
        final bytes = await raf.read(headerSize);
        return parseBytes(bytes);
      } finally {
        await raf.close();
      }
    } catch (_) {
      return null;
    }
  }

  static (double, double)? parseBytes(Uint8List bytes) {
    if (bytes.length < 12) return null;

    // 1. PNG: 89 50 4E 47 0D 0A 1A 0A, IHDR width/height at offsets 16..23
    if (bytes.length >= 24 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A) {
      final bd = ByteData.sublistView(bytes, 16, 24);
      final w = bd.getUint32(0, Endian.big).toDouble();
      final h = bd.getUint32(4, Endian.big).toDouble();
      if (w > 0 && h > 0) return (w, h);
    }

    // 2. JPEG: FF D8 ... SOF0..SOF15
    if (bytes[0] == 0xFF && bytes[1] == 0xD8) {
      var i = 2;
      while (i + 9 < bytes.length) {
        if (bytes[i] != 0xFF) {
          i++;
          continue;
        }
        while (i < bytes.length && bytes[i] == 0xFF) {
          i++;
        }
        if (i >= bytes.length) break;
        final marker = bytes[i];
        i++;
        if (marker == 0xD8 || marker == 0xD9 || marker == 0x00 || (marker >= 0xD0 && marker <= 0xD7)) {
          continue;
        }
        if (i + 2 > bytes.length) break;
        final segLen = (bytes[i] << 8) | bytes[i + 1];
        if (segLen < 2) break;
        final isSof = (marker >= 0xC0 && marker <= 0xC3) ||
            (marker >= 0xC5 && marker <= 0xC7) ||
            (marker >= 0xC9 && marker <= 0xCB) ||
            (marker >= 0xCD && marker <= 0xCF);
        if (isSof && i + 6 < bytes.length) {
          final h = ((bytes[i + 3] << 8) | bytes[i + 4]).toDouble();
          final w = ((bytes[i + 5] << 8) | bytes[i + 6]).toDouble();
          if (w > 0 && h > 0) return (w, h);
        }
        i += segLen;
      }
    }

    // 3. WebP: RIFF....WEBP
    if (bytes.length >= 30 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      final chunk = String.fromCharCodes(bytes.sublist(12, 16));
      if (chunk == 'VP8X' && bytes.length >= 30) {
        final w = (1 + (bytes[24] | (bytes[25] << 8) | (bytes[26] << 16))).toDouble();
        final h = (1 + (bytes[27] | (bytes[28] << 8) | (bytes[29] << 16))).toDouble();
        if (w > 0 && h > 0) return (w, h);
      } else if (chunk == 'VP8 ' && bytes.length >= 30) {
        final w = ((bytes[26] | (bytes[27] << 8)) & 0x3FFF).toDouble();
        final h = ((bytes[28] | (bytes[29] << 8)) & 0x3FFF).toDouble();
        if (w > 0 && h > 0) return (w, h);
      } else if (chunk == 'VP8L' && bytes.length >= 25) {
        final b0 = bytes[21];
        final b1 = bytes[22];
        final b2 = bytes[23];
        final b3 = bytes[24];
        final bits = b0 | (b1 << 8) | (b2 << 16) | (b3 << 24);
        final w = (1 + (bits & 0x3FFF)).toDouble();
        final h = (1 + ((bits >> 14) & 0x3FFF)).toDouble();
        if (w > 0 && h > 0) return (w, h);
      }
    }

    return null;
  }
}

Future<String> _computeFileSha256InIsolate(String filePath) async {
  final file = File(filePath);
  final digest = await sha256.bind(file.openRead()).first;
  return digest.toString();
}

class MlKitReceiptOcrEngine implements ReceiptOcrEngine {
  TextRecognizer? _recognizer;

  TextRecognizer get _instance =>
      _recognizer ??= TextRecognizer(script: TextRecognitionScript.latin);

  @override
  Future<void> warmUp() async {
    try {
      _instance;
    } catch (_) {
      // Ignore on unsupported platforms
    }
  }

  @override
  Future<OcrResult> recognizeFile(String filePath) async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw const FileSystemException('Receipt image file not found');
    }
    final fileLength = await file.length();
    if (fileLength <= 0) {
      throw const FormatException('Receipt image file is empty');
    }

    final inputImage = InputImage.fromFilePath(filePath);

    // Run ML Kit OCR, fast header dimension parsing, and background SHA-256 concurrently
    final ocrFuture = _instance.processImage(inputImage);
    final dimsFuture = ImageHeaderDimensions.readFromFile(filePath);
    final hashFuture = Isolate.run(() => _computeFileSha256InIsolate(filePath));

    final recognized = await ocrFuture;
    var dims = await dimsFuture;
    final imageHash = await hashFuture;

    // Only fall back to full codec decode if header format was unrecognized (e.g., HEIC)
    dims ??= await _decodeDimensionsFallback(filePath);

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

  Future<(double, double)?> _decodeDimensionsFallback(String filePath) async {
    try {
      final bytes = await File(filePath).readAsBytes();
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

  Future<void> warmUp() => _engine.warmUp();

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
