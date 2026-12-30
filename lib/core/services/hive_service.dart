import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:uuid/uuid.dart';
import 'package:spendly/core/services/secure_key_service.dart';
import 'package:spendly/models/hive/expense_model.dart';
import 'package:spendly/models/hive/family_model.dart';
import 'package:spendly/models/hive/family_member_model.dart';
import 'package:spendly/models/hive/budget_model.dart';
import 'package:spendly/models/hive/profile_model.dart';
import 'package:spendly/models/hive/pending_operation_model.dart';
import 'package:spendly/models/hive/sync_metadata_model.dart';
import 'package:spendly/models/hive/payment_account_model.dart';

class HiveService {
  static const String guestNamespace = 'guest_local';
  static const String profilesBox = 'profiles';
  static const String familiesBox = 'families';
  static const String familyMembersBox = 'family_members';
  static const String expensesBox = 'expenses';
  static const String budgetsBox = 'budgets';
  static const String paymentAccountsBox = 'payment_accounts';
  static const String settingsBox = 'settings';
  static const String pendingOperationsBox = 'pending_operations';
  static const String syncMetadataBox = 'sync_metadata';
  static const String analyticsCacheBox = 'analytics_cache';
  static const String syncLogBox = 'sync_log';
  static const String notificationsBox = 'notifications';
  static const String notificationPreferencesBox = 'notification_preferences';

  /// Ordered longest-first so multi-word prefixes (e.g. `family_members_uid`,
  /// `notification_preferences_uid`, `payment_accounts_uid`) resolve unambiguously.
  static const List<String> _knownUserBoxBases = [
    notificationPreferencesBox,
    pendingOperationsBox,
    paymentAccountsBox,
    analyticsCacheBox,
    familyMembersBox,
    syncMetadataBox,
    notificationsBox,
    profilesBox,
    familiesBox,
    expensesBox,
    budgetsBox,
    syncLogBox,
  ];

  static String _activeUserId = guestNamespace;
  static List<int>? _encryptionKey;
  static String? _cachedDeviceId;
  static int _boxEpoch = 0;

  static final StreamController<String> _userBoxesChangedController =
      StreamController<String>.broadcast();

  static String get currentUserId => _activeUserId;
  static int get boxEpoch => _boxEpoch;
  static Stream<String> get userBoxesChanged => _userBoxesChangedController.stream;

  /// Resolves the base box name from a namespaced box name such as
  /// `family_members_user123` -> `family_members`.
  static String resolveBaseBoxName(String boxName) {
    for (final base in _knownUserBoxBases) {
      if (boxName == base || boxName.startsWith('${base}_')) {
        return base;
      }
    }
    return boxName.split('_').first;
  }

  static String get deviceId {
    if (_cachedDeviceId != null) return _cachedDeviceId!;
    final stored = settings.get('device_id') as String?;
    if (stored != null && stored.isNotEmpty) {
      _cachedDeviceId = stored;
      return stored;
    }
    final newId = const Uuid().v4();
    settings.put('device_id', newId);
    _cachedDeviceId = newId;
    return newId;
  }

  static String getUserBoxName(String baseName, [String? userId]) {
    final uid = (userId != null && userId.isNotEmpty) ? userId : _activeUserId;
    return '${baseName}_$uid';
  }

  static void registerAdapters() {
    if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(ExpenseModelAdapter());
    if (!Hive.isAdapterRegistered(1)) Hive.registerAdapter(FamilyModelAdapter());
    if (!Hive.isAdapterRegistered(2)) Hive.registerAdapter(FamilyMemberModelAdapter());
    if (!Hive.isAdapterRegistered(3)) Hive.registerAdapter(BudgetModelAdapter());
    if (!Hive.isAdapterRegistered(4)) Hive.registerAdapter(ProfileModelAdapter());
    if (!Hive.isAdapterRegistered(5)) Hive.registerAdapter(PendingOperationModelAdapter());
    if (!Hive.isAdapterRegistered(6)) Hive.registerAdapter(SyncMetadataModelAdapter());
    if (!Hive.isAdapterRegistered(7)) Hive.registerAdapter(PaymentAccountModelAdapter());
  }

