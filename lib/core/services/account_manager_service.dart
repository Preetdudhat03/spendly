import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:spendly/core/models/saved_account.dart';
import 'package:spendly/core/services/hive_service.dart';

/// Abstraction for registry persistence so tests can run without full Hive init if needed.
abstract class RegistryKeyValueStore {
  dynamic get(String key);
  Future<void> put(String key, dynamic value);
}

class HiveSettingsRegistryStore implements RegistryKeyValueStore {
  @override
  dynamic get(String key) => HiveService.settings.get(key);

  @override
  Future<void> put(String key, dynamic value) =>
      HiveService.settings.put(key, value);
}

/// Manages non-sensitive metadata for all Spendly accounts saved on this device.
/// Never stores authentication tokens or passwords.
class AccountManagerService {
  static const String _registryKey = 'saved_accounts_registry';

  final RegistryKeyValueStore _store;

  AccountManagerService({RegistryKeyValueStore? store})
      : _store = store ?? HiveSettingsRegistryStore();

  Map<String, dynamic> _readRawRegistry() {
    try {
      final raw = _store.get(_registryKey);
      if (raw is String && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          return decoded;
        }
      } else if (raw is Map) {
        return Map<String, dynamic>.from(raw);
      }
    } catch (e) {
      debugPrint('AccountManagerService: Error reading registry: $e');
    }

    // Backward-compatible bootstrap from legacy HiveService.getCachedUsers()
    return _bootstrapFromLegacyCachedUsers();
  }

  Map<String, dynamic> _bootstrapFromLegacyCachedUsers() {
    try {
      final legacyUsers = HiveService.getCachedUsers();
      if (legacyUsers.isEmpty) {
        return {'accounts': <Map<String, dynamic>>[], 'activeUserId': null};
      }
      final activeId = _store.get('active_user_id') as String?;
      final accounts = <Map<String, dynamic>>[];

      for (final entry in legacyUsers.entries) {
        final uid = entry.key;
        if (uid.isEmpty || uid == HiveService.guestNamespace) continue;
        final data = entry.value is Map
            ? Map<String, dynamic>.from(entry.value as Map)
            : <String, dynamic>{};

        final account = SavedAccount(
          userId: uid,
          email: data['email'] as String? ?? '',
          displayName: data['displayName'] as String? ?? 'User',
          avatarColor: _store.get('avatar_color_$uid') as String?,
          lastActiveAt: DateTime.tryParse(data['lastUsed'] as String? ?? '') ??
              DateTime.now(),
          status: uid == activeId
              ? SavedAccountStatus.active
              : SavedAccountStatus.signedOut,
          isActive: uid == activeId,
        );
        accounts.add(account.toJson());
      }

      return {
        'accounts': accounts,
        'activeUserId': activeId != HiveService.guestNamespace ? activeId : null,
      };
    } catch (_) {
      return {'accounts': <Map<String, dynamic>>[], 'activeUserId': null};
    }
  }

  Future<void> _writeRawRegistry(
    List<SavedAccount> accounts,
    String? activeUserId,
  ) async {
    final payload = {
      'accounts': accounts.map((a) => a.toJson()).toList(),
      'activeUserId': activeUserId,
    };
    await _store.put(_registryKey, jsonEncode(payload));
  }

  List<SavedAccount> getAccounts() {
    final raw = _readRawRegistry();
    final activeUserId = raw['activeUserId'] as String?;
    final rawList = raw['accounts'] as List? ?? const [];

    final Map<String, SavedAccount> deduped = {};
    for (final item in rawList) {
      if (item is Map) {
        final parsed = SavedAccount.fromJson(Map<String, dynamic>.from(item));
        if (parsed.userId.isEmpty ||
            parsed.userId == HiveService.guestNamespace) {
          continue;
        }
        deduped[parsed.userId] = parsed.copyWith(
          isActive: activeUserId != null && parsed.userId == activeUserId,
        );
      }
    }

    final list = deduped.values.toList()
      ..sort((a, b) {
        if (a.isActive != b.isActive) return a.isActive ? -1 : 1;
        return b.lastActiveAt.compareTo(a.lastActiveAt);
      });
    return list;
  }

  String? getActiveUserId() {
    final raw = _readRawRegistry();
    final id = raw['activeUserId'] as String?;
    if (id == null || id.isEmpty || id == HiveService.guestNamespace) {
      return null;
    }
    return id;
  }

  SavedAccount? getAccount(String userId) {
    for (final account in getAccounts()) {
      if (account.userId == userId) return account;
    }
    return null;
  }

  Future<void> upsertAccount(
    SavedAccount account, {
    bool setAsActive = false,
  }) async {
    if (account.userId.isEmpty || account.userId == HiveService.guestNamespace) {
      return;
    }

    final current = getAccounts();
    String? activeUserId = setAsActive ? account.userId : getActiveUserId();

    final updatedList = <SavedAccount>[];
    bool found = false;
    for (final existing in current) {
      if (existing.userId == account.userId) {
        found = true;
        updatedList.add(
          account.copyWith(
            isActive: activeUserId == account.userId,
            avatarUrl: account.avatarUrl ?? existing.avatarUrl,
            avatarColor: account.avatarColor ?? existing.avatarColor,
            createdAt: account.createdAt ?? existing.createdAt,
          ),
        );
      } else {
        updatedList.add(
          existing.copyWith(
            isActive: activeUserId == existing.userId,
          ),
        );
      }
    }

    if (!found) {
      updatedList.add(
        account.copyWith(isActive: activeUserId == account.userId),
      );
    }

    await _writeRawRegistry(updatedList, activeUserId);
  }

  Future<void> setActiveUser(String? userId) async {
    final cleanId =
        (userId == null || userId.isEmpty || userId == HiveService.guestNamespace)
            ? null
            : userId;
    final now = DateTime.now();
    final updated = getAccounts().map((account) {
      final isTarget = cleanId != null && account.userId == cleanId;
      return account.copyWith(
        isActive: isTarget,
        lastActiveAt: isTarget ? now : account.lastActiveAt,
        status: isTarget ? SavedAccountStatus.active : account.status,
      );
    }).toList();

    await _writeRawRegistry(updated, cleanId);
  }

  Future<void> updateAccountStatus(
    String userId,
    SavedAccountStatus status,
  ) async {
    final currentActive = getActiveUserId();
    final nextActive =
        (currentActive == userId && status != SavedAccountStatus.active)
            ? null
            : currentActive;

    final updated = getAccounts().map((account) {
      if (account.userId != userId) {
        return account.copyWith(isActive: nextActive == account.userId);
      }
      return account.copyWith(
        status: status,
        isActive: nextActive == userId && status == SavedAccountStatus.active,
      );
    }).toList();

    await _writeRawRegistry(updated, nextActive);
  }

  Future<void> removeAccount(String userId) async {
    final currentActive = getActiveUserId();
    final nextActive = currentActive == userId ? null : currentActive;
    final filtered = getAccounts()
        .where((a) => a.userId != userId)
        .map((a) => a.copyWith(isActive: nextActive == a.userId))
        .toList();

    await _writeRawRegistry(filtered, nextActive);
  }
}
