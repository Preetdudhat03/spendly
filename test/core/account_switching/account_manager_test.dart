import 'package:flutter_test/flutter_test.dart';
import 'package:spendly/core/models/saved_account.dart';
import 'package:spendly/core/services/account_manager_service.dart';

class _InMemoryRegistryStore implements RegistryKeyValueStore {
  final Map<String, dynamic> _data = {};

  @override
  dynamic get(String key) => _data[key];

  @override
  Future<void> put(String key, dynamic value) async {
    _data[key] = value;
  }
}

void main() {
  group('AccountManagerService (Account Registry)', () {
    late _InMemoryRegistryStore store;
    late AccountManagerService manager;

    setUp(() {
      store = _InMemoryRegistryStore();
      manager = AccountManagerService(store: store);
    });

    test('adds accounts and persists active user', () async {
      final a1 = SavedAccount(
        userId: 'uuid-1',
        email: 'preet@gmail.com',
        displayName: 'Preet',
        lastActiveAt: DateTime(2026, 1, 1),
      );
      final a2 = SavedAccount(
        userId: 'uuid-2',
        email: 'preet.work@gmail.com',
        displayName: 'Work',
        lastActiveAt: DateTime(2026, 1, 2),
      );

      await manager.upsertAccount(a1, setAsActive: true);
      await manager.upsertAccount(a2, setAsActive: false);

      final accounts = manager.getAccounts();
      expect(accounts.length, 2);
      expect(manager.getActiveUserId(), 'uuid-1');
      expect(accounts.first.userId, 'uuid-1');
      expect(accounts.first.isActive, isTrue);
      expect(accounts.last.isActive, isFalse);
    });

    test('prevents duplicate accounts by UUID and updates metadata', () async {
      final a1 = SavedAccount(
        userId: 'uuid-1',
        email: 'preet@gmail.com',
        displayName: 'Preet',
        lastActiveAt: DateTime(2026, 1, 1),
      );
      await manager.upsertAccount(a1, setAsActive: true);

      final updated = a1.copyWith(
        displayName: 'Preet Updated',
        email: 'preet.new@gmail.com',
      );
      await manager.upsertAccount(updated, setAsActive: true);

      final accounts = manager.getAccounts();
      expect(accounts.length, 1);
      expect(accounts.first.displayName, 'Preet Updated');
      expect(accounts.first.email, 'preet.new@gmail.com');
    });

    test('removes account without affecting other accounts', () async {
      await manager.upsertAccount(
        SavedAccount(
          userId: 'uuid-1',
          email: 'preet@gmail.com',
          displayName: 'Preet',
          lastActiveAt: DateTime(2026, 1, 1),
        ),
        setAsActive: true,
      );
      await manager.upsertAccount(
        SavedAccount(
          userId: 'uuid-2',
          email: 'work@gmail.com',
          displayName: 'Work',
          lastActiveAt: DateTime(2026, 1, 2),
        ),
        setAsActive: false,
      );

      await manager.removeAccount('uuid-2');
      final accounts = manager.getAccounts();
      expect(accounts.length, 1);
      expect(accounts.first.userId, 'uuid-1');
      expect(manager.getActiveUserId(), 'uuid-1');
    });

    test('restores registry across new service instance', () async {
      await manager.upsertAccount(
        SavedAccount(
          userId: 'uuid-1',
          email: 'preet@gmail.com',
          displayName: 'Preet',
          lastActiveAt: DateTime(2026, 1, 1),
        ),
        setAsActive: true,
      );

      final restoredManager = AccountManagerService(store: store);
      final restored = restoredManager.getAccounts();
      expect(restored.length, 1);
      expect(restored.first.userId, 'uuid-1');
      expect(restoredManager.getActiveUserId(), 'uuid-1');
    });
  });
}
