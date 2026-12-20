import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:spendly/core/constants/config.dart';
import 'package:spendly/core/models/saved_account.dart';
import 'package:spendly/core/providers/auth_providers.dart';
import 'package:spendly/core/providers/state_providers.dart';
import 'package:spendly/core/services/account_manager_service.dart';
import 'package:spendly/core/services/account_session_service.dart';
import 'package:spendly/core/services/db_provider.dart';
import 'package:spendly/core/services/hive_service.dart';
import 'package:spendly/core/services/supabase_db_service.dart';
import 'package:spendly/features/notifications/providers/notification_providers.dart';
import 'package:spendly/features/notifications/services/notification_service.dart';
import 'package:spendly/main.dart';

enum AccountSwitchStatus {
  idle,
  switching,
  restoringSession,
  initializingData,
  success,
  requiresReauthentication,
  failed,
}

class AccountSwitchResult {
  final bool success;
  final AccountSwitchStatus status;
  final String? activeUserId;
  final String? message;

  const AccountSwitchResult({
    required this.success,
    required this.status,
    this.activeUserId,
    this.message,
  });
}

/// Coordinates transactional multi-account switching, session validation,
/// and strict per-account Hive/Sync/Realtime isolation.
class AccountSwitchService {
  final Ref _ref;
  final AccountManagerService _accountManager;
  final AccountSessionService _sessionService;

  bool _isSwitching = false;

  AccountSwitchService(
    this._ref,
    this._accountManager,
    this._sessionService,
  );

  bool get isSwitching => _isSwitching;

  /// Records or updates an authenticated Supabase user in the local registry
  /// and persists its refresh token in secure storage.
  Future<void> registerAuthenticatedSession({
    required User user,
    Session? session,
    String? displayName,
    String? avatarColor,
    bool setAsActive = true,
  }) async {
    final resolvedName = (displayName != null && displayName.trim().isNotEmpty)
        ? displayName.trim()
        : (user.userMetadata?['display_name'] as String? ?? 'User');
    final resolvedColor = avatarColor ??
        (user.userMetadata?['avatar_color'] as String?) ??
        (HiveService.getUserSetting('avatar_color', user.id) as String?);
    final resolvedAvatarUrl = user.userMetadata?['avatar_url'] as String?;
    final createdAt = DateTime.tryParse(user.createdAt);

    final account = SavedAccount(
      userId: user.id,
      email: user.email ?? '',
      displayName: resolvedName,
      avatarUrl: resolvedAvatarUrl,
      avatarColor: resolvedColor,
      lastActiveAt: DateTime.now(),
      createdAt: createdAt,
      status: SavedAccountStatus.active,
      isActive: setAsActive,
    );

    await _accountManager.upsertAccount(account, setAsActive: setAsActive);

    final refreshToken = session?.refreshToken;
    if (refreshToken != null && refreshToken.isNotEmpty) {
      await _sessionService.saveRefreshToken(user.id, refreshToken);
    }
  }

