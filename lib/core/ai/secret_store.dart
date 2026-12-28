import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Where the learner's own API keys live. Nothing else may hold a key: not
/// the database, not settings, not backups, not logs.
abstract class SecretStore {
  Future<String?> read(String providerId);
  Future<void> write(String providerId, String key);
  Future<void> delete(String providerId);
}

/// Encrypted by the Android Keystore on this device.
class DeviceSecretStore implements SecretStore {
  const DeviceSecretStore();
  static const _storage = FlutterSecureStorage();
  static String _name(String id) => 'ai_key_$id';

  @override
  Future<String?> read(String providerId) async {
    try {
      final v = await _storage.read(key: _name(providerId));
      return v == null || v.isEmpty ? null : v;
    } catch (_) {
      // An unreadable key (e.g. a restored phone) reads as "no key".
      return null;
    }
  }

  @override
  Future<void> write(String providerId, String key) =>
      _storage.write(key: _name(providerId), value: key);

  @override
  Future<void> delete(String providerId) =>
      _storage.delete(key: _name(providerId));
}

/// For tests.
class MemorySecretStore implements SecretStore {
  MemorySecretStore([Map<String, String>? keys]) : keys = {...?keys};
  final Map<String, String> keys;

  @override
  Future<String?> read(String providerId) async => keys[providerId];
  @override
  Future<void> write(String providerId, String key) async =>
      keys[providerId] = key;
  @override
  Future<void> delete(String providerId) async => keys.remove(providerId);
}
