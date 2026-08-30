import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:unity_discussions/services/storage/resilient_secure_storage.dart';
import 'package:unity_discussions/services/storage/secret_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const usernameKey = SecretKey(
    namespace: 'auth',
    name: 'username',
    fallbackPolicy: SecretFallbackPolicy.memoryOnly,
    legacyKeys: ['linux_do_username'],
  );

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });

  test('migrates the pre-rebrand secure username key', () async {
    FlutterSecureStorage.setMockInitialValues({
      'linux_do_username': 'existing-user',
    });
    final storage = ResilientSecureStorage(
      secureStorage: const FlutterSecureStorage(),
    );

    expect(await storage.readSecret(usernameKey), 'existing-user');

    const secureStorage = FlutterSecureStorage();
    expect(
      await secureStorage.read(key: usernameKey.storageKey),
      'existing-user',
    );
    expect(await secureStorage.read(key: 'linux_do_username'), isNull);
  });

  test('migrates the pre-rebrand plaintext fallback after a secure write', () async {
    SharedPreferences.setMockInitialValues({
      '__secure_fallback__linux_do_username': 'fallback-user',
    });
    final storage = ResilientSecureStorage(
      secureStorage: const FlutterSecureStorage(),
    );

    expect(await storage.readSecret(usernameKey), 'fallback-user');

    final preferences = await SharedPreferences.getInstance();
    expect(
      preferences.getString('__secure_fallback__linux_do_username'),
      isNull,
    );
    expect(
      await const FlutterSecureStorage().read(key: usernameKey.storageKey),
      'fallback-user',
    );
  });
}