  static Future<void> init({KeyStorageBackend? keyStorageBackend}) async {
    await Hive.initFlutter();

    registerAdapters();

    // 1. Always open global settings box first (unencrypted)
    await Hive.openBox<dynamic>(settingsBox);

    // 2. Load or migrate AES encryption key into OS-backed secure storage
    await _initEncryptionKey(keyStorageBackend: keyStorageBackend);

    // 3. Ensure device ID exists
    deviceId;

    // 4. Always open guest_local boxes first so a safety fallback box is guaranteed to be open
    await _openGuestBoxes();

    final activeId = settings.get('active_user_id') as String?;
    if (activeId != null && activeId.isNotEmpty && activeId != guestNamespace) {
      await openUserBoxes(activeId);
    }

    debugPrint('Hive Service initialized successfully for user: $_activeUserId (device: $deviceId)');
  }

  static Future<void> _openGuestBoxes() async {
    final cipher = _encryptionKey != null ? HiveAesCipher(_encryptionKey!) : null;
    await Future.wait([
      _openEncryptedBox<ProfileModel>(getUserBoxName(profilesBox, guestNamespace), cipher),
      _openEncryptedBox<FamilyModel>(getUserBoxName(familiesBox, guestNamespace), cipher),
      _openEncryptedBox<FamilyMemberModel>(getUserBoxName(familyMembersBox, guestNamespace), cipher),
      _openEncryptedBox<ExpenseModel>(getUserBoxName(expensesBox, guestNamespace), cipher),
      _openEncryptedBox<BudgetModel>(getUserBoxName(budgetsBox, guestNamespace), cipher),
      _openEncryptedBox<PaymentAccountModel>(getUserBoxName(paymentAccountsBox, guestNamespace), cipher),
      _openEncryptedBox<PendingOperationModel>(getUserBoxName(pendingOperationsBox, guestNamespace), cipher),
      _openUnencryptedBox<SyncMetadataModel>(getUserBoxName(syncMetadataBox, guestNamespace)),
      _openUnencryptedBox<dynamic>(getUserBoxName(analyticsCacheBox, guestNamespace)),
      _openUnencryptedBox<dynamic>(getUserBoxName(syncLogBox, guestNamespace)),
      _openUnencryptedBox<dynamic>(getUserBoxName(notificationsBox, guestNamespace)),
      _openUnencryptedBox<dynamic>(getUserBoxName(notificationPreferencesBox, guestNamespace)),
    ]);
  }

  static Future<void> _initEncryptionKey({KeyStorageBackend? keyStorageBackend}) async {
    _encryptionKey = await SecureKeyService.loadOrMigrateHiveKey(
      settingsBox: settings,
      backend: keyStorageBackend,
    );
  }

  /// Sets the encryption key explicitly (useful for isolated unit tests).
  @visibleForTesting
  static void setEncryptionKeyForTesting(List<int>? key) {
    _encryptionKey = key;
  }

  /// Resets active user state in unit tests without requiring Flutter platform channels.
  @visibleForTesting
  static void resetActiveUserForTesting([String userId = guestNamespace]) {
    _activeUserId = userId;
    _cachedDeviceId = null;
    _boxEpoch++;
    if (!_userBoxesChangedController.isClosed) {
      _userBoxesChangedController.add(userId);
    }
  }

