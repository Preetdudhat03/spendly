import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spendly/core/providers/payment_account_provider.dart';
import 'package:spendly/core/providers/settings_provider.dart';
import 'package:spendly/core/providers/state_providers.dart';
import 'package:spendly/core/utils/currency_formatter.dart';
import 'package:spendly/core/utils/schema_validator.dart';
import 'package:spendly/core/widgets/capsule_top_bar.dart';
import 'package:spendly/core/widgets/spendly_toast.dart';
import 'package:spendly/models/payment_account.dart';

class PaymentAccountsScreen extends ConsumerStatefulWidget {
  const PaymentAccountsScreen({super.key});

  @override
  ConsumerState<PaymentAccountsScreen> createState() =>
      _PaymentAccountsScreenState();
}

class _PaymentAccountsScreenState extends ConsumerState<PaymentAccountsScreen> {
  bool _showArchived = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      ref
          .read(paymentAccountsProvider.notifier)
          .loadAccounts(includeArchived: _showArchived);
    });
  }

  IconData _iconForType(String type) {
    switch (type) {
      case PaymentAccountType.bank:
        return Icons.account_balance_rounded;
      case PaymentAccountType.upi:
        return Icons.qr_code_2_rounded;
      case PaymentAccountType.creditCard:
        return Icons.credit_card_rounded;
      case PaymentAccountType.cash:
        return Icons.payments_outlined;
      case PaymentAccountType.wallet:
        return Icons.account_balance_wallet_outlined;
      default:
        return Icons.account_balance_wallet_rounded;
    }
  }

  void _openAccountSheet({PaymentAccount? existing}) {
    final hasFamily = ref.read(familyProvider).family != null;
    final symbol = ref.read(settingsProvider).currencySymbol;
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final institutionCtrl =
        TextEditingController(text: existing?.institution ?? '');
    final last4Ctrl = TextEditingController(text: existing?.last4 ?? '');
    final balanceCtrl = TextEditingController(
      text: existing != null
          ? CurrencyFormatter.toEditString(existing.openingBalance)
          : '0',
    );
    final formKey = GlobalKey<FormState>();

    String selectedType = existing?.accountType ?? PaymentAccountType.bank;
    String selectedScope = existing?.scope ?? 'personal';
    bool isDefault = existing?.isDefault ?? false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).cardTheme.color ??
          Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetCtx) {
        final theme = Theme.of(sheetCtx);
        final colorScheme = theme.colorScheme;
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                24,
                16,
                24,
                MediaQuery.of(ctx).viewInsets.bottom + 28,
              ),
              child: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: colorScheme.outlineVariant,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        existing == null
                            ? 'Add Payment Account'
                            : 'Edit Payment Account',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Only store an account label and optional last 4 digits. Never enter full card numbers, CVV, or PINs.',
                        style: TextStyle(
                          fontSize: 12,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 18),
                      if (hasFamily && existing == null) ...[
                        Text(
                          'Account Scope',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 8),
                        SegmentedButton<String>(
                          segments: const [
                            ButtonSegment(
                              value: 'personal',
                              label: Text('Personal'),
                              icon: Icon(Icons.person_outline_rounded, size: 16),
                            ),
                            ButtonSegment(
                              value: 'family',
                              label: Text('Family'),
                              icon: Icon(Icons.groups_outlined, size: 16),
                            ),
                          ],
                          selected: {selectedScope},
                          onSelectionChanged: (s) {
                            setSheetState(() => selectedScope = s.first);
                          },
                        ),
                        const SizedBox(height: 16),
                      ],
                      DropdownButtonFormField<String>(
                        initialValue: selectedType,
                        decoration: const InputDecoration(
                          labelText: 'Account Type',
                          prefixIcon: Icon(Icons.category_outlined),
                        ),
                        items: PaymentAccountType.all
                            .map(
                              (t) => DropdownMenuItem(
                                value: t,
                                child: Text(PaymentAccountType.labelFor(t)),
                              ),
                            )
                            .toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setSheetState(() => selectedType = val);
                          }
                        },
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: nameCtrl,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'Account Name (e.g. HDFC Savings)',
                          prefixIcon: Icon(Icons.account_balance_wallet_outlined),
                        ),
                        validator: (val) {
                          try {
                            SchemaValidator.validateAccountName(val);
                            return null;
                          } catch (e) {
                            return e.toString();
                          }
                        },
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: institutionCtrl,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'Institution / App (Optional)',
                          hintText: 'e.g. HDFC Bank, GPay, SBI',
                          prefixIcon: Icon(Icons.business_outlined),
                        ),
                        validator: (val) {
                          try {
                            SchemaValidator.validateInstitutionName(val);
                            return null;
                          } catch (e) {
                            return e.toString();
                          }
                        },
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: last4Ctrl,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                                LengthLimitingTextInputFormatter(4),
                              ],
                              decoration: const InputDecoration(
                                labelText: 'Last 4 Digits',
                                hintText: 'Optional',
                              ),
                              validator: (val) {
                                try {
                                  SchemaValidator.validateLast4(val);
                                  return null;
                                } catch (e) {
                                  return e.toString();
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: balanceCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true, signed: true),
                              decoration: InputDecoration(
                                labelText: 'Opening Balance',
                                prefixText: '$symbol ',
                              ),
                              validator: (val) {
                                final parsed =
                                    double.tryParse((val ?? '').trim());
                                try {
                                  SchemaValidator.validateOpeningBalance(parsed);
                                  return null;
                                } catch (e) {
                                  return e.toString();
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          'Default Account',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          'Pre-select for $selectedScope entries',
                          style: const TextStyle(fontSize: 12),
                        ),
                        value: isDefault,
                        onChanged: (v) => setSheetState(() => isDefault = v),
                      ),
                      const SizedBox(height: 16),
                      ElevatedButton(
                        onPressed: () async {
                          if (!formKey.currentState!.validate()) return;
                          final openingBalance = double.tryParse(
                                balanceCtrl.text.trim(),
                              ) ??
                              0.0;
                          final notifier =
                              ref.read(paymentAccountsProvider.notifier);
                          bool ok;
                          if (existing == null) {
                            ok = await notifier.createAccount(
                              name: nameCtrl.text.trim(),
                              accountType: selectedType,
                              scope: selectedScope,
                              institution: institutionCtrl.text.trim().isEmpty
                                  ? null
                                  : institutionCtrl.text.trim(),
                              last4: last4Ctrl.text.trim().isEmpty
                                  ? null
                                  : last4Ctrl.text.trim(),
                              openingBalance: openingBalance,
                              isDefault: isDefault,
                            );
                          } else {
                            ok = await notifier.updateAccount(
                              existing.copyWith(
                                name: nameCtrl.text.trim(),
                                accountType: selectedType,
                                institution:
                                    institutionCtrl.text.trim().isEmpty
                                        ? null
                                        : institutionCtrl.text.trim(),
                                clearInstitution:
                                    institutionCtrl.text.trim().isEmpty,
                                last4: last4Ctrl.text.trim().isEmpty
                                    ? null
                                    : last4Ctrl.text.trim(),
                                clearLast4: last4Ctrl.text.trim().isEmpty,
                                openingBalance: openingBalance,
                                isDefault: isDefault,
                              ),
                            );
                          }
                          if (!ctx.mounted) return;
                          if (ok) {
                            Navigator.of(ctx).pop();
                            if (!mounted) return;
                            SpendlyToast.showSuccess(
                              context,
                              existing == null
                                  ? 'Payment account added'
                                  : 'Payment account updated',
                            );
                          } else {
                            if (!mounted) return;
                            SpendlyToast.showError(
                              context,
                              ref.read(paymentAccountsProvider).error ??
                                  'Failed to save account',
                            );
                          }
                        },
                        child: Text(
                          existing == null ? 'SAVE ACCOUNT' : 'UPDATE ACCOUNT',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _confirmDeleteOrArchive(PaymentAccount account) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove "${account.name}"?'),
        content: const Text(
          'If transactions reference this account, it will be safely archived so your history stays intact. Otherwise it will be deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final archived = await ref
        .read(paymentAccountsProvider.notifier)
        .deleteOrArchiveAccount(account.id);
    if (!mounted) return;
    SpendlyToast.showInfo(
      context,
      archived
          ? '"${account.name}" archived to preserve transaction history.'
          : '"${account.name}" removed.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(paymentAccountsProvider);
    final symbol = ref.watch(settingsProvider).currencySymbol;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final topInset = MediaQuery.of(context).padding.top;
    final contentTopPadding = topInset + 58.0;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: buildCapsuleAppBar(
        context: context,
        title: 'Payment Accounts',
        icon: Icons.account_balance_wallet_rounded,
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openAccountSheet(),
        backgroundColor: colorScheme.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: const Text(
          'Add Account',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: RefreshIndicator(
        edgeOffset: contentTopPadding,
        onRefresh: () => ref
            .read(paymentAccountsProvider.notifier)
            .loadAccounts(includeArchived: _showArchived),
        child: ListView(
          padding: EdgeInsets.fromLTRB(20, contentTopPadding + 8, 20, 100),
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${state.accounts.length} account${state.accounts.length == 1 ? '' : 's'}',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                FilterChip(
                  label: const Text('Show Archived'),
                  selected: _showArchived,
                  onSelected: (val) {
                    setState(() => _showArchived = val);
                    ref
                        .read(paymentAccountsProvider.notifier)
                        .loadAccounts(includeArchived: val);
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (state.accounts.isEmpty)
              Container(
                padding: const EdgeInsets.all(28),
                decoration: BoxDecoration(
                  color: theme.cardTheme.color ?? colorScheme.surface,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFE2E8F0),
                  ),
                ),
                child: Column(
                  children: [
                    Icon(
                      Icons.account_balance_wallet_outlined,
                      size: 48,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'No payment accounts yet',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Add bank accounts, UPI IDs, credit cards, or cash wallets to track balances and automate imports.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              )
            else
              ...state.accounts.map((acc) {
                return Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: theme.cardTheme.color ?? colorScheme.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFE2E8F0),
                    ),
                  ),
                  child: ListTile(
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    leading: CircleAvatar(
                      backgroundColor:
                          colorScheme.primary.withValues(alpha: 0.12),
                      child: Icon(
                        _iconForType(acc.accountType),
                        color: colorScheme.primary,
                      ),
                    ),
                    title: Row(
                      children: [
                        Flexible(
                          child: Text(
                            acc.displayLabel,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: acc.scope == 'personal'
                                ? colorScheme.primary.withValues(alpha: 0.1)
                                : const Color(0xFF22C55E)
                                    .withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            acc.scope == 'personal' ? 'Personal' : 'Family',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: acc.scope == 'personal'
                                  ? colorScheme.primary
                                  : const Color(0xFF16A34A),
                            ),
                          ),
                        ),
                        if (acc.isDefault) ...[
                          const SizedBox(width: 6),
                          Icon(
                            Icons.star_rounded,
                            size: 16,
                            color: const Color(0xFFF59E0B),
                          ),
                        ],
                      ],
                    ),
                    subtitle: Text(
                      '${PaymentAccountType.labelFor(acc.accountType)}'
                      '${acc.institution != null ? ' • ${acc.institution}' : ''}'
                      ' • Opening: ${CurrencyFormatter.format(acc.openingBalance, symbol: symbol)}'
                      '${acc.isArchived ? ' • Archived' : ''}',
                      style: TextStyle(
                        fontSize: 12,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    trailing: PopupMenuButton<String>(
                      onSelected: (value) async {
                        if (value == 'edit') {
                          _openAccountSheet(existing: acc);
                        } else if (value == 'restore') {
                          await ref
                              .read(paymentAccountsProvider.notifier)
                              .updateAccount(acc.copyWith(isArchived: false));
                        } else if (value == 'delete') {
                          await _confirmDeleteOrArchive(acc);
                        }
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: 'edit',
                          child: Text('Edit'),
                        ),
                        if (acc.isArchived)
                          const PopupMenuItem(
                            value: 'restore',
                            child: Text('Restore'),
                          )
                        else
                          const PopupMenuItem(
                            value: 'delete',
                            child: Text('Remove / Archive'),
                          ),
                      ],
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}
