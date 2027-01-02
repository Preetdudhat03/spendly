import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:spendly/features/receipt_import/models/ocr_result.dart';
import 'package:spendly/features/receipt_import/models/shared_receipt_item.dart';
import 'package:spendly/features/receipt_import/providers/receipt_import_provider.dart';
import 'package:spendly/features/receipt_import/services/receipt_ocr_service.dart';
import 'package:spendly/features/receipt_import/services/shared_receipt_bridge.dart';
import 'package:spendly/features/receipt_import/views/shared_receipt_intake_sheet.dart';

class _NoopOcrEngine implements ReceiptOcrEngine {
  @override
  Future<void> warmUp() async {}

  @override
  Future<OcrResult> recognizeFile(String filePath) async {
    return const OcrResult(
      blocks: [],
      lines: [],
      fullText: '',
      imageWidth: 1080,
      imageHeight: 1920,
      imageSha256: 'test-sha',
    );
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempRoot;
  late Directory cacheReceiptsDir;
  late List<String> ackedIds;
  late List<String> deletedViaNative;
  late List<Map<String, dynamic>> nativePendingPayload;
  late MethodChannel testMethodChannel;
  late EventChannel testEventChannel;
  late SharedReceiptBridge bridge;

  // Valid 1x1 transparent PNG bytes so Image.file decodes cleanly in widget tests.
  const valid1x1Png = <int>[
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
    0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
    0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
    0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
    0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
    0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
    0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
    0x42, 0x60, 0x82,
  ];

  Future<File> createSampleFile(String name, {List<int>? bytes}) async {
    final file = File(p.join(cacheReceiptsDir.path, name));
    await file.writeAsBytes(bytes ?? valid1x1Png);
    return file;
  }

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('spendly_phase1_receipt_');
    cacheReceiptsDir =
        Directory(p.join(tempRoot.path, SharedReceiptBridge.sharedReceiptsFolder));
    await cacheReceiptsDir.create(recursive: true);

    ackedIds = <String>[];
    deletedViaNative = <String>[];
    nativePendingPayload = <Map<String, dynamic>>[];

    testMethodChannel = const MethodChannel('com.family.spendly/share_intent_test');
    testEventChannel =
        const EventChannel('com.family.spendly/share_intent_events_test');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(testMethodChannel, (call) async {
      switch (call.method) {
        case 'getPendingSharedImages':
          return nativePendingPayload;
        case 'acknowledgeSharedImage':
          final args = call.arguments as Map<dynamic, dynamic>;
          final id = args['id'] as String;
          ackedIds.add(id);
          return true;
        case 'deleteTempReceiptFile':
          final args = call.arguments as Map<dynamic, dynamic>;
          final filePath = args['filePath'] as String;
          deletedViaNative.add(filePath);
          final target = File(filePath);
          if (await target.exists()) {
            await target.delete();
            return true;
          }
          return false;
        default:
          return null;
      }
    });

    bridge = SharedReceiptBridge(
      methodChannel: testMethodChannel,
      eventChannel: testEventChannel,
      tempDirResolver: () async => tempRoot,
    );
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(testMethodChannel, null);
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  group('Phase 1: Two-phase native acknowledgement & validation', () {
    test('does NOT acknowledge missing or unreadable files', () async {
      final emptyFile = await createSampleFile('empty.png', bytes: <int>[]);
      final missingPath = p.join(cacheReceiptsDir.path, 'missing.png');

      nativePendingPayload = [
        {
          'id': 'id-missing',
          'filePath': missingPath,
          'mimeType': 'image/png',
          'capturedAtMs': 1700000000000,
          'source': 'share_sheet',
        },
        {
          'id': 'id-empty',
          'filePath': emptyFile.path,
          'mimeType': 'image/png',
          'capturedAtMs': 1700000000001,
          'source': 'share_sheet',
        },
      ];

      final notifier = ReceiptImportNotifier(
        bridge: bridge,
        ocrService: ReceiptOcrService(engine: _NoopOcrEngine()),
        activeHiveUserIdReader: () => 'user-1',
      );
      addTearDown(notifier.dispose);

      await notifier.initialize();

      expect(notifier.state.queue, isEmpty);
      expect(notifier.state.activeItem, isNull);
      expect(ackedIds, isEmpty);
    });

    test('acknowledges ONLY after file readability is verified and item is queued', () async {
      final validFile = await createSampleFile('valid.png');
      nativePendingPayload = [
        {
          'id': 'id-valid-1',
          'filePath': validFile.path,
          'mimeType': 'image/png',
          'capturedAtMs': 1700000000000,
          'source': 'share_sheet',
        },
      ];

      final notifier = ReceiptImportNotifier(
        bridge: bridge,
        ocrService: ReceiptOcrService(engine: _NoopOcrEngine()),
        activeHiveUserIdReader: () => 'user-1',
      );
      addTearDown(notifier.dispose);

      await notifier.initialize();

      expect(ackedIds, ['id-valid-1']);
      expect(notifier.state.queue.length, 1);
      expect(notifier.state.queue.first.id, 'id-valid-1');
    });
  });

  group('Phase 1: Multiple screenshot FIFO queue & temp cleanup', () {
    test('processes multiple screenshots one-by-one and deletes temp files after each', () async {
      final file1 = await createSampleFile('receipt_1.png');
      final file2 = await createSampleFile('receipt_2.png');
      nativePendingPayload = [
        {
          'id': 'r-1',
          'filePath': file1.path,
          'mimeType': 'image/png',
          'capturedAtMs': 1700000000000,
          'source': 'share_sheet',
        },
        {
          'id': 'r-2',
          'filePath': file2.path,
          'mimeType': 'image/png',
          'capturedAtMs': 1700000001000,
          'source': 'share_sheet',
        },
      ];

      final notifier = ReceiptImportNotifier(
        bridge: bridge,
        ocrService: ReceiptOcrService(engine: _NoopOcrEngine()),
        activeHiveUserIdReader: () => 'user-1',
      );
      addTearDown(notifier.dispose);

      await notifier.initialize();
      await notifier.onReadinessChanged(
        userId: 'user-1',
        isAuthReady: true,
        isUnlocked: true,
      );

      expect(notifier.state.activeItem?.id, 'r-1');
      expect(notifier.state.queue.map((e) => e.id).toList(), ['r-2']);

      await notifier.completeOrDiscardActiveItem();

      expect(await file1.exists(), isFalse);
      expect(deletedViaNative, contains(file1.path));
      expect(notifier.state.activeItem?.id, 'r-2');
      expect(notifier.state.queue, isEmpty);

      await notifier.completeOrDiscardActiveItem();

      expect(await file2.exists(), isFalse);
      expect(notifier.state.activeItem, isNull);
    });
  });

  group('Phase 1: Readiness gating (Auth, AppLock, Hive, no Family block) & account isolation', () {
    test('waits for auth, AppLock unlock, and matching Hive user without requiring family', () async {
      final file = await createSampleFile('gated.png');
      String currentHiveUser = 'guest_local';

      final notifier = ReceiptImportNotifier(
        bridge: bridge,
        ocrService: ReceiptOcrService(engine: _NoopOcrEngine()),
        activeHiveUserIdReader: () => currentHiveUser,
      );
      addTearDown(notifier.dispose);

      await notifier.enqueueItem(
        SharedReceiptItem(
          id: 'g-1',
          filePath: file.path,
          mimeType: 'image/png',
          capturedAt: DateTime.now(),
          source: SharedReceiptSource.gallery,
        ),
      );

      // 1. Unauthenticated
      await notifier.onReadinessChanged(
        userId: null,
        isAuthReady: true,
        isUnlocked: true,
      );
      expect(notifier.state.isReady, isFalse);
      expect(notifier.state.activeItem, isNull);

      // 2. Authenticated, but AppLock is still locked
      currentHiveUser = 'user-personal-only';
      await notifier.onReadinessChanged(
        userId: 'user-personal-only',
        isAuthReady: true,
        isUnlocked: false,
      );
      expect(notifier.state.isReady, isFalse);
      expect(notifier.state.activeItem, isNull);

      // 3. Unlocked, but Hive still pointing to guest_local
      currentHiveUser = 'guest_local';
      await notifier.onReadinessChanged(
        userId: 'user-personal-only',
        isAuthReady: true,
        isUnlocked: true,
      );
      expect(notifier.state.isReady, isFalse);
      expect(notifier.state.activeItem, isNull);

      // 4. Auth ready + unlocked + Hive aligned (still no family needed!)
      currentHiveUser = 'user-personal-only';
      await notifier.onReadinessChanged(
        userId: 'user-personal-only',
        isAuthReady: true,
        isUnlocked: true,
      );
      expect(notifier.state.isReady, isTrue);
      expect(notifier.state.activeItem?.id, 'g-1');
    });

    test('account switch aborts owned session and deletes temp files to prevent leak', () async {
      final file1 = await createSampleFile('userA_1.png');
      final file2 = await createSampleFile('userA_2.png');
      String currentHiveUser = 'user-A';

      final notifier = ReceiptImportNotifier(
        bridge: bridge,
        ocrService: ReceiptOcrService(engine: _NoopOcrEngine()),
        activeHiveUserIdReader: () => currentHiveUser,
      );
      addTearDown(notifier.dispose);

      await notifier.onReadinessChanged(
        userId: 'user-A',
        isAuthReady: true,
        isUnlocked: true,
      );

      await notifier.enqueueItem(
        SharedReceiptItem(
          id: 'a-1',
          filePath: file1.path,
          mimeType: 'image/png',
          capturedAt: DateTime.now(),
          source: SharedReceiptSource.gallery,
        ),
      );
      await notifier.enqueueItem(
        SharedReceiptItem(
          id: 'a-2',
          filePath: file2.path,
          mimeType: 'image/png',
          capturedAt: DateTime.now(),
          source: SharedReceiptSource.gallery,
        ),
      );

      expect(notifier.state.activeItem?.id, 'a-1');
      expect(notifier.state.activeOwnerUserId, 'user-A');

      // Switch to user-B
      currentHiveUser = 'user-B';
      await notifier.onReadinessChanged(
        userId: 'user-B',
        isAuthReady: true,
        isUnlocked: true,
      );

      expect(notifier.state.activeItem, isNull);
      expect(notifier.state.queue, isEmpty);
      expect(notifier.state.activeOwnerUserId, isNull);
      expect(await file1.exists(), isFalse);
      expect(await file2.exists(), isFalse);
    });
  });

  group('Phase 1: Gallery copy, scoped deletion, & orphan sweep', () {
    test('copies gallery XFile into shared_receipts and leaves original untouched', () async {
      final externalDir = await Directory.systemTemp.createTemp('spendly_ext_gallery_');
      addTearDown(() async {
        if (await externalDir.exists()) await externalDir.delete(recursive: true);
      });

      final original = File(p.join(externalDir.path, 'gpay_shot.png'));
      await original.writeAsBytes(<int>[1, 2, 3, 4, 5]);

      final copied = await bridge.copyGalleryFileToTempCache(XFile(original.path));

      expect(copied, isNotNull);
      expect(copied!.source, SharedReceiptSource.gallery);
      expect(p.isWithin(cacheReceiptsDir.path, copied.filePath), isTrue);
      expect(await File(copied.filePath).exists(), isTrue);

      // Refuses deleting arbitrary external file outside shared_receipts
      final outsideDeleted = await bridge.deleteTempReceiptFile(original.path);
      expect(outsideDeleted, isFalse);
      expect(await original.exists(), isTrue);

      // Deletes temp copy cleanly
      final insideDeleted = await bridge.deleteTempReceiptFile(copied.filePath);
      expect(insideDeleted, isTrue);
      expect(await File(copied.filePath).exists(), isFalse);
    });

    test('cleanupOrphanedTempFiles sweeps >24h files and keeps recent files', () async {
      final staleFile = await createSampleFile('stale.png');
      final freshFile = await createSampleFile('fresh.png');

      final now = DateTime.now();
      await staleFile.setLastModified(now.subtract(const Duration(hours: 25)));
      await freshFile.setLastModified(now.subtract(const Duration(hours: 2)));

      await bridge.cleanupOrphanedTempFiles(now: now);

      expect(await staleFile.exists(), isFalse);
      expect(await freshFile.exists(), isTrue);
    });
  });

  group('Phase 1: SharedReceiptIntakeSheet widget', () {
    testWidgets('displays queue status and triggers Dismiss / Add Manually callbacks',
        (tester) async {
      final filePath = p.join(cacheReceiptsDir.path, 'ui_test.png');
      var manualPressed = false;
      var completedOrDiscarded = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () {
                    SharedReceiptIntakeSheet.show(
                      context,
                      item: SharedReceiptItem(
                        id: 'ui-1',
                        filePath: filePath,
                        mimeType: 'image/png',
                        capturedAt: DateTime.now(),
                        source: SharedReceiptSource.shareSheet,
                      ),
                      remainingAfterCurrent: 2,
                      previewImage: MemoryImage(Uint8List.fromList(valid1x1Png)),
                      onOpenManualAdd: () => manualPressed = true,
                      onCompleteOrDiscard: () async {
                        completedOrDiscarded = true;
                      },
                    );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Payment Screenshot Ready'), findsOneWidget);
      expect(
        find.text('Received via Share Sheet • 2 more queued'),
        findsOneWidget,
      );

      await tester.tap(find.text('Add Manually'));
      await tester.pumpAndSettle();

      expect(manualPressed, isTrue);
      expect(completedOrDiscarded, isTrue);
    });
  });
}
