import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:spendly/core/models/saved_account.dart';
import 'package:spendly/core/providers/account_switch_provider.dart';
import 'package:spendly/core/services/account_switch_service.dart';
import 'package:spendly/core/widgets/spendly_toast.dart';

Future<void> showAccountSwitcherSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const AccountSwitcherSheet(),
  );
}

class AccountSwitcherSheet extends ConsumerWidget {
  const AccountSwitcherSheet({super.key});

  Color _resolveAvatarColor(SavedAccount account, Color fallback) {
    final hex = account.avatarColor;
    if (hex != null && hex.startsWith('#') && hex.length >= 7) {
      try {
        return Color(int.parse(hex.substring(1, 7), radix: 16) | 0xFF000000);
      } catch (_) {}
    }
    return fallback;
  }

  Future<void> _handleAccountTap(
    BuildContext context,
    WidgetRef ref,
    SavedAccount account,
  ) async {
    if (account.isActive) {
      Navigator.of(context).pop();
      return;
    }

    if (account.needsReauthentication ||
        account.status == SavedAccountStatus.disabled) {
      ref.read(accountSwitchProvider.notifier).beginAddAccountFlow();
      Navigator.of(context).pop();
      context.push(
        '/login?mode=add_account&email=${Uri.encodeComponent(account.email)}',
      );
      return;
    }

    final result = await ref
        .read(accountSwitchProvider.notifier)
        .switchToAccount(account.userId);

    if (!context.mounted) return;

    if (result.success) {
      Navigator.of(context).pop();
      SpendlyToast.showSuccess(
        context,
        'Switched to ${account.displayName}',
      );
    } else if (result.status == AccountSwitchStatus.requiresReauthentication) {
      SpendlyToast.showWarning(
        context,
        result.message ?? 'Session expired. Please sign in again.',
        isAboveNavBar: false,
      );
      ref.read(accountSwitchProvider.notifier).beginAddAccountFlow();
      Navigator.of(context).pop();
      context.push(
        '/login?mode=add_account&email=${Uri.encodeComponent(account.email)}',
      );
    } else {
      SpendlyToast.showError(
        context,
        result.message ?? 'Could not switch accounts.',
        isAboveNavBar: false,
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final switchState = ref.watch(accountSwitchProvider);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final primary = isDark ? const Color(0xFF818CF8) : colorScheme.primary;
    final surface = theme.cardTheme.color ?? colorScheme.surface;
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);

    return Center(
      heightFactor: 1.0,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Container(
          decoration: BoxDecoration(
            color: surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            border: Border(
              top: BorderSide(color: borderColor, width: 1),
              left: BorderSide(color: borderColor, width: 1),
              right: BorderSide(color: borderColor, width: 1),
            ),
          ),
          padding: EdgeInsets.fromLTRB(
            20,
            12,
            20,
            20 + MediaQuery.of(context).viewPadding.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Drag handle
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Switch Account',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Manage your Spendly accounts',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: switchState.isBusy
                        ? null
                        : () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                    tooltip: 'Close',
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (switchState.accounts.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    'No saved accounts on this device yet.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: switchState.accounts.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final account = switchState.accounts[index];
                      final isTarget =
                          switchState.isBusy &&
                          switchState.targetUserId == account.userId;
                      final avatarColor = _resolveAvatarColor(account, primary);

                      return Material(
                        color: account.isActive
                            ? primary.withValues(alpha: isDark ? 0.14 : 0.08)
                            : (isDark
                                ? const Color(0xFF0F172A).withValues(alpha: 0.45)
                                : const Color(0xFFF8FAFC)),
                        borderRadius: BorderRadius.circular(18),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(18),
                          onTap: switchState.isBusy
                              ? null
                              : () => _handleAccountTap(context, ref, account),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: account.isActive
                                    ? primary.withValues(alpha: 0.6)
                                    : borderColor,
                                width: account.isActive ? 1.5 : 1,
                              ),
                            ),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  radius: 22,
                                  backgroundColor:
                                      avatarColor.withValues(alpha: 0.16),
                                  backgroundImage:
                                      (account.avatarUrl != null &&
                                              account.avatarUrl!.isNotEmpty)
                                          ? NetworkImage(account.avatarUrl!)
                                          : null,
                                  child: (account.avatarUrl == null ||
                                          account.avatarUrl!.isEmpty)
                                      ? Text(
                                          account.initials,
                                          style: TextStyle(
                                            fontWeight: FontWeight.w800,
                                            color: avatarColor,
                                            fontSize: 16,
                                          ),
                                        )
                                      : null,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        account.displayName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style:
                                            theme.textTheme.titleSmall?.copyWith(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        account.email.isNotEmpty
                                            ? account.email
                                            : account.userId,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style:
                                            theme.textTheme.bodySmall?.copyWith(
                                          color: colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                if (isTarget)
                                  SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.2,
                                      color: primary,
                                    ),
                                  )
                                else if (account.isActive)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: primary.withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          'Active',
                                          style: TextStyle(
                                            color: primary,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        Icon(
                                          Icons.check_rounded,
                                          size: 14,
                                          color: primary,
                                        ),
                                      ],
                                    ),
                                  )
                                else
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(color: borderColor),
                                    ),
                                    child: Text(
                                      account.needsReauthentication
                                          ? 'Sign in'
                                          : 'Switch',
                                      style:
                                          theme.textTheme.labelMedium?.copyWith(
                                        fontWeight: FontWeight.w700,
                                        color: account.needsReauthentication
                                            ? colorScheme.error
                                            : colorScheme.onSurface,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: switchState.isBusy
                    ? null
                    : () {
                        ref
                            .read(accountSwitchProvider.notifier)
                            .beginAddAccountFlow();
                        Navigator.of(context).pop();
                        context.push('/login?mode=add_account');
                      },
                icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                label: const Text('Add Another Account'),
                style: FilledButton.styleFrom(
                  backgroundColor: primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  textStyle: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: switchState.isBusy
                    ? null
                    : () {
                        Navigator.of(context).pop();
                        context.push('/manage-accounts');
                      },
                icon: const Icon(Icons.manage_accounts_rounded, size: 18),
                label: const Text('Manage Accounts'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  side: BorderSide(color: borderColor),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  textStyle: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
