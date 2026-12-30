import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:spendly/core/services/hive_service.dart';
import 'package:spendly/models/expense.dart';
import 'package:spendly/models/hive/expense_model.dart';
import 'package:spendly/models/hive/pending_operation_model.dart';

final expenseRepositoryProvider = Provider<ExpenseRepository>((ref) {
  return ExpenseRepository();
});

class ExpenseRepository {
  final _uuid = const Uuid();

  /// Returns expenses visible to the active user & family.
  /// - Personal expenses (`scope == 'personal'`) are strictly isolated to [userId].
  /// - Family expenses (`scope == 'family'`) belong to [familyId] when non-empty.
  List<Expense> getExpenses(String familyId, {String? userId}) {
    return HiveService.expenses.values
        .map((e) => e.toDomain())
        .where((e) {
          if (e.isPersonal) {
            return userId == null || userId.isEmpty || e.createdBy == userId;
          }
          if (familyId.isEmpty) {
            return false;
          }
          return e.familyId == familyId;
        })
        .toList()
      ..sort((a, b) => b.expenseDate.compareTo(a.expenseDate));
  }

  Future<Expense> addExpense({
    required String familyId,
    required String createdBy,
    required double amount,
    required String category,
    required String description,
    required String paymentMethod,
    required DateTime expenseDate,
    required String createdByName,
    String? scope,
    String direction = TransactionDirection.expense,
    String? merchant,
    String? paymentAccountId,
    String? paymentAccountLabel,
    String? referenceId,
    String entrySource = EntrySource.manual,
    double? confidenceScore,
  }) async {
    final effectiveScope = scope ??
        (familyId.isEmpty ? ExpenseScope.personal : ExpenseScope.family);
    final effectiveFamilyId =
        effectiveScope == ExpenseScope.personal ? '' : familyId;

    // 1. Create with a temporary local ID and an immutable idempotency UUID
    final tempId = 'local_${_uuid.v4()}';
    final clientMutationId = _uuid.v4();
    final now = DateTime.now();

    final expense = Expense(
      id: tempId,
      familyId: effectiveFamilyId,
      createdBy: createdBy,
      amount: amount,
      category: category,
      description: description,
      paymentMethod: paymentMethod,
      expenseDate: expenseDate,
      createdAt: now,
      createdByName: createdByName,
      scope: effectiveScope,
      direction: direction,
      merchant: merchant,
      paymentAccountId: paymentAccountId,
      paymentAccountLabel: paymentAccountLabel,
      referenceId: referenceId,
      entrySource: entrySource,
      confidenceScore: confidenceScore,
      clientMutationId: clientMutationId,
    );

    // 2. Save immediately to Hive
    final hiveModel = ExpenseModel.fromDomain(expense);
    await HiveService.expenses.put(tempId, hiveModel);

    // 3. Queue Pending Operation
    final pendingOp = PendingOperationModel(
      id: _uuid.v4(),
      type: 'ADD_EXPENSE',
      payload: expense.toJson(),
      userId: createdBy,
      familyId: effectiveFamilyId.isEmpty ? null : effectiveFamilyId,
      timestamp: now,
      deviceId: HiveService.deviceId,
    );
    await HiveService.pendingOperations.put(pendingOp.id, pendingOp);

    return expense;
  }

  Future<Expense> updateExpense(Expense updatedExpense) async {
    // 1. Update in Hive
    final hiveModel = ExpenseModel.fromDomain(updatedExpense);
    await HiveService.expenses.put(updatedExpense.id, hiveModel);

    // 2. Queue Pending Operation
    final pendingOp = PendingOperationModel(
      id: _uuid.v4(),
      type: 'UPDATE_EXPENSE',
      payload: updatedExpense.toJson(),
      userId: updatedExpense.createdBy,
      familyId: updatedExpense.familyId.isEmpty ? null : updatedExpense.familyId,
      timestamp: DateTime.now(),
      deviceId: HiveService.deviceId,
    );
    await HiveService.pendingOperations.put(pendingOp.id, pendingOp);

    return updatedExpense;
  }

  Future<void> deleteExpense(String expenseId, String familyId, String userId) async {
    // 1. Delete from Hive
    await HiveService.expenses.delete(expenseId);

    // 2. Queue Pending Operation
    final pendingOp = PendingOperationModel(
      id: _uuid.v4(),
      type: 'DELETE_EXPENSE',
      payload: {'id': expenseId},
      userId: userId,
      familyId: familyId.isEmpty ? null : familyId,
      timestamp: DateTime.now(),
      deviceId: HiveService.deviceId,
    );
    await HiveService.pendingOperations.put(pendingOp.id, pendingOp);
  }
}
