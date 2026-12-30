import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive/hive.dart';

/// Abstraction over secure key-value storage so encryption key migration can
/// be tested deterministically without native platform channels.
abstract class KeyStorageBackend {
  Future<String?> read({required String key});
  Future<void> write({required String key, required String value});
  Future<void> delete({required String key});
}

class FlutterSecureKeyStorageBackend implements KeyStorageBackend {
  final FlutterSecureStorage _storage;

  const FlutterSecureKeyStorageBackend([
    FlutterSecureStorage? storage,
  ]) : _storage = storage ?? const FlutterSecureStorage();

  @override
  Future<String?> read({required String key}) => _storage.read(key: key);

  @override
  Future<void> write({required String key, required String value}) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete({required String key}) => _storage.delete(key: key);
}

/// Manages the Hive AES-256 encryption key in OS-backed secure storage and
/// performs an idempotent, crash-safe migration from the legacy plaintext
/// `settings` box entry (`hive_encryption_key`).
class SecureKeyService {
  static const String secureKeyName = 'spendly_hive_aes_key_v1';
  static const String legacySettingsKeyName = 'hive_encryption_key';
  static const String migratedFlagKey = 'hive_key_migrated_v1';

  /// Parses a comma-separated 32-byte key string into a valid AES-256 key.
  /// Returns `null` if malformed or not 32 valid bytes.
  static List<int>? parseKey(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final parts = raw.trim().split(',');
      if (parts.length != 32) return null;
      final bytes = parts.map((e) => int.parse(e.trim())).toList();
      if (bytes.any((b) => b < 0 || b > 255)) return null;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  static String encodeKey(List<int> key) => key.join(',');

  static bool _keysEqual(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Loads the existing Hive AES key from [backend], migrating from the legacy
  /// `settingsBox` entry if present. Never regenerates or discards a valid
  /// existing key, and only removes the legacy plaintext copy AFTER verifying
  /// a successful write + read-back from [backend].
  static Future<List<int>> loadOrMigrateHiveKey({
    required Box<dynamic> settingsBox,
    KeyStorageBackend? backend,
    List<int> Function()? keyGenerator,
  }) async {
    final storage = backend ?? const FlutterSecureKeyStorageBackend();
    final generate = keyGenerator ?? Hive.generateSecureKey;

    final legacyRaw = settingsBox.get(legacySettingsKeyName) as String?;
    final legacyKey = parseKey(legacyRaw);

    // 1. Check secure storage first
    List<int>? secureKey;
    bool secureStorageAvailable = true;
    try {
      final existingSecureRaw = await storage.read(key: secureKeyName);
      secureKey = parseKey(existingSecureRaw);
    } on MissingPluginException {
      secureStorageAvailable = false;
    } on PlatformException catch (e) {
      debugPrint('SecureKeyService: Secure storage read failed ($e)');
      secureStorageAvailable = false;
    } catch (e) {
      debugPrint('SecureKeyService: Unexpected secure storage read error ($e)');
      secureStorageAvailable = false;
    }

    if (secureKey != null) {
      // Secure storage already holds a valid key.
      // Clean up legacy plaintext copy ONLY if present and matching (or already migrated).
      if (legacyKey != null && _keysEqual(secureKey, legacyKey)) {
        await settingsBox.delete(legacySettingsKeyName);
      }
      if (settingsBox.get(migratedFlagKey) != true) {
        await settingsBox.put(migratedFlagKey, true);
      }
      return secureKey;
    }

    // 2. If legacy key exists in settings, migrate it safely into secure storage
    if (legacyKey != null) {
      if (secureStorageAvailable) {
        try {
          await storage.write(
            key: secureKeyName,
            value: encodeKey(legacyKey),
          );
          final readBack = parseKey(await storage.read(key: secureKeyName));
          if (readBack != null && _keysEqual(legacyKey, readBack)) {
            await settingsBox.delete(legacySettingsKeyName);
            await settingsBox.put(migratedFlagKey, true);
            debugPrint('SecureKeyService: Migrated Hive key to secure storage.');
            return legacyKey;
          }
        } catch (e) {
          debugPrint('SecureKeyService: Migration write/verify failed ($e); preserving legacy key.');
        }
      }
      // Safe fallback: return legacy key without deleting it so existing boxes stay readable
      return legacyKey;
    }

    // 3. Fresh install: generate a new 256-bit key
    final freshKey = generate();
    if (secureStorageAvailable) {
      try {
        await storage.write(
          key: secureKeyName,
          value: encodeKey(freshKey),
        );
        final readBack = parseKey(await storage.read(key: secureKeyName));
        if (readBack != null && _keysEqual(freshKey, readBack)) {
          await settingsBox.put(migratedFlagKey, true);
          return freshKey;
        }
      } catch (e) {
        debugPrint('SecureKeyService: Secure storage write failed ($e); using settings fallback.');
      }
    }

    // Fallback for headless/test environments without platform keystore
    await settingsBox.put(legacySettingsKeyName, encodeKey(freshKey));
    return freshKey;
  }
}
