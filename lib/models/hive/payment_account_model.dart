import 'package:hive/hive.dart';
import 'package:spendly/models/payment_account.dart';

part 'payment_account_model.g.dart';

@HiveType(typeId: 7)
class PaymentAccountModel extends HiveObject {
  @HiveField(0)
  final String id;

  @HiveField(1)
  final String userId;

  @HiveField(2)
  final String? familyId;

  @HiveField(3)
  final String scope;

  @HiveField(4)
  final String name;

  @HiveField(5)
  final String accountType;

  @HiveField(6)
  final String? institution;

  @HiveField(7)
  final String? last4;

  @HiveField(8)
  final double openingBalance;

  @HiveField(9)
  final bool isDefault;

  @HiveField(10)
  final bool isArchived;

  @HiveField(11)
  final String? clientMutationId;

  @HiveField(12)
  final DateTime createdAt;

  @HiveField(13)
  final DateTime updatedAt;

  PaymentAccountModel({
    required this.id,
    required this.userId,
    this.familyId,
    this.scope = 'personal',
    required this.name,
    required this.accountType,
    this.institution,
    this.last4,
    this.openingBalance = 0.0,
    this.isDefault = false,
    this.isArchived = false,
    this.clientMutationId,
    required this.createdAt,
    required this.updatedAt,
  });

  factory PaymentAccountModel.fromDomain(PaymentAccount account) {
    return PaymentAccountModel(
      id: account.id,
      userId: account.userId,
      familyId: account.familyId,
      scope: account.scope,
      name: account.name,
      accountType: account.accountType,
      institution: account.institution,
      last4: account.last4,
      openingBalance: account.openingBalance,
      isDefault: account.isDefault,
      isArchived: account.isArchived,
      clientMutationId: account.clientMutationId,
      createdAt: account.createdAt,
      updatedAt: account.updatedAt,
    );
  }

  PaymentAccount toDomain() {
    return PaymentAccount(
      id: id,
      userId: userId,
      familyId: familyId,
      scope: scope,
      name: name,
      accountType: accountType,
      institution: institution,
      last4: last4,
      openingBalance: openingBalance,
      isDefault: isDefault,
      isArchived: isArchived,
      clientMutationId: clientMutationId,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }
}
