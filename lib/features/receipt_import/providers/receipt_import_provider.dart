import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:spendly/core/providers/state_providers.dart';
import 'package:spendly/core/services/hive_service.dart';
import 'package:spendly/features/receipt_import/models/parsed_transaction.dart';
import 'package:spendly/features/receipt_import/models/receipt_import_result.dart';
import 'package:spendly/features/receipt_import/models/shared_receipt_item.dart';
import 'package:spendly/features/receipt_import/services/receipt_ocr_service.dart';
import 'package:spendly/features/receipt_import/services/receipt_parser_service.dart';
import 'package:spendly/features/receipt_import/services/receipt_validation_service.dart';
import 'package:spendly/features/receipt_import/services/shared_receipt_bridge.dart';
import 'package:spendly/features/security/providers/app_lock_provider.dart';
import 'package:spendly/models/expense.dart';

typedef UserExpensesReader = List<Expense> Function(String userId);

class ReceiptImportState {
  final List<SharedReceiptItem> queue;
  final SharedReceiptItem? activeItem;
  final ReceiptImportResult? activeResult;
  final String? activeOwnerUserId;
  final bool isReady;
  final bool isAnalyzing;
  final bool isPickerBusy;
  final String? lastError;

  const ReceiptImportState({
    this.queue = const [],
    this.activeItem,
    this.activeResult,
    this.activeOwnerUserId,
    this.isReady = false,
    this.isAnalyzing = false,
    this.isPickerBusy = false,
    this.lastError,
  });

  int get totalRemainingCount => queue.length + (activeItem != null ? 1 : 0);

  ReceiptImportState copyWith({
    List<SharedReceiptItem>? queue,
    SharedReceiptItem? activeItem,
    bool clearActiveItem = false,
    ReceiptImportResult? activeResult,
    bool clearActiveResult = false,
    String? activeOwnerUserId,
    bool clearActiveOwnerUserId = false,
    bool? isReady,
    bool? isAnalyzing,
    bool? isPickerBusy,
    String? lastError,
    bool clearLastError = false,
  }) {
    return ReceiptImportState(
      queue: queue ?? this.queue,
      activeItem: clearActiveItem ? null : (activeItem ?? this.activeItem),
      activeResult:
          clearActiveResult ? null : (activeResult ?? this.activeResult),
      activeOwnerUserId: clearActiveOwnerUserId
          ? null
          : (activeOwnerUserId ?? this.activeOwnerUserId),
      isReady: isReady ?? this.isReady,
      isAnalyzing: isAnalyzing ?? this.isAnalyzing,
      isPickerBusy: isPickerBusy ?? this.isPickerBusy,
      lastError: clearLastError ? null : (lastError ?? this.lastError),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ReceiptImportState &&
        listEquals(other.queue, queue) &&
        other.activeItem == activeItem &&
        other.activeResult == activeResult &&
        other.activeOwnerUserId == activeOwnerUserId &&
        other.isReady == isReady &&
        other.isAnalyzing == isAnalyzing &&
        other.isPickerBusy == isPickerBusy &&
        other.lastError == lastError;
  }

  @override
  int get hashCode => Object.hash(
        Object.hashAll(queue),
        activeItem,
        activeResult,
        activeOwnerUserId,
        isReady,
        isAnalyzing,
        isPickerBusy,
        lastError,
      );
}

final sharedReceiptBridgeProvider = Provider<SharedReceiptBridge>((ref) {
  return SharedReceiptBridge();
});

final receiptOcrServiceProvider = Provider<ReceiptOcrService>((ref) {
  final service = ReceiptOcrService();
  ref.onDispose(() => service.dispose());
  return service;
});

final receiptParserServiceProvider = Provider<ReceiptParserService>((ref) {
  return ReceiptParserService();
});

final receiptValidationServiceProvider =
    Provider<ReceiptValidationService>((ref) {
  return ReceiptValidationService();
});

final receiptImportProvider =
    StateNotifierProvider<ReceiptImportNotifier, ReceiptImportState>((ref) {
  final bridge = ref.watch(sharedReceiptBridgeProvider);
  final ocrService = ref.watch(receiptOcrServiceProvider);
  final parserService = ref.watch(receiptParserServiceProvider);
  final validationService = ref.watch(receiptValidationServiceProvider);

  final notifier = ReceiptImportNotifier(
    bridge: bridge,
    ocrService: ocrService,
    parserService: parserService,
    validationService: validationService,
    activeHiveUserIdReader: () => HiveService.currentUserId,
    userExpensesReader: (userId) {
      try {
        return HiveService.expenses.values
            .where((e) => e.createdBy == userId)
            .map((e) => e.toDomain())
            .toList();
      } catch (_) {
        return const [];
      }
    },
  );

  void syncReadiness() {
    final auth = ref.read(authProvider);
    final lock = ref.read(appLockProvider);
    notifier.onReadinessChanged(
      userId: auth.userId,
      isAuthReady: !auth.isInitializing && !auth.isLoading,
      isUnlocked: !lock.isLocked,
    );
  }

  ref.listen<AuthState>(authProvider, (previous, next) {
    syncReadiness();
  });
  ref.listen<AppLockState>(appLockProvider, (previous, next) {
    syncReadiness();
  });

  Future.microtask(syncReadiness);

  return notifier;
});

class ReceiptImportNotifier extends StateNotifier<ReceiptImportState> {
  final SharedReceiptBridge _bridge;
  final ReceiptOcrService _ocrService;
  final ReceiptParserService _parserService;
  final ReceiptValidationService _validationService;
  final String Function() _activeHiveUserIdReader;
  final UserExpensesReader _userExpensesReader;

