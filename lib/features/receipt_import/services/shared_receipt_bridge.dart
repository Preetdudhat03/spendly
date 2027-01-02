import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import 'package:spendly/features/receipt_import/models/shared_receipt_item.dart';

typedef FileReadableChecker = Future<bool> Function(String filePath);
typedef TempDirectoryResolver = Future<Directory> Function();

class SharedReceiptBridge {
  static const String methodChannelName = 'com.family.spendly/share_intent';
  static const String eventChannelName = 'com.family.spendly/share_intent_events';
  static const String sharedReceiptsFolder = 'shared_receipts';
  static const int maxReceiptBytes = 20 * 1024 * 1024; // 20 MB
  static const Duration orphanTtl = Duration(hours: 24);

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;
  final FileReadableChecker _fileChecker;
  final TempDirectoryResolver _tempDirResolver;
  final Uuid _uuid;

  SharedReceiptBridge({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
    FileReadableChecker? fileChecker,
    TempDirectoryResolver? tempDirResolver,
    Uuid? uuid,
  })  : _methodChannel = methodChannel ?? const MethodChannel(methodChannelName),
        _eventChannel = eventChannel ?? const EventChannel(eventChannelName),
        _fileChecker = fileChecker ?? defaultValidateReadableFile,
        _tempDirResolver = tempDirResolver ?? getTemporaryDirectory,
        _uuid = uuid ?? const Uuid();

  static Future<bool> defaultValidateReadableFile(String filePath) async {
    if (kIsWeb || filePath.isEmpty) return false;
    try {
      final file = File(filePath);
      if (!await file.exists()) return false;
      final length = await file.length();
      if (length <= 0 || length > maxReceiptBytes) return false;
      // Attempt reading first byte to verify actual read permission
      final raf = await file.open(mode: FileMode.read);
      try {
        final byte = await raf.readByte();
        return byte >= 0;
      } finally {
        await raf.close();
      }
    } catch (_) {
      return false;
    }
  }

  Future<bool> validateReadableFile(String filePath) => _fileChecker(filePath);

