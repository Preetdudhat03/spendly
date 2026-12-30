class PaymentAccountType {
  static const String bank = 'bank';
  static const String upi = 'upi';
  static const String creditCard = 'credit_card';
  static const String cash = 'cash';
  static const String wallet = 'wallet';

  static const List<String> all = [
    bank,
    upi,
    creditCard,
    cash,
    wallet,
  ];

  static String labelFor(String type) {
    switch (type) {
      case bank:
        return 'Bank Account';
      case upi:
        return 'UPI';
      case creditCard:
        return 'Credit Card';
      case cash:
        return 'Cash';
      case wallet:
        return 'Wallet';
      default:
        return 'Account';
    }
  }

  /// Maps a PaymentAccountType back to the legacy paymentMethod label used by
  /// existing Expenses UI & analytics until Phase 1/3 full account breakdowns.
  static String legacyMethodFor(String type) {
    switch (type) {
      case upi:
        return 'UPI';
      case creditCard:
        return 'Card';
      case cash:
        return 'Cash';
      case bank:
        return 'Net Banking';
      case wallet:
        return 'UPI';
      default:
        return 'UPI';
    }
  }
}

class PaymentAccount {
  final String id;
  final String userId;
  final String? familyId;
  final String scope; // 'personal' | 'family'
  final String name;
  final String accountType; // 'bank' | 'upi' | 'credit_card' | 'cash' | 'wallet'
  final String? institution;
  final String? last4;
  final double openingBalance;
  final bool isDefault;
  final bool isArchived;
  final String? clientMutationId;
  final DateTime createdAt;
  final DateTime updatedAt;

  const PaymentAccount({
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

  String get displayLabel {
    final parts = <String>[name];
    if (last4 != null && last4!.isNotEmpty) {
      parts.add('••$last4');
    }
    return parts.join(' ');
  }

  factory PaymentAccount.fromJson(Map<String, dynamic> json) {
    return PaymentAccount(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      familyId: json['family_id'] as String?,
      scope: (json['scope'] as String?) ?? 'personal',
      name: json['name'] as String,
      accountType: (json['account_type'] as String?) ?? PaymentAccountType.bank,
      institution: json['institution'] as String?,
      last4: json['last4'] as String?,
      openingBalance: (json['opening_balance'] as num?)?.toDouble() ?? 0.0,
      isDefault: (json['is_default'] as bool?) ?? false,
      isArchived: (json['is_archived'] as bool?) ?? false,
      clientMutationId: json['client_mutation_id'] as String?,
      createdAt: json['created_at'] != null
          ? DateTime.parse(json['created_at'] as String).toLocal()
          : DateTime.now(),
      updatedAt: json['updated_at'] != null
          ? DateTime.parse(json['updated_at'] as String).toLocal()
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'user_id': userId,
      'family_id': scope == 'personal' ? null : familyId,
      'scope': scope,
      'name': name,
      'account_type': accountType,
      if (institution != null) 'institution': institution,
      if (last4 != null) 'last4': last4,
      'opening_balance': openingBalance,
      'is_default': isDefault,
      'is_archived': isArchived,
      if (clientMutationId != null) 'client_mutation_id': clientMutationId,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
    };
  }

  PaymentAccount copyWith({
    String? id,
    String? userId,
    String? familyId,
    bool clearFamilyId = false,
    String? scope,
    String? name,
    String? accountType,
    String? institution,
    bool clearInstitution = false,
    String? last4,
    bool clearLast4 = false,
    double? openingBalance,
    bool? isDefault,
    bool? isArchived,
    String? clientMutationId,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return PaymentAccount(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      familyId: clearFamilyId ? null : (familyId ?? this.familyId),
      scope: scope ?? this.scope,
      name: name ?? this.name,
      accountType: accountType ?? this.accountType,
      institution: clearInstitution ? null : (institution ?? this.institution),
      last4: clearLast4 ? null : (last4 ?? this.last4),
      openingBalance: openingBalance ?? this.openingBalance,
      isDefault: isDefault ?? this.isDefault,
      isArchived: isArchived ?? this.isArchived,
      clientMutationId: clientMutationId ?? this.clientMutationId,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PaymentAccount &&
        other.id == id &&
        other.userId == userId &&
        other.familyId == familyId &&
        other.scope == scope &&
        other.name == name &&
        other.accountType == accountType &&
        other.institution == institution &&
        other.last4 == last4 &&
        other.openingBalance == openingBalance &&
        other.isDefault == isDefault &&
        other.isArchived == isArchived &&
        other.clientMutationId == clientMutationId &&
        other.createdAt == createdAt &&
        other.updatedAt == updatedAt;
  }

  @override
  int get hashCode => Object.hash(
        id,
        userId,
        familyId,
        scope,
        name,
        accountType,
        institution,
        last4,
        openingBalance,
        isDefault,
        isArchived,
        clientMutationId,
        createdAt,
        updatedAt,
      );
}
