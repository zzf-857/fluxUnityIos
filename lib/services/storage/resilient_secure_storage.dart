import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'secret_store.dart';
import 'system_secret_store.dart';

/// 旧调用方兼容层。
///
/// 新代码应使用 [SecretStore] + 类型化 [SecretKey]。该兼容层不再降级到
/// 明文 SharedPreferences；系统安全存储不可用时只保留当前进程内存值。
class ResilientSecureStorage {
  ResilientSecureStorage({
    FlutterSecureStorage? secureStorage,
    String fallbackPrefix = '__secure_fallback__',
  }) : _store = secureStorage == null
           ? SystemSecretStore.instance
           : SystemSecretStore(secureStorage: secureStorage),
       _legacyFallbackPrefix = fallbackPrefix;

  final SecretStore _store;
  final String _legacyFallbackPrefix;
  static Future<SharedPreferences>? _legacyPreferences;

  Future<String?> readSecret(SecretKey key) async {
    final value = await _store.read(key);
    if (value != null) return value;

    // Older releases could mirror secure values into SharedPreferences when
    // the platform store was unavailable. Migrate both the current and legacy
    // names, then remove the plaintext copy only after a successful write.
    final preferences = await _preferences;
    for (final storageKey in [key.storageKey, ...key.legacyKeys]) {
      final fallbackKey = '$_legacyFallbackPrefix$storageKey';
      final legacyValue = preferences.getString(fallbackKey);
      if (legacyValue == null) continue;
      try {
        await _store.write(key, legacyValue);
        await preferences.remove(fallbackKey);
      } catch (_) {
        // Keep the old value when secure storage remains unavailable.
      }
      return legacyValue;
    }
    return null;
  }

  Future<void> writeSecret(SecretKey key, String value) async {
    await _store.write(key, value);
    final preferences = await _preferences;
    for (final storageKey in [key.storageKey, ...key.legacyKeys]) {
      await preferences.remove('$_legacyFallbackPrefix$storageKey');
    }
  }

  Future<void> deleteSecret(SecretKey key) async {
    await _store.delete(key);
    final preferences = await _preferences;
    for (final storageKey in [key.storageKey, ...key.legacyKeys]) {
      await preferences.remove('$_legacyFallbackPrefix$storageKey');
    }
  }

  Future<String?> read({required String key}) async {
    final value = await _store.read(SecretKey.raw(key));
    if (value != null) return value;

    // 只迁移旧版本曾写入的明文 fallback；新代码永不再写该位置。
    final preferences = await _preferences;
    final legacyKey = '$_legacyFallbackPrefix$key';
    final legacyValue = preferences.getString(legacyKey);
    if (legacyValue == null) return null;
    try {
      await _store.write(
        SecretKey.raw(key, fallbackPolicy: SecretFallbackPolicy.deny),
        legacyValue,
      );
      await preferences.remove(legacyKey);
    } catch (_) {
      // 系统安全存储仍不可用时保留旧值，避免升级过程丢失凭证。
    }
    return legacyValue;
  }

  Future<void> write({required String key, required String value}) async {
    await _store.write(SecretKey.raw(key), value);
    await (await _preferences).remove('$_legacyFallbackPrefix$key');
  }

  Future<void> delete({required String key}) async {
    await _store.delete(SecretKey.raw(key));
    await (await _preferences).remove('$_legacyFallbackPrefix$key');
  }

  Future<SharedPreferences> get _preferences =>
      _legacyPreferences ??= SharedPreferences.getInstance();
}
