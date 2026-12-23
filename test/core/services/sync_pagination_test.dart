import 'package:flutter_test/flutter_test.dart';
import 'package:spendly/core/services/sync_service.dart';
import 'package:spendly/models/expense.dart';

void main() {
  group('SyncService.fetchAllPaginated', () {
    test('fetches all pages when total items exceed 1000', () async {
      final allItems = List<int>.generate(2350, (i) => i);
      final calls = <(int, int)>[];

      final result = await SyncService.fetchAllPaginated<int>(
        pageSize: 1000,
        fetchPage: (from, to) async {
          calls.add((from, to));
          if (from >= allItems.length) return [];
          final end = (to + 1) > allItems.length ? allItems.length : (to + 1);
          return allItems.sublist(from, end);
        },
      );

      expect(result, allItems);
      expect(calls, [(0, 999), (1000, 1999), (2000, 2999)]);
    });

    test('handles exact multiple of pageSize without dropping or duplicating items', () async {
      final allItems = List<int>.generate(2000, (i) => i);
      final calls = <(int, int)>[];

      final result = await SyncService.fetchAllPaginated<int>(
        pageSize: 1000,
        fetchPage: (from, to) async {
          calls.add((from, to));
          if (from >= allItems.length) return [];
          final end = (to + 1) > allItems.length ? allItems.length : (to + 1);
          return allItems.sublist(from, end);
        },
      );

      expect(result, allItems);
      expect(calls, [(0, 999), (1000, 1999), (2000, 2999)]);
    });

    test('returns empty list when first page is empty', () async {
      final result = await SyncService.fetchAllPaginated<int>(
        pageSize: 1000,
        fetchPage: (from, to) async => [],
      );

      expect(result, isEmpty);
    });
  });

  group('Expense timezone handling', () {
    test('fromJson converts UTC timestamps to local DateTime', () {
      final expense = Expense.fromJson({
        'id': 'exp-1',
        'family_id': 'fam-1',
        'created_by': 'user-1',
        'amount': 250.0,
        'category': 'Food',
        'description': 'Dinner',
        'payment_method': 'UPI',
        'expense_date': '2026-12-19T18:30:00.000Z',
        'created_at': '2026-12-19T18:31:00.000Z',
        'created_by_name': 'Preet',
      });

      expect(expense.expenseDate.isUtc, isFalse);
      expect(expense.createdAt.isUtc, isFalse);
      expect(
        expense.expenseDate,
        DateTime.parse('2026-12-19T18:30:00.000Z').toLocal(),
      );
    });

    test('toJson serializes timestamps in UTC ISO-8601 format', () {
      final localDate = DateTime(2026, 12, 20, 1, 15);
      final expense = Expense(
        id: 'exp-2',
        familyId: 'fam-1',
        createdBy: 'user-1',
        amount: 100.0,
        category: 'Food',
        description: 'Snack',
        paymentMethod: 'UPI',
        expenseDate: localDate,
        createdAt: localDate,
        createdByName: 'Preet',
      );

      final json = expense.toJson();
      expect(json['expense_date'], localDate.toUtc().toIso8601String());
      expect(json['created_at'], localDate.toUtc().toIso8601String());
    });
  });
}

import 'package:spendly/core/services/auth_deep_link_service.dart';

void registerSyncAndShortcutTests() {}
