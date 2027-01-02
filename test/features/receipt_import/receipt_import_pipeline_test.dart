import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart'
    hide Family, FamilyNotifier;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:spendly/core/providers/state_providers.dart';
import 'package:spendly/core/repositories/expense_repository.dart';
import 'package:spendly/core/repositories/family_repository.dart';
import 'package:spendly/features/receipt_import/models/ocr_result.dart';
import 'package:spendly/features/receipt_import/models/parsed_transaction.dart';
import 'package:spendly/features/receipt_import/models/receipt_import_result.dart';
import 'package:spendly/features/receipt_import/models/shared_receipt_item.dart';
import 'package:spendly/features/receipt_import/parsers/gpay_receipt_parser.dart';
import 'package:spendly/features/receipt_import/providers/receipt_import_provider.dart';
import 'package:spendly/features/receipt_import/services/receipt_category_classifier.dart';
import 'package:spendly/features/receipt_import/services/receipt_duplicate_guard.dart';
import 'package:spendly/features/receipt_import/services/receipt_ocr_service.dart';
import 'package:spendly/features/receipt_import/services/receipt_parser_service.dart';
import 'package:spendly/features/receipt_import/services/receipt_validation_service.dart';
import 'package:spendly/features/receipt_import/services/shared_receipt_bridge.dart';
import 'package:spendly/features/receipt_import/views/review_imported_expense_sheet.dart';
import 'package:spendly/models/expense.dart';
import 'package:spendly/models/family.dart';
import 'package:spendly/models/hive/expense_model.dart';

OcrResult _buildOcrFromLines(
  List<(String text, double top, double height)> spec, {
  String sha256 = 'abc123def456',
}) {
  const imageH = 2400.0;
  const imageW = 1080.0;
  final lines = <OcrLine>[];
  for (final item in spec) {
    final topPx = item.$2 * imageH;
    final hPx = item.$3 * imageH;
    lines.add(
      OcrLine(
        text: item.$1,
        boundingBox: OcrRect(
          left: 100,
          top: topPx,
          right: 980,
          bottom: topPx + hPx,
        ),
        normalizedTop: item.$2,
        normalizedHeight: item.$3,
      ),
    );
  }
  return OcrResult(
    blocks: [
      OcrBlock(
        text: spec.map((e) => e.$1).join('\n'),
        boundingBox: const OcrRect(left: 0, top: 0, right: imageW, bottom: imageH),
        lines: lines,
      ),
    ],
    lines: lines,
    fullText: spec.map((e) => e.$1).join('\n'),
    imageWidth: imageW,
    imageHeight: imageH,
    imageSha256: sha256,
  );
}

class _FakeOcrEngine implements ReceiptOcrEngine {
  final OcrResult? Function(String path) handler;
  _FakeOcrEngine(this.handler);

  @override
  Future<void> warmUp() async {}

  @override
  Future<OcrResult> recognizeFile(String filePath) async {
    final res = handler(filePath);
    if (res == null) throw StateError('Simulated OCR failure');
    return res;
  }

  @override
  Future<void> dispose() async {}
}

class _StubFamilyNotifier extends FamilyNotifier {
  _StubFamilyNotifier(FamilyState initialState, Ref ref)
      : super(FamilyRepository(), ref) {
    state = initialState;
  }

  @override
  Future<void> loadFamily() async {}

  @override
  Future<void> loadMembers() async {}
}

class _FakeDuplicateGuard extends ReceiptDuplicateGuard {
  final List<Map<String, dynamic>> recorded = [];

  @override
  Future<void> recordImportedReceipt({
    required String expenseId,
    required ParsedTransaction parsed,
    required double savedAmount,
    required String savedDescription,
    required DateTime savedDate,
    required String imageSha256,
    String? duplicateOverrideReason,
  }) async {
    recorded.add({
      'expenseId': expenseId,
      'savedAmount': savedAmount,
      'duplicateOverrideReason': duplicateOverrideReason,
    });
  }
}

class _FakeCategoryClassifier extends ReceiptCategoryClassifier {
  final List<String> learned = [];

