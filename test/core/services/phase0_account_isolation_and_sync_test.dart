import 'dart:io';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' hide Family, FamilyNotifier;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendly/core/providers/payment_account_provider.dart';
import 'package:spendly/core/providers/state_providers.dart';
import 'package:spendly/core/repositories/expense_repository.dart';
import 'package:spendly/core/repositories/family_repository.dart';
import 'package:spendly/core/services/db_provider.dart';
import 'package:spendly/core/services/hive_service.dart';
import 'package:spendly/core/services/mock_db_service.dart';
import 'package:spendly/core/utils/connectivity_helper.dart';
import 'package:spendly/features/analytics/models/analytics_models.dart';
import 'package:spendly/features/analytics/providers/analytics_providers.dart';
import 'package:spendly/features/expenses/models/home_financial_summary.dart';
import 'package:spendly/models/budget.dart';
import 'package:spendly/models/expense.dart';
import 'package:spendly/models/hive/expense_model.dart';
import 'package:spendly/models/hive/family_member_model.dart';
import 'package:spendly/models/hive/family_model.dart';
import 'package:spendly/models/hive/payment_account_model.dart';
import 'package:spendly/models/payment_account.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('spendly_phase0_iso_test_');
    Hive.init(tempDir.path);
    HiveService.registerAdapters();
    HiveService.setEncryptionKeyForTesting(null);
    await Hive.openBox<dynamic>(HiveService.settingsBox);
    HiveService.resetActiveUserForTesting(HiveService.guestNamespace);
    await HiveService.openUserBoxes(HiveService.guestNamespace);
  });

  tearDown(() async {
    await Hive.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('Task 3: Account Isolation & Watcher Rebinding', () {
    test('switching users isolates Hive data and rebinds Expense/PaymentAccount watchers', () async {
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
                userId: 'user-a',
                displayName: 'Alice',
              ),
          ),
        ],
      );
      addTearDown(container.dispose);

      // Instantiate notifiers while on guest namespace
      final expenseNotifier = container.read(expenseProvider.notifier);
      final accountNotifier = container.read(paymentAccountsProvider.notifier);

      // Switch to User A
      await HiveService.openUserBoxes('user-a');
      final expRepo = ExpenseRepository();
      await expRepo.addExpense(
        familyId: '',
        createdBy: 'user-a',
        amount: 500.0,
        category: 'Food',
        description: 'User A Dinner',
        paymentMethod: 'UPI',
        expenseDate: DateTime(2026, 12, 10),
        createdByName: 'Alice',
        scope: ExpenseScope.personal,
      );
      await HiveService.paymentAccounts.put(
        'acc-a',
        PaymentAccountModel.fromDomain(
          PaymentAccount(
            id: 'acc-a',
            userId: 'user-a',
            scope: 'personal',
            name: 'Alice HDFC',
            accountType: PaymentAccountType.bank,
            createdAt: DateTime(2026, 12, 10),
            updatedAt: DateTime(2026, 12, 10),
          ),
        ),
      );

      await expenseNotifier.loadExpenses();
      await accountNotifier.loadAccounts();
      expect(container.read(expenseProvider).expenses.length, 1);
      expect(container.read(expenseProvider).expenses.first.description, 'User A Dinner');
      expect(container.read(paymentAccountsProvider).accounts.length, 1);
      expect(container.read(paymentAccountsProvider).accounts.first.name, 'Alice HDFC');

      // Switch auth state & boxes to User B
      container.read(authProvider.notifier).state = AuthState(
        status: AuthStatus.authenticated,
        isLoading: false,
        isInitializing: false,
        userId: 'user-b',
        displayName: 'Bob',
      );
      await HiveService.openUserBoxes('user-b');
      await Future<void>.delayed(const Duration(milliseconds: 220));

      // User B must NOT see User A's records
      expect(container.read(expenseProvider).expenses, isEmpty);
      expect(container.read(paymentAccountsProvider).accounts, isEmpty);

      // Write directly to User B's Hive box -> rebound watcher must trigger reload automatically!
      final now = DateTime(2026, 12, 11);
      await HiveService.expenses.put(
        'exp-b1',
        ExpenseModel.fromDomain(
          Expense(
            id: 'exp-b1',
            familyId: '',
            createdBy: 'user-b',
            amount: 999.0,
            category: 'Petrol',
            description: 'User B Fuel',
            paymentMethod: 'Card',
            expenseDate: now,
            createdAt: now,
            createdByName: 'Bob',
            scope: ExpenseScope.personal,
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 250));

      expect(container.read(expenseProvider).expenses.length, 1);
      expect(container.read(expenseProvider).expenses.first.description, 'User B Fuel');

      // Mutate User A's old box while User B is active -> User B state must NOT include User A's record
      final userABox = Hive.box<ExpenseModel>(
        HiveService.getUserBoxName(HiveService.expensesBox, 'user-a'),
      );
      await userABox.put(
        'exp-a2',
        ExpenseModel.fromDomain(
          Expense(
            id: 'exp-a2',
            familyId: '',
            createdBy: 'user-a',
            amount: 111.0,
            category: 'Food',
            description: 'User A Snack',
            paymentMethod: 'Cash',
            expenseDate: now,
            createdAt: now,
            createdByName: 'Alice',
            scope: ExpenseScope.personal,
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 250));

      expect(
        container.read(expenseProvider).expenses.map((e) => e.id).toList(),
        equals(['exp-b1']),
      );
    });
  });

  group('Task 4: ConnectivityHelper', () {
    test('handles List<ConnectivityResult> cleanly for online/offline/multi-result states', () {
      expect(ConnectivityHelper.isConnectedResults([]), isFalse);
      expect(ConnectivityHelper.isConnectedResults([ConnectivityResult.none]), isFalse);
      expect(ConnectivityHelper.isConnectedResults([ConnectivityResult.wifi]), isTrue);
      expect(ConnectivityHelper.isConnectedResults([ConnectivityResult.mobile]), isTrue);
      expect(
        ConnectivityHelper.isConnectedResults([
          ConnectivityResult.none,
          ConnectivityResult.ethernet,
        ]),
        isTrue,
      );
    });
  });

  group('Task 5: Family Deletion Authorization & Personal Scope Preservation', () {
    test('blocks deletion if other members exist or user is not admin, and preserves personal expenses', () async {
      await HiveService.openUserBoxes('admin-1');
      final now = DateTime(2026, 12, 10);

      await HiveService.families.put(
        'fam-1',
        FamilyModel(
          id: 'fam-1',
          name: 'Test Family',
          familyCode: 'FAMILY-1234',
          createdBy: 'admin-1',
          createdAt: now,
        ),
      );
      await HiveService.familyMembers.put(
        'm-admin',
        FamilyMemberModel(
          id: 'm-admin',
          familyId: 'fam-1',
          userId: 'admin-1',
          role: 'admin',
          joinedAt: now,
          displayName: 'Admin',
        ),
      );
      await HiveService.familyMembers.put(
        'm-other',
        FamilyMemberModel(
          id: 'm-other',
          familyId: 'fam-1',
          userId: 'member-2',
          role: 'member',
          joinedAt: now,
          displayName: 'Member',
        ),
      );
      await HiveService.expenses.put(
        'exp-fam',
        ExpenseModel.fromDomain(
          Expense(
            id: 'exp-fam',
            familyId: 'fam-1',
            createdBy: 'admin-1',
            amount: 200,
            category: 'Food',
            description: 'Family Lunch',
            paymentMethod: 'UPI',
            expenseDate: now,
            createdAt: now,
            createdByName: 'Admin',
            scope: ExpenseScope.family,
          ),
        ),
      );
      await HiveService.expenses.put(
        'exp-pers',
        ExpenseModel.fromDomain(
          Expense(
            id: 'exp-pers',
            familyId: '',
            createdBy: 'admin-1',
            amount: 350,
            category: 'Shopping',
            description: 'Private Gift',
            paymentMethod: 'Card',
            expenseDate: now,
            createdAt: now,
            createdByName: 'Admin',
            scope: ExpenseScope.personal,
          ),
        ),
      );

      final repo = FamilyRepository();
      var remoteCalled = false;

      // 1. Blocked while other member exists
      await expectLater(
        () => repo.deleteFamily(
          familyId: 'fam-1',
          actingUserId: 'admin-1',
          requireOnline: false,
          remoteDelete: (_) async => remoteCalled = true,
        ),
        throwsException,
      );
      expect(remoteCalled, isFalse);

      // 2. Remove other member, verify non-admin cannot delete, then admin succeeds
      await HiveService.familyMembers.delete('m-other');

      await expectLater(
        () => repo.deleteFamily(
          familyId: 'fam-1',
          actingUserId: 'stranger-9',
          requireOnline: false,
          remoteDelete: (_) async => remoteCalled = true,
        ),
        throwsException,
      );

      await repo.deleteFamily(
        familyId: 'fam-1',
        actingUserId: 'admin-1',
        requireOnline: false,
        remoteDelete: (_) async => remoteCalled = true,
      );

      expect(HiveService.families.get('fam-1'), isNull);
      expect(HiveService.expenses.get('exp-fam'), isNull);
      expect(HiveService.expenses.get('exp-pers'), isNotNull);
    });
  });

  group('Task 8: Direction & Personal/Family Isolation in Summary & Analytics', () {
    test('transfers, income, and refunds never inflate spending totals and personal expenses never enter family budget', () {
      final now = DateTime(2026, 12, 10, 12, 0);
      final expenses = [
        Expense(
          id: '1',
          familyId: 'fam-1',
          createdBy: 'u1',
          amount: 1000,
          category: 'Food',
          description: 'Family Dinner',
          paymentMethod: 'UPI',
          expenseDate: now,
          createdAt: now,
          createdByName: 'Alice',
          scope: ExpenseScope.family,
          direction: TransactionDirection.expense,
        ),
        Expense(
          id: '2',
          familyId: '',
          createdBy: 'u1',
          amount: 500,
          category: 'Shopping',
          description: 'Personal Book',
          paymentMethod: 'Card',
          expenseDate: now,
          createdAt: now,
          createdByName: 'Alice',
          scope: ExpenseScope.personal,
          direction: TransactionDirection.expense,
        ),
        Expense(
          id: '3',
          familyId: 'fam-1',
          createdBy: 'u1',
          amount: 5000,
          category: 'Others',
          description: 'Self Bank Transfer',
          paymentMethod: 'Net Banking',
          expenseDate: now,
          createdAt: now,
          createdByName: 'Alice',
          scope: ExpenseScope.family,
          direction: TransactionDirection.transfer,
        ),
        Expense(
          id: '4',
          familyId: '',
          createdBy: 'u1',
          amount: 40000,
          category: 'Others',
          description: 'Salary',
          paymentMethod: 'Net Banking',
          expenseDate: now,
          createdAt: now,
          createdByName: 'Alice',
          scope: ExpenseScope.personal,
          direction: TransactionDirection.income,
        ),
      ];

      final budget = Budget(
        id: 'b1',
        familyId: 'fam-1',
        monthlyBudget: 10000,
        month: 12,
        year: 2026,
      );

      final summary = HomeFinancialSummary.compute(
        familyExpenses: expenses,
        currentUserId: 'u1',
        familyBudget: budget,
        now: now,
      );

      // Personal includes both personal + user's family expenses (1000 + 500), excludes transfer & income
      expect(summary.personal.monthTotal, 1500.0);
      // Family budget ONLY counts family-scoped expense (1000), never personal (500), transfer, or income
      expect(summary.family.monthTotal, 1000.0);
      expect(summary.familyBudget.familySpent, 1000.0);

      // Analytics engine also ignores transfer/income/refund
      final analyticsResult = AnalyticsNotifier.runCalculations(
        AnalyticsInput(
          expenses: expenses
              .map(
                (e) => ExpenseAnalyticsInput(
                  id: e.id,
                  amount: e.amount,
                  category: e.category,
                  description: e.description,
                  paymentMethod: e.paymentMethod,
                  expenseDate: e.expenseDate,
                  createdBy: e.createdBy,
                  createdByName: e.createdByName,
                  direction: e.direction,
                  scope: e.scope,
                ),
              )
              .toList(),
          budgetLimit: 10000,
          activeMembersCount: 1,
          filterTypeIndex: AnalyticsFilterType.thisMonth.index,
          customRange: null,
          memberIdToName: {'u1': 'Alice'},
          selectedMemberId: null,
          now: now,
          calculationVersion: 2,
        ),
      );
      expect(analyticsResult.aggregations.currentTotalSpent, 1500.0);
    });
  });
}