  /// Fetches any pending native shared image entries without acknowledging them yet.
  /// Entries are acknowledged individually only after Dart validates & registers them.
  Future<List<SharedReceiptItem>> getPendingSharedImages() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const [];
    }
    try {
      final rawList = await _methodChannel.invokeListMethod<dynamic>('getPendingSharedImages');
      if (rawList == null || rawList.isEmpty) return const [];
      final items = <SharedReceiptItem>[];
      for (final raw in rawList) {
        if (raw is Map) {
          final parsed = SharedReceiptItem.fromNativeMap(raw);
          if (parsed != null) items.add(parsed);
        }
      }
      return items;
    } catch (e) {
      debugPrint('SharedReceiptBridge: getPendingSharedImages failed: $e');
      return const [];
    }
  }

  /// Acknowledges a shared image on native side ONLY after Dart has validated
  /// file readability and registered it in the Dart-side queue.
  Future<bool> acknowledgeSharedImage(String id) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return false;
    }
    if (id.isEmpty) return false;
    try {
      final res = await _methodChannel.invokeMethod<bool>(
        'acknowledgeSharedImage',
        {'id': id},
      );
      return res ?? false;
    } catch (e) {
      debugPrint('SharedReceiptBridge: acknowledgeSharedImage failed: $e');
      return false;
    }
  }

  /// Streams newly shared images while app is warm/running.
  Stream<SharedReceiptItem> watchIncomingShares() {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const Stream.empty();
    }
    return _eventChannel.receiveBroadcastStream().map((event) {
      if (event is Map) {
        return SharedReceiptItem.fromNativeMap(event);
      }
      return null;
    }).where((item) => item != null).cast<SharedReceiptItem>();
  }

  /// Copies a gallery-picked XFile into Spendly's private temp cache so
  /// cleanup is uniform and never touches the user's gallery original.
  Future<SharedReceiptItem?> copyGalleryFileToTempCache(XFile picked) async {
    if (kIsWeb) return null;
    try {
      final bytesLen = await picked.length();
      if (bytesLen <= 0 || bytesLen > maxReceiptBytes) {
        return null;
      }

      final tempRoot = await _tempDirResolver();
      final cacheDir = Directory(p.join(tempRoot.path, sharedReceiptsFolder));
      if (!await cacheDir.exists()) {
        await cacheDir.create(recursive: true);
      }

      final ext = p.extension(picked.path).replaceAll('.', '').toLowerCase();
      final safeExt = (ext.isNotEmpty && ext.length <= 5) ? ext : 'jpg';
      final id = _uuid.v4();
      final destPath = p.join(cacheDir.path, 'gallery_$id.$safeExt');

      final srcStream = picked.openRead();
      final destFile = File(destPath);
      final sink = destFile.openWrite();
      var copiedBytes = 0;
      try {
        await for (final chunk in srcStream) {
          copiedBytes += chunk.length;
          if (copiedBytes > maxReceiptBytes) {
            throw StateError('Image exceeds maximum allowed size');
          }
          sink.add(chunk);
        }
        await sink.flush();
      } catch (_) {
        await sink.close();
        if (await destFile.exists()) {
          await destFile.delete();
        }
        rethrow;
      }
      await sink.close();

      if (copiedBytes <= 0 || !await validateReadableFile(destPath)) {
        if (await destFile.exists()) {
          await destFile.delete();
        }
        return null;
      }

      final mimeType = picked.mimeType ??
          switch (safeExt) {
            'png' => 'image/png',
            'webp' => 'image/webp',
            _ => 'image/jpeg',
          };

      return SharedReceiptItem(
        id: id,
        filePath: destPath,
        mimeType: mimeType,
        capturedAt: DateTime.now(),
        source: SharedReceiptSource.gallery,
      );
    } catch (e) {
      debugPrint('SharedReceiptBridge: copyGalleryFileToTempCache failed: $e');
      return null;
    }
  }

  /// Safely deletes a temporary receipt file strictly within Spendly's shared_receipts cache.
  Future<bool> deleteTempReceiptFile(String filePath) async {
    if (kIsWeb || filePath.isEmpty) return false;
    try {
      final tempRoot = await _tempDirResolver();
      final cacheBase = Directory(p.join(tempRoot.path, sharedReceiptsFolder))
          .absolute
          .path;
      final canonicalBase = p.canonicalize(cacheBase);
      final canonicalTarget = p.canonicalize(filePath);
      if (!p.isWithin(canonicalBase, canonicalTarget)) {
        return false;
      }

      if (defaultTargetPlatform == TargetPlatform.android) {
        final deletedNative = await _methodChannel.invokeMethod<bool>(
          'deleteTempReceiptFile',
          {'filePath': filePath},
        );
        if (deletedNative == true) return true;
      }

      final file = File(canonicalTarget);
      if (await file.exists()) {
        await file.delete();
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('SharedReceiptBridge: deleteTempReceiptFile failed: $e');
      return false;
    }
  }

  /// Sweeps orphaned Dart-side temp files in shared_receipts older than 24h.
  Future<void> cleanupOrphanedTempFiles({DateTime? now}) async {
    if (kIsWeb) return;
    try {
      final tempRoot = await _tempDirResolver();
      final cacheDir = Directory(p.join(tempRoot.path, sharedReceiptsFolder));
      if (!await cacheDir.exists()) return;

      final cutoff = (now ?? DateTime.now()).subtract(orphanTtl);
      await for (final entity in cacheDir.list()) {
        if (entity is File) {
          final modified = await entity.lastModified();
          if (modified.isBefore(cutoff)) {
            await entity.delete();
          }
        }
      }
    } catch (e) {
      debugPrint('SharedReceiptBridge: cleanupOrphanedTempFiles failed: $e');
    }
  }
}
