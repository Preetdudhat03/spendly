import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class BudgetOverviewCard extends StatelessWidget {
  final double familySpent;
  final double budgetLimit;
  final double budgetPercent;
  final Color budgetColor;
  final NumberFormat currencyFormat;
  final bool hasBudget;

  const BudgetOverviewCard({
    super.key,
    required this.familySpent,
    required this.budgetLimit,
    required this.budgetPercent,
    required this.budgetColor,
    required this.currencyFormat,
    this.hasBudget = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    final effectiveHasBudget = hasBudget && budgetLimit > 0;
    final cleanPercent = effectiveHasBudget ? budgetPercent.clamp(0.0, 1.0) : 0.0;
    final remainingBudget = effectiveHasBudget && (budgetLimit - familySpent) > 0
        ? (budgetLimit - familySpent)
        : 0.0;
    final isExceeded = effectiveHasBudget && familySpent > budgetLimit;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: theme.cardTheme.color ?? colorScheme.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: isDark
              ? colorScheme.outline.withValues(alpha: 0.4)
              : colorScheme.outline.withValues(alpha: 0.8),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: isDark
                ? Colors.black.withValues(alpha: 0.2)
                : colorScheme.shadow.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top Row: Title + Progress Badge
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Family Budget',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    effectiveHasBudget
                        ? '${currencyFormat.format(familySpent)} family spent of ${currencyFormat.format(budgetLimit)}'
                        : 'No family budget set for this month',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: (effectiveHasBudget ? budgetColor : colorScheme.onSurfaceVariant)
                      .withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(100),
                  border: Border.all(
                    color: (effectiveHasBudget ? budgetColor : colorScheme.onSurfaceVariant)
                        .withValues(alpha: 0.25),
                    width: 1,
                  ),
                ),
                child: Text(
                  effectiveHasBudget
                      ? '${(budgetPercent * 100).toStringAsFixed(0)}%'
                      : '—',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: effectiveHasBudget ? budgetColor : colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Progress Bar with smooth rounded ends
          Stack(
            children: [
              Container(
                height: 10,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: isDark
                      ? colorScheme.outline.withValues(alpha: 0.3)
                      : const Color(0xFFE2E8F0),
                  borderRadius: BorderRadius.circular(100),
                ),
              ),
              FractionallySizedBox(
                widthFactor: cleanPercent,
                child: Container(
                  height: 10,
                  decoration: BoxDecoration(
                    color: budgetColor,
                    borderRadius: BorderRadius.circular(100),
                    boxShadow: [
                      BoxShadow(
                        color: budgetColor.withValues(alpha: 0.3),
                        blurRadius: 6,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Bottom Metric Breakdown
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'FAMILY SPENT',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    currencyFormat.format(familySpent),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: colorScheme.onSurface,
                    ),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    !effectiveHasBudget
                        ? 'FAMILY REMAINING'
                        : (isExceeded ? 'OVER BUDGET BY' : 'FAMILY REMAINING'),
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                      color: isExceeded ? colorScheme.error : colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    !effectiveHasBudget
                        ? '—'
                        : (isExceeded
                            ? currencyFormat.format(familySpent - budgetLimit)
                            : currencyFormat.format(remainingBudget)),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: !effectiveHasBudget
                          ? colorScheme.onSurfaceVariant
                          : (isExceeded ? colorScheme.error : budgetColor),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}