  StreamSubscription<SharedReceiptItem>? _shareStreamSub;
  Future<void>? _inFlightAnalysis;
  bool _initialized = false;
  bool _isDisposed = false;
  String? _currentUserId;

  ReceiptImportNotifier({
    required SharedReceiptBridge bridge,
    ReceiptOcrService? ocrService,
    ReceiptParserService? parserService,
    ReceiptValidationService? validationService,
    required String Function() activeHiveUserIdReader,
    UserExpensesReader? userExpensesReader,
  })  : _bridge = bridge,
        _ocrService = ocrService ?? ReceiptOcrService(),
        _parserService = parserService ?? ReceiptParserService(),
        _validationService = validationService ?? ReceiptValidationService(),
        _activeHiveUserIdReader = activeHiveUserIdReader,
        _userExpensesReader = userExpensesReader ?? ((_) => const []),
        super(const ReceiptImportState());

  Future<void> initialize() async {
    if (_initialized || _isDisposed) return;
    _initialized = true;

    // Pre-warm ML Kit text recognizer & sweep stale files without blocking intake
    unawaited(_ocrService.warmUp());
    unawaited(_bridge.cleanupOrphanedTempFiles());
    if (_isDisposed) return;

    _shareStreamSub = _bridge.watchIncomingShares().listen(
      (item) {
        _validateRegisterAndAcknowledge(item);
      },
      onError: (e) {
        debugPrint('ReceiptImportNotifier: share stream error: $e');
      },
    );

    final pending = await _bridge.getPendingSharedImages();
    for (final item in pending) {
      if (_isDisposed) return;
      await _validateRegisterAndAcknowledge(item);
    }
  }

  /// Validates file readability, registers item into the Dart-side FIFO queue,
  /// and ONLY THEN acknowledges it to the native queue so startup crashes never
  /// lose pending shared screenshots.
  Future<bool> _validateRegisterAndAcknowledge(SharedReceiptItem item) async {
    if (_isDisposed) return false;

    final alreadyQueued = state.activeItem?.id == item.id ||
        state.queue.any((queued) => queued.id == item.id);
    if (alreadyQueued) {
      if (item.source == SharedReceiptSource.shareSheet) {
        await _bridge.acknowledgeSharedImage(item.id);
      }
      return true;
    }

    final isReadable = await _bridge.validateReadableFile(item.filePath);
    if (!isReadable || _isDisposed) {
      return false;
    }

    state = state.copyWith(
      queue: [...state.queue, item],
      clearLastError: true,
    );

    if (item.source == SharedReceiptSource.shareSheet) {
      await _bridge.acknowledgeSharedImage(item.id);
    }

    _promoteNextIfReady();
    return true;
  }

  /// Evaluates authentication, AppLock, and user-scoped Hive readiness.
  /// Intentionally does NOT require family membership so Personal-only users
  /// can import receipts seamlessly.
  Future<void> onReadinessChanged({
    required String? userId,
    required bool isAuthReady,
    required bool isUnlocked,
  }) async {
    if (_isDisposed) return;

    // Account-switch / sign-out isolation guard:
    if (state.activeOwnerUserId != null && state.activeOwnerUserId != userId) {
      await _abortOwnedSession();
    }

    _currentUserId = userId;
    final hiveReady = userId != null && _activeHiveUserIdReader() == userId;
    final ready = userId != null && isAuthReady && isUnlocked && hiveReady;

    if (state.isReady != ready) {
      state = state.copyWith(isReady: ready);
    }

    if (ready) {
      _promoteNextIfReady();
    }
  }

