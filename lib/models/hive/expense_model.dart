import 'package:hive/hive.dart';
import 'package:spendly/models/expense.dart';

part 'expense_model.g.dart';

@HiveType(typeId: 0)
class ExpenseModel extends HiveObject {
  @HiveField(0)
  final String id;

  @HiveField(1)
  final String familyId;

  @HiveField(2)
  final String createdBy;

  @HiveField(3)
  final double amount;

  @HiveField(4)
  final String category;

  @HiveField(5)
  final String description;

  @HiveField(6)
  final String paymentMethod;

  @HiveField(7)
  final DateTime expenseDate;

  @HiveField(8)
  final DateTime createdAt;

  @HiveField(9)
  final String createdByName;

  // Appended fields for Spendly 2.0 (preserving @HiveField 0..9 for backward compatibility)
  @HiveField(10)
  final String? scope;

  @HiveField(11)
  final String? direction;

  @HiveField(12)
  final String? merchant;

  @HiveField(13)
  final String? paymentAccountId;

  @HiveField(14)
  final String? paymentAccountLabel;

  @HiveField(15)
  final String? referenceId;

  @HiveField(16)
  final String? entrySource;

  @HiveField(17)
  final double? confidenceScore;

  @HiveField(18)
  final String? clientMutationId;

  ExpenseModel({
    required this.id,
    required this.familyId,
    required this.createdBy,
    required this.amount,
    required this.category,
    required this.description,
    required this.paymentMethod,
    required this.expenseDate,
    required this.createdAt,
    required this.createdByName,
    this.scope,
    this.direction,
    this.merchant,
    this.paymentAccountId,
    this.paymentAccountLabel,
    this.referenceId,
    this.entrySource,
    this.confidenceScore,
    this.clientMutationId,
  });

  factory ExpenseModel.fromDomain(Expense expense) {
    return ExpenseModel(
      id: expense.id,
      familyId: expense.familyId,
      createdBy: expense.createdBy,
      amount: expense.amount,
      category: expense.category,
      description: expense.description,
      paymentMethod: expense.paymentMethod,
      expenseDate: expense.expenseDate,
      createdAt: expense.createdAt,
      createdByName: expense.createdByName,
      scope: expense.scope,
      direction: expense.direction,
      merchant: expense.merchant,
      paymentAccountId: expense.paymentAccountId,
      paymentAccountLabel: expense.paymentAccountLabel,
      referenceId: expense.referenceId,
      entrySource: expense.entrySource,
      confidenceScore: expense.confidenceScore,
      clientMutationId: expense.clientMutationId,
    );
  }

  Expense toDomain() {
    final effectiveScope = (scope != null && ExpenseScope.all.contains(scope))
        ? scope!
        : (familyId.isEmpty ? ExpenseScope.personal : ExpenseScope.family);
    return Expense(
      id: id,
      familyId: familyId,
      createdBy: createdBy,
      amount: amount,
      category: category,
      description: description,
      paymentMethod: paymentMethod,
      expenseDate: expenseDate,
      createdAt: createdAt,
      createdByName: createdByName,
      scope: effectiveScope,
      direction: (direction != null && TransactionDirection.all.contains(direction))
          ? direction!
          : TransactionDirection.expense,
      merchant: merchant,
      paymentAccountId: paymentAccountId,
      paymentAccountLabel: paymentAccountLabel,
      referenceId: referenceId,
      entrySource: (entrySource != null && EntrySource.all.contains(entrySource))
          ? entrySource!
          : EntrySource.manual,
      confidenceScore: confidenceScore,
      clientMutationId: clientMutationId,
    );
  }
}