  /// Transactional 7-step account switch workflow.
  Future<AccountSwitchResult> switchToAccount(
    String targetUserId, {
    void Function(AccountSwitchStatus status)? onStatus,
  }) async {
    // Step 1 – Prevent Concurrent Switching
    if (_isSwitching) {
      return const AccountSwitchResult(
        success: false,
        status: AccountSwitchStatus.failed,
        message: 'An account switch is already in progress.',
      );
    }

    final targetAccount = _accountManager.getAccount(targetUserId);
    if (targetAccount == null) {
      return const AccountSwitchResult(
        success: false,
        status: AccountSwitchStatus.failed,
        message: 'Selected account was not found on this device.',
      );
    }

    final previousUserId = _resolveCurrentAuthenticatedUserId();
    if (previousUserId == targetUserId &&
        HiveService.currentUserId == targetUserId) {
      await _accountManager.setActiveUser(targetUserId);
      onStatus?.call(AccountSwitchStatus.success);
      return AccountSwitchResult(
        success: true,
        status: AccountSwitchStatus.success,
        activeUserId: targetUserId,
      );
    }

    _isSwitching = true;
    onStatus?.call(AccountSwitchStatus.switching);
    _ref.read(authProvider.notifier).setAccountSwitching(true);

    try {
      // Capture previous account's latest refresh token before switching so we
      // can switch back or recover cleanly if the target switch fails.
      if (previousUserId != null && previousUserId.isNotEmpty) {
        await _sessionService.captureActiveSession();
      }

      // Step 2 – Stop Previous Account Operations
      final syncService = _ref.read(syncServiceProvider);
      await syncService.pause();

      final notificationService = _ref.read(notificationServiceProvider);
      await notificationService.pauseForAccountSwitch();

      final dbService = _ref.read(dbServiceProvider);
      if (dbService is SupabaseDbService) {
        dbService.clearInMemoryCaches();
      }

      // Step 3 – Validate & Flush Previous Account Data safely
      if (previousUserId != null && previousUserId.isNotEmpty) {
        await syncService.flushPendingOperationsForCurrentUser(
          expectedUserId: previousUserId,
        );
      }

      // Step 4 – Restore Selected Account Session
      onStatus?.call(AccountSwitchStatus.restoringSession);
      final restoreResult =
          await _sessionService.restoreAccountSession(targetUserId);

      if (!restoreResult.success) {
        await _handleRestoreFailure(
          targetUserId: targetUserId,
          previousUserId: previousUserId,
          result: restoreResult,
        );

        final nextStatus = (restoreResult.failureReason ==
                    SessionRestoreFailureReason.expiredOrRevoked ||
                restoreResult.failureReason ==
                    SessionRestoreFailureReason.missingToken ||
                restoreResult.failureReason ==
                    SessionRestoreFailureReason.accountDisabledOrDeleted)
            ? AccountSwitchStatus.requiresReauthentication
            : AccountSwitchStatus.failed;

        onStatus?.call(nextStatus);
        return AccountSwitchResult(
          success: false,
          status: nextStatus,
          activeUserId: previousUserId,
          message: restoreResult.message ?? 'Could not switch accounts.',
        );
      }

      // Critical validation: Supabase currentUser UUID must match targetUserId
      if (AppConfig.isSupabaseInitialized) {
        final verifiedUid = Supabase.instance.client.auth.currentUser?.id;
        if (verifiedUid != targetUserId) {
          debugPrint(
            'AccountSwitchService: Abort switch! Verified UUID ($verifiedUid) != target ($targetUserId)',
          );
          await _recoverPreviousSession(previousUserId);
          onStatus?.call(AccountSwitchStatus.failed);
          return AccountSwitchResult(
            success: false,
            status: AccountSwitchStatus.failed,
            activeUserId: previousUserId,
            message: 'Session verification failed. Restored previous account.',
          );
        }
      }

      // Step 5 – Activate Selected Account
      onStatus?.call(AccountSwitchStatus.initializingData);
      await _activateAccount(targetUserId);

      // Step 6 – Refresh Application UI / Providers
      onStatus?.call(AccountSwitchStatus.success);
      return AccountSwitchResult(
        success: true,
        status: AccountSwitchStatus.success,
        activeUserId: targetUserId,
      );
    } catch (e) {
      debugPrint('AccountSwitchService: Unexpected switch error: $e');
      await _recoverPreviousSession(previousUserId);
      onStatus?.call(AccountSwitchStatus.failed);
      return AccountSwitchResult(
        success: false,
        status: AccountSwitchStatus.failed,
        activeUserId: previousUserId,
        message: 'Failed to switch accounts. Your previous session was preserved.',
      );
    } finally {
      // Step 7 – Release Switching Lock
      _ref.read(authProvider.notifier).setAccountSwitching(false);
      _ref.read(syncServiceProvider).resume();
      _ref.read(notificationServiceProvider).resumeAfterAccountSwitch();
      _isSwitching = false;
    }
  }

