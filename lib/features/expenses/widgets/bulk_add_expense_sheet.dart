import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:spendly/core/providers/state_providers.dart';
import 'package:spendly/core/utils/currency_formatter.dart';
import 'package:spendly/core/utils/schema_validator.dart';
import 'package:spendly/core/widgets/spendly_date_picker.dart';
import 'package:spendly/core/widgets/spendly_toast.dart';

class _BulkExpenseRow {
  final TextEditingController amountController;
  final TextEditingController descriptionController;
  String? category;

  _BulkExpenseRow({
    String amount = '',
    String description = '',
    this.category,
  })  : amountController = TextEditingController(text: amount),
        descriptionController = TextEditingController(text: description);

  void dispose() {
    amountController.dispose();
    descriptionController.dispose();
  }
}

/// Modal sheet for quickly logging multiple historical or same-day expenses
/// under a single shared date and payment method.
class BulkAddExpenseSheet extends ConsumerStatefulWidget {
  final DateTime initialDate;
  final List<String> categories;

  const BulkAddExpenseSheet({
    super.key,
    required this.initialDate,
    required this.categories,
  });

  static Future<void> show(
    BuildContext context, {
    required DateTime initialDate,
    required List<String> categories,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (context) => BulkAddExpenseSheet(
        initialDate: initialDate,
        categories: categories,
      ),
    );
  }

  @override
  ConsumerState<BulkAddExpenseSheet> createState() =>
      _BulkAddExpenseSheetState();
}

class _BulkAddExpenseSheetState extends ConsumerState<BulkAddExpenseSheet> {
  static const List<String> _paymentMethods = [
    'UPI',
    'Card',
    'Cash',
    'Net Banking',
  ];

