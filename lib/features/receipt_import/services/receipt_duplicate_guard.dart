import 'package:hive/hive.dart';
import 'package:spendly/core/services/hive_service.dart';
import 'package:spendly/features/receipt_import/models/parsed_transaction.dart';
import 'package:spendly/features/receipt_import/models/receipt_import_result.dart';

typedef ImportedReceiptsBoxReader = Box<dynamic> Function();

class ReceiptDuplicateGuard {
  final ImportedReceiptsBoxReader _boxReader;

  ReceiptDuplicateGuard({ImportedReceiptsBoxReader? boxReader})
      : _boxReader = boxReader ?? (() => HiveService.importedReceipts);

  static String _norm(String? s) =>
      (s ?? '').trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  /// 5-tier duplicate lookup scoped to the active user's Hive box:
  /// 1. Exact UPI Transaction ID
  /// 2. Exact Provider Transaction ID (e.g., Google Txn ID)
  /// 3. Exact Payment Reference ID
  /// 4. Composite heuristic (amount + time ±5 min + merchant + optional account)
  /// 5. Image SHA-256 hash
  DuplicateMatch? findDuplicate({
    required ParsedTransaction parsed,
    required String imageSha256,
  }) {
    final Box<dynamic> box;
    try {
      box = _boxReader();
    } catch (_) {
      return null;
    }

    final records = <Map<String, dynamic>>[];
    for (final val in box.values) {
      if (val is Map) {
        records.add(Map<String, dynamic>.from(val));
      }
    }
    if (records.isEmpty) return null;

    final upiTxn = _norm(parsed.upiTransactionId);
    final providerTxn = _norm(parsed.providerTransactionId);
    final refId = _norm(parsed.paymentReferenceId);
    final merchant = _norm(parsed.merchantOrPayee);
    final account = _norm(parsed.paymentAccount);
    final hash = _norm(imageSha256);
    final direction = parsed.direction.name;

    // Tier 1: Exact UPI Transaction ID (respecting direction so refunds aren't confused with payments)
    if (upiTxn.isNotEmpty) {
      for (final rec in records) {
        if (_norm(rec['upiTxnId'] as String?) == upiTxn &&
            _directionsCompatible(rec['direction'] as String?, direction)) {
          return _toMatch(DuplicateMatchTier.upiTransactionId, rec, parsed.upiTransactionId);
        }
      }
    }

    // Tier 2: Exact Provider Transaction ID
    if (providerTxn.isNotEmpty) {
      for (final rec in records) {
        if (_norm(rec['providerTxnId'] as String?) == providerTxn &&
            _directionsCompatible(rec['direction'] as String?, direction)) {
          return _toMatch(
            DuplicateMatchTier.providerTransactionId,
            rec,
            parsed.providerTransactionId,
          );
        }
      }
    }

    // Tier 3: Exact Payment Reference ID
    if (refId.isNotEmpty) {
      for (final rec in records) {
        if (_norm(rec['refId'] as String?) == refId &&
            _directionsCompatible(rec['direction'] as String?, direction)) {
          return _toMatch(
            DuplicateMatchTier.paymentReferenceId,
            rec,
            parsed.paymentReferenceId,
          );
        }
      }
    }

    // Tier 4: Composite heuristic (amount + time ±5 min + merchant + optional account)
    final amountVal = parsed.amount.value;
    final txnDate = parsed.transactionDate;
    if (amountVal != null && txnDate != null && merchant.isNotEmpty) {
      for (final rec in records) {
        if (!_directionsCompatible(rec['direction'] as String?, direction)) {
          continue;
        }
        final recAmount = (rec['amount'] as num?)?.toDouble();
        final recDateIso = rec['expenseDateIso'] as String?;
        final recPayee = _norm(rec['payee'] as String?);
        final recAccount = _norm(rec['paymentAccount'] as String?);

        if (recAmount == null || recDateIso == null || recPayee.isEmpty) continue;
        final recDate = DateTime.tryParse(recDateIso);
        if (recDate == null) continue;

        final sameAmount = (recAmount - amountVal).abs() < 0.01;
        final diffMinutes = txnDate.difference(recDate).inMinutes.abs();
        final sameMerchant =
            recPayee == merchant || recPayee.contains(merchant) || merchant.contains(recPayee);
        final accountCompatible =
            account.isEmpty || recAccount.isEmpty || account == recAccount;

        if (sameAmount && diffMinutes <= 5 && sameMerchant && accountCompatible) {
          return _toMatch(DuplicateMatchTier.compositeHeuristic, rec, null);
        }
      }
    }

    // Tier 5: Exact image SHA-256
    if (hash.isNotEmpty) {
      for (final rec in records) {
        if (_norm(rec['imageSha256'] as String?) == hash) {
          return _toMatch(DuplicateMatchTier.imageSha256, rec, null);
        }
      }
    }

    return null;
  }

  bool _directionsCompatible(String? existingDir, String incomingDir) {
    if (existingDir == null || existingDir.isEmpty) return true;
    if (incomingDir == PaymentDirection.unknown.name) return true;
    return existingDir == incomingDir;
  }

  DuplicateMatch _toMatch(
    DuplicateMatchTier tier,
    Map<String, dynamic> rec,
    String? matchedRef,
  ) {
    return DuplicateMatch(
      tier: tier,
      existingExpenseId: rec['expenseId'] as String? ?? '',
      existingAmount: (rec['amount'] as num?)?.toDouble(),
      existingPayee: rec['payee'] as String?,
      existingDate: rec['expenseDateIso'] != null
          ? DateTime.tryParse(rec['expenseDateIso'] as String)
          : null,
      importedAt: DateTime.tryParse(rec['importedAtIso'] as String? ?? '') ??
          DateTime.now(),
      matchedReference: matchedRef,
    );
  }

  Future<void> recordImportedReceipt({
    required String expenseId,
    required ParsedTransaction parsed,
    required double savedAmount,
    required String savedDescription,
    required DateTime savedDate,
    required String imageSha256,
    String? duplicateOverrideReason,
  }) async {
    try {
      final box = _boxReader();
      final record = <String, dynamic>{
        'expenseId': expenseId,
        'amount': savedAmount,
        'payee': _norm(parsed.merchantOrPayee ?? savedDescription),
        'expenseDateIso': (parsed.transactionDate ?? savedDate).toIso8601String(),
        'importedAtIso': DateTime.now().toIso8601String(),
        'direction': parsed.direction.name,
        'provider': parsed.provider.name,
        'upiTxnId': parsed.upiTransactionId,
        'providerTxnId': parsed.providerTransactionId,
        'refId': parsed.paymentReferenceId,
        'paymentAccount': parsed.paymentAccount,
        'imageSha256': imageSha256,
        if (duplicateOverrideReason != null && duplicateOverrideReason.trim().isNotEmpty)
          'duplicateOverrideReason': duplicateOverrideReason.trim(),
      };

      await box.put(expenseId, record);

      // Keep local duplicate registry bounded (max 500 entries)
      if (box.length > 500) {
        final overflow = box.length - 500;
        final keysToRemove = box.keys.take(overflow).toList();
        for (final k in keysToRemove) {
          await box.delete(k);
        }
      }
    } catch (_) {
      // Never block expense logging if duplicate-cache persistence fails
    }
  }
}
