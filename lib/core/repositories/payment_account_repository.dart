import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:spendly/core/services/hive_service.dart';
import 'package:spendly/core/utils/schema_validator.dart';
import 'package:spendly/models/payment_account.dart';
import 'package:spendly/models/hive/payment_account_model.dart';
import 'package:spendly/models/hive/pending_operation_model.dart';

final paymentAccountRepositoryProvider = Provider<PaymentAccountRepository>((ref) {
  return PaymentAccountRepository();
});

class PaymentAccountRepository {
  final _uuid = const Uuid();

  List<PaymentAccount> getAccounts({
    required String userId,
    String? familyId,
    bool includeArchived = false,
  }) {
    final list = HiveService.paymentAccounts.values
        .map((m) => m.toDomain())
        .where((acc) {
          if (!includeArchived && acc.isArchived) return false;
          if (acc.scope == 'personal') {
            return userId.isEmpty || acc.userId == userId;
          }
          if (familyId == null || familyId.isEmpty) return false;
          return acc.familyId == familyId;
        })
        .toList();

    list.sort((a, b) {
      if (a.isDefault != b.isDefault) return a.isDefault ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return list;
  }

  bool isAccountReferencedByExpenses(String accountId) {
    return HiveService.expenses.values.any((e) => e.paymentAccountId == accountId);
  }

  Future<PaymentAccount> createAccount({
    required String userId,
    String? familyId,
    String scope = 'personal',
    required String name,
    required String accountType,
    String? institution,
    String? last4,
    double openingBalance = 0.0,
    bool isDefault = false,
  }) async {
    final cleanScope = SchemaValidator.validateScope(scope);
    if (cleanScope == 'family' && (familyId == null || familyId.isEmpty)) {
      throw const SchemaValidationException('Family scope requires an active family.');
    }
    final cleanName = SchemaValidator.validateAccountName(name);
    final cleanType = SchemaValidator.validateAccountType(accountType);
    final cleanInstitution = SchemaValidator.validateInstitutionName(institution);
    final cleanLast4 = SchemaValidator.validateLast4(last4);
    final cleanBalance = SchemaValidator.validateOpeningBalance(openingBalance);

    final now = DateTime.now();
    final tempId = 'local_${_uuid.v4()}';
    final mutationId = _uuid.v4();

    if (isDefault) {
      await _clearDefaultForScope(userId: userId, familyId: familyId, scope: cleanScope);
    }

    final account = PaymentAccount(
      id: tempId,
      userId: userId,
      familyId: cleanScope == 'personal' ? null : familyId,
      scope: cleanScope,
      name: cleanName,
      accountType: cleanType,
      institution: cleanInstitution,
      last4: cleanLast4,
      openingBalance: cleanBalance,
      isDefault: isDefault,
      isArchived: false,
      clientMutationId: mutationId,
      createdAt: now,
      updatedAt: now,
    );

    await HiveService.paymentAccounts.put(tempId, PaymentAccountModel.fromDomain(account));

    final pendingOp = PendingOperationModel(
      id: _uuid.v4(),
      type: 'ADD_PAYMENT_ACCOUNT',
      payload: account.toJson(),
      userId: userId,
      familyId: account.familyId,
      timestamp: now,
      deviceId: HiveService.deviceId,
    );
    await HiveService.pendingOperations.put(pendingOp.id, pendingOp);

    return account;
  }

  Future<PaymentAccount> updateAccount(PaymentAccount updated) async {
    final cleanScope = SchemaValidator.validateScope(updated.scope);
    final cleanName = SchemaValidator.validateAccountName(updated.name);
    final cleanType = SchemaValidator.validateAccountType(updated.accountType);
    final cleanInstitution = SchemaValidator.validateInstitutionName(updated.institution);
    final cleanLast4 = SchemaValidator.validateLast4(updated.last4);
    final cleanBalance = SchemaValidator.validateOpeningBalance(updated.openingBalance);

    if (updated.isDefault) {
      await _clearDefaultForScope(
        userId: updated.userId,
        familyId: updated.familyId,
        scope: cleanScope,
        exceptId: updated.id,
      );
    }

    final sanitized = updated.copyWith(
      scope: cleanScope,
      name: cleanName,
      accountType: cleanType,
      institution: cleanInstitution,
      clearInstitution: cleanInstitution == null,
      last4: cleanLast4,
      clearLast4: cleanLast4 == null,
      openingBalance: cleanBalance,
      updatedAt: DateTime.now(),
    );

    await HiveService.paymentAccounts.put(sanitized.id, PaymentAccountModel.fromDomain(sanitized));

    final pendingOp = PendingOperationModel(
      id: _uuid.v4(),
      type: 'UPDATE_PAYMENT_ACCOUNT',
      payload: sanitized.toJson(),
      userId: sanitized.userId,
      familyId: sanitized.familyId,
      timestamp: DateTime.now(),
      deviceId: HiveService.deviceId,
    );
    await HiveService.pendingOperations.put(pendingOp.id, pendingOp);

    return sanitized;
  }

  /// Archives an account if historical expenses reference it; otherwise deletes it cleanly.
  /// Returns `true` if archived, `false` if deleted permanently.
  Future<bool> deleteOrArchiveAccount({
    required String accountId,
    required String userId,
    String? familyId,
  }) async {
    final existing = HiveService.paymentAccounts.get(accountId)?.toDomain();
    if (existing == null) return false;

    if (isAccountReferencedByExpenses(accountId)) {
      final archived = existing.copyWith(
        isArchived: true,
        isDefault: false,
        updatedAt: DateTime.now(),
      );
      await updateAccount(archived);
      return true;
    }

    await HiveService.paymentAccounts.delete(accountId);
    final pendingOp = PendingOperationModel(
      id: _uuid.v4(),
      type: 'DELETE_PAYMENT_ACCOUNT',
      payload: {'id': accountId},
      userId: userId,
      familyId: familyId,
      timestamp: DateTime.now(),
      deviceId: HiveService.deviceId,
    );
    await HiveService.pendingOperations.put(pendingOp.id, pendingOp);
    return false;
  }

  Future<void> _clearDefaultForScope({
    required String userId,
    required String? familyId,
    required String scope,
    String? exceptId,
  }) async {
    final accounts = HiveService.paymentAccounts.values.map((m) => m.toDomain()).toList();
    for (final acc in accounts) {
      if (acc.id == exceptId || !acc.isDefault) continue;
      final sameScope = acc.scope == scope &&
          (scope == 'personal' ? acc.userId == userId : acc.familyId == familyId);
      if (sameScope) {
        final cleared = acc.copyWith(isDefault: false, updatedAt: DateTime.now());
        await HiveService.paymentAccounts.put(cleared.id, PaymentAccountModel.fromDomain(cleared));
        final pendingOp = PendingOperationModel(
          id: _uuid.v4(),
          type: 'UPDATE_PAYMENT_ACCOUNT',
          payload: cleared.toJson(),
          userId: userId,
          familyId: cleared.familyId,
          timestamp: DateTime.now(),
          deviceId: HiveService.deviceId,
        );
        await HiveService.pendingOperations.put(pendingOp.id, pendingOp);
      }
    }
  }
}