  late DateTime _selectedDate;
  String _paymentMethod = 'UPI';
  final List<_BulkExpenseRow> _rows = [];
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _selectedDate = DateTime(
      widget.initialDate.year,
      widget.initialDate.month,
      widget.initialDate.day,
    );
    _rows.add(_BulkExpenseRow());
    _rows.add(_BulkExpenseRow());
  }

  @override
  void dispose() {
    for (final row in _rows) {
      row.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showSpendlyDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      title: 'Bulk Expense Date',
    );
    if (picked != null) {
      setState(() {
        _selectedDate = picked;
      });
    }
  }

  void _addRow() {
    setState(() {
      _rows.add(_BulkExpenseRow());
    });
  }

  void _duplicateRow(int index) {
    final source = _rows[index];
    setState(() {
      _rows.insert(
        index + 1,
        _BulkExpenseRow(
          amount: source.amountController.text,
          description: source.descriptionController.text,
          category: source.category,
        ),
      );
    });
  }

  void _removeRow(int index) {
    if (_rows.length <= 1) return;
    setState(() {
      final removed = _rows.removeAt(index);
      removed.dispose();
    });
  }

  double get _totalAmount {
    double sum = 0.0;
    for (final row in _rows) {
      final val = double.tryParse(row.amountController.text.trim());
      if (val != null && val > 0) {
        sum += val;
      }
    }
    return sum;
  }

  int get _filledCount {
    int count = 0;
    for (final row in _rows) {
      if (row.amountController.text.trim().isNotEmpty ||
          row.category != null ||
          row.descriptionController.text.trim().isNotEmpty) {
        count++;
      }
    }
    return count;
  }

  Future<void> _saveAll() async {
    if (_isSaving) return;

    final activeRows = _rows.where((r) {
      return r.amountController.text.trim().isNotEmpty ||
          r.category != null ||
          r.descriptionController.text.trim().isNotEmpty;
    }).toList();

    if (activeRows.isEmpty) {
      SpendlyToast.showWarning(
        context,
        'Enter at least one expense amount and category.',
      );
      return;
    }

    final List<({double amount, String category, String description})> validated =
        [];
    try {
      SchemaValidator.validateExpenseDate(_selectedDate);
      SchemaValidator.validatePaymentMethod(_paymentMethod);

      for (int i = 0; i < activeRows.length; i++) {
        final row = activeRows[i];
        final rowNum = i + 1;
        final amtVal = double.tryParse(row.amountController.text.trim());
        if (amtVal == null) {
          throw SchemaValidationException(
            'Row $rowNum: Please enter a valid amount.',
          );
        }
        final cleanAmt = SchemaValidator.validateExpenseAmount(amtVal);
        if (row.category == null) {
          throw SchemaValidationException(
            'Row $rowNum: Please select a category.',
          );
        }
        final cleanCat = SchemaValidator.validateExpenseCategory(row.category);
        final rawDesc = row.descriptionController.text.trim();
        final cleanDesc = SchemaValidator.validateExpenseDescription(rawDesc);
        validated.add((
          amount: cleanAmt,
          category: cleanCat,
          description: cleanDesc.isEmpty ? cleanCat : cleanDesc,
        ));
      }
    } catch (e) {
      SpendlyToast.showWarning(context, e.toString());
      return;
    }

    setState(() => _isSaving = true);
    int savedCount = 0;

    try {
      final notifier = ref.read(expenseProvider.notifier);
      for (final item in validated) {
        final ok = await notifier.addExpense(
          amount: item.amount,
          category: item.category,
          description: item.description,
          paymentMethod: _paymentMethod,
          expenseDate: _selectedDate,
        );
        if (!ok) break;
        savedCount++;
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }

    if (!mounted) return;

    if (savedCount == validated.length) {
      SpendlyToast.showSuccess(
        context,
        'Saved $savedCount expense${savedCount == 1 ? '' : 's'} for ${DateFormat('dd MMM yyyy').format(_selectedDate)}!',
      );
      Navigator.of(context).pop();
    } else {
      SpendlyToast.showError(
        context,
        'Saved $savedCount of ${validated.length} expenses. Please retry remaining items.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      height: MediaQuery.of(context).size.height * 0.88,
      decoration: BoxDecoration(
        color: theme.scaffoldBackgroundColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 12),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: colorScheme.outlineVariant,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colorScheme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.playlist_add_rounded,
                    color: colorScheme.primary,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Bulk Add Expenses',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      Text(
                        'Add multiple expenses for one date at once',
                        style: TextStyle(
                          fontSize: 12,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),

          // Shared Date & Payment Method Bar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  onTap: _isSaving ? null : _pickDate,
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: theme.cardTheme.color ?? colorScheme.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: colorScheme.outline.withValues(alpha: 0.5),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.calendar_today_rounded,
                              size: 16,
                              color: colorScheme.primary,
                            ),
                            const SizedBox(width: 10),
                            const Text(
                              'Expense Date',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.primary.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            DateFormat('dd MMM yyyy').format(_selectedDate),
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                              color: colorScheme.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: _paymentMethods.map((method) {
                      final selected = _paymentMethod == method;
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(method),
                          selected: selected,
                          onSelected: _isSaving
                              ? null
                              : (_) => setState(() => _paymentMethod = method),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),

          const Divider(height: 16),

          // Scrollable list of expense rows
          Expanded(
            child: ListView.separated(
              padding: EdgeInsets.fromLTRB(20, 4, 20, 16 + bottomInset),
              itemCount: _rows.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final row = _rows[index];
                return Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.cardTheme.color ?? colorScheme.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: colorScheme.outline.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Text(
                            '#${index + 1}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: colorScheme.primary,
                            ),
                          ),
                          const Spacer(),
                          IconButton(
                            onPressed:
                                _isSaving ? null : () => _duplicateRow(index),
                            icon: const Icon(Icons.copy_rounded, size: 18),
                            tooltip: 'Duplicate row',
                            visualDensity: VisualDensity.compact,
                          ),
                          if (_rows.length > 1)
                            IconButton(
                              onPressed:
                                  _isSaving ? null : () => _removeRow(index),
                              icon: Icon(
                                Icons.delete_outline_rounded,
                                size: 18,
                                color: colorScheme.error,
                              ),
                              tooltip: 'Remove row',
                              visualDensity: VisualDensity.compact,
                            ),
                        ],
                      ),
                      Row(
                        children: [
                          Expanded(
                            flex: 4,
                            child: TextField(
                              controller: row.amountController,
                              enabled: !_isSaving,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              onChanged: (_) => setState(() {}),
                              decoration: InputDecoration(
                                labelText: 'Amount',
                                prefixText: '₹ ',
                                isDense: true,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 5,
                            child: DropdownButtonFormField<String>(
                              initialValue: row.category,
                              isExpanded: true,
                              decoration: InputDecoration(
                                labelText: 'Category',
                                isDense: true,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              items: widget.categories
                                  .map(
                                    (c) => DropdownMenuItem<String>(
                                      value: c,
                                      child: Text(
                                        c,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: _isSaving
                                  ? null
                                  : (val) =>
                                      setState(() => row.category = val),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: row.descriptionController,
                        enabled: !_isSaving,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          labelText: 'Note (optional)',
                          isDense: true,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),

          // Pinned Footer
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
              decoration: BoxDecoration(
                color: theme.cardTheme.color ?? colorScheme.surface,
                border: Border(
                  top: BorderSide(
                    color: colorScheme.outline.withValues(alpha: 0.3),
                  ),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '$_filledCount item${_filledCount == 1 ? '' : 's'} ready',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      Text(
                        'Total: ${CurrencyFormatter.format(_totalAmount)}',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: colorScheme.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: _isSaving ? null : _addRow,
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Add Row'),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _isSaving ? null : _saveAll,
                          icon: _isSaving
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.check_rounded, size: 18),
                          label: Text(
                            _isSaving ? 'Saving...' : 'Save All ($_filledCount)',
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
