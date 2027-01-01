import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:spendly/core/providers/state_providers.dart';
import 'package:spendly/features/expenses/widgets/expense_detail_modal.dart';
import 'package:spendly/models/expense.dart';

class DrillDownSheet extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final double totalAmount;
  final List<Expense> expenses;
  final String? aiSummary;
  final VoidCallback? onAddExpense;

  const DrillDownSheet({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.totalAmount,
    required this.expenses,
    this.aiSummary,
    this.onAddExpense,
  });

  static void show(
    BuildContext context, {
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required double totalAmount,
    required List<Expense> expenses,
    String? aiSummary,
    VoidCallback? onAddExpense,
  }) {
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (context) => DrillDownSheet(
        title: title,
        subtitle: subtitle,
        icon: icon,
        color: color,
        totalAmount: totalAmount,
        expenses: expenses,
        aiSummary: aiSummary,
        onAddExpense: onAddExpense,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasProviderScope =
        context.findAncestorWidgetOfExactType<UncontrolledProviderScope>() != null;

    if (hasProviderScope) {
      return Consumer(
        builder: (context, ref, _) {
          final liveExpensesState = ref.watch(expenseProvider).expenses;
          final effectiveExpenses = _resolveLiveExpenses(liveExpensesState);
          final effectiveTotal = liveExpensesState.isEmpty
              ? totalAmount
              : effectiveExpenses.fold<double>(0.0, (sum, e) => sum + e.amount);
          return _buildSheet(
            context,
            ref: ref,
            activeExpenses: effectiveExpenses,
            activeTotal: effectiveTotal,
          );
        },
      );
    }

    return _buildSheet(
      context,
      ref: null,
      activeExpenses: expenses,
      activeTotal: totalAmount,
    );
  }

  List<Expense> _resolveLiveExpenses(List<Expense> liveExpenses) {
    if (liveExpenses.isEmpty) return expenses;
    final liveById = {for (final e in liveExpenses) e.id: e};
    final updated = <Expense>[];
    for (final initial in expenses) {
      final match = liveById[initial.id];
      if (match != null) {
        updated.add(match);
      }
    }
    return updated;
  }

  Widget _buildSheet(
    BuildContext context, {
    required WidgetRef? ref,
    required List<Expense> activeExpenses,
    required double activeTotal,
  }) {
    final currencyFmt = NumberFormat.currency(
      locale: 'en_IN',
      symbol: '₹',
      decimalDigits: 2,
    );
    final dateFmt = DateFormat('MMM d, hh:mm a');

    // Aggregate by Member
    final Map<String, double> memberTotals = {};
    for (var e in activeExpenses) {
      memberTotals[e.createdByName] =
          (memberTotals[e.createdByName] ?? 0) + e.amount;
    }
    final sortedMembers = memberTotals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    // Aggregate by Payment Method
    final Map<String, double> paymentTotals = {};
    for (var e in activeExpenses) {
      paymentTotals[e.paymentMethod] =
          (paymentTotals[e.paymentMethod] ?? 0) + e.amount;
    }
    final sortedPayments = paymentTotals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return DraggableScrollableSheet(
      initialChildSize: 0.65,
      minChildSize: 0.4,
      maxChildSize: 0.9,
      builder: (context, scrollController) {
        return Container(
          decoration: BoxDecoration(
            color:
                Theme.of(context).cardTheme.color ??
                Theme.of(context).colorScheme.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
          ),
          child: Column(
            children: [
              // Handle
              const SizedBox(height: 12),
              Container(
                width: 40,
                height: 5,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(2.5),
                ),
              ),
              const SizedBox(height: 20),

              // Header
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24.0),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: color.withOpacity(0.15),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(icon, color: color, size: 28),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                          ),
                          Text(
                            subtitle,
                            style: TextStyle(
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      currencyFmt.format(activeTotal),
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        color: color,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              const Divider(height: 1),

              // Content
              Expanded(
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(24.0, 24.0, 24.0, 90.0),
                  children: [
                    // AI Summary
                    if (aiSummary != null && aiSummary!.isNotEmpty) ...[
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Theme.of(
                            context,
                          ).colorScheme.surfaceContainerHigh.withOpacity(0.5),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: Colors.blue.withOpacity(0.2),
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(
                              Icons.auto_awesome,
                              color: Colors.blue,
                              size: 20,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                aiSummary!,
                                style: TextStyle(
                                  fontSize: 13,
                                  height: 1.4,
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurface,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                    ],

                    // Stats Row
                    Row(
                      children: [
                        _buildStatBox(
                          context,
                          'Transactions',
                          '${activeExpenses.length}',
                          Icons.receipt_long,
                          Colors.purple,
                        ),
                        const SizedBox(width: 12),
                        _buildStatBox(
                          context,
                          'Average',
                          currencyFmt.format(
                            activeTotal / max(1, activeExpenses.length),
                          ),
                          Icons.calculate,
                          Colors.teal,
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),

                    // Top Members
                    if (sortedMembers.length > 1) ...[
                      Text(
                        'Spending by Member',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 12),
                      ...sortedMembers.map(
                        (e) => _buildSimpleRow(
                          context,
                          e.key,
                          currencyFmt.format(e.value),
                          e.value / max(1.0, activeTotal),
                        ),
                      ),
                      const SizedBox(height: 24),
                    ],

                    // Top Payment Methods
                    if (sortedPayments.length > 1) ...[
                      Text(
                        'Payment Methods',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 12),
                      ...sortedPayments.map(
                        (e) => _buildSimpleRow(
                          context,
                          e.key,
                          currencyFmt.format(e.value),
                          e.value / max(1.0, activeTotal),
                        ),
                      ),
                      const SizedBox(height: 24),
                    ],

                    // Recent Transactions
                    Text(
                      'Recent Transactions',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (activeExpenses.isEmpty)
                      Text(
                        'No transactions found.',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      )
                    else
                      ...activeExpenses.take(15).map((exp) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8.0),
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: ref == null
                                  ? null
                                  : () => showExpenseDetail(context, ref, exp),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6.0,
                                  vertical: 6.0,
                                ),
                                child: Row(
                                  children: [
                                    CircleAvatar(
                                      backgroundColor: Theme.of(
                                        context,
                                      ).colorScheme.surfaceContainerHigh,
                                      radius: 20,
                                      child: Text(
                                        exp.createdByName.isNotEmpty
                                            ? exp.createdByName
                                                  .substring(0, 1)
                                                  .toUpperCase()
                                            : 'M',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.primary,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            exp.description.isEmpty
                                                ? exp.category
                                                : exp.description,
                                            style: TextStyle(
                                              fontWeight: FontWeight.w600,
                                              fontSize: 14,
                                              color: Theme.of(
                                                context,
                                              ).colorScheme.onSurface,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${exp.createdByName} • ${dateFmt.format(exp.expenseDate)}',
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: Theme.of(
                                                context,
                                              ).colorScheme.onSurfaceVariant,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Text(
                                      currencyFmt.format(exp.amount),
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.onSurface,
                                      ),
                                    ),
                                    if (ref != null) ...[
                                      const SizedBox(width: 4),
                                      Icon(
                                        Icons.chevron_right_rounded,
                                        size: 18,
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.onSurfaceVariant,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                  ],
                ),
              ),
              if (onAddExpense != null)
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: () {
                          Navigator.of(context).pop();
                          onAddExpense!();
                        },
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Add Expense'),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildStatBox(
    BuildContext context,
    String title,
    String value,
    IconData icon,
    Color color,
  ) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: color.withOpacity(0.08),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color.withOpacity(0.15)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(height: 12),
            Text(
              title,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              value,
              style: TextStyle(
                fontSize: 18,
                color: color,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSimpleRow(
    BuildContext context,
    String title,
    String value,
    double progress,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12.0),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: Text(
              title,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: colorScheme.onSurface,
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress,
                backgroundColor: colorScheme.surfaceContainerHigh,
                color: colorScheme.primary,
                minHeight: 6,
              ),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 70,
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
