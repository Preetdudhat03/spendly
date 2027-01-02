class OcrRect {
  final double left;
  final double top;
  final double right;
  final double bottom;

  const OcrRect({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  double get width => (right - left).clamp(0.0, double.infinity);
  double get height => (bottom - top).clamp(0.0, double.infinity);
  double get centerX => (left + right) / 2.0;
  double get centerY => (top + bottom) / 2.0;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is OcrRect &&
        other.left == left &&
        other.top == top &&
        other.right == right &&
        other.bottom == bottom;
  }

  @override
  int get hashCode => Object.hash(left, top, right, bottom);
}

class OcrLine {
  final String text;
  final OcrRect boundingBox;
  final double normalizedTop;
  final double normalizedHeight;

  const OcrLine({
    required this.text,
    required this.boundingBox,
    required this.normalizedTop,
    required this.normalizedHeight,
  });
}

class OcrBlock {
  final String text;
  final OcrRect boundingBox;
  final List<OcrLine> lines;

  const OcrBlock({
    required this.text,
    required this.boundingBox,
    required this.lines,
  });
}

class OcrResult {
  final List<OcrBlock> blocks;
  final List<OcrLine> lines;
  final String fullText;
  final double imageWidth;
  final double imageHeight;
  final String imageSha256;

  const OcrResult({
    required this.blocks,
    required this.lines,
    required this.fullText,
    required this.imageWidth,
    required this.imageHeight,
    required this.imageSha256,
  });

  bool get isEmpty => fullText.trim().isEmpty && lines.isEmpty;

  @override
  String toString() =>
      'OcrResult(blocks: ${blocks.length}, lines: ${lines.length}, sha256: ${imageSha256.length >= 8 ? imageSha256.substring(0, 8) : imageSha256})';
}
