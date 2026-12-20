import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:spendly/core/models/saved_account.dart';
import 'package:spendly/core/providers/account_switch_provider.dart';
import 'package:spendly/core/services/account_switch_service.dart';
import 'package:spendly/core/widgets/spendly_toast.dart';

class ManageAccountsScreen extends ConsumerWidget {
  const ManageAccountsScreen({super.key});

  String _statusLabel(SavedAccount account) {
    if (account.isActive) return 'Active';
    switch (account.status) {
      case SavedAccountStatus.active:
        return 'Saved session';
      case SavedAccountStatus.signedOut:
        return 'Signed out';
      case SavedAccountStatus.requiresReauthentication:
        return 'Session expired';
      case SavedAccountStatus.disabled:
        return 'Unavailable';
    }
  }

  Color _statusColor(SavedAccount account, ColorScheme scheme, Color primary) {
    if (account.isActive) return primary;
    switch (account.status) {
      case SavedAccountStatus.active:
        return const Color(0xFF16A34A);
      case SavedAccountStatus.signedOut:
        return scheme.onSurfaceVariant;
      case SavedAccountStatus.requiresReauthentication:
      case SavedAccountStatus.disabled:
        return scheme.error;
    }
  }

  Future<void> _confirmRemove(
    BuildContext context,
    WidgetRef ref,
    SavedAccount account,
  ) async {
    if (account.isActive) {
      SpendlyToast.showWarning(
        context,
        'Switch to another account or sign out before removing the active account.',
        isAboveNavBar: false,
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove from this device?'),
        content: Text(
          'This removes ${account.displayName} (${account.email}) from the account switcher on this device.\n\n'
          'Your Spendly cloud account, expenses, and family membership will NOT be deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;
    final removed = await ref
        .read(accountSwitchProvider.notifier)
        .removeAccountFromDevice(account.userId);

    if (!context.mounted) return;
    if (removed) {
      SpendlyToast.showSuccess(
        context,
        '${account.displayName} removed from this device',
        isAboveNavBar: false,
      );
    } else {
      SpendlyToast.showError(
        context,
        'Could not remove active account. Switch accounts first.',
        isAboveNavBar: false,
      );
    }
  }

  Future<void> _confirmSignOut(
    BuildContext context,
    WidgetRef ref,
    SavedAccount account,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Sign out ${account.displayName}?'),
        content: Text(
          account.isActive
              ? 'You will be signed out of the active session on this device. Your local data and other saved accounts will remain safe.'
              : 'This clears the saved session for ${account.email} on this device. You can sign back in anytime.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Sign Out'),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;
    await ref.read(accountSwitchProvider.notifier).signOutAccount(account.userId);
    if (!context.mounted) return;
    SpendlyToast.showInfo(
      context,
      'Signed out of ${account.displayName}',
      isAboveNavBar: false,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final switchState = ref.watch(accountSwitchProvider);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final primary = isDark ? const Color(0xFF818CF8) : colorScheme.primary;
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Manage Accounts'),
        actions: [
          TextButton.icon(
            onPressed: switchState.isBusy
                ? null
                : () {
                    ref
                        .read(accountSwitchProvider.notifier)
                        .beginAddAccountFlow();
                    context.push('/login?mode=add_account');
                  },
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Add'),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (switchState.accounts.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        Icon(
                          Icons.manage_accounts_rounded,
                          size: 40,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'No saved accounts on this device',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Sign in to a Spendly account to add it here for fast switching.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                ...switchState.accounts.map((account) {
                  final badgeColor =
                      _statusColor(account, colorScheme, primary);
                  final isTarget = switchState.isBusy &&
                      switchState.targetUserId == account.userId;

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Card(
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                        side: BorderSide(
                          color: account.isActive ? primary : borderColor,
                          width: account.isActive ? 1.5 : 1,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                CircleAvatar(
                                  radius: 22,
                                  backgroundColor:
                                      primary.withValues(alpha: 0.14),
                                  child: Text(
                                    account.initials,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: primary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        account.displayName,
                                        style: theme.textTheme.titleMedium
                                            ?.copyWith(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      Text(
                                        account.email,
                                        style:
                                            theme.textTheme.bodySmall?.copyWith(
                                          color: colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: badgeColor.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    _statusLabel(account),
                                    style: TextStyle(
                                      color: badgeColor,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                if (!account.isActive)
                                  FilledButton.tonalIcon(
                                    onPressed: switchState.isBusy
                                        ? null
                                        : () async {
                                            if (account.needsReauthentication ||
                                                account.status ==
                                                    SavedAccountStatus
                                                        .disabled) {
                                              ref
                                                  .read(accountSwitchProvider
                                                      .notifier)
                                                  .beginAddAccountFlow();
                                              context.push(
                                                '/login?mode=add_account&email=${Uri.encodeComponent(account.email)}',
                                              );
                                              return;
                                            }
                                            final res = await ref
                                                .read(accountSwitchProvider
                                                    .notifier)
                                                .switchToAccount(
                                                  account.userId,
                                                );
                                            if (!context.mounted) return;
                                            if (res.success) {
                                              SpendlyToast.showSuccess(
                                                context,
                                                'Switched to ${account.displayName}',
                                              );
                                              context.go('/home');
                                            } else {
                                              SpendlyToast.showError(
                                                context,
                                                res.message ??
                                                    'Failed to switch account',
                                                isAboveNavBar: false,
                                              );
                                            }
                                          },
                                    icon: isTarget
                                        ? const SizedBox(
                                            width: 14,
                                            height: 14,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Icon(
                                            Icons.swap_horiz_rounded,
                                            size: 18,
                                          ),
                                    label: Text(
                                      account.needsReauthentication
                                          ? 'Sign in again'
                                          : 'Switch',
                                    ),
                                  ),
                                if (account.status == SavedAccountStatus.active)
                                  OutlinedButton.icon(
                                    onPressed: switchState.isBusy
                                        ? null
                                        : () => _confirmSignOut(
                                              context,
                                              ref,
                                              account,
                                            ),
                                    icon: const Icon(
                                      Icons.logout_rounded,
                                      size: 16,
                                    ),
                                    label: const Text('Sign out'),
                                  ),
                                if (!account.isActive)
                                  OutlinedButton.icon(
                                    onPressed: switchState.isBusy
                                        ? null
                                        : () => _confirmRemove(
                                              context,
                                              ref,
                                              account,
                                            ),
                                    icon: Icon(
                                      Icons.delete_outline_rounded,
                                      size: 16,
                                      color: colorScheme.error,
                                    ),
                                    label: Text(
                                      'Remove from device',
                                      style:
                                          TextStyle(color: colorScheme.error),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
              const SizedBox(height: 12),
              Card(
                elevation: 0,
                color: isDark
                    ? const Color(0xFF0F172A).withValues(alpha: 0.45)
                    : const Color(0xFFF8FAFC),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: borderColor),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(
                    '• Sign out ends the session on this device while keeping the account listed.\n'
                    '• Remove from device clears the account from this device only; cloud data is untouched.\n'
                    '• Permanent account deletion is only available in Profile.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      height: 1.5,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
