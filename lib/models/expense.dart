class ExpenseScope {
  static const String personal = 'personal';
  static const String family = 'family';

  static const Set<String> all = {personal, family};
}

class TransactionDirection {
  static const String expense = 'expense';
  static const String income = 'income';
  static const String refund = 'refund';
  static const String transfer = 'transfer';

  static const Set<String> all = {expense, income, refund, transfer};
}

class EntrySource {
  static const String manual = 'manual';
  static const String nl = 'nl';
  static const String screenshot = 'screenshot';
  static const String receipt = 'receipt';
  static const String pdf = 'pdf';
  static const String csv = 'csv';
  static const String xlsx = 'xlsx';

  static const Set<String> all = {
    manual,
    nl,
    screenshot,
    receipt,
    pdf,
    csv,
    xlsx,
  };
}

class Expense {
  final String id;
  final String familyId;
  final String createdBy;
  final double amount;
  final String category;
  final String description;
  final String paymentMethod;
  final DateTime expenseDate;
  final DateTime createdAt;
  final String createdByName; // Cached or joined display name for UI contributions

  // Spendly 2.0 Phase 0 extensions (safe defaults for legacy records)
  final String scope; // 'personal' | 'family'
  final String direction; // 'expense' | 'income' | 'refund' | 'transfer'
  final String? merchant;
  final String? paymentAccountId;
  final String? paymentAccountLabel;
  final String? referenceId;
  final String entrySource; // 'manual' | 'nl' | 'screenshot' | 'receipt' | 'pdf' | 'csv' | 'xlsx'
  final double? confidenceScore;
  final String? clientMutationId;

  Expense({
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
    String? scope,
    String? direction,
    this.merchant,
    this.paymentAccountId,
    this.paymentAccountLabel,
    this.referenceId,
    String? entrySource,
    this.confidenceScore,
    this.clientMutationId,
  })  : scope = scope ?? (familyId.isEmpty ? ExpenseScope.personal : ExpenseScope.family),
        direction = direction ?? TransactionDirection.expense,
        entrySource = entrySource ?? EntrySource.manual;

  bool get isPersonal => scope == ExpenseScope.personal;
  bool get isFamily => scope == ExpenseScope.family;
  bool get isExpense => direction == TransactionDirection.expense;
  bool get isIncome => direction == TransactionDirection.income;
  bool get isRefund => direction == TransactionDirection.refund;
  bool get isTransfer => direction == TransactionDirection.transfer;