  static Future<void> openUserBoxes(String userId) async {
    final cleanUserId = userId.isNotEmpty ? userId : guestNamespace;
    final alreadyActiveAndOpen = _activeUserId == cleanUserId &&
        Hive.isBoxOpen(getUserBoxName(expensesBox, cleanUserId)) &&
        Hive.isBoxOpen(getUserBoxName(paymentAccountsBox, cleanUserId));
    if (alreadyActiveAndOpen) {
      return;
    }

    final cipher = _encryptionKey != null ? HiveAesCipher(_encryptionKey!) : null;

    // Open user-scoped boxes cleanly
    await Future.wait([
      _openEncryptedBox<ProfileModel>(getUserBoxName(profilesBox, cleanUserId), cipher),
      _openEncryptedBox<FamilyModel>(getUserBoxName(familiesBox, cleanUserId), cipher),
      _openEncryptedBox<FamilyMemberModel>(getUserBoxName(familyMembersBox, cleanUserId), cipher),
      _openEncryptedBox<ExpenseModel>(getUserBoxName(expensesBox, cleanUserId), cipher),
      _openEncryptedBox<BudgetModel>(getUserBoxName(budgetsBox, cleanUserId), cipher),
      _openEncryptedBox<PaymentAccountModel>(getUserBoxName(paymentAccountsBox, cleanUserId), cipher),
      _openEncryptedBox<PendingOperationModel>(getUserBoxName(pendingOperationsBox, cleanUserId), cipher),

      // Unencrypted metadata boxes
      _openUnencryptedBox<SyncMetadataModel>(getUserBoxName(syncMetadataBox, cleanUserId)),
      _openUnencryptedBox<dynamic>(getUserBoxName(analyticsCacheBox, cleanUserId)),
      _openUnencryptedBox<dynamic>(getUserBoxName(syncLogBox, cleanUserId)),
      _openUnencryptedBox<dynamic>(getUserBoxName(notificationsBox, cleanUserId)),
      _openUnencryptedBox<dynamic>(getUserBoxName(notificationPreferencesBox, cleanUserId)),
    ]);

    final userSwitched = _activeUserId != cleanUserId;
    _activeUserId = cleanUserId;
    await settings.put('active_user_id', cleanUserId);

    if (userSwitched) {
      _boxEpoch++;
      if (!_userBoxesChangedController.isClosed) {
        _userBoxesChangedController.add(cleanUserId);
      }
    }
  }

  static Future<Box<T>> _openEncryptedBox<T>(String boxName, HiveAesCipher? cipher) async {
    if (Hive.isBoxOpen(boxName)) {
      return Hive.box<T>(boxName);
    }
    try {
      return await Hive.openBox<T>(boxName, encryptionCipher: cipher);
    } catch (e) {
      debugPrint('HiveService: Error opening encrypted box $boxName: $e. Retrying without cipher...');
      try {
        return await Hive.openBox<T>(boxName);
      } catch (e2) {
        debugPrint('HiveService: Failed opening $boxName without cipher: $e2. Recreating box...');
        await Hive.deleteBoxFromDisk(boxName);
        return await Hive.openBox<T>(boxName, encryptionCipher: cipher);
      }
    }
  }

  static Future<Box<T>> _openUnencryptedBox<T>(String boxName) async {
    if (Hive.isBoxOpen(boxName)) {
      return Hive.box<T>(boxName);
    }
    try {
      return await Hive.openBox<T>(boxName);
    } catch (e) {
      debugPrint('HiveService: Error opening unencrypted box $boxName: $e. Recreating box...');
      await Hive.deleteBoxFromDisk(boxName);
      return await Hive.openBox<T>(boxName);
    }
  }

  // Getters for current active user's boxes
  static Box<ProfileModel> get profiles => _getOrFallback<ProfileModel>(getUserBoxName(profilesBox));
  static Box<FamilyModel> get families => _getOrFallback<FamilyModel>(getUserBoxName(familiesBox));
  static Box<FamilyMemberModel> get familyMembers => _getOrFallback<FamilyMemberModel>(getUserBoxName(familyMembersBox));
  static Box<ExpenseModel> get expenses => _getOrFallback<ExpenseModel>(getUserBoxName(expensesBox));
  static Box<BudgetModel> get budgets => _getOrFallback<BudgetModel>(getUserBoxName(budgetsBox));
  static Box<PaymentAccountModel> get paymentAccounts => _getOrFallback<PaymentAccountModel>(getUserBoxName(paymentAccountsBox));
  static Box<PendingOperationModel> get pendingOperations => _getOrFallback<PendingOperationModel>(getUserBoxName(pendingOperationsBox));
  static Box<SyncMetadataModel> get syncMetadata => _getOrFallback<SyncMetadataModel>(getUserBoxName(syncMetadataBox));
  static Box<dynamic> get analyticsCache => _getOrFallback<dynamic>(getUserBoxName(analyticsCacheBox));
  static Box<dynamic> get syncLog => _getOrFallback<dynamic>(getUserBoxName(syncLogBox));
  static Box<dynamic> get notifications => _getOrFallback<dynamic>(getUserBoxName(notificationsBox));
  static Box<dynamic> get notificationPreferences => _getOrFallback<dynamic>(getUserBoxName(notificationPreferencesBox));

  // Global unencrypted settings box
  static Box<dynamic> get settings => Hive.box<dynamic>(settingsBox);

