import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:spendly/core/providers/auth_providers.dart';
import 'package:spendly/core/providers/state_providers.dart';
import 'package:spendly/core/repositories/family_repository.dart';
import 'package:spendly/core/repositories/payment_account_repository.dart';
import 'package:spendly/core/services/hive_service.dart';
import 'package:spendly/core/utils/error_helper.dart';
import 'package:spendly/main.dart';
import 'package:spendly/models/payment_account.dart';

class PaymentAccountsState {
  final bool isLoading;
  final List<PaymentAccount> accounts;
  final String? error;

  const PaymentAccountsState({
    this.isLoading = false,
    this.accounts = const [],
    this.error,
  });

  factory PaymentAccountsState.initial() => const PaymentAccountsState();

  PaymentAccount? defaultForScope(String scope) {
    final scoped = accounts.where((a) => !a.isArchived && a.scope == scope).toList();
    for (final acc in scoped) {
      if (acc.isDefault) return acc;
    }
    return scoped.isNotEmpty ? scoped.first : null;
  }

  PaymentAccountsState copyWith({
    bool? isLoading,
    List<PaymentAccount>? accounts,
    String? error,
  }) {
    return PaymentAccountsState(
      isLoading: isLoading ?? this.isLoading,
      accounts: accounts ?? this.accounts,
      error: error,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PaymentAccountsState &&
        other.isLoading == isLoading &&
        listEquals(other.accounts, accounts) &&
        other.error == error;
  }

  @override
  int get hashCode => Object.hash(isLoading, Object.hashAll(accounts), error);
}

class PaymentAccountsNotifier extends StateNotifier<PaymentAccountsState> {
  final PaymentAccountRepository _repo;
  final FamilyRepository _familyRepo;
  final Ref _ref;
  StreamSubscription? _hiveSubscription;
  StreamSubscription<String>? _boxSwitchSubscription;
  Timer? _debounceTimer;

  PaymentAccountsNotifier(this._repo, this._familyRepo, this._ref)
      : super(PaymentAccountsState.initial()) {
    _bindHiveWatcher();
    _boxSwitchSubscription = HiveService.userBoxesChanged.listen((_) {
      _bindHiveWatcher();
      loadAccounts();
    });
    loadAccounts();
  }

  void _bindHiveWatcher() {
    _hiveSubscription?.cancel();
    try {
      _hiveSubscription = HiveService.paymentAccounts.watch().listen((_) {
        _debounceTimer?.cancel();
        _debounceTimer = Timer(const Duration(milliseconds: 120), loadAccounts);
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _hiveSubscription?.cancel();
    _boxSwitchSubscription?.cancel();
    _debounceTimer?.cancel();
    super.dispose();
  }

  void reset() {
    state = PaymentAccountsState.initial();
  }

  String _resolveActiveUserId() {
    try {
      final authId = Supabase.instance.client.auth.currentUser?.id;
      if (authId != null && authId.isNotEmpty) return authId;
    } catch (_) {}
    return _ref.read(currentUserProvider)?.id ??
        (HiveService.settings.get('active_user_id') as String? ?? '');
  }

  Future<void> loadAccounts({bool includeArchived = false}) async {
    try {
      final userId = _resolveActiveUserId();
      if (userId.isEmpty) {
        state = PaymentAccountsState.initial();
        return;
      }
      final familyId = _familyRepo.getCurrentFamily(userId)?.id;
      final accounts = _repo.getAccounts(
        userId: userId,
        familyId: familyId,
        includeArchived: includeArchived,
      );
      final nextState = PaymentAccountsState(isLoading: false, accounts: accounts);
      if (state != nextState) {
        state = nextState;
      }
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: ErrorHelper.getReadableErrorMessage(e),
      );
    }
  }

  Future<bool> createAccount({
    required String name,
    required String accountType,
    String scope = 'personal',
    String? institution,
    String? last4,
    double openingBalance = 0.0,
    bool isDefault = false,
  }) async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      final userId = _resolveActiveUserId();
      if (userId.isEmpty) {
        throw Exception('Must be signed in to manage payment accounts.');
      }
      final familyId = _familyRepo.getCurrentFamily(userId)?.id;
      await _repo.createAccount(
        userId: userId,
        familyId: familyId,
        scope: scope,
        name: name,
        accountType: accountType,
        institution: institution,
        last4: last4,
        openingBalance: openingBalance,
        isDefault: isDefault,
      );
      state = state.copyWith(isLoading: false);
      await loadAccounts();
      try {
        _ref.read(syncServiceProvider).syncNow();
      } catch (_) {}
      return true;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: ErrorHelper.getReadableErrorMessage(e),
      );
      return false;
    }
  }

  Future<bool> updateAccount(PaymentAccount account) async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      await _repo.updateAccount(account);
      state = state.copyWith(isLoading: false);
      await loadAccounts();
      try {
        _ref.read(syncServiceProvider).syncNow();
      } catch (_) {}
      return true;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: ErrorHelper.getReadableErrorMessage(e),
      );
      return false;
    }
  }

  Future<bool> deleteOrArchiveAccount(String accountId) async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      final userId = _resolveActiveUserId();
      final familyId = _familyRepo.getCurrentFamily(userId)?.id;
      final archived = await _repo.deleteOrArchiveAccount(
        accountId: accountId,
        userId: userId,
        familyId: familyId,
      );
      state = state.copyWith(isLoading: false);
      await loadAccounts();
      try {
        _ref.read(syncServiceProvider).syncNow();
      } catch (_) {}
      return archived;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: ErrorHelper.getReadableErrorMessage(e),
      );
      return false;
    }
  }
}

final paymentAccountsProvider =
    StateNotifierProvider<PaymentAccountsNotifier, PaymentAccountsState>((ref) {
  final repo = ref.watch(paymentAccountRepositoryProvider);
  final familyRepo = ref.watch(familyRepositoryProvider);
  return PaymentAccountsNotifier(repo, familyRepo, ref);
});
