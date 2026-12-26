import 'package:bagtrail/features/app_lock/app_lock.dart';
import 'package:bagtrail/features/app_lock/device_secrets.dart';
import 'package:bagtrail/features/app_lock/keys.dart';
import 'package:bagtrail/features/app_lock/privacy_cover.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_app.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.arsslensoft.bagtrail/privacy_cover');
  final calls = <Object?>[];

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add('${call.method} ${(call.arguments as Map)['protected']}');
      return null;
    });
  });
  tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));

  test('the cover is on while the lock is, and off once it isn’t', () async {
    final lock = AppLock(storage: memoryStorage(), secrets: MemoryDeviceSecrets(), kdf: const KdfParams(memory: 64, iterations: 1));
    keepPrivacyCover(lock);
    await pumpEventQueue();
    expect(calls, ['setProtected false']);

    await lock.enable('246810', PinKind.digits, recoverySecret: newRecoverySecret());
    await pumpEventQueue();
    expect(calls.last, 'setProtected true');
    expect(calls, hasLength(2), reason: 'told once, not at each change of the lock');

    await lock.disable('246810');
    await pumpEventQueue();
    expect(calls.last, 'setProtected false');
  });

  test('a platform without the channel is fine', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    await const PrivacyCover().setProtected(true);
  });
}
