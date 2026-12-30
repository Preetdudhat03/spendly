import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:spendly/core/services/hive_service.dart';
import 'package:spendly/core/services/secure_key_service.dart';
import 'package:spendly/models/expense.dart';
import 'package:spendly/models/hive/expense_model.dart';
import 'package:spendly/models/hive/payment_account_model.dart';
import 'package:spendly/models/payment_account.dart';

class _InMemoryKeyBackend implements KeyStorageBackend {
  final Map<String, String> _store = {};
  bool failWrites = false;
  bool failReads = false;

  @override
  Future<void> delete({required String key}) async {
    _store.remove(key);
  }

  @override
  Future<String?> read({required String key}) async {
    if (failReads) throw Exception('Simulated keystore read failure');
    return _store[key];
  }

  @override
  Future<void> write({required String key, required String value}) async {
    if (failWrites) throw Exception('Simulated keystore write failure');
    _store[key] = value;
  }

  String? rawValue(String key) => _store[key];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('spendly_phase0_hive_test_');
    Hive.init(tempDir.path);
    HiveService.registerAdapters();
    await Hive.openBox<dynamic>(HiveService.settingsBox);
  });

  tearDown(() async {
    await Hive.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('Task 1: Hive Encryption Key Migration', () {
    test('migrates legacy plaintext key to secure storage and keeps encrypted box readable', () async {
      final legacyKey = Hive.generateSecureKey();
      final settings = HiveService.settings;
      await settings.put(
        SecureKeyService.legacySettingsKeyName,
        SecureKeyService.encodeKey(legacyKey),
      );

      // Write an encrypted record using legacy key
      final boxBefore = await Hive.openBox<ExpenseModel>(
        'expenses_legacy_u1',
        encryptionCipher: HiveAesCipher(legacyKey),
      );
      await boxBefore.put(
        'exp-1',
        ExpenseModel(
          id: 'exp-1',
          familyId: 'fam-1',
          createdBy: 'u1',
          amount: 420.0,
          category: 'Food',
          description: 'Lunch',
          paymentMethod: 'UPI',
          expenseDate: DateTime(2026, 12, 1),
          createdAt: DateTime(2026, 12, 1),
          createdByName: 'Preet',
        ),
      );
      await boxBefore.close();

      // Run migration
      final backend = _InMemoryKeyBackend();
      final migratedKey = await SecureKeyService.loadOrMigrateHiveKey(
        settingsBox: settings,
        backend: backend,
      );

      expect(migratedKey, equals(legacyKey));
      expect(settings.containsKey(SecureKeyService.legacySettingsKeyName), isFalse);
      expect(settings.get(SecureKeyService.migratedFlagKey), isTrue);
      expect(
        backend.rawValue(SecureKeyService.secureKeyName),
        equals(SecureKeyService.encodeKey(legacyKey)),
      );

      // Verify encrypted box decrypts cleanly with migrated key
      final boxAfter = await Hive.openBox<ExpenseModel>(
        'expenses_legacy_u1',
        encryptionCipher: HiveAesCipher(migratedKey),
      );
      expect(boxAfter.get('exp-1')?.amount, 420.0);
      expect(boxAfter.get('exp-1')?.description, 'Lunch');
    });

    test('interrupted migration preserves legacy key and recovers on retry', () async {
      final legacyKey = Hive.generateSecureKey();
      final settings = HiveService.settings;
      await settings.put(
        SecureKeyService.legacySettingsKeyName,
        SecureKeyService.encodeKey(legacyKey),
      );

      final backend = _InMemoryKeyBackend()..failWrites = true;

      // Attempt 1: write fails -> legacy key MUST NOT be deleted
      final firstAttemptKey = await SecureKeyService.loadOrMigrateHiveKey(
        settingsBox: settings,
        backend: backend,
      );
      expect(firstAttemptKey, equals(legacyKey));
      expect(settings.containsKey(SecureKeyService.legacySettingsKeyName), isTrue);
      expect(backend.rawValue(SecureKeyService.secureKeyName), isNull);

      // Attempt 2: secure storage recovers -> completes migration safely
      backend.failWrites = false;
      final secondAttemptKey = await SecureKeyService.loadOrMigrateHiveKey(
        settingsBox: settings,
        backend: backend,
      );
      expect(secondAttemptKey, equals(legacyKey));
      expect(settings.containsKey(SecureKeyService.legacySettingsKeyName), isFalse);
      expect(
        backend.rawValue(SecureKeyService.secureKeyName),
        equals(SecureKeyService.encodeKey(legacyKey)),
      );
    });
  });

  group('Task 2: Hive Box Resolution', () {
    test('resolveBaseBoxName accurately resolves multi-word user box names', () {
      expect(
        HiveService.resolveBaseBoxName('family_members_user123'),
        equals(HiveService.familyMembersBox),
      );
      expect(
        HiveService.resolveBaseBoxName('pending_operations_user123'),
        equals(HiveService.pendingOperationsBox),
      );
      expect(
        HiveService.resolveBaseBoxName('payment_accounts_user123'),
        equals(HiveService.paymentAccountsBox),
      );
      expect(
        HiveService.resolveBaseBoxName('notification_preferences_user123'),
        equals(HiveService.notificationPreferencesBox),
      );
      expect(
        HiveService.resolveBaseBoxName('sync_metadata_guest_local'),
        equals(HiveService.syncMetadataBox),
      );
      expect(
        HiveService.resolveBaseBoxName('expenses_user_abc_123'),
        equals(HiveService.expensesBox),
      );
    });
  });

  group('Task 7 & 8: Hive Model Serialization & Backward Compatibility', () {
    test('legacy 10-field ExpenseModel binary payload deserializes with safe 2.0 defaults', () {
      // Simulate binary stream written by legacy 10-field ExpenseModelAdapter
      final writer = BinaryWriterImpl(Hive);
      final dt = DateTime(2026, 10, 15, 11, 30);
      writer
        ..writeByte(10)
        ..writeByte(0)
        ..write('legacy-id-1')
        ..writeByte(1)
        ..write('fam-legacy')
        ..writeByte(2)
        ..write('user-legacy')
        ..writeByte(3)
        ..write(750.0)
        ..writeByte(4)
        ..write('Groceries')
        ..writeByte(5)
        ..write('Legacy store')
        ..writeByte(6)
        ..write('Cash')
        ..writeByte(7)
        ..write(dt)
        ..writeByte(8)
        ..write(dt)
        ..writeByte(9)
        ..write('Preet');

      final bytes = Uint8List.fromList(writer.toBytes());
      final reader = BinaryReaderImpl(bytes, Hive);
      final model = ExpenseModelAdapter().read(reader);
      final domain = model.toDomain();

      expect(domain.id, 'legacy-id-1');
      expect(domain.familyId, 'fam-legacy');
      expect(domain.amount, 750.0);
      expect(domain.scope, ExpenseScope.family);
      expect(domain.direction, TransactionDirection.expense);
      expect(domain.entrySource, EntrySource.manual);
      expect(domain.merchant, isNull);
      expect(domain.paymentAccountId, isNull);
      expect(domain.clientMutationId, isNull);
    });

    test('extended 19-field ExpenseModel and PaymentAccountModel round-trip cleanly', () async {
      final expBox = await Hive.openBox<ExpenseModel>('expenses_test_rt');
      final now = DateTime(2026, 12, 20, 14, 0);
      final expense = Expense(
        id: 'exp-20',
        familyId: '',
        createdBy: 'u1',
        amount: 850.0,
        category: 'Groceries',
        description: 'Bought groceries',
        paymentMethod: 'Net Banking',
        expenseDate: now,
        createdAt: now,
        createdByName: 'Preet',
        scope: ExpenseScope.personal,
        direction: TransactionDirection.expense,
        merchant: 'DMart',
        paymentAccountId: 'acc-hdfc',
        paymentAccountLabel: 'HDFC ••1234',
        referenceId: 'UTR998877',
        entrySource: EntrySource.nl,
        confidenceScore: 0.94,
        clientMutationId: 'mut-uuid-1',
      );
      await expBox.put(expense.id, ExpenseModel.fromDomain(expense));
      final restoredExp = expBox.get(expense.id)!.toDomain();
      expect(restoredExp, equals(expense));

      final accBox = await Hive.openBox<PaymentAccountModel>('payment_accounts_test_rt');
      final account = PaymentAccount(
        id: 'acc-hdfc',
        userId: 'u1',
        scope: 'personal',
        name: 'HDFC Savings',
        accountType: PaymentAccountType.bank,
        institution: 'HDFC Bank',
        last4: '1234',
        openingBalance: 25000.0,
        isDefault: true,
        isArchived: false,
        clientMutationId: 'mut-acc-1',
        createdAt: now,
        updatedAt: now,
      );
      await accBox.put(account.id, PaymentAccountModel.fromDomain(account));
      final restoredAcc = accBox.get(account.id)!.toDomain();
      expect(restoredAcc, equals(account));
    });
  });
}
