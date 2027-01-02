enum SharedReceiptSource {
  shareSheet,
  gallery,
}

/// Represents a single shared or gallery-picked receipt image queued for import.
/// Each screenshot is handled independently and never merged with other items.
class SharedReceiptItem {
  final String id;
  final String filePath;
  final String mimeType;
  final DateTime capturedAt;
  final SharedReceiptSource source;

  const SharedReceiptItem({
    required this.id,
    required this.filePath,
    required this.mimeType,
    required this.capturedAt,
    required this.source,
  });

  static SharedReceiptItem? fromNativeMap(Map<dynamic, dynamic> raw) {
    final id = raw['id'] as String?;
    final filePath = raw['filePath'] as String?;
    if (id == null || id.isEmpty || filePath == null || filePath.isEmpty) {
      return null;
    }
    final mimeType = (raw['mimeType'] as String?) ?? 'image/*';
    final capturedMs = raw['capturedAtMs'];
    final capturedAt = capturedMs is int && capturedMs > 0
        ? DateTime.fromMillisecondsSinceEpoch(capturedMs)
        : DateTime.now();
    final sourceStr = raw['source'] as String? ?? 'share_sheet';
    final source = sourceStr == 'gallery'
        ? SharedReceiptSource.gallery
        : SharedReceiptSource.shareSheet;

    return SharedReceiptItem(
      id: id,
      filePath: filePath,
      mimeType: mimeType,
      capturedAt: capturedAt,
      source: source,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SharedReceiptItem &&
        other.id == id &&
        other.filePath == filePath &&
        other.mimeType == mimeType &&
        other.capturedAt == capturedAt &&
        other.source == source;
  }

  @override
  int get hashCode => Object.hash(id, filePath, mimeType, capturedAt, source);

  @override
  String toString() =>
      'SharedReceiptItem(id: $id, source: ${source.name}, mimeType: $mimeType)';
}