  factory Expense.fromJson(Map<String, dynamic> json) {
    final rawFamilyId = json['family_id'] as String? ?? '';
    final rawScope = json['scope'] as String?;
    final effectiveScope = (rawScope != null && ExpenseScope.all.contains(rawScope))
        ? rawScope
        : (rawFamilyId.isEmpty ? ExpenseScope.personal : ExpenseScope.family);

    final rawDirection = json['direction'] as String?;
    final effectiveDirection =
        (rawDirection != null && TransactionDirection.all.contains(rawDirection))
            ? rawDirection
            : TransactionDirection.expense;

    final rawEntrySource = json['entry_source'] as String?;
    final effectiveEntrySource =
        (rawEntrySource != null && EntrySource.all.contains(rawEntrySource))
            ? rawEntrySource
            : EntrySource.manual;

    return Expense(
      id: json['id'] as String,
      familyId: rawFamilyId,
      createdBy: json['created_by'] as String,
      amount: (json['amount'] as num).toDouble(),
      category: json['category'] as String,
      description: json['description'] as String? ?? '',
      paymentMethod: json['payment_method'] as String? ?? 'UPI',
      expenseDate: DateTime.parse(json['expense_date'] as String).toLocal(),
      createdAt: DateTime.parse(json['created_at'] as String).toLocal(),
      createdByName: json['created_by_name'] as String? ?? 'Family Member',
      scope: effectiveScope,
      direction: effectiveDirection,
      merchant: json['merchant'] as String?,
      paymentAccountId: json['payment_account_id'] as String?,
      paymentAccountLabel: json['payment_account_label'] as String?,
      referenceId: json['reference_id'] as String?,
      entrySource: effectiveEntrySource,
      confidenceScore: (json['confidence_score'] as num?)?.toDouble(),
      clientMutationId: json['client_mutation_id'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'family_id': scope == ExpenseScope.personal || familyId.isEmpty ? null : familyId,
      'created_by': createdBy,
      'amount': amount,
      'category': category,
      'description': description,
      'payment_method': paymentMethod,
      'expense_date': expenseDate.toUtc().toIso8601String(),
      'created_at': createdAt.toUtc().toIso8601String(),
      'created_by_name': createdByName,
      'scope': scope,
      'direction': direction,
      if (merchant != null) 'merchant': merchant,
      if (paymentAccountId != null) 'payment_account_id': paymentAccountId,
      if (paymentAccountLabel != null) 'payment_account_label': paymentAccountLabel,
      if (referenceId != null) 'reference_id': referenceId,
      'entry_source': entrySource,
      if (confidenceScore != null) 'confidence_score': confidenceScore,
      if (clientMutationId != null) 'client_mutation_id': clientMutationId,
    };
  }

  Expense copyWith({
    String? id,
    String? familyId,
    String? createdBy,
    double? amount,
    String? category,
    String? description,
    String? paymentMethod,
    DateTime? expenseDate,
    DateTime? createdAt,
    String? createdByName,
    String? scope,
    String? direction,
    String? merchant,
    bool clearMerchant = false,
    String? paymentAccountId,
    bool clearPaymentAccountId = false,
    String? paymentAccountLabel,
    bool clearPaymentAccountLabel = false,
    String? referenceId,
    bool clearReferenceId = false,
    String? entrySource,
    double? confidenceScore,
    bool clearConfidenceScore = false,
    String? clientMutationId,
  }) {
    return Expense(
      id: id ?? this.id,
      familyId: familyId ?? this.familyId,
      createdBy: createdBy ?? this.createdBy,
      amount: amount ?? this.amount,
      category: category ?? this.category,
      description: description ?? this.description,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      expenseDate: expenseDate ?? this.expenseDate,
      createdAt: createdAt ?? this.createdAt,
      createdByName: createdByName ?? this.createdByName,
      scope: scope ?? this.scope,
      direction: direction ?? this.direction,
      merchant: clearMerchant ? null : (merchant ?? this.merchant),
      paymentAccountId: clearPaymentAccountId
          ? null
          : (paymentAccountId ?? this.paymentAccountId),
      paymentAccountLabel: clearPaymentAccountLabel
          ? null
          : (paymentAccountLabel ?? this.paymentAccountLabel),
      referenceId: clearReferenceId ? null : (referenceId ?? this.referenceId),
      entrySource: entrySource ?? this.entrySource,
      confidenceScore: clearConfidenceScore
          ? null
          : (confidenceScore ?? this.confidenceScore),
      clientMutationId: clientMutationId ?? this.clientMutationId,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Expense &&
        other.id == id &&
        other.familyId == familyId &&
        other.createdBy == createdBy &&
        other.amount == amount &&
        other.category == category &&
        other.description == description &&
        other.paymentMethod == paymentMethod &&
        other.expenseDate == expenseDate &&
        other.createdAt == createdAt &&
        other.createdByName == createdByName &&
        other.scope == scope &&
        other.direction == direction &&
        other.merchant == merchant &&
        other.paymentAccountId == paymentAccountId &&
        other.paymentAccountLabel == paymentAccountLabel &&
        other.referenceId == referenceId &&
        other.entrySource == entrySource &&
        other.confidenceScore == confidenceScore &&
        other.clientMutationId == clientMutationId;
  }

  @override
  int get hashCode {
    return Object.hash(
      id,
      familyId,
      createdBy,
      amount,
      category,
      description,
      paymentMethod,
      expenseDate,
      createdAt,
      createdByName,
      scope,
      direction,
      merchant,
      paymentAccountId,
      paymentAccountLabel,
      referenceId,
      entrySource,
      confidenceScore,
      clientMutationId,
    );
  }
}
