import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:spendly/core/constants/auth_constants.dart';
import 'package:spendly/core/constants/config.dart';

/// Abstraction over secure key-value storage so unit tests can use an in-memory store.
abstract class SecureKeyValueStore {
  Future<void> write({required String key, required String value});
  Future<String?> read({required String key});
  Future<void> delete({required String key});
  Future<Map<String, String>> readAll();
}

class FlutterSecureStorageStore implements SecureKeyValueStore {
  final FlutterSecureStorage _storage;

  FlutterSecureStorageStore({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            );

  @override
  Future<void> write({required String key, required String value}) {
    return _storage.write(key: key, value: value);
  }

  @override
  Future<String?> read({required String key}) {
    return _storage.read(key: key);
  }

  @override
  Future<void> delete({required String key}) {
    return _storage.delete(key: key);
  }

  @override
  Future<Map<String, String>> readAll() {
    return _storage.readAll();
  }
}

enum SessionRestoreFailureReason {
  none,
  missingToken,
  expiredOrRevoked,
  accountDisabledOrDeleted,
  offline,
  uuidMismatch,
  unavailable,
}

class SessionRestoreResult {
  final bool success;
  final String? userId;
  final String? refreshToken;
  final SessionRestoreFailureReason failureReason;
  final String? message;

  const SessionRestoreResult({
    required this.success,
    this.userId,
    this.refreshToken,
    this.failureReason = SessionRestoreFailureReason.none,
    this.message,
  });

  factory SessionRestoreResult.ok({
    required String userId,
    String? refreshToken,
  }) =>
      SessionRestoreResult(
        success: true,
        userId: userId,
        refreshToken: refreshToken,
      );

  factory SessionRestoreResult.fail(
    SessionRestoreFailureReason reason, [
    String? message,
  ]) =>
      SessionRestoreResult(
        success: false,
        failureReason: reason,
        message: message,
      );
}

/// Abstraction over Supabase session restoration for testability.
abstract class SupabaseSessionAdapter {
  Future<SessionRestoreResult> setSession(String refreshToken);
  String? get currentUserId;
  String? get currentRefreshToken;
}

class DefaultSupabaseSessionAdapter implements SupabaseSessionAdapter {
  final SupabaseClient? _clientOverride;

  DefaultSupabaseSessionAdapter({SupabaseClient? client})
      : _clientOverride = client;

  SupabaseClient? get _client {
    if (_clientOverride != null) return _clientOverride;
    if (!AppConfig.isSupabaseInitialized) return null;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  @override
  String? get currentUserId => _client?.auth.currentUser?.id;

  @override
  String? get currentRefreshToken => _client?.auth.currentSession?.refreshToken;

  @override
  Future<SessionRestoreResult> setSession(String refreshToken) async {
    final client = _client;
    if (client == null) {
      return SessionRestoreResult.fail(
        SessionRestoreFailureReason.unavailable,
        'Authentication service is not available.',
      );
    }

    try {
      final response = await client.auth
          .setSession(refreshToken)
          .timeout(AuthConstants.networkTimeout);

      final user = response.user ?? client.auth.currentUser;
      final session = response.session ?? client.auth.currentSession;

      if (user == null || session == null) {
        return SessionRestoreResult.fail(
          SessionRestoreFailureReason.expiredOrRevoked,
          'Your session has expired. Please sign in again.',
        );
      }

      return SessionRestoreResult.ok(
        userId: user.id,
        refreshToken: session.refreshToken,
      );
    } on AuthException catch (e) {
      final msg = e.message.toLowerCase();
      if (msg.contains('banned') ||
          msg.contains('disabled') ||
          msg.contains('user not found') ||
          msg.contains('user_not_found')) {
        return SessionRestoreResult.fail(
          SessionRestoreFailureReason.accountDisabledOrDeleted,
          'This account is disabled or no longer exists.',
        );
      }
      if (msg.contains('refresh_token') ||
          msg.contains('invalid_grant') ||
          msg.contains('expired') ||
          msg.contains('revoked') ||
          msg.contains('invalid')) {
        return SessionRestoreResult.fail(
          SessionRestoreFailureReason.expiredOrRevoked,
          'Session expired or revoked. Please sign in again.',
        );
      }
      return SessionRestoreResult.fail(
        SessionRestoreFailureReason.expiredOrRevoked,
        'Could not restore session. Please sign in again.',
      );
    } catch (e) {
      final msg = e.toString().toLowerCase();
      if (msg.contains('socketexception') ||
          msg.contains('failed host lookup') ||
          msg.contains('clientexception') ||
          msg.contains('connection') ||
          msg.contains('timeout')) {
        return SessionRestoreResult.fail(
          SessionRestoreFailureReason.offline,
          'You appear to be offline. Connect to the internet to switch accounts.',
        );
      }
      return SessionRestoreResult.fail(
        SessionRestoreFailureReason.unavailable,
        'Unable to restore session right now. Please try again.',
      );
    }
  }
}

/// Manages per-account refresh tokens in secure storage and restores Supabase sessions.
/// Never stores passwords or logs tokens.
class AccountSessionService {
  static const String _keyPrefix = 'spendly_refresh_token_';

