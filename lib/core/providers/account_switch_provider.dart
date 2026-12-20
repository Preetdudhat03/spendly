import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:spendly/core/constants/config.dart';
import 'package:spendly/core/models/saved_account.dart';
import 'package:spendly/core/providers/auth_providers.dart';
import 'package:spendly/core/providers/state_providers.dart';
import 'package:spendly/core/services/account_manager_service.dart';
import 'package:spendly/core/services/account_session_service.dart';
import 'package:spendly/core/services/account_switch_service.dart';

final accountManagerServiceProvider = Provider<AccountManagerService>((ref) {
  return AccountManagerService();
});

final accountSessionServiceProvider = Provider<AccountSessionService>((ref) {
  return AccountSessionService();
});

final accountSwitchServiceProvider = Provider<AccountSwitchService>((ref) {
  return AccountSwitchService(
    ref,
    ref.watch(accountManagerServiceProvider),
    ref.watch(accountSessionServiceProvider),
  );
});

class AccountSwitchState {
  final AccountSwitchStatus status;
  final List<SavedAccount> accounts;
  final String? activeUserId;
  final String? targetUserId;
  final String? errorMessage;
  final bool isAddingAccount;
  final String? previousUserIdBeforeAdd;

  const AccountSwitchState({
    this.status = AccountSwitchStatus.idle,
    this.accounts = const [],
    this.activeUserId,
    this.targetUserId,
    this.errorMessage,
    this.isAddingAccount = false,
    this.previousUserIdBeforeAdd,
  });

  bool get isBusy =>
      status == AccountSwitchStatus.switching ||
      status == AccountSwitchStatus.restoringSession ||
      status == AccountSwitchStatus.initializingData;

  SavedAccount? get activeAccount {
    if (activeUserId == null) return null;
    for (final a in accounts) {
      if (a.userId == activeUserId) return a;
    }
    return null;
  }

  AccountSwitchState copyWith({
    AccountSwitchStatus? status,
    List<SavedAccount>? accounts,
    String? activeUserId,
    bool clearActiveUserId = false,
    String? targetUserId,
    bool clearTargetUserId = false,
    String? errorMessage,
    bool clearErrorMessage = false,
    bool? isAddingAccount,
    String? previousUserIdBeforeAdd,
    bool clearPreviousUserIdBeforeAdd = false,
  }) {
    return AccountSwitchState(
      status: status ?? this.status,
      accounts: accounts ?? this.accounts,
      activeUserId:
          clearActiveUserId ? null : (activeUserId ?? this.activeUserId),
      targetUserId:
          clearTargetUserId ? null : (targetUserId ?? this.targetUserId),
      errorMessage:
          clearErrorMessage ? null : (errorMessage ?? this.errorMessage),
      isAddingAccount: isAddingAccount ?? this.isAddingAccount,
      previousUserIdBeforeAdd: clearPreviousUserIdBeforeAdd
          ? null
          : (previousUserIdBeforeAdd ?? this.previousUserIdBeforeAdd),
    );
  }
}

class AccountSwitchNotifier extends StateNotifier<AccountSwitchState> {
  final Ref _ref;
  final AccountManagerService _manager;
  final AccountSessionService _sessionService;
  final AccountSwitchService _switchService;

  AccountSwitchNotifier(
    this._ref,
    this._manager,
    this._sessionService,
    this._switchService,
  ) : super(const AccountSwitchState()) {
    _init();
  }

  void _init() {
    reloadAccounts();

    // Keep registry & secure refresh tokens synced whenever Supabase session updates.
    _ref.listen<AsyncValue<Session?>>(sessionProvider, (prev, next) {
      final session = next.valueOrNull;
      if (session != null && !_switchService.isSwitching) {
        _syncAuthenticatedSession(session);
      }
    });

    // Keep display name / avatar updates reflected in the account registry.
    _ref.listen(authProvider, (prev, next) {
      if (_switchService.isSwitching) return;
      if (next.userId != null && next.userId!.isNotEmpty) {
        _syncFromAuthState(
          userId: next.userId!,
          email: next.email,
          displayName: next.displayName,
          avatarColor: next.avatarColor,
        );
      } else if (prev?.userId != null && next.userId == null) {
        reloadAccounts();
      }
    });
  }

  Future<void> _syncAuthenticatedSession(Session session) async {
    try {
      await _switchService.registerAuthenticatedSession(
        user: session.user,
        session: session,
        setAsActive: true,
      );
      reloadAccounts();
    } catch (e) {
      debugPrint('AccountSwitchNotifier: Session sync error: $e');
    }
  }

