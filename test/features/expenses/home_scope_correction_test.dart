import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:spendly/core/theme/app_theme.dart';
import 'package:spendly/features/expenses/models/home_financial_summary.dart';
import 'package:spendly/features/expenses/widgets/budget_overview_card.dart';
import 'package:spendly/features/expenses/widgets/financial_hero.dart';
import 'package:spendly/features/expenses/widgets/spending_metric_card.dart';
import 'package:spendly/models/budget.dart';
import 'package:spendly/models/expense.dart';

Expense _exp({
  required String id,
  required String createdBy,
  required double amount,
  required DateTime date,
  String familyId = 'fam-1',
}) {
  return Expense(
    id: id,
    familyId: familyId,
    createdBy: createdBy,
    amount: amount,
    category: 'Food',
    description: 'Item $id',
    paymentMethod: 'UPI',
    expenseDate: date,
    createdAt: date,
    createdByName: createdBy,
  );
}

void main() {
  final now = DateTime(2026, 12, 10, 12, 0);
  final currencyFormat = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);

  group('HomeFinancialSummary Scope Separation & Edge Cases', () {
    test('separates personal spending & daily average from family budget', () {
      final expenses = [
        _exp(id: '1', createdBy: 'user-1', amount: 32.0, date: DateTime(2026, 12, 10, 9, 0)),
        _exp(id: '2', createdBy: 'user-1', amount: 130.0, date: DateTime(2026, 12, 5, 10, 0)),
        _exp(id: '3', createdBy: 'user-2', amount: 27142.15, date: DateTime(2026, 12, 3, 19, 0)),
      ];
      final familyBudget = Budget(
        id: 'b-1',
        familyId: 'fam-1',
        monthlyBudget: 70000.0,
        month: 12,
        year: 2026,
      );

      final summary = HomeFinancialSummary.compute(
        familyExpenses: expenses,
        currentUserId: 'user-1',
        familyBudget: familyBudget,
        now: now,
      );

      // Personal scope
      expect(summary.personal.todayTotal, 32.0);
      expect(summary.personal.monthTotal, 162.0);
      expect(summary.personal.dailyAverage, closeTo(16.2, 0.01));
      expect(summary.personal.transactionCount, 2);

      // Family scope
      expect(summary.family.monthTotal, closeTo(27304.15, 0.01));
      expect(summary.familyBudget.hasBudget, isTrue);
      expect(summary.familyBudget.budgetLimit, 70000.0);
      expect(summary.familyBudget.remaining, closeTo(42695.85, 0.01));
      expect(summary.familyBudget.utilizationPercent, closeTo(39.0059, 0.01));
      expect(summary.familyBudget.isExceeded, isFalse);
    });

    test('Family overspending reports exact exceeded amount and >100% utilization', () {
      final expenses = [
        _exp(id: '1', createdBy: 'user-1', amount: 75000.0, date: DateTime(2026, 12, 4)),
      ];
      final familyBudget = Budget(
        id: 'b-1',
        familyId: 'fam-1',
        monthlyBudget: 70000.0,
        month: 12,
        year: 2026,
      );

      final summary = HomeFinancialSummary.compute(
        familyExpenses: expenses,
        currentUserId: 'user-1',
        familyBudget: familyBudget,
        now: now,
      );

      expect(summary.familyBudget.isExceeded, isTrue);
      expect(summary.familyBudget.exceededBy, 5000.0);
      expect(summary.familyBudget.remaining, 0.0);
      expect(summary.familyBudget.utilizationPercent, closeTo(107.14, 0.01));
    });

    test('Missing or zero family budget never fabricates a fallback limit', () {
      final expenses = [
        _exp(id: '1', createdBy: 'user-1', amount: 500.0, date: DateTime(2026, 12, 4)),
      ];

      final nullBudget = HomeFinancialSummary.compute(
        familyExpenses: expenses,
        currentUserId: 'user-1',
        familyBudget: null,
        now: now,
      );
      expect(nullBudget.familyBudget.hasBudget, isFalse);
      expect(nullBudget.familyBudget.budgetLimit, 0.0);

      final zeroBudget = HomeFinancialSummary.compute(
        familyExpenses: expenses,
        currentUserId: 'user-1',
        familyBudget: Budget(
          id: 'b-0',
          familyId: 'fam-1',
          monthlyBudget: 0.0,
          month: 12,
          year: 2026,
        ),
        now: now,
      );
      expect(zeroBudget.familyBudget.hasBudget, isFalse);
    });

    test('Account switching and null userId never leak another user expenses', () {
      final expenses = [
        _exp(id: '1', createdBy: 'user-1', amount: 162.0, date: DateTime(2026, 12, 10)),
        _exp(id: '2', createdBy: 'user-2', amount: 1200.0, date: DateTime(2026, 12, 10)),
      ];

      final u1 = HomeFinancialSummary.compute(
        familyExpenses: expenses,
        currentUserId: 'user-1',
        familyBudget: null,
        now: now,
      );
      final u2 = HomeFinancialSummary.compute(
        familyExpenses: expenses,
        currentUserId: 'user-2',
        familyBudget: null,
        now: now,
      );
      final signedOut = HomeFinancialSummary.compute(
        familyExpenses: expenses,
        currentUserId: null,
        familyBudget: null,
        now: now,
      );

      expect(u1.personal.monthTotal, 162.0);
      expect(u2.personal.monthTotal, 1200.0);
      expect(signedOut.personal.monthTotal, 0.0);
      expect(signedOut.personal.todayTotal, 0.0);
      expect(signedOut.personal.dailyAverage, 0.0);
    });
  });

  group('Home Scope Widgets Light & Dark Rendering', () {
    testWidgets('renders explicit personal & family labels in both light and dark themes', (tester) async {
      for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: SingleChildScrollView(
                child: Column(
                  children: [
                    FinancialHero(
                      monthTotal: 162.0,
                      currencyFormat: currencyFormat,
                    ),
                    const SpendingMetricCards(
                      todayAmount: '₹32',
                      dailyAvgAmount: '₹16.20',
                      dailyAvgSubtitle: 'Avg/day in Dec',
                    ),
                    BudgetOverviewCard(
                      familySpent: 27304.15,
                      budgetLimit: 70000.0,
                      budgetPercent: 27304.15 / 70000.0,
                      budgetColor: const Color(0xFF22C55E),
                      currencyFormat: currencyFormat,
                      hasBudget: true,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        expect(find.text('MY SPENDING THIS MONTH'), findsOneWidget);
        expect(find.text('MY SPENDING TODAY'), findsOneWidget);
        expect(find.text('MY DAILY AVG'), findsOneWidget);
        expect(find.text('₹16.20'), findsOneWidget);
        expect(find.text('Avg/day in Dec'), findsOneWidget);
        expect(find.text('Family Budget'), findsOneWidget);
        expect(find.text('FAMILY SPENT'), findsOneWidget);
        expect(find.text('FAMILY REMAINING'), findsOneWidget);
        expect(find.text('₹69,838'), findsNothing);
        expect(find.text('No personal budget'), findsNothing);
      }
    });

    testWidgets('BudgetOverviewCard shows OVER BUDGET BY when family spending exceeds limit', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: BudgetOverviewCard(
              familySpent: 75000.0,
              budgetLimit: 70000.0,
              budgetPercent: 75000.0 / 70000.0,
              budgetColor: const Color(0xFFEF4444),
              currencyFormat: currencyFormat,
              hasBudget: true,
            ),
          ),
        ),
      );

      expect(find.text('OVER BUDGET BY'), findsOneWidget);
      expect(find.text('107%'), findsOneWidget);
      expect(find.text('₹5,000.00'), findsOneWidget);
    });

    testWidgets('SpendingMetricCards renders without overflow on narrow 340px width', (tester) async {
      tester.view.physicalSize = const Size(340, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(
            body: Padding(
              padding: EdgeInsets.all(20),
              child: SpendingMetricCards(
                todayAmount: '₹0',
                dailyAvgAmount: '₹14.73',
                dailyAvgSubtitle: 'Avg/day in Dec',
              ),
            ),
          ),
        ),
      );

      expect(find.text('MY SPENDING TODAY'), findsOneWidget);
      expect(find.text('MY DAILY AVG'), findsOneWidget);
      expect(find.text('My spend today'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