  Future<void> _activateAccount(String targetUserId) async {
    // 1. Update registry and open user-scoped Hive boxes
    await _accountManager.setActiveUser(targetUserId);
    await HiveService.openUserBoxes(targetUserId);
    await HiveService.settings.put('active_user_id', targetUserId);

    // 2. Reset active state from previous account so no stale data leaks
    _ref.read(familyProvider.notifier).reset();
    _ref.read(expenseProvider.notifier).reset();
    _ref.read(budgetProvider.notifier).reset();
    _ref.read(notificationsProvider.notifier).reset();
    _ref.read(notificationPreferencesProvider.notifier).reset();

    // 3. Rebind all Hive box watchers to the newly opened user-scoped boxes
    _ref.read(familyProvider.notifier).rebindHiveWatchers();
    _ref.read(expenseProvider.notifier).rebindHiveWatchers();
    _ref.read(budgetProvider.notifier).rebindHiveWatchers();
    _ref.read(notificationsProvider.notifier).rebindHiveWatcher();

    // 4. Refresh profile & auth state for the newly active user
    _ref.invalidate(profileNotifierProvider(targetUserId));
    await _ref.read(authProvider.notifier).syncFromActiveSession();

    // 5. Reload family, expenses, budgets, and notifications from new namespace
    await _ref.read(familyProvider.notifier).loadFamily();
    await _ref.read(expenseProvider.notifier).loadExpenses();
    await _ref.read(budgetProvider.notifier).loadBudget();
    await _ref.read(notificationsProvider.notifier).loadNotifications();
  }

  Future<void> _handleRestoreFailure({
    required String targetUserId,
    required String? previousUserId,
    required SessionRestoreResult result,
  }) async {
    switch (result.failureReason) {
      case SessionRestoreFailureReason.accountDisabledOrDeleted:
        await _accountManager.updateAccountStatus(
          targetUserId,
          SavedAccountStatus.disabled,
        );
        break;
      case SessionRestoreFailureReason.expiredOrRevoked:
      case SessionRestoreFailureReason.missingToken:
        await _accountManager.updateAccountStatus(
          targetUserId,
          SavedAccountStatus.requiresReauthentication,
        );
        break;
      default:
        break;
    }
    await _recoverPreviousSession(previousUserId);
  }

  Future<void> _recoverPreviousSession(String? previousUserId) async {
    if (previousUserId == null || previousUserId.isEmpty) return;
    try {
      final currentUid = _resolveCurrentAuthenticatedUserId();
      if (currentUid != previousUserId) {
        await _sessionService.restoreAccountSession(previousUserId);
      }
      if (HiveService.currentUserId != previousUserId) {
        await HiveService.openUserBoxes(previousUserId);
      }
      await _accountManager.setActiveUser(previousUserId);
      await _ref.read(authProvider.notifier).syncFromActiveSession();
    } catch (e) {
      debugPrint('AccountSwitchService: Recovery of previous session failed: $e');
    }
  }

  /// Signs out an individual account without deleting its registry entry or other accounts.
  Future<void> signOutAccount(String userId) async {
    final currentUid = _resolveCurrentAuthenticatedUserId();
    await _sessionService.deleteSession(userId);
    await _accountManager.updateAccountStatus(
      userId,
      SavedAccountStatus.signedOut,
    );

    if (currentUid == userId) {
      await _ref.read(authProvider.notifier).signOut();
    }
  }

  /// Removes an account from this device only (never deletes its Supabase cloud account).
  Future<bool> removeAccountFromDevice(String userId) async {
    final currentUid = _resolveCurrentAuthenticatedUserId();
    if (currentUid == userId) {
      // Active account must be switched or signed out before removal.
      return false;
    }
    await _sessionService.deleteSession(userId);
    await _accountManager.removeAccount(userId);
    return true;
  }

  String? _resolveCurrentAuthenticatedUserId() {
    if (AppConfig.isSupabaseInitialized) {
      return Supabase.instance.client.auth.currentUser?.id;
    }
    return _ref.read(authProvider).userId;
  }
}