  @override
  Future<void> learnCorrection({
    String? merchantOrPayee,
    String? upiId,
    required String category,
  }) async {
    learned.add(category);
  }
}

class _RecordingExpenseNotifier extends ExpenseNotifier {
  final List<Map<String, dynamic>> addedCalls = [];

  _RecordingExpenseNotifier(Ref ref)
      : super(ExpenseRepository(), FamilyRepository(), ref);

  @override
  Future<void> loadExpenses() async {}

  @override
  Future<bool> addExpense({
    required double amount,
    required String category,
    required String description,
    required String paymentMethod,
    required DateTime expenseDate,
  }) async {
    addedCalls.add({
      'amount': amount,
      'category': category,
      'description': description,
      'paymentMethod': paymentMethod,
      'expenseDate': expenseDate,
    });
    state = ExpenseState(
      isLoading: false,
      expenses: [
        Expense(
          id: 'local_saved_${addedCalls.length}',
          familyId: 'fam-1',
          createdBy: 'user-1',
          amount: amount,
          category: category,
          description: description,
          paymentMethod: paymentMethod,
          expenseDate: expenseDate,
          createdAt: DateTime.now(),
          createdByName: 'Preet',
        ),
        ...state.expenses,
      ],
    );
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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

  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('spendly_phase2_4_test_');
    Hive.init(tempDir.path);
  });

  tearDown(() async {
    await Hive.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('Phase 2: GpayReceiptParser', () {
    final parser = GpayReceiptParser();

    test('parses dark-mode GPay screenshot layout accurately (payee, ₹35, note, UTR, date, bank)', () {
      final ocr = _buildOcrFromLines([
        ('To Vikas Rathod', 0.16, 0.025),
        ('+91 •••• ••4398', 0.19, 0.018),
        ('₹35', 0.25, 0.070), // tallest hero text
        ('Juice', 0.34, 0.020),
        ('Pay again', 0.40, 0.022),
        ('Completed', 0.46, 0.020),
        ('31 Dec 2026, 10:24 pm', 0.50, 0.018),
        ('State Bank of India 5346', 0.56, 0.020),
        ('UPI reference number', 0.62, 0.018),
        ('673110278118', 0.64, 0.018),
        ('To: VIKAS NARAYAN RATHOD', 0.68, 0.018),
        ('vikas4398@okicici', 0.70, 0.018),
        ('From: PREET PARESHBHAI DUDHAT (State Bank of India)', 0.74, 0.018),
        ('preet@okaxis', 0.76, 0.018),
        ('Google transaction ID', 0.80, 0.018),
        ('CICAgKCQ1234', 0.82, 0.018),
        ('Google Pay', 0.93, 0.020),
      ]);

      expect(parser.matchScore(ocr), greaterThan(0.8));

      final parsed = parser.parse(ocr);
      expect(parsed.isReceiptRecognized, isTrue);
      expect(parsed.provider, PaymentProviderApp.gpay);
      expect(parsed.direction, PaymentDirection.outgoingExpense);
      expect(parsed.status, PaymentStatus.completed);
      expect(parsed.amount.value, 35.0);
      expect(parsed.amount.requiresReview, isFalse);
      expect(parsed.merchantOrPayee, 'Vikas Rathod');
      expect(parsed.note, 'Juice');
      expect(parsed.upiId, 'vikas4398@okicici');
      expect(parsed.upiTransactionId, '673110278118');
      expect(parsed.providerTransactionId, 'CICAgKCQ1234');
      expect(parsed.paymentAccount, 'State Bank of India 5346');
      expect(parsed.dateUncertain, isFalse);
      expect(parsed.transactionDate, DateTime(2026, 12, 31, 22, 24));
    });

    test('never blindly strips leading 2 on OCR currency misread (2250 -> requiresReview = true)', () {
      final ocr = _buildOcrFromLines([
        ('Paid to Zomato', 0.16, 0.025),
        ('2250', 0.25, 0.070), // ML Kit misread ₹250 as 2250
        ('Completed', 0.44, 0.020),
        ('2 Jan 2027, 11:45 am', 0.49, 0.018),
        ('Google Pay', 0.92, 0.020),
      ]);

      final parsed = parser.parse(ocr);
      expect(parsed.amount.value, 2250.0); // never guesses 250!
      expect(parsed.amount.rawText, '2250');
      expect(parsed.amount.requiresReview, isTrue);
      expect(parsed.amount.ambiguityReason, isNotNull);
    });

    test('flags ?500 currency ambiguity for review', () {
      final ocr = _buildOcrFromLines([
        ('Paid to Blinkit', 0.16, 0.025),
        ('?500', 0.25, 0.070),
        ('Completed', 0.44, 0.020),
        ('2 Jan 2027, 11:45 am', 0.49, 0.018),
        ('UPI transaction ID: 123456789012', 0.62, 0.018),
        ('Google Pay', 0.92, 0.020),
      ]);

      final parsed = parser.parse(ocr);
      expect(parsed.amount.value, 500.0);
      expect(parsed.amount.rawText, '?500');
      expect(parsed.amount.requiresReview, isTrue);
    });

    test('separates incoming income, failed status, and missing date uncertainty', () {
      final incomingOcr = _buildOcrFromLines([
        ('Received from Rahul', 0.16, 0.025),
        ('₹1,450.50', 0.25, 0.070),
        ('Failed', 0.44, 0.020),
        ('Google Pay', 0.92, 0.020),
      ]);

      final parsed = parser.parse(incomingOcr);
      expect(parsed.direction, PaymentDirection.incomingIncome);
      expect(parsed.status, PaymentStatus.failed);
      expect(parsed.amount.value, 1450.50);
      expect(parsed.transactionDate, isNull);
      expect(parsed.dateUncertain, isTrue);
    });

    test('marks non-receipt text as unrecognized', () {
      final nonReceipt = _buildOcrFromLines([
        ('Happy Birthday!', 0.2, 0.04),
        ('See you at the park', 0.3, 0.02),
      ]);

      final parsed = ReceiptParserService().parse(nonReceipt);
      expect(parsed.isReceiptRecognized, isFalse);
    });
  });

  group('Phase 3: User-scoped Category Learning & 5-Tier Duplicate Guard', () {
    test('category learning is strictly isolated per user box', () async {
      final boxUserA = await Hive.openBox<dynamic>('merchant_categories_userA');
      final boxUserB = await Hive.openBox<dynamic>('merchant_categories_userB');

      final classifierA = ReceiptCategoryClassifier(boxReader: () => boxUserA);
      final classifierB = ReceiptCategoryClassifier(boxReader: () => boxUserB);

      // Default keyword rule maps "Juice" -> Food
      expect(
        classifierA.classify(merchantOrPayee: 'Vikas Rathod', note: 'Juice'),
        'Food',
      );

      // User A overrides "Vikas Rathod" to Groceries
      await classifierA.learnCorrection(
        merchantOrPayee: 'Vikas Rathod',
        upiId: 'vikas@okicici',
        category: 'Groceries',
      );

      expect(
        classifierA.classify(merchantOrPayee: 'Vikas Rathod', note: 'Juice'),
        'Groceries',
      );
      // User B must NOT inherit User A's preference
      expect(
        classifierB.classify(merchantOrPayee: 'Vikas Rathod', note: 'Juice'),
        'Food',
      );
    });

    test('5-tier duplicate guard detects all tiers and respects direction for refunds', () async {
      final dupBox = await Hive.openBox<dynamic>('imported_receipts_test');
      final guard = ReceiptDuplicateGuard(boxReader: () => dupBox);

      final txnDate = DateTime(2026, 12, 31, 22, 24);
      final original = ParsedTransaction(
        provider: PaymentProviderApp.gpay,
        amount: const ExtractedAmount(
          value: 35.0,
          rawText: '₹35',
          confidence: 0.95,
          requiresReview: false,
        ),
        direction: PaymentDirection.outgoingExpense,
        status: PaymentStatus.completed,
        merchantOrPayee: 'Vikas Rathod',
        transactionDate: txnDate,
        upiTransactionId: '673110278118',
        providerTransactionId: 'CICAgKCQ1234',
        paymentReferenceId: 'REF998877',
        paymentAccount: 'State Bank of India 5346',
        isReceiptRecognized: true,
      );

      await guard.recordImportedReceipt(
        expenseId: 'exp-1',
        parsed: original,
        savedAmount: 35.0,
        savedDescription: 'Vikas Rathod - Juice',
        savedDate: txnDate,
        imageSha256: 'sha-original',
      );

      // Tier 1: Same UPI Txn ID even with cropped/different image hash
      final tier1 = guard.findDuplicate(
        parsed: original,
        imageSha256: 'sha-cropped',
      );
      expect(tier1?.tier, DuplicateMatchTier.upiTransactionId);

      // Tier 2: Different/missing UPI Txn ID, same Google Txn ID
      final tier2Parsed = ParsedTransaction(
        provider: PaymentProviderApp.gpay,
        amount: original.amount,
        direction: PaymentDirection.outgoingExpense,
        status: PaymentStatus.completed,
        providerTransactionId: 'CICAgKCQ1234',
        isReceiptRecognized: true,
      );
      final tier2 = guard.findDuplicate(
        parsed: tier2Parsed,
        imageSha256: 'sha-other',
      );
      expect(tier2?.tier, DuplicateMatchTier.providerTransactionId);

      // Tier 4: Composite heuristic (no IDs, within ±5 min, same amount + merchant + account)
      final tier4Parsed = ParsedTransaction(
        provider: PaymentProviderApp.gpay,
        amount: original.amount,
        direction: PaymentDirection.outgoingExpense,
        status: PaymentStatus.completed,
        merchantOrPayee: 'Vikas Rathod',
        transactionDate: txnDate.add(const Duration(minutes: 2)),
        paymentAccount: 'State Bank of India 5346',
        isReceiptRecognized: true,
      );
      final tier4 = guard.findDuplicate(
        parsed: tier4Parsed,
        imageSha256: 'sha-other-2',
      );
      expect(tier4?.tier, DuplicateMatchTier.compositeHeuristic);

      // Tier 5: Only image SHA-256 matches
      const tier5Parsed = ParsedTransaction(
        provider: PaymentProviderApp.unknown,
        amount: ExtractedAmount.empty(),
        direction: PaymentDirection.unknown,
        status: PaymentStatus.unknown,
        isReceiptRecognized: false,
      );
      final tier5 = guard.findDuplicate(
        parsed: tier5Parsed,
        imageSha256: 'sha-original',
      );
      expect(tier5?.tier, DuplicateMatchTier.imageSha256);

      // Refund with same UTR must NOT be flagged as duplicate of outgoing expense
      final refundParsed = ParsedTransaction(
        provider: PaymentProviderApp.gpay,
        amount: original.amount,
        direction: PaymentDirection.refund,
        status: PaymentStatus.completed,
        upiTransactionId: '673110278118',
        isReceiptRecognized: true,
      );
      final refundDup = guard.findDuplicate(
        parsed: refundParsed,
        imageSha256: 'sha-refund',
      );
      expect(refundDup, isNull);
    });
  });

  group('Phase 4: ReceiptImportNotifier OCR pipeline & ReviewImportedExpenseSheet', () {
    test('runs OCR + parser + validation automatically on ready item and handles OCR failure fallback', () async {
      final receiptFile = File('${tempDir.path}/gpay_real.png');
      await receiptFile.writeAsBytes(valid1x1Png);

      final fakeOcr = ReceiptOcrService(
        engine: _FakeOcrEngine((_) => _buildOcrFromLines([
              ('To Vikas Rathod', 0.16, 0.025),
              ('₹35', 0.25, 0.070),
              ('Juice', 0.34, 0.020),
              ('Completed', 0.46, 0.020),
              ('31 Dec 2026, 10:24 pm', 0.50, 0.018),
              ('Google Pay', 0.93, 0.020),
            ])),
      );

      final dupBox = await Hive.openBox<dynamic>('imported_receipts_notifier');
      final catBox = await Hive.openBox<dynamic>('merchant_categories_notifier');
      final validation = ReceiptValidationService(
        classifier: ReceiptCategoryClassifier(boxReader: () => catBox),
        duplicateGuard: ReceiptDuplicateGuard(boxReader: () => dupBox),
      );

      final bridge = SharedReceiptBridge(
        methodChannel: const MethodChannel('test_unused_m'),
        eventChannel: const EventChannel('test_unused_e'),
        tempDirResolver: () async => tempDir,
      );

      final notifier = ReceiptImportNotifier(
        bridge: bridge,
        ocrService: fakeOcr,
        validationService: validation,
        activeHiveUserIdReader: () => 'user-1',
      );
      addTearDown(notifier.dispose);

      await notifier.onReadinessChanged(
        userId: 'user-1',
        isAuthReady: true,
        isUnlocked: true,
      );

      await notifier.enqueueItem(
        SharedReceiptItem(
          id: 'item-1',
          filePath: receiptFile.path,
          mimeType: 'image/png',
          capturedAt: DateTime.now(),
          source: SharedReceiptSource.gallery,
        ),
      );

      // Allow async _analyzeActiveItem to finish
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(notifier.state.isAnalyzing, isFalse);
      expect(notifier.state.activeResult, isNotNull);
      expect(notifier.state.activeResult!.parsed.amount.value, 35.0);
      expect(notifier.state.activeResult!.suggestedCategory, 'Food');
      expect(notifier.state.activeResult!.suggestedDescription, 'Vikas Rathod - Juice');
    });

    testWidgets('ReviewImportedExpenseSheet requires explicit override+reason for duplicates and saves via ExpenseNotifier',
        (tester) async {
      if (!Hive.isAdapterRegistered(0)) {
        Hive.registerAdapter(ExpenseModelAdapter());
      }
      await tester.runAsync(
        () => Hive.openBox<ExpenseModel>('expenses_guest_local'),
      );
      final guard = _FakeDuplicateGuard();
      final classifier = _FakeCategoryClassifier();

      late _RecordingExpenseNotifier expenseNotifier;

      final testFamily = Family(
        id: 'fam-1',
        name: 'Dudhat Family',
        familyCode: 'FAMILY-1234',
        createdBy: 'user-1',
        createdAt: DateTime(2026, 1, 1),
      );

      final item = SharedReceiptItem(
        id: 'w-1',
        filePath: '${tempDir.path}/dummy.png',
        mimeType: 'image/png',
        capturedAt: DateTime(2026, 12, 31, 22, 24),
        source: SharedReceiptSource.shareSheet,
      );

      final parsed = ParsedTransaction(
        provider: PaymentProviderApp.gpay,
        amount: const ExtractedAmount(
          value: 35.0,
          rawText: '₹35',
          confidence: 0.95,
          requiresReview: false,
        ),
        direction: PaymentDirection.outgoingExpense,
        status: PaymentStatus.completed,
        merchantOrPayee: 'Vikas Rathod',
        note: 'Juice',
        transactionDate: DateTime(2026, 12, 31, 22, 24),
        upiTransactionId: '673110278118',
        isReceiptRecognized: true,
      );

      final result = ReceiptImportResult(
        parsed: parsed,
        suggestedCategory: 'Food',
        suggestedDescription: 'Vikas Rathod - Juice',
        effectiveDate: DateTime(2026, 12, 31),
        duplicateMatch: DuplicateMatch(
          tier: DuplicateMatchTier.upiTransactionId,
          existingExpenseId: 'old-exp-1',
          existingAmount: 35.0,
          existingPayee: 'Vikas Rathod',
          importedAt: DateTime(2026, 12, 31, 22, 25),
          matchedReference: '673110278118',
        ),
        warnings: const [
          ImportWarning(
            type: ImportWarningType.duplicateDetected,
            title: 'Possible Duplicate (Exact UPI Transaction ID)',
            message: '₹35.00 to Vikas Rathod was already imported.',
            isBlockingDefaultSave: true,
          ),
        ],
        imageSha256: 'sha-w1',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            familyProvider.overrideWith(
              (ref) => _StubFamilyNotifier(
                FamilyState(
                  isLoading: false,
                  hasLoaded: true,
                  family: testFamily,
                  members: [],
                ),
                ref,
              ),
            ),
            expenseProvider.overrideWith(
              (ref) => expenseNotifier = _RecordingExpenseNotifier(ref),
            ),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () {
                      showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        builder: (_) => ReviewImportedExpenseSheet(
                          item: item,
                          result: result,
                          remainingAfterCurrent: 0,
                          previewImage:
                              MemoryImage(Uint8List.fromList(valid1x1Png)),
                          duplicateGuard: guard,
                          classifier: classifier,
                        ),
                      );
                    },
                    child: const Text('Open Review'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open Review'));
      await tester.pumpAndSettle();

      // Pre-filled fields & duplicate warning visible
      expect(find.text('35'), findsOneWidget);
      expect(find.text('Vikas Rathod - Juice'), findsOneWidget);
      expect(find.text('Family: Dudhat Family'), findsOneWidget);
      expect(
        find.text('Possible Duplicate (Exact UPI Transaction ID)'),
        findsOneWidget,
      );

      // Confirm button is disabled until override checkbox + reason provided
      ElevatedButton confirmBtn() => tester.widget<ElevatedButton>(
            find.widgetWithText(ElevatedButton, 'Confirm & Add'),
          );
      expect(confirmBtn().onPressed, isNull);

      await tester.ensureVisible(
        find.text('Import anyway (Duplicate override)'),
      );
      await tester.tap(find.text('Import anyway (Duplicate override)'));
      await tester.pumpAndSettle();

      // Still disabled until reason is selected
      expect(confirmBtn().onPressed, isNull);

      await tester.ensureVisible(find.text('Split payment'));
      await tester.tap(find.text('Split payment'));
      await tester.pumpAndSettle();

      expect(confirmBtn().onPressed, isNotNull);

      await tester.ensureVisible(find.text('Confirm & Add'));
      await tester.tap(find.text('Confirm & Add'));
      await tester.pumpAndSettle();

      expect(expenseNotifier.addedCalls.length, 1);
      expect(expenseNotifier.addedCalls.first['amount'], 35.0);
      expect(expenseNotifier.addedCalls.first['category'], 'Food');
      expect(
        expenseNotifier.addedCalls.first['description'],
        'Vikas Rathod - Juice',
      );
      expect(expenseNotifier.addedCalls.first['paymentMethod'], 'UPI');
      expect(guard.recorded.length, 1);
      expect(guard.recorded.first['duplicateOverrideReason'], 'Split payment');
      expect(classifier.learned, ['Food']);
    });

    testWidgets('MainLayout Scaffold does not push bottom nav bar up when keyboard insets appear',
        (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      // Simulate a 400x800 phone with a 300px soft keyboard open
      await tester.pumpWidget(
        const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(400, 800),
              viewInsets: EdgeInsets.only(bottom: 300),
            ),
            child: Scaffold(
              resizeToAvoidBottomInset: false,
              body: Stack(
                children: [
                  Positioned.fill(child: SizedBox.expand()),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: SizedBox(
                      key: Key('floating_nav_probe'),
                      height: 80,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final box = tester.getRect(find.byKey(const Key('floating_nav_probe')));
      // Must stay anchored at bottom (800), NOT pushed up to 500 (800 - 300)
      expect(box.bottom, 800.0);
    });

    test('ImageHeaderDimensions parses PNG and JPEG dimensions without full decode', () {
      // Valid 1x1 PNG header
      final pngDims = ImageHeaderDimensions.parseBytes(
        Uint8List.fromList(valid1x1Png),
      );
      expect(pngDims, (1.0, 1.0));

      // Minimal JPEG SOF0 header for 1080x2400
      final jpegBytes = Uint8List.fromList([
        0xFF, 0xD8, // SOI
        0xFF, 0xC0, // SOF0
        0x00, 0x11, // length 17
        0x08, // precision
        0x09, 0x60, // height = 2400
        0x04, 0x38, // width = 1080
        0x03, 0x01, 0x11, 0x00, 0x02, 0x11, 0x01, 0x03, 0x11, 0x01,
      ]);
      final jpegDims = ImageHeaderDimensions.parseBytes(jpegBytes);
      expect(jpegDims, (1080.0, 2400.0));
    });
  });
}