  void _promoteNextIfReady() {
    if (!state.isReady || state.activeItem != null || state.queue.isEmpty) {
      return;
    }
    final userId = _currentUserId;
    if (userId == null) return;

    final nextItem = state.queue.first;
    final remaining = state.queue.sublist(1);
    state = state.copyWith(
      queue: remaining,
      activeItem: nextItem,
      clearActiveResult: true,
      activeOwnerUserId: userId,
      isAnalyzing: true,
      clearLastError: true,
    );

    _inFlightAnalysis = _analyzeActiveItem(nextItem, expectedUserId: userId);
  }

  Future<void> _analyzeActiveItem(
    SharedReceiptItem item, {
    required String expectedUserId,
  }) async {
    try {
      final ocr = await _ocrService.extractText(item.filePath);
      if (_isDisposed ||
          _currentUserId != expectedUserId ||
          state.activeItem?.id != item.id) {
        return;
      }

      final parsed = _parserService.parse(ocr);
      final userExpenses = _userExpensesReader(expectedUserId);
      final validated = _validationService.validate(
        parsed: parsed,
        imageSha256: ocr?.imageSha256 ?? '',
        activeUserExpenses: userExpenses,
      );

      if (_isDisposed ||
          _currentUserId != expectedUserId ||
          state.activeItem?.id != item.id) {
        return;
      }

      state = state.copyWith(
        isAnalyzing: false,
        activeResult: validated,
      );
    } catch (_) {
      if (_isDisposed ||
          _currentUserId != expectedUserId ||
          state.activeItem?.id != item.id) {
        return;
      }
      final fallbackResult = _validationService.validate(
        parsed: const ParsedTransaction(
          provider: PaymentProviderApp.unknown,
          amount: ExtractedAmount.empty(),
          direction: PaymentDirection.unknown,
          status: PaymentStatus.unknown,
          dateUncertain: true,
          isReceiptRecognized: false,
        ),
        imageSha256: '',
        activeUserExpenses: const [],
      );
      state = state.copyWith(
        isAnalyzing: false,
        activeResult: fallbackResult,
      );
    }
  }

  /// Picks a single screenshot from gallery using image_picker and enqueues it
  /// into the exact same pipeline as OS shares.
  Future<bool> pickFromGallery({ImagePicker? picker}) async {
    if (state.isPickerBusy) return false;
    state = state.copyWith(isPickerBusy: true, clearLastError: true);
    try {
      final imagePicker = picker ?? ImagePicker();
      final picked = await imagePicker.pickImage(source: ImageSource.gallery);
      if (picked == null) {
        state = state.copyWith(isPickerBusy: false);
        return false;
      }

      final item = await _bridge.copyGalleryFileToTempCache(picked);
      if (item == null) {
        state = state.copyWith(
          isPickerBusy: false,
          lastError:
              'Unable to read the selected screenshot. Please try another image.',
        );
        return false;
      }

      state = state.copyWith(
        isPickerBusy: false,
        queue: [...state.queue, item],
      );
      _promoteNextIfReady();
      return true;
    } catch (_) {
      state = state.copyWith(
        isPickerBusy: false,
        lastError: 'Failed to open gallery picker.',
      );
      return false;
    }
  }

  Future<bool> enqueueItem(SharedReceiptItem item) {
    return _validateRegisterAndAcknowledge(item);
  }

  /// Finishes or discards the active item, deletes its temp file, and promotes
  /// the next screenshot in queue (one-by-one review).
  Future<void> completeOrDiscardActiveItem() async {
    final active = state.activeItem;
    if (_inFlightAnalysis != null) {
      try {
        await _inFlightAnalysis;
      } catch (_) {}
    }
    if (active != null) {
      await _bridge.deleteTempReceiptFile(active.filePath);
    }
    if (_isDisposed) return;

    state = state.copyWith(
      clearActiveItem: true,
      clearActiveResult: true,
      isAnalyzing: false,
      clearActiveOwnerUserId: state.queue.isEmpty,
    );
    _promoteNextIfReady();
  }

  Future<void> _abortOwnedSession() async {
    final active = state.activeItem;
    final queued = List<SharedReceiptItem>.from(state.queue);
    state = state.copyWith(
      queue: const [],
      clearActiveItem: true,
      clearActiveResult: true,
      isAnalyzing: false,
      clearActiveOwnerUserId: true,
    );
    if (_inFlightAnalysis != null) {
      try {
        await _inFlightAnalysis;
      } catch (_) {}
    }
    if (active != null) {
      await _bridge.deleteTempReceiptFile(active.filePath);
    }
    for (final item in queued) {
      await _bridge.deleteTempReceiptFile(item.filePath);
    }
  }

  void clearError() {
    if (state.lastError != null) {
      state = state.copyWith(clearLastError: true);
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _shareStreamSub?.cancel();
    super.dispose();
  }
}
