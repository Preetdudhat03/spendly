import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendly/core/providers/state_providers.dart';
import 'package:spendly/core/repositories/expense_repository.dart';
import 'package:spendly/core/repositories/payment_account_repository.dart';
import 'package:spendly/core/services/db_provider.dart';
import 'package:spendly/core/services/hive_service.dart';
import 'package:spendly/core/services/mock_db_service.dart';
import 'package:spendly/core/theme/app_theme.dart';
import 'package:spendly/core/utils/currency_formatter.dart';
import 'package:spendly/core/utils/schema_validator.dart';
import 'package:spendly/features/family/views/family_setup_screen.dart';
import 'package:spendly/models/expense.dart';
import 'package:spendly/models/payment_account.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('spendly_phase0_acc_test_');
    Hive.init(tempDir.path);
    HiveService.registerAdapters();
    HiveService.setEncryptionKeyForTesting(null);
    await Hive.openBox<dynamic>(HiveService.settingsBox);
    HiveService.resetActiveUserForTesting(HiveService.guestNamespace);
    await HiveService.openUserBoxes(HiveService.guestNamespace);
    await HiveService.openUserBoxes('user-solo');
  });

  tearDown(() async {
    await Hive.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('Task 6: CurrencyFormatter & Settings Integration', () {
    test('CurrencyFormatter dynamically tracks active currency symbol', () async {
      await HiveService.settings.put('currency_symbol', '\$');
      expect(CurrencyFormatter.format(1250), '\$1,250');

      await HiveService.settings.put('currency_symbol', '€');
      expect(CurrencyFormatter.compact(1500), '€1.5k');

      await HiveService.settings.put('currency_symbol', '₹');
      expect(CurrencyFormatter.compact(150000), '₹1.5L');
    });
  });

  group('Task 7: PaymentAccount CRUD, Idempotency & Validation', () {
    test('creates, defaults, updates, and safely archives referenced accounts', () async {
      final repo = PaymentAccountRepository();

      final acc1 = await repo.createAccount(
        userId: 'user-solo',
        scope: 'personal',
        name: 'HDFC Savings',
        accountType: PaymentAccountType.bank,
        institution: 'HDFC Bank',
        last4: '4321',
        openingBalance: 10000,
        isDefault: true,
      );
      expect(acc1.clientMutationId, isNotNull);
      expect(acc1.isDefault, isTrue);

      final acc2 = await repo.createAccount(
        userId: 'user-solo',
        scope: 'personal',
        name: 'Cash Wallet',
        accountType: PaymentAccountType.cash,
        openingBalance: 2000,
        isDefault: true,
      );

      final list = repo.getAccounts(userId: 'user-solo');
      expect(list.length, 2);
      // Setting acc2 default clears acc1 default cleanly
      expect(list.firstWhere((a) => a.id == acc2.id).isDefault, isTrue);
      expect(list.firstWhere((a) => a.id == acc1.id).isDefault, isFalse);

      // Unreferenced acc2 deletes permanently
      final archived2 = await repo.deleteOrArchiveAccount(
        accountId: acc2.id,
        userId: 'user-solo',
      );
      expect(archived2, isFalse);
      expect(repo.getAccounts(userId: 'user-solo').length, 1);

      // Referenced acc1 archives instead of deleting
      final expRepo = ExpenseRepository();
      await expRepo.addExpense(
        familyId: '',
        createdBy: 'user-solo',
        amount: 250,
        category: 'Food',
        description: 'Coffee',
        paymentMethod: 'Net Banking',
        expenseDate: DateTime(2026, 12, 10),
        createdByName: 'Solo',
        scope: ExpenseScope.personal,
        paymentAccountId: acc1.id,
        paymentAccountLabel: acc1.displayLabel,
      );

      final archived1 = await repo.deleteOrArchiveAccount(
        accountId: acc1.id,
        userId: 'user-solo',
      );
      expect(archived1, isTrue);
      expect(repo.getAccounts(userId: 'user-solo'), isEmpty);
      expect(
        repo.getAccounts(userId: 'user-solo', includeArchived: true).first.isArchived,
        isTrue,
      );

      // Pending ops queued for offline sync with user ownership
      expect(
        HiveService.pendingOperations.values
            .where((op) => op.type == 'ADD_PAYMENT_ACCOUNT')
            .length,
        2,
      );
      expect(
        HiveService.pendingOperations.values.every((op) => op.userId == 'user-solo'),
        isTrue,
      );
    });

    test('SchemaValidator rejects full card numbers and invalid last4 digits', () {
      expect(
        () => SchemaValidator.validateAccountName('Card 4111111111111111'),
        throwsA(isA<SchemaValidationException>()),
      );
      expect(
        () => SchemaValidator.validateLast4('12ab'),
        throwsA(isA<SchemaValidationException>()),
      );
      expect(SchemaValidator.validateLast4('9876'), '9876');
    });
  });

  group('Task 10: Personal-Only Onboarding', () {
    test('continuePersonally enables solo mode for current user without disrupting family users', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          authProvider.overrideWith(
            (ref) => AuthNotifier(MockDbService(prefs), ref)
              ..state = AuthState(
                status: AuthStatus.authenticated,
                isLoading: false,
                isInitializing: false,
                userId: 'user-solo',
                displayName: 'Solo',
              ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await HiveService.settings.put('active_user_id', 'user-solo');
      expect(HiveService.isPersonalModeEnabled('user-solo'), isFalse);

      await container.read(familyProvider.notifier).continuePersonally();

      expect(HiveService.isPersonalModeEnabled('user-solo'), isTrue);
      expect(container.read(familyProvider).isPersonalMode, isTrue);
      expect(container.read(familyProvider).family, isNull);
      // Other users remain unaffected
      expect(HiveService.isPersonalModeEnabled('other-user'), isFalse);
    });

    testWidgets('FamilySetupScreen displays Continue Personally option in light and dark mode', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
            child: MaterialApp(
              theme: theme,
              home: const FamilySetupScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Continue Personally'), findsOneWidget);
        expect(find.text('Create a Family'), findsOneWidget);
        expect(find.text('Join a Family'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  });
}
