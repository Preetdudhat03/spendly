import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:intl/intl.dart';
import 'package:spendly/core/providers/state_providers.dart';
import 'package:spendly/core/utils/currency_formatter.dart';
import 'package:spendly/core/utils/schema_validator.dart';
import 'package:spendly/core/widgets/spendly_date_picker.dart';
import 'package:spendly/core/widgets/spendly_toast.dart';
import 'package:spendly/features/expenses/widgets/expense_detail_modal.dart';
import 'package:spendly/features/receipt_import/models/receipt_import_result.dart';
import 'package:spendly/features/receipt_import/models/shared_receipt_item.dart';
import 'package:spendly/features/receipt_import/services/receipt_category_classifier.dart';
import 'package:spendly/features/receipt_import/services/receipt_duplicate_guard.dart';
import 'package:spendly/features/receipt_import/widgets/import_warning_banner.dart';

class ReviewImportedExpenseSheet extends ConsumerStatefulWidget {
  final SharedReceiptItem item;
  final ReceiptImportResult result;
  final int remainingAfterCurrent;
  final ImageProvider? previewImage;
  final ReceiptDuplicateGuard? duplicateGuard;
  final ReceiptCategoryClassifier? classifier;

  const ReviewImportedExpenseSheet({
    super.key,
    required this.item,
    required this.result,
    required this.remainingAfterCurrent,
    this.previewImage,
    this.duplicateGuard,
    this.classifier,
  });

  static Future<void> show(
    BuildContext context, {
    required SharedReceiptItem item,
    required ReceiptImportResult result,
    required int remainingAfterCurrent,
    required Future<void> Function() onCompleteOrDiscard,
    ImageProvider? previewImage,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return ReviewImportedExpenseSheet(
          item: item,
          result: result,
          remainingAfterCurrent: remainingAfterCurrent,
          previewImage: previewImage,
        );
      },
    );
    await onCompleteOrDiscard();
  }

  @override
  ConsumerState<ReviewImportedExpenseSheet> createState() =>
      _ReviewImportedExpenseSheetState();
}