  Future<void> _syncFromAuthState({
    required String userId,
    String? email,
    String? displayName,
    String? avatarColor,
  }) async {
    try {
      final existing = _manager.getAccount(userId);
      final supaUser = AppConfig.isSupabaseInitialized
          ? Supabase.instance.client.auth.currentUser
          : null;
      final supaSession = AppConfig.isSupabaseInitialized
          ? Supabase.instance.client.auth.currentSession
          : null;

      if (supaUser != null && supaUser.id == userId) {
        await _switchService.registerAuthenticatedSession(
          user: supaUser,
          session: supaSession,
          displayName: displayName,
          avatarColor: avatarColor,
          setAsActive: true,
        );
      } else {
        await _manager.upsertAccount(
          SavedAccount(
            userId: userId,
            email: email ?? existing?.email ?? '',
            displayName: displayName ?? existing?.displayName ?? 'User',
            avatarUrl: existing?.avatarUrl,
            avatarColor: avatarColor ?? existing?.avatarColor,
            lastActiveAt: DateTime.now(),
            createdAt: existing?.createdAt,
            status: SavedAccountStatus.active,
            isActive: true,
          ),
          setAsActive: true,
        );
      }
      reloadAccounts();
    } catch (e) {
      debugPrint('AccountSwitchNotifier: Auth state sync error: $e');
    }
  }

  void reloadAccounts() {
    final accounts = _manager.getAccounts();
    final verifiedActiveId = AppConfig.isSupabaseInitialized
        ? Supabase.instance.client.auth.currentUser?.id
        : _ref.read(authProvider).userId;

    final effectiveActive = verifiedActiveId ?? _manager.getActiveUserId();
    final normalized = accounts
        .map((a) => a.copyWith(isActive: effectiveActive != null && a.userId == effectiveActive))
        .toList();

    state = state.copyWith(
      accounts: normalized,
      activeUserId: effectiveActive,
      clearActiveUserId: effectiveActive == null,
    );
  }

  Future<AccountSwitchResult> switchToAccount(String targetUserId) async {
    if (state.isBusy) {
      return const AccountSwitchResult(
        success: false,
        status: AccountSwitchStatus.failed,
        message: 'Account switch already in progress.',
      );
    }

    state = state.copyWith(
      status: AccountSwitchStatus.switching,
      targetUserId: targetUserId,
      clearErrorMessage: true,
    );

    final result = await _switchService.switchToAccount(
      targetUserId,
      onStatus: (status) {
        if (mounted) {
          state = state.copyWith(status: status);
        }
      },
    );

    reloadAccounts();

    if (mounted) {
      state = state.copyWith(
        status: result.success ? AccountSwitchStatus.success : result.status,
        clearTargetUserId: true,
        errorMessage: result.success ? null : result.message,
        clearErrorMessage: result.success,
      );
    }

    return result;
  }

  void beginAddAccountFlow() {
    final currentUid = AppConfig.isSupabaseInitialized
        ? Supabase.instance.client.auth.currentUser?.id
        : _ref.read(authProvider).userId;
    // Capture current session refresh token before navigating to add-account login
    _sessionService.captureActiveSession();
    state = state.copyWith(
      isAddingAccount: true,
      previousUserIdBeforeAdd: currentUid,
      clearErrorMessage: true,
    );
  }

  void endAddAccountFlow() {
    state = state.copyWith(
      isAddingAccount: false,
      clearPreviousUserIdBeforeAdd: true,
    );
    reloadAccounts();
  }

  Future<void> signOutAccount(String userId) async {
    await _switchService.signOutAccount(userId);
    reloadAccounts();
  }

  Future<bool> removeAccountFromDevice(String userId) async {
    final removed = await _switchService.removeAccountFromDevice(userId);
    reloadAccounts();
    return removed;
  }

  void resetStatus() {
    state = state.copyWith(
      status: AccountSwitchStatus.idle,
      clearErrorMessage: true,
      clearTargetUserId: true,
    );
  }
}

final accountSwitchProvider =
    StateNotifierProvider<AccountSwitchNotifier, AccountSwitchState>((ref) {
  return AccountSwitchNotifier(
    ref,
    ref.watch(accountManagerServiceProvider),
    ref.watch(accountSessionServiceProvider),
    ref.watch(accountSwitchServiceProvider),
  );
});