  static Box<T> _getOrFallback<T>(String boxName) {
    if (Hive.isBoxOpen(boxName)) {
      return Hive.box<T>(boxName);
    }
    final baseName = resolveBaseBoxName(boxName);

    // Fallback 1: check if active user box is open
    final activeBoxName = getUserBoxName(baseName);
    if (Hive.isBoxOpen(activeBoxName)) {
      return Hive.box<T>(activeBoxName);
    }

    // Fallback 2: check guest_local box (always opened during init)
    final guestBoxName = '${baseName}_$guestNamespace';
    if (Hive.isBoxOpen(guestBoxName)) {
      return Hive.box<T>(guestBoxName);
    }

    // Fallback 3: check un-namespaced base box
    if (Hive.isBoxOpen(baseName)) {
      return Hive.box<T>(baseName);
    }

    throw StateError('Hive box $boxName (base: $baseName) is not open. Call openUserBoxes() first.');
  }

  // Personal-only onboarding flag helpers (per userId)
  static String _personalModeKey(String userId) => 'personal_mode_enabled_$userId';

  static bool isPersonalModeEnabled(String? userId) {
    if (userId == null || userId.isEmpty) return false;
    try {
      return settings.get(_personalModeKey(userId), defaultValue: false) == true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> setPersonalModeEnabled(String userId, bool enabled) async {
    if (userId.isEmpty) return;
    await settings.put(_personalModeKey(userId), enabled);
  }

  // Namespace Registry Helpers
  static Map<String, dynamic> getCachedUsers() {
    final raw = settings.get('cached_users');
    if (raw is Map) {
      return Map<String, dynamic>.from(raw);
    }
    return {};
  }

  static Future<void> updateUserRegistry({
    required String userId,
    String? displayName,
    String? email,
    String? appVersion,
    int? boxVersion,
    String? migrationState,
    DateTime? lastSuccessfulSync,
    int? expensesCount,
    int? pendingSyncCount,
  }) async {
    if (userId.isEmpty || userId == guestNamespace) return;

    final users = getCachedUsers();
    final existing = (users[userId] as Map?) != null
        ? Map<String, dynamic>.from(users[userId] as Map)
        : <String, dynamic>{};

    users[userId] = {
      ...existing,
      'userId': userId,
      if (displayName != null) 'displayName': displayName,
      if (email != null) 'email': email,
      if (appVersion != null) 'appVersion': appVersion,
      if (boxVersion != null) 'boxVersion': boxVersion,
      if (migrationState != null) 'migrationState': migrationState,
      if (lastSuccessfulSync != null) 'lastSuccessfulSync': lastSuccessfulSync.toIso8601String(),
      if (expensesCount != null) 'expensesCount': expensesCount,
      if (pendingSyncCount != null) 'pendingSyncCount': pendingSyncCount,
      'lastUsed': DateTime.now().toIso8601String(),
    };

    await settings.put('cached_users', users);
  }

  // Ring-Buffer Sync Logger (Last 100 events)
  static Future<void> logSyncEvent(
    String eventType, {
    String? status,
    int? opsPushed,
    int? itemsPulled,
    String? message,
  }) async {
    try {
      final logBox = syncLog;
      final event = {
        'id': const Uuid().v4(),
        'timestamp': DateTime.now().toIso8601String(),
        'eventType': eventType,
        'status': status ?? 'INFO',
        'opsPushed': opsPushed ?? 0,
        'itemsPulled': itemsPulled ?? 0,
        'message': message ?? '',
        'userId': _activeUserId,
        'deviceId': deviceId,
      };

      await logBox.add(event);

      // Prune ring buffer to keep only last 100 entries
      if (logBox.length > 100) {
        final toDeleteCount = logBox.length - 100;
        for (int i = 0; i < toDeleteCount; i++) {
          await logBox.deleteAt(0);
        }
      }
    } catch (e) {
      debugPrint('Failed to write sync log event: $e');
    }
  }

  static List<Map<String, dynamic>> getSyncLogs([String? userId]) {
    try {
      final logBox = userId != null && userId.isNotEmpty && Hive.isBoxOpen(getUserBoxName(syncLogBox, userId))
          ? Hive.box<dynamic>(getUserBoxName(syncLogBox, userId))
          : syncLog;
      return logBox.values.map((v) => Map<String, dynamic>.from(v as Map)).toList();
    } catch (_) {
      return [];
    }
  }
}