class _ReviewImportedExpenseSheetState
    extends ConsumerState<ReviewImportedExpenseSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _amountController;
  late final TextEditingController _descriptionController;
  final _overrideReasonController = TextEditingController();

  late String _selectedCategory;
  late DateTime _selectedDate;
  String _paymentMethod = 'UPI';
  bool _duplicateOverrideConfirmed = false;
  bool _showFullPreview = false;
  bool _isSaving = false;

  static const List<String> _overridePresetReasons = [
    'Split payment',
    'Different purchase',
    'Previous entry deleted',
  ];

  @override
  void initState() {
    super.initState();
    final amountVal = widget.result.parsed.amount.value;
    _amountController = TextEditingController(
      text: amountVal != null ? CurrencyFormatter.toEditString(amountVal) : '',
    );
    _descriptionController = TextEditingController(
      text: widget.result.suggestedDescription,
    );
    _selectedCategory = ReceiptCategoryClassifier.validUiCategories
            .contains(widget.result.suggestedCategory)
        ? widget.result.suggestedCategory
        : 'Others';
    _selectedDate = widget.result.effectiveDate;
  }

  @override
  void dispose() {
    _amountController.dispose();
    _descriptionController.dispose();
    _overrideReasonController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showSpendlyDatePicker(
      context: context,
      initialDate: _selectedDate.isAfter(now) ? now : _selectedDate,
      firstDate: DateTime(2020),
      lastDate: now,
      title: 'Verify Expense Date',
    );
    if (picked != null && mounted) {
      setState(() {
        _selectedDate = picked;
      });
    }
  }

  Future<void> _confirmAndAdd() async {
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) return;

    if (widget.result.requiresDuplicateOverride) {
      if (!_duplicateOverrideConfirmed) {
        SpendlyToast.showWarning(
          context,
          'Please confirm duplicate override before saving.',
        );
        return;
      }
      if (_overrideReasonController.text.trim().isEmpty) {
        SpendlyToast.showWarning(
          context,
          'Please select or enter a reason for importing this duplicate.',
        );
        return;
      }
    }

    final parsedAmount = double.tryParse(_amountController.text.trim());
    final rawDesc = _descriptionController.text.trim();
    final double amount;

    try {
      amount = SchemaValidator.validateExpenseAmount(parsedAmount);
      SchemaValidator.validateExpenseCategory(_selectedCategory);
      SchemaValidator.validateExpenseDescription(rawDesc);
      SchemaValidator.validatePaymentMethod(_paymentMethod);
      SchemaValidator.validateExpenseDate(_selectedDate);
    } catch (e) {
      SpendlyToast.showWarning(context, e.toString());
      return;
    }

    setState(() => _isSaving = true);

    final finalDesc = rawDesc.isEmpty ? _selectedCategory : rawDesc;
    final success = await ref.read(expenseProvider.notifier).addExpense(
          amount: amount,
          category: _selectedCategory,
          description: finalDesc,
          paymentMethod: _paymentMethod,
          expenseDate: _selectedDate,
        );

    if (!mounted) return;

    if (!success) {
      setState(() => _isSaving = false);
      SpendlyToast.showError(
        context,
        ref.read(expenseProvider).error ?? 'Failed to add expense',
      );
      return;
    }

    // Best-effort duplicate registry + user-scoped category learning (run in parallel)
    final expenses = ref.read(expenseProvider).expenses;
    final savedExpenseId = expenses.isNotEmpty
        ? expenses.first.id
        : 'import_${DateTime.now().millisecondsSinceEpoch}';

    final guard = widget.duplicateGuard ?? ReceiptDuplicateGuard();
    final classifier = widget.classifier ?? ReceiptCategoryClassifier();

    await Future.wait([
      guard.recordImportedReceipt(
        expenseId: savedExpenseId,
        parsed: widget.result.parsed,
        savedAmount: amount,
        savedDescription: finalDesc,
        savedDate: _selectedDate,
        imageSha256: widget.result.imageSha256,
        duplicateOverrideReason: widget.result.requiresDuplicateOverride
            ? _overrideReasonController.text.trim()
            : null,
      ),
      classifier.learnCorrection(
        merchantOrPayee: widget.result.parsed.merchantOrPayee,
        upiId: widget.result.parsed.upiId,
        category: _selectedCategory,
      ),
    ]);

    if (!mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    SpendlyToast.showSuccess(
      context,
      'Expense added (${CurrencyFormatter.format(amount)})',
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final family = ref.watch(familyProvider).family;
    final parsed = widget.result.parsed;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    final canSubmit = !_isSaving &&
        (!widget.result.requiresDuplicateOverride ||
            (_duplicateOverrideConfirmed &&
                _overrideReasonController.text.trim().isNotEmpty));

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.90,
          ),
          margin: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          decoration: BoxDecoration(
            color: theme.cardTheme.color ?? colorScheme.surface,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(
              color: colorScheme.outline.withValues(alpha: isDark ? 0.35 : 0.6),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.14),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(
                        color: colorScheme.onSurfaceVariant.withValues(alpha: 0.3),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),

                  // Header + Thumbnail toggle
                  Row(
                    children: [
                      if (!kIsWeb)
                        GestureDetector(
                          onTap: () =>
                              setState(() => _showFullPreview = !_showFullPreview),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              width: 46,
                              height: 46,
                              color: colorScheme.surfaceContainerHighest,
                              child: Image(
                                image: widget.previewImage ??
                                    ResizeImage(
                                      FileImage(File(widget.item.filePath)),
                                      width: 180,
                                    ),
                                fit: BoxFit.cover,
                                errorBuilder: (context, error, stackTrace) => Icon(
                                  Icons.receipt_long_rounded,
                                  color: colorScheme.primary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Review ${parsed.providerDisplayName} Expense',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              widget.remainingAfterCurrent > 0
                                  ? 'Confirm details • ${widget.remainingAfterCurrent} more queued'
                                  : 'Verify extracted details before saving',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (!kIsWeb)
                        IconButton(
                          tooltip: _showFullPreview
                              ? 'Hide screenshot'
                              : 'Preview screenshot',
                          onPressed: () =>
                              setState(() => _showFullPreview = !_showFullPreview),
                          icon: Icon(
                            _showFullPreview
                                ? Icons.expand_less_rounded
                                : Icons.image_search_rounded,
                          ),
                        ),
                    ],
                  ),

                  if (_showFullPreview && !kIsWeb) ...[
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        height: 220,
                        color: colorScheme.surfaceContainerHighest
                            .withValues(alpha: 0.5),
                        child: Image(
                          image: widget.previewImage ??
                              ResizeImage(
                                FileImage(File(widget.item.filePath)),
                                width: 900,
                              ),
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                  ],

                  const SizedBox(height: 14),

                  // Scope & Payment Account Metadata Row
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      Chip(
                        avatar: Icon(
                          family != null
                              ? Icons.group_outlined
                              : Icons.person_outline_rounded,
                          size: 16,
                          color: colorScheme.primary,
                        ),
                        label: Text(
                          family != null
                              ? 'Family: ${family.name}'
                              : 'Personal (Local)',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                      if (parsed.paymentAccount != null &&
                          parsed.paymentAccount!.isNotEmpty)
                        Chip(
                          avatar: const Icon(Icons.account_balance_outlined, size: 16),
                          label: Text(
                            parsed.paymentAccount!,
                            style: const TextStyle(fontSize: 12),
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                      if (parsed.upiTransactionId != null)
                        Chip(
                          avatar: const Icon(Icons.tag_rounded, size: 16),
                          label: Text(
                            'UTR ••••${parsed.upiTransactionId!.length > 4 ? parsed.upiTransactionId!.substring(parsed.upiTransactionId!.length - 4) : parsed.upiTransactionId!}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                    ],
                  ),

                  const SizedBox(height: 10),

                  // Warnings
                  for (final warning in widget.result.warnings)
                    ImportWarningBanner(warning: warning),

                  // Explicit Duplicate Override Section
                  if (widget.result.requiresDuplicateOverride) ...[
                    Material(
                      color: colorScheme.surfaceContainerHighest
                          .withValues(alpha: 0.45),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(
                          color: Colors.red.withValues(alpha: 0.35),
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            CheckboxListTile(
                              value: _duplicateOverrideConfirmed,
                              onChanged: (val) => setState(
                                () => _duplicateOverrideConfirmed = val ?? false,
                              ),
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              controlAffinity: ListTileControlAffinity.leading,
                              title: const Text(
                                'Import anyway (Duplicate override)',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (_duplicateOverrideConfirmed) ...[
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: _overridePresetReasons.map((reason) {
                                  final selected =
                                      _overrideReasonController.text.trim() ==
                                          reason;
                                  return ChoiceChip(
                                    label: Text(
                                      reason,
                                      style: const TextStyle(fontSize: 11),
                                    ),
                                    selected: selected,
                                    onSelected: (_) => setState(
                                      () =>
                                          _overrideReasonController.text = reason,
                                    ),
                                    visualDensity: VisualDensity.compact,
                                  );
                                }).toList(),
                              ),
                              const SizedBox(height: 8),
                              TextFormField(
                                controller: _overrideReasonController,
                                onChanged: (_) => setState(() {}),
                                decoration: InputDecoration(
                                  labelText: 'Override reason (required)',
                                  hintText:
                                      'e.g., Split bill or separate purchase',
                                  isDense: true,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],

                  // Amount Field
                  TextFormField(
                    controller: _amountController,
                    autofocus: parsed.amount.requiresReview ||
                        parsed.amount.value == null,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      color: colorScheme.primary,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Amount',
                      prefixText: '₹ ',
                      prefixStyle: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        color: colorScheme.primary,
                      ),
                      helperText: parsed.amount.rawText.isNotEmpty
                          ? 'OCR read: "${parsed.amount.rawText}"'
                          : null,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide(
                          color: parsed.amount.requiresReview
                              ? Colors.amber.shade700
                              : colorScheme.outline.withValues(alpha: 0.6),
                          width: parsed.amount.requiresReview ? 1.8 : 1.0,
                        ),
                      ),
                    ),
                    validator: (val) {
                      final d = double.tryParse((val ?? '').trim());
                      try {
                        SchemaValidator.validateExpenseAmount(d);
                        return null;
                      } catch (e) {
                        return e.toString();
                      }
                    },
                  ),
                  const SizedBox(height: 12),

                  // Description / Merchant
                  TextFormField(
                    controller: _descriptionController,
                    decoration: InputDecoration(
                      labelText: 'Description / Payee',
                      hintText: 'e.g., Vikas Rathod - Juice',
                      prefixIcon: const Icon(Icons.storefront_outlined),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    validator: (val) {
                      try {
                        SchemaValidator.validateExpenseDescription(val);
                        return null;
                      } catch (e) {
                        return e.toString();
                      }
                    },
                  ),
                  const SizedBox(height: 14),

                  // Category Picker (15 Spendly categories)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Category',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        _selectedCategory,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: colorScheme.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 84,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount:
                          ReceiptCategoryClassifier.validUiCategories.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (context, index) {
                        final cat =
                            ReceiptCategoryClassifier.validUiCategories[index];
                        final isSelected = _selectedCategory == cat;
                        final catColor = getCategoryColor(cat);
                        return InkWell(
                          onTap: () => setState(() => _selectedCategory = cat),
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            width: 78,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? colorScheme.primary.withValues(alpha: 0.14)
                                  : colorScheme.surfaceContainerHighest
                                      .withValues(alpha: 0.35),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isSelected
                                    ? colorScheme.primary
                                    : colorScheme.outline.withValues(alpha: 0.35),
                                width: isSelected ? 1.8 : 1.0,
                              ),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                SvgPicture.asset(
                                  getCategoryIconPath(cat),
                                  width: 22,
                                  height: 22,
                                  colorFilter: ColorFilter.mode(
                                    isSelected ? colorScheme.primary : catColor,
                                    BlendMode.srcIn,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  cat,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: isSelected
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                    color: isSelected
                                        ? colorScheme.primary
                                        : colorScheme.onSurface,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Date + Payment Method Row
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: _pickDate,
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: widget.result.parsed.dateUncertain
                                    ? Colors.amber.shade700
                                    : colorScheme.outline.withValues(alpha: 0.5),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.calendar_today_outlined, size: 16),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    DateFormat('dd MMM yyyy')
                                        .format(_selectedDate),
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      DropdownButtonHideUnderline(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: colorScheme.outline.withValues(alpha: 0.5),
                            ),
                          ),
                          child: DropdownButton<String>(
                            value: _paymentMethod,
                            items: const [
                              DropdownMenuItem(value: 'UPI', child: Text('UPI')),
                              DropdownMenuItem(value: 'Card', child: Text('Card')),
                              DropdownMenuItem(value: 'Cash', child: Text('Cash')),
                            ],
                            onChanged: (val) {
                              if (val != null) {
                                setState(() => _paymentMethod = val);
                              }
                            },
                          ),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 18),

                  // Action Buttons
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _isSaving
                              ? null
                              : () {
                                  FocusManager.instance.primaryFocus?.unfocus();
                                  Navigator.of(context).pop();
                                },
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: const Text('Cancel'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: ElevatedButton.icon(
                          onPressed: canSubmit ? _confirmAndAdd : null,
                          icon: _isSaving
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(
                                  Icons.check_circle_outline_rounded,
                                  size: 18,
                                ),
                          label: const Text('Confirm & Add'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: colorScheme.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