  final SecureKeyValueStore _store;
  final SupabaseSessionAdapter _adapter;

  AccountSessionService({
    SecureKeyValueStore? store,
    SupabaseSessionAdapter? adapter,
  })  : _store = store ?? FlutterSecureStorageStore(),
        _adapter = adapter ?? DefaultSupabaseSessionAdapter();

  String _tokenKey(String userId) => '$_keyPrefix$userId';

  Future<void> saveRefreshToken(String userId, String refreshToken) async {
    if (userId.isEmpty || refreshToken.isEmpty) return;
    try {
      await _store.write(key: _tokenKey(userId), value: refreshToken);
    } catch (e) {
      debugPrint('AccountSessionService: Failed to store session securely: $e');
    }
  }

  Future<String?> getRefreshToken(String userId) async {
    if (userId.isEmpty) return null;
    try {
      return await _store.read(key: _tokenKey(userId));
    } catch (e) {
      debugPrint('AccountSessionService: Failed to read session securely: $e');
      return null;
    }
  }

  Future<bool> hasSession(String userId) async {
    final token = await getRefreshToken(userId);
    return token != null && token.isNotEmpty;
  }

  Future<void> deleteSession(String userId) async {
    if (userId.isEmpty) return;
    try {
      await _store.delete(key: _tokenKey(userId));
    } catch (e) {
      debugPrint('AccountSessionService: Failed to delete session: $e');
    }
  }

  Future<void> clearAllSessions() async {
    try {
      final all = await _store.readAll();
      for (final key in all.keys) {
        if (key.startsWith(_keyPrefix)) {
          await _store.delete(key: key);
        }
      }
    } catch (e) {
      debugPrint('AccountSessionService: Failed to clear sessions: $e');
    }
  }

  /// Captures the currently active Supabase session's refresh token under its UUID.
  Future<void> captureActiveSession() async {
    final uid = _adapter.currentUserId;
    final token = _adapter.currentRefreshToken;
    if (uid != null && uid.isNotEmpty && token != null && token.isNotEmpty) {
      await saveRefreshToken(uid, token);
    }
  }

  /// Restores the Supabase session for [expectedUserId] and verifies UUID match.
  /// Updates the stored refresh token immediately on rotation.
  Future<SessionRestoreResult> restoreAccountSession(String expectedUserId) async {
    if (expectedUserId.isEmpty) {
      return SessionRestoreResult.fail(
        SessionRestoreFailureReason.missingToken,
        'Invalid account identifier.',
      );
    }

    // If the active Supabase session already belongs to expectedUserId,
    // keep its refresh token synced and return success.
    final currentUid = _adapter.currentUserId;
    if (currentUid == expectedUserId) {
      final currentToken = _adapter.currentRefreshToken;
      if (currentToken != null && currentToken.isNotEmpty) {
        await saveRefreshToken(expectedUserId, currentToken);
      }
      return SessionRestoreResult.ok(
        userId: expectedUserId,
        refreshToken: currentToken,
      );
    }

    final refreshToken = await getRefreshToken(expectedUserId);
    if (refreshToken == null || refreshToken.isEmpty) {
      return SessionRestoreResult.fail(
        SessionRestoreFailureReason.missingToken,
        'No saved session found. Please sign in again.',
      );
    }

    final result = await _adapter.setSession(refreshToken);
    if (!result.success) {
      if (result.failureReason == SessionRestoreFailureReason.expiredOrRevoked ||
          result.failureReason ==
              SessionRestoreFailureReason.accountDisabledOrDeleted) {
        await deleteSession(expectedUserId);
      }
      return result;
    }

    // Critical validation: restored Supabase user UUID must match target account.
    if (result.userId != expectedUserId) {
      debugPrint(
        'AccountSessionService: Critical UUID mismatch! Expected $expectedUserId, got ${result.userId}',
      );
      return SessionRestoreResult.fail(
        SessionRestoreFailureReason.uuidMismatch,
        'Session verification failed due to account mismatch.',
      );
    }

    // Persist rotated refresh token immediately.
    if (result.refreshToken != null && result.refreshToken!.isNotEmpty) {
      await saveRefreshToken(expectedUserId, result.refreshToken!);
    }

    return result;
  }
}
