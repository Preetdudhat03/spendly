import 'package:flutter_test/flutter_test.dart';
import 'package:spendly/core/services/account_session_service.dart';

class _InMemorySecureStore implements SecureKeyValueStore {
  final Map<String, String> _storage = {};

  @override
  Future<void> write({required String key, required String value}) async {
    _storage[key] = value;
  }

  @override
  Future<String?> read({required String key}) async => _storage[key];

  @override
  Future<void> delete({required String key}) async {
    _storage.remove(key);
  }

  @override
  Future<Map<String, String>> readAll() async => Map.from(_storage);
}

class _FakeSupabaseSessionAdapter implements SupabaseSessionAdapter {
  String? _currentUserId;
  String? _currentRefreshToken;
  SessionRestoreResult Function(String refreshToken)? onSetSession;

  @override
  String? get currentUserId => _currentUserId;

  @override
  String? get currentRefreshToken => _currentRefreshToken;

  @override
  Future<SessionRestoreResult> setSession(String refreshToken) async {
    if (onSetSession != null) {
      final res = onSetSession!(refreshToken);
      if (res.success) {
        _currentUserId = res.userId;
        _currentRefreshToken = res.refreshToken;
      }
      return res;
    }
    return SessionRestoreResult.fail(SessionRestoreFailureReason.unavailable);
  }
}

void main() {
  group('AccountSessionService (Secure Session Management)', () {
    late _InMemorySecureStore store;
    late _FakeSupabaseSessionAdapter adapter;
    late AccountSessionService service;

    setUp(() {
      store = _InMemorySecureStore();
      adapter = _FakeSupabaseSessionAdapter();
      service = AccountSessionService(store: store, adapter: adapter);
    });

    test('restores valid session and persists rotated refresh token', () async {
      await service.saveRefreshToken('uuid-a', 'rt_a_1');
      adapter.onSetSession = (token) {
        expect(token, 'rt_a_1');
        return SessionRestoreResult.ok(
          userId: 'uuid-a',
          refreshToken: 'rt_a_2_rotated',
        );
      };

      final result = await service.restoreAccountSession('uuid-a');
      expect(result.success, isTrue);
      expect(result.userId, 'uuid-a');
      expect(await service.getRefreshToken('uuid-a'), 'rt_a_2_rotated');
    });

    test('handles expired or revoked session and clears stale token', () async {
      await service.saveRefreshToken('uuid-a', 'rt_expired');
      adapter.onSetSession = (_) => SessionRestoreResult.fail(
            SessionRestoreFailureReason.expiredOrRevoked,
            'Refresh token expired',
          );

      final result = await service.restoreAccountSession('uuid-a');
      expect(result.success, isFalse);
      expect(
        result.failureReason,
        SessionRestoreFailureReason.expiredOrRevoked,
      );
      expect(await service.hasSession('uuid-a'), isFalse);
    });

    test('aborts immediately on UUID mismatch', () async {
      await service.saveRefreshToken('uuid-a', 'rt_wrong_user');
      adapter.onSetSession = (_) => SessionRestoreResult.ok(
            userId: 'uuid-b',
            refreshToken: 'rt_b',
          );

      final result = await service.restoreAccountSession('uuid-a');
      expect(result.success, isFalse);
      expect(result.failureReason, SessionRestoreFailureReason.uuidMismatch);
    });

    test('returns missingToken when no session is stored', () async {
      final result = await service.restoreAccountSession('uuid-missing');
      expect(result.success, isFalse);
      expect(result.failureReason, SessionRestoreFailureReason.missingToken);
    });

    test('preserves token when offline during restore', () async {
      await service.saveRefreshToken('uuid-a', 'rt_a_1');
      adapter.onSetSession = (_) => SessionRestoreResult.fail(
            SessionRestoreFailureReason.offline,
            'Offline',
          );

      final result = await service.restoreAccountSession('uuid-a');
      expect(result.success, isFalse);
      expect(result.failureReason, SessionRestoreFailureReason.offline);
      expect(await service.getRefreshToken('uuid-a'), 'rt_a_1');
    });
  });
}
