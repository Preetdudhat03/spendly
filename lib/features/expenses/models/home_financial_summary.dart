import 'package:flutter/material.dart';
import 'package:spendly/models/budget.dart';
import 'package:spendly/models/expense.dart';

/// Personal spending metrics scoped strictly to the currently authenticated user.
class PersonalFinancialSummary {
  final double monthTotal;
  final double todayTotal;
  final double dailyAverage;
  final int transactionCount;
  final double? previousMonthTotal;

  const PersonalFinancialSummary({
    required this.monthTotal,
    required this.todayTotal,
    required this.dailyAverage,
    required this.transactionCount,
    this.previousMonthTotal,
  });
}

/// Family-wide spending metrics scoped to the active family.
class FamilyFinancialSummary {
  final double monthTotal;
  final List<Expense> allExpenses;

  const FamilyFinancialSummary({
    required this.monthTotal,
    required this.allExpenses,
  });
}

/// Family budget metrics calculated strictly from the family budget and
/// family-wide monthly spending.
class FamilyBudgetSummary {
  final bool hasBudget;
  final double budgetLimit;
  final double familySpent;
  final double remaining;
  final double utilizationPercent;
  final double utilizationRatio;
  final bool isExceeded;
  final double exceededBy;
  final Color statusColor;

  const FamilyBudgetSummary({
    required this.hasBudget,
    required this.budgetLimit,
    required this.familySpent,
    required this.remaining,
    required this.utilizationPercent,
    required this.utilizationRatio,
    required this.isExceeded,
    required this.exceededBy,
    required this.statusColor,
  });
}

/// Centralized, deterministic financial aggregation for the Home dashboard.
class HomeFinancialSummary {
  final PersonalFinancialSummary personal;
  final FamilyFinancialSummary family;
  final FamilyBudgetSummary familyBudget;

  const HomeFinancialSummary({
    required this.personal,
    required this.family,
    required this.familyBudget,
  });

  static HomeFinancialSummary compute({
    required List<Expense> familyExpenses,
    required String? currentUserId,
    required Budget? familyBudget,
    DateTime? now,
  }) {
    final refNow = now ?? DateTime.now();
    final prevMonthDate = DateTime(refNow.year, refNow.month - 1, 1);

    // 1. Personal Scope: strictly filter by authenticated user's UUID and expense direction.
    // Never fall back to familyExpenses when currentUserId is null/empty.
    // Transfers, income, and refunds never inflate personal spending totals.
    final bool hasValidUser = currentUserId != null && currentUserId.isNotEmpty;
    final Iterable<Expense> personalExpenses = hasValidUser
        ? familyExpenses.where((e) => e.createdBy == currentUserId && e.isExpense)
        : const <Expense>[];

    double personalTodayTotal = 0.0;
    double personalMonthTotal = 0.0;
    double personalPrevMonthTotal = 0.0;
    int personalMonthCount = 0;

    for (final exp in personalExpenses) {
      final d = exp.expenseDate;
      if (d.year == refNow.year && d.month == refNow.month) {
        personalMonthTotal += exp.amount;
        personalMonthCount++;
        if (d.day == refNow.day) {
          personalTodayTotal += exp.amount;
        }
      } else if (d.year == prevMonthDate.year && d.month == prevMonthDate.month) {
        personalPrevMonthTotal += exp.amount;
      }
    }

    final int elapsedDays = refNow.day > 0 ? refNow.day : 1;
    final personalSummary = PersonalFinancialSummary(
      monthTotal: personalMonthTotal,
      todayTotal: personalTodayTotal,
      dailyAverage: personalMonthTotal / elapsedDays,
      transactionCount: personalMonthCount,
      previousMonthTotal: personalPrevMonthTotal > 0 ? personalPrevMonthTotal : null,
    );

    // 2. Family Scope: strictly family-scoped expenses (`isFamily && isExpense`).
    // Personal expenses never leak into family spending or family budget usage.
    double familyMonthTotal = 0.0;
    final familyScopedExpenses =
        familyExpenses.where((e) => e.isFamily && e.isExpense).toList();
    for (final exp in familyScopedExpenses) {
      final d = exp.expenseDate;
      if (d.year == refNow.year && d.month == refNow.month) {
        familyMonthTotal += exp.amount;
      }
    }

    final familySummary = FamilyFinancialSummary(
      monthTotal: familyMonthTotal,
      allExpenses: familyScopedExpenses,
    );

    // 3. Family Budget Scope: handle missing/zero budget and overspending safely.
    final bool hasFamilyBudget =
        familyBudget != null && familyBudget.monthlyBudget > 0;
    final double familyLimit = hasFamilyBudget ? familyBudget.monthlyBudget : 0.0;
    final double ratio = hasFamilyBudget ? (familyMonthTotal / familyLimit) : 0.0;
    final double percent = ratio * 100.0;
    final double rawRemaining = hasFamilyBudget ? (familyLimit - familyMonthTotal) : 0.0;
    final bool familyExceeded = hasFamilyBudget && rawRemaining < 0;

    Color statusColor = const Color(0xFF22C55E); // Green (<70%)
    if (ratio > 0.7 && ratio <= 0.9) {
      statusColor = const Color(0xFFF59E0B); // Amber (70%-90%)
    } else if (ratio > 0.9) {
      statusColor = const Color(0xFFEF4444); // Red (>90% or exceeded)
    }

    final familyBudgetSummary = FamilyBudgetSummary(
      hasBudget: hasFamilyBudget,
      budgetLimit: familyLimit,
      familySpent: familyMonthTotal,
      remaining: rawRemaining > 0 ? rawRemaining : 0.0,
      utilizationPercent: percent,
      utilizationRatio: ratio,
      isExceeded: familyExceeded,
      exceededBy: familyExceeded ? (-rawRemaining) : 0.0,
      statusColor: statusColor,
    );

    return HomeFinancialSummary(
      personal: personalSummary,
      family: familySummary,
      familyBudget: familyBudgetSummary,
    );
  }
}
